# int8 全整数量化试验：质量达标才启用（GAN 生成器对量化敏感，需目检）
import numpy as np
import tensorflow as tf
from PIL import Image

PB = r"D:\material-zcode\StyleTransfer\test\style_models\Hayao.pb"
OUT = r"D:\material-zcode\StyleTransfer\test\style_models\hayao_int8.tflite"
IN_NAME = "generator_input"
OUT_NAME = "generator/G_MODEL/out_layer/Tanh"
SIZE = 512

base = Image.open(r"D:\material-zcode\StyleTransfer\test\sample.jpg").convert("RGB")

def representative_dataset():
    # 用样张的多种变体做校准
    for f in (1.0, 0.7, 1.3):
        im = base.resize((SIZE, SIZE))
        arr = np.asarray(im, np.float32) * f
        arr = (arr.clip(0, 255) / 127.5 - 1.0).astype(np.float32)
        yield [np.ascontiguousarray(arr)[np.newaxis]]

converter = tf1_conv = tf.compat.v1.lite.TFLiteConverter.from_frozen_graph(
    PB, input_arrays=[IN_NAME], output_arrays=[OUT_NAME],
    input_shapes={IN_NAME: [1, SIZE, SIZE, 3]})
converter.optimizations = [tf.lite.Optimize.DEFAULT]
converter.representative_dataset = representative_dataset
converter.target_spec.supported_ops = [tf.lite.OpsSet.TFLITE_BUILTINS_INT8]
converter.inference_input_type = tf.uint8
converter.inference_output_type = tf.uint8
tfl = converter.convert()
with open(OUT, "wb") as f:
    f.write(tfl)
print(f"int8 tflite: {len(tfl)} bytes")

# 验证：uint8 输入输出
interp = tf.lite.Interpreter(model_path=OUT)
interp.allocate_tensors()
inp, out = interp.get_input_details()[0], interp.get_output_details()[0]
print("in:", inp["dtype"], inp["quantization"], "out:", out["dtype"], out["quantization"])
x = np.asarray(base.resize((SIZE, SIZE)), np.uint8)
interp.set_tensor(inp["index"], np.ascontiguousarray(x)[np.newaxis])
interp.invoke()
y = interp.get_tensor(out["index"])[0]
y01 = y.astype(np.uint8)  # uint8 输出即 0-255
luma_in = np.asarray(base.resize((SIZE, SIZE)).convert("L"), np.float32).ravel()
corr = np.corrcoef(luma_in, np.asarray(Image.fromarray(y01).convert("L"), np.float32).ravel())[0, 1]
print(f"corr={corr:.3f}")
Image.fromarray(y01).save(r"D:\material-zcode\StyleTransfer\test\out_hayao_int8.png")
print("done")
