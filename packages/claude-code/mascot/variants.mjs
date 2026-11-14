// The pixel mascot: its silhouette, the animated variants and the Kitty
// graphics commands that show it. Shared by kitty.mjs (the terminal preview)
// and runtime.js, which npm.nix embeds into Claude Code with every `export `
// stripped, so keep it free of imports.

export const ESC = "\x1b";
export const COLS = 9;
export const ROWS = [" ▐▛███▛█ ", "▝▜██████▀", " ▝▝   ▝▝ "];
export const PX = 10; // pixels per quadrant side
export const W = COLS * 2 * PX;
export const H = ROWS.length * 2 * PX;
export const FPS = 20;

// Quadrants per glyph: [top-left, top-right, bottom-left, bottom-right].
export const Q = {
  " ": 0b0000,
  "▐": 0b0101,
  "▛": 0b1110,
  "█": 0b1111,
  "▝": 0b0100,
  "▜": 0b1101,
  "▀": 0b1100,
};
export const inside = new Uint8Array(W * H);
ROWS.forEach((line, row) =>
  Array.from(line).forEach((ch, col) => {
    for (let q = 0; q < 4; q++) {
      if (!(Q[ch] & (0b1000 >> q))) continue;
      const qx = col * 2 + (q % 2);
      const qy = row * 2 + (q >> 1);
      for (let y = qy * PX; y < (qy + 1) * PX; y++)
        for (let x = qx * PX; x < (qx + 1) * PX; x++) inside[y * W + x] = 1;
    }
  }),
);

// ---- helpers -------------------------------------------------------------

export const hash = (x, y) => {
  let h = (x * 374761393 + y * 668265263) | 0;
  h = Math.imul(h ^ (h >>> 13), 1274126177);
  return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
};
export const smooth = (t) => t * t * (3 - 2 * t);
export const noise = (x, y) => {
  const xi = Math.floor(x),
    yi = Math.floor(y),
    xf = smooth(x - xi),
    yf = smooth(y - yi);
  const top = hash(xi, yi) + (hash(xi + 1, yi) - hash(xi, yi)) * xf;
  const bot = hash(xi, yi + 1) + (hash(xi + 1, yi + 1) - hash(xi, yi + 1)) * xf;
  return top + (bot - top) * yf;
};
export const fbm = (x, y) =>
  noise(x, y) * 0.5 +
  noise(x * 2, y * 2) * 0.25 +
  noise(x * 4, y * 4) * 0.125 +
  noise(x * 8, y * 8) * 0.0625;
export const clamp = (v) => Math.max(0, Math.min(1, v));
export const mix = (a, b, t) => a.map((c, i) => c + (b[i] - c) * t);
export const ramp = (stops) => (v) => {
  const t = clamp(v) * (stops.length - 1);
  const i = Math.min(stops.length - 2, Math.floor(t));
  return mix(stops[i], stops[i + 1], t - i);
};
export const hsv = (h, s, v) => {
  const f = (n) => {
    const k = (n + h * 6) % 6;
    return v - v * s * Math.max(0, Math.min(k, 4 - k, 1));
  };
  return [f(5) * 255, f(3) * 255, f(1) * 255];
};
export const stripes = (colors) => (y) =>
  colors[Math.min(colors.length - 1, Math.floor(y / PX))];

// ---- variants: (u, v, t, x, y) => [r, g, b], u and v in 0..1 -------------
// `seconds` is one cycle; the last frame then stays.

export const fireRamp = ramp([
  [40, 0, 0],
  [140, 10, 0],
  [220, 60, 0],
  [255, 140, 10],
  [255, 210, 60],
  [255, 250, 200],
]);
export const nebula = ramp([
  [8, 4, 24],
  [40, 16, 80],
  [110, 40, 140],
  [220, 110, 190],
]);
export const sea = ramp([
  [4, 30, 80],
  [10, 90, 150],
  [40, 170, 200],
  [200, 250, 255],
]);
export const goldRamp = ramp([
  [110, 70, 10],
  [190, 130, 30],
  [240, 200, 90],
  [255, 245, 200],
]);
export const BI = stripes([
  [214, 2, 112],
  [214, 2, 112],
  [155, 79, 150],
  [0, 56, 168],
  [0, 56, 168],
  [0, 56, 168],
]);
export const TRANS = stripes([
  [91, 206, 250],
  [245, 169, 184],
  [255, 255, 255],
  [245, 169, 184],
  [91, 206, 250],
  [91, 206, 250],
]);
export const wave = (base, u, v, t) => {
  const shade = 1 + 0.22 * Math.sin(u * 9 - t * 5 + v * 2);
  return base.map((c) => Math.min(255, c * shade));
};

export const VARIANTS = {
  fire: {
    seconds: 4,
    paint: (u, v, t) => {
      const turbulence =
        fbm(u * 11 + fbm(u * 3, v * 2 + t) * 1.5, v * 2.2 + t * 2.2) * 0.95 +
        fbm(u * 26 + 3.1, v * 4.5 + t * 3.6) * 0.3;
      return fireRamp((v * 1.15 + 0.05) * turbulence * 1.9 - 0.15);
    },
  },
  plasma: {
    seconds: 4,
    paint: (u, v, t) => {
      const p =
        Math.sin(u * 10 + t * 2) +
        Math.sin((v * 8 + t) * 1.3) +
        Math.sin(u * 6 + v * 6 + t * 1.7) +
        Math.sin(Math.hypot(u * 9 - 4.5, v * 3 - 1.5) * 3 - t * 2);
      return hsv((p / 8 + 0.5 + t * 0.1) % 1, 0.7, 1);
    },
  },
  galaxy: {
    seconds: 5,
    paint: (u, v, t, x, y) => {
      const px = (u - 0.55) * 3,
        py = v - 0.45;
      // Deep space with pink and blue nebula clouds.
      let c = mix([62, 26, 104], [84, 36, 128], v);
      const pink = clamp(fbm(u * 3 + 1.7, v * 2 - t * 0.05) * 1.8 - 0.75);
      const blue = clamp(fbm(u * 2.5 + 8.2, v * 2.2 + t * 0.04) * 1.8 - 0.8);
      c = mix(c, [200, 60, 160], pink * 0.7);
      c = mix(c, [50, 90, 220], blue * 0.6);
      // A spiral galaxy, turning slowly.
      const r = Math.hypot(px, py * 1.8),
        a = Math.atan2(py * 1.8, px);
      const arms = Math.pow(
        0.5 + 0.5 * Math.cos(2 * a - Math.log(r + 0.02) * 3.2 + t * 0.6),
        3,
      );
      const disk =
        Math.exp(-r * 3.2) *
        (0.35 + 0.9 * arms) *
        (0.8 + 0.4 * fbm(px * 9, py * 9));
      c = c.map((ch, i) => ch + [210, 170, 255][i] * disk);
      c = c.map((ch, i) => ch + [255, 240, 210][i] * Math.exp(-r * r * 90));
      // Stars of a few sizes and colors, twinkling.
      const sx = x >> 1,
        sy = y >> 1,
        sh = hash(sx, sy);
      if (sh > 0.975) {
        const tint = [
          [255, 255, 255],
          [180, 210, 255],
          [255, 230, 170],
          [255, 170, 160],
        ][Math.floor(hash(sy, sx) * 4)];
        c = mix(c, tint, 0.55 + 0.45 * Math.sin(t * 5 + sh * 999));
      }
      const bx = Math.floor(x / 9),
        by = Math.floor(y / 9);
      if (hash(bx + 50, by + 50) > 0.93) {
        const cx = bx * 9 + 4,
          cy = by * 9 + 4,
          dx = Math.abs(x - cx),
          dy = Math.abs(y - cy);
        const sparkle =
          (dx === 0 && dy < 4) || (dy === 0 && dx < 4)
            ? 1 - Math.max(dx, dy) / 4
            : 0;
        c = mix(
          c,
          [255, 255, 255],
          sparkle * (0.6 + 0.4 * Math.sin(t * 3 + bx)),
        );
      }
      // A shooting star crossing once.
      const head = -0.2 + (t / 5) * 1.6,
        lu = u - head,
        lv = v - (0.1 + (u - 0.0) * 0.5);
      if (lu < 0 && lu > -0.25 && Math.abs(lv) < 0.025)
        c = mix(
          c,
          [255, 255, 255],
          (1 + lu / 0.25) * (1 - Math.abs(lv) / 0.025),
        );
      return c;
    },
  },
  ocean: {
    seconds: 4,
    paint: (u, v, t) => {
      const caustic = Math.abs(
        Math.sin((fbm(u * 5 + t * 0.4, v * 3 - t * 0.3) * 6 + t) * 2.2),
      );
      return sea(0.25 + (1 - v) * 0.35 + Math.pow(1 - caustic, 6) * 0.6);
    },
  },
  aurora: {
    seconds: 5,
    paint: (u, v, t, x, y) => {
      // Night sky, a little lighter at the horizon, with faint stars.
      let c = mix([3, 6, 22], [6, 30, 40], v);
      if (hash(x >> 1, y >> 1) > 0.985)
        c = mix(c, [220, 240, 255], 0.4 + 0.3 * Math.sin(t * 4 + x));
      // Three curtains: a sharp bright lower edge, rays fading upward.
      const curtains = [
        {
          base: 0.62,
          amp: 0.16,
          freq: 4.2,
          speed: 1.1,
          phase: 0,
          low: [60, 255, 150],
          high: [120, 80, 255],
        },
        {
          base: 0.45,
          amp: 0.2,
          freq: 3.1,
          speed: -0.8,
          phase: 2,
          low: [90, 255, 200],
          high: [255, 80, 200],
        },
        {
          base: 0.8,
          amp: 0.1,
          freq: 6,
          speed: 1.6,
          phase: 4,
          low: [140, 255, 120],
          high: [60, 160, 255],
        },
      ];
      let glow = [0, 0, 0];
      for (const k of curtains) {
        const edge =
          k.base +
          k.amp * Math.sin(u * k.freq + t * k.speed + k.phase) +
          0.08 * (fbm(u * 5 - t * 0.4, k.phase) - 0.5);
        const d = edge - v;
        const shape = d > 0 ? Math.exp(-d * 3.2) : Math.exp(d * 28);
        const rays =
          0.45 +
          0.75 * Math.pow(fbm(u * 34 + t * 0.7 + k.phase, v * 0.6), 2) * 2;
        const shimmer = 0.85 + 0.15 * Math.sin(u * 60 - t * 9 + k.phase);
        const tint = mix(k.low, k.high, clamp(d * 2.6));
        glow = glow.map((g, i) => g + tint[i] * shape * rays * shimmer * 0.75);
      }
      // Soft bloom over the whole sky.
      const bloom = 0.25 * fbm(u * 2 + t * 0.2, v * 2);
      return c.map((ch, i) => Math.min(255, ch + glow[i] * (1 + bloom)));
    },
  },
  holo: {
    seconds: 3,
    paint: (u, v, t) => {
      const base = hsv((u * 0.6 + v * 0.4 + t * 0.15) % 1, 0.35, 1);
      const sweep = Math.exp(
        -Math.pow((u + v * 0.5 - (t / 3) * 1.8 + 0.3) * 6, 2),
      );
      return mix(base, [255, 255, 255], sweep * 0.85);
    },
  },
  "lava lamp": {
    seconds: 6,
    paint: (u, v, t) => {
      // Wax: a molten pool filling the lower body and legs, plus blobs that
      // stretch tall as they rise out of it and sink back, merging into necks
      // (metaballs). u spans three times the distance v does, so it is scaled.
      const pool =
        0.66 +
        0.04 * Math.sin(u * 8 + t * 0.9) +
        0.025 * Math.sin(u * 19 - t * 1.3);
      let field = 0.01 / (Math.max(0, pool - v) ** 2 + 0.01);
      for (let i = 0; i < 4; i++) {
        const bx = 0.16 + 0.68 * (0.5 + 0.5 * Math.sin(i * 2.4 + t * 0.15));
        const phase = t * (0.4 + i * 0.07) + i * 1.6;
        const by = 0.3 - 0.45 * Math.sin(phase);
        const stretch = 1 + 0.8 * Math.abs(Math.cos(phase));
        const size = 0.02 + hash(i, 9) * 0.012;
        field +=
          size / (((u - bx) * 3) ** 2 + ((v - by) / stretch) ** 2 + 0.0008);
      }
      field *= 0.9 + 0.2 * fbm(u * 6 + t * 0.3, v * 4 - t * 0.2);
      // Liquid: translucent magenta, glowing from the bulb below.
      const liquid = mix([70, 14, 96], [210, 50, 130], Math.pow(v, 1.6));
      if (field < 1) {
        // Light scatters around the wax.
        const halo = Math.pow(clamp((field - 0.5) / 0.5), 2);
        return mix(liquid, [255, 130, 70], halo * 0.45);
      }
      // Wax: glossy orange, a thin darker rim, brighter toward the bulb.
      const rim = clamp((field - 1) * 5);
      const core = clamp((field - 1) / 3);
      let wax = mix([255, 110, 30], [255, 190, 70], core);
      wax = mix([225, 70, 30], wax, rim);
      return wax.map((c) => Math.min(255, c * (0.85 + 0.3 * v)));
    },
  },
  matrix: {
    seconds: 5,
    paint: (u, v, t, x, y) => {
      // Glyph cells 6x8 px on a dark green screen.
      const CW = 6,
        CH = 8;
      const col = Math.floor(x / CW),
        row = Math.floor(y / CH);
      const gx = x % CW,
        gy = y % CH;
      const screen = mix(
        [2, 26, 10],
        [4, 40, 16],
        0.5 + 0.5 * Math.sin(v * 3.1),
      );
      // Each column has a falling head with a fading trail.
      const speed = 0.7 + hash(col, 7) * 1.1;
      const head = ((t * speed + hash(col, 3) * 1.4) % 1.4) - 0.2;
      const d = head - ((row + 0.5) * CH) / H;
      const trail = d >= 0 ? Math.exp(-d * 2.6) : 0;
      // A random 4x6 bitmap per cell, some cells changing as they glow.
      const glyph = Math.floor(
        hash(col, row) * 97 + (trail > 0.3 ? t * 10 : 0),
      );
      const lit =
        gx > 0 &&
        gx < 5 &&
        gy > 0 &&
        gy < 7 &&
        hash(glyph * 31 + gx, gy * 17 + glyph) > 0.48;
      if (!lit) return mix(screen, [10, 70, 30], trail * 0.15);
      if (d >= 0 && d < CH / H) return [210, 255, 220];
      // Off the trail, only a few glyphs linger, faintly.
      const linger = hash(row, col + 40) > 0.75 ? 0.14 : 0;
      return mix(screen, [60, 255, 120], Math.max(trail * 1.1, linger));
    },
  },
  gold: {
    seconds: 3,
    paint: (u, v, t) => {
      const metal = goldRamp(
        0.35 + 0.35 * Math.sin(v * 7 + u * 2) + 0.1 * fbm(u * 8, v * 8),
      );
      const sweep = Math.exp(
        -Math.pow((u - v * 0.4 - (t / 3) * 1.6 + 0.2) * 7, 2),
      );
      return mix(metal, [255, 255, 240], sweep * 0.9);
    },
  },
  "bi flag": { seconds: 3, paint: (u, v, t, x, y) => wave(BI(y), u, v, t) },
  "trans flag": {
    seconds: 3,
    paint: (u, v, t, x, y) => wave(TRANS(y), u, v, t),
  },
};

// ---- Kitty graphics protocol -------------------------------------------------

// One Kitty graphics command, its payload base64 encoded and chunked.
export const command = (control, payload) => {
  const chunks = payload.toString("base64").match(/.{1,4096}/g);
  return chunks
    .map(
      (chunk, i) =>
        `${ESC}_G${i === 0 ? `${control},` : ""}m=${i < chunks.length - 1 ? 1 : 0};${chunk}${ESC}\\`,
    )
    .join("");
};
// Transmit a frame as a new image with a virtual placement (U=1) of
// COLS x ROWS cells, or replace frame 1 of an existing one in place.
export const create = (id, rgba) =>
  command(
    `a=T,U=1,f=32,s=${W},v=${H},i=${id},c=${COLS},r=${ROWS.length},q=2`,
    rgba,
  );
export const editFrame = (id, rgba) =>
  command(`a=f,r=1,i=${id},f=32,s=${W},v=${H},q=2`, rgba);

export const DIACRITICS = [
  0x0305, 0x030d, 0x030e, 0x0310, 0x0312, 0x033d, 0x033e, 0x033f, 0x0346,
];
export const P = String.fromCodePoint(0x10eeee);
// The placeholder for one cell of image `id`'s placement; the cell's
// foreground color must carry the id.
export const cell = (col, row) =>
  P +
  String.fromCodePoint(DIACRITICS[row]) +
  String.fromCodePoint(DIACRITICS[col]);

export const render = (paint, t) => {
  const rgba = Buffer.alloc(W * H * 4);
  for (let y = 0; y < H; y++)
    for (let x = 0; x < W; x++) {
      if (!inside[y * W + x]) continue;
      const [r, g, b] = paint((x + 0.5) / W, (y + 0.5) / H, t, x, y);
      rgba.set([r, g, b, 255], (y * W + x) * 4);
    }
  return rgba;
};
