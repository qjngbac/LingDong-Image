# 验证三个新风格 TFLite（NHWC [1,512,512,3]，[-1,1]）
import numpy as np
import tensorflow as tf
from PIL import Image

MODELS = {
    "hayao": r"D:\material-zcode\StyleTransfer\app\assets\models\anime_hayao.tflite",
    "paprika": r"D:\material-zcode\StyleTransfer\app\assets\models\anime_paprika.tflite",
    "shinkai": r"D:\material-zcode\StyleTransfer\app\assets\models\anime_shinkai.tflite",
}
img = Image.open(r"D:\material-zcode\StyleTransfer\test\sample.jpg").convert("RGB").resize((512, 512))
x = np.asarray(img, np.float32) / 127.5 - 1.0
luma_in = np.asarray(img.convert("L"), np.float32).ravel()

for name, path in MODELS.items():
    interp = tf.lite.Interpreter(model_path=path)
    # 动态分辨率模型：先 resize 再 allocate
    interp.resize_tensor_input(0, [1, 512, 512, 3])
    interp.allocate_tensors()
    inp, out = interp.get_input_details()[0], interp.get_output_details()[0]
    interp.set_tensor(inp["index"], np.ascontiguousarray(x)[np.newaxis])
    interp.invoke()
    y = interp.get_tensor(out["index"])[0]
    y01 = ((y + 1.0) * 127.5).clip(0, 255).astype(np.uint8)
    corr = np.corrcoef(luma_in, np.asarray(Image.fromarray(y01).convert("L"), np.float32).ravel())[0, 1]
    print(f"[{name}] in={inp['shape']} out range {y.min():.2f}..{y.max():.2f} corr={corr:.3f}")
    Image.fromarray(y01).save(rf"D:\material-zcode\StyleTransfer\test\out_{name}.png")
print("done")
