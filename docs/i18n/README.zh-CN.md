<div align="center">

<img src="../images/logo-mark.png" alt="Glance 图标" width="96" height="96" />

# Glance

**你的 Android，原生融入 Mac。**

一款基于 SwiftUI 与 Metal 构建的原生 macOS 应用，支持零依赖、120 Hz 无边框投屏、超低延迟键鼠控制、Opus 音频转发、离线 OCR 识别以及拖放文件传输，通过 **USB-C** 或 **Wi-Fi** 即可畅连**任意 Android 手机或平板**。

![macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-0A84FF?style=flat-square&logo=apple&logoColor=white)
![Universal Binary](https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-1F6FEB?style=flat-square)
![Swift 5.10](https://img.shields.io/badge/Swift-5.10%20%7C%20Metal%20%7C%20CoreAudio-F05138?style=flat-square&logo=swift&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-2EA043?style=flat-square)

<br />

[English](../../README.md) · [العربية](README.ar.md) · [Türkçe](README.tr.md) · **简体中文** · [Русский](README.ru.md) · [Українська](README.uk.md) · [Español](README.es.md) · [Deutsch](README.de.md)

<br />

<img src="../images/hero.png" alt="Glance 主界面展示" width="100%" />

</div>

---

## 为什么选择 Glance？

- **零外部依赖** — 将通用版 `adb` 与 `scrcpy-server` 直接内置在 `Glance.app` 中。无需 Homebrew、无需终端命令，也无需在 Android 手机上安装任何应用。
- **原生 120 Hz Metal NV12 渲染管线** — 硬件级 `VTDecompressionSession` 解码直通双缓冲 `CVDisplayLink` 同步 Metal 渲染器，并辅以精细的 5 抽头 GPU 对比度自适应锐化（CAS）。
- **近乎零延迟的 USB-C 与智能 Wi-Fi 视频平滑** — 点击、拖动、打字与滚动时瞬时 `0 ms` 响应（`latency=1, max-bframes=0, complexity=0`），并可将较慢的无线调试 TLS（`~4.5 Mbps`）自动升级至高速直连 Wi-Fi TCP（`30+ Mbps`）。
- **原生 MacBook 音频转发（`Android → Mac`）** — 通过 Apple `AudioToolbox` 进行 48 kHz 立体声 Opus 解码，结合自适应抖动缓冲、无感音高分数重采样与 `2.67 ms` CoreAudio HAL 调优。可自由选择**仅 Mac**、**双端**或**手机**输出。
- **无边框贴边悬浮窗口** — 默认以无边框模式打开，自适应各种直板机、折叠屏与平板屏幕比例，提供六档预设尺寸（`S / M / L / XL / 2XL / 3XL`），支持固定顶部栏（`⌥⌘P`）与顶部边缘自由拖动。
- **内置效率工具套件** — 离线 Apple Vision **实时屏幕 OCR**（`⇧⌘T`，自动提取 6 位 2FA/OTP 验证码）、**键入 Mac 剪贴板**（`⌥⌘V`，轻松绕过禁止粘贴的银行类应用）、**快速应用启动器**（`⌘K`）、**熄屏投屏与轻触自动唤醒**（`⌥⌘O`）、**拖放文件传输与 `.apk` 安装**、**一键获取最新相机照片**以及**零重编码 MP4 + AAC 录屏**（`⇧⌘E`）。
- **8 种语言 + 完整阿拉伯语 RTL 支持** — 直接在**设置 → 语言**或**设备 → 语言**中即时切换 **English、العربية、Türkçe、简体中文、Русский、Українська、Español 和 Deutsch**，无需重启应用。
- **100% 本地运行与隐私保护** — 无需账号、无云端中转、零遥测数据。所有数据仅在你的 Android 设备与 Mac 之间本地直连传输。

<div align="center">
  <img src="../images/features-overview.png" alt="Glance 核心功能一览" width="100%" />
</div>

---

## 下载与安装 (macOS 14+)

1. 打开 **[Releases](https://github.com/hamdan1998/glance/releases/latest)** 页面并下载 **`Glance-v1.2.1-macOS-universal.dmg`**（原生同时支持 **Apple 芯片 M1–M4** 与 **Intel Mac**）。
2. 双击 `.dmg` 镜像，将 **Glance** 拖入 **应用程序（Applications）** 文件夹。
3. 从“应用程序”或“聚焦搜索”启动 **Glance**。

<div align="center">
  <img src="../images/guide-4-macos-install.png" alt="macOS 安装与首次启动指南" width="100%" />
</div>

> [!NOTE]
> **首次启动 macOS 门禁（Gatekeeper）提示**：Glance 是一款独立开源应用，采用本地临时签名（未使用付费 Apple 开发者证书公证）。首次打开时，macOS 可能会提示 *“Apple 无法验证 Glance”*。请点击**完成**，然后打开**系统设置 → 隐私与安全性**，向下滚动并点击**仍要打开**，或者在终端运行：
> ```bash
> xattr -dr com.apple.quarantine /Applications/Glance.app
> ```
> 每个发布版本均附带 `SHA256SUMS.txt`，方便你在启动前校验安装包完整性。

---

## 首次 Android 设置（2 分钟内完成）

Glance 兼容**任意 Android 11+ 设备**（三星 Galaxy、Google Pixel、一加、小米 / Redmi / POCO、Nothing、摩托罗拉、索尼、各类折叠屏及平板）。只需一次性开启 Android 系统自带的调试开关，手机端无需安装任何 App。

### 第 1 步 — 解锁开发者选项

<div align="center">
  <img src="../images/guide-1-dev-options.png" alt="第 1 步：解锁 Android 开发者选项" width="100%" />
</div>

| 品牌 | 连续点按 7 次的准确路径 |
|---|---|
| **三星 Galaxy (One UI)** | `设置` → `关于手机` → `软件信息` → 连续点按 **`版本号`** 7 次 |
| **Google Pixel / 原生 Android** | `设置` → `关于手机` → 向下滚动 → 连续点按 **`版本号`** 7 次 |
| **小米 / Redmi / POCO (澎湃 OS / MIUI)** | `设置` → `我的设备` / `关于手机` → 连续点按 **`OS 版本`**（或 **`MIUI 版本`**）7 次 |
| **一加 / OPPO / 真我 Realme** | `设置` → `关于本机` → `版本信息` → 连续点按 **`版本号`** 7 次 |
| **Nothing / 摩托罗拉 / 索尼** | `设置` → `关于手机` → 连续点按 **`版本号`** 7 次 |

---

### 第 2 步 — 开启 USB 调试并通过 USB-C 连接

<div align="center">
  <img src="../images/guide-2-usb-debugging.png" alt="第 2 步：开启 USB 调试并连接设备" width="100%" />
</div>

1. 打开 **`设置` → `开发者选项`**（Pixel / 原生 Android 为 `设置` → `系统` → `开发者选项`）。
2. 开启 **`USB 调试`** 并点按**确定**。
   - **小米 / Redmi / POCO 用户**：请同时开启其正下方的 **`USB 调试（安全设置）`**，以允许鼠标点击与键盘输入。
3. 使用**支持数据传输的 USB-C 数据线**将 Android 设备连接至 Mac（仅充电线无法识别）。
4. 在手机弹出的授权窗口中，勾选 **`一律允许使用这台计算机进行调试`** 并点按**允许**。
5. Glance 会自动检测到你的手机 — 点击**立即投屏**（或通过 USB 自动连接直接启动投屏！）。

---

### 第 3 步 — 通过 Wi-Fi 无线连接（可选）

<div align="center">
  <img src="../images/guide-3-wireless-wifi.png" alt="第 3 步：无线 Wi-Fi 设置" width="100%" />
</div>

- **最快捷方式（一键 USB 转 Wi-Fi）**：当手机与 Mac 连接在同一 Wi-Fi 网络且通过 USB-C 连接时，点击**切换 Wi-Fi**（或顶部栏的 Wi-Fi 图标）。Glance 将开启高速直连 Wi-Fi TCP、保存设备 IP，随后即可拔掉数据线。
- **免数据线配对（Android 11+，无需任何数据线）**：
  1. 在手机上进入 **`设置` → `开发者选项` → `无线调试`** 并开启开关。
  2. 点按 **`无线调试`** → **`使用配对码配对设备`**。
  3. 在 Glance 中按 **`⇧⌘W`**（或点击 **Wi-Fi 图标**），切换至**免数据线配对**标签页，输入配对 `IP:端口` 与 6 位配对码，然后点击**配对设备**。
  4. 输入无线调试主界面的 `IP:端口`（或直接点击自动发现的 mDNS 条目），点击**投屏**即可。

> 需要各品牌详细说明或 Wi-Fi 调优技巧？请查看完整的 **[设置与故障排除指南](../SETUP.md)**。

---

## 操作方式与键盘快捷键

- **触控板双指滚动**：轴向锁定 1:1 电容触控滑动（有效避免在 Instagram Reels 上误触横向翻页，或在 TikTok 上连续跳过多条视频）。
- **触控板双指捏合缩放**：在相册、地图和浏览器中实现丝滑的双指多点触控缩放。
- **移动悬浮窗口**：按住 FPS 与电量栏上方的空白区域（或状态胶囊本身）即可向任意方向自由拖动窗口。
- **拖放传输与安装**：将任意照片、视频、PDF 或 `.apk` 直接拖放到投屏画面上，即可即时传输（自动归档至 Android 相册）或直接安装 APK。

| 快捷键 | 功能 |
|---|---|
| `↑` / `↓` *（或 `Page Up` / `Page Down`）* | 在任意 Android 应用、信息流、Reels 或 TikTok 中平滑垂直滚动（`⌥↑`/`⌥↓` 移动文本光标） |
| 右键单击 / `Esc` | Android 返回 / 唤醒屏幕 |
| `⌘+` / `⌘-` / `⌘0` | 放大 / 缩小 / 重置为 `2XL` 尺寸（`S / M / L / XL / 2XL / 3XL`） |
| `⌥⌘P` | 固定 / 取消固定顶部栏与实时 FPS 显示 |
| `⌘K` | 快速应用启动器（搜索并启动已安装的 Android 应用） |
| `⇧⌘T` | 实时离线屏幕 OCR（复制屏幕文本，或自动提取 6 位 2FA/OTP 验证码） |
| `⌥⌘V` | 以键盘击键方式键入 Mac 剪贴板（适用于禁止粘贴的应用） |
| `⇧⌘M` | 静音 / 取消静音 MacBook 转发音频 |
| `⇧⌘E` | 开始 / 停止零重编码 MP4 + AAC 录屏（保存至 `~/Movies/Glance`） |
| `⇧⌘U` | 向 Android 发送文件或安装 `.apk`（保存至 `/sdcard/Download/Glance`） |
| `⇧⌘S` | 截取无损 PNG 截屏（复制到剪贴板并保存至 `~/Pictures/Glance`） |
| `⌥⌘O` | 关闭 / 点亮手机物理屏幕（实际触碰手机屏幕时可瞬时自动唤醒！） |
| `⌘N` / `⇧⌘N` | 展开通知栏 / 展开快捷设置 |
| `⌘V` / `⌘C` / `⌘X` | 从 Mac 粘贴 / 从 Android 复制或剪切 |
| `⌘R` | 旋转屏幕 |
| `⇧⌘W` | 打开无线 Wi-Fi 设置 |
| `⌘.` | 断开当前投屏连接 |

---

## 常见问题快速排查

<details>
<summary><strong>插入 USB-C 后未检测到手机</strong></summary>

- 请确认使用的是**支持数据传输的 USB-C 数据线**（许多充电线缺少数据线芯）。
- 检查 Android **开发者选项**中的 **`USB 调试`** 是否已开启。
- 解锁手机屏幕，在 *“允许 USB 调试吗？”* 弹窗中点按**允许**（如不小心错过弹窗，请在开发者选项中点按**撤销 USB 调试授权**后重新插拔）。
- 部分机型需将通知栏中的 USB 连接模式从 *仅充电* 切换为 **传输文件 (MTP)**。

</details>

<details>
<summary><strong>在小米 / Redmi / POCO 上无法响应鼠标点击或滚动</strong></summary>

小米澎湃 OS / MIUI 默认拦截模拟触控输入。请前往**设置 → 开发者选项**，开启 **`USB 调试（安全设置）`**（位于 *USB 调试* 正下方），然后重新连接即可。

</details>

<details>
<summary><strong>Wi-Fi 投屏比 USB-C 略有延迟</strong></summary>

- 请将 Mac 与 Android 设备同时连接到 **5 GHz 或 6 GHz Wi-Fi**（尽量避免 2.4 GHz 频段）。
- 在**设置 → 视频平滑**中，可尝试 **`即时 (0ms)`** 以获得零缓冲画面（实时生效无需重连），或保留默认的 **`响应优先`**（交互时 `0 ms` 零延迟，播放视频时自动平滑）。
- 如果设备标签显示为 `Wi-Fi TLS`，请点击顶部栏的 **⚡ 加速** 图标升级至 `Wi-Fi 极速`（直连 TCP，速度约提升 6×）。

</details>

<details>
<summary><strong>MacBook 没有声音，或声音同时在两台设备播放</strong></summary>

- 音频转发需要 **Android 11+**。
- 请在**设置 → 音频输出**中选择**仅 Mac**（手机自动静音）、**双端**（Mac 与手机扬声器同时播放）或**手机**。
- 注意：部分受 DRM 保护的应用（如 Netflix 或特定银行/通话类应用）会在系统层限制 Android 音频捕获。

</details>

如需更深入的指南与各机型注意事项，请参阅 **[docs/SETUP.md](../SETUP.md)**。

---

## 从源码构建

需要 **macOS 14+** 与 Swift 5.10+（Xcode 或 Apple Command Line Tools）。

```bash
# 1. 克隆仓库
git clone https://github.com/hamdan1998/glance.git
cd glance

# 2. 获取官方 Android Platform Tools (adb) 至 Resources/bin/
./scripts/fetch-tools.sh

# 3. 构建独立签名的 Glance.app（通用二进制 arm64 + x86_64）
./scripts/build-app.sh

# 可选：构建带有拖放至“应用程序”界面的 DMG + ZIP + SHA256SUMS.txt
./scripts/build-dmg.sh

# 运行单元测试
swift test
```

---

## 架构概览

- **`Sources/GlanceCore/`** — 纯 Swift 核心框架：`scrcpy v5.1` 二进制线协议、POSIX `TCP_NODELAY` 套接字、硬件 `VTDecompressionSession` H.264/H.265 NV12 解码器、基于 `CVDisplayLink` 锁定的零拷贝 Metal NV12 + CAS 渲染器与自适应 `VideoFramePacer`、采用 PI 漂移重采样的原生 CoreAudio `AudioToolbox` Opus/AAC/PCM 播放器、轴向锁定 `TrackpadGestureEngine` 与键盘滑动合成器、直通式 `AVAssetWriter` MP4 录屏引擎以及离线 Apple Vision OCR。
- **`Sources/GlanceApp/`** — 原生 macOS SwiftUI 界面：无边框悬浮窗口、顶部边缘可拖动窗口栏、菜单栏常驻伴侣、实时投屏设置、设备工具、快速传输、应用启动器、无线 Wi-Fi 设置以及“关于”面板。
- **`Tests/GlanceCoreTests/`** — 全面的单元测试套件，覆盖二进制线协议序列化、Annex-B/CoreMedia 解码、Metal 着色器编译、触控板/键盘手势物理逻辑、Opus 解码与环形缓冲重采样、OTP OCR 提取、帧率平滑器抖动/延迟保障、物理触控唤醒解析，以及 8 种语言 100% 词条键与占位符校验。

---

## 许可证与致谢

Glance 基于 **[MIT License](../../LICENSE)** 开源发布。

Glance 立足于优秀的开源软件之上 — 完整许可文本请参阅 **[THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md)**：
- **[scrcpy](https://github.com/Genymobile/scrcpy)**（Genymobile，Apache License 2.0）— 高性能 Android 画面采集与控制服务端。
- **[Android SDK Platform Tools (`adb`)](https://developer.android.com/tools/releases/platform-tools)**（Google LLC，Apache License 2.0）。
