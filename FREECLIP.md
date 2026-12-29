# Yuyin × FreeClip 2 分支说明

<div align="center">
<img src="docs/media/freeclip-closed.png" width="185" alt="合盖待机">
<img src="docs/media/freeclip-open.png" width="185" alt="开盖录音">
<img src="docs/media/freeclip-today.png" width="185" alt="今日时间流">
<img src="docs/media/freeclip-ideas.png" width="185" alt="灵感总结">
<br>
<img src="docs/media/freeclip-widget.png" width="300" alt="iOS 桌面小组件">
</div>

本分支基于 [leemingynng-create/yuyin](https://github.com/leemingynng-create/yuyin)（`f1cb944`），在完整保留原版后端转写、声纹识别、场景聚合与 AI 摘要能力的基础上，新增 **蓝牙耳机（HUAWEI FreeClip 2）直连采集**，无需额外购买和佩戴专用硬件吊坠，并重做为纯黑苹果原生 SwiftUI 风格。

## 相比原版的主要改动

### 1. 蓝牙耳机（FreeClip 2）持续采集与自动续录
- **HFP 连续音频流 + Opus 编码**（`Headset.swift` + `swift-opus`）：复用原版 10ms 帧、10s 分包协议（设备标识自动加 `-hfp` 后缀，独立缓存在 `headset-chunks`），兼容原版全部后端转写、回听与去重逻辑。
- **来电 / 听歌自动续录**：来电或播放其他音频时安全暂停并封存尾包（不误录通话），通话或媒体结束后自动轻检并无缝恢复录音；耳机断开时不静默切回手机麦克风。
- **耳内提示音**：开始录音与手动停止分别播放轻提示音（`begin.wav` / `finish.wav`）。
- **双音源兼容**：保留原版余音吊坠入口，可在首屏右上角自由切换「FreeClip 2 / 余音吊坠」。

### 2. 纯黑苹果原生 UI、三维耳机盒与桌面小组件
- **统一深色原生 4 栏导航**（`Journal.swift`、`RecordView.swift`、`ThemeV5.swift`）：`录音 / 今日 / 灵感 / 设置` 全部统一为纯黑背景 + iOS 原生大标题与深灰卡片，所有日常文案已去吊坠化。
- **三维耳机盒开合交互**（`CaseMotion.swift` + `CaseFrames/`）：基于 Blender 渲染的 31 帧写实耳机盒动画，合盖为待机、点击开盖录音，支持后台预解码防卡顿。
- **iOS 桌面小组件**（`ClipWidget/` + `Shared/`）：小号与中号组件，透明底 PNG 适配最新 iOS 深色卡片材质，实时展示开合状态、录音计时与耳机电量。

### 3. 华为 FreeClip 2 电量读取（iPhone 端）
- 通过 CoreBluetooth 监听华为私有 `FD21` 服务明文电量帧（`ClipPower.swift` + `HeadsetBattery.swift`，CRC16-XMODEM 校验），自动解析整体、左耳、右耳与充电盒电量。
- 耳机音频在线期间稳妥保留最近真实读数，无系统共享 BLE 连接时不后台反复重连省电；耳机真正断开后立即清空。

### 4. 有线 USB 本地同步隧道
- 新增 `USBLink.swift` + `tools/usb_sync.py`，通过 macOS `usbmuxd` 建立本地回环加密隧道，在公共 Wi-Fi 或无局域网环境下也能插线同步至本机 Mac，回到前台或点击「重新同步」自动自愈重建监听端口。
- 服务端仅新增 `YUYIN_BIND` 环境变量支持绑定 `127.0.0.1`，不向公网或公共局域网暴露端口。

## 快速构建

1. 参考 `app/ios/Config.example.xcconfig` 创建你自己的 `app/ios/Config.xcconfig`（填写个人 Team ID、Bundle ID 与服务端地址，该文件已被 `.gitignore` 忽略）。
2. 在 `app/ios` 目录运行 `xcodegen generate` 生成 Xcode 工程并真机签名安装。
3. 后端、转写模型、声纹录入及大模型配置（支持 OpenAI 兼容接口 / Claude / 本地 Ollama）完全沿用原版 `README.zh-CN.md`。

## 协议声明
- 本仓库沿用原版 MIT 协议（`LICENSE`）。
- 新增依赖 `swift-opus`（Copus）遵循 BSD-3-Clause 协议，完整声明见 `app/ios/Yuyin/Opus-LICENSE.txt`。
