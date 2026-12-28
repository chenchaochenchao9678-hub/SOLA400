# SOLA 400 · 零 Mac 空间占用：云端免费编译 + Windows 直接装进 iPhone

不用在 Mac 上下载几十 GB 的 Xcode！用 GitHub 免费的云端 macOS 机器自动编译出 `SOLA400.ipa`，再在 Windows 上用几十 MB 的 **Sideloadly** 装进 iPhone。

---

## 第一步：把代码传到你的 GitHub 仓库（自动云编译）
1. 登录 https://github.com ，点右上角 `+` → **New repository**，新建一个仓库（名字随便，比如 `SOLA400`，选 **Private 私有** 或 Public 都可以）。
2. 把本文件夹 `SOLA400` 里的所有文件（**注意：一定要包含隐藏文件夹 `.github/workflows/build-ipa.yml`**）推送到这个仓库。
3. 打开仓库顶部的 **Actions** 标签页，会看到 **`Build Unsigned iOS IPA (SOLA 400)`** 正在自动运行（约 2~4 分钟变成绿色对勾 ✅）。
4. 点进这次构建记录，最下方 **Artifacts** 区域点击 **`SOLA400-iOS-IPA`**，下载解压得到 **`SOLA400.ipa`**！

*(注：如果云端构建有任何报错，点开红色日志把报错贴给我，我改好你重新推一下就行！)*

---

## 第二步：在 Windows 上用 Sideloadly 装进 iPhone
1. 在 Windows 下载安装 **Sideloadly**（官网 `https://sideloadly.io`，大约 40MB；如果电脑没装过 iTunes / iCloud，按官网提示装非微软商店版 iTunes 驱动即可）。
2. 用数据线把 iPhone 连上 Windows（手机提示“信任此电脑”点信任）。
3. 打开 Sideloadly：
   - 把 **`SOLA400.ipa`** 拖进左侧 IPA 框；
   - **Apple ID** 填你自己的普通 Apple ID；
   - 点 **Start**（首次会弹窗输一次 Apple ID 密码和 6 位双重验证码，仅用于向苹果申请你本人的 7 天个人调试签名）。
4. 进度条走到 `Done.` 就已经装到你 iPhone 桌面了！

---

## 第三步：iPhone 首次打开信任（仅需一次）
1. iPhone `设置 → 隐私与安全性 → 开发者模式` → 开启（如已开跳过）。
2. iPhone `设置 → 通用 → VPN与设备管理` → 点你的 Apple ID → 点 **信任**。
3. 回桌面打开 **SOLA 400** 即可直接拍照！

> **关于 7 天续签**：Sideloadly 默认支持 **Wi-Fi 自动续签**（勾选 Sideloadly 里的 `Wi-Fi` 选项，以后电脑和手机在同一 Wi-Fi 时会自动续签，不需要每次插线）；如果想彻底脱离电脑续签，也可以用 **SideStore**。
