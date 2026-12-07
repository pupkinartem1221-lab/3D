// Пост-обработка персонажа «Владимир Путин» (стилизация):
// деловой костюм (гладкий пиджак), галстук (скиннинг по рубашке), залысины, седина.
// node putin_post.mjs <in.glb> <out.glb>
import { NodeIO } from '@gltf-transform/core';
import { ALL_EXTENSIONS } from '@gltf-transform/extensions';
import { prune } from '@gltf-transform/functions';

const [, , IN, OUT] = process.argv;
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS);
const doc = await io.read(IN);
const root = doc.getRoot();
const node = (n) => root.listNodes().find((x) => x.getName() === n);
const hex = (h) => { const v = parseInt(h.slice(1), 16); const s = (c) => { c /= 255; return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4); }; return [s(v >> 16 & 255), s(v >> 8 & 255), s(v & 255), 1]; };

// ---- 1. гладкий тёмно-синий пиджак без накладных карманов, брюки без «джинсовой» текстуры
for (const [nm, col, rough] of [['Cloth_jacket', '#1d2230', 0.62], ['Cloth_jeans', '#1b1d23', 0.7]]) {
  const m = node(nm).getMesh().listPrimitives()[0].getMaterial();
  m.setBaseColorTexture(null).setNormalTexture(null).setMetallicRoughnessTexture(null)
    .setBaseColorFactor(hex(col)).setRoughnessFactor(rough).setMetallicFactor(0);
}
{ // рубашка — белая, чуть глянцевая
  const m = node('Cloth_shirt').getMesh().listPrimitives()[0].getMaterial();
  m.setBaseColorTexture(null).setBaseColorFactor(hex('#eef0f2')).setRoughnessFactor(0.55);
}
{ // туфли — чёрная кожа
  const m = node('Cloth_shoes').getMesh().listPrimitives()[0].getMaterial();
  m.setBaseColorFactor(hex('#3a3a3c')).setRoughnessFactor(0.3);
}

// ---- 1b. разгладить накладные карманы пиджака (сглаживание Таубина спереди внизу)
{
  const prim = node('Cloth_jacket').getMesh().listPrimitives()[0];
  const pa = prim.getAttribute('POSITION'); const P = Float32Array.from(pa.getArray()); const I = prim.getIndices().getArray();
  const n = P.length / 3;
  // сварка по позиции для смежности
  const keyOf = (i) => `${Math.round(P[i*3]*2000)},${Math.round(P[i*3+1]*2000)},${Math.round(P[i*3+2]*2000)}`;
  const weld = new Map(), rep = new Int32Array(n);
  for (let i = 0; i < n; i++) { const k = keyOf(i); if (!weld.has(k)) weld.set(k, i); rep[i] = weld.get(k); }
  const nb = Array.from({ length: n }, () => new Set());
  for (let t = 0; t < I.length; t += 3) for (let k = 0; k < 3; k++) { const a = rep[I[t+k]], b = rep[I[t+(k+1)%3]]; if (a !== b) { nb[a].add(b); nb[b].add(a); } }
  const region = (i) => { const y = P[i*3+1], z = P[i*3+2], x = Math.abs(P[i*3]); return z > 0.0 && y > 0.86 && y < 1.26 && x > 0.035 && x < 0.27; };
  const w = (i) => { const y = P[i*3+1]; const e = Math.min(y - 0.86, 1.26 - y, 0.04) / 0.04; return Math.max(0, e); };
  const step = (lam) => {
    const D = new Float32Array(n * 3);
    for (let i = 0; i < n; i++) { if (rep[i] !== i || !region(i) || !nb[i].size) continue;
      let cx = 0, cy = 0, cz = 0; for (const j of nb[i]) { cx += P[j*3]; cy += P[j*3+1]; cz += P[j*3+2]; }
      const m = nb[i].size, f = lam * w(i); D[i*3] = f * (cx/m - P[i*3]); D[i*3+1] = f * (cy/m - P[i*3+1]); D[i*3+2] = f * (cz/m - P[i*3+2]); }
    for (let i = 0; i < n * 3; i++) P[i] += D[i];
  };
  for (let it = 0; it < 60; it++) { step(0.5); step(-0.53); }
  for (let i = 0; i < n; i++) if (rep[i] !== i) { P[i*3] = P[rep[i]*3]; P[i*3+1] = P[rep[i]*3+1]; P[i*3+2] = P[rep[i]*3+2]; }
  prim.setAttribute('POSITION', doc.createAccessor().setType('VEC3').setArray(P).setBuffer(pa.getBuffer()));
  // нормали пересчитать для сглаженной области
  const N = new Float32Array(n * 3);
  for (let t = 0; t < I.length; t += 3) { const a = I[t]*3, b = I[t+1]*3, c = I[t+2]*3;
    const ux = P[b]-P[a], uy = P[b+1]-P[a+1], uz = P[b+2]-P[a+2], vx = P[c]-P[a], vy = P[c+1]-P[a+1], vz = P[c+2]-P[a+2];
    const nx = uy*vz-uz*vy, ny = uz*vx-ux*vz, nz = ux*vy-uy*vx;
    for (const v of [I[t], I[t+1], I[t+2]]) { const r = rep[v]*3; N[r] += nx; N[r+1] += ny; N[r+2] += nz; } }
  const old = prim.getAttribute('NORMAL'); const ON = Float32Array.from(old.getArray());
  for (let i = 0; i < n; i++) { if (!region(rep[i])) continue; const r = rep[i]*3; const l = Math.hypot(N[r], N[r+1], N[r+2]) || 1; ON[i*3] = N[r]/l; ON[i*3+1] = N[r+1]/l; ON[i*3+2] = N[r+2]/l; }
  prim.setAttribute('NORMAL', doc.createAccessor().setType('VEC3').setArray(ON).setBuffer(old.getBuffer()));
}

// ---- 2. причёска: убрать чёлку и виски (высокий лоб, залысины)
{
  const prim = node('Hair_short02').getMesh().listPrimitives()[0];
  const P = prim.getAttribute('POSITION').getArray();
  const idx = prim.getIndices(); const I = idx.getArray();
  let top = -1e9; for (let i = 1; i < P.length; i += 3) top = Math.max(top, P[i]);
  const keep = [];
  for (let t = 0; t < I.length; t += 3) {
    let cx = 0, cy = 0, cz = 0;
    for (let k = 0; k < 3; k++) { const v = I[t + k] * 3; cx += P[v] / 3; cy += P[v + 1] / 3; cz += P[v + 2] / 3; }
    const front = cz > 0.118 && cy < top - 0.03;                        // чёлка
    const temple = Math.abs(cx) > 0.042 && cz > 0.085 && cy < top - 0.045; // залысины на висках
    if (!(front || temple)) keep.push(I[t], I[t + 1], I[t + 2]);
  }
  console.log('hair tris', I.length / 3, '->', keep.length / 3);
  prim.setIndices(doc.createAccessor().setType('SCALAR').setArray(new Uint32Array(keep)).setBuffer(idx.getBuffer()));
  const m = prim.getMaterial();
  m.setBaseColorFactor(hex('#b5aa9a')).setAlphaCutoff(0.55);
}

// ---- 3. галстук
{
  const shirtNode = node('Cloth_shirt');
  const sp = shirtNode.getMesh().listPrimitives()[0];
  const SP = sp.getAttribute('POSITION').getArray();
  const SJ = sp.getAttribute('JOINTS_0').getArray();
  const SW = sp.getAttribute('WEIGHTS_0').getArray();
  const frontZ = (y) => { let z = -1; for (let i = 0; i < SP.length; i += 3) if (Math.abs(SP[i]) < 0.025 && Math.abs(SP[i + 1] - y) < 0.012) z = Math.max(z, SP[i + 2]); return z; };
  const rows = [];
  const yTop = 1.322, yBot = 1.01;
  for (let y = yTop; y >= yBot - 1e-6; y -= 0.012) {
    const t = (yTop - y) / (yTop - yBot);
    let z = frontZ(Math.max(y, 1.31)) + 0.006;
    if (y > 1.30) z += 0.004;
    let w = y > 1.29 ? 0.019 : 0.016 + t * 0.028;           // узел, затем расширение
    if (y > 1.29) z += 0.006;                                  // узел выступает
    rows.push({ y, z, w });
  }
  // острый конец
  const last = rows[rows.length - 1];
  rows.push({ y: last.y - 0.035, z: last.z, w: 0.0005 });
  const pos = [], nrm = [], jnt = [], wgt = [], ind = [];
  const nearest = (x, y, z) => { let best = 0, bd = 1e9; for (let i = 0; i < SP.length; i += 3) { const d = (SP[i] - x) ** 2 + (SP[i + 1] - y) ** 2 + (SP[i + 2] - z) ** 2; if (d < bd) { bd = d; best = i / 3; } } return best; };
  rows.forEach((r, i) => {
    const prev = rows[Math.max(0, i - 1)], next = rows[Math.min(rows.length - 1, i + 1)];
    const dy = next.y - prev.y, dz = next.z - prev.z; const l = Math.hypot(dy, dz) || 1;
    const n = [0, -dz / l, dy / l].map((v) => -v); // наружу (+z)
    for (const sx of [-1, 0, 1]) {
      const x = sx * r.w, z = r.z + (sx === 0 ? 0.003 : 0); // лёгкий «хребет» по центру
      pos.push(x, r.y, z); nrm.push(sx * 0.25, n[1], n[2]);
      const k = nearest(x, r.y, z - 0.006);
      jnt.push(SJ[k * 4], SJ[k * 4 + 1], SJ[k * 4 + 2], SJ[k * 4 + 3]);
      wgt.push(SW[k * 4], SW[k * 4 + 1], SW[k * 4 + 2], SW[k * 4 + 3]);
    }
    if (i > 0) { const a = (i - 1) * 3, b = i * 3; ind.push(a, b, a + 1, a + 1, b, b + 1, a + 1, b + 1, a + 2, a + 2, b + 1, b + 2); }
  });
  for (let i = 0; i < nrm.length; i += 3) { const l = Math.hypot(nrm[i], nrm[i + 1], nrm[i + 2]); nrm[i] /= l; nrm[i + 1] /= l; nrm[i + 2] /= l; }
  const buf = root.listBuffers()[0];
  const jt = sp.getAttribute('JOINTS_0').getArray().constructor;
  const prim = doc.createPrimitive()
    .setAttribute('POSITION', doc.createAccessor().setType('VEC3').setArray(new Float32Array(pos)).setBuffer(buf))
    .setAttribute('NORMAL', doc.createAccessor().setType('VEC3').setArray(new Float32Array(nrm)).setBuffer(buf))
    .setAttribute('JOINTS_0', doc.createAccessor().setType('VEC4').setArray(new jt(jnt)).setBuffer(buf))
    .setAttribute('WEIGHTS_0', doc.createAccessor().setType('VEC4').setArray(new Float32Array(wgt)).setBuffer(buf))
    .setIndices(doc.createAccessor().setType('SCALAR').setArray(new Uint16Array(ind)).setBuffer(buf))
    .setMaterial(doc.createMaterial('Tie').setBaseColorFactor(hex('#6e1a26')).setRoughnessFactor(0.38).setMetallicFactor(0).setDoubleSided(true));
  const tie = doc.createNode('Cloth_tie').setMesh(doc.createMesh('Cloth_tie').addPrimitive(prim)).setSkin(shirtNode.getSkin());
  shirtNode.getParentNode() ? shirtNode.getParentNode().addChild(tie) : root.listScenes()[0].addChild(tie);
  console.log('tie verts', pos.length / 3);
}

await doc.transform(prune({ keepLeaves: true }));
await io.write(OUT, doc);
console.log('written', OUT);
