"use strict";
// Writes the addon's textures to Media/ as uncompressed 32-bit TGA files with power-of-two sizes.
// Run with: npm run textures   (needs pngjs to read the logo: npm install --no-save fengari pngjs)
// Everything is deterministic: the same sources give the same bytes.
const fs = require("fs");
const path = require("path");

const root = path.resolve(__dirname, "..");
const out = path.join(root, "Media");

// pixels: Float64Array or array of straight (not premultiplied) RGBA in 0..1, row 0 at the top.
function writeTga(name, size, pixel) {
  const buf = Buffer.alloc(18 + size * size * 4);
  buf[2] = 2;                    // uncompressed true colour
  buf.writeUInt16LE(size, 12);
  buf.writeUInt16LE(size, 14);
  buf[16] = 32;                  // bits per pixel
  buf[17] = 8;                   // 8 alpha bits, origin bottom-left
  const byte = (v) => Math.max(0, Math.min(255, Math.round(v * 255)));
  for (let row = 0; row < size; row++) {
    const y = size - 1 - row;    // TGA rows run bottom to top
    for (let x = 0; x < size; x++) {
      const [r, g, b, a] = pixel(x, y);
      const at = 18 + (row * size + x) * 4;
      buf[at] = byte(b); buf[at + 1] = byte(g); buf[at + 2] = byte(r); buf[at + 3] = byte(a);
    }
  }
  fs.writeFileSync(path.join(out, name), buf);
  console.log("wrote Media/" + name + " (" + size + "x" + size + ")");
}

function mulberry32(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// Value noise that repeats every size pixels: a lattice of cells x cells random values, wrapped.
function tileNoise(size, cells, rand) {
  const lattice = new Float64Array(cells * cells);
  for (let i = 0; i < lattice.length; i++) lattice[i] = rand();
  const smooth = (t) => t * t * (3 - 2 * t);
  return (x, y) => {
    const fx = (x / size) * cells, fy = (y / size) * cells;
    const x0 = Math.floor(fx) % cells, y0 = Math.floor(fy) % cells;
    const x1 = (x0 + 1) % cells, y1 = (y0 + 1) % cells;
    const tx = smooth(fx - Math.floor(fx)), ty = smooth(fy - Math.floor(fy));
    const a = lattice[y0 * cells + x0], b = lattice[y0 * cells + x1];
    const c = lattice[y1 * cells + x0], d = lattice[y1 * cells + x1];
    return (a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty;
  };
}

// Parchment: light grey mottling and grain, so a theme's colour token tints it. Tileable.
function parchment() {
  const size = 256;
  const rand = mulberry32(0x4d756d72);   // "Mumr"
  const layers = [[4, 0.40], [8, 0.25], [16, 0.17], [32, 0.10], [64, 0.08]].map(([cells, weight]) => ({
    noise: tileNoise(size, cells, rand), weight,
  }));
  const grain = new Float64Array(size * size);
  for (let i = 0; i < grain.length; i++) grain[i] = rand();
  writeTga("parchment.tga", size, (x, y) => {
    let v = 0;
    for (const layer of layers) v += layer.noise(x, y) * layer.weight;
    const shade = 0.86 + 0.12 * v + 0.02 * grain[y * size + x];
    return [shade, shade, shade, 1];
  });
}

const smoothstep = (lo, hi, v) => {
  const t = Math.max(0, Math.min(1, (v - lo) / (hi - lo)));
  return t * t * (3 - 2 * t);
};

// Ring: a white circle outline, anti-aliased, for the wheel's rim.
function ring() {
  const size = 256, centre = (size - 1) / 2, radius = 120, half = 3;
  writeTga("ring.tga", size, (x, y) => {
    const d = Math.hypot(x - centre, y - centre);
    const alpha = 1 - smoothstep(half - 1, half + 1, Math.abs(d - radius));
    return [1, 1, 1, alpha];
  });
}

// Glow: a soft white disc fading to nothing at the edge, for the lit slot and the wheel's body.
function glow() {
  const size = 256, centre = (size - 1) / 2, radius = 126;
  writeTga("glow.tga", size, (x, y) => {
    const d = Math.hypot(x - centre, y - centre) / radius;
    const falloff = d >= 1 ? 0 : Math.pow(1 - d * d, 2);
    return [1, 1, 1, falloff];
  });
}

// Disc: a solid white circle with an anti-aliased edge (radius 126 of 256), for the wheel's body,
// its hub and the page dots.
function disc() {
  const size = 256, centre = (size - 1) / 2, radius = 126;
  writeTga("disc.tga", size, (x, y) => {
    const d = Math.hypot(x - centre, y - centre);
    return [1, 1, 1, 1 - smoothstep(radius - 1, radius + 1, d)];
  });
}

function white() {
  writeTga("white.tga", 8, () => [1, 1, 1, 1]);
}

// Area-averaged downscale of the logo, alpha-weighted so transparent pixels do not darken edges.
function logo() {
  let PNG;
  try { ({ PNG } = require("pngjs")); } catch (e) {
    console.error("pngjs is needed to read assets/logo.png: npm install --no-save fengari pngjs");
    process.exit(1);
  }
  const src = PNG.sync.read(fs.readFileSync(path.join(root, "assets", "logo.png")));
  // The in-game copy: alpha snapped (the source's body is 253 of 255, its background 0 or 1), cropped
  // to what is drawn and centred in a square, so the texture's width is all logo.
  const snap = (a) => (a <= 8 ? 0 : a >= 240 ? 255 : a);
  let minX = src.width, minY = src.height, maxX = -1, maxY = -1;
  for (let y = 0; y < src.height; y++) {
    for (let x = 0; x < src.width; x++) {
      if (snap(src.data[(y * src.width + x) * 4 + 3]) > 0) {
        minX = Math.min(minX, x); maxX = Math.max(maxX, x); minY = Math.min(minY, y); maxY = Math.max(maxY, y);
      }
    }
  }
  const cw = maxX - minX + 1, ch = maxY - minY + 1, side = Math.max(cw, ch);
  const ox = Math.floor((side - cw) / 2), oy = Math.floor((side - ch) / 2);
  const png = new PNG({ width: side, height: side });   // starts fully transparent
  for (let y = 0; y < ch; y++) {
    for (let x = 0; x < cw; x++) {
      const from = ((y + minY) * src.width + x + minX) * 4, to = ((y + oy) * side + x + ox) * 4;
      const a = snap(src.data[from + 3]);
      if (a === 0) continue;
      png.data[to] = src.data[from]; png.data[to + 1] = src.data[from + 1]; png.data[to + 2] = src.data[from + 2];
      png.data[to + 3] = a;
    }
  }
  fs.writeFileSync(path.join(root, "assets", "logo-ingame.png"), PNG.sync.write(png));
  console.log("wrote assets/logo-ingame.png (" + side + "x" + side + "); drawn rows " + (oy / side).toFixed(4)
    + " to " + ((oy + ch) / side).toFixed(4) + " (UI/Window.lua LOGO_TOP and LOGO_BOTTOM)");
  const sw = png.width, sh = png.height, data = png.data;
  const scaled = (name, size) => {
    const rx = sw / size, ry = sh / size;
    writeTga(name, size, (x, y) => {
      const x0 = x * rx, x1 = (x + 1) * rx, y0 = y * ry, y1 = (y + 1) * ry;
      let r = 0, g = 0, b = 0, a = 0, area = 0;
      for (let sy = Math.floor(y0); sy < Math.min(sh, Math.ceil(y1)); sy++) {
        const wy = Math.min(y1, sy + 1) - Math.max(y0, sy);
        for (let sx = Math.floor(x0); sx < Math.min(sw, Math.ceil(x1)); sx++) {
          const w = wy * (Math.min(x1, sx + 1) - Math.max(x0, sx));
          const at = (sy * sw + sx) * 4;
          const alpha = data[at + 3] / 255;
          r += data[at] / 255 * alpha * w; g += data[at + 1] / 255 * alpha * w; b += data[at + 2] / 255 * alpha * w;
          a += alpha * w; area += w;
        }
      }
      if (a <= 0) return [0, 0, 0, 0];
      return [r / a, g / a, b / a, a / area];
    });
  };
  scaled("logo.tga", 256);
  scaled("icon.tga", 64);
}

fs.mkdirSync(out, { recursive: true });
parchment();
ring();
glow();
disc();
white();
logo();
