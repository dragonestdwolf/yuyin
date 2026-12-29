import SwiftUI
import CoreBluetooth
import AVFoundation

// 音频名称和蓝牙广播名称可能不同。仅型号匹配时必须由用户确认。
final class HeadsetBattery: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published private(set) var level: Int?
    @Published private(set) var reason = "正在读取耳机电量" { didSet { diagnostic(reason) } }
    private var central: CBCentralManager?
    private var device: CBPeripheral?
    private var characteristic: CBCharacteristic?
    private var target = ""
    @Published private(set) var scanning = false
    @Published private(set) var candidates = [UUID: String]()
    @Published private(set) var services = [String]()
    private var alternatives = [UUID: CBPeripheral]()
    private var selection: UUID?
    @Published private(set) var confirmedName: String?
    private var scanID = UUID()
    private var inspecting = false
    private var scanDevices = Set<UUID>()
    private var vendorDevices = Set<UUID>()
    private var testing: Bool { ProcessInfo.processInfo.arguments.contains("-check-battery") }
    private var parser = ClipPower()
    private var request: CBCharacteristic?
    private var response: CBCharacteristic?
    private var lastQuery = Date.distantPast
    private var reusedSystemLink = false
    private var writeCausedDisconnect = false
    private var lastWriteTime = Date.distantPast
    private var handshakeDone = false
    private var keepaliveProbed = false
    private var isRecording = false
    private var linkAttemptID = UUID()
    @Published private(set) var parts = [String:Int]()
    @Published private(set) var measured: Date?
    private static let clipService = CBUUID(string: "FD21")
    private static let receiver = CBUUID(string: "02000200-0000-2000-8000-009E78563412")
    private static let sender = CBUUID(string: "03000300-0000-3000-8000-009E78563412")
    private static let clipIDs = [clipService, CBUUID(string: "710D096D-6802-4207-B539-D9449E18BF91"),
                                  CBUUID(string: "C574EDB3-6551-473B-BAD8-65035F07E4A8")]
    private var serviceIDs: [CBUUID] { [Pendant.batteryService, Pendant.disService] + Self.clipIDs }
    private var audioMatches: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains {
            [.bluetoothHFP, .bluetoothA2DP, .bluetoothLE].contains($0.portType) && ClipIdentity.nameMatches([$0.portName], target)
        }
    }

    private var updated = Date.distantPast

    func component(_ key: String) -> String {
        guard let n = parts[key], n != 0 || key == "case" else { return "—" }
        return "\(n)%"
    }
    func watch(_ name: String, recording: Bool = false) {
        isRecording = recording
        if target != name {
            reset(); clearCandidates(); lastScan = nil; target = name; selection = nil
            if let selected = UserDefaults.standard.dictionary(forKey: "clipBatteryLink") as? [String:String],
               let uid = UserDefaults.standard.string(forKey: "hfpUID"), selected["audio"] == uid,
               let key = selected["peripheral"], let identifier = UUID(uuidString: key) {
                selection = identifier
                confirmedName = selected["model"]
            }
        }
        guard !name.isEmpty else { return }
        diagnostic("音频名称匹配 " + String(audioMatches))
        if central == nil {
            NotificationCenter.default.addObserver(self, selector: #selector(audioRouteChanged), name: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance())
            central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        } else { refresh() }
    }
    @objc private func audioRouteChanged(_ n: Notification) {
        Task { @MainActor in
            if !audioMatches && !isRecording && (level != nil || device != nil) {
                reset()
                reason = "耳机未连接"
            }
        }
    }
    private func disconnectLink() {
        if scanning { central?.stopScan(); scanning = false }
        device?.delegate = nil
        if let device { central?.cancelPeripheralConnection(device) }
        response = nil; request = nil; parser = ClipPower()
        reusedSystemLink = false; handshakeDone = false; keepaliveProbed = false; linkAttemptID = UUID()
        device = nil; characteristic = nil
    }
    private func reset() {
        disconnectLink()
        parts = [:]; measured = nil; updated = .distantPast; lastQuery = .distantPast
        level = nil
    }
    private func clearCandidates() {
        alternatives.removeAll(); candidates.removeAll(); found.removeAll(); services.removeAll(); confirmedName = nil
    }
    func inspect() {
        guard !scanning, level == nil else { return }
        UserDefaults.standard.removeObject(forKey: "clipBatteryLink")
        reset(); clearCandidates(); selection = nil
        lastScan = nil; inspecting = true
        refresh()
    }
    func confirm(_ id: UUID) {
        guard let candidate = alternatives[id], !scanning else { return }
        reset(); selection = id
        confirmedName = candidates[id]
        if let uid = UserDefaults.standard.string(forKey: "hfpUID"), let model = confirmedName {
            UserDefaults.standard.set(["audio":uid,"peripheral":id.uuidString,"model":model], forKey: "clipBatteryLink")
        }
        alternatives.removeAll(); candidates.removeAll()
        connect(candidate)
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            central.registerForConnectionEvents(options: [.serviceUUIDs: serviceIDs])
        } else { clearCandidates() }
        refresh()
    }
    func centralManager(_ central: CBCentralManager, connectionEventDidOccur event: CBConnectionEvent, for peripheral: CBPeripheral) {
        guard event == .peerConnected, device == nil else { return }
        if scanning { consider(peripheral, alias: nil) }
        else if peripheral.identifier == selection || ClipIdentity.nameMatches([peripheral.name], target) { refresh() }
    }
    private func consider(_ p: CBPeripheral, alias: String?) {
        let names = [alias, p.name]
        if p.identifier == selection || (selection == nil && ClipIdentity.nameMatches(names, target)) {
            found[p.identifier] = p
        } else if let model = names.compactMap({ $0 }).first(where: ClipIdentity.isModel) {
            alternatives[p.identifier] = p
            candidates[p.identifier] = model
        }
    }
    func refresh() {
        guard let central, !target.isEmpty else { return }
        if central.state != .poweredOn {
            reset()
            reason = central.state == .unauthorized ? "请在系统设置中允许余音使用蓝牙。" : "请检查 iPhone 蓝牙是否开启。"
            return
        }
        if !audioMatches && !isRecording && level != nil {
            reset(); reason = "耳机未连接"
            return
        }
        if Date().timeIntervalSince(updated) > 1800 && level != nil {
            level = nil; parts = [:]; measured = nil; reason = "等待耳机更新电量"
        }
        if let device, response?.isNotifying == true {
            query(device)
            return
        }
        if let device, let characteristic, device.state == .connected {
            if characteristic.properties.contains(.read) { device.readValue(for: characteristic) }
            return
        }
        guard !scanning, device == nil else { return }
        found.removeAll()
        let connected = central.retrieveConnectedPeripherals(withServices: serviceIDs)
        for p in connected { consider(p, alias: nil) }
        let systemConnected = !found.isEmpty
        diagnostic("已连接服务设备数 \(connected.count)，匹配 \(found.count)")
        if !inspecting, found.isEmpty, selection == nil, audioMatches {
            let matches = connected.filter { p in
                ClipIdentity.isModel(p.name ?? "") && Self.clipIDs.allSatisfy { service in
                    central.retrieveConnectedPeripherals(withServices: [service]).contains { $0.identifier == p.identifier }
                }
            }
            if matches.count == 1, let p = matches.first {
                confirmedName = p.name
                alternatives.removeAll(); candidates.removeAll()
                reusedSystemLink = true
                connect(p); return
            }
        }
        if systemConnected, found.count == 1, let match = found.values.first, !inspecting {
            reusedSystemLink = true
            connect(match); return
        }
        if !inspecting && selection != nil && connected.isEmpty {
            // 系统无现成共享 BLE 连接时，不再每分钟主动重连折腾蓝牙以节省电量
            return
        }
        let manual = inspecting
        inspecting = false
        guard manual || Date().timeIntervalSince(lastScan ?? .distantPast) > 180 else { return }
        alternatives.removeAll(); candidates.removeAll()
        scanning = true; lastScan = Date(); scanID = UUID()
        let current = scanID
        reason = "正在查找耳机的电池服务…"
        scanDevices.removeAll(); vendorDevices.removeAll()
        central.scanForPeripherals(withServices: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + (manual || Config.demo ? 30 : 7)) { [weak self] in
            guard let self, self.scanning, self.scanID == current else { return }
            self.central?.stopScan(); self.scanning = false
            self.diagnostic("蓝牙扫描去重数量 \(self.scanDevices.count)，华为厂商标识数量 \(self.vendorDevices.count)")
            self.scanDevices.removeAll(); self.vendorDevices.removeAll()
            self.diagnostic("匹配设备 \(self.found.count)，待确认型号 \(self.candidates.count)")
            if self.found.count == 1, let candidate = self.found.values.first {
                self.reusedSystemLink = false
                self.connect(candidate)
            } else if self.found.isEmpty, !manual, self.selection == nil, self.audioMatches,
                      self.alternatives.count == 1, let candidate = self.alternatives.values.first {
                self.diagnostic("唯一型号候选，建立低功耗连接并核对服务")
                self.reusedSystemLink = false
                self.connect(candidate)
            } else if self.found.count > 1 {
                self.reason = "发现多个同名设备，暂不显示电量。"
            } else {
                self.reason = self.candidates.isEmpty ? "未检测到可匹配的耳机电池服务。" : "广播名称与音频名称不同，请确认是否是你的耳机。"
            }
            self.found.removeAll()
        }
    }
    private var lastScan: Date?
    private var found = [UUID: CBPeripheral]()
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard scanning else { return }
        let alias = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        if testing {
            scanDevices.insert(peripheral.identifier)
            if let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
               data.starts(with: [0x7d, 0x02]), vendorDevices.insert(peripheral.identifier).inserted {
                let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
                diagnostic("华为广播字节数 \(data.count)，服务 " + services.map { $0.uuidString }.joined(separator: ","))
            }
            let names = [alias, peripheral.name].compactMap { $0 }
            if names.contains(where: { ClipIdentity.isModel($0) || ClipIdentity.nameMatches([$0], target) }) {
                let uuids = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []).map { $0.uuidString }.joined(separator: ",")
                let mfg = (advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data)?.map { String(format: "%02x", $0) }.joined() ?? "none"
                let sdata = (advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] ?? [:]).map { "\($0.key.uuidString): \($0.value.map { String(format: "%02x", $0) }.joined())" }.joined(separator: "; ")
                diagnostic("候选广播[\(names.first ?? "")] uuids=[\(uuids)] mfg=[\(mfg)] sdata=[\(sdata)]")
            }
        }
        consider(peripheral, alias: alias)
    }
    private func diagnostic(_ text: String) {
        guard testing || (Config.demo && ProcessInfo.processInfo.arguments.contains("-check-native")) else { return }
        let url = SnapTool.docs.appending(path: "battery-62.txt")
        let previous = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (previous + text + "\n").write(to: url, atomically: true, encoding: .utf8)
    }
    private func connect(_ match: CBPeripheral) {
        guard let central else { return }
        device = match; match.delegate = self
        reason = "正在读取耳机电量"
        central.connect(match)
        let attempt = UUID()
        scanID = attempt
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self, self.scanID == attempt, self.device === match, self.level == nil else { return }
            if self.response?.isNotifying == true {
                self.reason = "等待耳机更新电量"
                return
            }
            self.reset(); self.reason = self.services.isEmpty ? "耳机没有返回可用的电量。" : "已识别耳机，未发现标准电量读数。"
        }
    }
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === device else { return }
        peripheral.discoverServices(nil)
    }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if peripheral === device {
            let errText = error.map { let ns = $0 as NSError; return " (\(ns.domain):\(ns.code) \($0.localizedDescription))" } ?? ""
            let wasWriting = Date().timeIntervalSince(lastWriteTime) < 2.0
            let wasReused = reusedSystemLink
            if wasWriting {
                writeCausedDisconnect = true
                diagnostic("写入后2秒内断连\(errText)")
            } else {
                diagnostic("电量连接已断开\(errText)")
            }
            if (audioMatches || isRecording) && level != nil {
                disconnectLink()
                diagnostic("耳机音频在线，保留最近电量 \(level!)%")
            } else {
                reset()
                reason = "电量连接已断开。"
            }
            if wasReused && wasWriting {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    self?.refresh()
                }
            }
        }
    }
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        if peripheral === device {
            let errText = error.map { let ns = $0 as NSError; return " (\(ns.domain):\(ns.code) \($0.localizedDescription))" } ?? ""
            diagnostic("无法连接耳机电池服务\(errText)")
            if (audioMatches || isRecording) && level != nil {
                disconnectLink()
            } else {
                reset(); reason = "无法连接耳机电池服务。"
            }
        }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard p === device else { return }
        self.services = (p.services ?? []).map { $0.uuid.uuidString }.sorted()
        diagnostic("匹配耳机公开服务 " + self.services.joined(separator: ", "))
        let services = p.services?.filter { $0.uuid == Pendant.batteryService } ?? []
        if let available = p.services, Self.clipIDs.allSatisfy({ id in available.contains { $0.uuid == id } }),
           available.contains(where: { $0.uuid == Self.clipService }),
           selection == p.identifier || audioMatches {
            for svc in available where Self.clipIDs.contains(svc.uuid) {
                p.discoverCharacteristics(svc.uuid == Self.clipService ? [Self.receiver, Self.sender] : nil, for: svc)
            }
            return
        }
        guard selection == p.identifier || ClipIdentity.nameMatches([p.name],target) else {
            reset(); reason = "耳机服务不匹配，未采用该设备。"; return
        }
        guard services.count == 1, let service = services.first else {
            reset(); reason = "耳机未提供可确认的单一电量。"; return
        }
        p.discoverCharacteristics([Pendant.batteryLevel], for: service)
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard p === device else { return }
        if Self.clipIDs.contains(service.uuid) && service.uuid != Self.clipService {
            for ch in service.characteristics ?? [] where ch.properties.contains(.notify) {
                p.setNotifyValue(true, for: ch)
            }
            return
        }
        if service.uuid == Self.clipService {
            guard let rx = service.characteristics?.first(where: { $0.uuid == Self.receiver && $0.properties.contains(.notify) }),
                  let tx = service.characteristics?.first(where: { $0.uuid == Self.sender && $0.properties.contains(.writeWithoutResponse) }) else {
                reset(); reason = "当前耳机不支持电量查询"; return
            }
            response = rx; request = tx
            p.setNotifyValue(true, for: rx)
            return
        }
        guard let ch = service.characteristics?.first(where: { $0.uuid == Pendant.batteryLevel }) else {
            reset(); reason = "耳机未提供电量读数。"; return
        }
        characteristic = ch
        if ch.properties.contains(.notify) { p.setNotifyValue(true, for: ch) }
        if ch.properties.contains(.read) { p.readValue(for: ch) }
        else if !ch.properties.contains(.notify) { reason = "电量不可读。" }
    }
    // FD21 只发送 OpenFreebuds 的 01 01 握手 / 01 08 电量读取请求，不修改耳机配置。
    private func query(_ p: CBPeripheral) {
        guard p === device, p.state == .connected, let request, response?.isNotifying == true,
              p.canSendWriteWithoutResponse, Date().timeIntervalSince(lastQuery) >= 25 else { return }
        if reusedSystemLink && writeCausedDisconnect { return }
        lastQuery = Date()
        lastWriteTime = lastQuery
        diagnostic("FD21 查询电量 " + String(Int(lastQuery.timeIntervalSince1970)))
        p.writeValue(ClipPower.request, for: request, type: .withoutResponse)
    }
    private func sendLinkHandshake(_ p: CBPeripheral) {
        guard p === device, p.state == .connected, let request, response?.isNotifying == true,
              p.canSendWriteWithoutResponse else { return }
        lastWriteTime = Date()
        diagnostic("FD21 握手 0101")
        p.writeValue(ClipPower.linkRequest, for: request, type: .withoutResponse)
    }
    func peripheralIsReady(toSendWriteWithoutResponse p: CBPeripheral) {
        if level != nil { query(p) }
    }
    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor ch: CBCharacteristic, error: Error?) {
        guard p === device else { return }
        if ch !== response {
            diagnostic("辅助通知 \(ch.uuid.uuidString) \(ch.isNotifying) \(error?.localizedDescription ?? "")")
            return
        }
        guard ch.isNotifying else { reset(); reason = "无法订阅耳机电量"; return }
        let attempt = UUID()
        linkAttemptID = attempt
        diagnostic("FD21 订阅成功 reused=\(reusedSystemLink)，等待2.5秒被动推送")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, self.device === p, self.linkAttemptID == attempt,
                  self.level == nil, p.state == .connected else { return }
            if self.reusedSystemLink {
                self.query(p)
            } else {
                self.sendLinkHandshake(p)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    guard let self, self.device === p, self.linkAttemptID == attempt,
                          !self.handshakeDone, self.level == nil, p.state == .connected else { return }
                    self.query(p)
                }
            }
        }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard p === device else { return }
        if testing, let raw = ch.value, !raw.isEmpty {
            let head = raw.prefix(10).map { String(format: "%02x", $0) }.joined()
            diagnostic("通知 \(ch.uuid.uuidString) len=\(raw.count) head=\(head)")
        }
        if ch === response {
            guard error == nil, let data = ch.value else { return }
            let readings = parser.accept(data)
            if !handshakeDone && parser.lastFrames.contains(where: { $0.service == 1 && $0.command == 1 }) {
                handshakeDone = true
                diagnostic("收到 0101 握手回复，150ms后发送 0108")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    guard let self, self.device === p else { return }
                    self.query(p)
                }
            }
            for reading in readings {
                guard let n = reading["overall"] ?? [reading["left"], reading["right"]].compactMap({ $0 }).filter({ $0 > 0 }).min() else { continue }
                diagnostic("校验成功 " + String(describing: reading) + " " + String(Int(Date().timeIntervalSince1970)))
                if selection == nil, let uid = UserDefaults.standard.string(forKey: "hfpUID"), let model = p.name, audioMatches {
                    selection = p.identifier; confirmedName = model
                    UserDefaults.standard.set(["audio":uid,"peripheral":p.identifier.uuidString,"model":model], forKey: "clipBatteryLink")
                }
                alternatives.removeAll(); candidates.removeAll()
                parts = reading; updated = Date(); measured = updated; level = n
                reason = "耳机电量已更新"
                if reusedSystemLink && !keepaliveProbed && !writeCausedDisconnect {
                    keepaliveProbed = true
                    let probeAttempt = linkAttemptID
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                        guard let self, self.device === p, self.linkAttemptID == probeAttempt,
                              p.state == .connected, !self.writeCausedDisconnect else { return }
                        self.diagnostic("共享连接保活探测：主动发送 0108")
                        self.query(p)
                    }
                }
            }
            return
        }
        guard ch === characteristic else { return }
        guard error == nil, let data = ch.value, data.count == 1, let value = data.first, value <= 100 else {
            level = nil; reason = "耳机未返回有效电量。"; return
        }
        diagnostic("电池服务返回 \(value)%")
        updated = Date(); measured = updated; level = Int(value); reason = "耳机报告的当前电量"
    }
}

struct BatteryBadge: View {
    @EnvironmentObject private var ear: Headset
    @StateObject private var battery = HeadsetBattery()
    @Environment(\.scenePhase) private var phase
    @State private var details = false
    let name: String
    let recording: Bool
    var body: some View {
        Button { battery.refresh(); details = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "headphones")
                if let n = battery.level {
                    Image(systemName: "battery.\(min(4,(n+12)/25)*25)percent").foregroundStyle(n <= 20 ? Color.orange : .green)
                    Text("\(n)%").monospacedDigit()
                } else { Text("电量暂不可用").foregroundStyle(.secondary) }
            }.font(.subheadline.weight(.medium)).padding(.horizontal, 15).padding(.vertical, 9)
                .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
        }.buttonStyle(.plain)
        .sheet(isPresented: $details) {
            NavigationStack {
                List {
                    Section {
                        if let confirmed = battery.confirmedName { LabeledContent("已确认耳机", value: confirmed) }
                        if let n = battery.level { LabeledContent("耳机电量", value: "\(n)%") }
                        if !battery.parts.isEmpty {
                            LabeledContent("左耳", value: battery.component("left"))
                            LabeledContent("右耳", value: battery.component("right"))
                            LabeledContent("充电盒", value: battery.component("case"))
                        }
                        if let date = battery.measured { LabeledContent("更新时间") { Text(date, style: .time) } }
                        else { Text(battery.reason).foregroundStyle(.secondary) }
                        if battery.scanning { ProgressView() }
                        if !recording && battery.level == nil {
                            Button("重新检测 30 秒") { battery.inspect() }.disabled(battery.scanning)
                        }
                    } header: { Text(name) } footer: {
                        if battery.level != nil { Text("— 表示耳机未报告有效读数。充电盒显示耳机最近上报的电量。") }
                        else { Text(recording ? "请等录音结束后再做开盖检测。" : "检测时让耳机靠近 iPhone，开盖后取出耳机。只选择你能确认的设备。") }
                    }
                    if !battery.candidates.isEmpty && battery.level == nil && !recording {
                        Section("待确认的蓝牙名称") {
                            ForEach(battery.candidates.keys.sorted(by: { $0.uuidString < $1.uuidString }), id: \.self) { id in
                                Button("确认是我的 " + (battery.candidates[id] ?? "FreeClip 2")) { battery.confirm(id) }
                                    .disabled(battery.scanning || battery.candidates.count != 1)
                            }
                        }
                    }
                    if battery.level == nil && !battery.services.isEmpty {
                        Section("耳机公开的蓝牙服务") {
                            ForEach(battery.services.indices, id: \.self) { i in Text(battery.services[i]).font(.caption.monospaced()) }
                        }
                    }
                }.navigationTitle("耳机电量").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("完成") { details = false } }
            }.presentationDetents([.medium, .large])
        }
        .task(id: name) {
            battery.watch(name, recording: recording)
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(60)) } catch { break }
                if phase == .active || ear.recording { battery.refresh() }
            }
        }
        .onReceive(battery.$level) { if !Config.demo { ear.reportBattery($0) } }
        .onChange(of: recording) { battery.watch(name, recording: recording) }
        .onChange(of: phase) { if phase == .active || ear.recording { battery.refresh() } }
    }
}
