# 验证自检假设：随机噪声输入 vs 真实照片输入，GAN 输出方差差异
#
# 用法: python test/test_sanity.py [tflite 路径]
# 输入尺寸取自模型自身声明，不再写死 512（线上风格模型是 256，写死会直接 set_tensor 报错）。
import os
import sys

import numpy as np
import tensorflow as tf
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_MODEL = os.path.join(ROOT, "app", "assets", "models",
                            "anime_hayao.tflite")
SAMPLE = os.path.join(ROOT, "test", "sample.jpg")
STD_THRESHOLD = 0.01


def _resize_hint(shape):
    """按模型声明的布局返回 (高, 宽) 与是否 NCHW。"""
    h, w = (shape[2], shape[3]) if shape[1] == 3 else (shape[1], shape[2])
    return int(h), int(w), shape[1] == 3


def _arrange(array_hwc, nchw):
    if not nchw:
        return np.ascontiguousarray(array_hwc)[np.newaxis]
    return np.ascontiguousarray(
        np.transpose(array_hwc, (2, 0, 1)))[np.newaxis]


def main(argv):
    model = argv[1] if len(argv) > 1 else DEFAULT_MODEL
    if not os.path.exists(model):
        print(f"[sanity] 模型不存在: {model}")
        return 2
    interp = tf.lite.Interpreter(model_path=model)
    interp.allocate_tensors()
    inp, out = interp.get_input_details()[0], interp.get_output_details()[0]
    height, width, nchw = _resize_hint(list(inp["shape"]))
    print(f"[sanity] {os.path.basename(model)} 输入={list(inp['shape'])} "
          f"布局={'NCHW' if nchw else 'NHWC'}")

    def run(x, name):
        interp.set_tensor(inp["index"], _arrange(x, nchw))
        interp.invoke()
        y = interp.get_tensor(out["index"])[0]
        std = float(np.std(y))
        print(f"[{name}] 输出std={std:.4f} (阈值 {STD_THRESHOLD}) -> "
              f"{'有内容' if std > STD_THRESHOLD else '接近纯色'}")
        return std

    rng = np.random.default_rng(42)
    noise = rng.uniform(-1, 1, (height, width, 3)).astype(np.float32)
    noise_std = run(noise, "纯随机噪声（当前自检用的）")

    if not os.path.exists(SAMPLE):
        print(f"[sanity] 缺少样例图 {SAMPLE}，只做噪声项检查")
        return 0 if noise_std > STD_THRESHOLD else 1
    base = Image.open(SAMPLE).convert("RGB").resize((width, height))
    if base.info.get("exif"):
        from PIL import ImageOps
        base = ImageOps.exif_transpose(base)
    photo_std = run(np.asarray(base, np.float32) / 127.5 - 1.0,
                    "真实照片（应该用的）")

    gx, gy = np.meshgrid(np.linspace(-1, 1, height),
                         np.linspace(-1, 1, width))
    grad = np.stack([gx, gy, (gx + gy) / 2], axis=-1).astype(np.float32)
    grad_std = run(grad, "平滑渐变")

    # 结论：真实照片必须明显高于噪声/渐变，否则引擎的纯灰自检阈值不可信
    ok = photo_std > STD_THRESHOLD and photo_std >= grad_std
    print(f"[sanity] 结论: {'成立' if ok else '不成立（需要重新评估自检阈值）'}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
