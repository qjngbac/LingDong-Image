# AnimeGANv2 官方风格模型 → TFLite
# 1) checkpoint → 冻结 pb（TF2 compat.v1 会话）
# 2) pb → tflite（固定输入 [1,512,512,3] NHWC，float32 [-1,1]）
import os
import numpy as np
import tensorflow as tf
from PIL import Image

tf1 = tf.compat.v1
tf1.disable_eager_execution()  # meta graph 导入需要图模式

# TF 2.21 移除了 graph_util.convert_variables_to_constants，多路径兜底
try:
    from tensorflow.compat.v1.graph_util import convert_variables_to_constants
except ImportError:
    from tensorflow.python.framework.graph_util_impl import convert_variables_to_constants

BASE = r"D:\material-zcode\StyleTransfer\test\style_models"
OUT = r"D:\material-zcode\StyleTransfer\app\assets\models"
IN_NODE = "generator_input"
OUT_NODE = "generator/G_MODEL/out_layer/Tanh"
INPUT_SHAPE = {"generator_input": [1, 512, 512, 3]}
CALI = r"D:\material-zcode\StyleTransfer\test\sample.jpg"

tf1 = tf.compat.v1
tf1.disable_eager_execution()  # meta graph 导入需要图模式


def freeze(model_folder, out_pb):
    tf1.reset_default_graph()
    checkpoint = tf1.train.get_checkpoint_state(model_folder)
    ckpt = os.path.join(model_folder, checkpoint.model_checkpoint_path)
    saver = tf1.train.import_meta_graph(ckpt + ".meta", clear_devices=True)
    graph = tf1.get_default_graph()
    input_graph_def = graph.as_graph_def()
    with tf1.Session() as sess:
        saver.restore(sess, ckpt)
        frozen = convert_variables_to_constants(
            sess=sess, input_graph_def=input_graph_def,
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


def to_tflite(pb_path, out_path, in_name, out_name):
    # 必须固定输入尺寸：XNNPack delegate 不支持动态形状模型，
    # 动态模型在 Android 上创建解释器直接失败（实机教训 v1.2.1）
    converter = tf1.lite.TFLiteConverter.from_frozen_graph(
        pb_path, input_arrays=[in_name], output_arrays=[out_name],
        input_shapes=INPUT_SHAPE)
    # int8 全整数量化（2.36MB，约为 fp16 一半；质量经目检与相关性验证）
    converter.optimizations = [tf.lite.Optimize.DEFAULT]

    def representative_dataset():
        base = Image.open(CALI).convert("RGB").resize((512, 512))
        for f in (1.0, 0.7, 1.3):
            arr = (np.asarray(base, np.float32) * f).clip(0, 255) / 127.5 - 1.0
            yield [np.ascontiguousarray(arr.astype(np.float32))[np.newaxis]]

    converter.representative_dataset = representative_dataset
    converter.target_spec.supported_ops = [tf.lite.OpsSet.TFLITE_BUILTINS_INT8]
    converter.inference_input_type = tf.uint8
    converter.inference_output_type = tf.uint8
    tfl = converter.convert()
    with open(out_path, "wb") as f:
        f.write(tfl)
    print(f"tflite -> {out_path} ({len(tfl)} bytes)")


os.makedirs(OUT, exist_ok=True)

# --- 1) 冻结 Hayao / Paprika ---
for style, folder in [("Hayao", "hayao_ckpt"), ("Paprika", "paprika_ckpt")]:
    pb = os.path.join(BASE, f"{style}.pb")
    if not os.path.exists(pb):
        freeze(os.path.join(BASE, folder), pb)

# --- 2) 探测各 pb 的输入输出名并转换 ---
for style in ["Hayao", "Paprika", "Shinkai_53"]:
    pb = os.path.join(BASE, f"{style}.pb")
    print(f"== {style} ==")
    ins, outs = inspect_pb(pb)
    in_name = IN_NODE if IN_NODE in ins else ins[0]
    out_name = OUT_NODE if OUT_NODE in outs else outs[-1]
    name = style.split("_")[0].lower()  # hayao / paprika / shinkai
    to_tflite(pb, os.path.join(OUT, f"anime_{name}.tflite"), in_name, out_name)

print("done")
