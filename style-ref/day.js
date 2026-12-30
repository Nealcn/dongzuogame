// 方向 A（明亮扁平，night=false）/ 方向 B（霓虹夜场，night=true）：同一套形状与规则，只换色板
import * as THREE from 'https://cdn.jsdelivr.net/npm/three@0.160.0/build/three.module.js';
import { C, X, css, deg, PI, rng, toon, basic, add, box, cyl, ball, plane, ico, rrect, flat, halo, sky, lights,
  makeCamera, character, blobShadow } from './core.js';
import { hudDay } from './hud.js';

const DAY = {
  top: X('#1F6FE0'), mid: X('#63B4FF'), hor: X('#FFE9C7'), gnd: X('#C8E8A8'), fogc: X('#FFE9C7'), fog: [55, 230],
  sun: X('#FFF1D6'), sunI: 0.86, amb: X('#BFD4FF'), ambI: 0.42, sunCol: X('#FFE2A8'),
  grassA: X('#78CB58'), grassB: X('#68BC4D'), road: X('#F4DCA8'), curb: X('#EBCB8E'), line: X('#FFFFFF'),
  trunk: X('#A06C44'), leaf: [X('#3DB86A'), X('#2C9F5B'), X('#63CF7C')],
  hill: [X('#BFE6E0'), X('#98D9B0'), X('#74CC86')],
  white: X('#FFFFFF'), red: X('#FF4D4F'), orange: X('#FF8A1F'), gold: X('#FFC21A'), purple: X('#8E5BFF'),
  teal: X('#17C3B2'), blue: X('#2F9BFF'), lineDark: X('#3B2D4F'), p1: X('#3B82F6'), pit: X('#3A2A3A'),
};
const NIGHT = {
  top: X('#070B24'), mid: X('#141A52'), hor: X('#4A2A8A'), gnd: X('#0E1230'), fogc: X('#2B1F70'), fog: [50, 200],
  sun: X('#A9BCFF'), sunI: 0.6, amb: X('#5A66D0'), ambI: 0.62, sunCol: X('#000000'),
  grassA: X('#121A3D'), grassB: X('#161F47'), road: X('#1C2350'), curb: X('#141A40'), line: X('#22E3FF'),
  trunk: X('#2A2540'), leaf: [X('#1E2F66'), X('#243A78'), X('#2B4588')],
  hill: [X('#0E1238'), X('#151A4A'), X('#1D2460')],
  white: X('#E8ECFF'), red: X('#FF4D6A'), orange: X('#FF9A2E'), gold: X('#FFD23F'), purple: X('#A77BFF'),
  teal: X('#2EE6D0'), blue: X('#4AA8FF'), lineDark: X('#0A0D24'), p1: X('#4C8DFF'), pit: X('#080A1E'),
};
const OL = (P, night) => ({ outline: night ? 0 : 0.03, outlineColor: P.lineDark });

// 障碍统一语法：地面动作色垫 + 厚实主体 + 强调色 + 单字徽章（徽章在 hud.js）
function obstacle(scene, kind, z, P, night) {
  const g = new THREE.Group(); g.position.z = z; scene.add(g);
  const A = (c) => (night ? basic(c) : toon(c));
  const ol = OL(P, night);
  const pad = (w, d, x, color, a = 0.92) => flat(g, rrect(w, d, Math.min(w, d) * 0.3), x, 0.058, 0, basic(color, { alpha: a }));
  if (kind === 'bar') {
    pad(3.3, 1.3, 0, P.red);
    for (const x of [-1.6, 1.6]) {
      box(g, 0.32, 2.05, 0.32, x, 1.03, 0, toon(P.white), ol);
      box(g, 0.42, 0.24, 0.42, x, 0.12, 0, A(P.red), ol);
      ball(g, 0.21, x, 2.14, 0, A(P.red), ol);
    }
    for (let i = 0; i < 9; i++) cyl(g, 0.2, 0.2, 0.34, -1.36 + i * 0.34, 1.72, 0, A(i % 2 ? P.white : P.red), { rot: [0, 0, PI / 2], ...ol });
    if (night) halo(g, P.red, 5.5, 0, 1.7, 0, 0.35);
  } else if (kind === 'brick') {
    for (let r = 0; r < 3; r++) for (let c = 0; c < 3; c++)
      box(g, 0.8, 0.6, 0.52, (c - 1) * 0.84, 0.32 + r * 0.63, 0, toon(r % 2 ? P.purple : P.purple.clone().lerp(P.white, 0.25)), ol);
    [[0.62, P.white], [0.45, P.red], [0.27, P.white], [0.11, P.red]].forEach(([r, c], i) =>
      cyl(g, r, r, 0.05, 0, 0.95, 0.27 + i * 0.012, A(c), { rot: [PI / 2, 0, 0], cast: false, seg: 32 }));
    if (night) halo(g, P.purple, 6, 0, 1.0, 0.3, 0.35);
  } else if (kind === 'star_left' || kind === 'star_right') {
    const x = kind === 'star_left' ? -1.05 : 1.05;
    pad(1.15, 1.15, x, P.gold);
    const s = new THREE.Shape();
    for (let i = 0; i < 10; i++) {
      const a = PI / 2 + i * PI / 5, r = i % 2 ? 0.3 : 0.66;
      if (i) s.lineTo(Math.cos(a) * r, Math.sin(a) * r); else s.moveTo(Math.cos(a) * r, Math.sin(a) * r);
    }
    s.closePath();
    const geo = new THREE.ExtrudeGeometry(s, { depth: 0.16, bevelEnabled: true, bevelThickness: 0.05, bevelSize: 0.05, bevelSegments: 2 });
    geo.translate(0, 0, -0.08);
    const m = night ? basic(P.gold) : toon(P.gold, { emissive: P.gold, ei: 0.35 });
    add(g, geo, m, x, 2.35, 0, { rot: [0, deg(-12), 0], outline: night ? 0 : 0.03, outlineColor: X('#8A5A00') });
    halo(g, P.gold, night ? 3.4 : 2.6, x, 2.35, -0.1, night ? 0.6 : 0.45);
  } else if (kind === 'mudpit') {
    flat(g, rrect(3.3, 2.2, 0.8), 0, 0.058, 0, basic(P.orange, { alpha: 0.95 }));
    flat(g, rrect(2.9, 1.8, 0.65), 0, 0.064, 0, basic(P.pit));
    for (const [bx, bz, br] of [[-0.7, 0.2, 0.2], [0.5, -0.3, 0.15], [0.9, 0.35, 0.11]]) ball(g, br, bx, br * 0.7, bz, toon(X('#6B4A5A')), { cast: false });
    if (night) halo(g, P.orange, 5, 0, 0.4, 0, 0.3);
  } else if (kind === 'beam') {
    flat(g, rrect(3.3, 5.6, 0.5), 0, 0.058, 0, basic(P.blue, { alpha: 0.9 }));
    for (const zz of [-0.9, 0.2, 1.3]) flat(g, new THREE.RingGeometry(0.35, 0.42, 24, 1, 0, PI), zz > 0 ? 0.9 : -0.9, 0.066, zz, basic(P.white, { alpha: 0.7 }));
    cyl(g, 0.34, 0.34, 4.9, 0, 0.74, 0, toon(P.teal), { rot: [PI / 2, 0, 0], ...ol });
    for (const zz of [-2.45, 2.45]) cyl(g, 0.25, 0.25, 0.04, 0, 0.74, zz, toon(P.white), { rot: [PI / 2, 0, 0], cast: false });
    for (const zz of [-2.0, 2.0]) cyl(g, 0.44, 0.5, 0.5, 0, 0.27, zz, toon(P.teal.clone().multiplyScalar(0.75)), ol);
  } else if (kind === 'puddle') {
    flat(g, rrect(3.2, 2.0, 0.95), 0, 0.058, 0, basic(P.blue, { alpha: 0.95 }));
    flat(g, new THREE.RingGeometry(0.55, 0.63, 32), -0.2, 0.066, 0.1, basic(P.white, { alpha: 0.75 }));
    flat(g, new THREE.RingGeometry(0.95, 1.02, 32), -0.2, 0.066, 0.1, basic(P.white, { alpha: 0.45 }));
    ball(g, 0.16, 0.7, 0.16, -0.3, toon(P.blue), { cast: false });
  }
}

function roundTree(p, x, z, s, P, R) {
  const g = new THREE.Group(); g.position.set(x, 0, z); g.scale.setScalar(s); p.add(g);
  cyl(g, 0.17, 0.24, 1.8, 0, 0.9, 0, toon(P.trunk), { seg: 8 });
  ico(g, 1.35, 0, 2.75, 0, toon(P.leaf[0], { flat: true }), { rot: [0, R() * 6, 0] });
  ico(g, 1.0, 0.85, 2.2, 0.25, toon(P.leaf[1], { flat: true }));
  ico(g, 0.95, -0.7, 2.35, -0.3, toon(P.leaf[2], { flat: true }));
}
function pineTree(p, x, z, s, P) {
  const g = new THREE.Group(); g.position.set(x, 0, z); g.scale.setScalar(s); p.add(g);
  cyl(g, 0.13, 0.18, 1.0, 0, 0.5, 0, toon(P.trunk), { seg: 8 });
  cone3(g, 1.2, 1.6, 1.7, P.leaf[1]); cone3(g, 0.95, 1.4, 2.6, P.leaf[1]); cone3(g, 0.65, 1.2, 3.4, P.leaf[0]);
}
function cone3(g, r, h, y, c) {
  add(g, new THREE.ConeGeometry(r, h, 8), toon(c, { flat: true }), 0, y, 0);
}

function scenery(scene, cam, P, night, R) {
  for (let i = 0; i < 66; i++) plane(scene, 200, 4, 0, -0.03, 8 - i * 4, toon(i % 2 ? P.grassB : P.grassA));
  box(scene, 4.3, 0.07, 264, 0, -0.005, -120, toon(P.curb), { cast: false });
  box(scene, 3.6, 0.09, 264, 0, 0, -120, toon(P.road), { cast: false });
  const lineMat = night ? basic(P.line) : toon(P.line);
  for (const x of [-1.72, 1.72]) box(scene, 0.16, 0.1, 264, x, 0.004, -120, lineMat, { cast: false });
  const chev = night ? basic(X('#FF3DBB')) : basic(P.white, { alpha: 0.85 });
  for (let k = 0; k < 30; k++) for (const s of [-1, 1])
    box(scene, 0.16, 0.02, 1.25, s * 0.36, 0.05, -k * 8, chev, { rot: [0, s * deg(31), 0], cast: false });
  // 树：等距节奏，两侧交错
  for (let i = 0; i < 17; i++) for (const side of [-1, 1]) {
    const z = 3 - i * 7 - (side > 0 ? 3.5 : 0) - R() * 1.5, x = side * (4.8 + R() * 1.3), t = (i + (side > 0 ? 1 : 0)) % 4;
    const s = 0.9 + R() * 0.3;
    if (t === 1) pineTree(scene, x, z, s, P);
    else if (t === 3) ico(scene, 0.7, x, 0.45, z, toon(P.leaf[2], { flat: true }), { scale: [1.25, 0.8, 1.05] });
    else roundTree(scene, x, z, s, P, R);
  }
  // 路肩小灌木与石头
  for (let i = 0; i < 26; i++) for (const side of [-1, 1]) {
    const z = 2 - i * 4.6 - R() * 2, x = side * (2.6 + R() * 0.9);
    if (i % 3 === 0) add(scene, new THREE.DodecahedronGeometry(0.32, 0), toon(night ? X('#2A3160') : X('#C9C4B8'), { flat: true }), x, 0.18, z, { scale: [1.2, 0.8, 1], rot: [0, R() * 6, 0] });
    else ico(scene, 0.36, x, 0.24, z, toon(P.leaf[i % 2], { flat: true }), { scale: [1.2, 0.8, 1.05] });
  }
  // 小花（实例化）
  const n = 180, fm = new THREE.InstancedMesh(new THREE.SphereGeometry(0.075, 6, 5), new THREE.MeshBasicMaterial({ fog: true }), n);
  const cols = night ? [X('#22E3FF'), X('#FF3DBB'), X('#FFD23F')] : [X('#FFFFFF'), X('#FF8FB8'), X('#FFE14D')];
  const m4 = new THREE.Matrix4();
  for (let i = 0; i < n; i++) {
    const side = i % 2 ? 1 : -1;
    m4.makeTranslation(side * (2.35 + R() * 2.2), 0.06, 4 - R() * 120);
    fm.setMatrixAt(i, m4); fm.setColorAt(i, cols[i % 3]);
  }
  scene.add(fm);
  // 三层剪影山（不受雾影响，颜色自带空气透视）
  const layers = [[-175, 52, 0.5, 7, 0], [-128, 36, 0.42, 7, 1], [-88, 22, 0.35, 9, 2]];
  for (const [z, r, sy, n2, ci] of layers) for (let i = 0; i < n2; i++) {
    const rr = r * (0.8 + R() * 0.5), x = -150 + i * (300 / (n2 - 1)) + (R() - 0.5) * 20;
    add(scene, new THREE.SphereGeometry(rr, 28, 14), new THREE.MeshBasicMaterial({ color: P.hill[ci], fog: false }),
      x, -rr * sy * 0.35, z, { scale: [1.25, sy, 0.4], cast: false, receive: false });
  }
  // 扁底云
  const cm = new THREE.MeshBasicMaterial({ color: night ? X('#2A2F6E') : X('#FFFFFF'), fog: false });
  for (const [x, y, z, s] of [[-55, 13, -95, 1.2], [-18, 10.5, -80, 0.9], [28, 14, -100, 1.3], [62, 11, -85, 1.0], [-88, 11, -90, 1.0]]) {
    const cl = new THREE.Group(); cl.position.set(x, y, z); cl.scale.setScalar(s); scene.add(cl);
    for (const [cx, cy, r] of [[0, 0, 3.4], [3.2, -0.5, 2.5], [-3.0, -0.6, 2.3], [1.4, 1.3, 2.2]])
      add(cl, new THREE.SphereGeometry(r, 20, 12), cm, cx, cy, 0, { scale: [1, 0.72, 0.6], cast: false, receive: false });
  }
  if (night) {
    const pos = new Float32Array(260 * 3);
    for (let i = 0; i < 260; i++) {
      const a = R() * PI * 2, e = 0.06 + R() * 0.9;
      pos[i * 3] = Math.cos(a) * Math.cos(e) * 480; pos[i * 3 + 1] = Math.sin(e) * 480; pos[i * 3 + 2] = Math.sin(a) * Math.cos(e) * 480;
    }
    const geo = new THREE.BufferGeometry(); geo.setAttribute('position', new THREE.BufferAttribute(pos, 3));
    const pts = new THREE.Points(geo, new THREE.PointsMaterial({ color: 0xffffff, size: 2.2, sizeAttenuation: false, fog: false }));
    pts.position.copy(cam.position); scene.add(pts);
  }
}

export function buildDay(night = false) {
  const P = night ? NIGHT : DAY;
  const scene = new THREE.Scene(), cam = makeCamera(), R = rng(21);
  scene.fog = new THREE.Fog(P.fogc, P.fog[0], P.fog[1]);
  sky(scene, cam, { top: P.top, mid: P.mid, hor: P.hor, gnd: P.gnd, sunCol: P.sunCol });
  lights(scene, { sun: P.sun, sunI: P.sunI, amb: P.amb, ambI: P.ambI,
    fill: night ? X('#8FA8FF') : X('#FFFFFF'), fillI: night ? 0.25 : 0.2 });
  scenery(scene, cam, P, night, R);
  const obs = [['bar', -5.5], ['star_left', -24.5], ['brick', -43.5], ['beam', -62.5], ['puddle', -81.5], ['star_right', -100.5]];
  for (const [k, z] of obs) obstacle(scene, k, z, P, night);
  blobShadow(scene, 0, 2.4, 1.3, 1.5, night ? 0.35 : 0.45);
  const ringC = night ? X('#7FD4FF') : P.p1;
  flat(scene, new THREE.RingGeometry(0.52, 0.66, 48), 0, 0.057, 2.4, basic(ringC, { alpha: 0.95 }));
  character(scene, 2.4, { top: P.p1, hair: X('#3B2A20'), band: X('#FFFFFF'), pants: X('#2B3A67'), shoes: X('#FFFFFF'),
    skin: X('#FFD3B0'), pack: X('#FFFFFF'), emblem: P.gold, outline: night ? 0.032 : 0.022,
    outlineColor: night ? X('#9FDCFF') : X('#26305E') });
  return { scene, cam, overlay: (ov) => hudDay(ov, cam, P, night, obs) };
}
