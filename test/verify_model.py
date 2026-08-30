# 验证 anime_gan_v2.tflite：输入尺寸/类型/归一化范围，输出是否与输入结构相关
import numpy as np
import tensorflow as tf
from PIL import Image

MODEL = r"D:\material-zcode\StyleTransfer\assets\models\anime_gan_v2.tflite"

interp = tf.lite.Interpreter(model_path=MODEL)
interp.allocate_tensors()
inp = interp.get_input_details()[0]
out = interp.get_output_details()[0]
print("input :", inp["shape"], inp["dtype"], "quant:", inp["quantization"])
print("output:", out["shape"], out["dtype"], "quant:", out["quantization"])

H, W = int(inp["shape"][2]), int(inp["shape"][3])  # NCHW: [1,C,H,W]

img = Image.open(r"D:\material-zcode\StyleTransfer\test\sample.jpg").convert("RGB")
img = img.resize((W, H))
x = np.asarray(img, np.float32)

luma_in = np.asarray(img.convert("L"), np.float32).ravel()

def run(norm, name):
    # 模型为 NCHW: [1,3,512,512]
    nchw = np.ascontiguousarray(norm.transpose(2, 0, 1))
    interp.set_tensor(inp["index"], nchw[np.newaxis])
    interp.invoke()
    y = interp.get_tensor(out["index"])[0].transpose(1, 2, 0)  # CHW -> HWC
    raw = y
    y01 = ((y + 1.0) * 127.5).clip(0, 255).astype(np.uint8)
    luma_out = np.asarray(Image.fromarray(y01).convert("L"), np.float32).ravel()
    corr = np.corrcoef(luma_in, luma_out)[0, 1]
    print(f"[{name}] raw out range: {raw.min():.3f} .. {raw.max():.3f}  "
          f"std: {raw.std():.3f}  corr(luma in/out): {corr:.3f}")
    Image.fromarray(y01).save(rf"D:\material-zcode\StyleTransfer\test\out_{name}.png")

run(x / 127.5 - 1.0, "norm_-1_1")
run(x / 255.0, "norm_0_1")
print("done")
