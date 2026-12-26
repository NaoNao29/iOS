#!/usr/bin/env node
// 悬浮窗命中判定自检：验证 v1.1 的 hitTest 穿透逻辑。
// 对应 src/JumpHelper.m 里 JHOverlayWindow / JHOverlayRootView 的判定，
// 布局参数取 clampBarCenter + layoutHUD 的默认值。
const W = 1178 / 3, H = 2560 / 3;   // 1178x2560 @3x -> 392.67 x 853.33 pt

const BAR_W = 6 + 78 + 4 + 32 + 4 + 42 + 4 + 32 + 6;   // layoutHUD 累计出的宽度
const BAR_H = 40;
const topInset = 59;                                     // iPhone 18 Pro Max 安全区
const barCenter = { x: W / 2, y: topInset + 26 };
const bar = { x: barCenter.x - BAR_W / 2, y: barCenter.y - BAR_H / 2, w: BAR_W, h: BAR_H };
const sub = (dx, w, fontSizeIgnored) => ({ x: bar.x + 6 + dx, y: bar.y + 4, w, h: 32 });
const toggle = sub(0, 78);
const minus  = sub(82, 32);
const coeff  = sub(118, 42);
const plus   = sub(164, 32);

const inRect = (r, x, y) => x >= r.x && x <= r.x + r.w && y >= r.y && y <= r.y + r.h;

// JHOverlayRootView.hitTest：只遍历子视图，未命中返回 nil（不再兜底返回自身）
function rootHit(x, y) {
  if (inRect(bar, x, y)) {
    if (inRect(toggle, x, y)) return "toggleButton";
    if (inRect(minus, x, y)) return "minusButton";
    if (inRect(coeff, x, y)) return "coeffLabel";
    if (inRect(plus, x, y)) return "plusButton";
    return "bar";
  }
  return null;   // 注意：真实的 rootView 会返回 nil，不是 self
}

// JHOverlayWindow.hitTest：v == self 或 v == rootViewController.view 时返回 nil
function windowHit(x, y) {
  const inner = rootHit(x, y);
  if (inner) return inner;
  return null;   // 子视图没命中 -> super 返回 window 自己 -> 被覆写为 nil -> 穿透给微信窗口
}

const cases = [
  ["点聊天列表第一行", 200, 300, null],
  ["点聊天列表中部", 200, 450, null],
  ["点底部 tab『通讯录』", 130, 800, null],
  ["点底部 tab『我』", 330, 800, null],
  ["点顶部『＋』", 360, 70, null],
  ["点『自动跳』按钮", toggle.x + 20, toggle.y + 16, "toggleButton"],
  ["点『−』按钮", minus.x + 16, minus.y + 16, "minusButton"],
  ["点系数数字", coeff.x + 20, coeff.y + 16, "coeffLabel"],
  ["点『＋』按钮", plus.x + 16, plus.y + 16, "plusButton"],
  ["点悬浮条左侧空白边", bar.x + 3, bar.y + 20, "bar"],
];

let pass = 0, fail = 0;
console.log(`屏幕 ${W.toFixed(0)}x${H.toFixed(0)}pt，悬浮条 x=${bar.x.toFixed(0)} y=${bar.y.toFixed(0)} ${BAR_W}x${BAR_H}\n`);
for (const [name, x, y, want] of cases) {
  const got = windowHit(x, y);
  const ok = got === want;
  ok ? pass++ : fail++;
  console.log(`${ok ? "PASS" : "FAIL"} ${name} -> ${got === null ? "穿透到微信" : got}`);
}
// 额外：悬浮条必须避开识别扫描区 0.22H ~ 0.62H
const scanTop = H * 0.22, scanBottom = H * 0.62;
const barBottom = bar.y + bar.h;
const clear = barBottom < scanTop;
console.log(`\n${clear ? "PASS" : "FAIL"} 悬浮条底边 ${barBottom.toFixed(0)}pt < 识别扫描区顶 ${scanTop.toFixed(0)}pt`);
clear ? pass++ : fail++;

console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
