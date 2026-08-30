# V2 转换器路径：TF1 冻结图 → wrap_function → TFLiteConverterV2
# （与"能用的人像模型"同一条现代转换管线，解决 from_frozen_graph 产物实机挂起问题）
import numpy as np
import tensorflow as tf
from PIL import Image

tf1 = tf.compat.v1

MODELS = {
    "hayao": (r"D:\material-zcode\StyleTransfer\test\style_models\Hayao.pb",
              r"D:\material-zcode\StyleTransfer\app\assets\models\anime_hayao.tflite"),
    "paprika": (r"D:\material-zcode\StyleTransfer\test\style_models\Paprika.pb",
                r"D:\material-zcode\StyleTransfer\app\assets\models\anime_paprika.tflite"),
    "shinkai": (r"D:\material-zcode\StyleTransfer\test\style_models\Shinkai_53.pb",
                r"D:\material-zcode\StyleTransfer\app\assets\models\anime_shinkai.tflite"),
}
IN_NAME = "generator_input:0"
OUT_NAME = "generator/G_MODEL/out_layer/Tanh:0"
RES = 256

base = Image.open(r"D:\material-zcode\StyleTransfer\test\sample.jpg").convert("RGB").resize((RES, RES))
x_real = np.asarray(base, np.float32) / 127.5 - 1.0

for name, (pb, out_path) in MODELS.items():
    with open(pb, "rb") as f:
        gd = tf.compat.v1.GraphDef()
        gd.ParseFromString(f.read())

    def wrapped(x):
        # input_map 把冻结图的真实输入映射到固定形状的函数占位符
        tf1.import_graph_def(gd, name="", input_map={"generator_input:0": x})
        return x.graph.get_tensor_by_name(OUT_NAME)

    func = tf1.wrap_function(wrapped, [tf.TensorSpec([1, RES, RES, 3], tf.float32)])
    converter = tf.lite.TFLiteConverter.from_concrete_functions([func])
    tfl = converter.convert()
    with open(out_path, "wb") as f:
        f.write(tfl)
    print(f"[{name}] tflite {len(tfl)} bytes")

    # 验证
    interp = tf.lite.Interpreter(model_path=out_path)
    interp.allocate_tensors()
    inp, out = interp.get_input_details()[0], interp.get_output_details()[0]
    interp.set_tensor(inp["index"], np.ascontiguousarray(x_real)[np.newaxis])
    interp.invoke()
    y = interp.get_tensor(out["index"])[0]
    y01 = ((y + 1.0) * 127.5).clip(0, 255).astype(np.uint8)
    luma_in = np.asarray(base.convert("L"), np.float32).ravel()
    corr = np.corrcoef(luma_in, np.asarray(Image.fromarray(y01).convert("L"), np.float32).ravel())[0, 1]
    print(f"  corr={corr:.3f}")
    if name == "hayao":
        Image.fromarray(y01).save(r"D:\material-zcode\StyleTransfer\test\out_hayao_v2.png")
print("done")
