#!/usr/bin/env node
// 回归测试：对 testdata/ 下所有截图跑识别，断言结果。
// 用法：node tools/run_tests.cjs
const fs = require("fs");
const path = require("path");
const { loadTemplateMask, detect, decodePNG } = require("./detect_test.cjs");

const root = path.join(__dirname, "..");
const tpl = loadTemplateMask();
const cases = [
  { file: "real_375x812.png", pieceX: 239.5, pieceY: 450, targetX: 148, targetY: 385, dist: 112.2 },
  { file: "real_1320x2858.png", pieceX: 239.5, pieceY: 450, targetX: 148, targetY: 385, dist: 112.2 },
  { file: "synth_375x812.png", pieceX: 163.5, pieceY: 505, targetX: 285, targetY: 260, dist: 273.5 },
  { file: "synth_1320x2858.png", pieceX: 163.5, pieceY: 505, targetX: 285, targetY: 260, dist: 273.5 },
];
function near(a, b, tol = 0.6) { return Math.abs(a - b) <= tol; }
let pass = 0, fail = 0;
for (const c of cases) {
  const p = path.join(root, "testdata", c.file);
  if (!fs.existsSync(p)) { console.log("MISSING", c.file); fail++; continue; }
  let good = false, detail = "";
  try {
    const r = detect(decodePNG(fs.readFileSync(p)), tpl);
    if (r.ok) {
      good = near(r.piece.x, c.pieceX) && near(r.piece.y, c.pieceY) &&
             near(r.target.x, c.targetX) && near(r.target.y, c.targetY) && near(r.distance, c.dist);
      detail = `piece(${r.piece.x.toFixed(1)},${r.piece.y.toFixed(1)}) target(${r.target.x.toFixed(1)},${r.target.y.toFixed(1)}) dist ${r.distance.toFixed(1)}`;
    } else detail = "detect returned ok=false";
  } catch (e) { detail = "exception: " + e.message; }
  console.log(`${good ? "PASS" : "FAIL"} ${c.file} -> ${detail}`);
  if (good) pass++; else fail++;
}
// 负例：空白图必须识别失败
const blank = path.join(root, "testdata", "blank_375x812.png");
if (fs.existsSync(blank)) {
  const r = detect(decodePNG(fs.readFileSync(blank)), tpl);
  const good = !r.ok;
  console.log(`${good ? "PASS" : "FAIL"} blank_375x812.png -> ${good ? "rejected" : "accepted (" + JSON.stringify(r.piece) + ")"}`);
  if (good) pass++; else fail++;
} else {
  console.log("NOTE blank_375x812.png not bundled; skipping negative case");
}
console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);