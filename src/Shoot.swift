import SwiftUI
import UIKit

/// 찍는 화면
struct ShootView: View {
    @EnvironmentObject var s: Store
    @StateObject var cam = Camera()
    @Environment(\.scenePhase) private var phase
    @State private var spot0: Spot?; @State private var zoom0: Double?; @State private var aim: CGPoint?; @State private var aimNo = 0; @State private var left = 0; @State private var clock: Timer?; @State private var blink = false; @State private var glow = false; @State private var icons: [String: UIImage] = [:]
    @State private var plan = Plan(); @State private var awake = false; @State private var wakeNo = 0; @State private var holding = false; @State private var settled = false; @State private var last: Prefs?
    @State private var got: (Sheet, [URL])?; @State private var asking = false
    /// 위에 다른 창이 없어서 찍어도 되는 상태
    private var free: Bool { sheet == nil && cover == nil && !asking }
    @State private var sheet: Sheet?; @State private var cover: Cover?
    enum Sheet: Identifiable { case ref, album, tone; var id: Int { hashValue } }
    enum Cover: Identifiable { case lib, edit(Edit.Source); var id: String { switch self { case .lib: return "lib"; case .edit(let e): return e.id } } }

    private var lying: Bool { cam.side != 0 }
    private var turn: Angle { .degrees(Double(cam.side) * 90) }
    private var likeRef: Bool { s.p.ratio == "사진" && s.ref != nil }
    /// 저장될 사진의 가로/세로 비율
    private var out: Double {
        if likeRef { return clamp(s.ref!.ratio, 0.5, 1.91) }
        let r = Store.ratios.first { $0.0 == s.p.ratio }?.1 ?? 4.0 / 3; return lying != s.p.wide ? r : 1 / r
    }
    private var stage: Double { lying ? 1 / out : out }
    private var ratioName: String { let r = max(out, 1 / out), n = Store.ratios.min { abs($0.1 - r) < abs($1.1 - r) }!.0; return out > 1.01 ? n : n.split(separator: ":").reversed().joined(separator: ":") }

    /// 찍는 화면은 기본 카메라처럼 폭을 꽉 채운다. 크기와 자리는 비율로만 정하고, 고르는 줄을 여닫아도 변하지 않는다
    struct Plan: Equatable {
        static let top = 46.0, foot = 116.0, strip = 84.0
        var size = CGSize.zero, y = 0.0, over = 0.0, under = 0.0, covers = false
        /// 사진 아래 끝에서 아래 버튼까지 남은 틈. 줄이 이만큼은 사진을 덜 가린다
        var gap = 0.0
        init() {}
        init(_ z: CGSize, bottom: Double, stage: Double) {
            let w = min(Double(z.width), (Double(z.height) + bottom) * stage), h = w / stage, foot = Double(z.height) - Plan.foot, room = foot - Plan.top
            size = CGSize(width: w, height: h)
            // 사이에 들어가면 고르는 줄 자리를 남기고 가운데, 길면 버튼 밑으로 들어간다
            y = h <= room ? Plan.top + max(0, room - Plan.strip - h) / 2 : max(0, min(Plan.top, Double(z.height) + bottom - h))
            over = max(0, Plan.top - y); under = max(0, y + h - foot); gap = max(0, foot - y - h); covers = y + h > foot - Plan.strip + 4
        }
    }
    var body: some View {
        GeometryReader { g in
            let m = Plan(g.size, bottom: Double(g.safeAreaInsets.bottom), stage: stage)
            ZStack(alignment: .top) {
                finder(m).frame(maxWidth: .infinity).offset(y: m.y)
                VStack(spacing: 0) {
                    top.frame(height: Plan.top).background(shade(m.over > 0).ignoresSafeArea())
                    Spacer(minLength: 0).allowsHitTesting(false)
                    if shown { strip.frame(height: Plan.strip).background(shade(m.covers)).transition(.opacity) }
                    VStack(spacing: 0) {
                        HStack(spacing: 8) { tab("레퍼런스", "ref"); tab("필터", "look"); Button { sheet = .album } label: { Text("사진 보정").font(.system(size: 15, weight: .bold)).foregroundColor(Color(white: 0.68)).padding(.horizontal, 12).frame(height: 34).contentShape(Rectangle()) } }.frame(height: 34)
                        shutter.padding(.bottom, 10)
                    }.frame(height: Plan.foot).background(shade(m.under > 0).ignoresSafeArea())
                }
            }.frame(width: g.size.width, height: g.size.height, alignment: .top)
            .onAppear { plan = m }.onChange(of: m) { v in plan = v }
        }
        .foregroundColor(.white).background(Color.black.ignoresSafeArea())
        .overlay(Color.white.ignoresSafeArea().opacity(glow ? 1 : 0).allowsHitTesting(false))
        .onAppear { last = s.p; s.settle(); cam.willShoot = { blink = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { withAnimation(.easeOut(duration: 0.16)) { blink = false } } }; apply(); cam.start(front: s.p.front); demo(); settle() }
        .onChange(of: phase) { p in if p != .active { holding = false }; if p == .active { s.settle() }; if p == .active, cover == nil { cam.start(front: s.p.front) } else if p == .background { stopClock(); cam.hush(); cam.stop() } }
        .onChange(of: s.p) { _ in apply(); stir() }.onChange(of: s.ref) { _ in apply(); wake() }.onChange(of: stage) { v in cam.setSensorWide(v > 1.05) }.onChange(of: cam.hasSensorWide) { _ in cam.setSensorWide(stage > 1.05) }
        .onChange(of: s.p.tab) { _ in drawIcons() }.onChange(of: cam.state) { v in if v == .on { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { drawIcons() } } }.onChange(of: s.p.front) { _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { drawIcons() } }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("AVCaptureDeviceSubjectAreaDidChangeNotification"))) { _ in cam.sceneMoved() }
        .onChange(of: free) { f in if !f { stopClock() } }
        .sheet(item: $sheet, onDismiss: picked) { k in pick(k).ignoresSafeArea() }
        .fullScreenCover(item: $cover, onDismiss: { cam.start(front: s.p.front) }) { c in
            switch c {
            case .lib: Library { r in s.choose(r); cover = nil }.environmentObject(s)
            case .edit(let e): Edit(source: e).environmentObject(s)
            }
        }
    }

    /// 화면 크기가 정해진 뒤에, 줄이 사진을 덮는 폰에서는 닫은 채로 시작한다
    private func settle() {
        guard !settled else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if settled { return }
            var shut = plan.covers
            #if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
            if Mock.still { shut = false }
            #endif
            if shut { s.p.open = false }; settled = true
        }
    }
    /// 값을 만졌거나 줄을 새로 열었으면 막대를 보여 준다. 줄을 닫을 때는 보이지 않는다
    private func stir() {
        let p = s.p, o = last; last = p; guard let o = o else { return }
        if (p.op, p.amt, p.ev, p.look, p.tab) != (o.op, o.amt, o.ev, o.look, o.tab) || (p.open && !o.open) { wake() }
    }
    /// 고르는 줄이 실제로 보이는 상태
    private var shown: Bool { s.p.open && settled }
    private func shade(_ on: Bool) -> some View { Color.black.opacity(on ? 0.45 : 0) }
    private var strip: some View { Group { if s.p.tab == "ref" { refStrip } else { LookStrip(names: s.names, now: $s.p.look, icons: icons, make: { sheet = .tone }, drop: s.dropLook, mine: Set(s.looks.keys)) } } }
    /// 막대는 만지는 동안만 보이고, 손을 뗀 지 4초가 지나면 사라진다. 고르는 줄은 저절로 닫지 않는다
    private func wake() {
        wakeNo += 1; let n = wakeNo; if !awake { withAnimation(.easeOut(duration: 0.15)) { awake = true } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if n == wakeNo { rest() } }
    }
    /// 막대를 누르고 있는 동안에는 시간을 세지 않는다
    private func hold(_ on: Bool) { holding = on; if !on { wake() } }
    /// 사진을 덮고 있던 줄을 닫는다. 닫을 게 없으면 false
    @discardableResult private func tuck() -> Bool { guard shown, plan.covers else { return false }; withAnimation(.easeOut(duration: 0.15)) { s.p.open = false }; return true }
    private func rest() {
        if UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning { return }
        #if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
        if Mock.still { return }
        #endif
        if holding { return }
        if !free { return wake() }
        withAnimation(.easeOut(duration: 0.25)) { awake = false }
    }

    // MARK: 위
    private var top: some View {
        HStack {
            Button { let a = Camera.Flash.allCases, i = a.firstIndex(of: s.p.flash)!; s.p.flash = a[(i + 1) % 3]; s.say(["플래시 끔", "플래시 자동", "플래시 켬"][(i + 1) % 3], 1.2) } label: { icon(s.p.flash == .off ? "bolt.slash" : s.p.flash == .auto ? "bolt.badge.a" : "bolt.fill", s.p.flash != .off) }.accessibilityLabel("플래시")
            Spacer()
            Menu {
                Section("비율") {
                    if s.ref != nil { Button { s.p.ratio = "사진" } label: { check("레퍼런스 사진 그대로", likeRef) } }
                    ForEach(Store.ratios, id: \.0) { r in Button { setRatio(r.0) } label: { check(out > 1.01 ? r.0 : r.0.split(separator: ":").reversed().joined(separator: ":"), !likeRef && s.p.ratio == r.0) } }
                }
                if cam.canBig { Section("사진 크기") { Button { s.p.big = false } label: { check("1,200만 화소", !s.p.big) }; Button { s.p.big = true } label: { check("최대 화소 (저장이 느려요)", s.p.big) } } }
            } label: { Text(ratioName).font(.system(size: 16, weight: .semibold)).foregroundColor(.white).rotationEffect(turn).frame(width: 48, height: 44) }.accessibilityLabel("사진 비율")
            Spacer()
            Button { let w = !(out > 1); if likeRef { s.p.ratio = near(s.ref!.ratio) }; s.p.wide = w != lying } label: { icon(out > 1.01 ? "rectangle.portrait" : "rectangle", abs(out - 1) > 0.01 && (out > 1.01) != lying) }.disabled(abs(out - 1) < 0.01).opacity(abs(out - 1) < 0.01 ? 0.35 : 1).accessibilityLabel(out > 1.01 ? "세로로 찍기" : "가로로 찍기")
            Spacer()
            Button { s.p.lines.toggle() } label: { icon("grid", s.p.lines) }.accessibilityLabel("격자")
            Spacer()
            Button { s.p.timer = s.p.timer == 0 ? 3 : s.p.timer == 3 ? 10 : 0 } label: { ZStack { icon("timer", s.p.timer > 0); if s.p.timer > 0 { Text("\(s.p.timer)").font(.system(size: 11, weight: .bold)).foregroundColor(gold).offset(x: 15, y: 9) } } }.accessibilityLabel("타이머")
        }.padding(.horizontal, 14)
    }
    private func icon(_ n: String, _ on: Bool) -> some View { Image(systemName: n).font(.system(size: 19, weight: .regular)).foregroundColor(on ? gold : .white).rotationEffect(turn).frame(width: 44, height: 44) }
    private func check(_ t: String, _ on: Bool) -> some View { Group { if on { Label(t, systemImage: "checkmark") } else { Text(t) } } }
    private func near(_ r: Double) -> String { let v = max(r, 1 / r); return Store.ratios.min { abs($0.1 - v) < abs($1.1 - v) }!.0 }
    private func setRatio(_ n: String) { let w = out > 1.01; if likeRef { s.p.wide = w != lying }; s.p.ratio = n }

    // MARK: 가운데
    private func finder(_ m: Plan) -> some View {
        let z = m.size, low = m.under + (shown && m.covers ? Plan.strip - m.gap : 0), clear = Double(z.height) - m.over - low
        return ZStack {
            Finder(cam: cam, active: free, tap: { p in if !tuck() { focus(p); wake() } }, move: { d, k, c, end in drag(d, k, c, end, z) }, press: press)
            if let r = s.ref { ghost(r, z) }
            if s.p.lines { Lines().stroke(.white.opacity(0.45), lineWidth: 0.6).allowsHitTesting(false) }
            if let a = aim { Rectangle().stroke(gold, lineWidth: 1.3).frame(width: 74, height: 74).position(x: a.x * z.width, y: a.y * z.height).allowsHitTesting(false).transition(.opacity) }
            if left > 0 { Text("\(left)").font(.system(size: 110, weight: .thin)).shadow(radius: 8).rotationEffect(turn).allowsHitTesting(false) }
            Color.black.opacity(blink ? 0.85 : 0).allowsHitTesting(false)
            if awake || (shown && m.covers) { HStack {
                if !shown { Color.clear.frame(width: 44, height: 1).allowsHitTesting(false) } else if s.p.tab == "ref" { if s.ref != nil { SideBar(title: "레퍼런스", value: $s.p.op, range: 0...0.9, turn: turn, room: clear, hold: hold) } } else if s.look(s.p.look) != nil { SideBar(title: "필터 세기", value: $s.p.amt, range: 0.2...1.5, zero: 1, turn: turn, room: clear, hold: hold) }
                Spacer()
                SideBar(title: "밝기", value: $s.p.ev, range: -1...1, zero: 0, turn: turn, room: clear, hold: hold)
            }.padding(.horizontal, 4).padding(.top, m.over).padding(.bottom, low).transition(.opacity) }
            VStack { if let t = s.said { Text(t).font(.system(size: 13.5, weight: .medium)).multilineTextAlignment(.center).padding(.horizontal, 14).padding(.vertical, 9).background(Color.black.opacity(0.62)).clipShape(RoundedRectangle(cornerRadius: 12)).padding(10).transition(.opacity) }; Spacer(); zoomRow }.padding(.top, m.over).padding(.bottom, low + 12)
            if cam.state == .denied || cam.state == .failed { blocked }
        }.frame(width: z.width, height: z.height).clipped().animation(.easeOut(duration: 0.18), value: s.said)
    }
    /// 레퍼런스는 화면 위에만 얹는다. 저장되는 사진은 카메라가 찍은 데이터로만 만든다
    private func ghost(_ r: Ref, _ z: CGSize) -> some View {
        let b = lying ? CGSize(width: z.height, height: z.width) : z
        return Full(url: r.full).frame(width: b.width, height: b.height).scaleEffect(x: s.spot.s * s.spot.f, y: s.spot.s).offset(x: s.spot.x * b.width, y: s.spot.y * b.width).rotationEffect(turn).frame(width: z.width, height: z.height).opacity(s.p.op).allowsHitTesting(false)
    }
    private var zoomRow: some View {
        HStack(spacing: 9) {
            let now = cam.stops.min { abs(log($0 / cam.zoom)) < abs(log($1 / cam.zoom)) }
            ForEach(cam.stops, id: \.self) { k in
                let on = k == now, v = on ? cam.zoom : k, t = (v * 10).rounded() / 10
                Button { cam.setZoom(k, smooth: true) } label: { Text((t == t.rounded() ? "\(Int(t))" : t < 1 ? String(String(format: "%.1f", t).dropFirst()) : String(format: "%.1f", t)) + (on ? "배" : "")).font(.system(size: on ? 12.5 : 12, weight: .semibold)).lineLimit(1).fixedSize().foregroundColor(on ? gold : .white).rotationEffect(turn).frame(width: 37, height: 37).background(Color.black.opacity(0.45)).clipShape(Circle()) }.accessibilityLabel("\(t)배")
            }
            if s.ref != nil, s.p.tab == "ref" {
                Divider().frame(height: 20)
                Button { s.spot.f *= -1; s.keepSpot() } label: { small("arrow.left.and.right") }.accessibilityLabel("레퍼런스 좌우 뒤집기")
                if s.spot != Spot() { Button { s.spot = Spot(); s.keepSpot() } label: { small("arrow.counterclockwise") }.accessibilityLabel("레퍼런스 처음 위치로") }
            }
        }
    }
    private func small(_ n: String) -> some View { Image(systemName: n).font(.system(size: 13, weight: .semibold)).rotationEffect(turn).frame(width: 37, height: 37).background(Color.black.opacity(0.45)).clipShape(Circle()) }
    private var blocked: some View {
        VStack(spacing: 14) {
            Text(cam.state == .denied ? "카메라 권한이 꺼져 있어요" : "카메라를 켜지 못했어요").font(.system(size: 18, weight: .bold))
            if cam.state == .denied { Button("설정에서 켜기") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }.font(.system(size: 16, weight: .semibold)).foregroundColor(.black).padding(.horizontal, 20).padding(.vertical, 11).background(gold).clipShape(Capsule()) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black)
    }

    // MARK: 아래
    private var refStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 7) {
                Button { sheet = .ref } label: { tool("plus", "추가") }
                Button { cam.stop(); cover = .lib } label: { tool("square.grid.2x2", "전체") }
                ForEach(row) { r in
                    Button { s.choose(s.ref == r ? nil : r); if let q = s.ref, q.ratio > 1.06, !lying, !cam.hasSensorWide { s.say("가로 사진이에요. 폰을 눕히면 더 크게 찍혀요.") } } label: {
                        Thumb(url: r.thumb).frame(width: r.ratio > 1.06 ? 88 : r.ratio > 0.94 ? 66 : 50, height: 66).clipShape(RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(s.ref == r ? gold : .clear, lineWidth: 2.5))
                    }.accessibilityLabel("\(r.folder) \(r.shape) 레퍼런스")
                }
            }.padding(.horizontal, 12)
        }.frame(height: 72)
    }
    private var row: [Ref] { let a = s.shown; if let r = s.ref, !a.contains(r) { return [r] + a }; return a }
    private func tool(_ n: String, _ t: String) -> some View { VStack(spacing: 6) { Image(systemName: n).font(.system(size: 17)); Text(t).font(.system(size: 11)) }.frame(width: 50, height: 66).background(Color(white: 0.12)).clipShape(RoundedRectangle(cornerRadius: 8)) }
    private func tab(_ t: String, _ k: String) -> some View { Button { withAnimation(.easeOut(duration: 0.18)) { if s.p.tab == k { s.p.open = !shown } else { s.p.tab = k; s.p.open = true } }; settled = true } label: { Text(t).font(.system(size: 15, weight: .bold)).foregroundColor(s.p.tab == k ? (shown ? gold : .white) : Color(white: 0.68)).padding(.horizontal, 12).frame(height: 34).contentShape(Rectangle()) } }
    private var shutter: some View {
        HStack {
            Button { cam.stop(); if let t = s.shots.first { cover = .edit(.taken(t)) } else { sheet = .album } } label: {
                Group { if let t = s.shots.first { Thumb(url: t.thumb) } else { Image(systemName: "photo").frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(white: 0.13)) } }.frame(width: 50, height: 50).clipShape(RoundedRectangle(cornerRadius: 11)).rotationEffect(turn).overlay(Group { if cam.busy > 0 { ProgressView().tint(.white) } })
            }.accessibilityLabel(s.shots.isEmpty ? "앨범 사진 보정하기" : "방금 찍은 사진")
            Spacer()
            Button(action: press) { Circle().fill(.white).padding(5).overlay(Circle().stroke(.white, lineWidth: 3.5)).frame(width: 72, height: 72) }.buttonStyle(Press()).accessibilityLabel("찍기")
            Spacer()
            Button { s.p.front.toggle(); cam.flip(to: s.p.front) } label: { Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 19, weight: .medium)).rotationEffect(turn).frame(width: 50, height: 50).background(Color(white: 0.13)).clipShape(Circle()) }.accessibilityLabel("앞뒤 카메라 바꾸기")
        }.padding(.horizontal, 34)
    }

    /// 가짜 아이폰에서 화면을 찍어 볼 때만 쓴다
    private func demo() {
        #if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
        guard Mock.on else { return }
        Demo.fit(); let e = ProcessInfo.processInfo.environment, n = e["SCENE"] ?? ""
        var p = Prefs(); p.tab = n.hasPrefix("look") ? "look" : "ref"; p.wide = e["WIDE"] == "1"; p.front = e["FRONT"] == "1"; p.ratio = e["RATIO"] ?? "사진"; p.look = e["LOOK"] ?? "재원"; p.lines = e["GRID"] == "1"; p.open = e["OPEN"] != "0"; s.p = p; if p.open { wake() }
        if n == "ref", let r = s.refs.first(where: { $0.shape == (e["SHAPE"] ?? "세로") }) { s.choose(r) }
        if n == "lib" { cover = .lib }
        if n == "edit" { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { press(); DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if let t = s.shots.first { cover = .edit(.taken(t)) } } } }
        if n == "batch" { let u = (0..<3).map { k -> URL in let t = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try? (k < s.refs.count ? (try? Data(contentsOf: s.refs[k].full)) : Mock.data)?.write(to: t); return t }; cover = .edit(.album(u)) }
        if n == "look" { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { focus(CGPoint(x: 0.5, y: 0.4)) } }
        if let f = e["OUT"] { DispatchQueue.main.asyncAfter(deadline: .now() + (Double(e["WAIT"] ?? "") ?? 4)) { Demo.save(f) } }
        #endif
    }

    // MARK: 하는 일
    func apply() { cam.setPaint(s.look(s.p.look), amt: s.p.amt, ev: s.p.ev) }
    func focus(_ p: CGPoint) {
        cam.focus(at: p, aspect: stage); aimNo += 1; let n = aimNo; withAnimation(.easeOut(duration: 0.12)) { aim = p }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { if n == aimNo { withAnimation { aim = nil } } }
    }
    /// 레퍼런스 탭에선 겹친 사진을 옮기고 키운다. 레퍼런스가 없거나 필터 탭이면 두 손가락은 카메라 줌
    private func drag(_ d: CGSize, _ k: CGFloat, _ c: CGPoint, _ end: Bool, _ z: CGSize) {
        if s.ref == nil || s.p.tab != "ref" { if zoom0 == nil { zoom0 = cam.zoom }; if k != 1 { cam.setZoom(zoom0! * Double(k)) }; if end { zoom0 = nil }; return }
        if spot0 == nil { spot0 = s.spot }
        let b = Double(lying ? z.height : z.width), a = -turn.radians, rot = { (x: Double, y: Double) in (x * cos(a) - y * sin(a), x * sin(a) + y * cos(a)) }
        let (dx, dy) = rot(Double(d.width), Double(d.height)), (cx, cy) = rot(Double(c.x), Double(c.y)), o = spot0!, n = clamp(o.s * Double(k), 0.3, 4), q = n / o.s
        s.spot.s = n; s.spot.x = (cx - (cx - dx - o.x * b) * q) / b; s.spot.y = (cy - (cy - dy - o.y * b) * q) / b
        if end { spot0 = nil; s.keepSpot() }
    }
    func press() {
        guard free else { return }
        if clock != nil { return stopClock() }
        tuck()
        guard s.p.timer > 0 else { return snap() }
        left = s.p.timer; clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in left -= 1; if left <= 0 { stopClock(); snap() } }
    }
    private func stopClock() { clock?.invalidate(); clock = nil; left = 0 }
    func snap() {
        // 앞카메라 화면 플래시가 켜지는 동안 또 누르면 원래 밝기를 잃어버린다
        guard free, !glow else { return }
        let light = UIScreen.main.brightness
        let r = out, p = s.p, ref = s.ref?.id, own = s.p.front && s.p.flash == .on && !cam.canFlash
        let go = { cam.shoot(flash: p.flash, big: p.big) { x in if own { glow = false; UIScreen.main.brightness = light }; if let x = x { s.finish(.init(data: x.data, tone: x.tone, side: x.side, flashed: x.flashed || own), ratio: r, p: p, ref: ref) } else { s.say("사진을 찍지 못했어요. 한 번 더 눌러 주세요.") } } }
        if own { glow = true; UIScreen.main.brightness = 1; DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: go) } else { go() }
    }
    func drawIcons() {
        guard s.p.tab == "look" else { return }
        let list = s.names.map { ($0, s.look($0)) }, amt = s.p.amt
        // 화면 그리는 줄을 붙잡지 않게 따로 그린다
        cam.snapshot { b, t in ShootView.small.async {
            guard let b = b else { return }
            var o: [String: UIImage] = [:]; for (n, l) in list { if let r = Engine.shared.render(b, 132, 132, t, .init(look: l, amt: amt)), let i = Engine.image(r) { o[n] = UIImage(cgImage: i) } }
            if o.count == list.count { DispatchQueue.main.async { icons = o } }
        } }
    }
    private static let small = DispatchQueue(label: "icons", qos: .userInitiated)
    /// 사진을 받는 사이에 창을 닫았으면 받은 파일은 버린다
    private func pick(_ k: Sheet) -> some View { Picker(limit: k == .album ? Edit.most : k == .ref ? 0 : 10) { u in guard sheet == k else { return Ask.toss(u) }; got = u.isEmpty ? nil : (k, u); sheet = nil } }
    /// 앨범 창이 완전히 닫힌 뒤에 이어서 한다
    private func picked() {
        guard let (k, u) = got else { if cover == nil { cam.start(front: s.p.front) }; return }
        got = nil
        if k == .album {
            cam.stop(); asking = true; Ask.ready { asking = false; cover = .edit(.album(u)) }; return
        }
        cam.start(front: s.p.front); asking = true; let toss = { asking = false; Ask.toss(u) }
        if k == .ref { Ask.pick("어느 폴더에 넣을까요?", Store.folders, no: toss) { asking = false; s.add(u, to: $0) } }
        if k == .tone { Ask.name("필터 이름을 정해 주세요", u.count > 1 ? "사진 \(u.count)장의 가운데 톤으로 만들어요." : "여러 장을 고르면 더 정확해져요.", no: toss) { n in asking = false; if s.names.contains(n) { s.say("이미 있는 이름이에요"); toss() } else { s.addLook(n, from: u) } } }
    }
}

struct Press: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.scaleEffect(c.isPressed ? 0.92 : 1).animation(.easeOut(duration: 0.1), value: c.isPressed) } }
struct Lines: Shape { func path(in r: CGRect) -> Path { Path { p in for i in [1.0, 2.0] { let x = r.width * i / 3, y = r.height * i / 3; p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: r.height)); p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: r.width, y: y)) } } } }
struct Full: View {
    let url: URL; @State private var im: UIImage?
    var body: some View { ZStack { if let i = im { Image(uiImage: i).resizable().scaledToFit() } }.task(id: url) { let u = url; let got = await Task.detached { UIImage(contentsOfFile: u.path)?.preparingForDisplay() }.value; if !Task.isCancelled { im = got } } }
}
/// 짧은 질문 창
enum Ask {
    private static var top: UIViewController? { var v = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }.first?.rootViewController; while let n = v?.presentedViewController, !n.isBeingDismissed { v = n }; return v }
    static func toss(_ u: [URL]) { for x in u { try? FileManager.default.removeItem(at: x) } }
    /// 앞의 창이 완전히 닫힌 뒤에 한다. iOS 15에선 닫히는 중에 새 창을 띄우면 조용히 무시된다
    static func ready(_ left: Int = 30, _ f: @escaping () -> Void) {
        if left > 0, top?.presentedViewController != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { ready(left - 1, f) } } else { f() }
    }
    private static func show(_ a: UIAlertController, _ no: @escaping () -> Void) { ready { if let t = top, t.presentedViewController == nil { t.present(a, animated: true) } else { no() } } }
    static func pick(_ t: String, _ list: [String], no: @escaping () -> Void = {}, _ f: @escaping (String) -> Void) { let a = UIAlertController(title: t, message: nil, preferredStyle: .alert); for n in list { a.addAction(UIAlertAction(title: n, style: .default) { _ in f(n) }) }; a.addAction(UIAlertAction(title: "닫기", style: .cancel) { _ in no() }); show(a, no) }
    static func name(_ t: String, _ m: String, no: @escaping () -> Void = {}, _ f: @escaping (String) -> Void) { let a = UIAlertController(title: t, message: m, preferredStyle: .alert); a.addTextField { $0.placeholder = "예: 겨울 카페" }; a.addAction(UIAlertAction(title: "닫기", style: .cancel) { _ in no() }); a.addAction(UIAlertAction(title: "저장", style: .default) { _ in let n = String((a.textFields?[0].text ?? "").trimmingCharacters(in: .whitespaces).prefix(8)); if n.isEmpty { no() } else { f(n) } }); show(a, no) }
}

#if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
enum Demo {
    /// 맥에서 돌릴 때 창 크기를 아이폰과 같게 하고 화면을 파일로 남긴다
    static func save(_ f: String) {
        guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first else { exit(2) }
        let im = UIGraphicsImageRenderer(bounds: w.bounds).image { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }
        try? im.pngData()?.write(to: URL(fileURLWithPath: f)); exit(0)
    }
    static func fit() {
        guard let z = ProcessInfo.processInfo.environment["SIZE"]?.split(separator: "x").compactMap({ Double($0) }), z.count == 2 else { return }
        for s in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) { let c = CGSize(width: z[0], height: z[1]); s.sizeRestrictions?.minimumSize = c; s.sizeRestrictions?.maximumSize = c }
    }
}
#endif
