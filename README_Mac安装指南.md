# SOLA 400 · Mac Xcode 真机安装指南（3 分钟装进你的 iPhone）

整个工程零第三方依赖，已内置我们四场景实测标定、肤色误差 `0.1/255` 的 **33×33×33 3D 胶片色彩引擎**（`lumi400_fitted.cube`）与完整 Apple Metal 管线。

---

## 第一步：把文件夹拷到 Mac 并打开项目
1. 把整个 `SOLA400` 文件夹拷贝到你的 Mac（例如桌面）。
2. 双击打开 **`SOLA400.xcodeproj`**（会自动用 Mac 上的 Xcode 打开；如尚未安装 Xcode，先在 Mac App Store 免费安装 Xcode）。

## 第二步：选一下你自己的 Apple ID 签名（免费即可）
1. 在 Xcode 左侧点击最顶部的蓝色项目图标 **`SOLA400`**。
2. 中间切到 **`Signing & Capabilities`** 标签页。
3. 勾选 **`Automatically manage signing`**，在 **Team** 下拉菜单里选你的个人 Apple ID（若还没登录，点 `Add Account...` 登录自己的 Apple ID 即可）。
4. 把 **Bundle Identifier** 稍微改成你专属的字符串（例如 `com.你的名字.sola400`，防止冲突）。

## 第三步：插上 iPhone，一键安装运行
1. 用数据线把 iPhone 连到 Mac（iPhone 上如提示“信任此电脑”点信任）。
2. 如果 iPhone 是 iOS 16 及以上，首次真机安装需要在 iPhone `设置 → 隐私与安全性 → 开发者模式` 中打开「开发者模式」（打开后重启一次即可）。
3. 在 Xcode 顶部设备栏选择你的 iPhone，按快捷键 **`Cmd + R`**（或点左上角 `▶` 运行按钮）。
4. 首次安装完若提示“未受信任的开发者”，去 iPhone `设置 → 通用 → VPN与设备管理` 里点一下你的 Apple ID → 点「信任」就能直接打开使用了！

---

## 小贴士
- **想改 App 名字**：在 Xcode 打开 `SOLA400/Info.plist`，把 `CFBundleDisplayName` 里的 `SOLA 400` 改成你喜欢的名字即可。
- **想彻底卸载清理**：在 iPhone 桌面长按图标删除 App，在 Mac 上直接把 `SOLA400` 文件夹拖进废纸篓，零任何残留。
- **以后想更新色彩 LUT**：直接替换 `SOLA400/Resources/lumi400_fitted.cube` 重新 `Cmd + R` 运行即可。
