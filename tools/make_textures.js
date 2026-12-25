"use strict";
// Writes the addon's textures to Media/ as uncompressed 32-bit TGA files with power-of-two sizes.
// Run with: npm run textures   (needs pngjs to read the logo: npm install --no-save fengari pngjs)
// Everything is deterministic: the same sources give the same bytes.
const fs = require("fs");
const path = require("path");

const root = path.resolve(__dirname, "..");
const out = path.join(root, "Media");

const TGA_HEADER_BYTES = 18;

// pixel(x, y) gives the color at x, y (row 0 at the top) as straight (not premultiplied) RGBA in 0..1.
function writeTga(name, size, pixel) {
  const buf = Buffer.alloc(TGA_HEADER_BYTES + size * size * 4);
  buf[2] = 2;                    // uncompressed true color
  buf.writeUInt16LE(size, 12);
  buf.writeUInt16LE(size, 14);
  buf[16] = 32;                  // bits per pixel
  buf[17] = 8;                   // 8 alpha bits, origin bottom-left
  const byte = (v) => Math.max(0, Math.min(255, Math.round(v * 255)));
  for (let row = 0; row < size; row++) {
    const y = size - 1 - row;    // TGA rows run bottom to top
    for (let x = 0; x < size; x++) {
      const [r, g, b, a] = pixel(x, y);
      const at = TGA_HEADER_BYTES + (row * size + x) * 4;
      buf[at] = byte(b); buf[at + 1] = byte(g); buf[at + 2] = byte(r); buf[at + 3] = byte(a);
    }
  }
  fs.writeFileSync(path.join(out, name), buf);
  console.log("wrote Media/" + name + " (" + size + "x" + size + ")");
}

// A small seeded random number generator (Mulberry32), so every run draws the same noise.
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

// Parchment: light gray mottling and grain, so a theme's color token tints it. Tileable.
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

// Signed distance to a centered rounded box of half-size (hx, hy) and corner radius r.
function sdRoundedBox(px, py, hx, hy, r) {
  const qx = Math.abs(px) - hx + r;
  const qy = Math.abs(py) - hy + r;
  const out = Math.hypot(Math.max(qx, 0), Math.max(qy, 0));
  const inside = Math.min(Math.max(qx, qy), 0);
  return out + inside - r;
}

// 9-slice rounded fill (64x64, corner radius 20 -> slice UV at 20/64 = 0.3125).
function round() {
  const size = 64, c = (size - 1) / 2, half = 30.5, r = 20;
  writeTga("round.tga", size, (x, y) => {
    const d = sdRoundedBox(x - c, y - c, half, half, r);
    const a = 1 - smoothstep(-0.75, 0.75, d);
    return [1, 1, 1, a];
  });
}

// 9-slice rounded hairline outline (64x64, corner radius 20, stroke ~2.2px for clean downscale).
function roundEdge() {
  const size = 64, c = (size - 1) / 2, half = 29.5, r = 19, stroke = 1.4;
  writeTga("round_edge.tga", size, (x, y) => {
    const d = Math.abs(sdRoundedBox(x - c, y - c, half, half, r));
    const a = 1 - smoothstep(stroke - 0.75, stroke + 0.75, d);
    return [1, 1, 1, a];
  });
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
  // to what is drawn and centered in a square, so the texture's width is all logo.
  const snap = (a) => (a <= 8 ? 0 : a >= 240 ? 255 : a);
  let minX = src.width, minY = src.height, maxX = -1, maxY = -1;
  for (let y = 0; y < src.height; y++) {
    for (let x = 0; x < src.width; x++) {
      if (snap(src.data[(y * src.width + x) * 4 + 3]) > 0) {
        minX = Math.min(minX, x); maxX = Math.max(maxX, x); minY = Math.min(minY, y); maxY = Math.max(maxY, y);
      }
    }
  }
  const cropWidth = maxX - minX + 1, cropHeight = maxY - minY + 1, side = Math.max(cropWidth, cropHeight);
  const offsetX = Math.floor((side - cropWidth) / 2), offsetY = Math.floor((side - cropHeight) / 2);
  const png = new PNG({ width: side, height: side });   // starts fully transparent
  for (let y = 0; y < cropHeight; y++) {
    for (let x = 0; x < cropWidth; x++) {
      const from = ((y + minY) * src.width + x + minX) * 4, to = ((y + offsetY) * side + x + offsetX) * 4;
      const a = snap(src.data[from + 3]);
      if (a === 0) continue;
      png.data[to] = src.data[from]; png.data[to + 1] = src.data[from + 1]; png.data[to + 2] = src.data[from + 2];
      png.data[to + 3] = a;
    }
  }
  fs.writeFileSync(path.join(root, "assets", "logo-ingame.png"), PNG.sync.write(png));
  console.log("wrote assets/logo-ingame.png (" + side + "x" + side + "); drawn rows " + (offsetY / side).toFixed(4)
    + " to " + ((offsetY + cropHeight) / side).toFixed(4) + " (UI/Window.lua LOGO_TOP and LOGO_BOTTOM)");
  const sourceWidth = png.width, sourceHeight = png.height, data = png.data;
  // Each target pixel averages the source pixels it covers, weighted by how much of each it covers.
  const scaled = (name, size) => {
    const ratioX = sourceWidth / size, ratioY = sourceHeight / size;
    writeTga(name, size, (x, y) => {
      const x0 = x * ratioX, x1 = (x + 1) * ratioX, y0 = y * ratioY, y1 = (y + 1) * ratioY;
      let r = 0, g = 0, b = 0, a = 0, area = 0;
      for (let sy = Math.floor(y0); sy < Math.min(sourceHeight, Math.ceil(y1)); sy++) {
        const coverY = Math.min(y1, sy + 1) - Math.max(y0, sy);
        for (let sx = Math.floor(x0); sx < Math.min(sourceWidth, Math.ceil(x1)); sx++) {
          const w = coverY * (Math.min(x1, sx + 1) - Math.max(x0, sx));
          const at = (sy * sourceWidth + sx) * 4;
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
round();
roundEdge();
if (process.argv.indexOf("--procedural") === -1) logo();
