# 推理耗时实测：当前 256 风格模型 vs 人像 512 模型（PC 基准）
import time
import numpy as np
import tensorflow as tf
from PIL import Image

def bench(path, res, label, nchw=False):
    interp = tf.lite.Interpreter(model_path=path, num_threads=4)
    interp.allocate_tensors()
    inp, out = interp.get_input_details()[0], interp.get_output_details()[0]
    x = np.asarray(
        Image.open(r"D:\material-zcode\StyleTransfer\test\sample.jpg")
        .convert("RGB").resize((res, res)), np.float32) / 127.5 - 1.0
    if nchw:
        x = np.ascontiguousarray(x.transpose(2, 0, 1))
    interp.set_tensor(inp["index"], x[np.newaxis])
    interp.invoke()  # 预热
    t0 = time.perf_counter()
    interp.invoke()
    t1 = time.perf_counter()
    print(f"[{label}] {res}x{res} 单次推理: {t1-t0:.2f} 秒")

bench(r"D:\material-zcode\StyleTransfer\app\assets\models\anime_hayao.tflite", 256, "宫崎骏 256 NHWC")
bench(r"D:\material-zcode\StyleTransfer\app\assets\models\anime_gan_v2.tflite", 512, "人像 512 NCHW", nchw=True)
print("done")
