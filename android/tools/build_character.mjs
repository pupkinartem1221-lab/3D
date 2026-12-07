// Сборка реалистичного персонажа из CC0-ассетов CharacterCreator (MakeHuman):
// запекание морфов, привязка одежды/причёски к общему скелету,
// удаление скрытой под одеждой кожи, удаление невидимых частей.
// node build_character.mjs <config.json>
import fs from 'node:fs';
import path from 'node:path';
import { NodeIO } from '@gltf-transform/core';
import { ALL_EXTENSIONS } from '@gltf-transform/extensions';
import { mergeDocuments, prune, dedup, unpartition } from '@gltf-transform/functions';

const cfg = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const SRC = cfg.src;
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS);
const clothing = JSON.parse(fs.readFileSync(path.join(SRC, 'clothing.json'), 'utf8'));

const doc = await io.read(path.join(SRC, 'base_body_anim.glb'));
const zonesDoc = await io.read(path.join(SRC, 'base_body.glb'));
const ORIG_IBM = Float32Array.from(doc.getRoot().listSkins()[0].getInverseBindMatrices().getArray());
const root = doc.getRoot();

// ---- 1. запекание морфов (тело, одежда, волосы) ----
const NORM = { 5120: 127, 5121: 255, 5122: 32767, 5123: 65535 };
function floatArray(acc) {
  const a = acc.getArray();
  if (!acc.getNormalized()) return Float32Array.from(a);
  const k = 1 / NORM[acc.getComponentType()]; const out = new Float32Array(a.length);
  for (let i = 0; i < a.length; i++) out[i] = Math.max(-1, a[i] * k);
  return out;
}
const baseTargetNames = root.listMeshes()[0].getExtras().targetNames;
function bakeMorphs(d) {
  for (const mesh of d.getRoot().listMeshes()) {
    const names = mesh.getExtras().targetNames || baseTargetNames;
    for (const prim of mesh.listPrimitives()) {
      const targets = prim.listTargets();
      if (targets.length && targets.length !== names.length) throw new Error('target count mismatch ' + mesh.getName());
      for (const attr of ['POSITION', 'NORMAL']) {
        const acc = prim.getAttribute(attr); if (!acc) continue;
        const arr = floatArray(acc);
        targets.forEach((t, ti) => {
          const w = (cfg.morphs || {})[names[ti]]; if (!w) return;
          const dacc = t.getAttribute(attr); if (!dacc) return;
          const da = floatArray(dacc); for (let i = 0; i < arr.length; i++) arr[i] += w * da[i];
        });
        if (attr === 'NORMAL') for (let i = 0; i < arr.length; i += 3) { const l = Math.hypot(arr[i], arr[i + 1], arr[i + 2]) || 1; arr[i] /= l; arr[i + 1] /= l; arr[i + 2] /= l; }
        prim.setAttribute(attr, d.createAccessor().setType('VEC3').setArray(arr).setBuffer(acc.getBuffer() || d.getRoot().listBuffers()[0]));
      }
      for (const t of targets) { prim.removeTarget(t); t.dispose(); }
    }
    mesh.setWeights([]);
    const ex = mesh.getExtras(); delete ex.targetNames; mesh.setExtras(ex);
  }
}
for (const k of Object.keys(cfg.morphs || {})) if (!baseTargetNames.includes(k)) throw new Error('no morph ' + k);
bakeMorphs(doc);

// ---- 1b. подгонка скелета под морфы ----
{
  const J = JSON.parse(fs.readFileSync(path.join(SRC, 'base_body.joints.json'), 'utf8'));
  const skin = root.listSkins()[0], joints = skin.listJoints();
  const newPos = {};
  for (const n of joints) {
    const nm = n.getName(); const p = [...J.bones[nm]];
    for (const [m, w] of Object.entries(cfg.morphs || {})) { const o = J.morphs[m]?.[nm]; if (o) for (let k = 0; k < 3; k++) p[k] += w * o[k]; }
    newPos[nm] = p;
  }
  // мировые матрицы до изменения
  const W0 = new Map(joints.map((n) => [n, n.getWorldMatrix().slice()]));
  // проверка: IBM == inverse(world)?
  const rot = (m) => { const r = [m[0], m[1], m[2], m[4], m[5], m[6], m[8], m[9], m[10]];
    for (let c = 0; c < 3; c++) { const l = Math.hypot(r[c * 3], r[c * 3 + 1], r[c * 3 + 2]); r[c * 3] /= l; r[c * 3 + 1] /= l; r[c * 3 + 2] /= l; } return r; };
  const mulRtV = (r, v) => [r[0] * v[0] + r[1] * v[1] + r[2] * v[2], r[3] * v[0] + r[4] * v[1] + r[5] * v[2], r[6] * v[0] + r[7] * v[1] + r[8] * v[2]];
  let maxMove = 0;
  for (const n of joints) {
    const nm = n.getName(); const parent = n.getParentNode();
    const p = newPos[nm];
    const pp = parent && newPos[parent.getName()] ? newPos[parent.getName()] : (parent ? [W0.get(parent)?.[12] ?? 0, W0.get(parent)?.[13] ?? 0, W0.get(parent)?.[14] ?? 0] : [0, 0, 0]);
    const old = W0.get(n); maxMove = Math.max(maxMove, Math.hypot(p[0] - old[12], p[1] - old[13], p[2] - old[14]));
    if (parent) {
      const pw = W0.get(parent) || parent.getWorldMatrix();
      const r = rot(pw); n.setTranslation(mulRtV(r, [p[0] - pp[0], p[1] - pp[1], p[2] - pp[2]]));
    } else n.setTranslation(p);
  }
  // новые inverse bind matrices
  const ibmAcc = skin.getInverseBindMatrices(); const ibm = Float32Array.from(ibmAcc.getArray());
  joints.forEach((n, i) => {
    const r = rot(W0.get(n)); const p = newPos[n.getName()];
    // M = [R | p] (column-major r: columns c0=r[0..2]); inv = [R^T | -R^T p]
    const m = [r[0], r[3], r[6], 0, r[1], r[4], r[7], 0, r[2], r[5], r[8], 0, 0, 0, 0, 1];
    const t = mulRtV(r, p); m[12] = -t[0]; m[13] = -t[1]; m[14] = -t[2];
    for (let k = 0; k < 16; k++) ibm[i * 16 + k] = m[k];
  });
  skin.setInverseBindMatrices(doc.createAccessor().setType('MAT4').setArray(ibm).setBuffer(ibmAcc.getBuffer()));
  console.log('skeleton adjusted, max joint move', maxMove.toFixed(3), 'm');
}

// ---- 2. убрать невидимые части ----
for (const node of root.listNodes()) {
  const m = node.getMesh(); if (m && /^(Teeth|Tongue)$/.test(m.getName())) node.setMesh(null);
}

// ---- 3. удалить кожу под одеждой (по зонам _CCZONE) ----
const items = cfg.clothes.map((id) => clothing.items.find((it) => it.id === id));
let hideMask = 0;
for (const it of items) for (const z of it.hidesBodyZones) hideMask |= clothing.bodyZones[z];
const baseMesh = root.listMeshes().find((m) => m.getName() === 'base');
const zprim = zonesDoc.getRoot().listMeshes().find((m) => m.getName() === 'base').listPrimitives()[0];
const zone = zprim.getAttribute('_CCZONE').getArray();
{
  const prim = baseMesh.listPrimitives()[0];
  if (prim.getAttribute('POSITION').getCount() !== zone.length) throw new Error('zone/vertex mismatch');
  const idx = prim.getIndices().getArray(); const keep = [];
  let removed = 0;
  for (let i = 0; i < idx.length; i += 3) {
    let hidden = 0; for (let k = 0; k < 3; k++) if (((zone[idx[i + k]] | 0) & hideMask) !== 0) hidden++;
    if (hidden >= 2) { removed++; continue; }
    keep.push(idx[i], idx[i + 1], idx[i + 2]);
  }
  prim.setIndices(doc.createAccessor().setType('SCALAR').setArray(new Uint32Array(keep)).setBuffer(prim.getIndices().getBuffer()));
  console.log('body triangles removed under clothes:', removed);
}

// ---- 4. одежда + причёска ----
const baseSkin = root.listSkins()[0];
const baseNode = root.listNodes().find((n) => n.getMesh() === baseMesh);
const parent = root.listNodes().find((n) => n.listChildren().includes(baseNode)) || null;
const baseIBM = ORIG_IBM;
const parts = [...items.map((it) => ({ file: it.file, color: cfg.colors?.[it.id], color2: cfg.colors2?.[it.id] })), { file: cfg.hair, color: cfg.hairColor }];
for (const part of parts) {
  const before = new Set(root.listScenes());
  const src = await io.read(path.join(SRC, part.file));
  bakeMorphs(src);
  mergeDocuments(doc, src);
  const newScenes = root.listScenes().filter((s) => !before.has(s));
  for (const sc of newScenes) {
    sc.traverse((n) => {
      const m = n.getMesh(); if (!m || !n.getSkin()) return;
      const sk = n.getSkin();
      const ibm = sk.getInverseBindMatrices().getArray();
      let maxd = 0; for (let i = 0; i < ibm.length; i++) maxd = Math.max(maxd, Math.abs(ibm[i] - baseIBM[i]));
      if (sk.listJoints().length !== baseSkin.listJoints().length || maxd > 1e-3) throw new Error('skin mismatch ' + part.file + ' ' + maxd);
      n.setSkin(baseSkin);
      const nn = n;
      for (const prim of m.listPrimitives()) {
        for (const sem of prim.listSemantics()) if (sem.startsWith('_')) prim.setAttribute(sem, null);
        const mat = prim.getMaterial();
        if (mat && part.color) {
          const lin = (h) => { const v = parseInt(h, 16) / 255; return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); };
          const c = part.color.replace('#', ''); const g = part.gain ?? 2.0;
          mat.setBaseColorFactor([lin(c.slice(0, 2)) * g, lin(c.slice(2, 4)) * g, lin(c.slice(4, 6)) * g, 1]);
        }
        if (mat) { const ex = mat.getExtras(); delete ex.ccMask; delete ex.tint; mat.setExtras(ex); }
      }
      console.log('attached', m.getName(), 'IBM diff', maxd.toExponential(1));
    });
    const moved = [];
    sc.traverse((n) => { if (n.getMesh() && n.getSkin() === baseSkin) moved.push(n); });
    for (const n of moved) { if (parent) parent.addChild(n); else root.listScenes()[0].addChild(n); }
    sc.dispose();
  }
}
// убрать служебные атрибуты у тела
for (const m of root.listMeshes()) for (const p of m.listPrimitives()) for (const s of p.listSemantics()) if (s.startsWith('_')) p.setAttribute(s, null);
// оставить только нужные анимации
if (cfg.animations) for (const a of root.listAnimations()) if (!cfg.animations.includes(a.getName())) a.dispose();

// прыжок/падение/приземление: высоту даёт физика, в клипе оставляем только приседание
for (const an of root.listAnimations()) {
  if (!['jump', 'fall', 'land'].includes(an.getName())) continue;
  for (const ch of an.listChannels()) {
    if (ch.getTargetPath() !== 'translation' || ch.getTargetNode().getName() !== 'Root') continue;
    const s = ch.getSampler(); const o = Float32Array.from(s.getOutput().getArray());
    for (let i = 1; i < o.length; i += 3) o[i] = Math.min(o[i], 0);
    s.setOutput(doc.createAccessor().setType('VEC3').setArray(o).setBuffer(s.getOutput().getBuffer()));
  }
}
await doc.transform(prune(), dedup(), unpartition());
await io.write(cfg.out, doc);
console.log('written', cfg.out, (fs.statSync(cfg.out).size / 1e6).toFixed(2), 'MB');
