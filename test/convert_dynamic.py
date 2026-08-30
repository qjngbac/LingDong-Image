# 试验：AnimeGANv2 转 TFLite 时用动态分辨率 [1,-1,-1,3]，
# 成功的话一个模型文件即可在手机上按 256/512 切换（resizeInputTensor）。
import numpy as np
import tensorflow as tf
from PIL import Image

PB = r"D:\material-zcode\StyleTransfer\test\style_models\Hayao.pb"
OUT = r"D:\material-zcode\StyleTransfer\test\style_models\hayao_dyn.tflite"
IN_NAME = "generator_input"
OUT_NAME = "generator/G_MODEL/out_layer/Tanh"

converter = tf.compat.v1.lite.TFLiteConverter.from_frozen_graph(
    PB, input_arrays=[IN_NAME], output_arrays=[OUT_NAME])
# 不传 input_shapes：冻结图本身是动态尺寸 (1,None,None,3)，直接继承
converter.optimizations = [tf.lite.Optimize.DEFAULT]
converter.target_spec.supported_types = [tf.float16]
tfl = converter.convert()
with open(OUT, "wb") as f:
    f.write(tfl)
print(f"dynamic tflite: {len(tfl)} bytes")

# 512 和 256 两个分辨率分别验证
img = Image.open(r"D:\material-zcode\StyleTransfer\test\sample.jpg").convert("RGB")
luma_src = np.asarray(img.convert("L"), np.float32)
for res in (512, 256):
    interp = tf.lite.Interpreter(model_path=OUT)
    interp.resize_tensor_input(0, [1, res, res, 3])
    interp.allocate_tensors()
    x = np.asarray(img.resize((res, res)), np.float32) / 127.5 - 1.0
    interp.set_tensor(0, np.ascontiguousarray(x)[np.newaxis])
    interp.invoke()
    y = interp.get_tensor(interp.get_output_details()[0]["index"])[0]
    y01 = ((y + 1.0) * 127.5).clip(0, 255).astype(np.uint8)
    luma_in = np.asarray(img.resize((res, res)).convert("L"), np.float32).ravel()
    corr = np.corrcoef(luma_in, np.asarray(Image.fromarray(y01).convert("L"), np.float32).ravel())[0, 1]
    print(f"[{res}] out range {y.min():.2f}..{y.max():.2f} corr={corr:.3f}")
    if res == 256:
        Image.fromarray(y01).save(r"D:\material-zcode\StyleTransfer\test\out_hayao_256.png")
print("done")
