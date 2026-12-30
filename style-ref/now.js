// 现状还原：色彩、机位、障碍尺寸、HUD 位置取自 runner3d.gd / rhythm 无关；角色与场景资产为示意
import * as THREE from 'https://cdn.jsdelivr.net/npm/three@0.160.0/build/three.module.js';
import { W, C, css, deg, PI, rng, toon, basic, add, box, cyl, ball, cone, plane, ico, sky, lights,
  makeCamera, character, blobShadow, proj, pxPerM, svgText } from './core.js';

const LABELS = { mudpit: '跳过泥坑！', bar: '下蹲！', star_left: '左手摘星！', star_right: '右手摘星！',
  brick: '出拳！', beam: '单脚平衡！', puddle: '高抬腿过水洼！' };
const KIND_COLORS = { mudpit: C(0.80, 0.48, 0.22), bar: C(1.0, 0.42, 0.36), star_left: C(1.0, 0.8, 0.2),
  star_right: C(1.0, 0.8, 0.2), brick: C(1.0, 0.58, 0.22), beam: C(0.3, 0.9, 0.85), puddle: C(0.35, 0.70, 1.0) };
const LABEL_POS = { mudpit: [0, 1.05], puddle: [0, 0.95], bar: [0, 2.62], brick: [0, 2.48], beam: [0, 1.3],
  star_left: [-1.05, 3.45], star_right: [1.05, 3.45] };
const OUT = C(0.2, 0.17, 0.22);
const OL = (w) => ({ outline: w, outlineColor: OUT });

function obstacle(scene, kind, z) {
  const g = new THREE.Group(); g.position.z = z; scene.add(g);
  if (kind === 'bar') {
    cyl(g, 0.13, 0.13, 3.0, 0, 1.72, 0, toon(C(0.9, 0.26, 0.22)), { rot: [0, 0, PI / 2], ...OL(0.02) });
    for (let j = 0; j < 4; j++) cyl(g, 0.145, 0.145, 0.32, -1.05 + j * 0.7, 1.72, 0, toon(C(0.97, 0.95, 0.9)), { rot: [0, 0, PI / 2], ...OL(0.015) });
    for (const x of [-1.42, 1.42]) cyl(g, 0.09, 0.09, 1.85, x, 0.92, 0, toon(C(0.5, 0.36, 0.24)), OL(0.015));
  } else if (kind === 'brick') {
    box(g, 2.5, 1.95, 0.42, 0, 0.98, 0, toon(C(0.9, 0.48, 0.2)), OL(0.025));
    for (let r = 0; r < 4; r++) box(g, 2.52, 0.09, 0.44, 0, 0.28 + r * 0.48, 0, toon(C(0.72, 0.34, 0.14)), { cast: false });
    for (let r = 0; r < 4; r++) for (let c = 0; c < 3; c++)
      box(g, 0.09, 0.4, 0.44, -0.82 + c * 0.82 + (r % 2 ? 0.41 : 0), 0.52 + r * 0.48, 0, toon(C(0.72, 0.34, 0.14)), { cast: false });
    cyl(g, 0.34, 0.34, 0.06, 0, 1.05, 0.24, toon(C(0.97, 0.9, 0.75)), { rot: [PI / 2, 0, 0], cast: false });
    cyl(g, 0.16, 0.16, 0.07, 0, 1.05, 0.245, toon(C(0.95, 0.42, 0.16)), { rot: [PI / 2, 0, 0], cast: false });
  } else if (kind === 'star_left' || kind === 'star_right') {
    const st = new THREE.Group(); st.position.set(kind === 'star_left' ? -1.05 : 1.05, 2.35, 0); g.add(st);
    const m = toon(C(0.99, 0.8, 0.18), { emissive: C(1.0, 0.75, 0.15), ei: 0.45 });
    ball(st, 0.42, 0, 0, 0, m, { scale: [1, 1, 0.4], ...OL(0.02) });
    for (let j = 0; j < 5; j++) {
      const a = -PI / 2 + j * PI * 2 / 5;
      cone(st, 0.2, 0.62, Math.cos(a) * 0.52, Math.sin(a) * 0.52, 0, m, { rot: [0, 0, a - PI / 2], scale: [1, 1, 0.4], ...OL(0.02) });
    }
  } else if (kind === 'mudpit') {
    cyl(g, 1.55, 1.55, 0.09, 0, 0.05, 0, toon(C(0.36, 0.24, 0.14)), { scale: [1.25, 1, 1.05], cast: false });
    cyl(g, 1.15, 1.15, 0.1, 0.15, 0.06, 0.1, toon(C(0.45, 0.32, 0.18)), { scale: [1.2, 1, 0.95], cast: false });
    const R = rng(11);
    for (let j = 0; j < 7; j++) ball(g, 0.09 + R() * 0.11, -1.4 + R() * 2.8, 0.1, -1.1 + R() * 2.2, toon(C(0.55, 0.4, 0.24)), { cast: false });
    for (let j = 0; j < 10; j++) { const a = j * PI * 2 / 10; ball(g, 0.16, Math.cos(a) * 1.95, 0.08, Math.sin(a) * 1.6, toon(C(0.5, 0.42, 0.34)), OL(0.015)); }
    add(g, new THREE.TorusGeometry(2.13, 0.11, 6, 20), basic(C(0.4, 0.68, 0.98), { alpha: 0.5 }), 0, 0.09, 0, { rot: [PI / 2, 0, 0], cast: false });
    cone(g, 0.1, 0.24, 0, 0.78, 0, toon(KIND_COLORS.mudpit), { rot: [PI, 0, 0], cast: false });
  } else if (kind === 'beam') {
    box(g, 0.55, 0.14, 4.6, 0, 0.62, 0, toon(C(0.2, 0.72, 0.68)), OL(0.02));
    for (const zz of [-1.9, 1.9]) box(g, 0.7, 0.55, 0.5, 0, 0.28, zz, toon(C(0.16, 0.56, 0.54)), OL(0.02));
    box(g, 3.2, 0.06, 5.2, 0, 0.05, 0, basic(C(0.3, 0.62, 0.88), { alpha: 0.75 }), { cast: false });
  } else if (kind === 'puddle') {
    cyl(g, 1.35, 1.35, 0.07, 0, 0.05, 0, basic(C(0.3, 0.62, 0.95), { alpha: 0.82 }), { scale: [1.15, 1, 0.72], cast: false });
    cyl(g, 0.7, 0.7, 0.08, -0.35, 0.06, 0.15, toon(C(0.62, 0.84, 0.96)), { scale: [1.2, 1, 0.6], cast: false });
    cone(g, 0.1, 0.24, 0, 0.7, 0, toon(KIND_COLORS.puddle), { rot: [PI, 0, 0], cast: false });
  }
}

function props(scene, R) {
  const leaf = [C(0.35, 0.63, 0.33), C(0.25, 0.5, 0.31), C(0.41, 0.65, 0.37)], bark = C(0.64, 0.46, 0.32);
  for (let i = 0; i < 30; i++) for (const side of [-1, 1]) {
    const kind = (i + (side < 0 ? 0 : 2)) % 5;
    const x = side * (kind === 3 ? 7.5 + R() * 3 : 3.1 + R() * 2.1);
    const tr = new THREE.Group(); tr.position.set(x, 0, 4 - i * 5.6 - R() * 2.5); scene.add(tr);
    const s = 0.9 + R() * 0.25;
    if (kind === 0) {
      cyl(tr, 0.15, 0.2, 1.7 * s, 0, 0.85 * s, 0, toon(bark), { seg: 8 });
      ico(tr, 1.25 * s, 0, 2.5 * s, 0, toon(leaf[0], { flat: true }), { rot: [0, R() * 6, 0] });
      ico(tr, 0.95 * s, 0.75 * s, 2.05 * s, 0.2, toon(leaf[1], { flat: true }));
      ico(tr, 0.9 * s, -0.65 * s, 2.2 * s, -0.3, toon(leaf[2], { flat: true }));
    } else if (kind === 1) {
      cyl(tr, 0.12, 0.17, 1.0 * s, 0, 0.5 * s, 0, toon(bark), { seg: 8 });
      cone(tr, 1.15 * s, 1.5 * s, 0, 1.6 * s, 0, toon(leaf[1], { flat: true }), { seg: 8 });
      cone(tr, 0.9 * s, 1.3 * s, 0, 2.4 * s, 0, toon(leaf[1], { flat: true }), { seg: 8 });
      cone(tr, 0.62 * s, 1.1 * s, 0, 3.1 * s, 0, toon(leaf[0], { flat: true }), { seg: 8 });
    } else if (kind === 2) {
      ico(tr, 0.62, 0, 0.42, 0, toon(leaf[0], { flat: true }), { scale: [1.25, 0.8, 1.05] });
      ball(tr, 0.1, 0.9, 0.2, 0.4, toon(C(0.98, 0.8, 0.3)), { cast: false });
      cyl(tr, 0.05, 0.06, 0.2, 0.8, 0.1, -0.8, toon(C(0.95, 0.9, 0.82)), { seg: 8, cast: false });
      ball(tr, 0.13, 0.8, 0.22, -0.8, toon(C(0.85, 0.25, 0.2)), { scale: [1, 0.6, 1], cast: false });
    } else if (kind === 3) {
      const h = new THREE.Group(); h.rotation.y = side < 0 ? PI / 2 : -PI / 2; tr.add(h);
      box(h, 4.2, 2.6, 3.4, 0, 1.3, 0, toon(C(0.93, 0.87, 0.74)));
      cyl(h, 0, 3.3, 1.7, 0, 3.45, 0, toon(C(0.78, 0.36, 0.3), { flat: true }), { seg: 4, rot: [0, PI / 4, 0], scale: [1, 1, 0.82] });
      box(h, 0.8, 1.4, 0.1, 0.6, 0.7, 1.72, toon(C(0.5, 0.36, 0.24)), { cast: false });
      box(h, 0.8, 0.7, 0.1, -0.9, 1.6, 1.72, toon(C(0.6, 0.8, 0.95)), { cast: false });
      for (let f = 0; f < 3; f++) box(tr, 0.08, 0.75, 1.45, -side * 2.6, 0.4, -1.5 + f * 1.5, toon(C(0.9, 0.86, 0.78)), { cast: false });
      ico(tr, 0.5, -side * 2.2, 0.35, 1.9, toon(leaf[0], { flat: true }), { scale: [1.2, 0.8, 1] });
    } else {
      add(tr, new THREE.DodecahedronGeometry(0.55, 0), toon(C(0.62, 0.6, 0.58), { flat: true }), 0, 0.3, 0, { scale: [1.2, 0.8, 1], rot: [0, R() * 6, 0] });
      ico(tr, 0.5, 1.1, 0.33, 0.5, toon(leaf[0], { flat: true }), { scale: [1.2, 0.8, 1] });
    }
  }
}

export function buildNow() {
  const scene = new THREE.Scene(), cam = makeCamera(), R = rng(7);
  scene.fog = new THREE.Fog(C(0.74, 0.85, 0.92), 42, 105);
  sky(scene, cam, { top: C(0.34, 0.57, 0.81), mid: C(0.56, 0.73, 0.88), hor: C(0.74, 0.85, 0.92), gnd: C(0.34, 0.52, 0.34) });
  lights(scene, { sun: C(1.0, 0.96, 0.89), sunI: 0.68, amb: C(0.62, 0.68, 1.0), ambI: 0.12, fill: C(1.0, 0.94, 0.86), fillI: 0.12 });
  plane(scene, 140, 180, 0, -0.03, -70, toon(C(0.37, 0.61, 0.35)));
  for (let i = 0; i < 42; i++) {
    const z = 6 - i * 4, c = i % 2 ? [0.72, 0.59, 0.44] : [0.78, 0.66, 0.5];
    box(scene, 3.4, 0.09, 4, 0, 0, z, toon(C(...c)), { cast: false });
    for (const x of [-1.78, 1.78]) box(scene, 0.18, 0.1, 4, x, 0.005, z, toon(C(0.88, 0.86, 0.8)), { cast: false });
    if (i % 2 === 0) box(scene, 0.16, 0.1, 1.6, 0, 0.01, z, toon(C(0.9, 0.88, 0.82)), { cast: false });
  }
  props(scene, R);
  for (let i = 0; i < 8; i++) cone(scene, 15 + R() * 10, 11 + R() * 8, -62 + i * 18, 4.5, -105, toon(C(0.4, 0.56, 0.66)), { seg: 24, cast: false });
  for (let i = 0; i < 7; i++) {
    const cl = new THREE.Group(); cl.position.set(-45 + R() * 90, 14 + R() * 8, -55 - R() * 35); scene.add(cl);
    const m = toon(C(0.86, 0.9, 0.94));
    ball(cl, 2.6, 0, 0, 0, m, { cast: false }); ball(cl, 1.9, 2.4, -0.4, 0, m, { cast: false }); ball(cl, 1.7, -2.3, -0.5, 0, m, { cast: false });
  }
  const obs = [['bar', -5.5], ['star_left', -24.5], ['brick', -43.5], ['beam', -62.5], ['puddle', -81.5], ['star_right', -100.5]];
  for (const [k, z] of obs) obstacle(scene, k, z);
  blobShadow(scene, 0, 2.4, 1.15, 1.3, 0.5);
  character(scene, 2.4, { top: C(0.30, 0.44, 0.31), hood: C(0.24, 0.40, 0.28), pants: C(0.38, 0.30, 0.24),
    shoes: C(0.32, 0.22, 0.15), skin: C(0.93, 0.76, 0.62), outline: 0.018, outlineColor: OUT });
  return { scene, cam, filter: 'saturate(0.87) brightness(0.9)', overlay: (ov) => overlayNow(ov, cam, obs) };
}

function overlayNow(ov, cam, obs) {
  const sh = '0 0 9px rgb(13,36,71),2px 2px 0 rgb(13,36,71),-2px 2px 0 rgb(13,36,71),2px -2px 0 rgb(13,36,71),-2px -2px 0 rgb(13,36,71)';
  ov.innerHTML = `
  <div style="position:absolute;left:27px;top:48px;background:rgba(26,66,102,.9);border-radius:24px;border-bottom:7.5px solid rgb(89,158,242);padding:15px 27px;font-weight:700;line-height:1.2">
    <div style="font-size:69px;color:rgb(255,242,199);text-shadow:${sh}">★ 128</div>
    <div style="font-size:39px;color:rgb(252,247,235)">♥♥♥&nbsp;&nbsp;&nbsp;连击 x3</div>
    <div style="font-size:36px;color:rgb(199,219,240)">86m · 道具：无</div>
  </div>
  <div style="position:absolute;right:27px;top:48px;background:rgba(252,245,224,.96);border-radius:21px;border-bottom:7.5px solid rgb(89,158,242);padding:16px 27px;font-size:51px;font-weight:700;color:rgb(191,80,69)">下一个：下蹲！</div>
  <div style="position:absolute;right:24px;bottom:20px;background:rgba(0,0,0,.5);color:#fff;font-size:20px;padding:4px 14px;border-radius:14px">按代码参数还原 · 非实机截图</div>`;
  for (const [k, z] of obs) {
    const [x, y] = LABEL_POS[k], [sx, sy] = proj(cam, x, y, z), fs = pxPerM(cam, x, y, z) * 0.48;
    svgText(ov, sx, sy, LABELS[k], fs, css(KIND_COLORS[k]), 'rgb(20,36,77)', fs * 0.375);
  }
  svgText(ov, W / 2, 492, '+105', 81, 'rgb(255,184,38)', 'rgb(89,51,13)', 30);
}
