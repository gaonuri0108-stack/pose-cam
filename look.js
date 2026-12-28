/* 감성 보정: 화면의 밝기·색을 재서 목표 톤 쪽으로 조금 당긴다. 밝기와 색만 바꾸고 픽셀은 섞지 않으므로 선명도는 원본 그대로다.
   재원 = 인물 사진 72장, 나머지 = 인물 사진 233장을 잰 중앙값
   디카 = 실제 디카로 찍은 인물 사진 66장(낮 33: 익서스 850 등, 밤 플래시 7, 살구 26: 엑슬림 Z2300·익서스 70·ixy 900)
   skin: 플래시 받은 얼굴 밝기(여기에 노출을 맞춘다), back: 뒤로 갈수록 어두워지는 정도, face: 얼굴색(노란기, 붉은기), pull·lim: 목표로 당기는 정도
   y: 어두운 쪽부터 2·10·25·50·75·90·98% 밝기, c: 무채색 면(벽·흰옷)의 어두운·중간·밝은 색, top: 제일 밝은 곳을 누르는 한계 */
const L = (y, c, sat, top, x = {}) => ({ y, c, sat, top, ...x });
export const LOOKS = {
  '재원': L([.070, .176, .304, .504, .668, .767, .858], [-.016, .008, -.021, .009, -.020, .013], .050, .945, { skin: .64, back: .1, max: .7, face: [-.045, .046] }),
  '재원 순한맛': L([.070, .176, .304, .504, .668, .767, .858], [-.016, .008, -.021, .009, -.020, .013], .050, .945, { skin: .64, back: .1, max: .7, face: [-.045, .046], part: .5 }),
  '소현': L([.073, .124, .216, .347, .596, .761, .886], [-.020, .011, -.026, .010, -.019, .012], .053, 0.966, { skin: 0.63, back: 0, max: .7, face: [-.053, .054] }),
  '로즐린': L([.064, .174, .399, .591, .703, .801, .911], [-.006, .006, -.021, .014, -.016, .007], .042, 0.985, { skin: 0.63, back: 0, max: .7, face: [-.054, .049] }),
  '레인': L([.053, .125, .267, .560, .751, .853, .925], [-.009, .008, -.031, .021, -.027, .016], .042, 0.985, { skin: 0.65, back: 0, max: .7, face: [-.046, .039] }),
  '누이수': L([.066, .129, .229, .408, .625, .779, .935], [-.016, .007, -.014, .008, -.011, .005], .045, 0.985, { skin: 0.60, back: 0, max: .7, face: [-.052, .052] }),
  '큐들': L([.067, .110, .181, .423, .730, .834, .936], [-.008, .009, -.023, .011, -.019, .006], .034, 0.985, { skin: 0.71, back: 0, max: .7, face: [-.046, .053] }),
  '크림': L([.082, .205, .461, .665, .803, .872, .932], [-.007, .007, -.022, .015, -.019, .008], .037, .975),
  '따뜻': L([.065, .128, .294, .535, .698, .816, .915], [-.013, .010, -.030, .020, -.027, .017], .053, .970),
  '차분': L([.054, .106, .192, .366, .559, .699, .847], [-.011, .005, -.016, .008, -.013, .006], .046, .960),
  '디카 낮': L([.123, .204, .308, .481, .640, .793, .963], [-.010, .002, -.014, .006, -.009, .006], 0.039, 0.995, { skin: .82, back: .5, face: [-.035, .052], pull: .6, lim: .09 }),
  '디카 밤': L([.042, .094, .149, .260, .446, .726, .909], [-.009, .011, .004, .012, -.005, .007], 0.028, 0.985, { skin: .82, back: 1.7, face: [-.040, .052], pull: .5, lim: .08 }),
  '디카 살구': L([.051, .102, .241, .447, .608, .694, .804], [-.014, .019, -.030, .019, -.017, .009], 0.059, 0.97, { skin: .75, back: .8, face: [-.048, .050], pull: .6, lim: .09 }),
};
const PCT = [.02, .10, .25, .50, .75, .90, .98], clamp = (v, a, b) => Math.min(b, Math.max(a, v));
const small = document.createElement('canvas'); small.width = 48; small.height = 64; const sx = small.getContext('2d', { willReadFrequently: true });

/* 그림 한 장의 밝기 분포와, 색이 거의 없는 면의 색. 무채색 면이 적으면 그 밝기에선 색을 안 건드린다(null) */
export function measure(src, W, H, zoom = 1) {
  const k = Math.max(48 / W, 64 / H) * zoom; sx.imageSmoothingQuality = 'high'; sx.drawImage(src, (48 - W * k) / 2, (64 - H * k) / 2, W * k, H * k);
  const d = sx.getImageData(0, 0, 48, 64).data, n = d.length / 4, ys = new Float32Array(n), z = [0, 0, 0, 0, 0, 0, 0, 0, 0]; let sat = 0, kw = 0, kx = 0, ky = 0; const ks = []; let kb = 0, kr = 0;
  for (let i = 0; i < n; i++) { const r = d[i * 4] / 255, g = d[i * 4 + 1] / 255, b = d[i * 4 + 2] / 255, y = .299 * r + .587 * g + .114 * b, cb = (b - y) * .564, cr = (r - y) * .713, s = Math.hypot(cb, cr), q = y < .33 ? 0 : y < .66 ? 3 : 6;
    ys[i] = y; sat += s; const px = (i % 48 + .5) / 48, py = ((i / 48 | 0) + .5) / 64; if (y > .25 && cr > .018 && cr < .13 && cb < -.012 && cb > -.12 && cr > -cb * .45 && cr < -cb * 2.6) { const w = Math.exp(-((px - .5) ** 2 + (py - .42) ** 2) * 7); if (w > .25) { ks.push(y); kb += w * cb; kr += w * cr; kw += w; kx += w * px; ky += w * py; } }
    if (s < .06) { z[q] += cb; z[q + 1] += cr; z[q + 2]++; } }
  ys.sort(); const c = []; for (const q of [0, 3, 6]) z[q + 2] > n * .03 ? c.push(z[q] / z[q + 2], z[q + 1] / z[q + 2]) : c.push(null, null);
  return { y: PCT.map(p => ys[Math.round(p * (n - 1))]), c, sat: sat / n, top: .965, k: ks.length > n * .012 ? { b: kb / kw, c: kr / kw, y: ks.sort((a, b) => a - b)[Math.round(ks.length * .5)], x: clamp(kx / kw, .3, .7), v: clamp(ky / kw, .25, .62), r: clamp(Math.sqrt(ks.length / n) * .9, .18, .34) } : null };
}
export const blend = (a, b, t) => !a ? b : { ...b, y: a.y.map((v, i) => v + (b.y[i] - v) * t), c: a.c.map((v, i) => v === null || b.c[i] === null ? b.c[i] : v + (b.c[i] - v) * t), sat: a.sat + (b.sat - a.sat) * t, k: !a.k || !b.k ? b.k || a.k : Object.fromEntries(Object.keys(b.k).map(q => [q, a.k[q] + (b.k[q] - a.k[q]) * t * .6])) };

/* 잰 값 → 밝기 곡선 256칸 + 색 이동. 장면 밝기를 억지로 바꾸지 않게 절반만, 정해진 폭 안에서만 당긴다 */
function plan(m, t, amt) {
  amt *= t.part || 1; /* 순한맛은 같은 필터를 절반만 */
  const xs = [0], v = [.012]; m.y.forEach((x, i) => { x = Math.max(x, xs[xs.length - 1] + .012); if (x > .97) return; xs.push(x); v.push(x + clamp((t.y[i] - x) * (t.pull || .8), -(t.lim || .125), t.lim || .125)); }); xs.push(1); v.push(t.top);
  for (let i = v.length - 2; i > 0; i--) v[i] = Math.min(v[i], v[i + 1] - (xs[i + 1] - xs[i]) * .5); for (let i = 1; i < v.length; i++) v[i] = Math.max(v[i], v[i - 1] + (xs[i] - xs[i - 1]) * .5);
  const raw = new Float32Array(256); for (let i = 0, j = 0; i < 256; i++) { const x = i / 255; while (j < xs.length - 2 && x > xs[j + 1]) j++; raw[i] = v[j] + (v[j + 1] - v[j]) * (x - xs[j]) / (xs[j + 1] - xs[j]); }
  const lut = new Uint8Array(512); for (let i = 0; i < 256; i++) { let s = 0, w = 0; for (let k = -26; k <= 26; k++) { const e = Math.exp(-k * k / 288), a = i + k, y = a < 0 ? 2 * raw[0] - raw[-a] : a > 255 ? 2 * raw[255] - raw[510 - a] : raw[a]; s += y * e; w += e; }
    const o = Math.round(65535 * clamp(i / 255 + (s / w - i / 255) * amt, 0, 1)); lut[i * 2] = o >> 8; lut[i * 2 + 1] = o & 255; }
  const S = 1 + (clamp(t.sat / Math.max(m.sat, .005), .66, 1.1) - 1) * .8 * amt;
  /* 플래시: 필터를 거친 얼굴이 목표 밝기가 되도록 노출을 올리고, 얼굴에서 멀수록 어둡게 */
  const k = m.k || { y: .5, x: .5, v: .44, r: .28 }, q = Math.round(k.y * 255) * 2, now = (lut[q] * 256 + lut[q + 1]) / 65535, goal = Math.max(t.skin || 0, Math.min(.74, m.k ? m.k.y : 0)), fl = t.skin ? [clamp(Math.log2((-Math.log2(1 - goal ** 2)) / (-Math.log2(1 - Math.min(.9, now) ** 2))), -.15, m.k ? t.max || 1.15 : .3) * amt, t.back * amt, k.x, k.v, k.r] : [0, 0, .5, .5, 1];
  const c = t.c.map((x, i) => m.c[i] === null || x === null ? 0 : clamp((x - m.c[i] * S) * .85, -.032, .032) * amt);
  /* 얼굴색: 벽·옷 색을 옮긴 뒤의 얼굴이 목표 색이 되게. 볼과 입술의 붉은기는 비율로만 바꿔서 남긴다 */
  let sk = [1, 1]; if (m.k) { const [tb, tr] = t.face || [-.046, .046], w = clamp((m.k.y - .5) / .3, 0, 1), at = i => m.k[i ? 'c' : 'b'] * S + c[2 + i] * (1 - w) + c[4 + i] * w; sk = [1 + (clamp(tb / Math.min(-.012, at(0)), .5, 1.25) - 1) * .85 * amt, 1 + (clamp(tr / Math.max(.014, at(1)), .6, 1.5) - 1) * .85 * amt]; }
  return { lut, S, fl, sk, c };
}

const FLAT = { S: 1, fl: [0, 0, .5, .5, 1], sk: [1, 1], c: [0, 0, 0, 0, 0, 0], lut: new Uint8Array(512).map((_, i) => { const o = Math.round(65535 * (i >> 1) / 255); return i & 1 ? o & 255 : o >> 8; }) };
const VS = 'attribute vec2 p;varying vec2 u,v;uniform vec4 crop;void main(){vec2 q=p*.5+.5;v=vec2(q.x,1.-q.y);u=crop.xy+vec2(q.x,1.-q.y)*crop.zw;gl_Position=vec4(p,0.,1.);}';
const FS = `precision highp float;varying vec2 u,v;uniform sampler2D im,cv;uniform vec2 c0,c1,c2,at,sk;uniform float S,ev,as;uniform vec3 fl;
float C(float i){vec4 t=texture2D(cv,vec2((i+.5)/256.,.5));return (t.r*65280.+t.a*255.)/65535.;}
void main(){vec3 c=texture2D(im,u).rgb;float y=dot(c,vec3(.299,.587,.114)),q=y*255.,f=floor(q),n=mix(C(f),C(min(f+1.,255.)),q-f);
vec2 h=vec2((c.b-y)*.564,(c.r-y)*.713)*S;h+=mix(mix(c0,c1,smoothstep(.18,.48,y)),c2,smoothstep(.5,.8,y))*smoothstep(0.,.1,y);
h*=mix(vec2(1.),sk,smoothstep(.01,.04,h.y)*smoothstep(0.,-.025,h.x)*smoothstep(.18,.4,y));
float r=n+h.y/.713,l=n+h.x/.564;vec3 o=clamp(vec3(r,(n-.299*r-.114*l)/.587,l),0.,1.);
vec2 e=(v-at)*vec2(min(as,1.),min(1./as,1.));float g=exp(-dot(e,e)/(fl.z*fl.z*2.)),k=ev+fl.x*g-fl.y*(1.-g);
if(abs(k)>.002){vec3 x=o*o;x=k>0.?1.-pow(1.-x,vec3(exp2(k))):x*exp2(k);o=sqrt(x);}
gl_FragColor=vec4(o+(fract(52.9829189*fract(dot(floor(gl_FragCoord.xy),vec2(.06711056,.00583715))))-.5)/255.,1.);}`;

/* 화면용 하나, 저장용 하나를 따로 만든다. 못 만들면 null → 보정 없이 찍힌다 */
export function painter(canvas) {
  const g = canvas.getContext('webgl', { alpha: false, antialias: false, depth: false, preserveDrawingBuffer: false }); if (!g) return null;
  const P = g.createProgram(); for (const [k, s] of [[g.VERTEX_SHADER, VS], [g.FRAGMENT_SHADER, FS]]) { const h = g.createShader(k); g.shaderSource(h, s); g.compileShader(h); if (!g.getShaderParameter(h, g.COMPILE_STATUS)) { console.error(g.getShaderInfoLog(h)); return null; } g.attachShader(P, h); }
  g.linkProgram(P); if (!g.getProgramParameter(P, g.LINK_STATUS)) return null; g.useProgram(P);
  g.bindBuffer(g.ARRAY_BUFFER, g.createBuffer()); g.bufferData(g.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), g.STATIC_DRAW); const at = g.getAttribLocation(P, 'p'); g.enableVertexAttribArray(at); g.vertexAttribPointer(at, 2, g.FLOAT, false, 0, 0);
  const tex = i => { g.activeTexture(g.TEXTURE0 + i); g.bindTexture(g.TEXTURE_2D, g.createTexture()); for (const [a, b] of [[g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE], [g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE], [g.TEXTURE_MIN_FILTER, g.LINEAR], [g.TEXTURE_MAG_FILTER, g.LINEAR]]) g.texParameteri(g.TEXTURE_2D, a, b); }; tex(0); tex(1); for (const f of [g.TEXTURE_MIN_FILTER, g.TEXTURE_MAG_FILTER]) g.texParameteri(g.TEXTURE_2D, f, g.NEAREST); g.pixelStorei(g.UNPACK_COLORSPACE_CONVERSION_WEBGL, g.NONE); g.pixelStorei(g.UNPACK_ALIGNMENT, 1);
  const U = n => g.getUniformLocation(P, n), u = Object.fromEntries(['im', 'cv', 'c0', 'c1', 'c2', 'S', 'crop', 'ev', 'fl', 'as', 'at', 'sk'].map(n => [n, U(n)])), max = g.getParameter(g.MAX_TEXTURE_SIZE); g.uniform1i(u.im, 0); g.uniform1i(u.cv, 1);
  return { max, draw(src, W, H, w, h, m, look, amt, zoom = 1, ev = 0) { if (g.isContextLost()) return false;
    if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; } g.viewport(0, 0, w, h);
    const p = look ? plan(m, look, amt) : FLAT, r = w / h, cw = Math.min(1, H * r / W) / zoom, ch = Math.min(1, W / r / H) / zoom;
    g.activeTexture(g.TEXTURE1); g.texImage2D(g.TEXTURE_2D, 0, g.LUMINANCE_ALPHA, 256, 1, 0, g.LUMINANCE_ALPHA, g.UNSIGNED_BYTE, p.lut);
    g.activeTexture(g.TEXTURE0); g.texImage2D(g.TEXTURE_2D, 0, g.RGB, g.RGB, g.UNSIGNED_BYTE, src);
    g.uniform4f(u.crop, (1 - cw) / 2, (1 - ch) / 2, cw, ch); [0, 1, 2].forEach(i => g.uniform2f(u['c' + i], p.c[i * 2], p.c[i * 2 + 1]));
    g.uniform1f(u.S, p.S); g.uniform1f(u.ev, ev * 1.5); g.uniform3f(u.fl, p.fl[0], p.fl[1], p.fl[4]); g.uniform2f(u.at, p.fl[2], p.fl[3]); g.uniform1f(u.as, r); g.uniform2f(u.sk, p.sk[0], p.sk[1]); g.drawArrays(g.TRIANGLES, 0, 3); return true; } };
}

/* 마음에 드는 사진 여러 장의 가운데 톤으로 새 필터를 만든다 */
export function lookFrom(list) { const mid = v => { v = v.filter(x => x !== null).sort((a, b) => a - b); return v.length ? (v[(v.length - 1) >> 1] + v[v.length >> 1]) / 2 : null; };
  const y = PCT.map((_, i) => mid(list.map(m => m.y[i]))); return L(y, [0, 1, 2, 3, 4, 5].map(i => mid(list.map(m => m.c[i]))), mid(list.map(m => m.sat)), clamp(y[6] + .087, .93, .985)); }
