<div align="center">

<img src="docs/media/logo.png" width="88" alt="余音 FreeClip 2 图标">

# 余音 Yuyin · FreeClip 2 版

**把你每天本来就戴着的华为 FreeClip 2 耳机，变成一套自托管的个人语音记忆系统。无需买硬件、无需焊接，声音不出本机。**

<a href="https://github.com/dragonestdwolf/yuyin/releases/tag/v0.1"><img alt="Release: v0.1" src="https://img.shields.io/badge/release-v0.1-0f1012?style=flat-square"></a>
<a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-0f1012?style=flat-square"></a>
<img alt="iPhone, iOS 17+" src="https://img.shields.io/badge/iPhone-iOS%2017%2B-0f1012?style=flat-square&logo=apple">
<img alt="服务端：macOS 或 Linux" src="https://img.shields.io/badge/server-macOS%20%7C%20Linux-0f1012?style=flat-square">
<img alt="耳机：HUAWEI FreeClip 2" src="https://img.shields.io/badge/earbuds-HUAWEI%20FreeClip%202-0f1012?style=flat-square">

[快速上手](#快速上手) · [日常使用指南](#日常使用指南) · [同步方式](#同步方式) · [AI 配置](#ai-选项) · [常见问题](#常见问题) · [技术说明](FREECLIP.md) · [English](README.md)

<br>

<table>
  <tr>
    <td align="center"><img src="docs/media/freeclip-demo.gif" width="185" alt="真机交互演示：3D FreeClip 2 开盖、双源进度矩阵、今日与回顾热力日历"></td>
    <td align="center"><img src="docs/media/freeclip-today.png" width="185" alt="今日：项目主题粗筛与全局 Top 5 重点"></td>
    <td align="center"><img src="docs/media/freeclip-review.png" width="185" alt="回顾：空间耦合热力日历与按项目周月报"></td>
    <td align="center"><img src="docs/media/freeclip-pipeline.png" width="185" alt="全部记录：录音与对话紫蓝双源 Bento 进度"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>真机演示</b> · 3D 开盖与交互</sub></td>
    <td align="center"><sub><b>今日</b> · 慢思考 Top 5</sub></td>
    <td align="center"><sub><b>回顾</b> · 热力日历与周月报</sub></td>
    <td align="center"><sub><b>全部记录</b> · 双源进度矩阵</sub></td>
  </tr>
</table>

<sub>以上为内置演示数据界面预览（项目与事件均为虚构，不含任何真实录音或个人信息）。本项目基于 <a href="https://github.com/leemingynng-create/yuyin">leemingynng-create/yuyin</a> 深度重构，围绕 <b>HUAWEI FreeClip 2</b> 打造统一纯黑 20pt 苹果原生界面，支持灵动岛实时状态、快慢双轨蒸馏、慢思考全天 Top 5 重点筛选、空间耦合「回顾」热力日历（按项目生成日/周/月报）、录音与 AI 对话双源 Bento 进度矩阵、服务端异步秒收与 Tailscale / 有线 USB 同步。</sub>

</div>

**余音（Yuyin）** 让你不用再额外挂一枚硬件吊坠：戴着日常的 **华为 FreeClip 2**，随口说出的想法、设计决策、待办和对话，经由 iPhone 实时压缩缓存，自动同步到**你自己的 Mac 或 Linux 电脑**；电脑在本地完成语音转写与声纹识别，再按你的选择交给 AI 整理成「今日」叙事时间线与「灵感」卡片。

> [!NOTE]
> 不需要买开发板、不需要焊接、不需要 3D 打印外壳。照着下面步骤安装如果遇到卡点，欢迎直接[提交 Issue](https://github.com/dragonestdwolf/yuyin/issues/new/choose)。

## 核心特性

- **零额外硬件，直接用 FreeClip 2。** 通过 iPhone 蓝牙 HFP 持续采集，手机端实时编码为 10 ms Opus 音频（每小时约 10.4 MB），断网离线缓存不丢句；同时保留右上角音源切换，仍兼容原版余音吊坠。
- **来电 / 听歌自动暂停与续录。** 接电话、听歌、刷视频时立即安全暂停并封存当前分段（绝不误录通话），结束后自动检测并恢复录音；摘下耳机或蓝牙断开直接停止，绝不静默切回手机麦克风。
- **纯黑苹果原生界面 + 三维耳机盒 + 桌面小组件。** 统一为「录音 / 今日 / 灵感 / 设置」四栏深色原生风格；31 帧写实 FreeClip 2 耳机盒点击开盖即录，配轻柔耳内提示音；桌面小组件实时显示开合状态、计时与电量。
- **声音不出本机。** 语音转写（Qwen3-ASR + SenseVoice）与声纹识别（3D-Speaker）全部基于 [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) 在你的 Mac / Linux 本机运行，无需注册账号。
- **三种同步方式。** 支持家里局域网 Wi-Fi 自动同步、出门 Tailscale 远程同步，以及**有线 USB 本地加密隧道**（公共 Wi-Fi 或不想开放局域网端口时插线直传）。
- **AI 完全可选、模型自定。** 可选完全不用 AI（纯本地转写与回听），或接入 DeepSeek / OpenAI 兼容接口 / Claude / 本地 [Ollama](https://ollama.com)。只有整理好的文字会发给 AI，原始声音永远留在本机。

## 工作原理

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/media/architecture-zh-dark.svg">
    <img src="docs/media/architecture-zh-light.svg" width="480" alt="HUAWEI FreeClip 2 经蓝牙 HFP 到 iPhone App 实时 Opus 编码，通过 Wi-Fi、有线 USB 或 Tailscale 传到你家里的服务端和本地转写服务，可选地只把文字发给你选的 AI">
  </picture>
</p>

1. **FreeClip 2 → iPhone**：耳机通过蓝牙 HFP 持续收音，iPhone 实时编码并每 10 秒存成一个离线小包，等电脑确认收到后才清理。
2. **iPhone → 本地服务端**：通过局域网 Wi-Fi、有线 USB 或 Tailscale 自动上传音频，同时附带可选的地点、运动、日历上下文。
3. **本地转写与识别**：电脑端自动按停顿切句、用 Qwen3-ASR + SenseVoice 转成文字，并用你的声纹区分「我」和「别人」。
4. **可选 AI 整理**：把一天的分段文字提炼成「今日」叙事卡片与「灵感」收藏，原始音频不出本机。

## 你需要准备什么

| 项目 | 要求 | 说明 |
|---|---|---|
| **耳机** | **HUAWEI FreeClip 2**（已配对到 iPhone） | 改过自定义蓝牙名也能直接识别。其他支持蓝牙 HFP 的耳机也能录音，但三维耳机盒与 BLE 电量读取专为 FreeClip 2 适配。 |
| **iPhone** | iOS 17 及以上 | 需用 Mac 上的 Xcode 自签安装（免费 Apple ID 即可）。 |
| **电脑（服务端）** | Mac（推荐 Apple 芯片，最低 8 GB / 推荐 16 GB 内存）或 Linux（Debian / Ubuntu，带 systemd） | 首次运行会下载约 1.3 GB 本地语音模型，之后可完全离线转写。 |
| **可选** | 大模型 API（或本地 Ollama）；Apple Watch | 大模型用于生成今日总结与灵感；Apple Watch 用于补充心率与睡眠上下文。 |

---

## 快速上手

整个过程分三步，约 15 分钟即可跑通。

### 第一步：部署电脑端服务（约 10 分钟）

```sh
git clone https://github.com/dragonestdwolf/yuyin.git && cd yuyin
./setup.sh
```

> 全新的 Debian / Ubuntu 请先安装基础依赖：`sudo apt install -y git python3-venv libopus0 bzip2 curl`

`./setup.sh` 会自动完成：创建独立 Python 虚拟环境（`.venv`）→ 下载约 1.3 GB 本地转写模型 → 交互配置语言、数据目录与 AI 选项（写入 `server/.env`，不进仓库）→ 注册开机后台服务（Mac 为 launchd，Linux 为 systemd：`yuyin-server` 端口 `4450`，`yuyin-asr` 端口 `127.0.0.1:4411`）→ 最后在终端打印一个**配对二维码**。

- 想跳过问答先用默认配置（不开 AI）：`./setup.sh --yes`
- 检查服务和模型是否全部正常：

```sh
.venv/bin/python server/yuyin_server.py doctor
```

### 第二步：编译并安装 iPhone App（约 5 分钟）

在 Mac 上确保已安装 [Xcode](https://apps.apple.com/app/xcode/id497799835) 并登录你的 Apple ID，然后运行：

```sh
cd app/ios && ./configure.sh
```

脚本会自动检测你的 Apple Team ID、生成私有的 `Config.xcconfig`（已忽略不进仓库）并打开 Xcode。

- 如果免费 Apple ID 无法签 HealthKit 权限，请改用：`./configure.sh --no-health`。
- 在 Xcode 顶部选择你的 iPhone，点击 **▶** 编译安装。
- 首次装到真机需要做三步系统确认：
  1. iPhone 打开 **设置 → 隐私与安全性 → 开发者模式**（首次开启会重启一次）。
  2. iPhone 打开 **设置 → 通用 → VPN 与设备管理**，信任你的开发者账号。
  3. 用 iPhone 相机扫描第一步终端打印的二维码，点「在余音中打开」完成配对。

> **想先体验界面再搭服务？** 安装好 App 后，进入 **设置 → 浏览演示数据**，即可完整预览三维耳机盒、今日时间流与灵感页。

### 第三步：戴上 FreeClip 2 开始录音

1. 戴好 **FreeClip 2**，确认蓝牙已连上 iPhone。
2. 打开余音，进入 **录音** 页，点击画面中央的 **三维耳机盒**（或底部「开始录音」按钮）。
3. 首次使用会弹出蓝牙麦克风列表，点选你的 FreeClip 2（自定义名字也可以），之后会自动记住。
4. 耳机内响起一声轻提示音，三维耳机盒打开，计时开始跳动——已经开始录音了。

---

## 日常使用指南

### 1. 录一次「我的声音」（区分我和别人）
如果不录声纹，所有识别出来的对话默认都会显示为「别人」。
录完几句清晰原话并同步到电脑后，打开 **设置 → 我的声音 → 从最近的话里挑**，选出 3 句以上你自己说的清晰句子即可完成声纹建档。之后新录音会自动标注「我 / 别人」。

### 2. 开启上下文让一天自动分段
默认只有纯对话时，服务端会在连续停顿超过 20 分钟后才切段。
建议在 **设置 → 其他数据来源** 中打开 **位置、运动、日历**，服务端就会按地点变化、通勤/步行状态和日程标题，把一整天自然切分成多段清晰摘要。

### 3. 来电、听歌与摘下耳机
- **听歌 / 看视频 / 接电话**：正常使用即可。余音会自动暂停并把当前录音安全封存（绝不录通话内容），等你挂断电话或暂停播放后自动恢复采集。
- **摘下耳机 / 放回充电盒**：蓝牙 HFP 断开后立即停止录音，**绝不会**静默切换到 iPhone 机身麦克风。

### 4. 添加桌面小组件
长按 iPhone 主屏幕空白处 → 点左上角 **+** → 搜索「余音」，可添加小号或中号小组件，在桌面一眼看到耳机盒开合状态、实时录音时长与耳机电量。

### 5. 关于 iPhone 端 FreeClip 2 电量显示
iOS 并未向第三方 App 开放读取系统蓝牙耳机电量的公开 API，FreeClip 2 也不暴露标准 `180F` 电池服务。本版采用无感共享读取方案：
- 当系统存在华为「智慧音频」建立的共享 BLE 连接时，余音自动监听 `FD21` 明文电量帧（CRC16-XMODEM 校验），精确显示整体、左耳、右耳与充电盒电量。
- 耳机音频保持在线时，首页与小组件会稳妥保留最近 30 分钟内的真实读数；后台没有共享连接时**不会**反复盲目重连，避免无谓消耗蓝牙电量；耳机真正断开后立即清空。

---

## 同步方式

| 方式 | 适用场景 | 说明 |
|---|---|---|
| **局域网 Wi-Fi（默认）** | 家里或同一 Wi-Fi 下 | 扫码配对后自动后台上传，无需额外操作。 |
| **有线 USB 本地隧道** | 公共 Wi-Fi、公司内网，或不想开放局域网端口 | 服务端设置 `YUYIN_BIND=127.0.0.1` 仅监听本机，插上数据线后在 Mac 运行：<br>`.venv/bin/python tools/usb_sync.py <iPhone-UDID> <32字节密钥文件>`<br>手机回到前台或点击「重新同步」会自动重建隧道上传。 |
| **出门远程同步（Tailscale）** | 外出用蜂窝流量随时同步 | 电脑和手机都装好 [Tailscale](https://tailscale.com)，运行：<br>`.venv/bin/python server/yuyin_server.py pair http://<电脑Tailscale地址>:4450`<br>扫码加入备用地址即可，App 会自动挑能连上的地址。 |

<details>
<summary><b>服务端常用维护命令（日志、升级、防睡眠、网页后台）</b></summary>

<br>

| 操作 | 怎么做 |
|---|---|
| 查看日志 | Mac：`~/yuyin-data/logs/`；Linux：`journalctl --user -u yuyin-server -f` |
| 防止 Mac 睡眠断联 | 系统设置 → 能耗 / 电池 → 开启「防止自动睡眠」 |
| Linux 登出后保持运行 | `loginctl enable-linger $USER` |
| 升级代码 | `git pull && ./setup.sh`（会保留原有配置） |
| 备份数据 | 备份整个数据目录（默认 `~/yuyin-data`），含数据库、音频与令牌 |
| 重新生成配对码 | `.venv/bin/python server/yuyin_server.py pair`（60 分钟内有效） |
| 网页数据后台 | 浏览器打开 `http://<电脑地址>:4450/admin`，可核对转写与标注场景 |

</details>

---

## AI 选项

在 `./setup.sh` 中配置，保存在 `server/.env`（权限 `600`，不进仓库）。**语音转写永远在本机完成**，下面只决定「谁来写今日总结和灵感」。

| `YUYIN_LLM_PROVIDER` | 需要配置 | 说明 |
|---|---|---|
| `none`（默认） | 无需配置 | 保留完整本地转写、时间线、说话人标注与原声回听；不生成 AI 总结。 |
| `openai` | `YUYIN_LLM_URL`、`YUYIN_LLM_KEY`、`YUYIN_LLM_MODEL` | 任意 OpenAI 兼容接口：DeepSeek、火山方舟、OpenAI，或本机 [Ollama](https://ollama.com)（100% 离线）。 |
| `anthropic` | `ANTHROPIC_API_KEY` | Claude API，可在 `YUYIN_LLM_MODEL` 指定模型。 |
| `claude-cli` | 本机已登录的 Claude Code | 通过 `claude -p` 复用现有订阅。 |

---

## 实测数据与已知边界

- **流量与存储**：真机 66 分钟连续 FreeClip 2 录音实测（397 个分包，0 丢帧），平均码率 **24.3 kbps ≈ 10.4 MB/小时 ≈ 83 MB/天（按 8 小时算）**。原始音频默认保留 30 天（可在「设置 → 原始录音保留时间」调整）。
- **本地转写速度**：完整继承原版 SenseVoice + Qwen3-ASR 0.6B 混合策略，在 Apple M3（16 GB）Mac 上本机流畅运行。
- **已知边界**：
  - 目前仅支持 iPhone，且需使用 Xcode 自签安装（无 App Store 版；免费 Apple ID 每 7 天需重签一次，付费开发者账号有效期为一年）。
  - FreeClip 2 实时电量刷新依赖系统共享 BLE 连接（如华为「智慧音频」），无该连接时不影响正常录音，但不会在后台激进重连。
  - 网页后台 `/admin` 当前仅支持中文。

---

## 隐私与安全

- 所有音频、转写文本和上下文数据仅保存在你的本地目录（默认 `~/yuyin-data`，权限 `700`）。
- 手机端每次请求均校验独立令牌，通过一次性配对码签发，可随时吊销。
- 敏感配置（`server/.env`、`app/ios/Config.xcconfig`、数据库、日志）全部在 `.gitignore` 中严格隔离。
- **合规提醒**：在部分地区录制他人语音可能需要对方同意。余音面向个人记忆整理，请在合法合规的场合使用。

安全漏洞报告请见 [SECURITY.md](SECURITY.md)。

---

## 常见问题

<details>
<summary><b>除了 FreeClip 2，其他蓝牙耳机能用吗？</b></summary>

<br>

录音可以。只要耳机在 iOS 上支持蓝牙 HFP 通话麦克风，首次开始录音时就能在列表里选中使用。三维耳机盒动画和 `FD21` BLE 电量解析是专门为华为 FreeClip 2 定制的。

</details>

<details>
<summary><b>耳机断连或放回盒子后，会不会偷偷切到手机麦克风继续录？</b></summary>

<br>

不会。`Headset.swift` 会逐帧核对当前音频路由必须是你选定的那副 `.bluetoothHFP` 耳机，一旦断开或路由变化立即停止并封存尾包，绝不静默切回手机麦克风。

</details>

<details>
<summary><b>为什么识别结果里全是「别人」？或者录了两个小时只总结成了一段？</b></summary>

<br>

- **全是「别人」**：还没有录入声纹。进入 **设置 → 我的声音** 挑 3 句以上你自己说的清晰原话即可。
- **只总结成一段**：打开 **设置 → 其他数据来源** 里的位置、运动和日历权限，服务端就能按真实场景自动切段。

</details>

<details>
<summary><b>我手里有原版 Omi 吊坠，这个版本还能用吗？</b></summary>

<br>

可以。在「录音」页右上角切换音源即可切回「余音吊坠」。原版吊坠的采购焊接与固件文档仍完整保留在 [`hardware/README.md`](hardware/README.md) 和 [`firmware/README.md`](firmware/README.md)。

</details>

<details>
<summary><b>完全不配外部 AI API 能正常使用吗？</b></summary>

<br>

可以。设置 `YUYIN_LLM_PROVIDER=none` 即可离线使用本地转写、搜索、声纹区分和原声回听；如果想要完全离线的 AI 总结，可以把 `YUYIN_LLM_PROVIDER=openai` 指向本机 [Ollama](https://ollama.com)。

</details>

---

## 目录结构

| 路径 | 说明 |
|---|---|
| `setup.sh`、`scripts/` | 一键服务端部署脚本、本地模型下载与隐私检查 |
| `server/` | 本地服务端（`yuyin_server.py`，Python + aiohttp）与 `/admin` 数据后台 |
| `asr/` | 本地语音识别服务（sherpa-onnx：Qwen3-ASR、SenseVoice、Silero VAD、3D-Speaker） |
| `app/ios/` | 纯黑苹果原生 SwiftUI App（`Yuyin`）+ 桌面小组件（`ClipWidget`），由 XcodeGen 生成 |
| `tools/` | `usb_sync.py`（macOS `usbmuxd` 有线同步隧道）、`phone_sim.py`（本地音频测试模拟器） |
| `FREECLIP.md` | FreeClip 2 分支的技术改动细节说明 |
| `hardware/`、`firmware/` | 上游 Omi DevKit 1 吊坠兼容资料（可选） |

## 致谢与协议

- 基于开源项目 [leemingynng-create/yuyin](https://github.com/leemingynng-create/yuyin)（MIT © 2026 Mingyang）改造扩展。
- 依赖 [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx)（Apache-2.0）、Qwen3-ASR、SenseVoice、Silero VAD、pyannote、3D-Speaker，以及 [swift-opus](https://github.com/alta/swift-opus)（BSD-3-Clause，详见 `app/ios/Yuyin/Opus-LICENSE.txt`）。
- 本仓库遵循 [MIT](LICENSE) 协议，完整第三方声明见 [NOTICE.md](NOTICE.md)。
