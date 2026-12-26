#!/usr/bin/env node
// 把整个项目打成 tar.gz（纯 Node 实现 ustar + gzip），方便传到 Mac 上编译。
// 用法：node tools/pack.cjs   -> 生成 ../JumpHelper-1.1.0.tar.gz
const fs = require("fs");
const path = require("path");
const zlib = require("zlib");

const root = path.join(__dirname, "..");
const outFile = path.join(root, "..", "JumpHelper-1.1.0.tar.gz");
const prefix = "JumpHelper-1.1.0";

function walk(dir, list) {
  for (const name of fs.readdirSync(dir).sort()) {
    if (name === ".tmp-harness" || name === "build" || name === ".DS_Store") continue;
    const p = path.join(dir, name);
    const st = fs.statSync(p);
    if (st.isDirectory()) { walk(p, list); }
    else if (st.isFile()) list.push({ rel: path.relative(root, p).split(path.sep).join("/"), p, size: st.size, mtime: st.mtimeMs });
  }
}
const files = [];
walk(root, files);

function octal(n, len) {
  let s = n.toString(8);
  if (s.length > len - 1) s = s.slice(-(len - 1));
  return s.padStart(len - 1, "0") + "\0";
}
function header(name, size, mtime) {
  const b = Buffer.alloc(512, 0);
  b.write(name, 0, 100, "utf8");
  b.write(octal(0o644, 8), 100, 8, "ascii");
  b.write(octal(0, 8), 108, 8, "ascii");
  b.write(octal(0, 8), 116, 8, "ascii");
  b.write(octal(size, 12), 124, 12, "ascii");
  b.write(octal(Math.floor(mtime / 1000), 12), 136, 12, "ascii");
  b.write("        ", 148, 8, "ascii"); // checksum 占位 8 个空格
  b.write("0", 156, 1, "ascii");
  b.write("ustar\0" + "00", 257, 8, "ascii");
  b.write("root", 265, 32, "ascii");
  b.write("root", 297, 32, "ascii");
  b.write(octal(0, 8), 329, 8, "ascii");
  b.write(octal(0, 8), 337, 8, "ascii");
  let sum = 0;
  for (let i = 0; i < 512; i++) sum += b[i];
  b.write(sum.toString(8).padStart(6, "0") + "\0 ", 148, 8, "ascii");
  return b;
}
const chunks = [];
for (const f of files) {
  const data = fs.readFileSync(f.p);
  const name = prefix + "/" + f.rel;
  if (Buffer.byteLength(name) > 99) throw new Error("path too long for ustar: " + name);
  chunks.push(header(name, data.length, f.mtime));
  chunks.push(data);
  const pad = (512 - (data.length % 512)) % 512;
  if (pad) chunks.push(Buffer.alloc(pad, 0));
}
chunks.push(Buffer.alloc(1024, 0));
const tar = Buffer.concat(chunks);
const gz = zlib.gzipSync(tar, { level: 9 });
fs.writeFileSync(outFile, gz);
console.log(`packed ${files.length} files -> ${outFile} (${(gz.length / 1024).toFixed(1)} KB, tar ${(tar.length / 1024).toFixed(1)} KB)`);