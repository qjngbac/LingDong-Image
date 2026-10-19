# 验证 anime_gan_v2.tflite：输入尺寸/类型/归一化范围，输出是否与输入结构相关
#
# 用法: python test/verify_model.py [tflite 路径]
# 默认校验 App 实际打包的那份模型（app/assets/models），不是仓库根目录的副本。
import os
import sys

import numpy as np
import tensorflow as tf
from PIL import Image, ImageOps

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_MODEL = os.path.join(ROOT, "app", "assets", "models",
                            "anime_gan_v2.tflite")
SAMPLE = os.path.join(ROOT, "test", "sample.jpg")


def _fail(message):
    print(f"[verify_model] 失败: {message}")
    sys.exit(1)


def _layout(shape):
    """与 App 引擎一致的布局判定：只认 3 通道的 NCHW / NHWC。"""
    if len(shape) == 4 and shape[1] == 3:
        return int(shape[2]), int(shape[3]), True
    if len(shape) == 4 and shape[3] == 3:
        return int(shape[1]), int(shape[2]), False
    _fail(f"不支持的输入布局: {shape}")


def main(argv):
    model = argv[1] if len(argv) > 1 else DEFAULT_MODEL
    if not os.path.exists(model):
        _fail(f"模型不存在: {model}")
    with open(model, "rb") as f:
        if f.read(8)[4:8] != b"TFL3":
            _fail("不是合法的 TFLite flatbuffer（缺 TFL3 魔数）")

    interp = tf.lite.Interpreter(model_path=model)
    interp.allocate_tensors()
    inp = interp.get_input_details()[0]
    out = interp.get_output_details()[0]
    print("input :", inp["shape"], inp["dtype"], "quant:", inp["quantization"])
    print("output:", out["shape"], out["dtype"], "quant:", out["quantization"])
    if inp["dtype"] != np.float32:
        _fail(f"输入 dtype {inp['dtype']} 不是 float32，App 侧喂的是 fp32")

    h, w, nchw = _layout(list(inp["shape"]))
    if not os.path.exists(SAMPLE):
        _fail(f"样例图不存在: {SAMPLE}")
    img = Image.open(SAMPLE).convert("RGB").resize((w, h))
    img = ImageOps.exif_transpose(img)
    x = np.asarray(img, np.float32)
    luma_in = np.asarray(img.convert("L"), np.float32).ravel()

    interp.set_tensor(inp["index"], _arrange(x / 127.5 - 1.0, nchw))
    interp.invoke()
    y = interp.get_tensor(out["index"])[0]
    if nchw:
        y = y.transpose(1, 2, 0)  # CHW -> HWC
    if not np.isfinite(y).all():
        _fail("输出含 NaN/Inf")
    print(f"[norm [-1,1]] raw out range: {y.min():.3f} .. {y.max():.3f}")
    if y.min() < -1.6 or y.max() > 1.6:
        _fail(f"输出区间 {y.min():.2f}..{y.max():.2f} 明显不是 [-1,1]，"
              "App 侧的反归一化会整体错色")

    y01 = ((y + 1.0) * 127.5).clip(0, 255).astype(np.uint8)
    luma_out = np.asarray(Image.fromarray(y01).convert("L"),
                          np.float32).ravel()
    corr = float(np.corrcoef(luma_in, luma_out)[0, 1])
    print(f"结构相关性 corr={corr:.3f}")
    if corr < 0:
        _fail("输出与输入结构负相关，通道顺序或归一化区间很可能配错")
    print("[verify_model] 通过")
    return 0


def _arrange(array_hwc, nchw):
    if not nchw:
        return np.ascontiguousarray(array_hwc)[np.newaxis]
    return np.ascontiguousarray(np.transpose(array_hwc, (2, 0, 1)))[np.newaxis]


if __name__ == "__main__":
    sys.exit(main(sys.argv))
