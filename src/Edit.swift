import SwiftUI
import UIKit

/// 찍은 뒤 보정. 찍은 원본이나 앨범 사진에 필터를 다시 입힌다
struct Edit: View {
    enum Source: Identifiable { case taken(Taken), album(Data); var id: String { switch self { case .taken(let t): return "t" + t.id; case .album(let d): return "a\(d.count)" } } }
    let source: Source
    @EnvironmentObject var s: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var m = Darkroom()
    @State private var shot: Taken?; @State private var data: Data?; @State private var look = "재원"; @State private var amt = 1.0; @State private var ev = 0.0; @State private var grain = 0.0; @State private var raw = false; @State private var saving = false; @State private var saved = false; @State private var icons: [String: UIImage] = [:]

    private var names: [String] { let a = s.names; return shot?.ref != nil && !a.contains("사진처럼") ? a + ["사진처럼"] : a }
    /// 저장할 모습. 원본을 누르고 있어도 바뀌지 않는다
    private var made: Engine.Paint { .init(look: s.look(look, ref: shot?.ref), amt: amt, ev: ev, grain: grain) }
    private var paint: Engine.Paint { raw ? .init(look: nil) : made }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "chevron.left").font(.system(size: 20, weight: .semibold)).frame(width: 48, height: 44) }.accessibilityLabel("뒤로")
                Spacer()
                Text("누르는 동안 원본").font(.system(size: 13, weight: .semibold)).foregroundColor(raw ? gold : .white).padding(.horizontal, 14).frame(height: 34).background(Color(white: 0.14)).clipShape(Capsule())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if !raw { raw = true } }.onEnded { _ in raw = false })
                Spacer()
                Button(action: save) { Group { if saving { ProgressView().tint(.black) } else { Text(saved ? "저장됨" : "저장") } }.font(.system(size: 15, weight: .bold)).foregroundColor(.black).frame(width: 66, height: 36).background(saved ? Color(white: 0.6) : gold).clipShape(Capsule()) }.disabled(saving || saved || m.image == nil).padding(.trailing, 10)
            }.frame(height: 48)
            ZStack {
                Zoomer(image: m.image) { step in turn(step) }
                if m.failed { Text("이 사진은 열 수 없어요").foregroundColor(.gray) } else if m.image == nil { ProgressView().tint(.white) }
                VStack { if let t = s.said { Text(t).font(.system(size: 13.5, weight: .medium)).padding(.horizontal, 14).padding(.vertical, 9).background(Color.black.opacity(0.7)).clipShape(RoundedRectangle(cornerRadius: 12)).padding(12) }; Spacer() }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            if shot != nil, s.shots.count > 1 { roll }
            LookStrip(names: names, now: $look, icons: icons).padding(.top, 10)
            VStack(spacing: 2) {
                RowBar(title: "세기", value: $amt, range: 0.2...1.5).disabled(look == "없음").opacity(look == "없음" ? 0.35 : 1)
                RowBar(title: "밝기", value: $ev, range: -1...1)
                RowBar(title: "입자", value: $grain, range: 0...1)
            }.padding(.horizontal, 20).padding(.vertical, 8)
        }
        .foregroundColor(.white).background(Color.black.ignoresSafeArea())
        .onAppear(perform: load)
        .onChange(of: look) { _ in draw() }.onChange(of: amt) { _ in draw() }.onChange(of: ev) { _ in draw() }.onChange(of: grain) { _ in draw() }
        .onChange(of: raw) { _ in m.draw(paint) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in m.draw(paint) }
    }
    /// 최근에 찍은 사진들
    private var roll: some View {
        ScrollViewReader { r in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 4) { ForEach(s.shots) { t in Button { open(t) } label: { Thumb(url: t.thumb).frame(width: 38, height: 38).clipShape(RoundedRectangle(cornerRadius: 5)).overlay(RoundedRectangle(cornerRadius: 5).stroke(t.id == shot?.id ? Color.white : .clear, lineWidth: 2)) }.id(t.id).accessibilityLabel("찍은 사진") } }.padding(.horizontal, 12)
            }.onChange(of: shot?.id) { i in withAnimation { r.scrollTo(i, anchor: .center) } }
        }.frame(height: 44).padding(.top, 8)
    }

    private func draw() { saved = false; m.draw(paint) }
    private func load() { switch source { case .taken(let t): open(t); case .album(let d): data = d; look = s.p.look == "사진처럼" ? "재원" : s.p.look; amt = s.p.amt; begin(nil, nil) } }
    /// 저장하는 동안엔 다른 사진으로 넘기지 않는다
    private func open(_ t: Taken) { guard !saving else { return }; shot = t; look = t.look; amt = t.amt; ev = t.ev; grain = 0; data = try? Data(contentsOf: t.original); begin(t.ratio, t.tone) }
    private func turn(_ step: Int) { guard let t = shot, let i = s.shots.firstIndex(where: { $0.id == t.id }), s.shots.indices.contains(i + step) else { return }; open(s.shots[i + step]) }
    private func begin(_ r: Double?, _ t: Tone?) {
        saved = false; let list = names.map { ($0, s.look($0, ref: shot?.ref)) }
        m.open(data, r, t, paint) { b, tone in
            var o: [String: UIImage] = [:]; for (n, l) in list { if let q = Engine.shared.render(b, 132, 132, tone, .init(look: l)), let i = Engine.image(q) { o[n] = UIImage(cgImage: i) } }
            DispatchQueue.main.async { icons = o }
        }
    }
    private func save() {
        guard let d = data else { return }
        saving = true; let hold = Hold(), p = made, r = shot?.ratio, tone = m.tone; var t = shot; t?.look = look; t?.amt = amt; t?.ev = ev
        s.line.async {
            let o = s.develop(d, ratio: r, tone: tone, look: p.look, amt: p.amt, ev: p.ev, grain: p.grain)
            guard let o = o else { return DispatchQueue.main.async { saving = false; hold.end(); s.say("저장하지 못했어요. 한 번 더 눌러 주세요.") } }
            Store.toAlbum(o) { ok in saving = false; hold.end(); saved = ok; if ok { if let t = t { s.mark(t); shot = t } }; s.say(ok ? "사진 앱에 새 사진으로 저장했어요" : "사진 앱에 저장하지 못했어요. 설정에서 ‘포즈’의 사진 권한을 켜 주세요.", ok ? 2.4 : 5) }
        }
    }
}

/// 보정 화면의 미리보기. 막대를 빨리 움직여도 마지막 값만 그린다
final class Darkroom: ObservableObject {
    @Published private(set) var image: UIImage?
    @Published private(set) var failed = false
    private(set) var tone: Tone?
    private let q = DispatchQueue(label: "darkroom", qos: .userInteractive)
    private var src: CVPixelBuffer?, size = (0, 0), want: Engine.Paint?, running = false, no = 0

    func open(_ d: Data?, _ ratio: Double?, _ t: Tone?, _ p: Engine.Paint, then: @escaping (CVPixelBuffer, Tone?) -> Void) {
        no += 1; let n = no; failed = false; src = nil; want = nil
        q.async {
            guard let d = d, let b = Engine.open(d, side: 1700) else { return DispatchQueue.main.async { if n == self.no { self.failed = true; self.image = nil } } }
            let W = CVPixelBufferGetWidth(b), H = CVPixelBufferGetHeight(b), z = ratio.map { Engine.crop(W, H, $0) } ?? (W, H), tone = t ?? Engine.measure(b)
            DispatchQueue.main.async { guard n == self.no else { return }; self.src = b; self.size = z; self.tone = tone; self.draw(p) }
            then(b, tone)
        }
    }
    func draw(_ p: Engine.Paint) {
        want = p; guard !running, let b = src else { return }
        running = true; want = nil; let (w, h) = size, t = tone, n = no
        q.async {
            let im = Engine.shared.render(b, w, h, t, p).flatMap(Engine.image).map { UIImage(cgImage: $0) }
            DispatchQueue.main.async { self.running = false; if n == self.no, let im = im { self.image = im }; if let p = self.want { self.draw(p) } }
        }
    }
}

/// 두 손가락으로 키워 보기, 옆으로 밀어 다음 사진
struct Zoomer: UIViewRepresentable {
    let image: UIImage?, swipe: (Int) -> Void
    final class Box: UIScrollView, UIScrollViewDelegate {
        let pic = UIImageView(); var swipe: ((Int) -> Void)?
        override func layoutSubviews() { super.layoutSubviews(); if zoomScale == 1 { pic.frame = bounds; contentSize = bounds.size } }
        func viewForZooming(in s: UIScrollView) -> UIView? { pic }
        @objc func twice(_ g: UITapGestureRecognizer) { if zoomScale > 1 { setZoomScale(1, animated: true) } else { let p = g.location(in: pic); zoom(to: CGRect(x: p.x - bounds.width / 6, y: p.y - bounds.height / 6, width: bounds.width / 3, height: bounds.height / 3), animated: true) } }
        @objc func side(_ g: UISwipeGestureRecognizer) { if zoomScale == 1 { swipe?(g.direction == .left ? 1 : -1) } }
    }
    func makeUIView(context: Context) -> Box {
        let b = Box(); b.delegate = b; b.maximumZoomScale = 5; b.showsVerticalScrollIndicator = false; b.showsHorizontalScrollIndicator = false; b.pic.contentMode = .scaleAspectFit; b.addSubview(b.pic); b.contentInsetAdjustmentBehavior = .never
        let t = UITapGestureRecognizer(target: b, action: #selector(Box.twice)); t.numberOfTapsRequired = 2; b.addGestureRecognizer(t)
        for d in [UISwipeGestureRecognizer.Direction.left, .right] { let g = UISwipeGestureRecognizer(target: b, action: #selector(Box.side)); g.direction = d; b.addGestureRecognizer(g) }
        return b
    }
    func updateUIView(_ b: Box, context: Context) { b.swipe = swipe; if b.pic.image?.size != image?.size { b.zoomScale = 1; b.setNeedsLayout() }; b.pic.image = image }
}
