#!/usr/bin/env node
// 离线识别测试：与 src/JumpDetect.c 相同的算法（JS 移植版），用于在电脑/本机验证截图。
// 用法：
//   node tools/detect_test.cjs screenshot.png [--debug out.png] [--coeff 1.45]
// 输入 PNG 需为 8-bit RGB/RGBA 非隔行；JPG 请先转 PNG（macOS: sips -s format png a.jpg --out a.png）。
const fs = require("fs");
const path = require("path");
const { decodePNG, encodePNG } = require("./png.cjs");

const NORM_W = 375, MAX_NORM_H = 1400, TPL_W = 27, TPL_H = 75;
const TPL_LUM_LIMIT = 140, TPL_GOOD_SCORE = 62.0;
const SEARCH_X0 = 0.04, SEARCH_X1 = 0.96, SEARCH_Y0 = 0.22, SEARCH_Y1 = 0.82;
const SCAN_Y0 = 0.24, SCAN_Y1 = 0.62, BG_DIFF = 60, MIN_RUN = 6, FACE_DIFF = 45, MIN_AREA = 250, FALLBACK_DY = 26;
const MIN_DIST = 25, MAX_DIST = 700;

function loadTemplateMask() {
  const src = fs.readFileSync(path.join(__dirname, "..", "src", "JumpTemplate.h"), "utf8");
  const m = src.match(/kJHTemplateRGB\s*\[\s*\d+\s*\]\s*=\s*\{([\s\S]*?)\};/);
  if (!m) throw new Error("cannot parse JumpTemplate.h");
  const bytes = m[1].split(",").map(s => s.trim()).filter(Boolean).map(Number);
  if (bytes.length !== TPL_W * TPL_H * 3) throw new Error("template size mismatch: " + bytes.length);
  const pts = [];
  for (let y = 0; y < TPL_H; y++) for (let x = 0; x < TPL_W; x++) {
    const i = (y * TPL_W + x) * 3;
    const r = bytes[i], g = bytes[i + 1], b = bytes[i + 2];
    if (Math.floor((r * 299 + g * 587 + b * 114) / 1000) < TPL_LUM_LIMIT) pts.push({ x, y, r, g, b });
  }
  return pts;
}

function normalize(img) {
  const w = img.width, h = img.height;
  let nh = Math.round(h * NORM_W / w);
  if (nh > MAX_NORM_H) nh = MAX_NORM_H;
  const out = Buffer.alloc(NORM_W * nh * 3);
  const sx = w / NORM_W, sy = h / nh;
  for (let y = 0; y < nh; y++) {
    let fy = (y + 0.5) * sy - 0.5; let y0 = Math.floor(fy); let wy = fy - y0;
    if (y0 < 0) { y0 = 0; wy = 0; } let y1 = Math.min(h - 1, y0 + 1); if (y0 > h - 1) y0 = h - 1;
    for (let x = 0; x < NORM_W; x++) {
      let fx = (x + 0.5) * sx - 0.5; let x0 = Math.floor(fx); let wx = fx - x0;
      if (x0 < 0) { x0 = 0; wx = 0; } let x1 = Math.min(w - 1, x0 + 1); if (x0 > w - 1) x0 = w - 1;
      for (let c = 0; c < 3; c++) {
        const a = img.data[(y0 * w + x0) * 4 + c] * (1 - wx) + img.data[(y0 * w + x1) * 4 + c] * wx;
        const b = img.data[(y1 * w + x0) * 4 + c] * (1 - wx) + img.data[(y1 * w + x1) * 4 + c] * wx;
        out[(y * NORM_W + x) * 3 + c] = Math.max(0, Math.min(255, Math.round(a * (1 - wy) + b * wy)));
      }
    }
  }
  return { W: NORM_W, H: nh, data: out };
}

function tplSAD(n, tpl, tx, ty) {
  let sad = 0;
  for (let k = 0; k < tpl.length; k++) {
    const p = tpl[k];
    const i = ((ty + p.y) * n.W + tx + p.x) * 3;
    sad += Math.abs(n.data[i] - p.r) + Math.abs(n.data[i + 1] - p.g) + Math.abs(n.data[i + 2] - p.b);
  }
  return sad;
}

function templateFind(n, tpl) {
  const x0 = Math.floor(n.W * SEARCH_X0), x1 = Math.floor(n.W * SEARCH_X1) - TPL_W;
  const y0 = Math.floor(n.H * SEARCH_Y0), y1 = Math.floor(n.H * SEARCH_Y1) - TPL_H;
  let best = Infinity, bx = x0, by = y0;
  for (let ty = y0; ty <= y1; ty += 4) for (let tx = x0; tx <= x1; tx += 4) {
    const s = tplSAD(n, tpl, tx, ty);
    if (s < best) { best = s; bx = tx; by = ty; }
  }
  const rx0 = Math.max(x0, bx - 4), rx1 = Math.min(x1, bx + 4), ry0 = Math.max(y0, by - 4), ry1 = Math.min(y1, by + 4);
  for (let ty = ry0; ty <= ry1; ty++) for (let tx = rx0; tx <= rx1; tx++) {
    const s = tplSAD(n, tpl, tx, ty);
    if (s < best) { best = s; bx = tx; by = ty; }
  }
  return { x: bx, y: by, score: best / tpl.length };
}

function isPieceColor(n, idx) {
  const i = idx * 3, r = n.data[i], g = n.data[i + 1], b = n.data[i + 2];
  const lum = Math.floor((r * 299 + g * 587 + b * 114) / 1000);
  return lum < 125 && (b - r) >= 14 && (b - g) >= 10;
}

function blobFindPiece(n) {
  const W = n.W, H = n.H;
  const sy0 = Math.floor(H * 0.24), sy1 = Math.min(H - 1, Math.floor(H * 0.86));
  const sx0 = Math.floor(W * 0.05), sx1 = Math.min(W - 1, Math.floor(W * 0.95));
  const seen = new Uint8Array(W * H);
  let bestScore = -1, best = null;
  for (let y = sy0; y <= sy1; y++) for (let x = sx0; x <= sx1; x++) {
    const idx = y * W + x; if (seen[idx]) continue;
    if (!isPieceColor(n, idx)) { seen[idx] = 1; continue; }
    const stack = [idx]; seen[idx] = 1;
    let minX = x, maxX = x, minY = y, maxY = y, area = 0;
    while (stack.length) {
      const cur = stack.pop(); const cx = cur % W, cy = Math.floor(cur / W); area++;
      if (cx < minX) minX = cx; if (cx > maxX) maxX = cx; if (cy < minY) minY = cy; if (cy > maxY) maxY = cy;
      const nbs = [[cx - 1, cy], [cx + 1, cy], [cx, cy - 1], [cx, cy + 1]];
      for (const [nx, ny] of nbs) {
        if (nx < sx0 || nx > sx1 || ny < sy0 || ny > sy1) continue;
        const ni = ny * W + nx; if (seen[ni]) continue;
        if (!isPieceColor(n, ni)) { seen[ni] = 1; continue; }
        seen[ni] = 1; stack.push(ni);
      }
    }
    const bw = maxX - minX + 1, bh = maxY - minY + 1;
    if (area < 60 || bw < 7 || bw > 46 || bh < 14 || bh > 130) continue;
    if (bh * 5 < bw * 6) continue;
    const ccy = Math.floor((minY + maxY) / 2);
    if (ccy < Math.floor(H * 0.25) || ccy > Math.floor(H * 0.86)) continue;
    const score = area * bh;
    if (score > bestScore) { bestScore = score; best = { x: minX, y: minY, w: bw, h: bh }; }
  }
  return best;
}

function median(a) { a.sort((x, y) => x - y); return a[Math.floor(a.length / 2)]; }

function targetFind(n, pieceBox) {
  const W = n.W, H = n.H;
  const ex0 = Math.floor(pieceBox.x) - 6, ex1 = Math.ceil(pieceBox.x + pieceBox.w) + 6;
  const ey0 = Math.floor(pieceBox.y) - 6, ey1 = Math.ceil(pieceBox.y + pieceBox.h) + 6;
  let seedX = -1, seedY = -1;
  const yStart = Math.floor(H * SCAN_Y0), yEnd = Math.floor(H * SCAN_Y1);
  for (let y = yStart; y <= yEnd && seedY < 0; y++) {
    const rs = [], gs = [], bs = [];
    for (let x = 0; x < W; x += 4) {
      if (x >= ex0 - 10 && x <= ex1 + 10) continue;
      const i = (y * W + x) * 3; rs.push(n.data[i]); gs.push(n.data[i + 1]); bs.push(n.data[i + 2]);
    }
    const bgR = rs.length ? median(rs) : 220, bgG = gs.length ? median(gs) : 220, bgB = bs.length ? median(bs) : 220;
    let run = 0, runStart = 0;
    for (let x = 0; x <= W; x++) {
      let fg = false;
      if (x < W) {
        const i = (y * W + x) * 3;
        const d = Math.abs(n.data[i] - bgR) + Math.abs(n.data[i + 1] - bgG) + Math.abs(n.data[i + 2] - bgB);
        fg = d > BG_DIFF;
        if (x >= ex0 && x <= ex1 && y >= ey0 && y <= ey1) fg = false;
      }
      if (fg) { if (run === 0) runStart = x; run++; }
      else {
        if (run >= MIN_RUN) { seedX = runStart + Math.floor(run / 2); seedY = y; break; }
        run = 0;
      }
    }
  }
  if (seedY < 0) return null;
  let sx = seedX, sy = Math.min(H - 1, seedY + 4);
  if (sx >= ex0 && sx <= ex1 && sy >= ey0 && sy <= ey1) { sx = ex1 + 4; if (sx >= W) return null; }
  const si = (sy * W + sx) * 3; const tr = n.data[si], tg = n.data[si + 1], tb = n.data[si + 2];
  const yLimit = Math.min(H - 1, seedY + Math.floor(H * 0.22)), yMin = Math.max(0, seedY - 2);
  const seen = new Uint8Array(W * H);
  const stack = [sy * W + sx]; seen[sy * W + sx] = 1;
  let count = 0, minX = W, maxX = -1, minY = H, maxY = -1, leak = false;
  while (stack.length) {
    const cur = stack.pop(); const cx = cur % W, cy = Math.floor(cur / W);
    const i = cur * 3;
    const d = Math.abs(n.data[i] - tr) + Math.abs(n.data[i + 1] - tg) + Math.abs(n.data[i + 2] - tb);
    if (d > FACE_DIFF) continue;
    count++;
    if (cx < minX) minX = cx; if (cx > maxX) maxX = cx; if (cy < minY) minY = cy; if (cy > maxY) maxY = cy;
    if (count > 90000) { leak = true; break; }
    const nbs = [[cx - 1, cy], [cx + 1, cy], [cx, cy - 1], [cx, cy + 1]];
    for (const [nx, ny] of nbs) {
      if (nx < 0 || nx >= W || ny < yMin || ny > yLimit) continue;
      if (nx >= ex0 && nx <= ex1 && ny >= ey0 && ny <= ey1) continue;
      const ni = ny * W + nx; if (seen[ni]) continue; seen[ni] = 1; stack.push(ni);
    }
  }
  const bw = maxX - minX + 1, bh = maxY - minY + 1;
  if (!leak && count >= MIN_AREA && bw <= Math.floor(W * 0.80) && bh <= Math.floor(H * 0.35)) {
    return { x: (minX + maxX) / 2, y: (minY + maxY) / 2, box: { x: minX, y: minY, w: bw, h: bh }, confident: 1, seed: { x: seedX, y: seedY } };
  }
  return { x: seedX, y: seedY + FALLBACK_DY, box: { x: seedX - 15, y: seedY, w: 30, h: FALLBACK_DY * 2 }, confident: 0, seed: { x: seedX, y: seedY } };
}

function detect(img, tpl, forceBlob) {
  const n = normalize(img);
  const tf = templateFind(n, tpl);
  let piece, source, score = tf.score;
  if (!forceBlob && tf.score <= TPL_GOOD_SCORE) {
    piece = { box: { x: tf.x, y: tf.y, w: TPL_W, h: TPL_H }, x: tf.x + TPL_W * 0.5, y: tf.y + TPL_H };
    source = 0;
  } else {
    const fb = blobFindPiece(n);
    if (!fb) return { ok: false, norm: n, pieceScore: tf.score };
    piece = { box: fb, x: fb.x + fb.w * 0.5, y: fb.y + fb.h }; source = 1;
  }
  const target = targetFind(n, piece.box);
  if (!target) return { ok: false, norm: n, pieceScore: tf.score };
  const dist = Math.hypot(target.x - piece.x, target.y - piece.y);
  if (dist < MIN_DIST || dist > MAX_DIST) return { ok: false, norm: n, pieceScore: tf.score, piece, target, distance: dist };
  return { ok: true, norm: n, piece, target, source, score, distance: dist };
}

function drawDebug(n, r) {
  const d = Buffer.from(n.data);
  const W = n.W, H = n.H;
  const set = (x, y, cr, cg, cb) => { x = Math.round(x); y = Math.round(y); if (x < 0 || y < 0 || x >= W || y >= H) return; const i = (y * W + x) * 3; d[i] = cr; d[i + 1] = cg; d[i + 2] = cb; };
  const cross = (x, y, cr, cg, cb, s = 8) => { for (let k = -s; k <= s; k++) { set(x + k, y, cr, cg, cb); set(x, y + k, cr, cg, cb); } };
  const rect = (b, cr, cg, cb) => { const x0 = Math.round(b.x), y0 = Math.round(b.y), x1 = Math.round(b.x + b.w), y1 = Math.round(b.y + b.h); for (let x = x0; x <= x1; x++) { set(x, y0, cr, cg, cb); set(x, y1, cr, cg, cb); } for (let y = y0; y <= y1; y++) { set(x0, y, cr, cg, cb); set(x1, y, cr, cg, cb); } };
  if (r.piece) { rect(r.piece.box, 255, 60, 60); cross(r.piece.x, r.piece.y, 255, 0, 0, 10); }
  if (r.target) { rect(r.target.box, 80, 160, 255); cross(r.target.x, r.target.y, 0, 220, 0, 10); cross(r.target.seed.x, r.target.seed.y, 60, 60, 255, 5); }
  if (r.piece && r.target) {
    const dx = r.target.x - r.piece.x, dy = r.target.y - r.piece.y, len = Math.hypot(dx, dy);
    for (let t = 0; t <= len; t += 1) set(r.piece.x + dx * t / len, r.piece.y + dy * t / len, 255, 200, 0);
  }
  const rgba = Buffer.alloc(W * H * 4, 255);
  for (let i = 0, j = 0; i < W * H * 3; i += 3, j += 4) { rgba[j] = d[i]; rgba[j + 1] = d[i + 1]; rgba[j + 2] = d[i + 2]; rgba[j + 3] = 255; }
  return rgba;
}

function main() {
  const args = process.argv.slice(2);
  const input = args[0];
  if (!input) { console.log("usage: node tools/detect_test.cjs screenshot.png [--debug out.png] [--coeff K]"); process.exit(2); }
  let debugOut = null, K = 1.45, forceBlob = false;
  for (let i = 1; i < args.length; i++) {
    if (args[i] === "--debug") debugOut = args[++i];
    else if (args[i] === "--coeff") K = parseFloat(args[++i]);
    else if (args[i] === "--force-blob") forceBlob = true;
  }
  const img = decodePNG(fs.readFileSync(input));
  const tpl = loadTemplateMask();
  const r = detect(img, tpl, forceBlob);
  console.log(`image: ${img.width}x${img.height}  templateMask=${tpl.length}`);
  if (!r.ok) {
    console.log(`识别失败: pieceScore=${r.pieceScore === undefined ? "?" : r.pieceScore.toFixed(1)}${r.piece ? "" : " (棋子未找到)"}${r.target ? "" : " (目标未找到)"}${r.distance !== undefined ? " dist=" + r.distance.toFixed(1) : ""}`);
    process.exit(1);
  }
  console.log(`piece : (${r.piece.x.toFixed(1)}, ${r.piece.y.toFixed(1)}) source=${r.source === 0 ? "template" : "blob"} score=${r.score.toFixed(1)} box=[${r.piece.box.x},${r.piece.box.y},${r.piece.box.w},${r.piece.box.h}]`);
  console.log(`target: (${r.target.x.toFixed(1)}, ${r.target.y.toFixed(1)}) confident=${r.target.confident ? "yes" : "no(apex+26)"} box=[${r.target.box.x},${r.target.box.y},${r.target.box.w},${r.target.box.h}]`);
  console.log(`distance: ${r.distance.toFixed(1)} (归一化 375 宽像素)`);
  console.log(`press: ${(r.distance * K / 375).toFixed(3)} s  (K=${K}, 按压秒 = 距离 * K / 375)`);
  if (debugOut) { fs.writeFileSync(debugOut, encodePNG(r.norm.W, r.norm.H, drawDebug(r.norm, r))); console.log("debug ->", debugOut); }
}
if (require.main === module) main();
module.exports = { loadTemplateMask, detect, decodePNG, drawDebug };;
