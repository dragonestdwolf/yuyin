import Network
import Foundation

/// 手机端只绑定回环。Mac 通过有线 usbmuxd 建立待用连接。
final class USBLink {
    static let shared = USBLink()
    static let url = "http://127.0.0.1:14450"
    private let queue = DispatchQueue(label: "yuyin.usb")
    private var listeners = [NWListener]()
    private var incoming = [NWConnection]()
    private var available = [NWConnection]()
    private var pairs = [ObjectIdentifier: NWConnection]()
    func ensureRunning() {
        queue.async {
            let healthy = self.listeners.count == 2 && self.listeners.allSatisfy {
                if case .ready = $0.state { return true }
                if case .setup = $0.state { return true }
                return false
            }
            if !healthy {
                self.stopAll()
                self.startLocked()
            }
        }
    }
    func start() {
        queue.async {
            if self.listeners.isEmpty { self.startLocked() }
        }
    }
    private func stopAll() {
        listeners.forEach { $0.cancel() }
        listeners.removeAll()
        incoming.forEach { $0.cancel() }
        incoming.removeAll()
        available.forEach { $0.cancel() }
        available.removeAll()
        pairs.values.forEach { $0.cancel() }
        pairs.removeAll()
    }
    private func startLocked() {
        let file = URL.applicationSupportDirectory.appending(path: "usb-key")
        guard listeners.isEmpty, let key = try? Data(contentsOf: file), key.count == 32 else { return }
        do {
            for port: UInt16 in [24450,14450] {
                let params = NWParameters.tcp
                params.allowLocalEndpointReuse = true
                params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
                let listener = try NWListener(using: params)
                listener.stateUpdateHandler = { [weak self, weak listener] state in
                    guard let self, let listener else { return }
                    if case .failed = state {
                        self.listeners.removeAll { $0 === listener }
                        listener.cancel()
                    }
                }
                listener.newConnectionHandler = { [self] c in
                    c.stateUpdateHandler = { [weak c] state in
                        guard let c else { return }
                        switch state {
                        case .failed, .cancelled: self.drop(c)
                        default: break
                        }
                    }
                    c.start(queue: queue)
                    if port == 24450 {
                        c.receive(minimumIncompleteLength: 32, maximumLength: 32) { data,_,_,_ in
                            guard data == key else { c.cancel(); return }
                            c.send(content: Data([33]), completion: .idempotent)
                            self.available.append(c)
                            self.match()
                        }
                    } else {
                        incoming.append(c)
                        match()
                        queue.asyncAfter(deadline: .now()+3) {
                            if self.incoming.contains(where: { $0 === c }) { self.drop(c) }
                        }
                    }
                }
                listener.start(queue: queue)
                listeners.append(listener)
            }
        } catch { stopAll() }
    }
    private func match() {
        while !incoming.isEmpty && !available.isEmpty {
            let a = incoming.removeFirst(), b = available.removeFirst()
            pairs[ObjectIdentifier(a)] = b
            pairs[ObjectIdentifier(b)] = a
            pipe(a,b); pipe(b,a)
        }
    }
    private func drop(_ c: NWConnection) {
        incoming.removeAll { $0 === c }
        available.removeAll { $0 === c }
        if let other = pairs.removeValue(forKey: ObjectIdentifier(c)) {
            pairs.removeValue(forKey: ObjectIdentifier(other))
            other.cancel()
        }
        c.cancel()
    }
    private func pipe(_ a: NWConnection, _ b: NWConnection) {
        a.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data,_,end,error in
            guard let data, !data.isEmpty else { self.drop(a); return }
            b.send(content: data, completion: .contentProcessed { err in
                if end || error != nil || err != nil { self.drop(a) }
                else { self.pipe(a,b) }
            })
        }
    }
}
