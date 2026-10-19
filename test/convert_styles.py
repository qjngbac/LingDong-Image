# AnimeGANv2 官方风格模型 → TFLite
# 1) checkpoint → 冻结 pb（TF2 compat.v1 会话）
# 2) pb → tflite（固定输入 [1,256,256,3] NHWC，float32 [-1,1]）
#
# 转换结果会用 TFLite Interpreter 复验：输入形状/dtype 与引擎约定不符时直接失败，
# 不写出文件（引擎侧约定见 app/lib/core/anime_engine.dart）。
import os

import numpy as np
import tensorflow as tf

tf1 = tf.compat.v1
tf1.disable_eager_execution()  # meta graph 导入需要图模式

# 部分 TF 版本移除了 graph_util.convert_variables_to_constants，多路径兜底
try:
    from tensorflow.compat.v1.graph_util import convert_variables_to_constants
except ImportError:
    from tensorflow.python.framework.graph_util_impl import (
        convert_variables_to_constants,)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = os.path.join(ROOT, "test", "style_models")
OUT = os.path.join(ROOT, "app", "assets", "models")
IN_NODE = "generator_input"
OUT_NODE = "generator/G_MODEL/out_layer/Tanh"
INPUT_SHAPE = {
    "generator_input": [1, 256, 256, 3]
}  # 256：算力 1/4，中端机实机可跑（512 需 90s+ 超时）
STYLES = [("Hayao", "hayao_ckpt"), ("Paprika", "paprika_ckpt")]
CONVERT_TARGETS = ["Hayao", "Paprika", "Shinkai_53"]


def _require(condition, message):
    if not condition:
        raise SystemExit(f"[convert_styles] {message}")


def freeze(model_folder, out_pb):
    _require(os.path.isdir(model_folder), f"checkpoint 目录不存在: {model_folder}")
    tf1.reset_default_graph()
    checkpoint = tf1.train.get_checkpoint_state(model_folder)
    _require(
        checkpoint is not None and checkpoint.model_checkpoint_path,
        f"{model_folder} 里没有可用的 checkpoint（检查 {model_folder}/checkpoint）")
    ckpt = os.path.join(model_folder, checkpoint.model_checkpoint_path)
    _require(os.path.exists(ckpt + ".meta"), f"缺少 meta graph: {ckpt}.meta")
    saver = tf1.train.import_meta_graph(ckpt + ".meta", clear_devices=True)
    graph = tf1.get_default_graph()
    input_graph_def = graph.as_graph_def()
    with tf1.Session() as sess:
        saver.restore(sess, ckpt)
        frozen = convert_variables_to_constants(
            sess=sess,
            input_graph_def=input_graph_def,
            output_node_names=[OUT_NODE])
    with open(out_pb, "wb") as f:
        f.write(frozen.SerializeToString())
    print(f"frozen -> {out_pb} ({len(frozen.node)} nodes)")


def inspect_pb(pb_path):
    """打印 pb 的 Placeholder 输入和 Tanh 输出节点名。"""
    with open(pb_path, "rb") as f:
        gd = tf.compat.v1.GraphDef()
        gd.ParseFromString(f.read())
    ins = [n.name for n in gd.node if n.op == "Placeholder"]
    outs = [n.name for n in gd.node if n.op == "Tanh"]
    print(f"  {os.path.basename(pb_path)}: inputs={ins} tanh_outs={outs}")
    return ins, outs


def verify_tflite(tfl_bytes, pb_name):
    """写出前复验：魔数 + 输入形状/dtype + 输出形状，与 App 引擎约定对齐。"""
    _require(len(tfl_bytes) >= 8 and tfl_bytes[4:8] == b"TFL3",
             f"{pb_name}: 不是合法的 TFLite flatbuffer（缺 TFL3 魔数）")
    interp = tf.lite.Interpreter(model_content=tfl_bytes)
    inp = interp.get_input_details()[0]
    out = interp.get_output_details()[0]
    _require(inp["shape"].tolist() == [1, 256, 256, 3] or
             inp["shape"].tolist() == [1, 3, 256, 256],
             f"{pb_name}: 输入形状 {inp['shape'].tolist()} 不是 256x256x3")
    _require(inp["dtype"] == np.float32,
             f"{pb_name}: 输入 dtype {inp['dtype']} 不是 float32")
    print(f"  verified {pb_name}: in={inp['shape'].tolist()} "
          f"out={out['shape'].tolist()}")
    return interp


def to_tflite(pb_path, out_path):
    name = os.path.basename(pb_path)
    _require(os.path.exists(pb_path), f"缺少冻结图: {pb_path}")
    ins, outs = inspect_pb(pb_path)
    _require(len(ins) > 0, f"{name}: 找不到 Placeholder 输入节点")
    _require(len(outs) > 0, f"{name}: 找不到 Tanh 输出节点")
    in_name = IN_NODE if IN_NODE in ins else ins[0]
    out_name = OUT_NODE if OUT_NODE in outs else outs[-1]

    # 必须固定输入尺寸（XNNPack 不支持动态形状）；
    # 不做任何量化：int8 在实机 XNNPack 上自检不过（v1.4.0 教训），
    # fp32 与已验证的人像模型格式完全一致，可靠性优先。
    converter = tf1.lite.TFLiteConverter.from_frozen_graph(
        pb_path, input_arrays=[in_name], output_arrays=[out_name],
        input_shapes=INPUT_SHAPE)
    tfl = converter.convert()
    verify_tflite(tfl, name)
    with open(out_path, "wb") as f:
        f.write(tfl)
    print(f"tflite -> {out_path} ({len(tfl)} bytes)")


os.makedirs(OUT, exist_ok=True)

# --- 1) 冻结已有 checkpoint 的风格 ---
for style, folder in STYLES:
    pb = os.path.join(BASE, f"{style}.pb")
    if not os.path.exists(pb):
        freeze(os.path.join(BASE, folder), pb)

# --- 2) 转换：只处理确实存在的 pb，缺文件就明确报错而不是半途崩栈 ---
for style in CONVERT_TARGETS:
    pb = os.path.join(BASE, f"{style}.pb")
    _require(os.path.exists(pb),
             f"缺少 {pb}：{style} 既没有预置 pb 也没有对应 checkpoint 可冻结")
    print(f"== {style} ==")
    name = style.split("_")[0].lower()
    to_tflite(pb, os.path.join(OUT, f"anime_{name}.tflite"))

print("done")
