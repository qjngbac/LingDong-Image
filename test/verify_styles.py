# 验证三个风格 TFLite（App 打包目录里的实际文件）
#
# 用法: python test/verify_styles.py
# 输入尺寸与布局都从模型自身读取，不再写死 256/NHWC——引擎侧是两种布局都支持的
# （app/lib/core/anime_engine.dart），脚本必须同样自适应才不会误判。
import os
import sys

import numpy as np
import tensorflow as tf
from PIL import Image, ImageOps

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODEL_DIR = os.path.join(ROOT, "app", "assets", "models")
SAMPLE = os.path.join(ROOT, "test", "sample.jpg")
OUT_DIR = os.path.join(ROOT, "test")
STYLES = ["hayao", "paprika", "shinkai"]


def _fail(message):
    print(f"[verify_styles] 失败: {message}")
    sys.exit(1)


def _layout(shape):
    if len(shape) == 4 and shape[1] == 3:
        return int(shape[2]), int(shape[3]), True
    if len(shape) == 4 and shape[3] == 3:
        return int(shape[1]), int(shape[2]), False
    _fail(f"不支持的输入布局: {shape}")


def main():
    if not os.path.exists(SAMPLE):
        _fail(f"样例图不存在: {SAMPLE}")
    failed = []
    for name in STYLES:
        path = os.path.join(MODEL_DIR, f"anime_{name}.tflite")
        if not os.path.exists(path):
            failed.append(f"{name}: 模型不存在 {path}")
            continue
        with open(path, "rb") as f:
            if f.read(8)[4:8] != b"TFL3":
                failed.append(f"{name}: 缺 TFL3 魔数，文件可能损坏")
                continue

        interp = tf.lite.Interpreter(model_path=path)
        interp.allocate_tensors()
        inp, out = interp.get_input_details()[0], interp.get_output_details()[0]
        if inp["dtype"] != np.float32:
            failed.append(f"{name}: 输入 dtype {inp['dtype']} 不是 float32")
            continue
        h, w, nchw = _layout(list(inp["shape"]))

        img = Image.open(SAMPLE).convert("RGB").resize((w, h))
        img = ImageOps.exif_transpose(img)
        x = np.asarray(img, np.float32) / 127.5 - 1.0
        if nchw:
            x = np.transpose(x, (2, 0, 1))
        interp.set_tensor(inp["index"], np.ascontiguousarray(x)[np.newaxis])
        interp.invoke()
        y = interp.get_tensor(out["index"])[0]
        if nchw:
            y = y.transpose(1, 2, 0)
        if not np.isfinite(y).all():
            failed.append(f"{name}: 输出含 NaN/Inf")
            continue

        y01 = ((y + 1.0) * 127.5).clip(0, 255).astype(np.uint8)
        luma_in = np.asarray(img.convert("L"), np.float32).ravel()
        luma_out = np.asarray(Image.fromarray(y01).convert("L"),
                              np.float32).ravel()
        corr = float(np.corrcoef(luma_in, luma_out)[0, 1])
        print(f"[{name}] in={list(inp['shape'])} "
              f"({'NCHW' if nchw else 'NHWC'}) "
              f"out range {y.min():.2f}..{y.max():.2f} corr={corr:.3f}")
        if corr < 0:
            failed.append(f"{name}: 结构负相关，通道顺序或归一化区间不对")
            continue
        Image.fromarray(y01).save(os.path.join(OUT_DIR, f"out_{name}.png"))

    if failed:
        for line in failed:
            print(f"[verify_styles] 失败: {line}")
        sys.exit(1)
    print("[verify_styles] 通过")


if __name__ == "__main__":
    main()
