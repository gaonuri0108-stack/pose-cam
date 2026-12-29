import Accelerate
import AVFoundation
import CoreVideo
import ImageIO
import Metal
import QuartzCore
import UIKit
import UniformTypeIdentifiers

/// 필터를 그래픽 칩으로 입힌다. 화면과 저장되는 사진이 같은 계산을 쓴다.
final class Engine {
    static let shared = Engine()
    let dev: MTLDevice, queue: MTLCommandQueue, pipe: MTLRenderPipelineState
    /// 빛 번짐용: 작게 줄이기, 흐리기
    private let small: MTLRenderPipelineState, soft: MTLRenderPipelineState
    /// 화면용과 저장용을 따로 둔다. 서로 다른 줄에서 동시에 쓰기 때문이다
    private var live: CVMetalTextureCache!, cache: CVMetalTextureCache!
    private let lock = NSLock()
    /// 앱이 뒤로 가 있으면 그래픽 칩을 쓰지 않는다. iOS가 막고, 계속 쓰면 앱을 끌 수 있다
    private var resting = false
    private let flying = DispatchGroup()
    var away: Bool { lock.lock(); defer { lock.unlock() }; return resting }
    private func board() -> Bool { lock.lock(); defer { lock.unlock() }; if resting { return false }; flying.enter(); return true }
    private let gate = DispatchSemaphore(value: 2)
    /// 최근 한 장을 그리는 데 걸린 시간(초). 느린 폰에서 화면 크기를 줄일 때 쓴다
    private(set) var cost = 0.0

    struct Paint { var look: Look?, amt = 1.0, ev = 0.0, grain = 0.0 }

    static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct U{float4 crop,c01,c2s,fl,at,gr,ex;};
    struct V{float4 p[[position]];float2 u;float2 v;};
    vertex V vs(uint i[[vertex_id]],constant U&k[[buffer(0)]]){float2 p=float2(i==1?3.:-1.,i==2?3.:-1.),q=p*.5+.5;V o;o.p=float4(p,0,1);o.v=float2(q.x,1.-q.y);o.u=k.crop.xy+o.v*k.crop.zw;return o;}
    static float h2(float2 p){return fract(sin(dot(p,float2(127.1,311.7)))*43758.5453);}
    static float nz(float2 p){float2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(h2(i),h2(i+float2(1,0)),f.x),mix(h2(i+float2(0,1)),h2(i+float2(1,1)),f.x),f.y);}
    fragment float4 fs(V i[[stage_in]],texture2d<float> im[[texture(0)]],texture2d<float> bl[[texture(1)]],constant U&k[[buffer(0)]],constant float*cv[[buffer(1)]]){
    constexpr sampler s(filter::linear,address::clamp_to_edge);float3 c=im.sample(s,i.u).rgb;
    if(k.ex.x>0.){float3 b=bl.sample(s,i.u).rgb;float m=dot(b,float3(.299,.587,.114));c=1.-(1.-c)*(1.-mix(float3(m),b,.75)*smoothstep(.25,.95,m)*k.ex.x);}
    float y=dot(c,float3(.299,.587,.114)),q=y*255.,f=min(floor(q),255.);
    float n=mix(cv[int(f)],cv[int(min(f+1.,255.))],q-f);
    float2 h=float2((c.b-y)*.564,(c.r-y)*.713)*k.at.z;h+=mix(mix(k.c01.xy,k.c01.zw,smoothstep(.18,.48,y)),k.c2s.xy,smoothstep(.5,.8,y))*smoothstep(0.,.1,y);
    float s1=smoothstep(.01,.04,h.y),s2=1.-smoothstep(-.025,0.,h.x),s3=smoothstep(.18,.4,y);h*=mix(float2(1.),k.c2s.zw,s1*s2*s3);
    float r=n+h.y/.713,l=n+h.x/.564;float3 o=clamp(float3(r,(n-.299*r-.114*l)/.587,l),0.,1.);
    float as=k.fl.w;float2 e=(i.v-k.at.xy)*float2(min(as,1.),min(1./as,1.));float g=exp(-dot(e,e)/(k.fl.z*k.fl.z*2.)),x=k.at.w+k.fl.x*g-k.fl.y*(1.-g);
    if(abs(x)>.002){float3 t=o*o;t=x>0.?1.-pow(1.-t,float3(exp2(x))):t*exp2(x);o=sqrt(t);}
    if(k.gr.x>0.){float2 p=i.v*k.gr.zw/k.gr.y;float a=(nz(p)+nz(p*1.9+7.3)-1.)*k.gr.x*.16*(1.-abs(2.*dot(o,float3(.299,.587,.114))-1.)*.6);o=clamp(o+a,0.,1.);}
    return float4(o+(fract(52.9829189*fract(dot(floor(i.p.xy),float2(.06711056,.00583715))))-.5)/255.,1.);}
    fragment float4 dn(V i[[stage_in]],texture2d<float> im[[texture(0)]],constant float2&t[[buffer(0)]]){constexpr sampler s(filter::linear,address::clamp_to_edge);float3 c=0.;for(int y=0;y<6;y++)for(int x=0;x<6;x++)c+=im.sample(s,i.v+(float2(x,y)-2.5)/6.*t).rgb;return float4(c/36.,1.);}
    fragment float4 bu(V i[[stage_in]],texture2d<float> im[[texture(0)]],constant float2&t[[buffer(0)]]){constexpr sampler s(filter::linear,address::clamp_to_edge);float3 c=0.;float w=0.;for(int j=-12;j<=12;j++){float g=exp(-float(j*j)/50.);c+=im.sample(s,i.v+float(j)*t).rgb*g;w+=g;}return float4(c/w,1.);}
    """

    private init() {
        dev = MTLCreateSystemDefaultDevice()!; queue = dev.makeCommandQueue()!
        let lib = try! dev.makeLibrary(source: Engine.source, options: nil), d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib.makeFunction(name: "vs"); d.fragmentFunction = lib.makeFunction(name: "fs"); d.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipe = try! dev.makeRenderPipelineState(descriptor: d)
        d.fragmentFunction = lib.makeFunction(name: "dn"); small = try! dev.makeRenderPipelineState(descriptor: d); d.fragmentFunction = lib.makeFunction(name: "bu"); soft = try! dev.makeRenderPipelineState(descriptor: d)
        CVMetalTextureCacheCreate(nil, nil, dev, nil, &live); CVMetalTextureCacheCreate(nil, nil, dev, nil, &cache)
        let n = NotificationCenter.default
        // 새로 그리기를 막고, 이미 맡긴 그림이 끝날 때까지 잠깐 기다린 뒤에 뒤로 간다
        n.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [unowned self] _ in lock.lock(); resting = true; lock.unlock(); _ = flying.wait(timeout: .now() + 2) }
        n.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil) { [unowned self] _ in lock.lock(); resting = false; lock.unlock() }
    }

    private func texture(_ b: CVPixelBuffer, _ cache: CVMetalTextureCache) -> (MTLTexture, CVMetalTexture)? {
        var t: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, b, [kCVMetalTextureUsage: MTLTextureUsage([.shaderRead, .renderTarget]).rawValue] as CFDictionary, .bgra8Unorm, CVPixelBufferGetWidth(b), CVPixelBufferGetHeight(b), 0, &t)
        guard let t = t, let m = CVMetalTextureGetTexture(t) else { return nil }
        return (m, t)
    }

    /// 가운데를 비율 r로 잘라서 out에 그린다
    private func encode(_ cb: MTLCommandBuffer, _ src: MTLTexture, _ out: MTLTexture, _ tone: Tone?, _ p: Paint, grainCell: Double) {
        let W = Double(src.width), H = Double(src.height), r = Double(out.width) / Double(out.height), cw = min(1, H * r / W), ch = min(1, W / r / H)
        let plan = p.look != nil && tone != nil ? Plan(tone!, p.look!, amt: p.amt) : Plan.flat
        let f = { (a: Double, b: Double, c: Double, d: Double) in SIMD4<Float>(Float(a), Float(b), Float(c), Float(d)) }
        var u = [f((1 - cw) / 2, (1 - ch) / 2, cw, ch), f(plan.c[0], plan.c[1], plan.c[2], plan.c[3]), f(plan.c[4], plan.c[5], plan.sk[0], plan.sk[1]), f(plan.fl[0], plan.fl[1], plan.fl[4], r), f(plan.fl[2], plan.fl[3], plan.S, p.ev * 1.5), f(p.grain, grainCell, Double(out.width), Double(out.height)), f(0, 0, 0, 0)]
        var haze = src; if let g = p.look?.glow, tone != nil, let b = blur(cb, src) { haze = b; u[6].x = Float(min(0.6, g * p.amt)) }
        let d = MTLRenderPassDescriptor(); d.colorAttachments[0].texture = out; d.colorAttachments[0].loadAction = .dontCare; d.colorAttachments[0].storeAction = .store
        guard let e = cb.makeRenderCommandEncoder(descriptor: d) else { return }
        e.setRenderPipelineState(pipe); e.setVertexBytes(&u, length: 112, index: 0); e.setFragmentBytes(&u, length: 112, index: 0); e.setFragmentBytes(plan.lut, length: 1024, index: 1); e.setFragmentTexture(src, index: 0); e.setFragmentTexture(haze, index: 1)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
    }
    /// 짧은 쪽 160칸으로 줄여서 흐린다. 크기가 늘 같아서 화면과 저장본의 번짐이 똑같다
    private func blur(_ cb: MTLCommandBuffer, _ src: MTLTexture) -> MTLTexture? {
        let k = 160 / Double(min(src.width, src.height)), w = max(1, Int((Double(src.width) * k).rounded())), h = max(1, Int((Double(src.height) * k).rounded()))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false); d.usage = [.shaderRead, .renderTarget]; d.storageMode = .private
        guard let a = dev.makeTexture(descriptor: d), let b = dev.makeTexture(descriptor: d) else { return nil }
        var u = [SIMD4<Float>](repeating: .zero, count: 7); u[0] = SIMD4(0, 0, 1, 1)
        let px = SIMD2<Float>(1 / Float(w), 1 / Float(h))
        for (from, to, state, step) in [(src, a, small, px), (a, b, soft, SIMD2(px.x, 0)), (b, a, soft, SIMD2(0, px.y))] {
            let r = MTLRenderPassDescriptor(); r.colorAttachments[0].texture = to; r.colorAttachments[0].loadAction = .dontCare; r.colorAttachments[0].storeAction = .store
            guard let e = cb.makeRenderCommandEncoder(descriptor: r) else { return nil }
            var t = step; e.setRenderPipelineState(state); e.setVertexBytes(&u, length: 112, index: 0); e.setFragmentBytes(&t, length: 8, index: 0); e.setFragmentTexture(from, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
        }
        return a
    }
    /// 입자 크기는 사진 크기에 맞춘다
    private func cell(_ w: Int, _ h: Int) -> Double { max(1, Double(max(w, h)) / 1700) }

    /// 카메라 한 장면을 화면에 바로 그린다. 밀리면 버린다
    func present(_ b: CVPixelBuffer, _ layer: CAMetalLayer, _ tone: Tone?, _ p: Paint) {
        guard gate.wait(timeout: .now()) == .success else { return }
        guard board() else { gate.signal(); return }
        CVMetalTextureCacheFlush(live, 0)
        guard let (src, keep) = texture(b, live), let cb = queue.makeCommandBuffer(), layer.drawableSize.width > 1, let d = layer.nextDrawable() else { gate.signal(); flying.leave(); return }
        encode(cb, src, d.texture, tone, p, grainCell: cell(d.texture.width, d.texture.height)); cb.present(d)
        cb.addCompletedHandler { [self] c in _ = keep; cost = cost * 0.9 + (c.gpuEndTime - c.gpuStartTime) * 0.1; gate.signal(); flying.leave() }
        cb.commit()
    }

    /// 원본 화소 그대로 필터를 입힌 새 그림을 만든다
    func render(_ b: CVPixelBuffer, _ w: Int, _ h: Int, _ tone: Tone?, _ p: Paint) -> CVPixelBuffer? {
        guard let out = Engine.buffer(w, h), board() else { return nil }
        defer { flying.leave() }
        lock.lock(); let a = texture(b, cache), z = texture(out, cache); lock.unlock()
        guard let (src, k1) = a, let (dst, k2) = z, let cb = queue.makeCommandBuffer() else { return nil }
        encode(cb, src, dst, tone, p, grainCell: cell(w, h)); cb.commit(); cb.waitUntilCompleted(); _ = (k1, k2)
        lock.lock(); CVMetalTextureCacheFlush(cache, 0); lock.unlock(); return cb.status == .completed ? out : nil
    }

    // MARK: 그림 옮기기
    static let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
    static let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

    static func buffer(_ w: Int, _ h: Int) -> CVPixelBuffer? {
        var b: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &b); return b
    }
    private static func draw<T>(_ b: CVPixelBuffer, _ f: (CGContext) -> T?) -> T? {
        CVPixelBufferLockBaseAddress(b, []); defer { CVPixelBufferUnlockBaseAddress(b, []) }
        guard let c = CGContext(data: CVPixelBufferGetBaseAddress(b), width: CVPixelBufferGetWidth(b), height: CVPixelBufferGetHeight(b), bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: rgb, bitmapInfo: info) else { return nil }
        return f(c)
    }
    static func image(_ b: CVPixelBuffer) -> CGImage? { draw(b) { $0.makeImage() } }

    /// 사진 파일을 바로 선 방향으로 연다. side를 주면 그 크기까지만 줄여서 연다(화면용), 없으면 원본 크기 그대로
    static func open(_ data: Data, side: Int? = nil) -> CVPixelBuffer? {
        guard let s = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let W = p[kCGImagePropertyPixelWidth] as? Int, let H = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        guard let im = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: min(side ?? .max, max(W, H))] as CFDictionary), let b = buffer(im.width, im.height) else { return nil }
        return draw(b) { $0.setBlendMode(.copy); $0.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height)); return b }
    }

    /// 가운데 3:4를 48×64로 줄여서 잰다
    static func measure(_ b: CVPixelBuffer) -> Tone? {
        CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(b) else { return nil }
        let W = CVPixelBufferGetWidth(b), H = CVPixelBufferGetHeight(b), row = CVPixelBufferGetBytesPerRow(b), w = min(W, H * 3 / 4), h = min(H, W * 4 / 3)
        var src = vImage_Buffer(data: base + (H - h) / 2 * row + (W - w) / 2 * 4, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: row)
        var px = [UInt8](repeating: 0, count: 48 * 64 * 4)
        return px.withUnsafeMutableBytes { p -> Tone? in
            var dst = vImage_Buffer(data: p.baseAddress!, height: 64, width: 48, rowBytes: 192)
            guard vImageScale_ARGB8888(&src, &dst, nil, vImage_Flags(kvImageEdgeExtend)) == kvImageNoError else { return nil }
            return Tone(bgra: p.bindMemory(to: UInt8.self).baseAddress!, stride: 192)
        }
    }

    /// 찍은 정보(날짜·렌즈 등)는 살리고 새 그림으로 저장용 파일을 만든다
    static func file(_ b: CVPixelBuffer, from original: Data?, heic: Bool) -> Data? {
        guard let im = image(b) else { return nil }
        var p: [CFString: Any] = [:]
        if let o = original, let s = CGImageSourceCreateWithData(o as CFData, nil), let q = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] {
            for k in [kCGImagePropertyExifDictionary, kCGImagePropertyTIFFDictionary, kCGImagePropertyGPSDictionary] { p[k] = q[k] }
            if var t = p[kCGImagePropertyTIFFDictionary] as? [CFString: Any] { t[kCGImagePropertyTIFFOrientation] = 1; p[kCGImagePropertyTIFFDictionary] = t }
            if var e = p[kCGImagePropertyExifDictionary] as? [CFString: Any] { e[kCGImagePropertyExifPixelXDimension] = im.width; e[kCGImagePropertyExifPixelYDimension] = im.height; p[kCGImagePropertyExifDictionary] = e }
        }
        p[kCGImagePropertyOrientation] = 1; p[kCGImageDestinationLossyCompressionQuality] = heic ? 0.93 : 0.96
        for type in heic ? [UTType.heic, .jpeg] : [.jpeg] {
            let d = NSMutableData()
            if let o = CGImageDestinationCreateWithData(d, type.identifier as CFString, 1, nil) { CGImageDestinationAddImage(o, im, p as CFDictionary); if CGImageDestinationFinalize(o) { return d as Data } }
        }
        return nil
    }

    /// 아이폰이 만든 사진을 색 계산 없이 그대로 쓴다. 비율이 같으면 파일을 손대지 않고, 다르면 가운데만 남긴다. HDR 밝기 지도도 같이 자른다
    static func trim(_ d: Data, _ ratio: Double?) -> Data? {
        guard let s = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let W = p[kCGImagePropertyPixelWidth] as? Int, let H = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let flat = (p[kCGImagePropertyOrientation] as? Int ?? 1) >= 5, (uw, uh) = flat ? (H, W) : (W, H), (cw, ch) = ratio.map { crop(uw, uh, $0) } ?? (uw, uh)
        if Double(cw * ch) > Double(W * H) * 0.985 { return d }
        let (w, h) = flat ? (ch, cw) : (cw, ch), x = ((W - w) / 2) & ~1, y = ((H - h) / 2) & ~1, out = NSMutableData()
        guard let im = CGImageSourceCreateImageAtIndex(s, 0, nil)?.cropping(to: CGRect(x: x, y: y, width: w, height: h)), let type = CGImageSourceGetType(s), let o = CGImageDestinationCreateWithData(out, type, 1, nil) else { return nil }
        var q: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.95]
        for k in [kCGImagePropertyOrientation, kCGImagePropertyTIFFDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyMakerAppleDictionary] { q[k] = p[k] }
        if var e = p[kCGImagePropertyExifDictionary] as? [CFString: Any] { e[kCGImagePropertyExifPixelXDimension] = w; e[kCGImagePropertyExifPixelYDimension] = h; q[kCGImagePropertyExifDictionary] = e }
        CGImageDestinationAddImage(o, im, q as CFDictionary)
        if let a = glow(s, W, H, CGRect(x: x, y: y, width: w, height: h)) { CGImageDestinationAddAuxiliaryDataInfo(o, a.0, a.1 as CFDictionary) }
        return CGImageDestinationFinalize(o) ? out as Data : nil
    }
    /// 사진에 딸린 HDR 밝기 지도에서 같은 자리를 잘라낸다
    private static func glow(_ s: CGImageSource, _ W: Int, _ H: Int, _ r: CGRect) -> (CFString, [CFString: Any])? {
        var kinds = [kCGImageAuxiliaryDataTypeHDRGainMap]; if #available(iOS 18.0, macCatalyst 18.0, *) { kinds.append(kCGImageAuxiliaryDataTypeISOGainMap) }
        for k in kinds {
            guard var a = CGImageSourceCopyAuxiliaryDataInfoAtIndex(s, 0, k) as? [CFString: Any], let d = a[kCGImageAuxiliaryDataInfoData] as? Data, var i = a[kCGImageAuxiliaryDataInfoDataDescription] as? [CFString: Any], let w = i[kCGImagePropertyWidth] as? Int, let h = i[kCGImagePropertyHeight] as? Int, let row = i[kCGImagePropertyBytesPerRow] as? Int, let f = i[kCGImagePropertyPixelFormat] as? Int else { continue }
            let n = f == Int(kCVPixelFormatType_OneComponent8) ? 1 : f == Int(kCVPixelFormatType_32BGRA) ? 4 : 0
            guard n > 0, d.count >= row * h, row >= w * n else { continue }
            let sx = Double(w) / Double(W), sy = Double(h) / Double(H), x = Int((Double(r.minX) * sx).rounded()), y = Int((Double(r.minY) * sy).rounded()), cw = min(w - x, Int((Double(r.width) * sx).rounded())), ch = min(h - y, Int((Double(r.height) * sy).rounded()))
            guard cw > 0, ch > 0 else { continue }
            var o = Data(capacity: cw * n * ch); for j in 0..<ch { let b = d.startIndex + (y + j) * row + x * n; o.append(d[b..<b + cw * n]) }
            i[kCGImagePropertyWidth] = cw; i[kCGImagePropertyHeight] = ch; i[kCGImagePropertyBytesPerRow] = cw * n
            a[kCGImageAuxiliaryDataInfoData] = o; a[kCGImageAuxiliaryDataInfoDataDescription] = i; return (k, a)
        }
        return nil
    }

    /// 비율 r(가로/세로)로 가운데를 자른 크기
    static func crop(_ W: Int, _ H: Int, _ r: Double) -> (Int, Int) { let w = min(Double(W), Double(H) * r); return (Int(w.rounded()) & ~1, Int((w / r).rounded()) & ~1) }
}
