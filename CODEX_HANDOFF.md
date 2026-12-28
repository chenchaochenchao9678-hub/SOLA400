# SOLA 400 — Codex macOS 交接文档 (Technical Handoff Spec)

## 项目背景与已完成工作
本项目是为用户个人自用打造的 iPhone 原生胶片相机与暗房 App（类似 Lumi 400 的工作流：机械感取景 + 实时胶片色彩 + C-41 负片显影动画 + 暗房观片台 + ProRAW/HEIF 硬件直拍 + 自定义 `.cube` 3D LUT 导入）。

在 Windows 阶段，我们已完成：
1. 基于 4 组真实实拍配对（强日光树林、黄昏夕阳、室内橙墙双人像、晴天蓝天樱花）完成了高精度色彩科学标定，生成标准 33×33×33 3D LUT：`SOLA400/Resources/lumi400_fitted.cube`（四场景全图色差 3.5~6.3/255，亚洲肤色实测误差 `0.1/255`）。
2. 将验证通过的 WebGL2 4-pass 物理管线 1:1 移植为了 Apple Metal (`FilmShaders.metal` + `MetalFilmEngine.swift`)。
3. 编写了完整的 SwiftUI 界面、AVFoundation 多摄与 ProRAW 捕捉、本地暗房存储、C-41 显影动画和自定义 `.cube` LUT 导入器。

---

## 请 Codex 在 macOS 上按以下顺序完成检查与收尾

1. **验证编译（零报错）**
   - 先用 `xcrun -sdk iphoneos metal -c SOLA400/Engine/FilmShaders.metal -o /tmp/FilmShaders.air` 验证 Metal 着色器无语法或类型错误。
   - 再用 `xcodebuild -project SOLA400.xcodeproj -target SOLA400 -sdk iphoneos CODE_SIGNING_ALLOWED=NO build` 验证全工程在本地 Xcode 版本下编译通过；如有任何 API 废弃警告、可选值/并发报错或 `.pbxproj` 细节问题，直接修复。
   - 如有必要，补充一个共享 Xcode Scheme（`SOLA400.xcodeproj/xcshareddata/xcschemes/SOLA400.xcscheme`）方便一键运行。

2. **核对硬件相机与 Metal 渲染细节**
   - 检查 `CameraManager.swift` 中 `videoOutput` 与 `photoOutput` 的竖屏方向设置（iOS 17+ `videoRotationAngle = 90` vs iOS 16 `videoOrientation = .portrait`），确保前后摄实时取景与最终拍出的照片方向完全一致且无镜像错误。
   - 检查 `MetalFilmEngine.swift` 的 `FilmUniforms` 字段顺序与字节对齐（`MemoryLayout<FilmUniforms>.stride`）是否与 `FilmShaders.metal` 中 `struct FilmUniforms` 完全一致（特别注意 `SIMD2<Float>` 的 8 字节对齐！）。
   - 检查 `renderStill` 中 `dstTex` 的读取（`storageMode = .shared`）以及 ProRAW `CIRAWFilter` 解码后是否保持原始方向。

3. **真机安装指导与体验优化**
   - 引导用户配置个人 Apple ID 自动签名（修改 `PRODUCT_BUNDLE_IDENTIFIER`）并 `Cmd + R` 部署到真机。
   - 若用户真机实拍反馈任何取景画面方向、曝光手感、焦段倍率或显影动画节奏微调需求，直接迭代修改，**切勿破坏 `AGENTS.md` 中第 3 节列出的色彩科学不变量**。

---

## 特别注意：Swift ↔ Metal `FilmUniforms` 对齐校验提示
在 `FilmShaders.metal` 与 `MetalFilmEngine.swift` 中：
- 前 14 个字段为 14 个 4 字节标量（`8×float + 3×int32 + 1×float + 2×int32 = 56 bytes`，`56 % 8 == 0`），紧接 2 个 `float2`（`SIMD2<Float>`，各 8 字节对齐），总大小恰好 **72 bytes**，Swift 与 Metal 内存布局天然零填充完全对齐！修改 `FilmUniforms` 时请保持 8 字节对齐。
