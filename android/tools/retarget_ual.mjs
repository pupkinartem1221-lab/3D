// Перенос (ретаргетинг) анимаций Quaternius Universal Animation Library (CC0, T-поза)
// на скелет персонажа MakeHuman (A-поза, те же имена костей UE).
// node retarget_ual.mjs <character.glb> <UAL1.glb> <out.glb>
//
// Для каждой кости: G_tgt(t) = [G_src(t) · G_src_rest⁻¹] · A · G_tgt_rest,
// где A — поворот, совмещающий направление кости в покое у цели с направлением у источника.
// Смещение таза масштабируется по высоте таза. Затем глобальные повороты переводятся в локальные.
import fs from 'node:fs';
import { NodeIO } from '@gltf-transform/core';
import { ALL_EXTENSIONS } from '@gltf-transform/extensions';
import { prune, dequantize } from '@gltf-transform/functions';
import * as THREE from 'three';

const [, , TGT, SRC, OUT] = process.argv;
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS);
const tdoc = await io.read(TGT);
const sdoc = await io.read(SRC);
const FPS = 30;

// clip источника -> [имя у нас, зациклен?]
const CLIPS = {
  Idle_Loop: ['idle', true],
  Idle_Talking_Loop: ['idle_talk', true],
  Walk_Formal_Loop: ['walk', true],
  Walk_Loop: ['walk_casual', true],
  Jog_Fwd_Loop: ['run', true],
  Sprint_Loop: ['sprint', true],
  Jump_Start: ['jump_start', false],
  Jump_Loop: ['fall', true],
  Jump_Land: ['land', false],
  Interact: ['interact', false],
  Dance_Loop: ['dance', true],
  Crouch_Idle_Loop: ['crouch_idle', true],
  Crouch_Fwd_Loop: ['crouch_walk', true],
};

const key = (n) => n.toLowerCase();
const V = (a) => new THREE.Vector3(...a);
const Q = (a) => new THREE.Quaternion(...a);

function skeletonInfo(doc) {
  const skin = doc.getRoot().listSkins()[0];
  const joints = skin.listJoints();
  const byName = new Map(joints.map((j) => [key(j.getName()), j]));
  // статичная цепочка предков над корневой костью
  const rootJ = joints.find((j) => !joints.includes(j.getParentNode()));
  let above = new THREE.Matrix4();
  for (let p = rootJ.getParentNode(); p; p = p.getParentNode()) {
    const m = new THREE.Matrix4().compose(V(p.getTranslation()), Q(p.getRotation()), V(p.getScale()));
    above = m.multiply(above);
  }
  return { joints, byName, rootJ, above };
}

// FK: local TRS (Map joint -> {t,r,s}) -> глобальные матрицы
function fk(info, local) {
  const G = new Map();
  const visit = (j, parentM) => {
    const l = local.get(j);
    const m = new THREE.Matrix4().compose(l.t, l.r, l.s);
    const g = parentM.clone().multiply(m);
    G.set(j, g);
    for (const c of j.listChildren()) if (info.joints.includes(c)) visit(c, g);
  };
  visit(info.rootJ, info.above);
  return G;
}
const restLocal = (info) => new Map(info.joints.map((j) => [j, { t: V(j.getTranslation()), r: Q(j.getRotation()), s: V(j.getScale()) }]));
const rotOf = (m) => { const q = new THREE.Quaternion(); m.decompose(new THREE.Vector3(), q, new THREE.Vector3()); return q; };
const posOf = (m) => new THREE.Vector3().setFromMatrixPosition(m);

const T = skeletonInfo(tdoc), S = skeletonInfo(sdoc);
const tRestL = restLocal(T), sRestL = restLocal(S);
const tRestG = fk(T, tRestL), sRestG = fk(S, sRestL);

// направление кости в покое: к «главному» ребёнку
const MAIN_CHILD = { hand_l: 'middle_01_l', hand_r: 'middle_01_r', spine_03: 'neck_01', pelvis: 'spine_01',
  clavicle_l: 'upperarm_l', clavicle_r: 'upperarm_r', foot_l: 'ball_l', foot_r: 'ball_r', neck_01: 'head' };
const IDENTITY = new Set(['root', 'pelvis', 'head', 'ball_l', 'ball_r']);
function childOf(info, j) {
  const n = key(j.getName());
  if (MAIN_CHILD[n]) return info.byName.get(MAIN_CHILD[n]);
  const kids = j.listChildren().filter((c) => info.joints.includes(c));
  return kids.length === 1 ? kids[0] : null;
}
const A = new Map();
for (const j of T.joints) {
  const n = key(j.getName());
  const sj = S.byName.get(n);
  let a = new THREE.Quaternion();
  if (sj && !IDENTITY.has(n)) {
    const tc = childOf(T, j), sc = tc ? S.byName.get(key(tc.getName())) : null;
    if (tc && sc) {
      const dt = posOf(tRestG.get(tc)).sub(posOf(tRestG.get(j))).normalize();
      const ds = posOf(sRestG.get(sc)).sub(posOf(sRestG.get(sj))).normalize();
      a.setFromUnitVectors(dt, ds);
    } else {
      const p = j.getParentNode();
      if (A.has(p)) a = A.get(p).clone();   // концевые фаланги — как родитель
    }
  }
  A.set(j, a);
}

const kPelvis = posOf(tRestG.get(T.byName.get('pelvis'))).y / posOf(sRestG.get(S.byName.get('pelvis'))).y;
console.log('pelvis scale', kPelvis.toFixed(3));

// сэмплер анимации источника
function sampler(ch) {
  const s = ch.getSampler();
  const times = s.getInput().getArray();
  const vals = s.getOutput().getArray();
  const n = ch.getTargetPath() === 'rotation' ? 4 : 3;
  return (t) => {
    let i = 0;
    while (i < times.length - 2 && times[i + 1] < t) i++;
    const t0 = times[i], t1 = times[Math.min(i + 1, times.length - 1)];
    const f = t1 > t0 ? Math.min(Math.max((t - t0) / (t1 - t0), 0), 1) : 0;
    const a = Array.from(vals.slice(i * n, i * n + n));
    const b = Array.from(vals.slice(Math.min(i + 1, times.length - 1) * n, Math.min(i + 1, times.length - 1) * n + n));
    if (n === 4) return Q(a).slerp(Q(b), f);
    return V(a).lerp(V(b), f);
  };
}

// удалить старые анимации цели
for (const a of tdoc.getRoot().listAnimations()) a.dispose();
const buf = tdoc.getRoot().listBuffers()[0];
const report = {};

for (const anim of sdoc.getRoot().listAnimations()) {
  const map = CLIPS[anim.getName()];
  if (!map) continue;
  const [outName, loop] = map;
  const samplers = new Map(); // joint -> {rotation, translation}
  let dur = 0;
  for (const ch of anim.listChannels()) {
    const node = ch.getTargetNode();
    if (!S.joints.includes(node)) continue;
    if (!samplers.has(node)) samplers.set(node, {});
    samplers.get(node)[ch.getTargetPath()] = sampler(ch);
    const inp = ch.getSampler().getInput().getArray();
    dur = Math.max(dur, inp[inp.length - 1]);
  }
  const frames = Math.max(2, Math.round(dur * FPS) + 1);
  const times = new Float32Array(frames);
  const outRot = new Map(T.joints.map((j) => [j, new Float32Array(frames * 4)]));
  const pelvisT = new Float32Array(frames * 3);
  const tPel = T.byName.get('pelvis'), sPel = S.byName.get('pelvis');
  const sPelRest = posOf(sRestG.get(sPel)), tPelRest = posOf(tRestG.get(tPel));
  // для оценки естественной скорости по стопам
  const ballZ = { l: [], r: [] }, ballY = { l: [], r: [] };

  for (let f = 0; f < frames; f++) {
    const t = Math.min(f / FPS, dur);
    times[f] = t;
    const sl = new Map();
    for (const j of S.joints) {
      const r = sRestL.get(j), sm = samplers.get(j) || {};
      sl.set(j, { t: sm.translation ? sm.translation(t) : r.t.clone(), r: sm.rotation ? sm.rotation(t) : r.r.clone(), s: r.s.clone() });
    }
    const sG = fk(S, sl);
    // глобальные повороты цели
    const tGrot = new Map();
    for (const j of T.joints) {
      const sj = S.byName.get(key(j.getName()));
      const restR = rotOf(tRestG.get(j));
      if (!sj) { tGrot.set(j, null); continue; }
      const D = rotOf(sG.get(sj)).multiply(rotOf(sRestG.get(sj)).invert());
      tGrot.set(j, D.multiply(A.get(j)).multiply(restR));
    }
    // локальные повороты (по иерархии), позиция таза
    const tl = new Map();
    const visit = (j, parentG) => {
      const rest = tRestL.get(j);
      let lr;
      const g = tGrot.get(j);
      if (g) lr = rotOf(parentG).invert().multiply(g); else lr = rest.r.clone();
      let lt = rest.t.clone();
      if (j === tPel) {
        const sp = posOf(sG.get(sPel));
        const P = tPelRest.clone().add(sp.sub(sPelRest).multiplyScalar(kPelvis));
        lt = P.applyMatrix4(parentG.clone().invert());
      }
      tl.set(j, { t: lt, r: lr.normalize(), s: rest.s.clone() });
      const m = parentG.clone().multiply(new THREE.Matrix4().compose(lt, lr, rest.s));
      for (const c of j.listChildren()) if (T.joints.includes(c)) visit(c, m);
    };
    visit(T.rootJ, T.above);
    // непрерывность кватернионов
    for (const j of T.joints) {
      const q = tl.get(j).r, arr = outRot.get(j);
      if (f > 0) { const p = new THREE.Quaternion(arr[f * 4 - 4], arr[f * 4 - 3], arr[f * 4 - 2], arr[f * 4 - 1]); if (p.dot(q) < 0) q.set(-q.x, -q.y, -q.z, -q.w); }
      arr.set([q.x, q.y, q.z, q.w], f * 4);
    }
    pelvisT.set(tl.get(tPel).t.toArray(), f * 3);
    const tG = fk(T, tl);
    for (const s of ['l', 'r']) { const p = posOf(tG.get(T.byName.get('ball_' + s))); ballZ[s].push(p.z); ballY[s].push(p.y); }
  }

  // естественная скорость: скорость опорной стопы назад (когда стопа ниже всего)
  let speed = 0;
  if (loop) {
    const v = [];
    for (const s of ['l', 'r']) {
      const ys = ballY[s], minY = Math.min(...ys);
      for (let f = 1; f < frames; f++) if (ys[f] < minY + 0.025 && ys[f - 1] < minY + 0.025) v.push(-(ballZ[s][f] - ballZ[s][f - 1]) * FPS);
    }
    v.sort((a, b) => a - b);
    speed = v.length ? v[Math.floor(v.length / 2)] : 0;
  }
  report[outName] = { duration: +dur.toFixed(3), loop, speed: +speed.toFixed(3) };

  const out = tdoc.createAnimation(outName);
  const inAcc = tdoc.createAccessor().setType('SCALAR').setArray(times).setBuffer(buf);
  for (const j of T.joints) {
    if (!S.byName.get(key(j.getName()))) continue;
    const s = tdoc.createAnimationSampler().setInput(inAcc).setOutput(tdoc.createAccessor().setType('VEC4').setArray(outRot.get(j)).setBuffer(buf)).setInterpolation('LINEAR');
    out.addSampler(s).addChannel(tdoc.createAnimationChannel().setTargetNode(j).setTargetPath('rotation').setSampler(s));
  }
  const s = tdoc.createAnimationSampler().setInput(inAcc).setOutput(tdoc.createAccessor().setType('VEC3').setArray(pelvisT).setBuffer(buf)).setInterpolation('LINEAR');
  out.addSampler(s).addChannel(tdoc.createAnimationChannel().setTargetNode(tPel).setTargetPath('translation').setSampler(s));
}

await tdoc.transform(prune({ keepAttributes: true, keepLeaves: true }), dequantize());
// Godot 4.7 не поддерживает KHR_mesh_quantization
for (const e of tdoc.getRoot().listExtensionsUsed()) if (e.extensionName === 'KHR_mesh_quantization') e.dispose();
await io.write(OUT, tdoc);
console.log(JSON.stringify(report, null, 1));
fs.writeFileSync(OUT.replace(/\.glb$/, '.anims.json'), JSON.stringify(report, null, 1));
console.log('written', OUT, (fs.statSync(OUT).size / 1e6).toFixed(2), 'MB');
