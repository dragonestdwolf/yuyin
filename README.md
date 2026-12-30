<div align="center">

<img src="docs/media/logo.png" width="88" alt="Yuyin FreeClip 2 Icon">

# Yuyin · FreeClip 2 Edition

**Turn the HUAWEI FreeClip 2 earbuds you already wear into a self-hosted, all-day AI voice memory. No soldering, no extra pendant, and your voice never leaves your machine.**

<a href="https://github.com/dragonestdwolf/yuyin/releases/tag/v0.1"><img alt="Release: v0.1" src="https://img.shields.io/badge/release-v0.1-0f1012?style=flat-square"></a>
<a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-0f1012?style=flat-square"></a>
<img alt="iPhone, iOS 17+" src="https://img.shields.io/badge/iPhone-iOS%2017%2B-0f1012?style=flat-square&logo=apple">
<img alt="Server: macOS or Linux" src="https://img.shields.io/badge/server-macOS%20%7C%20Linux-0f1012?style=flat-square">
<img alt="Hardware: HUAWEI FreeClip 2" src="https://img.shields.io/badge/earbuds-HUAWEI%20FreeClip%202-0f1012?style=flat-square">

[Quick Start](#quick-start) · [Daily Guide](#daily-guide) · [Sync & AI](#sync-options) · [FAQ](#faq) · [Technical Notes](FREECLIP.md) · [简体中文](README.zh-CN.md)

<br>

<table>
  <tr>
    <td align="center"><img src="docs/media/freeclip-demo.gif" width="185" alt="Live iPhone demo: 3D FreeClip 2 case opening, Dual-Source Bento Pipeline, Today, and Spatial Review Calendar"></td>
    <td align="center"><img src="docs/media/freeclip-today.png" width="185" alt="Today: project topic timeline and Top 5 focus"></td>
    <td align="center"><img src="docs/media/freeclip-review.png" width="185" alt="Review: spatial heatmap calendar and project weekly/monthly reports"></td>
    <td align="center"><img src="docs/media/freeclip-pipeline.png" width="185" alt="Pipeline: dual-source voice and AI conversation Bento progress"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Live Demo</b> · 3D & Flows</sub></td>
    <td align="center"><sub><b>Today</b> · Slow Top-5</sub></td>
    <td align="center"><sub><b>Review</b> · Heatmap & Reports</sub></td>
    <td align="center"><sub><b>Pipeline</b> · Dual-Source Bento</sub></td>
  </tr>
</table>

<sub>Built-in demo data screenshots — people and projects are fictional. Based on <a href="https://github.com/leemingynng-create/yuyin">leemingynng-create/yuyin</a>, redesigned around HUAWEI FreeClip 2 capture with Dynamic Island Live Activities, unified pure-black 20pt Apple-native cards, fast/slow dual-track distillation, global Top-5 focus filtering, a spatial heatmap Review calendar (daily/weekly/monthly project reports), a dual-source Bento pipeline monitor, async server ingestion, and Tailscale / wired USB sync.</sub>

</div>

**Yuyin (余音, "the sound that lingers")** turns the **HUAWEI FreeClip 2** earbuds you already wear every day into a private, local-first voice memory system. Your earbuds capture audio through your iPhone, your iPhone caches and syncs it to **your own Mac or Linux machine**, and local speech models transcribe it, identify your voice, and optionally ask an AI of your choice to distill your day into a narrative timeline, reflections, and sparks.

> [!NOTE]
> No custom PCB, no soldering, no 3D-printed case required. If you run into any trouble setting this up, [open an issue](https://github.com/dragonestdwolf/yuyin/issues/new/choose).

## Highlights

- **Zero extra hardware.** Uses your everyday **HUAWEI FreeClip 2** over Bluetooth HFP with live 10 ms Opus encoding on iPhone (`~10.4 MB/hour`). Still keeps optional support for the original Omi DevKit 1 pendant in the top-right source switcher.
- **Auto-pause & auto-resume.** Safely pauses and seals the current audio chunk when a phone call comes in or when you play music/videos, then automatically resumes recording once the call or media ends. Never silently falls back to the iPhone microphone if the earbuds disconnect.
- **Apple-native dark UI + 3D case + Widget.** Unified pure-black 4-tab layout (`Record / Today / Ideas / Settings`), a 31-frame 3D FreeClip 2 case that opens on tap with gentle ear chimes, and iOS Home Screen widgets showing live state, timer, and earbud battery.
- **Local-first speech & speaker ID.** Runs Qwen3-ASR + SenseVoice + 3D-Speaker locally on your Mac or Linux box via [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx). No cloud account, no subscription required.
- **Flexible sync.** Works over home Wi-Fi, Tailscale when away, or a **wired USB local tunnel** (`tools/usb_sync.py`) when you are on public Wi-Fi or prefer not to expose any LAN port.
- **AI is optional and yours to choose.** Use `none` (pure local transcripts), Claude, any OpenAI-compatible endpoint (DeepSeek, OpenAI, etc.), or fully offline [Ollama](https://ollama.com). Only finished text is sent — raw audio never leaves your machine.

## How it works

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/media/architecture-en-dark.svg">
    <img src="docs/media/architecture-en-light.svg" width="480" alt="HUAWEI FreeClip 2 over Bluetooth HFP to iPhone app with live Opus encoding; synced via Wi-Fi, wired USB tunnel or Tailscale to your local server and speech service; optionally finished text only to your AI">
  </picture>
</p>

1. **FreeClip 2 → iPhone:** Continuous Bluetooth HFP audio is encoded into 10-second Opus chunks on-device and stored locally until your server confirms receipt.
2. **iPhone → Home Server:** Chunks and optional context (place, motion, calendar titles) upload automatically over Wi-Fi, USB cable, or Tailscale.
3. **Local Server → Speech Service:** Your Mac or Linux box splits speech into sentences, transcribes locally with Qwen3-ASR / SenseVoice, and tags speakers using your enrolled voiceprint.
4. **Optional AI:** Finished segment transcripts (never audio) are summarized into your **Today** timeline and **Ideas** sparks.

## What you need

| Item | Requirement | Notes |
|---|---|---|
| **Earbuds** | **HUAWEI FreeClip 2** (paired with your iPhone) | Works with any custom Bluetooth name. Other Bluetooth HFP earbuds also work for recording, while BLE battery & 3D case visuals are tailored for FreeClip 2. |
| **iPhone** | iOS 17 or later | Built and installed with your own Apple ID via Xcode (a free Apple ID works). |
| **Local Computer** | A Mac (Apple Silicon recommended, 8 GB min / 16 GB ideal) or Linux (Debian/Ubuntu with systemd) | Downloads ~1.3 GB of local speech models once; runs fully offline afterwards. |
| **Optional** | An AI provider; Apple Watch | AI adds narrative summaries & sparks; Apple Watch adds heart rate/sleep context. |

## Quick start

### Step 1: Deploy the local server (~10 min)

```sh
git clone https://github.com/dragonestdwolf/yuyin.git && cd yuyin
./setup.sh
```

On a fresh Debian/Ubuntu box, install the base packages first:
`sudo apt install -y git python3-venv libopus0 bzip2 curl`

`./setup.sh` sets up `.venv`, downloads the ~1.3 GB local speech models once, asks for your language / data directory / AI preference, registers two background services (`yuyin-server` on `:4450` and `yuyin-asr` on `127.0.0.1:4411`), and prints a **pairing QR code**.

Verify everything is healthy:

```sh
.venv/bin/python server/yuyin_server.py doctor
```

### Step 2: Build and install the iPhone app (~5 min)

On your Mac (requires [Xcode](https://apps.apple.com/app/xcode/id497799835) and an Apple ID):

```sh
cd app/ios && ./configure.sh
```

- If a free Apple ID cannot sign HealthKit, run `./configure.sh --no-health`.
- In Xcode, select your connected iPhone at the top and press **▶ (Run)**.
- First-time install on iPhone:
  1. Enable **Settings → Privacy & Security → Developer Mode**.
  2. Trust your developer profile under **Settings → General → VPN & Device Management**.
  3. Open the iPhone Camera, scan the pairing QR code printed in Step 1, and tap **Open in Yuyin**.

> **Want to preview the UI first?** Open **Settings → Browse Demo Data** to explore the full 4-tab experience with built-in sample data before setting up a server.

### Step 3: Start recording with FreeClip 2

1. Put on your **FreeClip 2** and make sure it is connected to your iPhone.
2. Open **Yuyin → Record** and tap the **3D charging case** (or tap **Start Recording**).
3. The first time you start, pick your FreeClip 2 from the Bluetooth HFP input list. The app remembers it automatically from then on.
4. You'll hear a soft chime in your earbuds as the 3D case opens and recording begins.

## Daily guide

- **Enroll your voiceprint ("My Voice"):** After recording a few sentences, go to **Settings → My Voice → Pick from recent sentences** and select 3+ clear sentences spoken by you. The server then labels **"Me"** vs **"Others"** automatically across your timeline.
- **Automatic multi-segment summaries:** Turn on **Location, Motion, and Calendar** under **Settings → Other Data Sources**. The server uses scene changes (plus 20-minute talk gaps) to split a long day into clean, readable segments instead of one giant block.
- **Phone calls & music:** Play music, watch a video, or take a phone call whenever you want. Yuyin pauses recording immediately (never recording call audio) and automatically resumes once your media or call finishes.
- **Home Screen widget:** Long-press your iPhone Home Screen → **+** → search **Yuyin** to add the small or medium widget showing case open/closed status, live timer, and battery.
- **FreeClip 2 battery on iPhone:** iOS does not provide a public API for third-party Bluetooth earbud battery. Yuyin listens to Huawei's `FD21` BLE telemetry frame (CRC16-XMODEM verified) whenever a shared system BLE connection is active (such as via Huawei Audio Connect), keeps the last real reading for 30 minutes while audio stays connected, avoids blind background reconnects to save battery, and clears immediately when earbuds disconnect.

## Sync options

| Mode | When to use | Setup |
|---|---|---|
| **Home Wi-Fi (Default)** | iPhone and computer are on the same LAN | Works automatically after scanning the Step 1 QR code. |
| **Wired USB Tunnel** | Public Wi-Fi, office networks, or zero LAN port exposure | Bind the server to localhost (`YUYIN_BIND=127.0.0.1`), plug in your iPhone via USB, and run `.venv/bin/python tools/usb_sync.py <iPhone-UDID> <32-byte-secret-file>` on macOS. Tap **Resync** in the app if needed. |
| **Away from Home (Tailscale)** | Sync from anywhere over cellular/external Wi-Fi | Install [Tailscale](https://tailscale.com) on both devices and run `.venv/bin/python server/yuyin_server.py pair http://<tailscale-ip>:4450`. |

## AI options

Configured during `./setup.sh` and stored locally in `server/.env` (git-ignored, `chmod 600`). Speech-to-text **always** runs locally; AI is only used for summaries, insights, and sparks.

| `YUYIN_LLM_PROVIDER` | Required variables | Notes |
|---|---|---|
| `none` (default) | None | Local transcripts, timeline, speaker labels, and audio playback. No AI summaries. |
| `openai` | `YUYIN_LLM_URL`, `YUYIN_LLM_KEY`, `YUYIN_LLM_MODEL` | Any OpenAI-compatible API: OpenAI, DeepSeek, Volcengine/Ark, or local [Ollama](https://ollama.com) for 100% offline AI. |
| `anthropic` | `ANTHROPIC_API_KEY` | Claude API (`YUYIN_LLM_MODEL` configurable). |
| `claude-cli` | Logged-in Claude Code CLI | Uses `claude -p` on your existing subscription. |

## Measured numbers & known limits

- **Bandwidth & storage:** Measured over a 66-minute continuous FreeClip 2 recording (397 chunks, 0 dropped frames): average **24.3 kbps ≈ 10.4 MB/hour ≈ 83 MB per 8-hour day**. Raw audio is retained for 30 days by default (configurable in Settings).
- **Local ASR performance:** Runs smoothly on Apple Silicon Mac (tested on M3 16 GB) using the hybrid SenseVoice + Qwen3-ASR 0.6B pipeline.
- **Known limits:**
  - iPhone only, self-signed via Xcode (no App Store/TestFlight build; free Apple ID expires every 7 days and needs a quick re-run in Xcode).
  - Live FreeClip 2 battery refresh depends on an active shared system BLE link (e.g., Huawei Audio Connect); without it, recording works identically but battery isn't polled aggressively in the background.
  - Web admin dashboard (`/admin`) is currently Chinese-only.

## Privacy & security

- All audio, transcripts, and context live in your local data folder (default `~/yuyin-data`, `chmod 700`).
- Every API request requires a per-device bearer token issued via one-time pairing code.
- Personal configs (`server/.env`, `app/ios/Config.xcconfig`, runtime databases, logs) are strictly git-ignored.
- **Consent reminder:** Recording other people may require their consent where you live. Yuyin is built for remembering your own day.

To report a vulnerability, see [SECURITY.md](SECURITY.md).

## FAQ

<details>
<summary><b>Can I use AirPods or other Bluetooth earbuds instead of FreeClip 2?</b></summary>

<br>

Yes for recording. Any Bluetooth headset that exposes an HFP microphone on iOS can be selected when you start recording. The 3D charging case animation and `FD21` BLE battery readout are specifically designed for HUAWEI FreeClip 2.

</details>

<details>
<summary><b>Will it silently fall back to the iPhone microphone if I take my earbuds off?</b></summary>

<br>

No. `Headset.swift` strictly checks that the active route is a single `.bluetoothHFP` input matching your chosen earbud UID. If the earbuds disconnect or are put back in the case, recording stops cleanly instead of switching to the phone mic.

</details>

<details>
<summary><b>Why are all speakers labeled "Others", or why is my whole day merged into one segment?</b></summary>

<br>

- **All "Others":** You haven't enrolled your voiceprint yet. Go to **Settings → My Voice** and pick 3+ clear sentences you spoke.
- **Single long segment:** Enable **Location, Motion, and Calendar** in **Settings → Other Data Sources** so the server can detect scene boundaries automatically.

</details>

<details>
<summary><b>Can I still use the original Omi DevKit 1 pendant?</b></summary>

<br>

Yes. Tap the source switcher in the top-right corner of the **Record** tab to switch between **FreeClip 2** and **Pendant**. Original hardware assembly and firmware docs remain available in [`hardware/README.md`](hardware/README.md) and [`firmware/README.md`](firmware/README.md).

</details>

<details>
<summary><b>Does it work completely offline without any AI API?</b></summary>

<br>

Yes. Set `YUYIN_LLM_PROVIDER=none` for pure local transcription and playback, or point `YUYIN_LLM_PROVIDER=openai` to a local [Ollama](https://ollama.com) instance for fully offline AI summaries.

</details>

## Repository layout

| Path | Description |
|---|---|
| `setup.sh`, `scripts/` | One-command server setup, local ASR model download, privacy checks |
| `server/` | Home server (`yuyin_server.py`, Python/aiohttp) and `/admin` dashboard |
| `asr/` | Local speech service (sherpa-onnx: Qwen3-ASR, SenseVoice, Silero VAD, 3D-Speaker) |
| `app/ios/` | Native dark SwiftUI iPhone app (`Yuyin`) + Home Screen widget (`ClipWidget`), generated via XcodeGen |
| `tools/` | `usb_sync.py` (macOS `usbmuxd` wired tunnel), `phone_sim.py` (local WAV test simulator) |
| `FREECLIP.md` | Architecture & changelog notes for the FreeClip 2 fork |
| `hardware/`, `firmware/` | Upstream Omi DevKit 1 pendant reference (optional compatibility) |

## Credits & License

- Forked from [leemingynng-create/yuyin](https://github.com/leemingynng-create/yuyin) (MIT © 2026 Mingyang).
- Powered by [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) (Apache-2.0), Qwen3-ASR, SenseVoice, Silero VAD, pyannote, 3D-Speaker, and [swift-opus](https://github.com/alta/swift-opus) (BSD-3-Clause, see `app/ios/Yuyin/Opus-LICENSE.txt`).
- Licensed under [MIT](LICENSE). See [NOTICE.md](NOTICE.md).
