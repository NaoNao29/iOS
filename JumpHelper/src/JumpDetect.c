// JumpDetect.c — 跳一跳画面识别实现（纯 C）
//
// 管线：
//   1) 截图双线性缩放到 375 宽（归一化坐标系）。
//   2) 模板掩码 SAD 找棋子；分数差时退回“深蓝紫窄高连通域”兜底。
//   3) 目标方块：逐行取行背景中位数 → 找自上而下第一个明显不是背景的
//      横向连续段（目标顶面上沿）→ 同色泛洪得到顶面包围盒 → 盒中心为目标中心。
//   4) 额外输出 “脚下方块中心”(anchor)：用于落地误差反馈与自适应增益。
//
// 坐标系：一律归一化到 375 宽。距离单位 = 归一化像素。

#include "JumpDetect.h"
#include "JumpTemplate.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define JH_NORM_W        375
#define JH_MAX_NORM_H    1400
#define JH_TPL_MASK_MAX  2048

// ---- 棋子模板匹配 ----
#define JH_TPL_LUM_LIMIT      140
#define JH_TPL_GOOD_SCORE     62.0f
#define JH_TPL_SEARCH_X0      0.00f   // 棋子可能站在贴边的方块上，全宽搜索
#define JH_TPL_SEARCH_X1      1.00f
#define JH_TPL_SEARCH_Y0      0.18f
#define JH_TPL_SEARCH_Y1      0.86f

// ---- 目标方块 ----
#define JH_TARGET_SCAN_Y0     0.22f
#define JH_TARGET_SCAN_Y1     0.70f
#define JH_TARGET_BG_DIFF     60
#define JH_TARGET_MIN_RUN     6
#define JH_TARGET_FACE_DIFF   45
#define JH_TARGET_MIN_AREA    250   // 宽容：魔方单块贴纸/唱片圆盘也能收
#define JH_TARGET_FALLBACK_DY 26    // 泛洪失败时，用上沿往下估算中心

// ---- 脚下方块（anchor） ----
#define JH_ANCHOR_SEEDS       3
#define JH_ANCHOR_SEED_DY0    0.010f
#define JH_ANCHOR_SEED_STEP   0.014f
#define JH_ANCHOR_MIN_AREA    320
#define JH_ANCHOR_MIN_BW      0.16f
#define JH_ANCHOR_MAX_BW      0.88f
#define JH_ANCHOR_MAX_BH      0.30f
#define JH_ANCHOR_MAX_DX      0.28f

#define JH_MIN_DISTANCE       25.0f
#define JH_MAX_DISTANCE       700.0f

typedef struct { int x0, y0, x1, y1; } JHRect;

#ifndef JH_MIN
#define JH_MIN(a, b) ((a) < (b) ? (a) : (b))
#define JH_MAX(a, b) ((a) > (b) ? (a) : (b))
#endif

static unsigned char s_ready = 0;
static int s_tplN = 0;
static unsigned char s_tplX[JH_TPL_MASK_MAX];
static unsigned char s_tplY[JH_TPL_MASK_MAX];
static unsigned char s_tplR[JH_TPL_MASK_MAX];
static unsigned char s_tplG[JH_TPL_MASK_MAX];
static unsigned char s_tplB[JH_TPL_MASK_MAX];

static unsigned char s_norm[JH_NORM_W * JH_MAX_NORM_H * 3];
static unsigned char s_seen[JH_NORM_W * JH_MAX_NORM_H];
static int           s_stack[JH_NORM_W * JH_MAX_NORM_H];
static int           s_normW = JH_NORM_W;
static int           s_normH = 0;

void JHDetectInit(void) {
    if (s_ready) return;
    s_tplN = 0;
    for (int y = 0; y < JH_TPL_H; y++) {
        for (int x = 0; x < JH_TPL_W; x++) {
            const unsigned char *p = &kJHTemplateRGB[(y * JH_TPL_W + x) * 3];
            int lum = (p[0] * 299 + p[1] * 587 + p[2] * 114) / 1000;
            if (lum < JH_TPL_LUM_LIMIT && s_tplN < JH_TPL_MASK_MAX) {
                s_tplX[s_tplN] = (unsigned char)x;
                s_tplY[s_tplN] = (unsigned char)y;
                s_tplR[s_tplN] = p[0];
                s_tplG[s_tplN] = p[1];
                s_tplB[s_tplN] = p[2];
                s_tplN++;
            }
        }
    }
    s_ready = 1;
}

int JHDetectLastNormWidth(void) { return s_normW; }
int JHDetectLastNormHeight(void) { return s_normH; }

static inline int JHI(int v) { return v < 0 ? 0 : (v > 255 ? 255 : v); }

static int JHNormalize(const uint8_t *rgba, int w, int h) {
    if (!rgba || w < 16 || h < 16) return 0;
    int nh = (int)lroundf((float)h * (float)JH_NORM_W / (float)w);
    if (nh < 16) return 0;
    if (nh > JH_MAX_NORM_H) nh = JH_MAX_NORM_H;
    s_normW = JH_NORM_W;
    s_normH = nh;
    const float sx = (float)w / (float)JH_NORM_W;
    const float sy = (float)h / (float)nh;
    for (int y = 0; y < nh; y++) {
        float fy = (y + 0.5f) * sy - 0.5f;
        int y0 = (int)floorf(fy);
        float wy = fy - (float)y0;
        if (y0 < 0) { y0 = 0; wy = 0; }
        int y1 = y0 + 1;
        if (y1 > h - 1) y1 = h - 1;
        if (y0 > h - 1) y0 = h - 1;
        const uint8_t *row0 = rgba + (size_t)y0 * w * 4;
        const uint8_t *row1 = rgba + (size_t)y1 * w * 4;
        unsigned char *dst = &s_norm[(size_t)y * JH_NORM_W * 3];
        for (int x = 0; x < JH_NORM_W; x++) {
            float fx = (x + 0.5f) * sx - 0.5f;
            int x0 = (int)floorf(fx);
            float wx = fx - (float)x0;
            if (x0 < 0) { x0 = 0; wx = 0; }
            int x1 = x0 + 1;
            if (x1 > w - 1) x1 = w - 1;
            if (x0 > w - 1) x0 = w - 1;
            for (int c = 0; c < 3; c++) {
                float a = row0[x0 * 4 + c] * (1.0f - wx) + row0[x1 * 4 + c] * wx;
                float b = row1[x0 * 4 + c] * (1.0f - wx) + row1[x1 * 4 + c] * wx;
                dst[x * 3 + c] = (unsigned char)JHI((int)lroundf(a * (1.0f - wy) + b * wy));
            }
        }
    }
    return 1;
}

/* ---------------- 棋子：模板掩码 SAD ---------------- */

static int JHTemplateSAD(int tx, int ty) {
    const unsigned char *base = s_norm + (size_t)ty * JH_NORM_W * 3 + (size_t)tx * 3;
    int sad = 0;
    for (int k = 0; k < s_tplN; k++) {
        const unsigned char *p = base + (size_t)s_tplY[k] * JH_NORM_W * 3 + (size_t)s_tplX[k] * 3;
        int d = p[0] - s_tplR[k]; if (d < 0) d = -d; sad += d;
        d = p[1] - s_tplG[k]; if (d < 0) d = -d; sad += d;
        d = p[2] - s_tplB[k]; if (d < 0) d = -d; sad += d;
        if (sad > 0x3fffffff) break;
    }
    return sad;
}

static int JHTemplateFind(int *outX, int *outY, float *outScore) {
    if (s_tplN <= 0) return 0;
    const int H = s_normH;
    int x0 = (int)(JH_NORM_W * JH_TPL_SEARCH_X0);
    int x1 = (int)(JH_NORM_W * JH_TPL_SEARCH_X1) - JH_TPL_W;
    int y0 = (int)(H * JH_TPL_SEARCH_Y0);
    int y1 = (int)(H * JH_TPL_SEARCH_Y1) - JH_TPL_H;
    if (x1 <= x0 || y1 <= y0) return 0;

    int bestSAD = 0x3fffffff, bx = x0, by = y0;
    const int step = 4;
    for (int ty = y0; ty <= y1; ty += step) {
        for (int tx = x0; tx <= x1; tx += step) {
            int sad = JHTemplateSAD(tx, ty);
            if (sad < bestSAD) { bestSAD = sad; bx = tx; by = ty; }
        }
    }
    int rx0 = bx - step, rx1 = bx + step, ry0 = by - step, ry1 = by + step;
    if (rx0 < x0) rx0 = x0;
    if (rx1 > x1) rx1 = x1;
    if (ry0 < y0) ry0 = y0;
    if (ry1 > y1) ry1 = y1;
    for (int ty = ry0; ty <= ry1; ty++) {
        for (int tx = rx0; tx <= rx1; tx++) {
            int sad = JHTemplateSAD(tx, ty);
            if (sad < bestSAD) { bestSAD = sad; bx = tx; by = ty; }
        }
    }
    *outX = bx; *outY = by;
    *outScore = (float)bestSAD / (float)s_tplN;
    return 1;
}

/* ---------------- 棋子兜底：深蓝紫连通域 ---------------- */

static inline int JHIsPieceColor(const unsigned char *p) {
    int r = p[0], g = p[1], b = p[2];
    int lum = (r * 299 + g * 587 + b * 114) / 1000;
    return lum < 125 && (b - r) >= 14 && (b - g) >= 10;
}

static int JHBlobFindPiece(float *boxX, float *boxY, float *boxW, float *boxH) {
    const int W = s_normW, H = s_normH;
    int sy0 = (int)(H * 0.20f), sy1 = (int)(H * 0.88f);
    int sx0 = 0, sx1 = W - 1;
    if (sy1 >= H) sy1 = H - 1;
    if (sx1 >= W) sx1 = W - 1;
    memset(s_seen, 0, (size_t)W * H);

    long bestScore = -1;
    int bMinX = 0, bMinY = 0, bMaxX = 0, bMaxY = 0;
    for (int y = sy0; y <= sy1; y++) {
        for (int x = sx0; x <= sx1; x++) {
            int idx = y * W + x;
            if (s_seen[idx]) continue;
            const unsigned char *p = &s_norm[(size_t)idx * 3];
            if (!JHIsPieceColor(p)) { s_seen[idx] = 1; continue; }
            int sp = 0;
            s_stack[sp++] = idx;
            s_seen[idx] = 1;
            int minX = x, maxX = x, minY = y, maxY = y, area = 0;
            while (sp > 0) {
                int cur = s_stack[--sp];
                int cx = cur % W, cy = cur / W;
                area++;
                if (cx < minX) minX = cx;
                if (cx > maxX) maxX = cx;
                if (cy < minY) minY = cy;
                if (cy > maxY) maxY = cy;
                int nbs[4] = { cur - 1, cur + 1, cur - W, cur + W };
                for (int k = 0; k < 4; k++) {
                    int nx = cx + (k == 0 ? -1 : (k == 1 ? 1 : 0));
                    int ny = cy + (k == 2 ? -1 : (k == 3 ? 1 : 0));
                    if (nx < sx0 || nx > sx1 || ny < sy0 || ny > sy1) continue;
                    int ni = nbs[k];
                    if (s_seen[ni]) continue;
                    if (!JHIsPieceColor(&s_norm[(size_t)ni * 3])) { s_seen[ni] = 1; continue; }
                    s_seen[ni] = 1;
                    s_stack[sp++] = ni;
                }
            }
            int bw = maxX - minX + 1, bh = maxY - minY + 1;
            if (area < 60) continue;
            if (bw < 7 || bw > 46) continue;
            if (bh < 14 || bh > 130) continue;
            if (bh * 5 < bw * 6) continue;
            int ccy = (minY + maxY) / 2;
            if (ccy < (int)(H * 0.25f) || ccy > (int)(H * 0.86f)) continue;
            long score = (long)area * (long)bh;
            if (score > bestScore) {
                bestScore = score;
                bMinX = minX; bMinY = minY; bMaxX = maxX; bMaxY = maxY;
            }
        }
    }
    if (bestScore < 0) return 0;
    *boxX = (float)bMinX;
    *boxY = (float)bMinY;
    *boxW = (float)(bMaxX - bMinX + 1);
    *boxH = (float)(bMaxY - bMinY + 1);
    return 1;
}

/* ---------------- 通用：同色泛洪 ---------------- */

static inline int JHInRect(int x, int y, int x0, int y0, int x1, int y1) {
    return x >= x0 && x <= x1 && y >= y0 && y <= y1;
}

// 从 (sx,sy) 泛洪；跳过 [ex0..ex1][ey0..ey1]；行范围 [yMin,yMax]；宽高上限 [maxW,maxH]
static int JHFlood(int sx, int sy, int diffTh, int yMin, int yMax,
                   int ex0, int ey0, int ex1, int ey1,
                   int maxW, int maxH, JHRect *out) {
    const int W = s_normW, H = s_normH;
    if (sx < 0 || sx >= W || sy < 0 || sy >= H) return 0;
    if (yMin < 0) yMin = 0;
    if (yMax > H - 1) yMax = H - 1;
    if (yMin > yMax) return 0;
    if (JHInRect(sx, sy, ex0, ey0, ex1, ey1)) return 0;

    const unsigned char *sp = &s_norm[((size_t)sy * W + sx) * 3];
    const int tr = sp[0], tg = sp[1], tb = sp[2];

    memset(s_seen, 0, (size_t)W * H);
    int top = 0;
    const int start = sy * W + sx;
    s_stack[top++] = start;
    s_seen[start] = 1;
    int count = 0, minX = W, maxX = -1, minY = H, maxY = -1;
    while (top > 0) {
        int cur = s_stack[--top];
        int cx = cur % W, cy = cur / W;
        const unsigned char *p = &s_norm[(size_t)cur * 3];
        int d = abs((int)p[0] - tr) + abs((int)p[1] - tg) + abs((int)p[2] - tb);
        if (d > diffTh) continue;
        count++;
        if (count > 90000) return 0;
        if (cx < minX) minX = cx;
        if (cx > maxX) maxX = cx;
        if (cy < minY) minY = cy;
        if (cy > maxY) maxY = cy;
        if (maxX - minX + 1 > maxW || maxY - minY + 1 > maxH) return 0;
        int nbs[4] = { cur - 1, cur + 1, cur - W, cur + W };
        for (int k = 0; k < 4; k++) {
            int nx = cx + (k == 0 ? -1 : (k == 1 ? 1 : 0));
            int ny = cy + (k == 2 ? -1 : (k == 3 ? 1 : 0));
            if (nx < 0 || nx >= W || ny < yMin || ny > yMax) continue;
            if (JHInRect(nx, ny, ex0, ey0, ex1, ey1)) continue;
            int ni = nbs[k];
            if (s_seen[ni]) continue;
            s_seen[ni] = 1;
            s_stack[top++] = ni;
        }
    }
    if (count < 1) return 0;
    out->x0 = minX; out->y0 = minY; out->x1 = maxX; out->y1 = maxY;
    return 1;
}

/* ---------------- 脚下方块中心（anchor） ---------------- */

// 在棋子脚底下方找它站着的那块方块顶面，返回顶面中心。
// 用于“落地误差反馈”，从而做自适应增益。
static int JHFindAnchor(float pieceCx, float pieceBottomY,
                        int ex0, int ey0, int ex1, int ey1,
                        float *outX, float *outY) {
    const int W = s_normW, H = s_normH;
    const int minBw = (int)(W * JH_ANCHOR_MIN_BW);
    const int maxBw = (int)(W * JH_ANCHOR_MAX_BW);
    const int maxBh = (int)(H * JH_ANCHOR_MAX_BH);
    const int maxDx = (int)(W * JH_ANCHOR_MAX_DX);
    const int yMin = (int)(pieceBottomY - H * 0.03f);
    const int yMax = (int)(pieceBottomY + H * 0.26f);

    int sx = (int)lroundf(pieceCx);
    if (sx < 2) sx = 2;
    if (sx > W - 3) sx = W - 3;

    int bestArea = -1;
    JHRect best = {0, 0, 0, 0};

    for (int k = 0; k < JH_ANCHOR_SEEDS; k++) {
        int sy = (int)(pieceBottomY + (JH_ANCHOR_SEED_DY0 + (float)k * JH_ANCHOR_SEED_STEP) * (float)H);
        if (sy < yMin) sy = yMin;
        if (sy > yMax) break;
        if (JHInRect(sx, sy, ex0, ey0, ex1, ey1)) {
            sy = ey1 + 3;
            if (sy > yMax) break;
        }
        if (sy < 0 || sy >= H) continue;

        // 注意：不能用“左右 9px 是不是同色”判断脚下是否空白 ——
        // 站在大方块顶面中央时左右 9px 仍是方块本身，颜色一致（dbg≈0），
        // 会把真正有效的种子全部否掉（v1.2.0 的 anchor 大面积失效就是这个原因）。
        // 改为：直接泛洪，用后面的宽度/高度/面积/中心偏差做校验。

        JHRect box;
        if (!JHFlood(sx, sy, JH_TARGET_FACE_DIFF, yMin, yMax,
                     ex0, ey0, ex1, ey1, maxBw, maxBh, &box)) continue;
        int bw = box.x1 - box.x0 + 1, bh = box.y1 - box.y0 + 1;
        if (bw < minBw || bw > maxBw || bh > maxBh) continue;
        int area = bw * bh;
        if (area < JH_ANCHOR_MIN_AREA) continue;
        float cx = (float)(box.x0 + box.x1) * 0.5f;
        if (fabsf(cx - pieceCx) > (float)maxDx) continue;
        if (area > bestArea) { bestArea = area; best = box; }
    }
    if (bestArea < 0) return 0;

    // 有效性校验：棋子的脚必须真的落在这块顶面的包围盒上。
    // 没有这一步，画面里同色的相邻方块会被泛洪并进来，anchor 量到隔壁块，
    // 落地偏差就出现 -95 / +44 这种超过整块宽度的假值（v1.3.2 的 CSV 就是这样）。
    {
        int feetX = (int)lroundf(pieceCx);
        int feetY = (int)lroundf(pieceBottomY);
        int padX = 4;
        int padYup = 12, padYdown = 12;
        if (feetX < best.x0 + padX || feetX > best.x1 - padX) return 0;
        if (feetY < best.y0 - padYup || feetY > best.y1 + padYdown) return 0;
    }

    *outX = (float)(best.x0 + best.x1) * 0.5f;
    *outY = (float)(best.y0 + best.y1) * 0.5f;
    return 1;
}

/* ---------------- 目标方块 ---------------- */

static int JHMedian3(int *a, int n) {
    for (int i = 1; i < n; i++) {
        int v = a[i], j = i - 1;
        while (j >= 0 && a[j] > v) { a[j + 1] = a[j]; j--; }
        a[j + 1] = v;
    }
    return a[n / 2];
}

static void JHRowBackground(int y, int ex0, int ex1, int *bgR, int *bgG, int *bgB) {
    int rs[128], gs[128], bs[128], n = 0;
    const unsigned char *row = &s_norm[(size_t)y * s_normW * 3];
    for (int x = 0; x < s_normW && n < 128; x += 4) {
        if (x >= ex0 - 10 && x <= ex1 + 10) continue;
        rs[n] = row[x * 3 + 0];
        gs[n] = row[x * 3 + 1];
        bs[n] = row[x * 3 + 2];
        n++;
    }
    if (n == 0) { *bgR = 220; *bgG = 220; *bgB = 220; return; }
    *bgR = JHMedian3(rs, n);
    *bgG = JHMedian3(gs, n);
    *bgB = JHMedian3(bs, n);
}

static int JHTargetFind(float pbx, float pby, float pbw, float pbh,
                        float *outX, float *outY,
                        float *obx, float *oby, float *obw, float *obh,
                        int *outConfident) {
    const int W = s_normW, H = s_normH;
    const int ex0 = (int)floorf(pbx) - 6;
    const int ex1 = (int)ceilf(pbx + pbw) + 6;
    const int ey0 = (int)floorf(pby) - 6;
    const int ey1 = (int)ceilf(pby + pbh) + 6;

    int seedX = -1, seedY = -1;
    const int yStart = (int)(H * JH_TARGET_SCAN_Y0);
    const int yEnd = (int)(H * JH_TARGET_SCAN_Y1);
    for (int y = yStart; y <= yEnd && seedY < 0; y++) {
        int bgR, bgG, bgB;
        JHRowBackground(y, ex0, ex1, &bgR, &bgG, &bgB);
        const unsigned char *row = &s_norm[(size_t)y * W * 3];
        int run = 0, runStart = 0;
        for (int x = 0; x <= W; x++) {
            int fg = 0;
            if (x < W) {
                const unsigned char *p = &row[x * 3];
                int d = abs((int)p[0] - bgR) + abs((int)p[1] - bgG) + abs((int)p[2] - bgB);
                fg = d > JH_TARGET_BG_DIFF;
                if (JHInRect(x, y, ex0, ey0, ex1, ey1)) fg = 0;
            }
            if (fg) {
                if (run == 0) runStart = x;
                run++;
            } else {
                if (run >= JH_TARGET_MIN_RUN) {
                    seedX = runStart + run / 2;
                    seedY = y;
                    break;
                }
                run = 0;
            }
        }
    }
    if (seedY < 0) return 0;

    int sx = seedX, sy = seedY + 4;
    if (sy >= H) sy = H - 1;
    if (JHInRect(sx, sy, ex0, ey0, ex1, ey1)) {
        sx = ex1 + 4;
        if (sx >= W) return 0;
        if (JHInRect(sx, sy, ex0, ey0, ex1, ey1)) return 0;
    }

    int yLimit = seedY + (int)(H * 0.22f);
    if (yLimit >= H) yLimit = H - 1;
    int yMin = seedY - 2;
    if (yMin < 0) yMin = 0;

    JHRect box;
    if (JHFlood(sx, sy, JH_TARGET_FACE_DIFF, yMin, yLimit,
                ex0, ey0, ex1, ey1, (int)(W * 0.88f), (int)(H * 0.36f), &box)) {
        int bw = box.x1 - box.x0 + 1, bh = box.y1 - box.y0 + 1;
        if (bw * bh >= JH_TARGET_MIN_AREA) {
            *outX = (float)(box.x0 + box.x1) * 0.5f;
            *outY = (float)(box.y0 + box.y1) * 0.5f;
            *obx = (float)box.x0; *oby = (float)box.y0;
            *obw = (float)bw; *obh = (float)bh;
            *outConfident = 1;
            return 1;
        }
    }

    // 特殊方块（魔方 3×3 贴纸 / 唱片圆盘 / 贴纸盒）：顶面不是单一颜色，
    // 泛洪框不住整块，用顶面上沿往下 JH_TARGET_FALLBACK_DY 估算中心。
    *outX = (float)seedX;
    *outY = (float)seedY + (float)JH_TARGET_FALLBACK_DY;
    *obx = (float)seedX - 15.0f;
    *oby = (float)seedY;
    *obw = 30.0f;
    *obh = (float)JH_TARGET_FALLBACK_DY * 2.0f;
    *outConfident = 0;
    return 1;
}

/* ---------------- 对外入口 ---------------- */

int JHDetectRGBA(const uint8_t *rgba, int width, int height, JHDetectResult *out) {
    if (!out) return 0;
    memset(out, 0, sizeof(*out));
    JHDetectInit();
    if (!JHNormalize(rgba, width, height)) return 0;

    // 棋子
    int tx = 0, ty = 0;
    float score = 1e9f;
    int havePiece = 0;
    float px = 0, py = 0, bx = 0, by = 0, bw = 0, bh = 0;
    int source = 0;
    if (JHTemplateFind(&tx, &ty, &score) && score <= JH_TPL_GOOD_SCORE) {
        bx = (float)tx; by = (float)ty;
        bw = (float)JH_TPL_W; bh = (float)JH_TPL_H;
        px = (float)tx + (float)JH_TPL_W * 0.5f;
        py = (float)ty + (float)JH_TPL_H;
        havePiece = 1;
        source = 0;
    } else {
        float fx, fy, fw, fh;
        if (JHBlobFindPiece(&fx, &fy, &fw, &fh)) {
            bx = fx; by = fy; bw = fw; bh = fh;
            px = fx + fw * 0.5f;
            py = fy + fh;
            havePiece = 1;
            source = 1;
        }
    }
    if (!havePiece) return 0;

    // 脚下方块中心（anchor）
    int ax0 = (int)floorf(bx) - 6, ay0 = (int)floorf(by) - 6;
    int ax1 = (int)ceilf(bx + bw) + 6, ay1 = (int)ceilf(by + bh) + 6;
    float anchorX = px, anchorY = py;
    int anchorOk = JHFindAnchor(px, py, ax0, ay0, ax1, ay1, &anchorX, &anchorY);

    // 目标
    float gx, gy, gbx, gby, gbw, gbh;
    int confident = 0;
    if (!JHTargetFind(bx, by, bw, bh, &gx, &gy, &gbx, &gby, &gbw, &gbh, &confident)) return 0;

    float dist = hypotf(gx - px, gy - py);
    if (dist < JH_MIN_DISTANCE || dist > JH_MAX_DISTANCE) return 0;

    out->ok = 1;
    out->pieceSource = source;
    out->targetConfident = confident;
    out->anchorConfident = anchorOk;
    out->pieceScore = score;
    out->pieceX = px; out->pieceY = py;
    out->pieceBoxX = bx; out->pieceBoxY = by; out->pieceBoxW = bw; out->pieceBoxH = bh;
    out->anchorX = anchorX; out->anchorY = anchorY;
    out->targetX = gx; out->targetY = gy;
    out->targetBoxX = gbx; out->targetBoxY = gby; out->targetBoxW = gbw; out->targetBoxH = gbh;
    out->distance = dist;
    out->dx = gx - px;
    out->dy = gy - py;
    return 1;
}
