# Yuyin × FreeClip 2 分支说明

<table>
  <tr>
    <td align="center"><img src="docs/media/freeclip-open.png" width="180" alt="录音开盖"></td>
    <td align="center"><img src="docs/media/freeclip-today.png" width="180" alt="今日主题流"></td>
    <td align="center"><img src="docs/media/freeclip-ideas.png" width="180" alt="灵感卡片库"></td>
    <td align="center"><img src="docs/media/freeclip-settings.png" width="180" alt="统一设置页"></td>
  </tr>
</table>

本分支基于 [leemingynng-create/yuyin](https://github.com/leemingynng-create/yuyin)（`f1cb944`），在完整保留原版后端转写、声纹识别、场景聚合与 AI 摘要能力的基础上，新增 **蓝牙耳机（HUAWEI FreeClip 2）直连采集**，无需额外购买和佩戴专用硬件吊坠，并重做为纯黑苹果原生 SwiftUI 风格。

## 相比原版的主要改动

### 1. 蓝牙耳机（FreeClip 2）持续采集与自动续录
- **HFP 连续音频流 + Opus 编码**（`Headset.swift` + `swift-opus`）：复用原版 10ms 帧、10s 分包协议（设备标识自动加 `-hfp` 后缀，独立缓存在 `headset-chunks`），兼容原版全部后端转写、回听与去重逻辑。
- **来电 / 听歌自动续录**：来电或播放其他音频时安全暂停并封存尾包（不误录通话），通话或媒体结束后自动轻检并无缝恢复录音；耳机断开时不静默切回手机麦克风。
- **耳内提示音**：开始录音与手动停止分别播放轻提示音（`begin.wav` / `finish.wav`）。
- **双音源兼容**：保留原版余音吊坠入口，可在首屏右上角自由切换「FreeClip 2 / 余音吊坠」。

### 2. 纯黑苹果原生 UI、三维耳机盒与桌面小组件
- **统一深色原生 4 栏导航**（`Journal.swift`、`RecordView.swift`、`ThemeV5.swift`）：`录音 / 今日 / 灵感 / 设置` 全部统一为纯黑背景 + iOS 原生大标题与深灰卡片，所有日常文案已去吊坠化。
- **三维耳机盒开合交互**（`CaseMotion.swift` + `CaseFrames/`）：使用 31 帧 800 × 900 透明 PNG，在后台预解码。合盖时待机，点击开盖录音。小组件的 320 × 360 图片由对应帧缩小生成，合盖和开盖分别使用第 1 帧和第 31 帧。
- **iOS 桌面小组件**（`ClipWidget/` + `Shared/`）：小号与中号组件，透明底 PNG 适配最新 iOS 深色卡片材质，实时展示开合状态、录音计时与耳机电量。

### 3. 华为 FreeClip 2 电量读取（iPhone 端）
- 通过 CoreBluetooth 监听华为私有 `FD21` 服务明文电量帧（`ClipPower.swift` + `HeadsetBattery.swift`，CRC16-XMODEM 校验），自动解析整体、左耳、右耳与充电盒电量。
- 耳机音频在线期间稳妥保留最近真实读数，无系统共享 BLE 连接时不后台反复重连省电；耳机真正断开后立即清空。

### 4. 有线 USB 本地同步隧道
- 新增 `USBLink.swift` + `tools/usb_sync.py`，通过 macOS `usbmuxd` 建立本地回环加密隧道，在公共 Wi-Fi 或无局域网环境下也能插线同步至本机 Mac，回到前台或点击「重新同步」自动自愈重建监听端口。
- 服务端仅新增 `YUYIN_BIND` 环境变量支持绑定 `127.0.0.1`，不向公网或公共局域网暴露端口。

## 快速构建

完整的新手部署与日常使用步骤请直接查看 [README.zh-CN.md](README.zh-CN.md)（[English](README.md)）。核心三步：

1. 在仓库根目录运行 `./setup.sh` 部署本地服务端与语音模型。
2. 在 `app/ios` 目录运行 `./configure.sh`（或参考 `app/ios/Config.example.xcconfig` 创建自己的 `Config.xcconfig`）生成 Xcode 工程并真机签名安装。
3. 戴上 FreeClip 2，在 App 首页点击三维耳机盒即可开始采集。

## 协议声明
- 本仓库沿用原版 MIT 协议（`LICENSE`）。
- 新增依赖 `swift-opus`（Copus）遵循 BSD-3-Clause 协议，完整声明见 `app/ios/Yuyin/Opus-LICENSE.txt`。
