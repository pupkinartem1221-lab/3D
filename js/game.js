import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { MeshoptDecoder } from 'three/addons/libs/meshopt_decoder.module.js';

/* =========================================================
   Робот в квартире — 3D игра по скану реальной квартиры
   ========================================================= */

const VERSION = 2;
const $ = (id) => document.getElementById(id);
const isTouch = matchMedia('(pointer:coarse)').matches || ('ontouchstart' in window && navigator.maxTouchPoints > 0);
if (isTouch) document.body.classList.add('touch');
const isIOS = /iP(hone|od|ad)/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
const isStandalone = matchMedia('(display-mode: fullscreen), (display-mode: standalone)').matches || navigator.standalone;

// ---------- Settings ----------
const CFG = {
  charHeight: 1.2,
  walkSpeed: 1.45,
  runSpeed: 3.1,
  jumpVel: 4.3,
  gravity: 12.5,
  starCount: 12,
  highStarRatio: 0.34,
  ceiling: 2.7,
  baseCeiling: 2.7,
  robotRadius: 0.2,
};
// масштаб квартиры (робот остаётся прежнего размера)
const SCALES = [1, 1.6, 2.2];
let WORLD_SCALE = parseFloat(localStorage.getItem('robot3d_scale'));
if (!SCALES.includes(WORLD_SCALE)) WORLD_SCALE = 1.6;

// ---------- Renderer / scene ----------
const canvas = $('game');
const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, powerPreference: 'high-performance' });
const maxDPR = isTouch ? 1.75 : 2;
renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, maxDPR));
renderer.outputColorSpace = THREE.SRGBColorSpace;
renderer.setClearColor(0x14121a);

const scene = new THREE.Scene();
scene.background = new THREE.Color(0x14121a);
const camera = new THREE.PerspectiveCamera(60, 1, 0.05, 60);

scene.add(new THREE.HemisphereLight(0xfff6e8, 0x8a7560, 2.2));
const sun = new THREE.DirectionalLight(0xffffff, 2.0);
sun.position.set(2, 5, 3);
scene.add(sun);

// ---------- Loading ----------
const loadState = { room: 0, robot: 0, nav: 0 };
const weights = { room: 0.82, robot: 0.16, nav: 0.02 };
function setProgress(key, frac) {
  loadState[key] = frac;
  let p = 0; for (const k in weights) p += weights[k] * loadState[k];
  $('loadBar').style.width = (p * 100).toFixed(1) + '%';
  $('loadText').textContent = Math.round(p * 100) + '%';
}
const gltfLoader = new GLTFLoader();
gltfLoader.setMeshoptDecoder(MeshoptDecoder);
const loadGLTF = (url, key) => new Promise((res, rej) =>
  gltfLoader.load(url, res, (e) => { if (e.total) setProgress(key, e.loaded / e.total); }, rej));

// ---------- Navigation grid ----------
const NAV = { x0: 0, z0: 0, cell: 0.05, w: 0, h: 0, data: null, walk: null, spawn: [0, 0] };
const B_OBST = 1, B_MID = 2, B_ROOM = 4, B_LOW = 8, B_HIGH = 16;
function cellIndex(x, z) {
  const S = WORLD_SCALE;
  const i = Math.floor((x / S - NAV.x0) / NAV.cell), j = Math.floor((z / S - NAV.z0) / NAV.cell);
  if (i < 0 || j < 0 || i >= NAV.w || j >= NAV.h) return -1;
  return j * NAV.w + i;
}
function cellBits(x, z) { const k = cellIndex(x, z); return k < 0 ? 0 : NAV.data[k]; }
function walkable(x, z) { const k = cellIndex(x, z); return k >= 0 && NAV.walk[k] === 1; }

// Пересчёт проходимой зоны под текущий масштаб: отступ от препятствий = радиус робота
function buildWalk() {
  const { w, h, data, cell } = NAV, S = WORLD_SCALE, n = w * h;
  const r = CFG.robotRadius / (S * cell), ri = Math.ceil(r), r2 = r * r;
  const offs = [];
  for (let dy = -ri; dy <= ri; dy++) for (let dx = -ri; dx <= ri; dx++) if (dx * dx + dy * dy <= r2) offs.push([dx, dy]);
  const walk = new Uint8Array(n);
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
    const k = j * w + i; if (!(data[k] & B_ROOM) || (data[k] & B_OBST)) continue;
    let ok = 1;
    for (const [dx, dy] of offs) {
      const x = i + dx, y = j + dy;
      if (x < 0 || y < 0 || x >= w || y >= h) { ok = 0; break; }
      const b = data[y * w + x]; if ((b & B_OBST) || !(b & B_ROOM)) { ok = 0; break; }
    }
    walk[k] = ok;
  }
  // оставить самую большую связную область
  const lab = new Int32Array(n).fill(-1), q = new Int32Array(n); let best = -1, bestSize = 0, id = 0;
  for (let k0 = 0; k0 < n; k0++) {
    if (!walk[k0] || lab[k0] >= 0) continue;
    let qh = 0, qt = 0; q[qt++] = k0; lab[k0] = id;
    while (qh < qt) {
      const k = q[qh++], i = k % w, j = (k / w) | 0;
      if (i > 0 && walk[k - 1] && lab[k - 1] < 0) { lab[k - 1] = id; q[qt++] = k - 1; }
      if (i < w - 1 && walk[k + 1] && lab[k + 1] < 0) { lab[k + 1] = id; q[qt++] = k + 1; }
      if (j > 0 && walk[k - w] && lab[k - w] < 0) { lab[k - w] = id; q[qt++] = k - w; }
      if (j < h - 1 && walk[k + w] && lab[k + w] < 0) { lab[k + w] = id; q[qt++] = k + w; }
    }
    if (qt > bestSize) { bestSize = qt; best = id; }
    id++;
  }
  for (let k = 0; k < n; k++) walk[k] = lab[k] === best ? 1 : 0;
  // точка появления: клетка, дальше всего от препятствий
  const dist = new Int32Array(n).fill(-1); let qh = 0, qt = 0;
  for (let k = 0; k < n; k++) if (!walk[k]) { dist[k] = 0; q[qt++] = k; }
  while (qh < qt) {
    const k = q[qh++], i = k % w, j = (k / w) | 0, d = dist[k] + 1;
    if (i > 0 && dist[k - 1] < 0) { dist[k - 1] = d; q[qt++] = k - 1; }
    if (i < w - 1 && dist[k + 1] < 0) { dist[k + 1] = d; q[qt++] = k + 1; }
    if (j > 0 && dist[k - w] < 0) { dist[k - w] = d; q[qt++] = k - w; }
    if (j < h - 1 && dist[k + w] < 0) { dist[k + w] = d; q[qt++] = k + w; }
  }
  let bk = 0; for (let k = 0; k < n; k++) if (dist[k] > dist[bk]) bk = k;
  NAV.walk = walk;
  NAV.spawn = [(NAV.x0 + ((bk % w) + 0.5) * cell) * S, (NAV.z0 + (((bk / w) | 0) + 0.5) * cell) * S];
  NAV.walkArea = bestSize * cell * cell * S * S;
}

function applyScale(S) {
  WORLD_SCALE = S; localStorage.setItem('robot3d_scale', String(S));
  CFG.ceiling = CFG.baseCeiling * S;
  const f = 1 + (S - 1) * 0.3;
  CFG.walkSpeed = 1.45 * f; CFG.runSpeed = 3.1 * f;
  if (room) room.scale.setScalar(S);
  buildWalk();
  state.topDist = 6.2 * Math.pow(S, 0.8);
  document.querySelectorAll('.seg button').forEach((b) => b.classList.toggle('on', parseFloat(b.dataset.s) === S));
}

// ---------- Game state ----------
const state = {
  started: false, paused: true, finished: false,
  time: 0, timerRunning: false, collected: 0,
  camMode: 'third', // 'third' | 'top'
  yaw: 0, pitch: 0.42, dist: 3.0, curDist: 3.0,
  topPitch: 1.05, topDist: 6.2,
  sound: localStorage.getItem('robot3d_sound') !== '0',
  runToggle: false,
};

let room, robot, mixer, actions = {}, activeAction, upperMeshes = [];
const player = { pos: new THREE.Vector3(), vy: 0, onGround: true, facing: 0, speed: 0, emote: null };
const stars = [];
const particles = [];

// ---------- Audio (synth, no files) ----------
let actx = null, master = null;
function initAudio() {
  if (actx) { if (actx.state === 'suspended') actx.resume(); return; }
  try {
    actx = new (window.AudioContext || window.webkitAudioContext)();
    master = actx.createGain(); master.gain.value = state.sound ? 0.5 : 0; master.connect(actx.destination);
  } catch (e) { actx = null; }
}
function tone(freq, t0, dur, type = 'sine', vol = 0.3, freqEnd = null) {
  if (!actx) return;
  const o = actx.createOscillator(), g = actx.createGain();
  o.type = type; o.frequency.setValueAtTime(freq, actx.currentTime + t0);
  if (freqEnd) o.frequency.exponentialRampToValueAtTime(freqEnd, actx.currentTime + t0 + dur);
  g.gain.setValueAtTime(0.0001, actx.currentTime + t0);
  g.gain.exponentialRampToValueAtTime(vol, actx.currentTime + t0 + 0.01);
  g.gain.exponentialRampToValueAtTime(0.0001, actx.currentTime + t0 + dur);
  o.connect(g); g.connect(master); o.start(actx.currentTime + t0); o.stop(actx.currentTime + t0 + dur + 0.05);
}
const sfx = {
  collect(n) { const b = 660 * Math.pow(2, (n % 6) / 12); tone(b, 0, 0.12, 'triangle', 0.35); tone(b * 1.5, 0.07, 0.22, 'triangle', 0.3); tone(b * 3, 0.07, 0.15, 'sine', 0.08); },
  jump() { tone(260, 0, 0.18, 'square', 0.06, 520); },
  land() { tone(120, 0, 0.08, 'sine', 0.15, 70); },
  win() { [523, 659, 784, 1047, 784, 1047].forEach((f, i) => tone(f, i * 0.12, 0.3, 'triangle', 0.3)); },
  click() { tone(900, 0, 0.05, 'sine', 0.1); },
};
function setSound(on) {
  state.sound = on; localStorage.setItem('robot3d_sound', on ? '1' : '0');
  if (master) master.gain.value = on ? 0.5 : 0;
  $('sndWave').classList.toggle('hidden', !on); $('sndOff').classList.toggle('hidden', on);
}

// ---------- Helpers: textures ----------
function radialTexture(inner, outer, size = 128) {
  const c = document.createElement('canvas'); c.width = c.height = size;
  const g = c.getContext('2d'), gr = g.createRadialGradient(size / 2, size / 2, 0, size / 2, size / 2, size / 2);
  gr.addColorStop(0, inner); gr.addColorStop(1, outer);
  g.fillStyle = gr; g.fillRect(0, 0, size, size);
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; return t;
}
const glowTex = radialTexture('rgba(255,220,120,1)', 'rgba(255,170,30,0)');
const shadowTex = radialTexture('rgba(0,0,0,0.55)', 'rgba(0,0,0,0)');
const ringTex = (() => {
  const s = 128, c = document.createElement('canvas'); c.width = c.height = s; const g = c.getContext('2d');
  const gr = g.createRadialGradient(s / 2, s / 2, s * 0.28, s / 2, s / 2, s / 2);
  gr.addColorStop(0, 'rgba(255,200,60,0)'); gr.addColorStop(0.6, 'rgba(255,200,60,0.7)'); gr.addColorStop(1, 'rgba(255,200,60,0)');
  g.fillStyle = gr; g.fillRect(0, 0, s, s); const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; return t;
})();

// ---------- Player shadow ----------
const blob = new THREE.Mesh(new THREE.PlaneGeometry(0.75, 0.75),
  new THREE.MeshBasicMaterial({ map: shadowTex, transparent: true, depthWrite: false }));
blob.rotation.x = -Math.PI / 2; blob.renderOrder = 2;
scene.add(blob);

// ---------- Stars ----------
const starGeo = (() => {
  const sh = new THREE.Shape(), R = 0.13, r = 0.055;
  for (let i = 0; i < 10; i++) {
    const a = (i / 10) * Math.PI * 2 + Math.PI / 2, rad = i % 2 ? r : R;
    const x = Math.cos(a) * rad, y = Math.sin(a) * rad; i ? sh.lineTo(x, y) : sh.moveTo(x, y);
  }
  const g = new THREE.ExtrudeGeometry(sh, { depth: 0.035, bevelEnabled: true, bevelThickness: 0.015, bevelSize: 0.012, bevelSegments: 2 });
  g.center(); return g;
})();
const starMat = new THREE.MeshStandardMaterial({ color: 0xffc83d, emissive: 0xff9a00, emissiveIntensity: 0.55, metalness: 0.4, roughness: 0.3 });
const ringGeo = new THREE.PlaneGeometry(0.5, 0.5);

function clearStars() {
  for (const s of stars) { scene.remove(s.group); scene.remove(s.ring); }
  stars.length = 0;
}
function spawnStars() {
  clearStars();
  // candidate cells: walkable with margin
  const cand = [];
  for (let j = 0; j < NAV.h; j += 2) for (let i = 0; i < NAV.w; i += 2) {
    if (!NAV.walk[j * NAV.w + i]) continue;
    const x = (NAV.x0 + (i + 0.5) * NAV.cell) * WORLD_SCALE, z = (NAV.z0 + (j + 0.5) * NAV.cell) * WORLD_SCALE;
    // require neighbors walkable (not hugging edge)
    if (!walkable(x + 0.15, z) || !walkable(x - 0.15, z) || !walkable(x, z + 0.15) || !walkable(x, z - 0.15)) continue;
    cand.push([x, z]);
  }
  const picked = [], sp = player.pos;
  let tries = 0, minD = 1.05 * WORLD_SCALE;
  while (picked.length < CFG.starCount && tries < 6000) {
    tries++; if (tries % 1500 === 0) minD *= 0.85;
    const c = cand[(Math.random() * cand.length) | 0];
    if (Math.hypot(c[0] - sp.x, c[1] - sp.z) < 1.0) continue;
    if (picked.some((p) => Math.hypot(p[0] - c[0], p[1] - c[1]) < minD)) continue;
    picked.push(c);
  }
  const nHigh = Math.round(picked.length * CFG.highStarRatio);
  picked.forEach((p, idx) => {
    const high = idx < nHigh;
    const group = new THREE.Group();
    const mesh = new THREE.Mesh(starGeo, starMat);
    const glow = new THREE.Sprite(new THREE.SpriteMaterial({ map: glowTex, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, opacity: 0.8 }));
    glow.scale.setScalar(0.6);
    group.add(glow, mesh);
    const baseY = high ? 1.72 : 0.6;
    group.position.set(p[0], baseY, p[1]);
    scene.add(group);
    const ring = new THREE.Mesh(ringGeo, new THREE.MeshBasicMaterial({ map: ringTex, transparent: true, depthWrite: false, opacity: high ? 0.9 : 0.55 }));
    ring.rotation.x = -Math.PI / 2; ring.position.set(p[0], 0.015, p[1]); ring.renderOrder = 1;
    scene.add(ring);
    stars.push({ group, mesh, glow, ring, baseY, high, alive: true, phase: Math.random() * 6.28 });
  });
  state.collected = 0; updateHUD();
}

function burst(pos) {
  for (let i = 0; i < 18; i++) {
    const s = new THREE.Sprite(new THREE.SpriteMaterial({ map: glowTex, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending }));
    s.position.copy(pos); s.scale.setScalar(0.18);
    const a = Math.random() * Math.PI * 2, u = Math.random() * 2 - 1, sp = 1.6 + Math.random() * 1.8;
    const v = new THREE.Vector3(Math.cos(a) * Math.sqrt(1 - u * u), u, Math.sin(a) * Math.sqrt(1 - u * u)).multiplyScalar(sp);
    scene.add(s); particles.push({ s, v, life: 0.65 });
  }
}

// ---------- Animation ----------
function fadeTo(name, dur = 0.22, once = false) {
  const next = actions[name]; if (!next || next === activeAction) return;
  next.reset();
  if (once) { next.setLoop(THREE.LoopOnce, 1); next.clampWhenFinished = true; }
  next.setEffectiveTimeScale(1).setEffectiveWeight(1).fadeIn(dur).play();
  if (activeAction) activeAction.fadeOut(dur);
  activeAction = next;
}

// ---------- Input ----------
const keys = new Set();
const input = { x: 0, y: 0, mag: 0 };
const joy = { id: null, cx: 0, cy: 0, x: 0, y: 0, R: 56 };
const look = new Map(); // pointerId -> {x,y}
let pinchDist = 0;

addEventListener('keydown', (e) => {
  if (e.repeat && !['KeyW', 'KeyA', 'KeyS', 'KeyD'].includes(e.code)) { /* allow */ }
  keys.add(e.code);
  if (!state.started) return;
  if (e.code === 'Space') { e.preventDefault(); doJump(); }
  if (e.code === 'KeyC') toggleCam();
  if (e.code === 'KeyF') toggleFullscreen();
  if (e.code === 'KeyM') setSound(!state.sound);
  if (e.code === 'Digit1') doEmote('Dance');
  if (e.code === 'Digit2') doEmote('Wave');
  if (e.code === 'Digit3') doEmote('ThumbsUp');
  if (e.code === 'Escape' && !state.paused) pause();
});
addEventListener('keyup', (e) => keys.delete(e.code));
addEventListener('blur', () => { keys.clear(); resetJoy(); look.clear(); });

const joyEl = $('joy'), knobEl = $('knob');
function placeJoyIdle() {
  joyEl.style.left = `calc(${90}px + env(safe-area-inset-left,0px))`;
  joyEl.style.top = `calc(100% - 110px - env(safe-area-inset-bottom,0px))`;
  knobEl.style.transform = 'translate(0,0)';
  joyEl.className = 'idle';
}
function resetJoy() { joy.id = null; joy.x = joy.y = 0; placeJoyIdle(); }
placeJoyIdle();

canvas.addEventListener('pointerdown', (e) => {
  if (!state.started || state.paused) return;
  canvas.setPointerCapture?.(e.pointerId);
  initAudio();
  if (e.pointerType === 'touch' && joy.id === null && e.clientX < innerWidth * 0.45) {
    joy.id = e.pointerId; joy.cx = e.clientX; joy.cy = e.clientY; joy.x = joy.y = 0;
    joyEl.style.left = e.clientX + 'px'; joyEl.style.top = e.clientY + 'px'; joyEl.className = 'on';
    $('joyHint').style.opacity = 0;
  } else {
    look.set(e.pointerId, { x: e.clientX, y: e.clientY });
    if (look.size === 2) { const [a, b] = [...look.values()]; pinchDist = Math.hypot(a.x - b.x, a.y - b.y); }
  }
});
canvas.addEventListener('pointermove', (e) => {
  if (e.pointerId === joy.id) {
    let dx = e.clientX - joy.cx, dy = e.clientY - joy.cy; const d = Math.hypot(dx, dy);
    if (d > joy.R) { // drag the base along (floating joystick)
      const k = (d - joy.R) / d; joy.cx += dx * k; joy.cy += dy * k; dx = e.clientX - joy.cx; dy = e.clientY - joy.cy;
      joyEl.style.left = joy.cx + 'px'; joyEl.style.top = joy.cy + 'px';
    }
    joy.x = dx / joy.R; joy.y = dy / joy.R;
    knobEl.style.transform = `translate(${dx}px,${dy}px)`;
    return;
  }
  const p = look.get(e.pointerId); if (!p) return;
  if (look.size >= 2) {
    p.x = e.clientX; p.y = e.clientY;
    const [a, b] = [...look.values()]; const nd = Math.hypot(a.x - b.x, a.y - b.y);
    if (pinchDist > 0) zoom(pinchDist / nd);
    pinchDist = nd; return;
  }
  const dx = e.clientX - p.x, dy = e.clientY - p.y; p.x = e.clientX; p.y = e.clientY;
  const sens = e.pointerType === 'touch' ? 0.0075 : 0.005;
  state.yaw -= dx * sens;
  if (state.camMode === 'third') state.pitch = THREE.MathUtils.clamp(state.pitch + dy * sens, -0.25, 1.25);
  else state.topPitch = THREE.MathUtils.clamp(state.topPitch + dy * sens, 0.7, 1.45);
});
const endPointer = (e) => {
  if (e.pointerId === joy.id) { resetJoy(); return; }
  look.delete(e.pointerId); pinchDist = 0;
};
canvas.addEventListener('pointerup', endPointer);
canvas.addEventListener('pointercancel', endPointer);
canvas.addEventListener('lostpointercapture', endPointer);
canvas.addEventListener('wheel', (e) => { e.preventDefault(); zoom(Math.exp(e.deltaY * 0.0012)); }, { passive: false });
canvas.addEventListener('contextmenu', (e) => e.preventDefault());
document.addEventListener('gesturestart', (e) => e.preventDefault());
document.addEventListener('dblclick', (e) => e.preventDefault());

function zoom(f) {
  if (state.camMode === 'third') state.dist = THREE.MathUtils.clamp(state.dist * f, 1.2, 4.5 * Math.max(1, WORLD_SCALE * 0.8));
  else state.topDist = THREE.MathUtils.clamp(state.topDist * f, 3, 10 * WORLD_SCALE);
}

// touch buttons
function bindBtn(id, fn, hold) {
  const el = $(id);
  el.addEventListener('pointerdown', (e) => { e.preventDefault(); e.stopPropagation(); initAudio(); el.classList.add('press'); fn(true); });
  const up = (e) => { el.classList.remove('press'); if (hold) fn(false); };
  el.addEventListener('pointerup', up); el.addEventListener('pointercancel', up); el.addEventListener('pointerleave', up);
}
bindBtn('bJump', () => doJump());
bindBtn('bRun', () => { state.runToggle = !state.runToggle; $('bRun').classList.toggle('active', state.runToggle); });
bindBtn('bDance', () => doEmote('Dance'));
bindBtn('bWave', () => doEmote('Wave'));

$('btnCam').addEventListener('click', () => { sfx.click(); toggleCam(); });
$('btnSound').addEventListener('click', () => { initAudio(); setSound(!state.sound); sfx.click(); });
$('btnFull').addEventListener('click', () => toggleFullscreen());
$('btnMenu').addEventListener('click', () => pause());

// ---------- Fullscreen ----------
const fsEl = document.documentElement;
const fsSupported = !!(fsEl.requestFullscreen || fsEl.webkitRequestFullscreen);
const isFS = () => !!(document.fullscreenElement || document.webkitFullscreenElement);
async function enterFullscreen() {
  try {
    if (fsEl.requestFullscreen) await fsEl.requestFullscreen({ navigationUI: 'hide' });
    else if (fsEl.webkitRequestFullscreen) fsEl.webkitRequestFullscreen();
    try { await screen.orientation?.lock?.('landscape'); } catch (e) { /* not supported */ }
  } catch (e) { /* denied */ }
}
function exitFullscreen() {
  if (document.exitFullscreen) document.exitFullscreen().catch(() => {});
  else if (document.webkitExitFullscreen) document.webkitExitFullscreen();
}
function toggleFullscreen() {
  if (!fsSupported) {
    toast(isIOS ? 'На iPhone: нажми «Поделиться» → «На экран Домой», и игра будет открываться на весь экран' : 'Полноэкранный режим недоступен в этом браузере', 4500);
    return;
  }
  isFS() ? exitFullscreen() : enterFullscreen();
}
function onFSChange() {
  const fs = isFS();
  $('fsIn').classList.toggle('hidden', fs); $('fsOut').classList.toggle('hidden', !fs);
  setTimeout(resize, 120);
}
document.addEventListener('fullscreenchange', onFSChange);
document.addEventListener('webkitfullscreenchange', onFSChange);

let toastT = 0;
function toast(msg, ms = 2200) {
  const t = $('toast'); t.textContent = msg; t.classList.add('show');
  clearTimeout(toastT); toastT = setTimeout(() => t.classList.remove('show'), ms);
}

// ---------- Wake lock ----------
let wakeLock = null;
async function keepAwake() { try { wakeLock = await navigator.wakeLock?.request('screen'); } catch (e) { } }
document.addEventListener('visibilitychange', () => {
  if (document.visibilityState === 'visible' && state.started && !state.paused) keepAwake();
  if (document.visibilityState === 'hidden' && state.started && !state.paused && !state.finished) pause();
});

// ---------- Actions ----------
function doJump() {
  if (!state.started || state.paused || !player.onGround) return;
  player.vy = CFG.jumpVel; player.onGround = false; player.emote = null;
  fadeTo('Jump', 0.1, true); sfx.jump();
  startTimer();
}
function doEmote(name) {
  if (!state.started || state.paused || !player.onGround) return;
  player.emote = name;
  fadeTo(name, 0.25, name !== 'Dance');
}
function toggleCam() {
  state.camMode = state.camMode === 'third' ? 'top' : 'third';
  for (const m of upperMeshes) m.visible = state.camMode === 'third';
  toast(state.camMode === 'third' ? 'Камера: от третьего лица' : 'Камера: вид сверху', 1400);
}
function startTimer() { if (!state.timerRunning && !state.finished) state.timerRunning = true; }

// ---------- HUD / menu ----------
const fmt = (t) => { const m = Math.floor(t / 60), s = Math.floor(t % 60); return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`; };
function updateHUD() { $('starCount').textContent = `${state.collected}/${stars.length || CFG.starCount}`; }
const bestKey = () => 'robot3d_best_' + WORLD_SCALE;
function bestTime() { const v = parseFloat(localStorage.getItem(bestKey())); return isFinite(v) && v > 0 ? v : null; }
const START_TEXT = $('menuText').innerHTML;
function showMenu(mode) {
  $('menu').classList.remove('hidden'); $('hud').classList.add('hidden'); $('touch').classList.add('hidden');
  $('ctrlTouch').classList.toggle('hidden', !isTouch); $('ctrlDesk').classList.toggle('hidden', isTouch);
  const b = bestTime(); $('bestText').textContent = b ? `🏆 Рекорд: ${fmt(b)}` : '';
  $('btnRestart').classList.toggle('hidden', mode !== 'pause');
  $('iosTip').textContent = (isIOS && !isStandalone && !fsSupported)
    ? 'Совет: чтобы играть на весь экран на iPhone, нажми «Поделиться» → «На экран Домой».' : '';
  if (mode === 'start') { $('menuTitle').textContent = 'Робот в квартире'; $('playLabel').textContent = 'Играть'; $('menuText').innerHTML = START_TEXT; }
  if (mode === 'pause') { $('menuTitle').textContent = 'Пауза'; $('playLabel').textContent = 'Продолжить'; $('menuText').innerHTML = `Собрано звёзд: <b style="color:var(--gold)">${state.collected}/${stars.length}</b> · Время: ${fmt(state.time)}`; }
  if (mode === 'win') {
    $('menuTitle').textContent = '🎉 Победа!';
    $('playLabel').textContent = 'Играть ещё';
    const nb = bestTime();
    $('menuText').innerHTML = `Все звёзды собраны за <b style="color:var(--gold)">${fmt(state.time)}</b>${state.newRecord ? '<br>🏆 Новый рекорд!' : ''}`;
    $('bestText').textContent = nb ? `🏆 Рекорд: ${fmt(nb)}` : '';
  }
  state.menuMode = mode;
}
function hideMenu() {
  $('menu').classList.add('hidden'); $('hud').classList.remove('hidden');
  if (isTouch) $('touch').classList.remove('hidden');
}
function pause() {
  if (!state.started || state.finished) return;
  state.paused = true; keys.clear(); resetJoy(); look.clear(); showMenu('pause');
}
function resetGame() {
  player.pos.set(NAV.spawn[0], 0, NAV.spawn[1]); player.vy = 0; player.onGround = true; player.emote = null;
  state.time = 0; state.timerRunning = false; state.finished = false; state.newRecord = false;
  spawnStars(); fadeTo('Idle', 0.2);
  $('timer').textContent = '00:00';
}
$('btnPlay').addEventListener('click', () => {
  initAudio(); sfx.click();
  if (isTouch && fsSupported && !isFS()) enterFullscreen();
  if (state.menuMode === 'win') resetGame();
  state.started = true; state.paused = false; hideMenu(); keepAwake(); canvas.focus();
  clock.getDelta();
});
$('btnRestart').addEventListener('click', () => {
  sfx.click(); resetGame(); state.paused = false; hideMenu(); clock.getDelta();
});

function win() {
  state.finished = true; state.timerRunning = false;
  const b = bestTime();
  if (state.time > 0.5 && (!b || state.time < b)) { localStorage.setItem(bestKey(), String(state.time)); state.newRecord = true; }
  sfx.win(); navigator.vibrate?.([30, 60, 30, 60, 80]);
  player.emote = 'Dance'; fadeTo('Dance', 0.3);
  setTimeout(() => { state.paused = true; showMenu('win'); }, 2600);
}

// ---------- Resize ----------
function resize() {
  const w = innerWidth, h = innerHeight;
  renderer.setSize(w, h, false);
  camera.aspect = w / h;
  camera.fov = w < h ? 72 : 60;
  camera.updateProjectionMatrix();
}
addEventListener('resize', resize);
addEventListener('orientationchange', () => setTimeout(resize, 200));
resize();

// ---------- Update loop ----------
const clock = new THREE.Clock();
const tmpV = new THREE.Vector3(), camTarget = new THREE.Vector3(), camGoal = new THREE.Vector3();
let robotMats = [], robotFade = 1;

function updateInput() {
  let x = 0, y = 0;
  if (keys.has('KeyW') || keys.has('ArrowUp')) y += 1;
  if (keys.has('KeyS') || keys.has('ArrowDown')) y -= 1;
  if (keys.has('KeyA') || keys.has('ArrowLeft')) x -= 1;
  if (keys.has('KeyD') || keys.has('ArrowRight')) x += 1;
  let mag = Math.hypot(x, y);
  if (mag > 0) { x /= mag; y /= mag; mag = (keys.has('ShiftLeft') || keys.has('ShiftRight')) ? 1 : 0.62; }
  if (joy.id !== null) {
    const jm = Math.min(1, Math.hypot(joy.x, joy.y));
    if (jm > 0.12) { const a = Math.atan2(-joy.y, joy.x); x = Math.cos(a); y = Math.sin(a); mag = jm; }
  }
  if (state.runToggle && mag > 0) mag = 1;
  input.x = x; input.y = y; input.mag = mag;
}

function tryMove(dx, dz) {
  const p = player.pos;
  const steps = Math.max(1, Math.ceil(Math.hypot(dx, dz) / 0.025));
  const sx = dx / steps, sz = dz / steps;
  let moved = false;
  for (let i = 0; i < steps; i++) {
    if (walkable(p.x + sx, p.z + sz)) { p.x += sx; p.z += sz; moved = true; }
    else if (walkable(p.x + sx, p.z)) { p.x += sx; moved = true; }
    else if (walkable(p.x, p.z + sz)) { p.z += sz; moved = true; }
    else break;
  }
  return moved;
}

function updatePlayer(dt) {
  updateInput();
  const moving = input.mag > 0.01;
  const running = input.mag > 0.78;
  let targetSpeed = 0;
  if (moving) {
    targetSpeed = running ? CFG.runSpeed : CFG.walkSpeed * THREE.MathUtils.clamp(input.mag / 0.62, 0.45, 1);
    if (player.emote) { player.emote = null; }
    startTimer();
  }
  player.speed = THREE.MathUtils.damp(player.speed, targetSpeed, 12, dt);

  if (moving) {
    const fx = -Math.sin(state.yaw), fz = -Math.cos(state.yaw), rx = Math.cos(state.yaw), rz = -Math.sin(state.yaw);
    const dx = fx * input.y + rx * input.x, dz = fz * input.y + rz * input.x;
    const targetFacing = Math.atan2(dx, dz);
    let diff = targetFacing - player.facing; diff = Math.atan2(Math.sin(diff), Math.cos(diff));
    player.facing += diff * Math.min(1, dt * 14);
    const len = Math.hypot(dx, dz) || 1;
    tryMove((dx / len) * player.speed * dt, (dz / len) * player.speed * dt);
  } else if (player.speed > 0.05) {
    tryMove(Math.sin(player.facing) * player.speed * dt, Math.cos(player.facing) * player.speed * dt);
  }

  // vertical
  if (!player.onGround) {
    player.vy -= CFG.gravity * dt; player.pos.y += player.vy * dt;
    if (player.pos.y + CFG.charHeight > CFG.ceiling) { player.pos.y = CFG.ceiling - CFG.charHeight; player.vy = Math.min(player.vy, 0); }
    if (player.pos.y <= 0) { player.pos.y = 0; player.vy = 0; player.onGround = true; sfx.land(); }
  }

  // animation state
  if (player.onGround && !player.emote) {
    if (activeAction === actions.Jump && actions.Jump.time < actions.Jump.getClip().duration * 0.55 && player.speed < 0.3) { /* let landing finish */ }
    else if (player.speed > CFG.walkSpeed * 1.15) fadeTo('Running', 0.2);
    else if (player.speed > 0.15) fadeTo('Walking', 0.2);
    else fadeTo('Idle', 0.3);
    if (activeAction === actions.Walking) actions.Walking.setEffectiveTimeScale(THREE.MathUtils.clamp(player.speed / CFG.walkSpeed, 0.6, 1.3));
  } else if (player.emote && activeAction && activeAction.loop === THREE.LoopOnce && !activeAction.isRunning()) {
    player.emote = null;
  }

  robot.position.copy(player.pos);
  robot.rotation.y = player.facing;
  const h = player.pos.y;
  blob.position.set(player.pos.x, 0.012, player.pos.z);
  blob.scale.setScalar(THREE.MathUtils.clamp(1 - h * 0.6, 0.45, 1));
  blob.material.opacity = THREE.MathUtils.clamp(1 - h * 0.8, 0.35, 1);
}

function updateStars(dt, t) {
  const cx = player.pos.x, cz = player.pos.z, cy = player.pos.y;
  for (const s of stars) {
    if (!s.alive) {
      s.group.scale.multiplyScalar(Math.max(0, 1 - dt * 9));
      s.group.position.y += dt * 1.5;
      if (s.group.scale.x < 0.02) { s.group.visible = false; }
      continue;
    }
    s.mesh.rotation.y += dt * 2.2;
    s.group.position.y = s.baseY + Math.sin(t * 2.4 + s.phase) * 0.05;
    s.glow.material.opacity = 0.65 + Math.sin(t * 4 + s.phase) * 0.2;
    s.ring.scale.setScalar(1 + Math.sin(t * 3 + s.phase) * 0.08);
    if (state.paused || state.finished) continue;
    const d = Math.hypot(s.group.position.x - cx, s.group.position.z - cz);
    const sy = s.group.position.y;
    if (d < 0.42 && sy > cy + 0.05 && sy < cy + CFG.charHeight + 0.12) {
      s.alive = false; state.collected++; startTimer();
      s.ring.visible = false;
      burst(s.group.position); sfx.collect(state.collected); navigator.vibrate?.(25);
      updateHUD();
      const pill = $('starPill'); pill.classList.remove('bump'); void pill.offsetWidth; pill.classList.add('bump');
      if (state.collected === 1 && stars.some((x) => x.high)) toast('Высокие звёзды достань прыжком!', 2200);
      if (state.collected >= stars.length) win();
    }
  }
  for (let i = particles.length - 1; i >= 0; i--) {
    const p = particles[i]; p.life -= dt;
    if (p.life <= 0) { scene.remove(p.s); p.s.material.dispose(); particles.splice(i, 1); continue; }
    p.v.y -= 3 * dt; p.v.multiplyScalar(1 - dt * 2.5);
    p.s.position.addScaledVector(p.v, dt); p.s.material.opacity = p.life / 0.65;
  }
}

function camRayClear(from, to) {
  // march from target to camera through the nav grid, using height bands
  const dx = to.x - from.x, dy = to.y - from.y, dz = to.z - from.z, L = Math.hypot(dx, dy, dz);
  const step = 0.04;
  for (let s = 0.25; s <= L; s += step) {
    const k = s / L, x = from.x + dx * k, y = from.y + dy * k, z = from.z + dz * k;
    const b = cellBits(x, z);
    let hit = !(b & B_ROOM) || y > CFG.ceiling - 0.12 || y < 0.12;
    if (!hit) {
      const ys = y / WORLD_SCALE;
      if (ys < 0.9) hit = (b & B_LOW) !== 0 && !walkable(x, z);
      else if (ys < 1.6) hit = (b & B_MID) !== 0;
      else hit = (b & B_HIGH) !== 0;
    }
    if (hit) return Math.max(0.35, s - 0.18);
  }
  return L;
}

function updateCamera(dt) {
  camTarget.set(player.pos.x, player.pos.y * 0.6 + (state.camMode === 'third' ? 1.05 : 0.6), player.pos.z);
  if (state.camMode === 'third') {
    const cp = Math.cos(state.pitch), sp = Math.sin(state.pitch);
    camGoal.set(camTarget.x + Math.sin(state.yaw) * cp * state.dist, camTarget.y + sp * state.dist, camTarget.z + Math.cos(state.yaw) * cp * state.dist);
    const allowed = camRayClear(camTarget, camGoal);
    if (allowed < state.curDist) state.curDist = allowed; else state.curDist = THREE.MathUtils.damp(state.curDist, allowed, 4, dt);
    const d = Math.min(state.curDist, state.dist);
    camera.position.set(camTarget.x + Math.sin(state.yaw) * cp * d, camTarget.y + sp * d, camTarget.z + Math.cos(state.yaw) * cp * d);
    if (camera.position.y > CFG.ceiling - 0.1) camera.position.y = CFG.ceiling - 0.1;
    if (camera.position.y < 0.15) camera.position.y = 0.15;
    // fade robot when camera is very close
    const fade = THREE.MathUtils.clamp((d - 0.45) / 0.5, 0.15, 1);
    if (Math.abs(fade - robotFade) > 0.01) {
      robotFade = fade;
      for (const m of robotMats) { m.transparent = fade < 0.99; m.opacity = fade; m.depthWrite = fade > 0.99; }
    }
  } else {
    if (robotFade < 1) { robotFade = 1; for (const m of robotMats) { m.transparent = false; m.opacity = 1; m.depthWrite = true; } }
    const cp = Math.cos(state.topPitch), sp = Math.sin(state.topPitch);
    camGoal.set(camTarget.x + Math.sin(state.yaw) * cp * state.topDist, camTarget.y + sp * state.topDist, camTarget.z + Math.cos(state.yaw) * cp * state.topDist);
    camera.position.lerp(camGoal, 1 - Math.exp(-dt * 10));
  }
  camera.lookAt(camTarget);
}

function loop() {
  const dt = Math.min(clock.getDelta(), 0.05);
  const t = clock.elapsedTime;
  if (robot) {
    if (state.started && !state.paused) {
      updatePlayer(dt);
      if (state.timerRunning) { state.time += dt; $('timer').textContent = fmt(state.time); }
    } else if (!state.started) {
      state.yaw += dt * 0.12; // idle orbit on menu
    }
    updateStars(dt, t);
    mixer.update(state.paused && state.started && !state.finished ? 0 : dt);
    updateCamera(dt);
  }
  renderer.render(scene, camera);
}

// ---------- Размер квартиры ----------
document.querySelectorAll('.seg button').forEach((b) => b.addEventListener('click', () => {
  const S = parseFloat(b.dataset.s); if (S === WORLD_SCALE || !room) return;
  sfx.click(); applyScale(S);
  player.facing = Math.atan2(-NAV.spawn[0], -NAV.spawn[1]); state.yaw = player.facing + Math.PI;
  resetGame(); state.curDist = state.dist;
  if (state.menuMode === 'win' || state.menuMode === 'pause') showMenu('start');
  else { const bt = bestTime(); $('bestText').textContent = bt ? `🏆 Рекорд: ${fmt(bt)}` : ''; }
}));

// ---------- Boot ----------
async function boot() {
  try {
    const navP = fetch(`assets/nav.json?v=${VERSION}`).then((r) => r.json()).then((j) => { setProgress('nav', 1); return j; });
    const [roomG, robotG, nav] = await Promise.all([
      loadGLTF(`assets/room.glb?v=${VERSION}`, 'room'),
      loadGLTF(`assets/robot.glb?v=${VERSION}`, 'robot'),
      navP,
    ]);
    // nav grid
    Object.assign(NAV, nav);
    const bin = atob(nav.data); NAV.data = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) NAV.data[i] = bin.charCodeAt(i);
    buildWalk();

    // room
    room = roomG.scene;
    const aniso = renderer.capabilities.getMaxAnisotropy();
    room.traverse((o) => {
      if (o.isMesh) {
        o.frustumCulled = true;
        const m = o.material; if (m.map) { m.map.anisotropy = Math.min(8, aniso); m.map.needsUpdate = true; }
        if (/upper/i.test(o.name) || /upper/i.test(o.parent?.name || '')) upperMeshes.push(o);
      }
    });
    scene.add(room);
    applyScale(WORLD_SCALE);

    // robot
    robot = robotG.scene;
    const box = new THREE.Box3().setFromObject(robot);
    const s = CFG.charHeight / (box.max.y - box.min.y);
    robot.scale.setScalar(s);
    robot.traverse((o) => {
      if (o.isMesh) {
        o.frustumCulled = false;
        const mats = Array.isArray(o.material) ? o.material : [o.material];
        mats.forEach((m) => { if (!robotMats.includes(m)) robotMats.push(m); });
      }
    });
    scene.add(robot);
    mixer = new THREE.AnimationMixer(robot);
    for (const clip of robotG.animations) actions[clip.name] = mixer.clipAction(clip);
    mixer.addEventListener('finished', (e) => {
      if (e.action === actions.Jump && player.onGround) { activeAction = null; fadeTo(player.speed > 0.15 ? 'Walking' : 'Idle', 0.15); }
    });

    // initial view: face the room's open area
    player.pos.set(NAV.spawn[0], 0, NAV.spawn[1]);
    player.facing = Math.atan2(-NAV.spawn[0], -NAV.spawn[1]);
    state.yaw = player.facing + Math.PI;
    resetGame();
    setSound(state.sound);

    $('loader').classList.add('hidden');
    showMenu('start');
    renderer.setAnimationLoop(loop);
  } catch (err) {
    console.error(err);
    $('loadText').textContent = 'Ошибка загрузки: ' + (err?.message || err) + '. Обнови страницу.';
  }
}
boot();

// expose for debugging/tests
window.__game = { state, player, NAV, camera, stars, toggleCam, doJump, doEmote, walkable, applyScale, CFG, get scale() { return WORLD_SCALE; } };
