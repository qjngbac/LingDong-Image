# StyleTransfer —— 图片风格转换 App

把照片转换成动漫风、复古胶片、素描、油画等各种艺术风格（注意：是**画风转换**，不是文件格式转换）。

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
- [x] M2：动漫化推理（tflite_flutter 0.11 IsolateInterpreter，NCHW/NHWC 自适应，强度混合不复推理）
- [x] M3：复古滤镜（Flutter fragment shader：调色/伽马/褪色/颗粒/暗角/饱和度，6 个预设，实时预览）
- [x] `flutter analyze` 零问题、单元测试通过
- [x] **构建全部通过**：debug APK + release 分包 APK（arm64 34MB / armeabi 29MB / x86_64 38MB）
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

