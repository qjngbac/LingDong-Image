# 灵动图片（工程名 StyleTransfer）—— 图片风格转换 App · 最终版

把照片转换成动漫风、复古胶片、素描、水彩、漫画、版画、蓝晒等艺术风格（**画风转换**，非格式转换）。

**定位**：本地个人使用最终版（v1.4.10）。全部处理在手机端离线完成，无服务器、无网络请求、无埋点。

- 技术栈：Flutter 3.44.9 + TFLite（XNNPack/普通 CPU，4 线程 fp32 推理）+ GLSL Fragment Shader
- 打包命名：`灵动图片_v<版本号>_arm64.apk`（同目录附带同名 `.sha256` 校验值），一条命令出包：`bash tools/package.sh`
- 安装包下载：可在 [GitHub Releases](https://github.com/qjngbac/LingDong-Image/releases) 下载预编译安装包 `LingDong-Image_v1.4.10_arm64.apk`。

## 功能清单（v1.4.10）

- **动漫化**：宫崎骏 / 新海诚 / 油画浓彩 / 人像动漫，4 风格按需加载（LRU 缓存 2 个）
- **效果**：柯达暖调 / 褪色旧照 / 黑白胶片 / 青橙电影 / 蓝调夜景 / 素描线稿 / 水彩 / 油画厚涂 / 漫画 / 版画 / 蓝晒（shader 实时预览，强度可调，可与动漫效果叠加）
- **编辑**：裁剪旋转、前后对比滑块、长按看原图、强度滑杆（GPU 实时）、撤销/重做（12 步）、处理中秒数显示
- **批量**：多选 → 统一风格 → 队列处理 → 自动保存
- **作品**：相册式网格（风格角标 + 日期分组）、全屏查看（双指/双击缩放）、分享、继续编辑、删除、清空
- **工程**：90 秒推理硬超时、输出有效性自检、4 个 fp32 模型内置（float16/int8 量化在实机自检不过，已否决）、自适应图标、深色模式

## v1.4.10 更新说明

- **推理引擎稳定化与防挂起**：
  - 修复多 Isolate 响应端口回环死锁导致的假死挂起问题；
  - 引擎自适应识别 NCHW（人像 512）与 NHWC（风格 256）张量布局，归一化统一为 `[-1, 1]`；
  - 增加 90 秒硬超时熔断与 XNNPack 故障自动降级至 CPU 4 线程保护；增加 TFL3 魔数完整性校验。
- **Android 15/16 原生与图片裁剪适配**：
  - 补全 `UCropActivity` 声明，彻底修复裁剪功能闪退（`ActivityNotFoundException`）；
  - 自定义布局适配 Android 16 强制 Edge-to-Edge，修复裁剪页顶部工具栏被系统状态栏/刘海遮挡问题；
  - 补全相机意图包可见性声明（`IMAGE_CAPTURE`），兼容 Android 11+ 系统拍照。
- **着色器渲染与对比视图修复**：
  - 修复 Kuwahara 水彩滤波在混合时丢失动漫图层的 Bug；
  - 修复前后对比滑块（CompareView）在图片黑边区域的拉伸拖影，优化拖拽手势流畅度。
- **交互体验与导出性能**：
  - 纠正强度滑杆撤销/重做记录时机（按下滑块瞬间记录历史快照）；
  - 首页增加 2 秒内“再按一次返回键退出”防误触机制；
  - 高分辨率图像编解码与压缩全量移至后台 Isolate 执行，导出与缩略图生成不再卡顿主线程；
  - 历史作品索引写入改用原子化操作（`.tmp` 写入后原子替换），防止异常断电导致索引损坏；支持保留风格标签的单条删除。
- **打包与工程化**：
  - 一键打包脚本 `package.sh` 自动生成同名 `.sha256` 校验文件；
  - 环境变量脚本 `env.sh` 增加路径有效性自动检测。

## 最终版注意事项

1. **不要再 `flutter upgrade` 或升级依赖**。历次踩坑（AGP 9 × 老插件、XNNPack 不支持动态形状、GPU delegate 死锁）全是"新环境 × 旧依赖"的兼容问题，能跑的版本就是最好的版本。注意 `flutter test` / `pub get` 会顺手重写 `app/pubspec.lock`（本机一次改动了 99 行版本），跑完用 `git checkout app/pubspec.lock` 还原。
2. **保留 `.gradle/` 与 `.pub-cache/`**（约 5GB）：有它们，改代码后重新打包只需几分钟；删了要重新下载大半天。但从移动硬盘复制恢复回来的缓存不受这条保护——实测 `.gradle/caches/9.1.0/transforms` 会被 Gradle 判定"immutable workspace 内容已被修改"而构建失败（超 260 字符路径 + mtime 变化），此时先 `cd app/android && ./gradlew --stop` 并结束残留的 `GradleDaemon`/`KotlinCompileDaemon`，再删 `caches/9.1.0/transforms` 一个目录即可本地重算，`modules-2`（下载物）不用动。
3. **`tflite_flutter` 针对 AGP 9 的本地兼容补丁**：
   因 AGP 9.0.1 / Kotlin 2.3 与老版插件存在兼容冲突，若本地 pub cache 重新下载需补打以下修改：
   - `.pub-cache/.../tflite_flutter-0.11.0/android/build.gradle`：JVM target 统一设为 Java 17，`compileSdk` 改为 36；
   - `app/android/gradle.properties`：添加 `android.uniquePackageNames=false` 关闭重复命名空间检查；
   - `app/android/app/build.gradle.kts`：release 构建关闭 `isMinifyEnabled` 与 `isShrinkResources`。
4. **真机部署**：可在 [Releases](https://github.com/qjngbac/LingDong-Image/releases) 下载 `LingDong-Image_v1.4.10_arm64.apk` 安装，或 USB 连接手机后执行 `cd app && flutter install`。

## 详细文档

完整设计文档（产品需求 / 技术方案 / 环境构建 / 开发计划 / 模型来源与实机踩坑记录 / 问题排查报告）在本地 `docs/` 目录维护，不随本仓库发布。

## 快速开始（本机已验证）

```bash
source tools/env.sh          # 环境变量（含镜像，在其他电脑需按需调整路径）
bash tools/package.sh        # 一键打包 → 工作区根目录
cd app && flutter analyze    # 静态检查
cd app && flutter test       # 单元测试
```
