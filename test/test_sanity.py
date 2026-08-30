# 验证自检假设：随机噪声输入 vs 真实照片输入，GAN 输出方差差异
import numpy as np
import tensorflow as tf
from PIL import Image

MODEL = r"D:\material-zcode\StyleTransfer\app\assets\models\anime_hayao.tflite"
interp = tf.lite.Interpreter(model_path=MODEL)
interp.allocate_tensors()
inp, out = interp.get_input_details()[0], interp.get_output_details()[0]

def run(x, name):
    interp.set_tensor(inp["index"], np.ascontiguousarray(x)[np.newaxis])
    interp.invoke()
    y = interp.get_tensor(out["index"])[0]
    print(f"[{name}] 输出std={y.std():.4f} (自检阈值 0.01) -> {'通过' if y.std() > 0.01 else '不通过'}")

rng = np.random.default_rng(42)
noise = rng.uniform(-1, 1, (512, 512, 3)).astype(np.float32)
run(noise, "纯随机噪声（当前自检用的）")

base = Image.open(r"D:\material-zcode\StyleTransfer\test\sample.jpg").convert("RGB").resize((512, 512))
run(np.asarray(base, np.float32) / 127.5 - 1.0, "真实照片（应该用的）")

# 平滑渐变（备选方案）
gx, gy = np.meshgrid(np.linspace(-1, 1, 512), np.linspace(-1, 1, 512))
grad = np.stack([gx, gy, (gx + gy) / 2], axis=-1).astype(np.float32)
run(grad, "平滑渐变")
