# 推理耗时实测：风格模型 vs 人像模型（PC 基准，只能做相对比较，不等于实机）
#
# 用法: python test/timing_test.py [轮数]
# 单次计时抖动太大（缓存/频率），这里固定预热若干次后取多轮的中位数。
import os
import statistics
import sys
import time

import numpy as np
import tensorflow as tf
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODEL_DIR = os.path.join(ROOT, "app", "assets", "models")
SAMPLE = os.path.join(ROOT, "test", "sample.jpg")
MODELS = ["anime_hayao.tflite", "anime_gan_v2.tflite"]
WARMUP = 2


def bench(path, runs):
    name = os.path.basename(path)
    interp = tf.lite.Interpreter(model_path=path, num_threads=4)
    interp.allocate_tensors()
    inp, out = interp.get_input_details()[0], interp.get_output_details()[0]
    shape = list(inp["shape"])
    if len(shape) != 4 or 3 not in (shape[1], shape[3]):
        print(f"[{name}] 跳过：不支持的输入布局 {shape}")
        return None
    nchw = shape[1] == 3
    h, w = (shape[2], shape[3]) if nchw else (shape[1], shape[2])
    h, w = int(h), int(w)

    x = np.asarray(
        Image.open(SAMPLE).convert("RGB").resize((w, h)), np.float32)
    if inp["dtype"] == np.uint8:
        x = np.clip(x, 0, 255).astype(np.uint8)
    else:
        x = x / 127.5 - 1.0
        if nchw:
            x = np.transpose(x, (2, 0, 1))
    interp.set_tensor(inp["index"], np.ascontiguousarray(x)[np.newaxis])

    for _ in range(WARMUP):
        interp.invoke()
    times = []
    for _ in range(runs):
        t0 = time.perf_counter()
        interp.invoke()
        times.append(time.perf_counter() - t0)
    y = interp.get_tensor(out["index"])
    print(f"[{name}] {w}x{h} {'NCHW' if nchw else 'NHWC'} "
          f"中位数 {statistics.median(times):.2f} 秒 "
          f"(最快 {min(times):.2f} / 最慢 {max(times):.2f}, {runs} 轮), "
          f"输出 std={float(np.std(y)):.3f}")
    return statistics.median(times)


def main(argv):
    runs = int(argv[1]) if len(argv) > 1 else 5
    medians = []
    for name in MODELS:
        path = os.path.join(MODEL_DIR, name)
        if not os.path.exists(path):
            print(f"[timing] 模型不存在: {path}")
            sys.exit(1)
        value = bench(path, runs)
        if value is not None:
            medians.append((name, value))
    for name, value in medians:
        print(f"{name}: {value:.2f} 秒")


if __name__ == "__main__":
    main(sys.argv)
