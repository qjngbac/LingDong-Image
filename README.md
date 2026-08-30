# 灵动图片（工程名 StyleTransfer）—— 图片风格转换 App

把照片转换成动漫风、复古胶片、素描、油画等各种艺术风格（注意：是**画风转换**，不是文件格式转换）。

- **应用名**：灵动图片；打包命名：`灵动图片_v<版本号>_arm64.apk`（如 `灵动图片_v1.1.0_arm64.apk`）

**定位**：本地个人使用，全部处理在手机端完成，**不需要部署服务器**。

- 技术栈：Flutter 3.44.9（Dart 3.12.2）+ TFLite 端侧推理 + GLSL Fragment Shader 滤镜
- 平台：Android 优先（当前开发机为 Windows，无 iOS 构建条件）
- AI 模型：AnimeGANv2 等轻量模型（几 MB～几十 MB，单张 1～3 秒）
- 传统滤镜：LUT 调色 + 胶片颗粒 + 暗角等，GPU 实时预览，不依赖 AI

## 文档导航

| 文档 | 内容 |
|---|---|
| [docs/01-产品需求.md](docs/01-产品需求.md) | 功能列表、MVP 范围、非目标 |
| [docs/02-技术方案.md](docs/02-技术方案.md) | 架构、模型选型、依赖清单、目录结构、风险 |
| [docs/03-环境与构建.md](docs/03-环境与构建.md) | 本机环境（已验证）、环境变量、国内镜像、模拟器、打包 |
| [docs/04-开发计划.md](docs/04-开发计划.md) | 里程碑 M0～M5、验收标准 |
| [docs/05-工具与资源清单.md](docs/05-工具与资源清单.md) | 工具缺口盘点：只缺 IDE 和模型/LUT 资源，其余已就绪 |

## 快速开始（本机已验证的路径）

Git Bash 下：

```bash
export JAVA_HOME="D:\phoneapp\downloads\jdk-17"
export ANDROID_HOME="D:\phoneapp\downloads\android-sdk"
export PUB_CACHE="D:\phoneapp\downloads\pub-cache"
export ANDROID_AVD_HOME="D:\phoneapp\downloads\android-avd"
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
"D:\phoneapp\downloads\flutter\bin\flutter" doctor   # 应全绿（Windows/VS 一项除外）
```

PowerShell 下环境变量的等价写法见 [docs/03-环境与构建.md](docs/03-环境与构建.md)。

> 建议把以上内容写进 Windows 系统环境变量（永久生效），避免每次 export。
> 本机 `flutter doctor` 已验证：Flutter ✓ / Android toolchain ✓（SDK 36、JDK 17、许可已接受）/ Chrome ✓；
> Visual Studio ✗（不做 Windows 桌面端，无影响）；maven.google.com 直连超时（配镜像解决）。

## 当前状态（2026-08-30）

- [x] 环境盘点与可行性确认
- [x] 需求与技术方案文档
- [x] M0：工程骨架（app/ 已建，Gradle 阿里云镜像已配）
- [x] 模型下载与 PC 验证：AnimeGANv2 TFLite（[josephrocca/anime-gan-v2-web](https://github.com/josephrocca/anime-gan-v2-web)，MIT）
  - 实测事实：float32、**NCHW** `[1,3,512,512]`、归一化 `[-1,1]`（验证脚本 `test/verify_model.py`，样张输出见 `test/out_norm_*.png`）
- [x] M1：选图 → 对比 → 保存闭环（image_picker + gal + 本地历史）
- [x] M2：动漫化推理 → **升级为 4 种风格**：宫崎骏 / 新海诚 / 油画浓彩 / 人像动漫（后三个由官方仓库模型本地转换，`test/convert_styles.py`）
- [x] M3：复古滤镜（Flutter fragment shader：调色/伽马/褪色/颗粒/暗角/饱和度，6 个预设，实时预览）
- [x] `flutter analyze` 零问题、单元测试通过
- [x] **构建全部通过**：debug APK + release 分包 APK（arm64 34MB / armeabi 29MB / x86_64 38MB）
- [x] v1.1.0 修复：动漫化输出读取 bug（曾输出全灰"阴影"）、首次保存崩溃（不可变列表）、首页精简、应用改名"灵动图片"、新图标
- [x] v1.2.0 提速与大改版：
  - 推理 GPU delegate 优先 + 校验回退 XNNPACK/4 线程（解决"一张几分钟"）
  - 动漫放大/强度混合全部上 GPU shader，强度滑杆实时丝滑
  - 模型 float16 量化（34.6MB → 21.4MB）
  - 新增：素描线稿、水彩（shader 模式）、批量处理、分享、PNG 导出、长按看原图、历史长按删除、原生解码（EXIF 方向）
  - 自适应图标、一键打包脚本 `tools/package.sh`
- [ ] M4：真机验证与打磨（装到手机实测，见"已知限制"）

## 安装到手机（30 秒）

装 **release 版**（更小更快）：

- 现代手机（arm64）：`app/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`（34 MB）
- 老手机（armeabi-v7a）：`app/build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk`

把 APK 传到手机点击安装即可；或连上 USB（开发者选项 → USB 调试）后：
`source tools/env.sh && cd app && flutter install`。

## 已知限制

1. **本机模拟器跑不起来**：机器没有任何 Hypervisor（`HypervisorPresent=False`），Android Emulator 需要
   AEHD 驱动或 Windows 虚拟机平台，二者安装都需要管理员权限（安装方式见 docs/05）。直接装 APK 到真机最省事。
2. 模型是 FacePortraitV2 变体：人像效果最佳，风景会呈现柔和的"动漫背景"画风（PC 验证样张即风景）。

## 图标

当前图标为 PIL 程序化生成（`test/make_icon.py`，暖橙渐变 + 白色相框山景 + 星光）。
想换更精致的 AI 生成图标，提示词参考：

> App 图标设计，扁平现代风格，圆角方形，暖橙到珊瑚粉的对角渐变背景，中央一个白色极简相框轮廓，
> 相框内是山与太阳的极简白色剪影，右上角一颗四角星闪光，简洁高对比、无文字，适合手机应用图标，1024x1024

拿到 1024px PNG 后运行 `test/make_icon.py` 里同样的尺寸输出流程（或让 ZCode 替换）即可。

