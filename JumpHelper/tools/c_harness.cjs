#!/usr/bin/env node
// C 逻辑一致性测试：把 src/JumpDetect.c 原样编译成可在本机运行的小程序，
// 用 testdata/ 下所有 PNG 输入跑一遍，并与 JS 移植版 (tools/detect_test.cjs) 结果对比。
// 需要本机有 cc/clang 且 Node 允许 child_process；不满足时打印 SKIP 并以 0 退出。
const fs = require("fs");
const path = require("path");
const { decodePNG, loadTemplateMask, detect } = require("./detect_test.cjs");

let spawnSync = null;
try {
  spawnSync = require("child_process").spawnSync;
  // iOS Node Worker 的 child_process 是“调用时抛错”的桩，这里提前探活。
  const probe = spawnSync("/usr/bin/true", [], { stdio: "ignore" });
  if (!probe || typeof probe.status !== "number") spawnSync = null;
} catch (e) {
  spawnSync = null;
}
if (!spawnSync) {
  console.log("SKIP: 当前 Node 沙箱禁用了 child_process，C 源未实测编译；在 Mac 上执行 sh build.sh 代替。");
  process.exit(0);
}

const root = path.join(__dirname, "..");
const tmp = path.join(__dirname, ".tmp-harness");
fs.mkdirSync(tmp, { recursive: true });
const runner = path.join(tmp, "runner.c");
const bin = path.join(tmp, "runner");

fs.writeFileSync(runner, [
  "#include <stdio.h>",
  "#include <stdlib.h>",
  "#include <string.h>",
  '#include "JumpDetect.h"',
  "int main(void) {",
  "    unsigned int w = 0, h = 0;",
  "    if (fread(&w, 4, 1, stdin) != 1 || fread(&h, 4, 1, stdin) != 1) return 2;",
  "    if (w == 0 || h == 0 || w > 8192 || h > 16384) return 2;",
  "    size_t n = (size_t)w * h * 4;",
  "    unsigned char *buf = (unsigned char *)malloc(n);",
  "    if (!buf) return 2;",
  "    if (fread(buf, 1, n, stdin) != n) { free(buf); return 2; }",
  "    JHDetectInit();",
  "    JHDetectResult r;",
  "    int ok = JHDetectRGBA(buf, (int)w, (int)h, &r);",
  "    free(buf);",
  '    if (!ok) { printf("0\\n"); return 0; }',
  '    printf("%d %d %d %.3f %.3f %.3f %.3f %.3f\\n",',
  "           r.ok, r.pieceSource, r.targetConfident,",
  "           r.pieceX, r.pieceY, r.targetX, r.targetY, r.distance);",
  "    return 0;",
  "}",
].join("\n"));

let cc = null;
for (const c of ["cc", "clang", "gcc"]) {
  const probe = spawnSync(c, ["--version"], { stdio: "ignore" });
  if (probe.status === 0) { cc = c; break; }
}
if (!cc) {
  console.log("SKIP: 本机没有 C 编译器（cc/clang/gcc），C 源未实测编译；在 Mac 上执行 sh build.sh 代替。");
  try { fs.rmSync(tmp, { recursive: true, force: true }); } catch (e) {}
  process.exit(0);
}
const comp = spawnSync(cc, ["-O2", "-I", path.join(root, "src"), runner,
  path.join(root, "src", "JumpDetect.c"), "-lm", "-o", bin], { encoding: "utf8" });
if (comp.status !== 0) {
  console.log("FAIL: C 编译失败"); console.log(comp.stderr); process.exit(1);
}

const tpl = loadTemplateMask();
const files = fs.readdirSync(path.join(root, "testdata")).filter(f => f.endsWith(".png")).sort();
let pass = 0, fail = 0;
for (const f of files) {
  const img = decodePNG(fs.readFileSync(path.join(root, "testdata", f)));
  const header = Buffer.alloc(8);
  header.writeUInt32LE(img.width, 0); header.writeUInt32LE(img.height, 4);
  const input = Buffer.concat([header, img.data]);
  const r = spawnSync(bin, [], { input, encoding: "utf8" });
  const js = detect(img, tpl);
  const line = (r.stdout || "").trim();
  if (line === "0") {
    const good = !js.ok;
    console.log(`${good ? "PASS" : "FAIL"} ${f} -> C: 识别失败  JS: ${js.ok ? "识别成功" : "识别失败"}`);
    good ? pass++ : fail++;
    continue;
  }
  const parts = line.split(/\s+/).map(Number);
  const good = js.ok &&
    Math.abs(parts[3] - js.piece.x) < 0.5 && Math.abs(parts[4] - js.piece.y) < 0.5 &&
    Math.abs(parts[5] - js.target.x) < 0.5 && Math.abs(parts[6] - js.target.y) < 0.5 &&
    Math.abs(parts[7] - js.distance) < 0.5;
  console.log(`${good ? "PASS" : "FAIL"} ${f} -> C: piece(${parts[3].toFixed(1)},${parts[4].toFixed(1)}) target(${parts[5].toFixed(1)},${parts[6].toFixed(1)}) dist ${parts[7].toFixed(1)} | JS: piece(${js.piece ? js.piece.x.toFixed(1) + "," + js.piece.y.toFixed(1) : "-"}) target(${js.target ? js.target.x.toFixed(1) + "," + js.target.y.toFixed(1) : "-"}) dist ${js.distance ? js.distance.toFixed(1) : "-"}`);
  good ? pass++ : fail++;
}
console.log(`\nC/JS 一致性：${pass} passed, ${fail} failed`);
try { fs.rmSync(tmp, { recursive: true, force: true }); } catch (e) {}
process.exit(fail ? 1 : 0);