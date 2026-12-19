// Builds assets/fonts/RpcIcons.ttf: the WhatsApp, phone and mail glyphs the
// web panel uses (Ant Design WhatsAppOutlined / PhoneOutlined / MailOutlined,
// drawn on their 1024 grid), as a TrueType icon font for Flutter's Icon widget.
//
//   node tool/rpc_icons/make_font.js
//
// Code points must match lib/core/theme/rpc_icons.dart.

const fs = require('fs');
const path = require('path');

const ICONS = [
  {
    code: 0xe001,
    name: 'whatsapp',
    paths: [
      'M713.5 599.9c-10.9-5.6-65.2-32.2-75.3-35.8-10.1-3.8-17.5-5.6-24.8 5.6-7.4 11.1-28.4 35.8-35 43.3-6.4 7.4-12.9 8.3-23.8 2.8-64.8-32.4-107.3-57.8-150-131.1-11.3-19.5 11.3-18.1 32.4-60.2 3.6-7.4 1.8-13.7-1-19.3-2.8-5.6-24.8-59.8-34-81.9-8.9-21.5-18.1-18.5-24.8-18.9-6.4-.4-13.7-.4-21.1-.4-7.4 0-19.3 2.8-29.4 13.7-10.1 11.1-38.6 37.8-38.6 92s39.5 106.7 44.9 114.1c5.6 7.4 77.7 118.6 188.4 166.5 70 30.2 97.4 32.8 132.4 27.6 21.3-3.2 65.2-26.6 74.3-52.5 9.1-25.8 9.1-47.9 6.4-52.5-2.7-4.9-10.1-7.7-21-13z',
      'M925.2 338.4c-22.6-53.7-55-101.9-96.3-143.3a444.35 444.35 0 00-143.3-96.3C630.6 75.7 572.2 64 512 64h-2c-60.6.3-119.3 12.3-174.5 35.9a445.35 445.35 0 00-142 96.5c-40.9 41.3-73 89.3-95.2 142.8-23 55.4-34.6 114.3-34.3 174.9A449.4 449.4 0 00112 714v152a46 46 0 0046 46h152.1A449.4 449.4 0 00510 960h2.1c59.9 0 118-11.6 172.7-34.3a444.48 444.48 0 00142.8-95.2c41.3-40.9 73.8-88.7 96.5-142 23.6-55.2 35.6-113.9 35.9-174.5.3-60.9-11.5-120-34.8-175.6zm-151.1 438C704 845.8 611 884 512 884h-1.7c-60.3-.3-120.2-15.3-173.1-43.5l-8.4-4.5H188V695.2l-4.5-8.4C155.3 633.9 140.3 574 140 513.7c-.4-99.7 37.7-193.3 107.6-263.8 69.8-70.5 163.1-109.5 262.8-109.9h1.7c50 0 98.5 9.7 144.2 28.9 44.6 18.7 84.6 45.6 119 80 34.3 34.3 61.3 74.4 80 119 19.4 46.2 29.1 95.2 28.9 145.8-.6 99.6-39.7 192.9-110.1 262.7z',
    ],
  },
  {
    code: 0xe002,
    name: 'phone',
    paths: [
      'M877.1 238.7L770.6 132.3c-13-13-30.4-20.3-48.8-20.3s-35.8 7.2-48.8 20.3L558.3 246.8c-13 13-20.3 30.5-20.3 48.9 0 18.5 7.2 35.8 20.3 48.9l89.6 89.7a405.46 405.46 0 01-86.4 127.3c-36.7 36.9-79.6 66-127.2 86.6l-89.6-89.7c-13-13-30.4-20.3-48.8-20.3a68.2 68.2 0 00-48.8 20.3L132.3 673c-13 13-20.3 30.5-20.3 48.9 0 18.5 7.2 35.8 20.3 48.9l106.4 106.4c22.2 22.2 52.8 34.9 84.2 34.9 6.5 0 12.8-.5 19.2-1.6 132.4-21.8 263.8-92.3 369.9-198.3C818 606 888.4 474.6 910.4 342.1c6.3-37.6-6.3-76.3-33.3-103.4zm-37.6 91.5c-19.5 117.9-82.9 235.5-178.4 331s-213 158.9-330.9 178.4c-14.8 2.5-30-2.5-40.8-13.2L184.9 721.9 295.7 611l119.8 120 .9.9 21.6-8a481.29 481.29 0 00285.7-285.8l8-21.6-120.8-120.7 110.8-110.9 104.5 104.5c10.8 10.8 15.8 26 13.3 40.8z',
    ],
  },
  {
    code: 0xe003,
    name: 'mail',
    paths: [
      'M928 160H96c-17.7 0-32 14.3-32 32v640c0 17.7 14.3 32 32 32h832c17.7 0 32-14.3 32-32V192c0-17.7-14.3-32-32-32zm-40 110.8V792H136V270.8l-27.6-21.5 39.3-50.5 42.8 33.3h643.1l42.8-33.3 39.3 50.5-27.7 21.5zM833.6 232L512 482 190.4 232l-42.8-33.3-39.3 50.5 27.6 21.5 341.6 265.6a55.99 55.99 0 0068.7 0L888 270.8l27.6-21.5-39.3-50.5-42.7 33.2z',
    ],
  },
];

const EM = 1024;
// Ant Design draws on a 1024 grid with a 64-unit margin; keeping the margin
// sizes the glyphs like Material icons next to them.
const VIEW = { x: 0, y: 0, size: 1024 };

// ─── SVG path → absolute cubic contours ──────────────────────────────────────

function tokenize(d) {
  const tokens = [];
  let i = 0;
  const num = /^[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?/;
  while (i < d.length) {
    const ch = d[i];
    if (/[MmLlHhVvCcSsQqTtAaZz]/.test(ch)) {
      tokens.push({ cmd: ch });
      i++;
    } else if (/[\s,]/.test(ch)) {
      i++;
    } else {
      const m = d.slice(i).match(num);
      if (!m) throw new Error(`Bad path data at ${i}: ${d.slice(i, i + 20)}`);
      tokens.push({ num: m[0], at: i });
      i += m[0].length;
    }
  }
  return tokens;
}

const ARGS = { m: 2, l: 2, h: 1, v: 1, c: 6, s: 4, q: 4, t: 2, a: 7, z: 0 };

// Reads one arc flag: a single "0" or "1", which may be packed with the next
// number ("0 0196" = flags 0, 1 then 96).
function readArgs(tokens, k, cmd) {
  const lower = cmd.toLowerCase();
  const n = ARGS[lower];
  const out = [];
  while (out.length < n) {
    const t = tokens[k];
    if (!t || t.cmd) throw new Error(`Missing arguments for ${cmd}`);
    if (lower === 'a' && (out.length === 3 || out.length === 4)) {
      const s = t.num;
      out.push(Number(s[0]));
      if (s.length > 1) {
        tokens[k] = { num: s.slice(1) };
        continue;
      }
      k++;
      continue;
    }
    out.push(Number(t.num));
    k++;
  }
  return [out, k];
}

function arcToCubics(x1, y1, rx, ry, phiDeg, fa, fs, x2, y2) {
  if (rx === 0 || ry === 0) return [[x1, y1, x2, y2, x2, y2]];
  const phi = (phiDeg * Math.PI) / 180;
  const cos = Math.cos(phi);
  const sin = Math.sin(phi);
  const dx = (x1 - x2) / 2;
  const dy = (y1 - y2) / 2;
  const x1p = cos * dx + sin * dy;
  const y1p = -sin * dx + cos * dy;
  rx = Math.abs(rx);
  ry = Math.abs(ry);
  const lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry);
  if (lambda > 1) {
    rx *= Math.sqrt(lambda);
    ry *= Math.sqrt(lambda);
  }
  const num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p;
  const den = rx * rx * y1p * y1p + ry * ry * x1p * x1p;
  let coef = Math.sqrt(Math.max(0, num / den));
  if (fa === fs) coef = -coef;
  const cxp = (coef * rx * y1p) / ry;
  const cyp = (-coef * ry * x1p) / rx;
  const cx = cos * cxp - sin * cyp + (x1 + x2) / 2;
  const cy = sin * cxp + cos * cyp + (y1 + y2) / 2;
  const angle = (ux, uy, vx, vy) => {
    const a = Math.atan2(ux * vy - uy * vx, ux * vx + uy * vy);
    return a;
  };
  const t1 = angle(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry);
  let dt = angle((x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry);
  if (!fs && dt > 0) dt -= 2 * Math.PI;
  if (fs && dt < 0) dt += 2 * Math.PI;
  const segments = Math.ceil(Math.abs(dt) / (Math.PI / 2));
  const step = dt / segments;
  const k = (4 / 3) * Math.tan(step / 4);
  const point = (t) => {
    const ex = rx * Math.cos(t);
    const ey = ry * Math.sin(t);
    return [cos * ex - sin * ey + cx, sin * ex + cos * ey + cy];
  };
  const deriv = (t) => {
    const ex = -rx * Math.sin(t);
    const ey = ry * Math.cos(t);
    return [cos * ex - sin * ey, sin * ex + cos * ey];
  };
  const out = [];
  let t = t1;
  for (let i = 0; i < segments; i++) {
    const p0 = point(t);
    const d0 = deriv(t);
    const p3 = i === segments - 1 ? [x2, y2] : point(t + step);
    const d3 = deriv(t + step);
    out.push([p0[0] + k * d0[0], p0[1] + k * d0[1], p3[0] - k * d3[0], p3[1] - k * d3[1], p3[0], p3[1]]);
    t += step;
  }
  return out;
}

// Returns contours: [{start:[x,y], segs:[[c1x,c1y,c2x,c2y,x,y], ...]}].
function parsePath(d) {
  const tokens = tokenize(d);
  const contours = [];
  let cur = null;
  let x = 0;
  let y = 0;
  let sx = 0;
  let sy = 0;
  let lastC = null; // reflected control point for S
  let lastQ = null; // control point for T
  let cmd = null;
  let k = 0;
  const lineTo = (nx, ny) => {
    cur.segs.push([x + (nx - x) / 3, y + (ny - y) / 3, x + (2 * (nx - x)) / 3, y + (2 * (ny - y)) / 3, nx, ny]);
    x = nx;
    y = ny;
  };
  while (k < tokens.length) {
    if (tokens[k].cmd) {
      cmd = tokens[k].cmd;
      k++;
      if (cmd === 'z' || cmd === 'Z') {
        if (cur) {
          if (Math.abs(x - sx) > 1e-6 || Math.abs(y - sy) > 1e-6) lineTo(sx, sy);
          cur.closed = true;
        }
        x = sx;
        y = sy;
        cur = null;
        lastC = lastQ = null;
        continue;
      }
    }
    const rel = cmd === cmd.toLowerCase();
    const [a, next] = readArgs(tokens, k, cmd);
    k = next;
    const ox = rel ? x : 0;
    const oy = rel ? y : 0;
    const lower = cmd.toLowerCase();
    if (lower !== 'm' && !cur) {
      cur = { start: [x, y], segs: [] };
      contours.push(cur);
    }
    switch (lower) {
      case 'm':
        x = a[0] + ox;
        y = a[1] + oy;
        sx = x;
        sy = y;
        cur = { start: [x, y], segs: [] };
        contours.push(cur);
        cmd = rel ? 'l' : 'L';
        lastC = lastQ = null;
        break;
      case 'l':
        lineTo(a[0] + ox, a[1] + oy);
        lastC = lastQ = null;
        break;
      case 'h':
        lineTo(a[0] + ox, y);
        lastC = lastQ = null;
        break;
      case 'v':
        lineTo(x, a[0] + oy);
        lastC = lastQ = null;
        break;
      case 'c': {
        const s = [a[0] + ox, a[1] + oy, a[2] + ox, a[3] + oy, a[4] + ox, a[5] + oy];
        cur.segs.push(s);
        lastC = [s[2], s[3]];
        lastQ = null;
        x = s[4];
        y = s[5];
        break;
      }
      case 's': {
        const c1 = lastC ? [2 * x - lastC[0], 2 * y - lastC[1]] : [x, y];
        const s = [c1[0], c1[1], a[0] + ox, a[1] + oy, a[2] + ox, a[3] + oy];
        cur.segs.push(s);
        lastC = [s[2], s[3]];
        lastQ = null;
        x = s[4];
        y = s[5];
        break;
      }
      case 'q':
      case 't': {
        const q = lower === 'q' ? [a[0] + ox, a[1] + oy] : lastQ ? [2 * x - lastQ[0], 2 * y - lastQ[1]] : [x, y];
        const [ex, ey] = lower === 'q' ? [a[2] + ox, a[3] + oy] : [a[0] + ox, a[1] + oy];
        cur.segs.push([
          x + (2 / 3) * (q[0] - x),
          y + (2 / 3) * (q[1] - y),
          ex + (2 / 3) * (q[0] - ex),
          ey + (2 / 3) * (q[1] - ey),
          ex,
          ey,
        ]);
        lastQ = q;
        lastC = null;
        x = ex;
        y = ey;
        break;
      }
      case 'a': {
        const ex = a[5] + ox;
        const ey = a[6] + oy;
        for (const s of arcToCubics(x, y, a[0], a[1], a[2], a[3], a[4], ex, ey)) cur.segs.push(s);
        x = ex;
        y = ey;
        lastC = lastQ = null;
        break;
      }
      default:
        throw new Error(`Unsupported command ${cmd}`);
    }
  }
  return contours.filter((c) => c.segs.length > 0);
}

// ─── Cubic → quadratic points in font units ──────────────────────────────────

const toFont = ([px, py]) => [((px - VIEW.x) * EM) / VIEW.size, EM - ((py - VIEW.y) * EM) / VIEW.size];

function cubicAt(p0, c1, c2, p3, t) {
  const mt = 1 - t;
  const a = mt * mt * mt;
  const b = 3 * mt * mt * t;
  const c = 3 * mt * t * t;
  const d = t * t * t;
  return [a * p0[0] + b * c1[0] + c * c2[0] + d * p3[0], a * p0[1] + b * c1[1] + c * c2[1] + d * p3[1]];
}

function splitCubic(p0, c1, c2, p3, t0, t1) {
  // The sub-curve on [t0, t1], by evaluating points and derivatives.
  const deriv = (t) => {
    const mt = 1 - t;
    return [
      3 * mt * mt * (c1[0] - p0[0]) + 6 * mt * t * (c2[0] - c1[0]) + 3 * t * t * (p3[0] - c2[0]),
      3 * mt * mt * (c1[1] - p0[1]) + 6 * mt * t * (c2[1] - c1[1]) + 3 * t * t * (p3[1] - c2[1]),
    ];
  };
  const h = t1 - t0;
  const a = cubicAt(p0, c1, c2, p3, t0);
  const b = cubicAt(p0, c1, c2, p3, t1);
  const da = deriv(t0);
  const db = deriv(t1);
  return [a, [a[0] + (da[0] * h) / 3, a[1] + (da[1] * h) / 3], [b[0] - (db[0] * h) / 3, b[1] - (db[1] * h) / 3], b];
}

// Contour → [{x, y, on}] with quadratic off-curve points.
function contourPoints(contour) {
  const pts = [];
  let p = toFont(contour.start);
  pts.push({ x: p[0], y: p[1], on: true });
  for (const s of contour.segs) {
    const c1 = toFont([s[0], s[1]]);
    const c2 = toFont([s[2], s[3]]);
    const p3 = toFont([s[4], s[5]]);
    const straight =
      Math.abs((c1[0] - p[0]) * (p3[1] - p[1]) - (c1[1] - p[1]) * (p3[0] - p[0])) < 1e-6 &&
      Math.abs((c2[0] - p[0]) * (p3[1] - p[1]) - (c2[1] - p[1]) * (p3[0] - p[0])) < 1e-6;
    if (straight) {
      pts.push({ x: p3[0], y: p3[1], on: true });
    } else {
      const dd = Math.hypot(p3[0] - 3 * c2[0] + 3 * c1[0] - p[0], p3[1] - 3 * c2[1] + 3 * c1[1] - p[1]);
      const err = (Math.sqrt(3) / 36) * dd;
      const n = Math.max(1, Math.ceil(Math.cbrt(err / 0.25)));
      for (let i = 0; i < n; i++) {
        const [q0, q1, q2, q3] = splitCubic(p, c1, c2, p3, i / n, (i + 1) / n);
        const qc = [(3 * (q1[0] + q2[0]) - q0[0] - q3[0]) / 4, (3 * (q1[1] + q2[1]) - q0[1] - q3[1]) / 4];
        pts.push({ x: qc[0], y: qc[1], on: false });
        pts.push({ x: q3[0], y: q3[1], on: true });
      }
    }
    p = p3;
  }
  // Drop the closing point when it repeats the start.
  const first = pts[0];
  const last = pts[pts.length - 1];
  if (pts.length > 1 && last.on && Math.round(last.x) === Math.round(first.x) && Math.round(last.y) === Math.round(first.y)) {
    pts.pop();
  }
  return pts.map((q) => ({ x: Math.round(q.x), y: Math.round(q.y), on: q.on }));
}

// ─── TrueType writer ─────────────────────────────────────────────────────────

class Buf {
  constructor() {
    this.bytes = [];
  }
  u8(v) {
    this.bytes.push(v & 0xff);
    return this;
  }
  u16(v) {
    return this.u8(v >> 8).u8(v);
  }
  i16(v) {
    return this.u16(v < 0 ? v + 0x10000 : v);
  }
  u32(v) {
    return this.u16((v >>> 16) & 0xffff).u16(v & 0xffff);
  }
  tag(s) {
    for (const ch of s) this.u8(ch.charCodeAt(0));
    return this;
  }
  pad4() {
    while (this.bytes.length % 4) this.u8(0);
    return this;
  }
  get length() {
    return this.bytes.length;
  }
}

function glyphData(contours) {
  const b = new Buf();
  if (contours.length === 0) return { bytes: [], bbox: [0, 0, 0, 0], points: 0 };
  const all = contours.flat();
  const xs = all.map((p) => p.x);
  const ys = all.map((p) => p.y);
  const bbox = [Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys)];
  b.i16(contours.length).i16(bbox[0]).i16(bbox[1]).i16(bbox[2]).i16(bbox[3]);
  let end = -1;
  for (const c of contours) {
    end += c.length;
    b.u16(end);
  }
  b.u16(0); // no instructions
  for (const p of all) b.u8(p.on ? 1 : 0);
  let px = 0;
  for (const p of all) {
    b.i16(p.x - px);
    px = p.x;
  }
  let py = 0;
  for (const p of all) {
    b.i16(p.y - py);
    py = p.y;
  }
  b.pad4();
  return { bytes: b.bytes, bbox, points: all.length, contours: contours.length };
}

function utf16be(s) {
  const out = [];
  for (const ch of s) {
    const c = ch.charCodeAt(0);
    out.push(c >> 8, c & 0xff);
  }
  return out;
}

function checksum(bytes) {
  let sum = 0;
  for (let i = 0; i < bytes.length; i += 4) {
    sum = (sum + (((bytes[i] << 24) | (bytes[i + 1] << 16) | (bytes[i + 2] << 8) | bytes[i + 3]) >>> 0)) >>> 0;
  }
  return sum;
}

function build() {
  const glyphs = [{ bytes: [], bbox: [0, 0, 0, 0], points: 0, contours: 0 }]; // .notdef
  for (const icon of ICONS) {
    const contours = icon.paths.flatMap(parsePath).map(contourPoints);
    glyphs.push(glyphData(contours));
  }
  const numGlyphs = glyphs.length;
  const drawn = glyphs.filter((g) => g.points > 0);
  const gx = [Math.min(...drawn.map((g) => g.bbox[0])), Math.min(...drawn.map((g) => g.bbox[1]))];
  const gX = [Math.max(...drawn.map((g) => g.bbox[2])), Math.max(...drawn.map((g) => g.bbox[3]))];

  const glyf = new Buf();
  const loca = new Buf();
  for (const g of glyphs) {
    loca.u32(glyf.length);
    for (const v of g.bytes) glyf.u8(v);
  }
  loca.u32(glyf.length);

  const head = new Buf()
    .u32(0x00010000)
    .u32(0x00010000)
    .u32(0) // checkSumAdjustment, patched below
    .u32(0x5f0f3cf5)
    .u16(0x000b)
    .u16(EM)
    .u32(0)
    .u32(0)
    .u32(0)
    .u32(0)
    .i16(gx[0])
    .i16(gx[1])
    .i16(gX[0])
    .i16(gX[1])
    .u16(0)
    .u16(8)
    .i16(2)
    .i16(1) // long loca
    .i16(0);

  const hhea = new Buf()
    .u32(0x00010000)
    .i16(EM)
    .i16(0)
    .i16(0)
    .u16(EM)
    .i16(gx[0])
    .i16(EM - gX[0])
    .i16(gX[0])
    .i16(1)
    .i16(0)
    .i16(0)
    .i16(0)
    .i16(0)
    .i16(0)
    .i16(0)
    .i16(0)
    .u16(numGlyphs);

  const hmtx = new Buf();
  for (const g of glyphs) hmtx.u16(EM).i16(g.bbox[0]);

  const maxp = new Buf()
    .u32(0x00010000)
    .u16(numGlyphs)
    .u16(Math.max(...glyphs.map((g) => g.points)))
    .u16(Math.max(...glyphs.map((g) => g.contours)))
    .u16(0)
    .u16(0)
    .u16(2)
    .u16(0)
    .u16(0)
    .u16(0)
    .u16(0)
    .u16(0)
    .u16(0)
    .u16(0)
    .u16(0);

  const first = ICONS[0].code;
  const last = ICONS[ICONS.length - 1].code;
  const os2 = new Buf()
    .u16(4)
    .i16(EM)
    .u16(400)
    .u16(5)
    .u16(0)
    .i16(650)
    .i16(600)
    .i16(0)
    .i16(75)
    .i16(650)
    .i16(600)
    .i16(0)
    .i16(350)
    .i16(50)
    .i16(260)
    .i16(0);
  for (let i = 0; i < 10; i++) os2.u8(0);
  os2
    .u32(0)
    .u32(0)
    .u32(0)
    .u32(0)
    .tag('RPCB')
    .u16(0x40)
    .u16(first)
    .u16(last)
    .i16(EM)
    .i16(0)
    .i16(0)
    .u16(EM)
    .u16(0)
    .u32(1)
    .u32(0)
    .i16(0)
    .i16(0)
    .u16(0)
    .u16(32)
    .u16(0);

  const names = [
    [1, 'RpcIcons'],
    [2, 'Regular'],
    [3, 'RpcIcons'],
    [4, 'RpcIcons'],
    [5, 'Version 1.0'],
    [6, 'RpcIcons'],
  ];
  const name = new Buf().u16(0).u16(names.length).u16(6 + names.length * 12);
  const strings = [];
  for (const [id, text] of names) {
    const enc = utf16be(text);
    name.u16(3).u16(1).u16(0x409).u16(id).u16(enc.length).u16(strings.length);
    strings.push(...enc);
  }
  for (const v of strings) name.u8(v);

  const post = new Buf().u32(0x00030000).u32(0).i16(-100).i16(50).u32(0).u32(0).u32(0).u32(0).u32(0);

  // cmap format 4: one segment for the icons, then the 0xFFFF terminator.
  const segCount = 2;
  const sub = new Buf()
    .u16(4)
    .u16(16 + segCount * 8)
    .u16(0)
    .u16(segCount * 2)
    .u16(4)
    .u16(1)
    .u16(0)
    .u16(last)
    .u16(0xffff)
    .u16(0)
    .u16(first)
    .u16(0xffff)
    .u16((1 - first + 0x10000) & 0xffff)
    .u16(1)
    .u16(0)
    .u16(0);
  const cmap = new Buf().u16(0).u16(1).u16(3).u16(1).u32(12);
  for (const v of sub.bytes) cmap.u8(v);

  const tables = { 'OS/2': os2, cmap, glyf, head, hhea, hmtx, loca, maxp, name, post };
  const tags = Object.keys(tables).sort();
  const n = tags.length;
  const entrySelector = Math.floor(Math.log2(n));
  const searchRange = 2 ** entrySelector * 16;
  const font = new Buf().u32(0x00010000).u16(n).u16(searchRange).u16(entrySelector).u16(n * 16 - searchRange);
  let offset = 12 + n * 16;
  const body = [];
  let headOffset = 0;
  for (const tag of tags) {
    const t = tables[tag];
    const len = t.length;
    const padded = [...t.bytes];
    while (padded.length % 4) padded.push(0);
    font.tag(tag).u32(checksum(padded)).u32(offset).u32(len);
    if (tag === 'head') headOffset = offset;
    body.push(...padded);
    offset += padded.length;
  }
  const bytes = [...font.bytes, ...body];
  const adjust = (0xb1b0afba - checksum(bytes)) >>> 0;
  const at = headOffset + 8;
  bytes[at] = adjust >>> 24;
  bytes[at + 1] = (adjust >>> 16) & 0xff;
  bytes[at + 2] = (adjust >>> 8) & 0xff;
  bytes[at + 3] = adjust & 0xff;
  return Buffer.from(bytes);
}

const out = path.join(__dirname, '..', '..', 'assets', 'fonts', 'RpcIcons.ttf');
fs.mkdirSync(path.dirname(out), { recursive: true });
const data = build();
fs.writeFileSync(out, data);
console.log(`Wrote ${out} (${data.length} bytes)`);
