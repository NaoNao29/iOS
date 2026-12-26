// JumpDetect.h — 跳一跳画面识别（纯 C，无第三方依赖）
// 所有坐标都在“宽度归一化为 375 px”的空间里，和实际分辨率无关。
#ifndef JUMP_DETECT_H
#define JUMP_DETECT_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    int   ok;               // 1 = 棋子和目标都识别成功
    int   pieceSource;      // 0 = 模板匹配, 1 = 深蓝紫色块兜底
    int   targetConfident;  // 1 = 目标顶面颜色区域已闭合, 0 = 只用上沿估算
    int   anchorConfident;  // 1 = 脚下方块顶面中心已识别（用于落地误差反馈）
    float pieceScore;       // 模板匹配置信度（每像素平均 RGB 绝对差，越小越好）

    float pieceX, pieceY;   // 棋子底部中心（归一化坐标；长按也按这里）
    float pieceBoxX, pieceBoxY, pieceBoxW, pieceBoxH;

    float anchorX, anchorY; // 脚下方块顶面中心（anchorConfident=0 时等于棋子底部中心）

    float targetX, targetY; // 目标方块顶面中心
    float targetBoxX, targetBoxY, targetBoxW, targetBoxH;

    float distance;         // 起跳点(棋子底) -> 目标中心 的直线距离（归一化像素）
    float dx, dy;           // 同一段位移的水平/垂直分量（做落地误差用）
} JHDetectResult;

void JHDetectInit(void);

// 输入：屏幕截图 RGBA8888（行序从上到下，每像素 4 字节）。
// 输出：out（成功返回 1，失败返回 0）。
int JHDetectRGBA(const uint8_t *rgba, int width, int height, JHDetectResult *out);

int JHDetectLastNormWidth(void);
int JHDetectLastNormHeight(void);

#ifdef __cplusplus
}
#endif

#endif
