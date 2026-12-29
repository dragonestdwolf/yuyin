import SwiftUI

// 后台解码一次。开合都由 Core Animation 播放，避开停止录音时的主线程工作。
struct CaseMotion: UIViewRepresentable {
    let open: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    final class Player: UIView {
        private var frames = [CGImage]()
        private var opened: Bool?
        func prepare() {
            layer.contentsGravity = .resizeAspect
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let images = (1...31).compactMap { n -> CGImage? in
                    autoreleasepool {
                        guard let url = Bundle.main.url(forResource: String(format: "clip-%04d", n), withExtension: "png"),
                              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                            kCGImageSourceCreateThumbnailFromImageAlways: true,
                            kCGImageSourceThumbnailMaxPixelSize: 720,
                            kCGImageSourceShouldCacheImmediately: true
                        ] as CFDictionary)
                    }
                }
                DispatchQueue.main.async { self?.frames = images }
            }
        }
        func show(_ open: Bool, animated: Bool) {
            guard opened != open else { return }
            let wasReady = opened != nil
            opened = open
            let end = open ? 30 : 0
            let ready = frames.count == 31
            let current = layer.presentation()?.contents as AnyObject?
            let start = frames.firstIndex(where: { ($0 as AnyObject) === current }) ?? (open ? 0 : 30)
            layer.removeAnimation(forKey: "lid")
            layer.contents = ready ? frames[end] : UIImage(named: open ? "clip-0031.png" : "clip-0001.png")?.cgImage
            guard ready, animated, wasReady, start != end else { return }
            let motion = CAKeyframeAnimation(keyPath: "contents")
            motion.values = stride(from: start, through: end, by: open ? 1 : -1).map { frames[$0] }
            motion.calculationMode = .discrete
            motion.duration = Double(abs(end - start)) / 40
            layer.add(motion, forKey: "lid")
        }
    }
    func makeUIView(context: Context) -> Player {
        let view = Player()
        view.prepare()
        return view
    }
    func updateUIView(_ view: Player, context: Context) { view.show(open, animated: !reduceMotion) }
}
