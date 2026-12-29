import AVFoundation
import AVKit
import PhotosUI
import SwiftUI
import UIKit

let gold = Color(red: 1, green: 0.84, blue: 0.04)

/// 카메라 화면. 손가락 동작과 볼륨 버튼도 여기서 받는다
struct Finder: UIViewRepresentable {
    let cam: Camera
    /// 다른 창이 위에 떠 있을 땐 볼륨 버튼으로 찍지 않는다
    var active = true
    /// 필터가 없으면 기본 카메라 앱과 같은 애플 화면을 그대로 보여 준다
    var plain = false
    var tap: (CGPoint) -> Void, move: (CGSize, CGFloat, CGPoint, Bool) -> Void, press: () -> Void

    final class Pane: UIView, UIGestureRecognizerDelegate {
        var scale = 1.0 { didSet { setNeedsLayout() } }
        var me: Finder!, keys: UIInteraction?, glass: AVCaptureVideoPreviewLayer?
        /// 필터 화면으로 바뀔 때는 첫 장면이 그려질 틈을 주고 걷는다
        private var seeNo = 0, was: Bool?
        func see() {
            guard me.plain != was else { return }; was = me.plain; seeNo += 1; let n = seeNo
            if me.plain { hide(false) } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if n == self.seeNo { self.hide(true) } } }
        }
        private func hide(_ h: Bool) { guard let g = glass, g.isHidden != h else { return }; CATransaction.begin(); CATransaction.setDisableActions(true); g.isHidden = h; CATransaction.commit() }
        private var shift = CGSize.zero, grow: CGFloat = 1, at = CGPoint.zero
        override class var layerClass: AnyClass { CAMetalLayer.self }
        var metal: CAMetalLayer { layer as! CAMetalLayer }
        override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { DispatchQueue.main.async { self.me.cam.layerReady() } } }
        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin(); CATransaction.setDisableActions(true); glass?.frame = bounds; CATransaction.commit()
            let k = min(UIScreen.main.scale, 3) * CGFloat(scale); metal.contentsScale = UIScreen.main.scale
            metal.drawableSize = CGSize(width: max(1, (bounds.width * k).rounded()), height: max(1, (bounds.height * k).rounded()))
        }
        func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { !(a is UITapGestureRecognizer) && !(b is UITapGestureRecognizer) }
        @objc func onTap(_ g: UITapGestureRecognizer) { let q = g.location(in: self); me.tap(CGPoint(x: q.x / bounds.width, y: q.y / bounds.height)) }
        @objc func onPan(_ g: UIPanGestureRecognizer) { if g.state == .began { shift = .zero }; let t = g.translation(in: self); shift = CGSize(width: t.x, height: t.y); if grow == 1 || g.numberOfTouches >= 2 { at = g.location(in: self) }; send(g) }
        @objc func onPinch(_ g: UIPinchGestureRecognizer) { if g.state == .began { grow = 1 }; if g.numberOfTouches >= 2 { grow = g.scale; at = g.location(in: self) }; send(g) }
        private func send(_ g: UIGestureRecognizer) {
            let end = g.state == .ended || g.state == .cancelled || g.state == .failed
            me.move(shift, grow, CGPoint(x: at.x - bounds.midX, y: at.y - bounds.midY), end)
            if end { shift = .zero; grow = 1; if let p = gestureRecognizers?.compactMap({ $0 as? UIPanGestureRecognizer }).first { p.setTranslation(.zero, in: self) }; if let p = gestureRecognizers?.compactMap({ $0 as? UIPinchGestureRecognizer }).first { p.scale = 1 } }
        }
    }
    func makeUIView(context: Context) -> Pane {
        let v = Pane(); v.me = self; v.backgroundColor = .black
        v.metal.device = Engine.shared.dev; v.metal.pixelFormat = .bgra8Unorm; v.metal.framebufferOnly = true; v.metal.colorspace = Engine.rgb; v.metal.isOpaque = true
        for g in [UITapGestureRecognizer(target: v, action: #selector(Pane.onTap)), UIPanGestureRecognizer(target: v, action: #selector(Pane.onPan)), UIPinchGestureRecognizer(target: v, action: #selector(Pane.onPinch))] { g.delegate = v; v.addGestureRecognizer(g) }
        if !Store.testing { let g = AVCaptureVideoPreviewLayer(session: cam.session); g.videoGravity = .resizeAspectFill; g.isHidden = !plain; v.layer.addSublayer(g); v.glass = g; cam.glass = g }
        cam.layer = v.metal; cam.onSlow = { [weak v] s in v?.scale = s }
        #if !targetEnvironment(macCatalyst)
        if #available(iOS 17.2, *) { let k = AVCaptureEventInteraction { [weak v] e in if e.phase == .ended { v?.me.press() } }; v.keys = k; v.addInteraction(k) }
        #endif
        return v
    }
    func updateUIView(_ v: Pane, context: Context) {
        v.me = self; v.see()
        #if !targetEnvironment(macCatalyst)
        if #available(iOS 17.2, *) { (v.keys as? AVCaptureEventInteraction)?.isEnabled = active }
        #endif
    }
}

/// 화면 옆의 세로 막대
struct SideBar: View {
    let title: String; @Binding var value: Double; let range: ClosedRange<Double>; var zero: Double? = nil; let turn: Angle, room: Double; var hold: (Bool) -> Void = { _ in }
    @State private var from: Double?; @GestureState private var held = false
    var body: some View {
        GeometryReader { g in
            let h = g.size.height - 24, t = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .top) {
                Capsule().fill(.white.opacity(0.65)).frame(width: 2).frame(maxHeight: .infinity)
                if let z = zero { Capsule().fill(.white).frame(width: 9, height: 2).offset(y: 11 + h * (1 - (z - range.lowerBound) / (range.upperBound - range.lowerBound))) }
                Circle().fill(.white).frame(width: 22, height: 22).offset(y: 1 + h * (1 - t))
            }
            .frame(maxWidth: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).updating($held) { _, h, _ in h = true }.onChanged { d in
                if from == nil { from = value }
                var v = clamp(from! - Double(d.translation.height / h) * (range.upperBound - range.lowerBound), range.lowerBound, range.upperBound)
                if let z = zero, abs(v - z) < (range.upperBound - range.lowerBound) * 0.03 { v = z }
                value = v
            }.onEnded { _ in from = nil })
        }
        // 알림이나 전화로 손짓이 끊겨도 held는 저절로 풀린다
        .onChange(of: held) { h in if !h { from = nil }; hold(h) }.onDisappear { if from != nil { from = nil; hold(false) } }
        .overlay(Text(title).font(.system(size: 12, weight: .semibold)).fixedSize().rotationEffect(turn).offset(y: turn == .zero ? -22 : -38), alignment: .top)
        .shadow(color: .black.opacity(0.5), radius: 2).frame(width: 44, height: clamp(room - (turn == .zero ? 60 : 110), 90, 200))
        .accessibilityElement().accessibilityLabel(title).accessibilityValue("\(Int(value * 100))")
        .accessibilityAdjustableAction { d in let s = (range.upperBound - range.lowerBound) / 10; value = clamp(value + (d == .increment ? s : -s), range.lowerBound, range.upperBound) }
    }
}

struct RowBar: View {
    let title: String; @Binding var value: Double; let range: ClosedRange<Double>
    var body: some View {
        HStack(spacing: 14) {
            Text(title).font(.system(size: 14, weight: .semibold)).frame(width: 30, alignment: .leading)
            Slider(value: $value, in: range).tint(gold).accessibilityLabel(title)
            Text("\(Int((value * 100).rounded()))").font(.system(size: 13).monospacedDigit()).foregroundColor(.gray).frame(width: 36, alignment: .trailing)
        }.frame(height: 36)
    }
}

/// 필터 동그라미는 그 필터의 본보기 사진이다. 카메라 장면은 쓰지 않는다
struct LookStrip: View {
    let names: [String]; @Binding var now: String; let photo: (String) -> URL?; var make: (() -> Void)? = nil; var drop: ((String) -> Void)? = nil; var mine: Set<String> = []
    var body: some View {
        ScrollViewReader { r in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(names, id: \.self) { n in
                        Button { now = n } label: { cell(n, on: n == now, Group { if let u = photo(n) { Thumb(url: u) } else if n == "없음" { Image(systemName: "circle.slash").font(.system(size: 19)).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(white: 0.14)) } else { Text(String(n.prefix(1))).font(.system(size: 17, weight: .bold)).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(white: 0.14)) } }) }
                            .id(n).contextMenu { if mine.contains(n) { Button(role: .destructive) { drop?(n) } label: { Label("필터 지우기", systemImage: "trash") } } }
                    }
                    if let m = make { Button(action: m) { cell("만들기", on: false, Image(systemName: "plus").frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(white: 0.14))) } }
                }.padding(.horizontal, 10)
            }
            .onAppear { r.scrollTo(now, anchor: .center) }
        }.frame(height: 72)
    }
    private func cell<V: View>(_ n: String, on: Bool, _ v: V) -> some View {
        VStack(spacing: 6) {
            v.frame(width: 46, height: 46).clipShape(Circle()).padding(2.5).overlay(Circle().stroke(on ? gold : .clear, lineWidth: 2.2))
            Text(n).font(.system(size: 11, weight: on ? .bold : .regular)).foregroundColor(on ? gold : Color(white: 0.75)).lineLimit(1).fixedSize()
        }.frame(minWidth: 58)
    }
}

/// 앨범에서 고르기. 보관함 권한이 필요 없다
struct Picker: UIViewControllerRepresentable {
    let limit: Int, done: ([URL]) -> Void
    final class C: NSObject, PHPickerViewControllerDelegate {
        let done: ([URL]) -> Void; init(_ d: @escaping ([URL]) -> Void) { done = d }
        func picker(_ p: PHPickerViewController, didFinishPicking r: [PHPickerResult]) {
            // iCloud 사진은 받는 데 시간이 걸린다. 멈춘 게 아니라는 걸 보여 준다
            if !r.isEmpty { let w = UIActivityIndicatorView(style: .large); w.backgroundColor = UIColor.black.withAlphaComponent(0.45); w.color = .white; w.frame = p.view.bounds; w.autoresizingMask = [.flexibleWidth, .flexibleHeight]; w.startAnimating(); p.view.addSubview(w); p.view.isUserInteractionEnabled = false }
            var out = [URL?](repeating: nil, count: r.count); let g = DispatchGroup(), q = DispatchQueue(label: "pick")
            for (i, x) in r.enumerated() where x.itemProvider.hasItemConformingToTypeIdentifier("public.image") { g.enter(); x.itemProvider.loadFileRepresentation(forTypeIdentifier: "public.image") { u, _ in
                // 여러 장을 골라도 메모리가 넘치지 않게 파일로 받아 둔다
                let t = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), ok = u.map { (try? FileManager.default.copyItem(at: $0, to: t)) != nil } ?? false
                q.async { out[i] = ok ? t : nil; g.leave() }
            } }
            g.notify(queue: .main) { self.done(q.sync { out.compactMap { $0 } }) }
        }
    }
    func makeCoordinator() -> C { C(done) }
    func makeUIViewController(context: Context) -> PHPickerViewController { var c = PHPickerConfiguration(); c.filter = .images; c.selectionLimit = limit; c.preferredAssetRepresentationMode = .current; let v = PHPickerViewController(configuration: c); v.delegate = context.coordinator; return v }
    func updateUIViewController(_ v: PHPickerViewController, context: Context) {}
}
