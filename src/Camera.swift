import AVFoundation
import CoreMotion
import QuartzCore
import UIKit

/// 아이폰 카메라 그 자체. 화면은 카메라 장면에 필터를 바로 입혀 보여 주고, 저장은 항상 진짜 사진 촬영(AVCapturePhotoOutput)으로 한다.
final class Camera: NSObject, ObservableObject {
    enum State { case starting, on, denied, failed }
    enum Flash: String, Codable, CaseIterable { case off, auto, on }
    struct Shot { let data: Data, tone: Tone?, side: Int, flashed: Bool }

    @Published private(set) var state = State.starting
    /// 화면에 보이는 배율 버튼과 지금 배율
    @Published private(set) var stops: [Double] = [1, 2]
    @Published private(set) var zoom = 1.0
    @Published private(set) var canFlash = false
    @Published private(set) var canBig = false
    /// 폰을 어떻게 들었는지: 0 세로, 1 왼쪽으로 눕힘, -1 오른쪽으로 눕힘
    @Published private(set) var side = 0
    /// 센서 자체가 가로로 찍고 있는지(아이폰 17 앞카메라)
    @Published private(set) var sensorWide = false
    @Published private(set) var hasSensorWide = false
    @Published private(set) var busy = 0

    let session = AVCaptureSession()
    private let photo = AVCapturePhotoOutput(), video = AVCaptureVideoDataOutput()
    private let work = DispatchQueue(label: "camera"), frames = DispatchQueue(label: "frames", qos: .userInteractive, autoreleaseFrequency: .workItem)
    private var device: AVCaptureDevice?, input: AVCaptureDeviceInput?, front = false, mul = 1.0
    private var turning: NSObject?, watch: [NSKeyValueObservation] = []
    private let motion = CMMotionManager()

    // 화면 그리기: frames 줄에서만 읽고 쓴다
    weak var layer: CAMetalLayer?
    /// 필터가 없을 때 보이는 애플 기본 화면
    weak var glass: AVCaptureVideoPreviewLayer?
    private var tone: Tone?, toneAt = 0.0, last: CVPixelBuffer?, paint = Engine.Paint()
    var onSlow: ((Double) -> Void)?
    private var count = 0, scale = 1.0, hushed = false
    private let finder = DispatchQueue(label: "face", qos: .utility)
    private var seen: Tone.Face?, looking = false, lookAt = 0.0
    /// 센서를 돌린 뒤 실제 장면이 바란 방향으로 오는지 확인할 값
    private var checkWide: Bool?, checkAt = 0.0

    /// 찍는 중인 사진들. work 줄에서만 읽고 쓴다
    private final class Job { let tone: Tone?, side: Int, done: (Shot?) -> Void; var lit = false, sent = false; init(_ t: Tone?, _ s: Int, _ d: @escaping (Shot?) -> Void) { tone = t; side = s; done = d } }
    private var waiting: [Int64: Job] = [:], wantOn = false, wantFront = false, swapWide = false, goalWide = false
    var willShoot: (() -> Void)?

    override init() {
        super.init()
        // 카메라 쪽에 문제가 생겨 멈추면 다시 켠다
        NotificationCenter.default.addObserver(forName: .AVCaptureSessionRuntimeError, object: session, queue: nil) { [weak self] _ in self?.work.asyncAfter(deadline: .now() + 0.5) { if let c = self, c.wantOn, !c.session.isRunning { c.session.startRunning() } } }
    }

    // MARK: 켜고 끄기
    func start(front f: Bool) {
        startMotion(); frames.async { self.hushed = false }
        #if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
        if Mock.on { startMock(f); return }
        #endif
        let go = { [self] in work.async { self.wantOn = true; self.wantFront = f; self.settle(); self.report() } }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: go()
        case .notDetermined: AVCaptureDevice.requestAccess(for: .video) { ok in ok ? go() : DispatchQueue.main.async { self.state = .denied } }
        default: state = .denied
        }
    }
    /// 앱이 뒤로 가면 화면 그리기를 바로 멈춘다. 뒤에서 그래픽 칩을 쓰면 iOS가 막는다. 찍는 중인 사진은 계속 받는다
    func hush() { frames.async { self.hushed = true } }
    private func report() { let ok = device != nil; DispatchQueue.main.async { self.state = ok ? .on : .failed } }
    func stop() { motion.stopAccelerometerUpdates(); work.async { self.wantOn = false; self.settle() } }
    func flip(to f: Bool) {
        #if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
        if Mock.on { startMock(f); return }
        #endif
        work.async { self.wantFront = f; self.settle() }
    }
    /// 켜기·끄기·앞뒤 바꾸기를 실제로 한다. 찍는 중인 사진이 있으면 그 사진이 끝난 뒤에 한다(중간에 바꾸면 사진이 사라진다)
    private func settle() {
        guard waiting.isEmpty else { return }
        if wantOn, device == nil || front != wantFront { front = wantFront; configure(); report() }
        if wantOn != session.isRunning { if wantOn { session.startRunning() } else { session.stopRunning() } }
    }

    private func pick(_ p: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = p == .back ? [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera] : [.builtInUltraWideCamera, .builtInWideAngleCamera]
        let all = types.compactMap { AVCaptureDevice.default($0, for: .video, position: p) }
        if p == .front, let w = all.first(where: { !Camera.wideFormats($0).isEmpty }) { return w }
        return p == .front ? all.first { $0.deviceType == .builtInWideAngleCamera } ?? all.first : all.first
    }
    /// 폰을 세로로 든 채 가로로 찍을 수 있는 센서 설정(아이폰 17 앞카메라, iOS 26부터)
    private static func wideFormats(_ d: AVCaptureDevice) -> [AVCaptureDevice.Format] {
        #if !targetEnvironment(macCatalyst)
        if #available(iOS 26.0, *) { return d.formats.filter { $0.supportedDynamicAspectRatios.contains(.ratio4x3) && $0.supportedDynamicAspectRatios.contains(.ratio3x4) && $0.isHighestPhotoQualitySupported } }
        #endif
        return []
    }

    private func configure() {
        // 1) 어떤 카메라를 쓸지부터 확정한다. 사진 크기와 색은 이게 끝나야 맞는 값을 읽을 수 있다
        session.beginConfiguration()
        session.automaticallyConfiguresCaptureDeviceForWideColor = false
        if session.canSetSessionPreset(.photo) { session.sessionPreset = .photo }
        if let i = input { session.removeInput(i); input = nil }
        device = nil
        guard let d = pick(front ? .front : .back), let i = try? AVCaptureDeviceInput(device: d), session.canAddInput(i) else { session.commitConfiguration(); return }
        session.addInput(i); input = i; device = d
        if !session.outputs.contains(photo), session.canAddOutput(photo) { session.addOutput(photo) }
        if !session.outputs.contains(video), session.canAddOutput(video) {
            video.alwaysDiscardsLateVideoFrames = true
            video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            video.setSampleBufferDelegate(self, queue: frames); session.addOutput(video)
        }
        let wide = Camera.wideFormats(d)
        if !wide.isEmpty, session.canSetSessionPreset(.inputPriority) { session.sessionPreset = .inputPriority }
        session.commitConfiguration()
        // 2) 그 카메라의 형식·색·밝기
        guard (try? d.lockForConfiguration()) != nil else { session.removeInput(i); input = nil; device = nil; return }
        if let f = wide.max(by: { Camera.most($0) < Camera.most($1) }) { d.activeFormat = f }
        paintSpace(d)
        d.isSubjectAreaChangeMonitoringEnabled = true
        d.setExposureTargetBias(clamp(bias, d.minExposureTargetBias, d.maxExposureTargetBias), completionHandler: nil)
        d.unlockForConfiguration()
        // 3) 확정된 형식에 맞춰 사진 크기와 방향
        session.beginConfiguration()
        // 화면 크기에 맞는 장면만 받는다(빠르고, 초점·노출도 빨리 맞는다)
        video.automaticallyConfiguresOutputBufferDimensions = false; video.deliversPreviewSizedOutputBuffers = true
        photo.maxPhotoQualityPrioritization = .quality
        if #available(iOS 16.0, *) { if let m = Camera.sizes(d.activeFormat).last { photo.maxPhotoDimensions = m } } else { photo.isHighResolutionCaptureEnabled = true }
        if #available(iOS 17.0, *) {
            let z = photo.isZeroShutterLagSupported, q = z && photo.isResponsiveCaptureSupported
            if !q { photo.isResponsiveCaptureEnabled = false }
            photo.isZeroShutterLagEnabled = z; if q { photo.isResponsiveCaptureEnabled = true }
        }
        rotate()
        session.commitConfiguration()

        mul = 1
        if #available(iOS 18.0, *) { mul = Double(d.displayVideoZoomFactorMultiplier) } else if d.deviceType != .builtInDualCamera, let s = d.virtualDeviceSwitchOverVideoZoomFactors.first { mul = 1 / s.doubleValue }
        let low = Double(d.minAvailableVideoZoomFactor) * mul, high = min(Double(d.maxAvailableVideoZoomFactor) * mul, 10)
        var list = [1.0, 2.0].filter { $0 >= low - 0.01 && $0 <= high }; if low < 0.95 { list.insert(low, at: 0) }
        if list.isEmpty { list = [low] }
        setZoom(list.contains(1) ? 1 : low)
        frames.async { self.tone = nil; self.seen = nil; self.lookAt = 0; self.checkWide = nil }
        let flash = photo.supportedFlashModes.contains(.on), big: Bool = { if #available(iOS 16.0, *) { return Camera.sizes(d.activeFormat).count > 1 }; return false }()
        DispatchQueue.main.async { self.stops = list; self.canFlash = flash; self.canBig = big; self.hasSensorWide = !wide.isEmpty; self.sensorWide = false }
    }
    private static func most(_ f: AVCaptureDevice.Format) -> Int { if #available(iOS 16.0, *) { return f.supportedMaxPhotoDimensions.map { Int($0.width) * Int($0.height) }.max() ?? 0 }; return 0 }
    /// 쓸 사진 크기: 보통(1,200만 화소 안팎)과 가장 큰 것. 2,400만은 필터 앱에선 받을 수 없어서 뺀다
    @available(iOS 16.0, *) private static func sizes(_ f: AVCaptureDevice.Format) -> [CMVideoDimensions] {
        let a = f.supportedMaxPhotoDimensions.filter { $0.width != 5712 }.sorted { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }
        guard let top = a.last else { return [] }
        let mid = a.first { Int($0.width) * Int($0.height) > 11_000_000 } ?? top
        return mid.width == top.width ? [top] : [mid, top]
    }

    // MARK: 방향
    private func rotate() {
        guard let d = device else { return }
        watch = []
        if #available(iOS 17.0, *) {
            let c = AVCaptureDevice.RotationCoordinator(device: d, previewLayer: layer); turning = c
            let set = { [weak self] in guard let self = self, let v = self.video.connection(with: .video) else { return }; let a = c.videoRotationAngleForHorizonLevelPreview; if v.isVideoRotationAngleSupported(a) { v.videoRotationAngle = a }; DispatchQueue.main.async { if let g = self.glass?.connection, g.isVideoRotationAngleSupported(a) { g.videoRotationAngle = a } } }
            set(); watch = [c.observe(\.videoRotationAngleForHorizonLevelPreview) { [weak self] _, _ in self?.work.async { set() } }]
        } else if let v = video.connection(with: .video), v.isVideoOrientationSupported { v.videoOrientation = .portrait }
        for o in [video, photo] as [AVCaptureOutput] { if let c = o.connection(with: .video), c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = front } }
    }
    /// 화면에 자리가 잡힌 뒤에 방향을 다시 맞춘다(그 전엔 방향 값이 0으로 나온다)
    func layerReady() { work.async { if self.device != nil { self.rotate() } } }
    private func startMotion() {
        guard motion.isAccelerometerAvailable, !motion.isAccelerometerActive else { return }
        motion.accelerometerUpdateInterval = 0.2
        motion.startAccelerometerUpdates(to: .main) { [weak self] a, _ in
            guard let self = self, let g = a?.acceleration, abs(g.z) < 0.85 else { return }
            let s = abs(g.x) > abs(g.y) * 1.4 ? (g.x < 0 ? 1 : -1) : abs(g.y) > abs(g.x) * 1.4 ? 0 : self.side
            if s != self.side { self.side = s }
        }
    }
    /// 세로로 든 채 가로로(또는 그 반대로) 찍기. 되는 센서에서만 센서를 돌린다
    func setSensorWide(_ on: Bool) { work.async { self.turnSensor(on) } }
    private func turnSensor(_ on: Bool) {
        goalWide = on
        #if !targetEnvironment(macCatalyst)
        if #available(iOS 26.0, *) {
            guard let d = device, front, d.activeFormat.supportedDynamicAspectRatios.contains(.ratio4x3), d.activeFormat.supportedDynamicAspectRatios.contains(.ratio3x4) else { return }
            let want: AVCaptureDevice.AspectRatio = on != swapWide ? .ratio4x3 : .ratio3x4
            if d.dynamicAspectRatio != want { guard (try? d.lockForConfiguration()) != nil else { return }; d.setDynamicAspectRatio(want, completionHandler: nil); d.unlockForConfiguration() }
            frames.async { self.checkWide = on; self.checkAt = CACurrentMediaTime() + 0.8 }
            DispatchQueue.main.async { self.sensorWide = on }
        }
        #endif
    }
    /// 애플 문서에 4:3이 센서 기준인지 화면 기준인지 적혀 있지 않다. 들어온 장면이 바란 방향과 반대면 한 번만 뒤집어서 맞춘다
    private func checkSensor(_ b: CVPixelBuffer, _ t: Double) {
        guard let on = checkWide, t > checkAt else { return }
        checkWide = nil; let W = CVPixelBufferGetWidth(b), H = CVPixelBufferGetHeight(b)
        if W != H, (W > H) != on { work.async { if !self.swapWide { self.swapWide = true; self.turnSensor(self.goalWide) } } }
    }

    // MARK: 줌·초점·밝기
    func setZoom(_ z: Double, smooth: Bool = false) {
        work.async { [self] in
            guard let d = device else { return }
            let f = clamp(z / mul, Double(d.minAvailableVideoZoomFactor), min(Double(d.maxAvailableVideoZoomFactor), 10 / mul))
            if (try? d.lockForConfiguration()) != nil { if smooth { d.ramp(toVideoZoomFactor: CGFloat(f), withRate: 14) } else { d.cancelVideoZoomRamp(); d.videoZoomFactor = CGFloat(f) }; d.unlockForConfiguration() }
            DispatchQueue.main.async { self.zoom = f * self.mul }
        }
    }
    /// at: 화면에 보이는 장면 안의 위치(0~1), aspect: 화면 비율
    func focus(at p: CGPoint, aspect: Double) {
        frames.async { [self] in
            guard let b = last else { return }
            let W = Double(CVPixelBufferGetWidth(b)), H = Double(CVPixelBufferGetHeight(b)), w = min(W, H * aspect), h = w / aspect
            let r = video.metadataOutputRectConverted(fromOutputRect: CGRect(x: (W - w) / 2 + Double(p.x) * w - 4, y: (H - h) / 2 + Double(p.y) * h - 4, width: 8, height: 8))
            aim(CGPoint(x: clamp(r.midX, 0, 1), y: clamp(r.midY, 0, 1)), hold: true)
        }
    }
    private func aim(_ q: CGPoint, hold: Bool) {
        work.async { [self] in
            guard let d = device, (try? d.lockForConfiguration()) != nil else { return }
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = q; let m: AVCaptureDevice.FocusMode = hold ? .autoFocus : .continuousAutoFocus; if d.isFocusModeSupported(m) { d.focusMode = m } }
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = q; if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure } }
            d.unlockForConfiguration()
        }
    }
    @objc func sceneMoved() { aim(CGPoint(x: 0.5, y: 0.5), hold: false) }
    /// 필터가 없을 때의 밝기는 카메라 노출 자체로 바꾼다
    private var bias: Float = 0
    private func expose(_ v: Float) {
        work.async { [self] in guard v != bias else { return }; bias = v; guard let d = device, (try? d.lockForConfiguration()) != nil else { return }; d.setExposureTargetBias(clamp(v, d.minExposureTargetBias, d.maxExposureTargetBias), completionHandler: nil); d.unlockForConfiguration() }
    }
    /// 필터가 없으면 기본 카메라처럼 넓은 색(P3)으로 찍고, 필터는 sRGB로 계산하므로 그때만 sRGB로 받는다
    private var wantDeep = false
    private func paintSpace(_ d: AVCaptureDevice) {
        let all = d.activeFormat.supportedColorSpaces, want: AVCaptureColorSpace = wantDeep && all.contains(.P3_D65) ? .P3_D65 : .sRGB
        if all.contains(want), d.activeColorSpace != want { d.activeColorSpace = want }
    }
    func setPaint(_ look: Look?, amt: Double, ev: Double) {
        expose(look == nil ? Float(ev * 2) : 0)
        let deep = look == nil
        work.async { [self] in
            guard deep != wantDeep else { return }; wantDeep = deep
            guard let d = device, (try? d.lockForConfiguration()) != nil else { return }; paintSpace(d); d.unlockForConfiguration()
        }
        frames.async { self.paint = Engine.Paint(look: look, amt: amt, ev: look == nil ? 0 : ev); if look == nil { self.seen = nil } }
    }

    // MARK: 찍기
    func shoot(flash: Flash, big: Bool, done: @escaping (Shot?) -> Void) {
        #if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
        if Mock.on { mockShoot(done); return }
        #endif
        let side = self.side; busy += 1
        let end: (Shot?) -> Void = { s in DispatchQueue.main.async { self.busy -= 1; done(s) } }
        frames.async { [self] in let tone = self.tone; work.async { [self] in
            guard let d = device, session.isRunning, front == wantFront, let c = photo.connection(with: .video) else { return end(nil) }
            if #available(iOS 17.0, *), let t = turning as? AVCaptureDevice.RotationCoordinator {
                // 화면에 보이는 방향과 저장되는 방향이 늘 같도록, 눕힘 여부는 화면이 쓰는 값으로 정한다
                let up = t.videoRotationAngleForHorizonLevelPreview, now = t.videoRotationAngleForHorizonLevelCapture, lying = Int((now - up).rounded()) % 180 != 0
                let a = side == 0 ? up : lying ? now : (up + CGFloat(front ? side : -side) * 90 + 360).truncatingRemainder(dividingBy: 360)
                if c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a }
            }
            else if c.isVideoOrientationSupported { c.videoOrientation = side == 0 ? .portrait : side > 0 ? .landscapeRight : .landscapeLeft }
            let s = photo.availablePhotoCodecTypes.contains(.hevc) ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc]) : AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            s.photoQualityPrioritization = .quality
            let mode: AVCaptureDevice.FlashMode = flash == .on ? .on : flash == .auto ? .auto : .off
            if photo.supportedFlashModes.contains(mode) { s.flashMode = mode }
            if #available(iOS 16.0, *) { let top = photo.maxPhotoDimensions, z = Camera.sizes(d.activeFormat).filter { $0.width <= top.width && $0.height <= top.height }; if let m = big ? z.last : z.first { s.maxPhotoDimensions = m } } else { s.isHighResolutionPhotoEnabled = true }
            // 설정을 만든 바로 그 자리에서 찍는다. 사이에 카메라가 바뀌면 앱이 멈출 수 있다
            waiting[s.uniqueID] = Job(tone, side, end); photo.capturePhoto(with: s, delegate: self)
            let id = s.uniqueID; work.asyncAfter(deadline: .now() + 12) { self.close(id) }
        } }
    }
    /// 한 장이 완전히 끝났다. 미뤄 둔 끄기·앞뒤 바꾸기를 이때 한다
    private func close(_ id: Int64) { guard let j = waiting.removeValue(forKey: id) else { return }; if !j.sent { j.done(nil) }; settle() }

    private func frame(_ b: CVPixelBuffer) {
        guard !hushed else { return }
        let t = CACurrentMediaTime(); checkSensor(b, t)
        if t - toneAt > 0.25 || tone == nil { if var m = Engine.plain(b) { m.k = seen; tone = m.mixed(from: tone, 0.3) }; toneAt = t }
        // 얼굴 찾기는 화면을 막지 않게 따로 돌린다
        if !looking, t - lookAt > 0.4, paint.look != nil {
            looking = true; lookAt = t; let s = side
            finder.async { let f = Engine.face(b, side: s); self.frames.async { self.seen = self.paint.look == nil ? nil : f; self.looking = false } }
        }
        last = b
        if let l = layer, paint.look != nil || Store.testing { Engine.shared.present(b, l, tone, paint) }
        count += 1
        // 느린 폰은 보이는 크기만 줄인다. 저장되는 사진은 그대로다
        if count % 45 == 0, paint.look != nil, Engine.shared.cost > 0.024, scale > 0.5 { scale = max(0.5, scale - 0.25); let s = scale; DispatchQueue.main.async { self.onSlow?(s) } }
    }

    #if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
    private var timer: DispatchSourceTimer?, mockFront = false
    private func startMock(_ f: Bool) {
        mockFront = f; state = .on; stops = f ? [1, 2] : [0.5, 1, 2]; canFlash = true; canBig = true; hasSensorWide = f; zoom = 1; side = Mock.side
        guard timer == nil, let b = Mock.frame else { return }
        let t = DispatchSource.makeTimerSource(queue: frames); t.schedule(deadline: .now(), repeating: 1 / 30.0); t.setEventHandler { [weak self] in self?.frame(b) }; t.resume(); timer = t
    }
    private func mockShoot(_ done: @escaping (Shot?) -> Void) { let s = side; willShoot?(); frames.async { let t = self.tone; DispatchQueue.main.async { done(Mock.data.map { Shot(data: $0, tone: t, side: s, flashed: false) }) } } }
    #endif
}

extension Camera: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ o: AVCaptureOutput, didOutput s: CMSampleBuffer, from c: AVCaptureConnection) { if let b = CMSampleBufferGetImageBuffer(s) { frame(b) } }
}
extension Camera: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ o: AVCapturePhotoOutput, willCapturePhotoFor r: AVCaptureResolvedPhotoSettings) {
        let id = r.uniqueID, lit = r.isFlashEnabled
        work.async { self.waiting[id]?.lit = lit }
        DispatchQueue.main.async { self.willShoot?() }
    }
    func photoOutput(_ o: AVCapturePhotoOutput, didFinishProcessingPhoto p: AVCapturePhoto, error: Error?) {
        let id = p.resolvedSettings.uniqueID, data = error == nil ? p.fileDataRepresentation() : nil
        work.async { guard let j = self.waiting[id], !j.sent, let d = data else { return }; j.sent = true; j.done(Shot(data: d, tone: j.tone, side: j.side, flashed: j.lit)) }
    }
    func photoOutput(_ o: AVCapturePhotoOutput, didFinishCaptureFor r: AVCaptureResolvedPhotoSettings, error: Error?) {
        let id = r.uniqueID; work.async { self.close(id) }
    }
}

#if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
/// 카메라가 없는 가짜 아이폰에서 시험할 때 쓰는 장면
enum Mock {
    /// 화면을 찍어 볼 때 막대와 줄이 저절로 안 사라지게 한다
    static let still = on && ProcessInfo.processInfo.environment["STILL"] == "1"
    static let path = ProcessInfo.processInfo.environment["MOCK"], on = path != nil
    static let side = Int(ProcessInfo.processInfo.environment["SIDE"] ?? "") ?? 0
    static let data = path.flatMap { FileManager.default.contents(atPath: $0) }
    static let frame = data.flatMap { Engine.open($0, side: 1440) }
}
#endif
