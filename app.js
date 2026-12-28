import { LOOKS, measure, blend, painter, lookFrom } from './look.js';
const $ = id => document.getElementById(id);
const LOCAL = ['localhost', '127.0.0.1'].includes(location.hostname);
const FOLDERS = ['셀카', '거울샷', '남찍사', '카페', '전신', '디카'];

/* 저장소: 이 폰 안에만 */
const db = await new Promise((ok, no) => { const r = indexedDB.open('pose-camera', 1);
  r.onupgradeneeded = () => r.result.createObjectStore('poses', { keyPath: 'id' }); r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error); });
const tx = (mode, f) => new Promise((ok, no) => { const t = db.transaction('poses', mode), r = f(t.objectStore('poses')); t.oncomplete = () => ok(r?.result); t.onerror = () => no(t.error); });
let poses = [], folder = '전체', picked = null, pose = null, shot = null;
const urls = new Map();
const url = (p, k) => { const key = p.id + k; if (!urls.has(key)) urls.set(key, URL.createObjectURL(p[k])); return urls.get(key); };
const S = Object.assign({ op: 40, timer: 0, face: 'environment', look: '재원', amt: 100, ratio: '사진', wide: false, shape: '전체', ev: 0, adj: 'amt', quiet: false, lines: false, light: false, tab: 'ref', open: true }, JSON.parse(localStorage.getItem('pose-set') || '{}'));
const keep = () => localStorage.setItem('pose-set', JSON.stringify(S));
const show = v => ['lib', 'cam', 'shot'].forEach(k => $(k).hidden = k !== v);
const busy = t => { $('busy').hidden = !t; $('busyT').textContent = t || ''; };
let noteT; const note = (t, ms = 2600) => { clearTimeout(noteT); $('note').hidden = !t; $('note').textContent = t || ''; if (t && ms) noteT = setTimeout(() => $('note').hidden = true, ms); };
const el = (tag, props = {}, ...kids) => { const e = Object.assign(document.createElement(tag), props); e.append(...kids); return e; };

function sheet(title, items) { return new Promise(ok => { const done = v => { $('sheet').hidden = true; ok(v); };
  $('card').replaceChildren(el('h2', { textContent: title }), ...items.map(([t, v, c]) => el('button', { textContent: t, className: c || '', onclick: () => done(v) })));
  $('sheet').onclick = e => e.target === $('sheet') && done(null); $('sheet').hidden = false; }); }

/* 사진 모양: 가로/세로 비율(r)로 나눈다 */
const SHAPES = ['전체', '세로', '정사각', '가로'], shapeOf = r => r > 1.06 ? '가로' : r > .94 ? '정사각' : '세로';
const thumbSize = r => r > 1.06 ? [360, 270] : r > .94 ? [300, 300] : [270, 360];
async function jpgRatio(blob) { const d = new DataView(await blob.slice(0, 262144).arrayBuffer()); let p = 2; while (p + 9 < d.byteLength) { if (d.getUint8(p) !== 255) return null; const m = d.getUint8(p + 1); if (m >= 0xC0 && m <= 0xCF && ![0xC4, 0xC8, 0xCC].includes(m)) return d.getUint16(p + 7) / d.getUint16(p + 5); p += 2 + d.getUint16(p + 2); } return null; }
/* 사진을 가볍게 줄여서 보관한다 */
async function makePose(blob) { const u = URL.createObjectURL(blob), im = new Image(); im.src = u;
  try { await im.decode(); const W = im.naturalWidth, H = im.naturalHeight;
    const cut = (w, h, k, dy) => { const c = el('canvas', { width: Math.round(w), height: Math.round(h) }); c.getContext('2d').drawImage(im, (w - W * k) / 2, (h - H * k) * dy, W * k, H * k); return new Promise((ok, no) => c.toBlob(b => b ? ok(b) : no(new Error('blob')), 'image/jpeg', .88)); };
    const k = Math.min(1, 1600 / Math.max(W, H)); return { photo: await cut(W * k, H * k, k, 0), thumb: await cut(...thumbSize(W / H), Math.max(thumbSize(W / H)[0] / W, thumbSize(W / H)[1] / H), .35), ratio: W / H };
  } finally { URL.revokeObjectURL(u); } }

/* 포즈 모음 */
const inFolder = () => poses.filter(p => (folder === '전체' || p.folder === folder) && (S.shape === '전체' || shapeOf(p.ratio) === S.shape));
function drawLib() {
  $('chips').replaceChildren(...['전체', ...FOLDERS].map(f => el('button', { textContent: f, className: f === folder ? 'on' : '', onclick: () => { folder = f; drawLib(); } })));
  requestAnimationFrame(() => { const c = $('chips'), b = c.querySelector('.on'); if (b) c.scrollLeft = b.offsetLeft - (c.clientWidth - b.offsetWidth) / 2; });
  $('shapes').replaceChildren(...SHAPES.map(s => el('button', { textContent: s === '전체' ? '모든 모양' : s, className: s === S.shape ? 'on' : '', onclick: () => { S.shape = s; keep(); drawLib(); } })));
  const list = inFolder();
  $('grid').replaceChildren(...(list.length ? list.map(p => el('button', { className: 'cell' + (p.ratio > 1.06 ? ' w' : '') + (picked?.has(p.id) ? ' sel' : ''), ariaLabel: p.folder + ' 레퍼런스',
    onclick: () => { if (!picked) return openCam(p); picked.has(p.id) ? picked.delete(p.id) : picked.add(p.id); drawLib(); } }, el('img', { src: url(p, 'thumb'), alt: '', loading: 'lazy' })))
    : [el('div', { className: 'empty' }, ...(poses.length ? [el('b', { textContent: '이 모양의 사진이 아직 없어요' }), '다른 폴더나 모양을 골라 보세요.'] : [el('b', { textContent: '따라 찍을 사진을 넣어 보세요' }), '앨범에 저장해 둔 사진을 고르면 카메라 위에 투명하게 겹쳐 줘요.']))]));
  $('edit').textContent = picked ? '완료' : '선택'; $('edit').hidden = !poses.length; $('barA').hidden = !!picked; $('barB').hidden = !picked;
  $('del').disabled = $('move').disabled = !picked?.size;
}
$('edit').onclick = () => { picked = picked ? null : new Set(); drawLib(); };
$('del').onclick = async () => { const n = picked.size; if (!await sheet(`레퍼런스 ${n}장을 삭제할까요?`, [['삭제하기', 1, 'red'], ['닫기', null]])) return;
  for (const id of picked) await tx('readwrite', s => s.delete(id)); poses = poses.filter(p => !picked.has(p.id)); picked = null; drawLib(); };
$('move').onclick = async () => { const f = await sheet('어느 폴더로 옮길까요?', FOLDERS.map(f => [f, f])); if (!f) return;
  for (const p of poses) if (picked.has(p.id)) { p.folder = f; await tx('readwrite', s => s.put(p)); } picked = null; folder = f; drawLib(); };
$('add').onclick = () => $('file').click();
$('file').onchange = async e => { const files = [...e.target.files]; e.target.value = ''; if (!files.length) return;
  const zips = files.filter(f => /\.zip$/i.test(f.name)); if (zips.length) { for (const z of zips) await addZip(z); return; }
  const f = folder !== '전체' ? folder : await sheet('어느 폴더에 넣을까요?', FOLDERS.map(f => [f, f])); if (f) await addAll(files.map(b => [b, f])); };
async function addAll(list) { let failed = 0;
  for (const [i, [blob, f]] of list.entries()) { busy(`사진을 넣고 있어요 ${i + 1}/${list.length}`);
    try { const p = { id: Date.now() + '-' + i, folder: f, ...await makePose(blob) };
      await tx('readwrite', s => s.put(p)); poses.unshift(p); } catch (err) { console.error(err); failed++; } }
  busy(); drawLib(); navigator.storage?.persist?.(); if (!$('cam').hidden && failed < list.length) { pose = poses[0]; home(); drawCam(); }
  if (failed) await sheet(`사진 ${failed}장을 넣지 못했어요`, [['확인', 1]]); }

/* 맥에서 만든 묶음(zip)을 폴더째 넣는다. 안의 사진은 압축하지 않은 상태여야 한다 */
async function addZip(file, quiet) { const say = t => quiet || busy(t); say('묶음을 열고 있어요');
  try { const cut = async (a, b) => file.slice(a, b).arrayBuffer(), tail = new DataView(await cut(Math.max(0, file.size - 65557), file.size)); let e = tail.byteLength - 22; while (e >= 0 && tail.getUint32(e, true) !== 0x06054b50) e--;
    if (e < 0) throw new Error('zip'); const n = tail.getUint16(e + 10, true), at = tail.getUint32(e + 16, true), cd = new DataView(await cut(at, at + tail.getUint32(e + 12, true))), all = new Map();
    for (let i = 0, p = 0; i < n; i++) { const L = cd.getUint16(p + 28, true); all.set(new TextDecoder().decode(new Uint8Array(cd.buffer, p + 46, L)).normalize('NFC'), { how: cd.getUint16(p + 10, true), size: cd.getUint32(p + 20, true), off: cd.getUint32(p + 42, true) }); p += 46 + L + cd.getUint16(p + 30, true) + cd.getUint16(p + 32, true); }
    const read = async x => { if (x.how) throw new Error('packed'); const h = new DataView(await cut(x.off, x.off + 30)), s = x.off + 30 + h.getUint16(26, true) + h.getUint16(28, true); return new Blob([await cut(s, s + x.size)], { type: 'image/jpeg' }); };
    const list = [...all.keys()].filter(k => /\.jpe?g$/i.test(k) && !k.startsWith('_') && FOLDERS.includes(k.split('/')[0])).sort().reverse(), have = new Set(poses.map(p => p.id)); let done = 0;
    for (const k of list) { say(`레퍼런스를 넣고 있어요 ${++done}/${list.length}`); const id = 'ref-' + k; if (have.has(id)) continue; const photo = await read(all.get(k)), th = all.get('_thumb/' + k);
      const p = { id, folder: k.split('/')[0], ...(th ? { photo, thumb: await read(th), ratio: await jpgRatio(photo) } : await makePose(photo)) }; await tx('readwrite', s => s.put(p)); poses.push(p); }
    sortPoses(); say(); const pos = [$('grid').scrollTop, $('strip').scrollLeft]; drawLib(); if (!$('cam').hidden) drawCam(); $('grid').scrollTop = pos[0]; $('strip').scrollLeft = pos[1]; navigator.storage?.persist?.(); if (!list.length) await sheet('묶음 안에 사진이 없어요', [['확인', 1]]); return true;
  } catch (err) { console.error(err); say(); drawLib(); await sheet(err.name === 'QuotaExceededError' ? '폰에 남은 공간이 부족해요' : '이 묶음은 열 수 없어요', [['확인', 1]]); } }
/* 내가 넣은 사진이 먼저, 묶음 사진은 순서대로 */
const sortPoses = () => poses.sort((a, b) => { const x = a.id.startsWith('ref-'), y = b.id.startsWith('ref-'); return x !== y ? x - y : x ? (a.id.split('/')[1].localeCompare(b.id.split('/')[1]) || a.id.localeCompare(b.id)) : b.id.localeCompare(a.id); });

/* 필터 */
const paint = painter($('live')), lab = document.createElement('canvas'); let big, now = null, nowAt = 0, loop = 0;
const mine = JSON.parse(localStorage.getItem('pose-looks') || '{}'), all = () => ({ ...LOOKS, ...mine });
const like = new Map(); /* 레퍼런스 사진의 톤 */
async function toneOf(p) { if (!like.has(p.id)) { const b = await createImageBitmap(p.thumb); like.set(p.id, measure(b, b.width, b.height)); b.close?.(); } return like.get(p.id); }
const lookOf = (n, p) => n === '없음' ? null : n === '사진처럼' ? (p && like.get(p.id)) || LOOKS['재원'] : all()[n] || LOOKS['재원'];
const lookNow = p => lookOf(S.look, p);
const icon = (d, t, props) => { const b = el('button', { className: 'tool', ...props }); b.innerHTML = `<svg viewBox="0 0 24 24"><path d="${d}"/></svg>${t}`; return b; };
/* 동그란 미리보기는 지금 화면(또는 찍은 사진)에 그 필터를 입힌 모습이다 */
let barNo = 0;
async function lookBar(box, p, src, W, H, after) { const me = ++barNo, x0 = $(box).scrollLeft; if (p) await toneOf(p); if (me !== barNo) return; big ??= painter(lab);
  const names = ['없음', ...Object.keys(all()), ...(p ? ['사진처럼'] : [])], cur = names.includes(S.look) ? S.look : '재원'; let base = null, tone;
  if (W) { base = el('canvas', { width: 84, height: 84 }); const k = Math.max(84 / W, 84 / H); base.getContext('2d').drawImage(src, (84 - W * k) / 2, (84 - H * k) / 2, W * k, H * k); tone = measure(base, 84, 84); }
  $(box).replaceChildren(...names.map(n => { const c = el('canvas', { width: 84, height: 84 }), l = lookOf(n, p); if (base) { if (l && big?.draw(base, 84, 84, 84, 84, tone, l, S.amt / 100)) c.getContext('2d').drawImage(lab, 0, 0); else c.getContext('2d').drawImage(base, 0, 0); }
    return el('button', { className: 'look' + (n === cur ? ' on' : ''), onclick: async () => { if (n === cur && mine[n]) { if (await sheet(`내 필터 '${n}'`, [['필터 지우기', 1, 'red'], ['닫기', null]])) { delete mine[n]; localStorage.setItem('pose-looks', JSON.stringify(mine)); S.look = '재원'; } } else S.look = n; keep(); after(); if (/^디카/.test(S.look) && !S.light && !$('cam').hidden) note('번개 버튼으로 플래시를 켜면 더 디카 같아요.'); } }, c, n); }),
    el('button', { className: 'look', onclick: () => newLook(p, after) }, el('i', { textContent: '+' }), '만들기')); $(box).scrollLeft = x0; }
/* 내 필터 만들기 */
let toneDone; async function newLook(p, after) { const how = await sheet('내 필터 만들기', [['톤이 마음에 드는 사진 고르기', 'pick'], ...(p ? [['지금 레퍼런스 톤으로 만들기', 'pose']] : []), ['닫기', null]]);
  const done = async tones => { if (!tones.length) return sheet('사진을 열 수 없어요', [['확인', 1]]); const n = await ask('필터 이름을 정해 주세요', tones.length > 1 ? `사진 ${tones.length}장의 가운데 톤으로 만들어요.` : '여러 장을 고르면 더 정확해져요.'); if (!n) return; mine[n] = lookFrom(tones); localStorage.setItem('pose-looks', JSON.stringify(mine)); S.look = n; keep(); after(); };
  if (how === 'pose') done([await toneOf(p)]); if (how === 'pick') { toneDone = done; $('tone').click(); } }
$('tone').onchange = async e => { const fs = [...e.target.files], out = []; e.target.value = ''; if (!fs.length) return;
  for (const [i, f] of fs.entries()) { busy(`톤을 재고 있어요 ${i + 1}/${fs.length}`); const u = URL.createObjectURL(f), im = new Image(); im.src = u; try { await im.decode(); out.push(measure(im, im.naturalWidth, im.naturalHeight)); } catch (err) { console.error(err); } URL.revokeObjectURL(u); } busy(); toneDone(out); };
const ask = (title, text) => new Promise(ok => { const i = el('input', { type: 'text', maxLength: 8, placeholder: '예: 겨울 카페', enterKeyHint: 'done' }), end = v => { $('sheet').hidden = true; ok(v); }, go = () => { const v = i.value.trim(); if (!v) return i.focus(); if (LOOKS[v] || v === '없음' || v === '사진처럼') { i.value = ''; i.placeholder = '이미 있는 이름이에요'; return i.focus(); } end(v); };
  i.onkeydown = e => e.key === 'Enter' && go(); $('card').replaceChildren(el('h2', { textContent: title }), el('p', { textContent: text }), i, el('button', { textContent: '필터 저장', onclick: go }), el('button', { textContent: '닫기', onclick: () => end(null) })); $('sheet').onclick = e => e.target === $('sheet') && end(null); $('sheet').hidden = false; i.focus(); });
/* 막대 하나로 필터 세기와 밝기(노출)를 번갈아 조절한다 */
const drawAdj = p => { const look = !!lookNow(p), ev = S.adj === 'ev' || !look; document.querySelectorAll('.amt').forEach(r => { r.min = ev ? -100 : 20; r.max = ev ? 100 : 150; r.value = ev ? S.ev : S.amt; r.ariaLabel = ev ? '밝기' : '필터 세기'; }); document.querySelectorAll('.kAmt').forEach(b => { b.hidden = !look; b.className = 'kAmt' + (ev ? '' : ' on'); }); document.querySelectorAll('.kEv').forEach(b => { b.className = 'kEv' + (ev ? ' on' : ''); b.textContent = S.ev ? `밝기 ${S.ev > 0 ? '+' : ''}${(S.ev / 100).toFixed(1)}` : '밝기'; }); };
document.querySelectorAll('.kAmt,.kEv').forEach(b => b.onclick = () => { const ev = b.classList.contains('kEv'); if (ev && S.adj === 'ev' && S.ev) { S.ev = 0; if (!$('shot').hidden) develop(); } S.adj = ev ? 'ev' : 'amt'; keep(); drawAdj($('shot').hidden ? pose : shot.pose); });
document.querySelectorAll('.amt').forEach(r => r.oninput = e => { const ev = +r.min < 0, v = +e.target.value; if (ev) S.ev = Math.abs(v) < 6 ? 0 : v; else S.amt = v; drawAdj($('shot').hidden ? pose : shot.pose); keep(); if (!$('shot').hidden) { clearTimeout(amtT); amtT = setTimeout(develop, 120); } }); let amtT;

const camSrc = () => fakeOn ? [$('fake'), $('fake').width, $('fake').height] : [$('video'), $('video').videoWidth, $('video').videoHeight];
function live() { cancelAnimationFrame(loop); if ($('cam').hidden) return; loop = requestAnimationFrame(live); const k = lookNow(pose), [src, W, H] = camSrc();
  if ((!k && !S.ev) || !W || (!fakeOn && $('video').readyState < 2)) { $('live').hidden = true; return; }
  const t = performance.now(); if (!now || t - nowAt > 250) { now = blend(now, measure(src, W, H, Z), now ? .3 : 1); nowAt = t; }
  const d = Math.min(2, devicePixelRatio || 1); $('live').className = front() ? 'mirror' : ''; $('live').hidden = !paint.draw(src, W, H, Math.round(size.w * d), Math.round(size.h * d), now, k, S.amt / 100, Z, S.ev / 100); }

/* 카메라 */
let stream, ultra = null, zoom = 1, Z = 1, fakeOn = false, T = { x: 0, y: 0, s: 1, f: 1 }, size = { w: 3, h: 4 };
const front = () => S.face === 'user', RATIO = { '4:3': 4 / 3, '5:4': 5 / 4, '1:1': 1, '3:2': 1.5, '16:9': 16 / 9 };
/* '사진' = 고른 레퍼런스와 똑같은 비율(없으면 4:3). 직접 고르면 그 비율을 지킨다 */
const lying = () => innerWidth > innerHeight, likePose = () => S.ratio === '사진' && !!pose?.ratio;
const wideNow = () => likePose() ? pose.ratio > 1 : lying() !== S.wide;
const frame = () => { if (likePose()) return Math.min(1.91, Math.max(.5, pose.ratio)); const r = RATIO[S.ratio] || 4 / 3; return wideNow() ? r : 1 / r; };
const near = r => Object.keys(RATIO).reduce((a, b) => Math.abs(RATIO[b] - Math.max(r, 1 / r)) < Math.abs(RATIO[a] - Math.max(r, 1 / r)) ? b : a), ratioName = (k, wide) => wide ? k : k.split(':').reverse().join(':');
const home = () => { T = { x: 0, y: 0, s: 1, f: 1, ...pose?.T }; };
async function openCam(p) { pose = p; if (p) S.ratio = '사진'; home(); show('cam'); drawCam(); await start(); }
/* 폰을 눕히면 가로, '가로로 찍기'를 켜면 폰은 세로인 채로 가로 */
function fit() { const a = $('area').getBoundingClientRect(); if (!a.width || !a.height) return; const r = frame(), w = Math.floor(Math.min(a.width, a.height * r)); size = { w, h: Math.round(w / r) }; $('stage').style.width = size.w + 'px'; $('stage').style.height = size.h + 'px';
  $('ratio').textContent = ratioName(near(r), r > 1); $('ratio').className = likePose() || $('ratios').hidden === false ? 'on' : ''; $('wide').className = r > 1 && !lying() ? 'on' : ''; place(); }
new ResizeObserver(fit).observe($('area'));
let stripKey = '';
function drawStrip() { const list = inFolder(); if (pose && !list.includes(pose)) list.unshift(pose); const key = folder + S.shape + list.length + (list[0]?.id || '') + (list.at(-1)?.id || '');
  if (key !== stripKey) { stripKey = key; $('strip').replaceChildren(icon('M12 5v14M5 12h14', '추가', { onclick: () => $('file').click() }), icon('M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h6v6h-6z', '전체', { onclick: () => { stopCount(); turnNo++; stop(); show('lib'); drawLib(); } }), icon({ 전체: 'M4 7h9v13H4zM8 4h12v9h-5', 세로: 'M7 3h10v18H7z', 정사각: 'M5 5h14v14H5z', 가로: 'M3 7h18v10H3z' }[S.shape], S.shape === '전체' ? '모양' : S.shape, { ariaLabel: '사진 모양 고르기: ' + S.shape, onclick: () => set('shape', SHAPES[(SHAPES.indexOf(S.shape) + 1) % 4]) }),
    ...list.map(p => { const b = el('button', { ariaLabel: p.folder + ' ' + shapeOf(p.ratio) + ' 레퍼런스', className: { 가로: 'w', 정사각: 's', 세로: '' }[shapeOf(p.ratio)], onclick: () => { pose = p === pose ? null : p; if (pose) S.ratio = '사진'; keep(); home(); drawCam(); note(pose?.ratio > 1.06 && !lying() ? '가로 사진이에요. 폰을 눕히면 더 크게 찍혀요.' : ''); } }, el('img', { src: url(p, 'thumb'), alt: '', loading: 'lazy' })); b.dataset.id = p.id; return b; })); }
  for (const b of $('strip').children) b.classList.toggle('on', !!pose && b.dataset.id === pose.id); }
const drawLooks = () => { if (paint && S.tab === 'look' && S.open) { const [src, W, H] = camSrc(); lookBar('looks', pose, src, W, H, drawCam); } };
function drawCam() { const ref = S.tab === 'ref';
  $('ghost').hidden = !pose; if (pose) { const u = url(pose, 'photo'); if ($('ghost').src !== u) $('ghost').src = u; $('ghost').style.opacity = S.op / 100; }
  $('op').value = S.op; drawAdj(pose); if (pose && S.look === '사진처럼') toneOf(pose);
  $('timer').className = S.timer ? 'on' : ''; $('timer').lastChild.textContent = S.timer ? S.timer + '초' : ''; $('lineB').className = S.lines ? 'on' : ''; $('lines').hidden = !S.lines; $('light').className = S.light ? 'on' : ''; $('quiet').className = S.quiet ? 'on' : ''; $('ratios').hidden = true;
  $('tabRef').className = ref && S.open ? 'on' : ''; $('tabLook').className = !ref && S.open ? 'on' : ''; $('tabLook').hidden = !paint; $('panel').className = S.open ? '' : 'shut'; $('panel').style.display = S.open || innerWidth > innerHeight ? '' : 'none'; $('strip').hidden = !ref; $('looks').hidden = ref;
  $('adjRef').hidden = !(ref && pose && S.open); $('adjLook').hidden = ref || !S.open;
  drawZoom(); drawStrip(); drawLooks(); fit(); }
function drawZoom() { const list = [...(ultra && !front() ? [.5] : []), 1, 2], z = zoom < 1 ? zoom : Z, near = zoom < 1 ? .5 : Z < 2 ? 1 : 2; $('zoom').replaceChildren(...list.map(k => el('button', { textContent: k === near ? (Math.round(z * 10) / 10) + '배' : String(k), className: k === near ? 'on' : '', ariaLabel: k + '배', onclick: () => { const re = (k < 1) !== (zoom < 1); zoom = k < 1 ? k : 1; Z = k < 1 ? 1 : k; now = null; drawZoom(); lens(); if (re) start(); } }))); }
const lens = () => { const m = front() ? -1 : 1; $('video').style.transform = $('fake').style.transform = `scale(${m * Z},${Z})`; };
$('ghost').onload = () => { const g = $('ghost'); g.style.objectFit = g.naturalWidth / g.naturalHeight < .5 ? 'cover' : 'contain'; };
const place = () => { $('ghost').style.transform = `translate(${T.x * size.w}px,${T.y * size.w}px) scale(${T.s * T.f},${T.s})`; $('flip').className = T.f < 0 ? 'on' : ''; };
const track = () => stream?.getVideoTracks()[0], torch = on => track()?.applyConstraints({ advanced: [{ torch: on }] }), hasTorch = () => !!track()?.getCapabilities?.().torch;
const stop = () => { stream?.getTracks().forEach(t => t.stop()); stream = null; };
let turnNo = 0;
async function start() { const me = ++turnNo; stop(); fakeOn = false; now = null; lens(); if (paint) live(); $('fake').hidden = true; $('video').hidden = false;
  try {
    const v = { width: { ideal: 4032 }, height: { ideal: 3024 }, ...(zoom < 1 && ultra && !front() ? { deviceId: { exact: ultra } } : { facingMode: S.face }) };
    const got = await navigator.mediaDevices.getUserMedia({ video: v, audio: false });
    if (me !== turnNo || $('cam').hidden) return got.getTracks().forEach(t => t.stop());
    stream = got; $('video').srcObject = got; await $('video').play().catch(() => {}); drawLooks();
    if (ultra === null) { const d = await navigator.mediaDevices.enumerateDevices(); ultra = d.find(x => x.kind === 'videoinput' && /back ultra|후면 울트라/i.test(x.label))?.deviceId || ''; drawZoom(); }
  } catch (e) { if (me !== turnNo || $('cam').hidden) return;
    if (LOCAL) return fake(); note(e.name === 'NotAllowedError' ? '카메라가 막혀 있어요. 설정 > 앱 > Safari > 카메라에서 허용해 주세요.' : '카메라를 켜지 못했어요. 다른 앱이 쓰고 있는지 확인해 주세요.', 0); } }
function fake() { fakeOn = true; $('video').hidden = true; $('fake').hidden = false; note('맥 연습 화면이에요. 폰에선 진짜 카메라가 나와요.', 4000);
  const x = $('fake').getContext('2d'), g = x.createLinearGradient(0, 0, 0, 1200); g.addColorStop(0, '#8b8073'); g.addColorStop(.68, '#6f665b'); g.addColorStop(.68, '#4a4038'); g.addColorStop(1, '#2f2823'); x.fillStyle = g; x.fillRect(0, 0, 900, 1200);
  x.fillStyle = '#d9d2c4'; x.fillRect(90, 150, 300, 420); x.fillStyle = '#a9b8bf'; x.fillRect(110, 170, 260, 380); x.fillStyle = '#d9d2c4'; x.fillRect(234, 170, 12, 380); drawLooks(); }
$('free').onclick = () => openCam(pose);
$('turn').onclick = () => { S.face = front() ? 'environment' : 'user'; zoom = Z = 1; keep(); drawCam(); start(); };
const set = (k, v) => { S[k] = v; keep(); drawCam(); };
$('ratio').onclick = () => { $('ratios').hidden = !$('ratios').hidden; drawRatios(); fit(); };
function drawRatios() { const w = frame() > 1; $('ratios').replaceChildren(...['사진', ...Object.keys(RATIO)].map(k => el('button', { textContent: k === '사진' ? '사진 그대로' : ratioName(k, w), className: k === S.ratio ? 'on' : '', onclick: () => { if (k !== '사진' && likePose()) S.wide = w !== lying(); $('ratios').hidden = true; set('ratio', k); } }))); }
/* 가로·세로를 바꾸면 레퍼런스도 그 모양끼리 보여 준다 */
$('wide').onclick = () => { const w = !(frame() > 1); if (likePose()) S.ratio = near(pose.ratio); S.wide = w !== lying(); S.shape = w ? '가로' : '전체'; set('wide', S.wide); if (w && !lying()) note('폰은 세로로 든 채 가로로 찍어요. 폰을 눕히면 더 크게 찍혀요.', 3200); };
$('quiet').onclick = () => { set('quiet', !S.quiet); note(S.quiet ? '무음으로 찍어요. 화면 한 장면을 저장해서 화질은 조금 낮아질 수 있어요.' : '사진 화질로 찍어요. 폰에 따라 소리가 날 수 있어요.', 3200); };
$('lineB').onclick = () => set('lines', !S.lines);
$('timer').onclick = () => set('timer', { 0: 3, 3: 10, 10: 0 }[S.timer]);
$('light').onclick = () => { set('light', !S.light); if (S.light && !front() && !hasTorch() && !canStill()) note('이 폰의 사파리는 뒤쪽 플래시를 켤 수 없어요. 앞 카메라에선 화면이 환하게 켜져요.', 4000); };
const tab = k => () => { S.open = S.tab !== k || !S.open; S.tab = k; keep(); drawCam(); }; $('tabRef').onclick = tab('ref'); $('tabLook').onclick = tab('look');
const saveT = () => { if (pose) { pose.T = { ...T }; tx('readwrite', s => s.put(pose)); } };
$('flip').onclick = () => { T.f *= -1; place(); saveT(); };
$('reset').onclick = () => { pose.T = null; home(); place(); saveT(); note('레퍼런스를 처음 위치로 돌렸어요.'); };
$('op').oninput = e => { S.op = +e.target.value; keep(); if (pose) $('ghost').style.opacity = S.op / 100; };
$('peek').onpointerdown = () => $('ghost').style.opacity = 0; $('peek').onpointerup = $('peek').onpointercancel = $('peek').onpointerleave = () => $('ghost').style.opacity = S.op / 100;

/* 레퍼런스 탭에선 겹친 사진을 옮기고 키운다. 레퍼런스가 없거나 필터 탭이면 두 손가락은 카메라 줌 */
const pts = new Map(); let g0;
const grab = () => { const p = [...pts.values()], r = $('stage').getBoundingClientRect(); return p.length ? { x: p.reduce((a, b) => a + b.x, 0) / p.length - r.left - r.width / 2, y: p.reduce((a, b) => a + b.y, 0) / p.length - r.top - r.height / 2, d: p.length > 1 ? Math.hypot(p[0].x - p[1].x, p[0].y - p[1].y) : 0, T: { x: T.x * size.w, y: T.y * size.w, s: T.s }, Z } : null; };
$('stage').onpointerdown = e => { if (e.target.closest('button,input')) return; $('stage').setPointerCapture(e.pointerId); pts.set(e.pointerId, { x: e.clientX, y: e.clientY }); g0 = grab(); };
$('stage').onpointermove = e => { if (!pts.has(e.pointerId)) return; pts.set(e.pointerId, { x: e.clientX, y: e.clientY }); const n = grab();
  if (!pose || S.tab === 'look') { if (g0.d && n.d) { Z = Math.min(5, Math.max(1, g0.Z * n.d / g0.d)); lens(); drawZoom(); } return; }
  const s = g0.d && n.d ? Math.min(4, Math.max(.3, g0.T.s * n.d / g0.d)) : g0.T.s, k = s / g0.T.s; T.s = s; T.x = (n.x - (g0.x - g0.T.x) * k) / size.w; T.y = (n.y - (g0.y - g0.T.y) * k) / size.w; place(); };
$('stage').onpointerup = $('stage').onpointercancel = e => { if (!pts.delete(e.pointerId)) return; g0 = grab(); if (pose && S.tab === 'ref') saveT(); };

/* 찍기: 저장되는 사진에는 레퍼런스가 안 들어간다 */
let ticking = null, snapping = false; const stopCount = () => { clearInterval(ticking); ticking = null; $('count').textContent = ''; }, wait = ms => new Promise(r => setTimeout(r, ms));
$('shutter').onclick = () => { if (ticking) return stopCount(); if (!S.timer) return snap(); let n = S.timer; $('count').textContent = n; ticking = setInterval(() => { if (--n) $('count').textContent = n; else { stopCount(); snap(); } }, 1000); };
/* 진짜 사진 촬영(아이폰 17 사파리 등). 안 되거나 늦거나 방향이 다르면 null → 화면 한 장면을 쓴다 */
const canStill = () => !fakeOn && typeof ImageCapture !== 'undefined' && !!ImageCapture.prototype.takePhoto;
async function still(flash) { if (!canStill() || !track()) return null; let u;
  try { const ic = new ImageCapture(track()), cap = flash ? await Promise.race([ic.getPhotoCapabilities().catch(() => null), wait(800)]) : null, lit = !!cap?.fillLightMode?.includes('flash'); if (flash && !lit) return null;
    const b = await Promise.race([ic.takePhoto(lit ? { fillLightMode: 'flash' } : undefined), wait(4000)]); if (!b) return null; u = URL.createObjectURL(b); const im = new Image(); im.src = u; await im.decode();
    const v = $('video'), P = im.naturalWidth, Q = im.naturalHeight; return (P > Q) !== (v.videoWidth > v.videoHeight) || Math.max(P, Q) < Math.max(v.videoWidth, v.videoHeight) ? null : im; }
  catch (e) { console.warn(e); return null; } finally { if (u) setTimeout(() => URL.revokeObjectURL(u), 9000); } }
async function snap() { if (snapping) return; const [src, W, H] = camSrc(); if (!W) return note('카메라가 아직 준비 중이에요.'); snapping = true; let c, lamp = '';
  try { if (S.light && front()) { $('glow').hidden = false; await wait(450); }
    let im = S.quiet ? null : await still(S.light && !front()); if (!im && S.light && !front() && hasTorch()) { lamp = 'torch'; await torch(true).catch(() => {}); await wait(700); }
    /* 영상과 사진은 긴 쪽 화각이 같다고 보고, 화면에 보이던 만큼만 잘라 겹친 사진과 틀이 맞게 한다 */
    const q = im ? Math.max(im.naturalWidth, im.naturalHeight) / Math.max(W, H) : 1, r = size.w / size.h, w = Math.min(W, H * r) / Z * q, h = w / r, x = (c = el('canvas', { width: Math.round(w), height: Math.round(h) })).getContext('2d'), PW = im ? im.naturalWidth : W, PH = im ? im.naturalHeight : H;
    if (front()) { x.translate(c.width, 0); x.scale(-1, 1); } x.drawImage(im || src, (PW - w) / 2, (PH - h) / 2, w, h, 0, 0, c.width, c.height); window.__still = !!im;
  } finally { $('glow').hidden = true; if (lamp === 'torch') torch(false)?.catch(() => {}); snapping = false; }
  $('blink').classList.remove('go'); void $('blink').offsetWidth; $('blink').classList.add('go'); await setShot({ raw: c, pose }); }
async function setShot(s) { if (shot) { URL.revokeObjectURL(shot.url); shot.raw.width = 0; } shot = { ...s, tone: measure(s.raw, s.raw.width, s.raw.height) }; if (await develop()) openShot(); }
/* 찍은 원본은 그대로 두고 필터 입힌 사진을 새로 만든다 */
let devNo = 0;
async function develop() { const me = ++devNo, s = shot, c = s.raw; if (S.look === '사진처럼' && s.pose) await toneOf(s.pose); const k = lookNow(s.pose); let out = c;
  if ((k || S.ev) && paint) { big ??= painter(lab); const z = Math.min(1, big ? big.max / Math.max(c.width, c.height) : 1); if (big?.draw(c, c.width, c.height, Math.round(c.width * z), Math.round(c.height * z), s.tone, k, S.amt / 100, 1, S.ev / 100)) out = lab; }
  const blob = await new Promise(ok => out.toBlob(ok, 'image/jpeg', .97)); if (me !== devNo) return false; if (!blob) { await sheet('사진을 만들지 못했어요. 다시 찍어 주세요.', [['확인', 1]]); return false; }
  if (s.url) URL.revokeObjectURL(s.url); s.blob = blob; s.url = URL.createObjectURL(blob); $('pic').src = s.url; $('last').replaceChildren(el('img', { src: s.url, alt: '' })); return true; }
function drawTune() { const c = shot.raw; $('size').textContent = `${c.width}×${c.height}`; $('again').textContent = shot.album ? '다른 사진' : '다시 찍기'; $('tune').hidden = !paint; if (!paint) return; drawAdj(shot.pose); lookBar('looks2', shot.pose, c, c.width, c.height, () => { drawTune(); develop(); }); }
function openShot() { $('ref').hidden = true; $('cmp').hidden = !shot.pose; $('cmp').textContent = '레퍼런스와 비교'; if (shot.pose) $('ref').src = url(shot.pose, 'photo'); turnNo++; stop(); show('shot'); drawTune(); }
/* 기본 카메라로 찍은 원본에 필터만 입힌다. 폰이 다룰 수 있는 크기를 넘을 때만 줄인다 */
$('fix').onclick = () => $('own').click();
$('own').onchange = async e => { const f = e.target.files[0]; e.target.value = ''; if (!f) return; busy('사진을 열고 있어요'); const u = URL.createObjectURL(f), im = new Image(); im.src = u;
  try { await im.decode(); const W = im.naturalWidth, H = im.naturalHeight; big ??= painter(lab); const k = Math.min(1, (big?.max || 4096) / Math.max(W, H), Math.sqrt(16777216 / (W * H))), c = el('canvas', { width: Math.floor(W * k), height: Math.floor(H * k) }); c.getContext('2d').drawImage(im, 0, 0, c.width, c.height); await setShot({ raw: c, pose: null, album: true }); }
  catch (err) { console.error(err); await sheet('이 사진은 열 수 없어요', [['확인', 1]]); } finally { URL.revokeObjectURL(u); busy(); } };
$('last').onclick = async () => { if (!shot) return $('own').click(); if (await develop()) openShot(); };
$('cmp').onclick = () => { $('ref').hidden = !$('ref').hidden; $('cmp').textContent = $('ref').hidden ? '레퍼런스와 비교' : '내 사진만 보기'; };
const back = () => { show('cam'); drawCam(); start(); };
$('home').onclick = back; $('again').onclick = () => shot?.album ? $('own').click() : back();
$('save').onclick = async () => { const d = new Date(), f = new File([shot.blob], `pose-${d.getTime()}.jpg`, { type: 'image/jpeg' });
  if (navigator.canShare?.({ files: [f] }) && matchMedia('(pointer:coarse)').matches) { try { await navigator.share({ files: [f] }); } catch (e) { if (e.name !== 'AbortError') throw e; } }
  else el('a', { href: shot.url, download: f.name }).click(); };
document.addEventListener('visibilitychange', () => { if ($('cam').hidden) return; if (document.hidden) { stopCount(); turnNo++; stop(); } else start(); });

/* 시작: 기본 카메라처럼 바로 카메라부터 */
if (S.ratio !== '사진' && !RATIO[S.ratio]) S.ratio = '사진'; poses = await tx('readonly', s => s.getAll()); for (const p of poses) p.ratio ||= await jpgRatio(p.photo).catch(() => null) || .75; sortPoses(); drawLib();
/* 내 사진: 공개 주소에는 잠긴 조각만 있다. 열쇠는 주소의 # 뒤에 있어서 서버로 가지 않고, 한 번 쓰면 이 폰이 기억한다 */
const codeOf = t => String(t || '').toLowerCase().replace(/[^a-z0-9]/g, ''), pretty = c => c.replace(/(.{4})(?=.)/g, '$1-');
let code = codeOf((location.hash.match(/^#k=([\w-]+)/) || [])[1]) || localStorage.getItem('pose-key') || '', pulling = false;
const askCode = bad => new Promise(ok => { const i = el('input', { type: 'text', maxLength: 20, placeholder: 'abcd-efgh-jkmn', autocapitalize: 'none', autocomplete: 'off', spellcheck: false, enterKeyHint: 'done' }), end = v => { $('sheet').hidden = true; ok(v); }, go = () => codeOf(i.value) ? end(codeOf(i.value)) : i.focus();
  i.onkeydown = e => e.key === 'Enter' && go(); $('card').replaceChildren(el('h2', { textContent: bad ? '코드가 맞지 않아요' : '사진 코드를 넣어 주세요' }), el('p', { textContent: '한 번만 넣으면 이 폰이 기억해요.' }), i, el('button', { textContent: '사진 받기', onclick: go }), el('button', { textContent: '나중에', onclick: () => end('') })); $('sheet').onclick = null; $('sheet').hidden = false; });
const hex = h => Uint8Array.from(h.match(/../g), x => parseInt(x, 16));
async function pull(again) { if (pulling || LOCAL || !crypto.subtle) return; pulling = true;
  try { const r = await fetch('p/list.json', { cache: 'no-store' }); if (!r.ok) return; const L = await r.json(), got = new Set(JSON.parse(localStorage.getItem('pose-parts') || '[]')), save = () => localStorage.setItem('pose-parts', JSON.stringify([...got]));
    const todo = L.parts.filter(p => !got.has(p.f)); if (!todo.length) return; if (!got.size && poses.filter(p => p.id.startsWith('ref-')).length >= L.n) { L.parts.forEach(p => got.add(p.f)); return save(); }
    const open = (k, d) => crypto.subtle.decrypt({ name: 'AES-GCM', iv: d.subarray(0, 12) }, k, d.subarray(12)); let key, bad = false;
    while (!key) { if (!code) { if (again) return; code = await askCode(bad); if (!code) return; }
      const k = await crypto.subtle.deriveKey({ name: 'PBKDF2', hash: 'SHA-256', salt: hex(L.salt), iterations: 300000 }, await crypto.subtle.importKey('raw', new TextEncoder().encode(code), 'PBKDF2', false, ['deriveKey']), { name: 'AES-GCM', length: 256 }, false, ['decrypt']);
      try { await open(k, hex(L.check)); key = k; } catch { code = ''; bad = true; localStorage.removeItem('pose-key'); } }
    localStorage.setItem('pose-key', code); let n = L.parts.reduce((s, p) => s + (got.has(p.f) ? p.n : 0), 0); note(`사진을 받고 있어요 ${n}/${L.n}장`, 0);
    for (const p of todo) { const f = await fetch('p/' + p.f, { cache: 'no-store' }); if (!f.ok) throw new Error('part ' + f.status);
      if (!await addZip(new Blob([await open(key, new Uint8Array(await f.arrayBuffer()))]), true)) return; got.add(p.f); save(); n += p.n; note(`사진을 받고 있어요 ${n}/${L.n}장`, 0); }
    note('사진을 다 받았어요. 이제 인터넷 없이도 보여요.', 4000);
  } catch (e) { if ($('note').textContent.startsWith('사진을 받고')) note('사진을 받다가 끊겼어요. 다시 열면 이어서 받아요.', 5000); } finally { pulling = false; } }
document.addEventListener('visibilitychange', () => document.hidden || pull(true)); addEventListener('online', () => pull(true));

/* 아이폰 사파리에서 열면 먼저 홈 화면에 추가하게 안내한다. 사파리와 홈 화면 앱은 사진 보관함이 서로 다르다 */
if (navigator.standalone === false && navigator.maxTouchPoints > 1) for (let t = '공유 메뉴에서 ‘홈 화면에 추가’를 누르고, 홈 화면에 생긴 ‘포즈’로 열어 주세요';;) {
  if (await sheet(t, [...(code ? [['사진 코드 복사하기 ' + pretty(code), 2]] : []), ['여기서 그냥 써 보기', 1]]) !== 2) break; await navigator.clipboard?.writeText(pretty(code)).catch(() => {}); t = '코드를 복사했어요. 이제 공유 메뉴에서 ‘홈 화면에 추가’를 눌러 주세요. 앱이 코드를 물어보면 붙여 넣으면 돼요'; }
openCam(null); pull();
if (LOCAL && localStorage.getItem('pose-ref') !== '5') { /* 앱 안 연습 창은 큰 파일을 한 번에 못 받아서 나눠 읽는다 */
  try { const r = await fetch('레퍼런스.zip', { cache: 'no-store' }); if (r.ok) { const z = new Uint8Array(+r.headers.get('content-length')), rd = r.body.getReader(); let n = 0; for (let c; !(c = await rd.read()).done; n += c.value.length) z.set(c.value, n);
    await addZip({ size: n, slice: (a, b) => new Blob([z.subarray(a, b)]) }); if (poses.some(p => p.id.startsWith('ref-'))) localStorage.setItem('pose-ref', 5); } } catch (e) { console.error(e); } }
if (!LOCAL && 'serviceWorker' in navigator) navigator.serviceWorker.register('sw.js');
window.__ready = true;
