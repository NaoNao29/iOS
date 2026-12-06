#!/usr/bin/env python3
"""DouyinHelper v1.52 edit script.

1. Version bump 1.51 -> 1.52 (DH_PLUGIN_VERSION; control handled separately).
2. Settings version display reads DH_PLUGIN_VERSION (no more hardcoded v1.51).
3. New switch: related-search/collection bar background transparency
   (doc "4. 背景透明的实现"), default ON, tag 279, section 11 row 3.
4. Implementation: subtree walk + backdrop test + clear/restore, UIControl
   subtrees skipped; hooks on the two bar classes' layoutSubviews +
   didMoveToWindow (UIView-inherited, v16@0:8 — same methods the v1.39-1.50
   code hooked on these classes and ran on-device).
5. Diagnostic section "【相关搜索/合集背景透明】".

All replacements assert exactly one occurrence.
"""

PATH = "/home/hatch/workspace/douyin-helper/Tweak.xm"

def rep(src, old, new, name):
    n = src.count(old)
    assert n == 1, "%s: expected 1 occurrence, found %d" % (name, n)
    return src.replace(old, new)

def main():
    with open(PATH, "r", encoding="utf-8") as f:
        src = f.read()
    orig_lines = src.count("\n")

    # ---- 1. version bump ----
    src = rep(src, '#define DH_PLUGIN_VERSION @"1.51"',
              '#define DH_PLUGIN_VERSION @"1.52"', "version-define")

    # ---- 2. forward declaration for the diagnostic helper ----
    src = rep(src,
              "static void DHShowDiagnosis(void);\n",
              "static void DHShowDiagnosis(void);\n"
              "// v1.52: related-search/collection bar background transparency.\n"
              "static NSInteger DHRelatedBarLiveClearedCount(void);\n",
              "fwd-live-count")

    # ---- 3. switch helper (default ON), after DHShareHideEnabled ----
    src = rep(src,
              'static BOOL DHShareHideEnabled(void) {\n'
              '    if ([DHDefaults() objectForKey:@"DouyinHelperHideCreateGroup"] == nil) return YES;\n'
              '    return [DHDefaults() boolForKey:@"DouyinHelperHideCreateGroup"];\n'
              '}\n',
              'static BOOL DHShareHideEnabled(void) {\n'
              '    if ([DHDefaults() objectForKey:@"DouyinHelperHideCreateGroup"] == nil) return YES;\n'
              '    return [DHDefaults() boolForKey:@"DouyinHelperHideCreateGroup"];\n'
              '}\n'
              '\n'
              '// v1.52: related-search/collection bar background transparency,\n'
              '// default ON (trial build — the user wants to see the effect\n'
              '// immediately; turning it off restores the original colours\n'
              '// through the layoutSubviews restore path).\n'
              'static BOOL DHRelatedBarTransparentEnabled(void) {\n'
              '    if ([DHDefaults() objectForKey:@"DouyinHelperRelatedBarTransparent"] == nil) return YES;\n'
              '    return [DHDefaults() boolForKey:@"DouyinHelperRelatedBarTransparent"];\n'
              '}\n',
              "switch-helper")

    # ---- 4. counters (after dhBlackBlockFlashCount) ----
    src = rep(src,
              "static NSInteger dhBlackBlockFlashCount = 0;\n",
              "static NSInteger dhBlackBlockFlashCount = 0;\n"
              "// v1.52: related-search/collection bar background transparency\n"
              "// (user doc \"4. 背景透明的实现\"). Counters only — the walk\n"
              "// itself lives near DHGreyColorDesc; the hooks live before %ctor.\n"
              "static NSInteger dhRelatedBarAdSeen = 0;\n"
              "static NSInteger dhRelatedBarCollectionSeen = 0;\n"
              "static NSInteger dhRelatedBarAdCleared = 0;\n"
              "static NSInteger dhRelatedBarCollectionCleared = 0;\n"
              "static NSInteger dhRelatedBarRestoredCount = 0;\n"
              "static NSInteger dhRelatedBarSkippedControlsLastPass = 0;\n"
              "static NSMutableArray<NSString *> *dhRelatedBarClearedSampleClasses = nil;\n"
              "static __weak UIView *dhRelatedBarLastAdBar = nil;\n"
              "static __weak UIView *dhRelatedBarLastCollectionBar = nil;\n",
              "counters")

    # ---- 5. implementation block (before the v1.18 sort-button-container comment) ----
    impl = (
        "// ---------- v1.52: related-search / collection bar background ----------\n"
        "// Transparency, per the user's doc (\"4. 背景透明的实现\") — subtree\n"
        "// walk + backdrop test + clear/restore, nothing else. The v1.39–v1.50\n"
        "// probe set (ancestor chain, three-frame, height, behind-sibling,\n"
        "// pixel probes, DHBar*) stays deleted.\n"
        "// A view counts as \"background\" (DYRelatedBarViewIsBackdrop) when its\n"
        "// backgroundColor is visible (alpha > 0.01) AND one of:\n"
        "//   - it has subviews (a container);\n"
        "//   - it is a text view with an attributedText (e.g. a label capsule);\n"
        "//   - it is a blank view covering some visible sibling's centre point.\n"
        "// Small content blocks that cover nothing (e.g. separator dots) fail\n"
        "// all three and are left alone. UIControl subtrees are skipped\n"
        "// entirely (the collection bar's \"下一集\" DUXButton keeps its capsule\n"
        "// colour and text). Only backgroundColor is ever touched — images\n"
        "// (e.g. the collection bar's _backgroundImageView) are never cleared,\n"
        "// so if the grey turns out to be an image, this clears 0 views and\n"
        "// the diagnostic says so honestly.\n"
        "static char kDHRelatedBarOrigColorKey;\n"
        "static NSHashTable<UIView *> *gDYRelatedBarClearedViews = nil;\n"
        "static BOOL gDYRelatedBarEverApplied = NO;\n"
        "\n"
        "static BOOL DYRelatedBarViewIsBackdrop(UIView *v) {\n"
        "    if (!v) return NO;\n"
        "    UIColor *c = v.backgroundColor;\n"
        "    if (!c || CGColorGetAlpha(c.CGColor) <= 0.01) return NO;\n"
        "    if (v.subviews.count > 0) return YES;\n"
        "    id at = DHValueForKeySafe(v, @\"attributedText\");\n"
        "    if ([at isKindOfClass:[NSAttributedString class]] && [(NSAttributedString *)at length] > 0) return YES;\n"
        "    UIView *sup = v.superview;\n"
        "    UIWindow *w = v.window;\n"
        "    if (!sup || !w) return NO;\n"
        "    CGRect vf = [v convertRect:v.bounds toView:nil];\n"
        "    for (UIView *sib in sup.subviews) {\n"
        "        if (sib == v || sib.hidden || sib.alpha <= 0.01) continue;\n"
        "        CGPoint centre = [sib convertPoint:CGPointMake(CGRectGetMidX(sib.bounds), CGRectGetMidY(sib.bounds)) toView:nil];\n"
        "        if (CGRectContainsPoint(vf, centre)) return YES;\n"
        "    }\n"
        "    return NO;\n"
        "}\n"
        "\n"
        "static void DYRelatedBarClearBackground(UIView *v) {\n"
        "    if (!v) return;\n"
        "    if (!objc_getAssociatedObject(v, &kDHRelatedBarOrigColorKey)) {\n"
        "        UIColor *orig = v.backgroundColor;\n"
        "        objc_setAssociatedObject(v, &kDHRelatedBarOrigColorKey, orig ?: (id)[NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);\n"
        "    }\n"
        "    v.backgroundColor = [UIColor clearColor];\n"
        "    if (!gDYRelatedBarClearedViews) gDYRelatedBarClearedViews = [NSHashTable weakObjectsHashTable];\n"
        "    [gDYRelatedBarClearedViews addObject:v];\n"
        "    gDYRelatedBarEverApplied = YES;\n"
        "}\n"
        "\n"
        "static NSInteger DYRelatedBarRestoreAll(void) {\n"
        "    NSInteger n = 0;\n"
        "    if (gDYRelatedBarClearedViews) {\n"
        "        for (UIView *v in [gDYRelatedBarClearedViews allObjects]) {\n"
        "            if (!v) continue;\n"
        "            UIColor *cur = v.backgroundColor;\n"
        "            if (cur && CGColorEqualToColor(cur.CGColor, [UIColor clearColor].CGColor)) {\n"
        "                id saved = objc_getAssociatedObject(v, &kDHRelatedBarOrigColorKey);\n"
        "                v.backgroundColor = ([saved isKindOfClass:[NSNull class]] || !saved) ? nil : (UIColor *)saved;\n"
        "                n++;\n"
        "            }\n"
        "            objc_setAssociatedObject(v, &kDHRelatedBarOrigColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);\n"
        "        }\n"
        "        [gDYRelatedBarClearedViews removeAllObjects];\n"
        "    }\n"
        "    gDYRelatedBarEverApplied = NO;\n"
        "    return n;\n"
        "}\n"
        "\n"
        "static NSInteger DHRelatedBarLiveClearedCount(void) {\n"
        "    return gDYRelatedBarClearedViews ? (NSInteger)[gDYRelatedBarClearedViews count] : 0;\n"
        "}\n"
        "\n"
        "static void DHRelatedBarClearOne(UIView *v, BOOL isCollection) {\n"
        "    if (!v) return;\n"
        "    BOOL firstClear = (objc_getAssociatedObject(v, &kDHRelatedBarOrigColorKey) == nil);\n"
        "    DYRelatedBarClearBackground(v);\n"
        "    if (!firstClear) return;\n"
        "    if (isCollection) dhRelatedBarCollectionCleared++; else dhRelatedBarAdCleared++;\n"
        "    NSString *cn = NSStringFromClass([v class]);\n"
        "    if (!dhRelatedBarClearedSampleClasses) dhRelatedBarClearedSampleClasses = [NSMutableArray array];\n"
        "    if (![dhRelatedBarClearedSampleClasses containsObject:cn] && dhRelatedBarClearedSampleClasses.count < 5) {\n"
        "        [dhRelatedBarClearedSampleClasses addObject:cn];\n"
        "    }\n"
        "}\n"
        "\n"
        "static void DHRelatedBarClearSubtree(UIView *v, BOOL isCollection, NSInteger depth) {\n"
        "    if (!v || depth > 4) return;\n"
        "    if ([v isKindOfClass:[UIControl class]]) {\n"
        "        dhRelatedBarSkippedControlsLastPass++;\n"
        "        return;\n"
        "    }\n"
        "    if (DYRelatedBarViewIsBackdrop(v)) DHRelatedBarClearOne(v, isCollection);\n"
        "    for (UIView *sub in [v.subviews copy]) DHRelatedBarClearSubtree(sub, isCollection, depth + 1);\n"
        "}\n"
        "\n"
        "static void DHRelatedBarApplyClear(UIView *bar, BOOL isCollection) {\n"
        "    if (!bar) return;\n"
        "    dhRelatedBarSkippedControlsLastPass = 0;\n"
        "    DHRelatedBarClearSubtree(bar, isCollection, 0);\n"
        "}\n"
        "\n"
    )
    src = rep(src,
              "// v1.18 (item 9): the sort button container re-tints itself\n",
              impl + "// v1.18 (item 9): the sort button container re-tints itself\n",
              "impl-block")

    # ---- 6. hooks, right before %ctor ----
    hooks = (
        "// v1.52: related-search / collection bar background transparency.\n"
        "// Two triggers per bar (layoutSubviews + didMoveToWindow, both\n"
        "// UIView-inherited v16@0:8 — the same methods the v1.39–v1.50 code\n"
        "// hooked on these classes and ran on-device). Switch ON: walk the\n"
        "// subtree and clear backdrop colours. Switch OFF: if anything was\n"
        "// ever cleared, run the restore path (per the doc, layoutSubviews\n"
        "// still executes the restore path after the switch is turned off),\n"
        "// then the ever-applied flag resets. The collection bar is only\n"
        "// cleared when its title says 合集 (AWEFeedBottomBarTipView is the\n"
        "// generic tip class); seen-counts only count distinct 合集 instances.\n"
        "%hook AWEFeedBottomBarRelatedSearchTipView\n"
        "- (void)layoutSubviews {\n"
        "    %orig;\n"
        "    UIView *bar = (UIView *)(id)self;\n"
        "    if (!bar.window) return;\n"
        "    if (DHRelatedBarTransparentEnabled()) {\n"
        "        if (bar != dhRelatedBarLastAdBar) { dhRelatedBarLastAdBar = bar; dhRelatedBarAdSeen++; }\n"
        "        DHRelatedBarApplyClear(bar, NO);\n"
        "    } else if (gDYRelatedBarEverApplied) {\n"
        "        dhRelatedBarRestoredCount += DYRelatedBarRestoreAll();\n"
        "    }\n"
        "}\n"
        "- (void)didMoveToWindow {\n"
        "    %orig;\n"
        "    UIView *bar = (UIView *)(id)self;\n"
        "    if (!bar.window) return;\n"
        "    if (DHRelatedBarTransparentEnabled()) {\n"
        "        if (bar != dhRelatedBarLastAdBar) { dhRelatedBarLastAdBar = bar; dhRelatedBarAdSeen++; }\n"
        "        DHRelatedBarApplyClear(bar, NO);\n"
        "    } else if (gDYRelatedBarEverApplied) {\n"
        "        dhRelatedBarRestoredCount += DYRelatedBarRestoreAll();\n"
        "    }\n"
        "}\n"
        "%end\n"
        "\n"
        "%hook AWEFeedBottomBarTipView\n"
        "- (void)layoutSubviews {\n"
        "    %orig;\n"
        "    UIView *bar = (UIView *)(id)self;\n"
        "    if (!bar.window) return;\n"
        "    if (DHRelatedBarTransparentEnabled()) {\n"
        "        id titleLabel = DHValueForKeySafe((id)self, @\"titleLabel\");\n"
        "        NSString *title = [titleLabel isKindOfClass:[UILabel class]] ? ((UILabel *)titleLabel).text : nil;\n"
        "        if (title && [title rangeOfString:@\"合集\"].location != NSNotFound) {\n"
        "            if (bar != dhRelatedBarLastCollectionBar) { dhRelatedBarLastCollectionBar = bar; dhRelatedBarCollectionSeen++; }\n"
        "            DHRelatedBarApplyClear(bar, YES);\n"
        "        }\n"
        "    } else if (gDYRelatedBarEverApplied) {\n"
        "        dhRelatedBarRestoredCount += DYRelatedBarRestoreAll();\n"
        "    }\n"
        "}\n"
        "- (void)didMoveToWindow {\n"
        "    %orig;\n"
        "    UIView *bar = (UIView *)(id)self;\n"
        "    if (!bar.window) return;\n"
        "    if (DHRelatedBarTransparentEnabled()) {\n"
        "        id titleLabel = DHValueForKeySafe((id)self, @\"titleLabel\");\n"
        "        NSString *title = [titleLabel isKindOfClass:[UILabel class]] ? ((UILabel *)titleLabel).text : nil;\n"
        "        if (title && [title rangeOfString:@\"合集\"].location != NSNotFound) {\n"
        "            if (bar != dhRelatedBarLastCollectionBar) { dhRelatedBarLastCollectionBar = bar; dhRelatedBarCollectionSeen++; }\n"
        "            DHRelatedBarApplyClear(bar, YES);\n"
        "        }\n"
        "    } else if (gDYRelatedBarEverApplied) {\n"
        "        dhRelatedBarRestoredCount += DYRelatedBarRestoreAll();\n"
        "    }\n"
        "}\n"
        "%end\n"
        "\n"
        "%ctor {\n"
    )
    src = rep(src, "%ctor {\n", hooks, "hooks-before-ctor")

    # ---- 7a. settings: section 11 row count 3 -> 4 ----
    src = rep(src,
              "    if (section == 10) return 7;\n    if (section == 12) return 2;\n",
              "    if (section == 10) return 7;\n    if (section == 11) return 4;\n    if (section == 12) return 2;\n",
              "rows-section-11")

    # ---- 7b. settings: section 11 row 3 switch cell ----
    src = rep(src,
              '        if (indexPath.row == 1) {\n'
              '            return DHSettingsNavCell(tableView, @"作品长按菜单", @"逐项开关", @"hand.tap");\n'
              '        }\n'
              '        return DHSettingsNavCell(tableView, @"评论长按菜单", @"逐项开关", @"text.bubble");\n',
              '        if (indexPath.row == 1) {\n'
              '            return DHSettingsNavCell(tableView, @"作品长按菜单", @"逐项开关", @"hand.tap");\n'
              '        }\n'
              '        if (indexPath.row == 3) {\n'
              '            return DHSettingsSwitchCell(tableView, @"相关搜索/合集背景透明", @"底部相关搜索、合集条去掉灰底、变全透明；默认开，关掉恢复原色", @"rectangle", DHRelatedBarTransparentEnabled(), 279);\n'
              '        }\n'
              '        return DHSettingsNavCell(tableView, @"评论长按菜单", @"逐项开关", @"text.bubble");\n',
              "cell-section-11-row3")

    # ---- 7c. settings: didSelect guard (row 3 must not open the comment-menu subpage) ----
    src = rep(src,
              '        } else {\n'
              '            DHCommentMenuSettingsViewController *sub = [[DHCommentMenuSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];\n'
              '            [self.navigationController pushViewController:sub animated:YES];\n'
              '        }\n',
              '        } else if (indexPath.row == 2) {\n'
              '            DHCommentMenuSettingsViewController *sub = [[DHCommentMenuSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];\n'
              '            [self.navigationController pushViewController:sub animated:YES];\n'
              '        }\n',
              "didselect-section-11")

    # ---- 7d. settings: section 11 footer note ----
    src = rep(src,
              '    return @"顶部频道与长按菜单的精简都在子页里逐项开关；首次打开对应页面时自动记录全部项目。";\n',
              '    return @"顶部频道与长按菜单的精简都在子页里逐项开关；首次打开对应页面时自动记录全部项目。相关搜索/合集背景透明：去掉底部条的灰底，关掉后恢复原色。";\n',
              "footer-section-11")

    # ---- 7e. switch handler: tag 279 ----
    src = rep(src,
              "        case 278: key = @\"DouyinHelperFullscreenEnabled\"; break;\n",
              "        case 278: key = @\"DouyinHelperFullscreenEnabled\"; break;\n"
              "        // v1.52: related-search/collection bar background transparency.\n"
              "        case 279: key = @\"DouyinHelperRelatedBarTransparent\"; break;\n",
              "switch-tag-279")

    # ---- 8. diagnostic section ----
    src = rep(src,
              '    [r appendFormat:@"排序面板: %@\\n", dhSortPanelProbe ?: @"（未打开过）"];\n'
              '    [r appendString:@"\\n【v1.15 新功能】\\n"];\n',
              '    [r appendFormat:@"排序面板: %@\\n", dhSortPanelProbe ?: @"（未打开过）"];\n'
              '    [r appendString:@"\\n【相关搜索/合集背景透明】\\n"];\n'
              '    [r appendFormat:@"开关: %@\\n广告条: 见过 %ld 条，已清 %ld 个视图\\n合集条: 见过 %ld 条，已清 %ld 个视图（只清颜色，不清背景图）\\n当前仍清着: %ld 个视图\\n已恢复: %ld 个视图\\n跳过 UIControl（最近一次）: %ld 个\\n已清视图样本: %@\\n",\n'
              '        DHRelatedBarTransparentEnabled() ? @"开" : @"关",\n'
              '        (long)dhRelatedBarAdSeen, (long)dhRelatedBarAdCleared,\n'
              '        (long)dhRelatedBarCollectionSeen, (long)dhRelatedBarCollectionCleared,\n'
              '        (long)DHRelatedBarLiveClearedCount(),\n'
              '        (long)dhRelatedBarRestoredCount,\n'
              '        (long)dhRelatedBarSkippedControlsLastPass,\n'
              '        dhRelatedBarClearedSampleClasses.count ? [dhRelatedBarClearedSampleClasses componentsJoinedByString:@" / "] : @"（未清过）"];\n'
              '    [r appendString:@"\\n【v1.15 新功能】\\n"];\n',
              "diagnostic-section")

    # ---- 9. version display follows DH_PLUGIN_VERSION (no hardcoded v1.51) ----
    src = rep(src,
              '    if (section == 10) return @"命中已配置的手势动作并执行时震动一次；默认动作不震动。左滑展开左侧栏在开启后完全屏蔽。DouyinHelper v1.51 · 评论排序 · 分享去建群 · 四区手势 · 无水印保存";\n',
              '    if (section == 10) return [NSString stringWithFormat:@"命中已配置的手势动作并执行时震动一次；默认动作不震动。左滑展开左侧栏在开启后完全屏蔽。DouyinHelper v%@ · 评论排序 · 分享去建群 · 四区手势 · 无水印保存", DH_PLUGIN_VERSION];\n',
              "version-footer-section10")
    src = rep(src,
              '    return @"DouyinHelper v1.51 · 适用于抖音 41.4.0";\n',
              '    return [NSString stringWithFormat:@"DouyinHelper v%@ · 适用于抖音 41.4.0", DH_PLUGIN_VERSION];\n',
              "version-footer-mainmenu")
    src = rep(src,
              '    return @"DouyinHelper v1.51 · 评论排序、媒体保存、四区手势等功能都在设置页里；诊断在设置页“工具与外观”里点“诊断报告”查看。";\n',
              '    return [NSString stringWithFormat:@"DouyinHelper v%@ · 评论排序、媒体保存、四区手势等功能都在设置页里；诊断在设置页“工具与外观”里点“诊断报告”查看。", DH_PLUGIN_VERSION];\n',
              "version-footer-about")
    src = rep(src,
              '    if (indexPath.row == 0) { cell.textLabel.text = @"版本"; cell.detailTextLabel.text = @"v1.51"; }\n',
              '    if (indexPath.row == 0) { cell.textLabel.text = @"版本"; cell.detailTextLabel.text = [@"v" stringByAppendingString:DH_PLUGIN_VERSION]; }\n',
              "version-about-row")

    with open(PATH, "w", encoding="utf-8") as f:
        f.write(src)
    new_lines = src.count("\n")
    print("OK: %d -> %d lines (+%d)" % (orig_lines, new_lines, new_lines - orig_lines))

if __name__ == "__main__":
    main()
