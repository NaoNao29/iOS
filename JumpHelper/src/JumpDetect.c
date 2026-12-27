// JumpDetect.c — 跳一跳画面识别实现【v1.1.0 算法，原样恢复】
//
// 管线：
//   1) 截图双线性缩放到 375 宽（归一化坐标系）。
//   2) 模板掩码 SAD 找棋子（只比模板里的深色像素）；失败时深蓝紫连通域兜底。
//   3) 目标方块：逐行取行背景中位数 → 第一个明显非背景横段（顶面上沿）→
//      同色泛洪得顶面包围盒 → 盒中心。泛洪失败用上沿 +26px 估算。
//   4) 距离 = 棋子底部中心 → 目标中心。按压秒 = 距离 × 系数 ÷ 375。

#include "JumpDetect.h"
#include "JumpTemplate.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define JH_NORM_W        375
#define JH_MAX_NORM_H    1400
#define JH_TPL_MASK_MAX  2048

// ---- v1.1.0 阈值，一个都没动 ----
#define JH_TPL_LUM_LIMIT      140
#define JH_TPL_GOOD_SCORE     62.0f
#define JH_TPL_SEARCH_X0      0.04f
#define JH_TPL_SEARCH_X1      0.96f
#define JH_TPL_SEARCH_Y0      0.22f
#define JH_TPL_SEARCH_Y1      0.82f
#define JH_TARGET_SCAN_Y0     0.24f
#define JH_TARGET_SCAN_Y1     0.78f
#define JH_TARGET_BG_DIFF     60
#define JH_TARGET_MIN_RUN     6
#define JH_TARGET_FACE_DIFF   45
#define JH_TARGET_MIN_AREA    250
#define JH_TARGET_FALLBACK_DY 26
#define JH_MIN_DISTANCE       20.0f
#define JH_MAX_DISTANCE       700.0f

static unsigned char s_ready = 0;
static int s_dotMode = 0;   // 0=标准(框→白点精修) 1=白点优先 2=不用白点

void JHDetectSetOrder(int mode) { s_dotMode = mode; }
int  JHDetectGetOrder(void) { return s_dotMode; }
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

// ---------------- 模板匹配找棋子 ----------------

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

// ---------------- 深蓝紫色块兜底找棋子 ----------------

static inline int JHIsPieceColor(const unsigned char *p) {
    int r = p[0], g = p[1], b = p[2];
    int lum = (r * 299 + g * 587 + b * 114) / 1000;
    return lum < 125 && (b - r) >= 14 && (b - g) >= 10;
}

static int JHBlobFindPiece(float *boxX, float *boxY, float *boxW, float *boxH) {
    const int W = s_normW, H = s_normH;
    int sy0 = (int)(H * 0.24f), sy1 = (int)(H * 0.86f);
    int sx0 = (int)(W * 0.05f), sx1 = (int)(W * 0.95f);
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

// ---------------- 目标方块定位 ----------------

static int JHMedian3(int *a, int n) {
    for (int i = 1; i < n; i++) {
        int v = a[i], j = i - 1;
        while (j >= 0 && a[j] > v) { a[j + 1] = a[j]; j--; }
        a[j + 1] = v;
    }
    return a[n / 2];
}

static void JHRowBackground(int y, int ex0, int ex1,
                            int *bgR, int *bgG, int *bgB) {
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


// 找包含 seedX 的最宽前景行（菱形顶面的水平中线）。
// 用于顶面不纯色的方块（魔方 3×3 贴纸、黄色纸盒、灰色箱）：泛洪只能框到一部分，
// 但「整行的前景宽度」在菱形中线处最大，直接给出中心。
static int JHWidestRun(int seedX, int seedY, int yLimit, int ex0, int ey0, int ex1, int ey1,
                       int feetY,
                       const int *bgR, const int *bgG, const int *bgB,
                       int *outCx, int *outCy, int *outW) {
    const int W = s_normW;
    int bestW = 0, bestY = -1, bestCx = seedX;
    for (int y = seedY; y <= yLimit && y < s_normH; y++) {
        if (y >= ey0 && y <= ey1) continue;           // 与棋子重叠的行跳过
        if (feetY > 0 && y > feetY - 6) break;        // 不越过棋子脚下往下找
        const unsigned char *row = &s_norm[(size_t)y * W * 3];
        int r = bgR[y], g = bgG[y], b = bgB[y];
        // 从 seedX 向左右扩，取包含 seedX 的前景段
        int cx0 = seedX;
        if (cx0 < 0 || cx0 >= W) break;
        {
            const unsigned char *p = &row[cx0 * 3];
            if (abs((int)p[0] - r) + abs((int)p[1] - g) + abs((int)p[2] - b) <= JH_TARGET_BG_DIFF) {
                continue;   // seedX 这一行不是前景（被贴纸缝/阴影打断）
            }
        }
        int l = seedX, rr = seedX;
        while (l - 1 >= 0) {
            const unsigned char *p = &row[(l - 1) * 3];
            if (abs((int)p[0] - r) + abs((int)p[1] - g) + abs((int)p[2] - b) <= JH_TARGET_BG_DIFF) break;
            l--;
        }
        while (rr + 1 < W) {
            const unsigned char *p = &row[(rr + 1) * 3];
            if (abs((int)p[0] - r) + abs((int)p[1] - g) + abs((int)p[2] - b) <= JH_TARGET_BG_DIFF) break;
            rr++;
        }
        int w = rr - l + 1;
        if (w > bestW) { bestW = w; bestY = y; bestCx = (l + rr) / 2; }
        // 宽度开始下降说明过了中线
        if (bestW > 0 && w < bestW - 2) break;
    }
    if (bestW < 40 || bestY < 0) return 0;
    *outCx = bestCx; *outCy = bestY; *outW = bestW;
    return 1;
}


// 方块顶面正中的白色小圆点（部分方块有）。找到就用它的质心当目标中心，
// 比按颜色包围盒估出来的中心更准。
static int JHFindWhiteDot(int bx0, int by0, int bx1, int by1, float *outX, float *outY) {
    const int W = s_normW;
    int sumX = 0, sumY = 0, cnt = 0;
    int dminX = W, dmaxX = -1, dminY = s_normH, dmaxY = -1;
    if (bx1 >= W) bx1 = W - 1;
    if (by1 >= s_normH) by1 = s_normH - 1;
    for (int y = by0; y <= by1; y++) {
        for (int x = bx0; x <= bx1; x++) {
            const unsigned char *p = &s_norm[((size_t)y * W + x) * 3];
            if (p[0] < 238 || p[1] < 238 || p[2] < 238) continue;
            int mx = p[0], mn = p[0];
            if (p[1] > mx) mx = p[1]; if (p[1] < mn) mn = p[1];
            if (p[2] > mx) mx = p[2]; if (p[2] < mn) mn = p[2];
            if (mx - mn > 18) continue;      // 不是纯白（偏色）
            sumX += x; sumY += y; cnt++;
            if (x < dminX) dminX = x; if (x > dmaxX) dmaxX = x;
            if (y < dminY) dminY = y; if (y > dmaxY) dmaxY = y;
        }
    }
    if (cnt < 4 || cnt > 900) return 0;                 // 太空/太大（白方块整面白）都不要
    int dw = dmaxX - dminX + 1, dh = dmaxY - dminY + 1;
    if (dw > 34 || dh > 34) return 0;                   // 不是小圆点
    if (dw > 3 * dh || dh > 3 * dw) return 0;           // 长条（白边/纸页）不要

    // 孤立性检查：点外围一圈应当基本不是白的，否则是白纸/白箱面的一块，不能当中心
    {
        int whiteRing = 0, ringAll = 0;
        for (int y = dminY - 4; y <= dmaxY + 4; y++) {
            if (y < 0 || y >= s_normH) continue;
            for (int x = dminX - 4; x <= dmaxX + 4; x++) {
                if (x < 0 || x >= W) continue;
                int insideX = (x >= dminX - 1 && x <= dmaxX + 1);
                int insideY = (y >= dminY - 1 && y <= dmaxY + 1);
                if (insideX && insideY) continue;       // 跳过点本身
                const unsigned char *q = &s_norm[((size_t)y * W + x) * 3];
                ringAll++;
                if (q[0] >= 238 && q[1] >= 238 && q[2] >= 238) whiteRing++;
            }
        }
        if (ringAll > 0 && (float)whiteRing / (float)ringAll > 0.45f) return 0;   // 周围也白 → 不是孤立点
    }
    *outX = (float)sumX / (float)cnt;
    *outY = (float)sumY / (float)cnt;
    return 1;
}

static int JHTargetFind(float pieceBoxX, float pieceBoxY, float pieceBoxW, float pieceBoxH,
                        float *outX, float *outY, float *outBoxX, float *outBoxY,
                        float *outBoxW, float *outBoxH, int *outConfident) {
    const int W = s_normW, H = s_normH;
    const int ex0 = (int)floorf(pieceBoxX) - 6;
    const int ex1 = (int)ceilf(pieceBoxX + pieceBoxW) + 6;
    const int ey0 = (int)floorf(pieceBoxY) - 6;
    const int ey1 = (int)ceilf(pieceBoxY + pieceBoxH) + 6;

    int seedX = -1, seedY = -1;
    const int yStart = (int)(H * JH_TARGET_SCAN_Y0);
    const int yEnd = (int)(H * JH_TARGET_SCAN_Y1);
    for (int pass = 0; pass < 2 && seedY < 0; pass++) {
    const int diffTh = (pass == 0) ? JH_TARGET_BG_DIFF : 32;   // 第二遍：白色方块/圆柱对浅色背景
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
                fg = d > diffTh;
                if (x >= ex0 && x <= ex1 && y >= ey0 && y <= ey1) fg = 0;
            }
            if (fg) {
                if (run == 0) runStart = x;
                run++;
            } else {
                if (run >= JH_TARGET_MIN_RUN) {
                    int cx = runStart + run / 2;
                    // 贴边的窄条（x<5%W 或 >95%W）是状态栏/UI 残影，不是方块（log 里 x=13 的假目标）
                    int inScore = (cx < (int)(W * 0.45f) && y < (int)(H * 0.30f));
                    if (!inScore && cx >= (int)(W * 0.05f) && cx <= (int)(W * 0.95f)) {
                        seedX = cx;
                        seedY = y;
                        break;
                    }
                }
                run = 0;
            }
        }
    }
    }
    if (seedY < 0) return 0;

    int sx = seedX, sy = seedY + 4;
    if (sy >= H) sy = H - 1;
    if (sx >= ex0 && sx <= ex1 && sy >= ey0 && sy <= ey1) {
        sx = ex1 + 4;
        if (sx >= W) return 0;
        if (sx >= ex0 && sx <= ex1 && sy >= ey0 && sy <= ey1) return 0;
    }
    const unsigned char *sp = &s_norm[((size_t)sy * W + sx) * 3];
    const int tr = sp[0], tg = sp[1], tb = sp[2];

    int yLimit = seedY + (int)(H * 0.22f);
    if (yLimit >= H) yLimit = H - 1;
    int yMin = seedY - 2; if (yMin < 0) yMin = 0;

    memset(s_seen, 0, (size_t)W * H);
    int count = 0, minX = W, maxX = -1, minY = H, maxY = -1;
    int sp2 = 0;
    int startIdx = sy * W + sx;
    s_stack[sp2++] = startIdx;
    s_seen[startIdx] = 1;
    int aborted = 0;
    while (sp2 > 0) {
        int cur = s_stack[--sp2];
        int cx = cur % W, cy = cur / W;
        const unsigned char *p = &s_norm[(size_t)cur * 3];
        int d = abs((int)p[0] - tr) + abs((int)p[1] - tg) + abs((int)p[2] - tb);
        if (d > JH_TARGET_FACE_DIFF) continue;
        count++;
        if (cx < minX) minX = cx;
        if (cx > maxX) maxX = cx;
        if (cy < minY) minY = cy;
        if (cy > maxY) maxY = cy;
        if (count > 90000) { aborted = 1; break; }
        int nbs[4] = { cur - 1, cur + 1, cur - W, cur + W };
        for (int k = 0; k < 4; k++) {
            int nx = cx + (k == 0 ? -1 : (k == 1 ? 1 : 0));
            int ny = cy + (k == 2 ? -1 : (k == 3 ? 1 : 0));
            if (nx < 0 || nx >= W || ny < yMin || ny > yLimit) continue;
            if (nx >= ex0 && nx <= ex1 && ny >= ey0 && ny <= ey1) continue;
            int ni = nbs[k];
            if (s_seen[ni]) continue;
            s_seen[ni] = 1;
            s_stack[sp2++] = ni;
        }
    }

    int bw = maxX - minX + 1, bh = maxY - minY + 1;

    // 泛洪框把棋子所在的方块整个包住了 → 这是脚下这块，不是目标
    {
        float feetX = pieceBoxX + pieceBoxW * 0.5f;
        float feetY = pieceBoxY + pieceBoxH;
        if (!aborted && feetX >= (float)minX && feetX <= (float)maxX &&
            feetY >= (float)minY - 4.0f && feetY <= (float)maxY + 4.0f) {
            return 0;
        }
    }

    // 泛洪框太小（魔方单块贴纸 32×18 之类）→ 用「最宽前景行」求真实中心
    if (!aborted && (bw < 70 || bh < 30)) {
        int bgR[2048], bgG[2048], bgB[2048];
        int yLim = seedY + (int)(H * 0.25f);
        if (yLim >= H) yLim = H - 1;
        for (int yy = seedY; yy <= yLim && yy < 2048; yy++) JHRowBackground(yy, ex0, ex1, &bgR[yy], &bgG[yy], &bgB[yy]);
        int cx = 0, cy = 0, wd = 0;
        int feetY1 = (int)(pieceBoxY + pieceBoxH);
        if (JHWidestRun(seedX, seedY, yLim, ex0, ey0, ex1, ey1, feetY1, bgR, bgG, bgB, &cx, &cy, &wd)) {
            *outX = (float)cx;
            *outY = (float)cy;
            *outBoxX = (float)(cx - wd / 2);
            *outBoxY = (float)cy;
            *outBoxW = (float)wd;
            *outBoxH = (float)(wd * 0.58f);
            *outConfident = 1;
            return 1;
        }
    }

    // 白点优先：直接用顶面白点定中心（不做泛洪）
    if (s_dotMode == 1) {
        int x0 = seedX - 45, x1 = seedX + 45;
        int y0 = seedY, y1 = seedY + (int)(H * 0.12f);
        if (x0 < 0) x0 = 0;
        if (x1 >= W) x1 = W - 1;
        if (y1 >= H) y1 = H - 1;
        float dx = 0, dy = 0;
        if (JHFindWhiteDot(x0, y0, x1, y1, &dx, &dy)) {
            *outX = dx;
            *outY = dy;
            *outBoxX = dx - 30.0f;
            *outBoxY = dy - 15.0f;
            *outBoxW = 60.0f;
            *outBoxH = 30.0f;
            *outConfident = 1;
            return 1;
        }
    }

    if (!aborted && count >= JH_TARGET_MIN_AREA &&
        bw <= (int)(W * 0.80f) && bh <= (int)(H * 0.35f)) {
        *outX = (float)(minX + maxX) / 2.0f;
        *outY = (float)(minY + maxY) / 2.0f;

        // 顶面是又宽又扁的菱形（参考截图 139×81，高/宽 ≈ 0.58）。
        // 如果泛洪把侧面也吞进来，框会变成「高 ≈ 宽」甚至更高，中心被拉向下方。
        // 这种情况用「上沿 + 0.29×宽」重算中心，而不是用 (y0+y1)/2。
        if (bh > 0.85f * (float)bw) {
            *outY = (float)minY + 0.29f * (float)bw;
        }

        // 顶面上有白色小圆点 → 用它的质心做中心（最准）；模式 2 时跳过
        if (s_dotMode != 2) {
            float dx = 0, dy = 0;
            if (JHFindWhiteDot(minX, minY, maxX, maxY, &dx, &dy)) {
                *outX = dx;
                *outY = dy;
            }
        }

        *outBoxX = (float)minX;
        *outBoxY = (float)minY;
        *outBoxW = (float)bw;
        *outBoxH = (float)bh;
        *outConfident = 1;
    } else {
        // 泛洪不可靠：先试最宽前景行
        int bgR[2048], bgG[2048], bgB[2048];
        int yLim = seedY + (int)(H * 0.25f);
        if (yLim >= H) yLim = H - 1;
        for (int yy = seedY; yy <= yLim && yy < 2048; yy++) JHRowBackground(yy, ex0, ex1, &bgR[yy], &bgG[yy], &bgB[yy]);
        int cx = 0, cy = 0, wd = 0;
        int feetY2 = (int)(pieceBoxY + pieceBoxH);
        if (JHWidestRun(seedX, seedY, yLim, ex0, ey0, ex1, ey1, feetY2, bgR, bgG, bgB, &cx, &cy, &wd)) {
            *outX = (float)cx;
            *outY = (float)cy;
            *outBoxX = (float)(cx - wd / 2);
            *outBoxY = (float)cy;
            *outBoxW = (float)wd;
            *outBoxH = (float)(wd * 0.58f);
            *outConfident = 1;
            return 1;
        }
        // 实在不行：用上沿估算中心
        *outX = (float)seedX;
        *outY = (float)seedY + (float)JH_TARGET_FALLBACK_DY;
        *outBoxX = (float)seedX - 15.0f;
        *outBoxY = (float)seedY;
        *outBoxW = 30.0f;
        *outBoxH = (float)JH_TARGET_FALLBACK_DY * 2.0f;
        *outConfident = 0;
    }
    return 1;
}

// ---------------- 对外入口 ----------------

int JHDetectRGBA(const uint8_t *rgba, int width, int height, JHDetectResult *out) {
    if (!out) return 0;
    memset(out, 0, sizeof(*out));
    JHDetectInit();
    if (!JHNormalize(rgba, width, height)) return 0;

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
        float fbX, fbY, fbW, fbH;
        if (JHBlobFindPiece(&fbX, &fbY, &fbW, &fbH)) {
            bx = fbX; by = fbY; bw = fbW; bh = fbH;
            px = fbX + fbW * 0.5f;
            py = fbY + fbH;
            havePiece = 1;
            source = 1;
        }
    }
    if (!havePiece) return 0;

    float gx = 0, gy = 0, gbx = 0, gby = 0, gbw = 0, gbh = 0;
    int confident = 0;
    if (!JHTargetFind(bx, by, bw, bh, &gx, &gy, &gbx, &gby, &gbw, &gbh, &confident)) return 0;

    float dist = hypotf(gx - px, gy - py);
    if (dist < JH_MIN_DISTANCE || dist > JH_MAX_DISTANCE) return 0;

    out->ok = 1;
    out->pieceSource = source;
    out->targetConfident = confident;
    out->pieceScore = score;
    out->pieceX = px; out->pieceY = py;
    out->pieceBoxX = bx; out->pieceBoxY = by; out->pieceBoxW = bw; out->pieceBoxH = bh;
    out->targetX = gx; out->targetY = gy;
    out->targetBoxX = gbx; out->targetBoxY = gby; out->targetBoxW = gbw; out->targetBoxH = gbh;
    out->distance = dist;
    return 1;
}
