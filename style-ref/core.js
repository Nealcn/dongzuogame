// 方向模拟图公共部分：材质、几何辅助、天空、光照、角色、投影
import * as THREE from 'https://cdn.jsdelivr.net/npm/three@0.160.0/build/three.module.js';

export const W = 1920, H = 1080;
export const C = (r, g, b) => new THREE.Color().setRGB(r, g, b, THREE.SRGBColorSpace);
export const X = (h) => new THREE.Color(h);
export const css = (c) => '#' + c.getHexString();
export const deg = THREE.MathUtils.degToRad;
export const PI = Math.PI;

export function rng(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6D2B79F5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// ---------- 材质 ----------
function makeRamp() {
  const n = 64, data = new Uint8Array(n * 4);
  const ss = (a, b, x) => { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); };
  for (let i = 0; i < n; i++) {
    const ndl = -1 + 2 * (i + 0.5) / n;
    // toon.gdshader 的三档色阶
    const band = 0.12 + ss(-0.25, 0.02, ndl) * 0.40 + ss(0.32, 0.55, ndl) * 0.48;
    const v = Math.round(band * 255);
    data[i * 4] = data[i * 4 + 1] = data[i * 4 + 2] = v; data[i * 4 + 3] = 255;
  }
  const t = new THREE.DataTexture(data, n, 1, THREE.RGBAFormat);
  t.minFilter = t.magFilter = THREE.NearestFilter; t.generateMipmaps = false; t.needsUpdate = true;
  return t;
}
let RAMP = null;
const cache = new Map();

export function toon(color, o = {}) {
  const k = 't|' + color.getHexString() + '|' + (o.flat ? 1 : 0) + (o.fog === false ? 1 : 0)
    + (o.alpha ?? 1) + (o.emissive ? css(o.emissive) + (o.ei ?? 0.3) : '');
  if (!cache.has(k)) {
    const p = { color, gradientMap: (RAMP ??= makeRamp()), flatShading: !!o.flat, fog: o.fog !== false };
    if (o.alpha !== undefined) { p.transparent = true; p.opacity = o.alpha; }
    if (o.emissive) { p.emissive = o.emissive; p.emissiveIntensity = o.ei ?? 0.3; }
    cache.set(k, new THREE.MeshToonMaterial(p));
  }
  return cache.get(k);
}

export function basic(color, o = {}) {
  const k = 'b|' + color.getHexString() + '|' + (o.fog === false ? 1 : 0) + (o.alpha ?? 1) + (o.add ? 1 : 0);
  if (!cache.has(k)) {
    const p = { color, fog: o.fog !== false };
    if (o.alpha !== undefined) { p.transparent = true; p.opacity = o.alpha; p.depthWrite = false; }
    if (o.add) p.blending = THREE.AdditiveBlending;
    cache.set(k, new THREE.MeshBasicMaterial(p));
  }
  return cache.get(k);
}

// 反转外壳描边：视空间沿法线外扩，宽度为世界单位；带雾
const outCache = new Map();
export function outlineMat(w, color) {
  const k = w + '|' + color.getHexString();
  if (!outCache.has(k)) {
    outCache.set(k, new THREE.ShaderMaterial({
      uniforms: THREE.UniformsUtils.merge([THREE.UniformsLib.fog, { uW: { value: w }, uC: { value: color } }]),
      fog: true, side: THREE.BackSide,
      vertexShader: [
        '#include <fog_pars_vertex>',
        'uniform float uW;',
        'void main(){',
        '  vec4 mvPosition = modelViewMatrix * vec4(position, 1.0);',
        '  mvPosition.xyz += normalize(normalMatrix * normal) * uW;',
        '  gl_Position = projectionMatrix * mvPosition;',
        '  #include <fog_vertex>',
        '}'].join('\n'),
      fragmentShader: [
        '#include <fog_pars_fragment>',
        'uniform vec3 uC;',
        'void main(){',
        '  gl_FragColor = vec4(uC, 1.0);',
        '  #include <colorspace_fragment>',
        '  #include <fog_fragment>',
        '}'].join('\n'),
    }));
  }
  return outCache.get(k);
}

// 硬边模型按位置焊接法线，描边在棱角处连续
export function smoothGeo(geo) {
  const g = geo.clone();
  const pos = g.attributes.position, nor = g.attributes.normal;
  const map = new Map();
  for (let i = 0; i < pos.count; i++) {
    const k = pos.getX(i).toFixed(4) + ',' + pos.getY(i).toFixed(4) + ',' + pos.getZ(i).toFixed(4);
    if (!map.has(k)) map.set(k, []);
    map.get(k).push(i);
  }
  const out = new Float32Array(pos.count * 3);
  for (const idxs of map.values()) {
    let x = 0, y = 0, z = 0;
    for (const i of idxs) { x += nor.getX(i); y += nor.getY(i); z += nor.getZ(i); }
    const l = Math.hypot(x, y, z) || 1;
    for (const i of idxs) { out[i * 3] = x / l; out[i * 3 + 1] = y / l; out[i * 3 + 2] = z / l; }
  }
  g.setAttribute('normal', new THREE.BufferAttribute(out, 3));
  return g;
}

export function add(parent, geo, mat, x = 0, y = 0, z = 0, o = {}) {
  const m = new THREE.Mesh(geo, mat);
  m.position.set(x, y, z);
  if (o.rot) m.rotation.set(o.rot[0], o.rot[1], o.rot[2]);
  if (o.scale) m.scale.set(o.scale[0], o.scale[1], o.scale[2]);
  m.castShadow = o.cast !== false; m.receiveShadow = o.receive !== false;
  parent.add(m);
  if (o.outline) {
    const om = new THREE.Mesh(smoothGeo(geo), outlineMat(o.outline, o.outlineColor ?? X('#2a2550')));
    om.castShadow = false; om.receiveShadow = false; m.add(om);
  }
  return m;
}
export const box = (p, sx, sy, sz, x, y, z, m, o) => add(p, new THREE.BoxGeometry(sx, sy, sz), m, x, y, z, o);
export const cyl = (p, rt, rb, h, x, y, z, m, o = {}) =>
  add(p, new THREE.CylinderGeometry(rt, rb, h, o.seg ?? 20), m, x, y, z, o);
export const ball = (p, r, x, y, z, m, o) => add(p, new THREE.SphereGeometry(r, 20, 14), m, x, y, z, o);
export const cone = (p, r, h, x, y, z, m, o = {}) =>
  add(p, new THREE.ConeGeometry(r, h, o.seg ?? 20), m, x, y, z, o);
export const plane = (p, sx, sz, x, y, z, m, o = {}) =>
  add(p, new THREE.PlaneGeometry(sx, sz), m, x, y, z, { rot: [-PI / 2, 0, 0], cast: false, ...o });
export const ico = (p, r, x, y, z, m, o) => add(p, new THREE.IcosahedronGeometry(r, 1), m, x, y, z, o);

export function rrect(w, d, r) {
  const s = new THREE.Shape(), x = -w / 2, y = -d / 2;
  s.moveTo(x + r, y); s.lineTo(x + w - r, y); s.quadraticCurveTo(x + w, y, x + w, y + r);
  s.lineTo(x + w, y + d - r); s.quadraticCurveTo(x + w, y + d, x + w - r, y + d);
  s.lineTo(x + r, y + d); s.quadraticCurveTo(x, y + d, x, y + d - r);
  s.lineTo(x, y + r); s.quadraticCurveTo(x, y, x + r, y);
  return new THREE.ShapeGeometry(s, 8);
}
export const flat = (p, geo, x, y, z, m) => add(p, geo, m, x, y, z, { rot: [-PI / 2, 0, 0], cast: false });

let haloTex = null;
export function halo(parent, color, size, x, y, z, opacity = 0.8) {
  if (!haloTex) {
    const c = document.createElement('canvas'); c.width = c.height = 128;
    const g = c.getContext('2d'), gr = g.createRadialGradient(64, 64, 0, 64, 64, 64);
    gr.addColorStop(0, 'rgba(255,255,255,1)'); gr.addColorStop(0.35, 'rgba(255,255,255,0.45)');
    gr.addColorStop(1, 'rgba(255,255,255,0)');
    g.fillStyle = gr; g.fillRect(0, 0, 128, 128);
    haloTex = new THREE.CanvasTexture(c); haloTex.colorSpace = THREE.SRGBColorSpace;
  }
  const s = new THREE.Sprite(new THREE.SpriteMaterial({
    map: haloTex, color, transparent: true, opacity, blending: THREE.AdditiveBlending, depthWrite: false, fog: false }));
  s.scale.set(size, size, 1); s.position.set(x, y, z); parent.add(s);
  return s;
}

export function blobShadow(parent, x, z, sx, sz, alpha = 0.5) {
  const c = document.createElement('canvas'); c.width = c.height = 128;
  const g = c.getContext('2d'), gr = g.createRadialGradient(64, 64, 0, 64, 64, 64);
  gr.addColorStop(0, 'rgba(10,8,30,1)'); gr.addColorStop(1, 'rgba(10,8,30,0)');
  g.fillStyle = gr; g.fillRect(0, 0, 128, 128);
  const t = new THREE.CanvasTexture(c);
  const m = new THREE.MeshBasicMaterial({ map: t, transparent: true, opacity: alpha, depthWrite: false });
  return plane(parent, sx, sz, x, 0.056, z, m);
}

// ---------- 天空 / 光照 / 相机 ----------
export function sky(scene, cam, o) {
  const mat = new THREE.ShaderMaterial({
    uniforms: {
      uTop: { value: o.top }, uMid: { value: o.mid }, uHor: { value: o.hor }, uGnd: { value: o.gnd },
      uSun: { value: o.sunDir ?? new THREE.Vector3(0.3, 0.12, -1) }, uSunCol: { value: o.sunCol ?? X('#000000') },
    },
    vertexShader: 'varying vec3 vDir;\nvoid main(){ vDir = position; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }',
    fragmentShader: [
      'uniform vec3 uTop, uMid, uHor, uGnd, uSun, uSunCol; varying vec3 vDir;',
      'void main(){',
      '  vec3 d = normalize(vDir); float t = d.y;',
      '  vec3 c = mix(uHor, uMid, smoothstep(0.0, 0.2, t));',
      '  c = mix(c, uTop, smoothstep(0.12, 0.7, t));',
      '  c = mix(c, uGnd, smoothstep(0.0, 0.25, -t));',
      '  float s = max(dot(d, normalize(uSun)), 0.0);',
      '  c += uSunCol * (pow(s, 90.0) * 0.55 + pow(s, 10.0) * 0.22);',
      '  gl_FragColor = vec4(c, 1.0);',
      '  #include <colorspace_fragment>',
      '}'].join('\n'),
    side: THREE.BackSide, depthWrite: false, fog: false,
  });
  const m = new THREE.Mesh(new THREE.SphereGeometry(500, 32, 16), mat);
  m.position.copy(cam.position); m.renderOrder = -10; scene.add(m);
  return m;
}

export function lights(scene, o) {
  const d = o.dir ?? [0.326, -0.788, -0.522]; // runner3d.gd 太阳方向
  scene.add(new THREE.AmbientLight(o.amb, o.ambI * PI));
  const sun = new THREE.DirectionalLight(o.sun, o.sunI * PI);
  sun.position.set(-d[0] * 70, -d[1] * 70, -d[2] * 70 - 12);
  sun.target.position.set(0, 0, -12);
  sun.castShadow = true; sun.shadow.mapSize.set(4096, 4096);
  const c = sun.shadow.camera; c.left = -45; c.right = 45; c.top = 45; c.bottom = -45; c.near = 1; c.far = 220;
  sun.shadow.bias = -0.0004; sun.shadow.normalBias = 0.03;
  scene.add(sun); scene.add(sun.target);
  if (o.fill) {
    const f = new THREE.DirectionalLight(o.fill, o.fillI * PI);
    f.position.set(-1.1, 2.0, 3.9); f.target.position.set(0, 0.9, 2.4);
    scene.add(f); scene.add(f.target);
  }
  return sun;
}

export function makeCamera(fov = 58) {
  const c = new THREE.PerspectiveCamera(fov, W / H, 0.2, 1500);
  c.position.set(0, 2.45, 5.15); c.rotation.x = deg(-14); // runner3d.gd _cam_play_pos
  c.updateProjectionMatrix(); c.updateMatrixWorld(true);
  return c;
}

export function render(b, canvas) {
  const r = new THREE.WebGLRenderer({ canvas, antialias: true });
  r.setPixelRatio(1); r.setSize(W, H, false);
  r.outputColorSpace = THREE.SRGBColorSpace; r.toneMapping = THREE.NoToneMapping;
  r.shadowMap.enabled = true; r.shadowMap.type = THREE.PCFSoftShadowMap;
  if (b.filter) canvas.style.filter = b.filter;
  r.render(b.scene, b.cam); r.render(b.scene, b.cam);
  return r;
}

export function proj(cam, x, y, z) {
  const v = new THREE.Vector3(x, y, z).project(cam);
  return [(v.x * 0.5 + 0.5) * W, (-v.y * 0.5 + 0.5) * H];
}
export function pxPerM(cam, x, y, z) {
  const a = proj(cam, x, y, z), b = proj(cam, x, y + 1, z);
  return Math.hypot(b[0] - a[0], b[1] - a[1]);
}

// SVG 文字（带描边），用于障碍标签和飘字
export function svgText(ov, x, y, text, size, fill, stroke, sw) {
  const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  s.setAttribute('width', W); s.setAttribute('height', H);
  s.style.cssText = 'position:absolute;left:0;top:0;overflow:visible';
  const t = document.createElementNS('http://www.w3.org/2000/svg', 'text');
  t.setAttribute('x', x); t.setAttribute('y', y);
  t.setAttribute('text-anchor', 'middle'); t.setAttribute('dominant-baseline', 'central');
  t.setAttribute('font-size', size); t.setAttribute('font-weight', '700');
  t.setAttribute('fill', fill); t.setAttribute('stroke', stroke);
  t.setAttribute('stroke-width', sw); t.setAttribute('stroke-linejoin', 'round');
  t.setAttribute('paint-order', 'stroke');
  t.textContent = text; s.appendChild(t); ov.appendChild(s);
  return t;
}

export function starGeo(R, r, depth) {
  const s = new THREE.Shape();
  for (let i = 0; i < 10; i++) {
    const a = PI / 2 + i * PI / 5, q = i % 2 ? r : R;
    if (i) s.lineTo(Math.cos(a) * q, Math.sin(a) * q); else s.moveTo(Math.cos(a) * q, Math.sin(a) * q);
  }
  s.closePath();
  const g = new THREE.ExtrudeGeometry(s, { depth, bevelEnabled: false });
  g.translate(0, 0, -depth / 2);
  return g;
}

// ---------- 角色（背影跑姿，3 头身示意） ----------
export function character(parent, z, o) {
  const g = new THREE.Group(); g.position.set(0, 0.03, z); g.scale.setScalar(o.scale ?? 1.04); parent.add(g);
  const ol = { outline: o.outline, outlineColor: o.outlineColor };
  const body = new THREE.Group(); body.position.y = 0.56; body.rotation.x = deg(-9); g.add(body);
  add(body, new THREE.CapsuleGeometry(0.2, 0.16, 6, 16), toon(o.top), 0, 0.25, 0, { ...ol, scale: [1.25, 1, 0.92] });
  if (o.pack) box(body, 0.36, 0.34, 0.16, 0, 0.27, 0.2, toon(o.pack), ol);
  const head = new THREE.Group(); head.position.set(0, 0.70, 0); head.rotation.x = deg(8); body.add(head);
  add(head, new THREE.SphereGeometry(0.245, 24, 16), toon(o.skin), 0, 0, 0, ol);
  if (o.hood) {
    add(head, new THREE.SphereGeometry(0.27, 24, 16, 0, PI * 2, 0, PI * 0.6), toon(o.hood), 0, 0.015, 0.02, { ...ol, rot: [deg(22), 0, 0] });
  } else {
    // 头发 + 耳朵 + 头带 + 小辫
    add(head, new THREE.SphereGeometry(0.262, 24, 16, 0, PI * 2, 0, PI * 0.56), toon(o.hair), 0, 0.012, 0.015, { ...ol, rot: [deg(24), 0, 0] });
    for (const x of [-0.245, 0.245]) add(head, new THREE.SphereGeometry(0.055, 10, 8), toon(o.skin), x, -0.02, 0.02, ol);
    add(head, new THREE.TorusGeometry(0.258, 0.03, 8, 28), toon(o.band), 0, 0.05, 0.01, { rot: [deg(78), 0, 0], ...ol });
    add(head, new THREE.SphereGeometry(0.09, 10, 8), toon(o.hair), 0, 0.0, 0.25, { ...ol, scale: [1, 1.3, 1] });
    // 兜帽搭在背后
    add(body, new THREE.SphereGeometry(0.17, 14, 10), toon(o.top.clone().multiplyScalar(0.82)), 0, 0.5, 0.16, { ...ol, scale: [1.35, 0.75, 0.7] });
  }
  if (o.emblem) add(body, starGeo(0.1, 0.045, 0.03), toon(o.emblem), 0, 0.27, 0.285, { cast: false });
  const limb = (par, x, y, L1, L2, r, m1, m2, a1, a2, end) => {
    const j1 = new THREE.Group(); j1.position.set(x, y, 0); j1.rotation.x = a1; par.add(j1);
    add(j1, new THREE.CapsuleGeometry(r, L1, 4, 10), m1, 0, -L1 / 2, 0, ol);
    const j2 = new THREE.Group(); j2.position.y = -L1; j2.rotation.x = a2; j1.add(j2);
    add(j2, new THREE.CapsuleGeometry(r * 0.92, L2, 4, 10), m2, 0, -L2 / 2, 0, ol);
    if (end) add(j2, end.geo, end.mat, 0, -L2 - (end.dy ?? 0), end.dz ?? 0, ol);
  };
  const hand = { geo: new THREE.SphereGeometry(0.085, 12, 8), mat: toon(o.skin), dy: 0.02 };
  const foot = { geo: new THREE.BoxGeometry(0.17, 0.11, 0.3), mat: toon(o.shoes), dy: 0.03, dz: -0.06 };
  limb(body, 0.32, 0.42, 0.2, 0.19, 0.075, toon(o.top), toon(o.skin), deg(42), deg(75), hand);
  limb(body, -0.32, 0.42, 0.2, 0.19, 0.075, toon(o.top), toon(o.skin), deg(-38), deg(70), hand);
  limb(g, 0.12, 0.58, 0.26, 0.26, 0.1, toon(o.pants), toon(o.pants), deg(-22), deg(-78), foot);
  limb(g, -0.12, 0.58, 0.26, 0.26, 0.1, toon(o.pants), toon(o.pants), deg(40), deg(-50), foot);
  return g;
}
