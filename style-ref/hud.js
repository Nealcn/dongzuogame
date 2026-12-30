// 方向 A/B 的 HUD 与障碍单字徽章
import { W, css, proj, pxPerM, svgText } from './core.js';

const BADGE = { bar: ['蹲', 'red'], brick: ['拳', 'purple'], star_left: ['左', 'gold'], star_right: ['右', 'gold'],
  mudpit: ['跳', 'orange'], beam: ['衡', 'teal'], puddle: ['抬', 'blue'] };
const BADGE_POS = { bar: [0, 2.95], brick: [0, 2.6], star_left: [-1.05, 3.5], star_right: [1.05, 3.5],
  mudpit: [0, 1.45], beam: [0, 1.8], puddle: [0, 1.25] };

const star = (s) => `<svg width="${s}" height="${s}" viewBox="0 0 24 24"><path d="M12 2.5l2.9 6.1 6.6.9-4.8 4.6 1.2 6.6L12 17.6 6.1 20.7l1.2-6.6L2.5 9.5l6.6-.9z" fill="#FFC21A" stroke="#E09A00" stroke-width="1.2" stroke-linejoin="round"/></svg>`;
const heart = (s) => `<svg width="${s}" height="${s}" viewBox="0 0 24 24"><path d="M12 20.5s-7.5-4.6-9.3-9.3C1.5 7.6 3.6 4.5 6.8 4.5c2 0 3.6 1 5.2 2.9 1.6-1.9 3.2-2.9 5.2-2.9 3.2 0 5.3 3.1 4.1 6.7-1.8 4.7-9.3 9.3-9.3 9.3z" fill="#FF4D6A"/></svg>`;
const skel = (bg, bone) => `<svg viewBox="0 0 300 170" width="300" height="170">
  <rect width="300" height="170" fill="${bg}"/>
  <g stroke-linecap="round" stroke-width="7" fill="none" stroke="${bone}">
    <path d="M150 58 L150 112"/><path d="M122 68 L178 68"/>
    <path d="M122 68 L106 98 L114 126"/><path d="M178 68 L198 62 L214 38"/>
    <path d="M150 112 L134 140 L128 162"/><path d="M150 112 L168 138 L176 162"/>
  </g>
  <circle cx="150" cy="38" r="17" fill="${bone}"/>
</svg>`;

export function hudDay(ov, cam, P, night, obs) {
  const card = night ? 'rgba(12,16,48,.80)' : 'rgba(255,255,255,.96)';
  const ink = night ? '#FFFFFF' : '#1F2A44', sub = night ? '#B8C4FF' : '#5B6785';
  const shadow = night ? '0 10px 30px rgba(0,0,0,.45)' : '0 10px 28px rgba(20,40,90,.22)';
  const red = css(P.red);
  const glow = night ? `box-shadow:0 0 22px ${red},0 8px 24px rgba(0,0,0,.4)` : `box-shadow:0 10px 26px ${red}66`;
  ov.innerHTML = `
  <div style="position:absolute;inset:0;background:radial-gradient(ellipse at 50% 55%, rgba(0,0,0,0) 60%, rgba(${night ? '0,0,20' : '20,30,80'},.24) 100%)"></div>
  <div style="position:absolute;left:36px;top:34px;background:${card};border-radius:30px;padding:14px 30px 16px;box-shadow:${shadow};display:flex;flex-direction:column;gap:4px">
    <div style="display:flex;align-items:center;gap:10px">${star(60)}<span style="font-size:78px;font-weight:900;color:${ink};line-height:1">128</span></div>
    <div style="display:flex;align-items:center;gap:12px">${heart(36).repeat(3)}
      <span style="font-size:30px;font-weight:700;color:${sub};margin-left:6px">86 m</span>
      <span style="font-size:28px;font-weight:900;color:#1F2A44;background:#FFD43B;border-radius:20px;padding:2px 14px">连击 ×3</span></div>
  </div>
  <div style="position:absolute;left:50%;top:34px;transform:translateX(-50%);display:flex;align-items:center;gap:14px;background:${red};border:6px solid #fff;border-radius:50px;padding:7px 34px 7px 9px;${glow}">
    <div style="width:74px;height:74px;border-radius:50%;background:#fff;color:${red};font-size:48px;font-weight:900;display:flex;align-items:center;justify-content:center">蹲</div>
    <span style="font-size:52px;font-weight:900;color:#fff;letter-spacing:3px">下蹲</span>
  </div>
  <div style="position:absolute;right:36px;top:34px;display:flex;flex-direction:column;align-items:flex-end;gap:12px">
    <div style="background:${card};border-radius:22px;padding:6px 18px;font-size:24px;font-weight:700;color:${ink};display:flex;align-items:center;gap:8px;box-shadow:${shadow}"><span style="width:14px;height:14px;border-radius:50%;background:#22C55E"></span>摄像头已连接</div>
    <div style="width:300px;height:170px;border-radius:22px;border:5px solid #fff;overflow:hidden;box-shadow:${shadow}">${skel(night ? '#0B1030' : '#1E3A52', night ? '#9FE8FF' : '#8CF2C8')}</div>
  </div>
  <div style="position:absolute;right:24px;bottom:20px;background:rgba(0,0,0,.45);color:#fff;font-size:20px;padding:4px 14px;border-radius:14px">方向示意 · 非实机画面</div>`;
  obs.slice(0, 1).forEach(([k, z], i) => {   // 只给最近一个障碍挂徽章，远的靠地面色垫和形状
    const [ch, ck] = BADGE[k], [x, y] = BADGE_POS[k], [sx, sy] = proj(cam, x, y, z), d = pxPerM(cam, x, y, z) * 0.7;
    if (d < 14) return;
    const col = css(P[ck]), b = document.createElement('div');
    b.style.cssText = `position:absolute;left:${sx - d / 2}px;top:${sy - d / 2}px;width:${d}px;height:${d}px;border-radius:50%;`
      + `background:${col};border:${Math.max(2, d * 0.09)}px solid #fff;font-size:${d * 0.56}px;font-weight:900;color:#fff;`
      + `display:flex;align-items:center;justify-content:center;box-shadow:0 ${d * 0.06}px ${d * 0.14}px rgba(20,30,80,.35)`
      + (night ? `,0 0 ${d * 0.3}px ${col}` : '') + `;opacity:${i ? 0.6 : 1}`;
    b.textContent = ch; ov.appendChild(b);
  });
  svgText(ov, W / 2 + 330, 470, '+105', 92, '#FFFFFF', css(P.orange), 16);
}
