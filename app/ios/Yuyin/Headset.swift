import ActivityKit
import AVFoundation
import Copus
import SwiftUI

/// 一个连续输入对应一个编码器。写满一个文件不重启音频引擎。
private final class FrameEncoder {
    let encoder: OpaquePointer
    let converter: AVAudioConverter
    let pcm: AVAudioFormat
    let store: ChunkStore
    let uid: String
    var frames = 0
    var tail = [Int16]()
    var nextSample: AVAudioFramePosition?
    private var firstMS: Int?
    init?(_ format: AVAudioFormat, uid: String, store: ChunkStore) {
        guard let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: format, to: target),
              let encoder = opus_encoder_create(16000, 1, OPUS_APPLICATION_RESTRICTED_LOWDELAY, nil) else { return nil }
        self.encoder = encoder
        self.converter = converter
        self.pcm = target
        self.store = store
        self.uid = uid
    }
    deinit { opus_encoder_destroy(encoder) }
    func authorized() -> Bool {
        let ports = AVAudioSession.sharedInstance().currentRoute.inputs
        return ports.count == 1 && ports[0].portType == .bluetoothHFP && ports[0].uid == uid
            && AVAudioApplication.shared.recordPermission == .granted
    }
    func accept(_ audio: AVAudioPCMBuffer, at time: AVAudioTime) -> Bool {
        guard authorized(), audio.format == converter.inputFormat else { return false }
        if time.isSampleTimeValid {
            nextSample = time.sampleTime + Int64(audio.frameLength)
        }
        let duration = Double(audio.frameLength) / audio.format.sampleRate
        let cap = AVAudioFrameCount(ceil(16000 * duration)) + 128
        guard let out = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: cap) else { return false }
        var sent = false
        var error: NSError?
        let result = converter.convert(to: out, error: &error) { _, status in
            if sent { status.pointee = .noDataNow; return nil }
            sent = true
            status.pointee = .haveData
            return audio
        }
        guard result != .error, let data = out.int16ChannelData else { return false }
        if firstMS == nil { firstMS = nowMs() - Int(duration * 1000) }
        tail.append(contentsOf: UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
        var packets = [Data]()
        var buf = [UInt8](repeating: 0, count: 512)
        var pos = 0
        while tail.count - pos >= 160 {
            let n = tail.withUnsafeBufferPointer { samples in
                opus_encode(encoder, samples.baseAddress!.advanced(by: pos), 160, &buf, 512)
            }
            guard n > 0 else { return false }
            packets.append(Data(buf.prefix(Int(n))))
            pos += 160
        }
        tail.removeFirst(pos)
        guard authorized() else { return false }
        if !packets.isEmpty { store.appendOpus(packets, started: firstMS!); frames += packets.count }
        return true
    }
}

@MainActor final class Headset: NSObject, ObservableObject {
    static let shared = Headset()
    @Published var seconds = 0
    @Published var lockMode: Bool = UserDefaults.standard.object(forKey: "audioLockMode") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(lockMode, forKey: "audioLockMode")
            if active {
                updateWidget()
                syncLiveActivity()
            }
        }
    }
    @Published var yielded = false
    private var elapsedFrames = 0
    private var widget = RecordingState()
    private var lastBatteryReload = Date.distantPast
    private var liveActivity: Activity<RecordingAttributes>?

    private var currentMode: RecordingMode? {
        guard active else { return nil }
        if yielded { return .yielded }
        if interrupted { return .recovering }
        return .locked
    }

    private var displayHeadsetName: String {
        name == "选择蓝牙耳机" ? "FreeClip 2" : name
    }

    func reportBattery(_ value: Int?) {
        let change = value != widget.level
        widget.level = value
        widget.measured = value == nil ? nil : Date()
        let reload = change || (value != nil && Date().timeIntervalSince(lastBatteryReload) > 80)
        if reload { lastBatteryReload = Date() }
        widget.save(reload: reload)
        if change && active { syncLiveActivity() }
    }
    private func updateWidget() {
        widget.seconds = elapsedFrames / 100
        widget.heartbeat = Date()
        widget.started = (recording && !yielded) ? Date().addingTimeInterval(-Double(elapsedFrames) / 100) : nil
        widget.mode = currentMode
        widget.headsetName = active ? displayHeadsetName : nil
        widget.locked = active ? lockMode : nil
        widget.save()
    }
    private func makeLiveContentState() -> RecordingAttributes.ContentState {
        let mode = currentMode ?? .locked
        let secs = elapsedFrames / 100
        let anchor: Date? = (mode == .locked && recording) ? Date().addingTimeInterval(-Double(secs)) : nil
        let sub: String? = {
            switch mode {
            case .locked: return recording ? (lockMode ? "防劫持锁定中" : "正在录音") : status
            case .yielded: return "点此收回耳机录音"
            case .recovering: return status
            }
        }()
        return RecordingAttributes.ContentState(
            mode: mode,
            timerAnchor: anchor,
            elapsedSeconds: secs,
            headsetName: displayHeadsetName,
            battery: widget.level,
            locked: lockMode,
            subtitle: sub
        )
    }
    private func startLiveActivityIfNeeded() {
        guard active, liveActivity == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent(state: makeLiveContentState(), staleDate: nil)
        liveActivity = try? Activity.request(attributes: RecordingAttributes(), content: content, pushType: nil)
    }
    private func syncLiveActivity() {
        guard active else {
            endLiveActivity()
            return
        }
        if liveActivity == nil {
            startLiveActivityIfNeeded()
            return
        }
        let content = ActivityContent(state: makeLiveContentState(), staleDate: nil)
        let activity = liveActivity
        Task { await activity?.update(content) }
    }
    private func endLiveActivity() {
        let activity = liveActivity
        liveActivity = nil
        Task {
            await activity?.end(nil, dismissalPolicy: .immediate)
            for stale in Activity<RecordingAttributes>.activities where stale.id != activity?.id {
                await stale.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
    private var cue: AVAudioPlayer?
    @Published var active = false
    @Published var recording = false
    @Published var status = "未录音"
    @Published var choices = [AVAudioSessionPortDescription]()
    @Published var name = UserDefaults.standard.string(forKey: "hfpName") ?? "选择蓝牙耳机"
    let store = ChunkStore(headset: true)
    private let session = AVAudioSession.sharedInstance()
    private var engine: AVAudioEngine?
    private var uid = UserDefaults.standard.string(forKey: "hfpUID") ?? ""
    private var run = UUID()
    private var interrupted = false
    private var watchdog: Timer?
    private var recoverTimer: Timer?
    private var lastBuffer = Date()
    override init() {
        super.init()
        if !Config.demo { widget.save() }
        Task { [weak self] in
            guard let self, !self.active else { return }
            for stale in Activity<RecordingAttributes>.activities {
                await stale.end(nil, dismissalPolicy: .immediate)
            }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(route), name: AVAudioSession.routeChangeNotification, object: session)
        NotificationCenter.default.addObserver(self, selector: #selector(interrupt), name: AVAudioSession.interruptionNotification, object: session)
        NotificationCenter.default.addObserver(self, selector: #selector(mediaReset), name: AVAudioSession.mediaServicesWereResetNotification, object: session)
    }
    @discardableResult
    func prepareForLocalPlayback() -> Bool {
        if active && !yielded { return true }
        do {
            try session.setCategory(.playback, options: [.mixWithOthers])
            try session.setActive(true)
            return true
        } catch {
            return false
        }
    }
    func yieldForMedia() {
        guard active, !yielded else { return }
        recoverTimer?.invalidate(); recoverTimer = nil
        yielded = true
        interrupted = false
        closeStream()
        status = "已暂让媒体"
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        updateWidget()
        syncLiveActivity()
    }
    func reclaimFromMedia() {
        guard active, yielded || interrupted else { return }
        recoverTimer?.invalidate(); recoverTimer = nil
        yielded = false
        interrupted = false
        run = UUID()
        status = "正在收回录音…"
        updateWidget()
        syncLiveActivity()
        connect(resuming: true, force: true)
    }
    func toggleYield() {
        if active && (yielded || interrupted) {
            reclaimFromMedia()
        } else if active && !yielded {
            yieldForMedia()
        } else {
            start()
        }
    }
    func forget() {
        guard !active else { return }
        reportBattery(nil)
        uid = ""; name = "选择蓝牙耳机"
        for key in ["hfpUID","hfpName","clipBatteryLink"] { UserDefaults.standard.removeObject(forKey: key) }
    }
    func start() {
        guard !active, !UserDefaults.standard.bool(forKey: "usePendant") else { return }
        cue?.stop()
        seconds = 0; elapsedFrames = 0
        active = true; interrupted = false; yielded = false; status = "等待麦克风授权"
        startLiveActivityIfNeeded()
        let id = UUID(); run = id
        Task {
            let allowed = await AVAudioApplication.requestRecordPermission()
            guard id == run else { return }
            guard allowed else { stop("请在系统设置中允许麦克风访问"); return }
            connect(resuming: false)
        }
    }
    private func connect(resuming: Bool = false, force: Bool = false) {
        guard active, !interrupted, !yielded else { return }
        if !lockMode && !force && session.isOtherAudioPlaying {
            if resuming { pauseForRecovery("播放其他音频，结束后自动续录") }
            else { stop("正在播放其他音频，未开启录音") }
            return
        }
        do {
            let options: AVAudioSession.CategoryOptions = lockMode ? [.allowBluetooth, .mixWithOthers] : [.allowBluetooth]
            try session.setCategory(.playAndRecord, mode: .default, options: options)
            try session.setPreferredSampleRate(16000)
            try session.setActive(true)
        } catch {
            if resuming { pauseForRecovery("等待音频通道恢复…") }
            else { stop(error.localizedDescription) }
            return
        }
        status = resuming ? "正在恢复耳机录音…" : "查找蓝牙耳机…"
        let id = run
        Task {
            for _ in 0..<15 {
                guard id == run else { return }
                let inputs = (session.availableInputs ?? []).filter { $0.portType == .bluetoothHFP }
                if let port = inputs.first(where: { $0.uid == uid }) { select(port, resuming: resuming); return }
                if !inputs.isEmpty && uid.isEmpty {
                    choices = inputs; status = "选择后开始录音"; return
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
            if resuming { pauseForRecovery("等待耳机恢复连接…") }
            else { stop("未找到已连接的耳机，请检查蓝牙或重新选择") }
        }
    }
    private var valid: Bool {
        let p = session.currentRoute.inputs
        return p.count == 1 && p[0].portType == .bluetoothHFP && p[0].uid == uid && AVAudioApplication.shared.recordPermission == .granted
    }
    func select(_ port: AVAudioSessionPortDescription, resuming: Bool = false) {
        guard active, !interrupted, port.portType == .bluetoothHFP else { return }
        uid = port.uid; choices = []; status = resuming ? "正在恢复耳机输入…" : "确认耳机输入…"
        do { try session.setPreferredInput(port) } catch {
            if resuming { pauseForRecovery("等待耳机恢复连接…") }
            else { stop(error.localizedDescription) }
            return
        }
        let id = run
        Task {
            for _ in 0..<15 {
                try? await Task.sleep(for: .milliseconds(200))
                guard id == run else { return }
                if valid {
                    name = port.portName
                    UserDefaults.standard.set(name, forKey: "hfpName")
                    UserDefaults.standard.set(uid, forKey: "hfpUID")
                    capture(id, resuming: resuming)
                    return
                }
            }
            if resuming { pauseForRecovery("等待耳机恢复连接…") }
            else { stop("输入未切到所选耳机") }
        }
    }
    private func capture(_ id: UUID, resuming: Bool = false) {
        let e = AVAudioEngine(), node = e.inputNode
        let fmt = node.outputFormat(forBus: 0)
        guard valid, fmt.sampleRate > 0, fmt.channelCount > 0,
              let codec = FrameEncoder(fmt, uid: uid, store: store) else {
            if resuming { pauseForRecovery("等待耳机音频恢复…") }
            else { stop("耳机音频格式不可用") }
            return
        }
        recoverTimer?.invalidate(); recoverTimer = nil
        engine = e
        let offset = elapsedFrames
        node.installTap(onBus: 0, bufferSize: 1600, format: fmt) { [weak self] data, time in
            let ok = codec.accept(data, at: time)
            let frames = codec.frames
            DispatchQueue.main.async {
                guard let self, id == self.run else { return }
                guard ok else { self.pauseForRecovery("音频通道变化，等待自动续录…"); return }
                self.lastBuffer = Date()
                guard frames > 0, self.valid else { return }
                self.elapsedFrames = offset + frames
                if self.seconds != self.elapsedFrames / 100 { self.seconds = self.elapsedFrames / 100 }
                if self.recording && Date().timeIntervalSince(self.widget.heartbeat) >= 90 { self.updateWidget() }
                if !self.recording {
                    self.recording = true; self.status = "正在录音"
                    if !resuming { self.signal("begin") }
                    self.updateWidget()
                    self.syncLiveActivity()
                }
            }
        }
        do { try e.start() } catch {
            if resuming { pauseForRecovery("等待音频引擎恢复…") }
            else { stop(error.localizedDescription) }
            return
        }
        lastBuffer = Date()
        watchdog = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.run == id else { return }
                if let err = self.store.writeError { self.stop("保存失败：" + err) }
                else if !self.valid || Date().timeIntervalSince(self.lastBuffer) > 3 {
                    self.pauseForRecovery("耳机输入暂停，等待自动续录…")
                }
            }
        }
    }
    private func pauseForRecovery(_ message: String) {
        guard active, !yielded else { return }
        interrupted = true
        closeStream()
        status = message
        if !lockMode {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
        updateWidget()
        syncLiveActivity()
        startRecoveryTimer()
    }
    private func startRecoveryTimer() {
        recoverTimer?.invalidate()
        recoverTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tryResume()
            }
        }
    }
    private func tryResume() {
        guard active, interrupted, !yielded, !recording else { return }
        if !lockMode && session.isOtherAudioPlaying {
            status = "播放其他音频，结束后自动续录"
            return
        }
        interrupted = false
        run = UUID()
        connect(resuming: true)
    }
    private func closeStream() {
        cue?.stop()
        run = UUID(); choices = []
        watchdog?.invalidate(); watchdog = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop(); engine = nil
        recording = false
        store.endStream()
        updateWidget()
    }
    private var headsetOutput: Bool {
        let outputs = session.currentRoute.outputs
        return outputs.count == 1 && outputs[0].portType == .bluetoothHFP && outputs[0].portName == name
    }
    @discardableResult private func signal(_ file: String) -> Bool {
        guard valid, headsetOutput, let url = Bundle.main.url(forResource: file, withExtension: "wav"),
              let player = try? AVAudioPlayer(contentsOf: url) else { return false }
        cue = player
        return player.play()
    }
    func manualStop() {
        recoverTimer?.invalidate(); recoverTimer = nil
        guard recording else { stop(); return }
        active = false; interrupted = false; yielded = false
        closeStream()
        endLiveActivity()
        status = String(format: "本次录音 %.1f 秒", Double(elapsedFrames) / 100)
        let id = run
        let playing = signal("finish")
        Task {
            if playing { try? await Task.sleep(for: .milliseconds(350)) }
            guard run == id else { return }
            cue = nil
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
    func stop(_ reason: String = "未录音") {
        recoverTimer?.invalidate(); recoverTimer = nil
        active = false; interrupted = false; yielded = false; status = reason
        closeStream()
        endLiveActivity()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }
    @objc private func route(_ n: Notification) {
        if !headsetOutput { cue?.stop() }
        guard active, !yielded else { return }
        let rawReason = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
        let reason = rawReason.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
        if (reason == .categoryChange || reason == .override), lockMode, !valid {
            if let port = (session.availableInputs ?? []).first(where: { $0.portType == .bluetoothHFP && $0.uid == uid }) {
                try? session.setPreferredInput(port)
                if valid { return }
            }
        }
        if engine != nil && !valid {
            pauseForRecovery("音频切换，等待耳机恢复…")
        } else if interrupted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.tryResume()
            }
        }
    }
    @objc private func interrupt(_ n: Notification) {
        guard active, !yielded, let type = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
        if type == AVAudioSession.InterruptionType.began.rawValue {
            pauseForRecovery("通话或音频中断，结束后自动续录")
        } else if interrupted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.tryResume()
            }
        }
    }
    @objc private func mediaReset(_ n: Notification) {
        guard active, !yielded else { return }
        pauseForRecovery("系统音频服务重置，正在恢复…")
    }
}
