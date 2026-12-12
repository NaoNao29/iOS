# DYGlow CODE_MAP

- 头像排序账号范围、两套偏好键与 v2.1-10 顺序迁移：`DHAvatarOrderAccountToken`、`DHAvatarOrderIDsPreferenceKeyForSet`、`DHAvatarOrderStoredIDsForSet`、`DHAvatarOrderSaveIDsForSet` → `Tweak.xm:12459`、`12481`、`12513`、`12549`
- 排序套名称、模式、原生顺序缓存和分套编辑数据：`DHAvatarOrderSetName`、`DHAvatarOrderMode`、`DHAvatarOrderSaveNativeIDs`、`DHAvatarOrderCurrentNativeKeys`、`DHAvatarOrderEditorIDsForSet` → `Tweak.xm:12485`、`12501`、`12587`、`12595`、`12609`
- 联系人排序键、最近分享组合键与原生 indexPath 缓存：`DHAvatarSessionOrderKey`、`DHAvatarRecentCombinationOrderKey`、`DHAvatarSeedPathKeysFromCache`、`DHAvatarSaveNativeMapIfComplete` → `Tweak.xm:12801`、`12805`、`12809`、`12820`
- 头像显示顺序、“更多”固定末尾与两套顺序应用：`DHAvatarOrderedSourceIndexes`、`DHAvatarOrderFlowLayout`、`DHAvatarInstallLayout` → `Tweak.xm:12849`、`12883`、`12933`
- 头像栏拖动触觉、实时换位/落位动画、面板 pan 失败优先级与分套保存：`DHAvatarOrderDragHandler`、`updateTransientOrderInCollectionView:point:`、`finishDragInCollectionView:commit:`、`DHAvatarPrioritizeDragGesture`、`DHAvatarConfigureDragGesture` → `Tweak.xm:12981`、`12985`、`13009`、`13108`、`13123`
- 联系人数据源探查、可见 cell 补录与选择身份计数：`DHShareProbePrepareDataSource`、`DHShareProbeAppendDataSourceStats`、`DHShareProbeRecordDataSourceCell`、`DHAvatarOrderKeyForCell`、`DHAvatarRecordSelection` → `Tweak.xm:13141`、`13165`、`13244`、`13312`、`13327`
- 头像栏即时准备和布局补录：`DHProbeFindCollectionView`、`DHAvatarPrepareVisibleCollectionView`、`DHAvatarRecordLaidOutCell` → `Tweak.xm:13341`、`13351`、`13363`；全局 cell 调用 → `Tweak.xm:21463`
- 评论长按分享头像栏排序（固定归第二套）、兼容列表查找/布局应用与诊断：`DHAvatarPrepareCommentPanel` → `Tweak.xm:18622`；生命周期调用 → `18712`、`18793`；诊断计数 → `1724`
- 选择/取消选择身份探针 Hook 与运行时安装：`DHShareAvatarDataSourceProbe`、`DHShareAvatarSelectionProbe`、`DHShareAvatarDeselectionProbe` → `Tweak.xm:13376`、`13386`、`13395`；`%ctor` 安装 → `23541`、`23556`、`23568`
- 头像排序来源判定（1/3区与2/4区/原生/评论）和诊断：`DHRecordShareAvatarOrderProbe`、来源保存 `DHHandleGestureAtPoint` → `Tweak.xm:13404`、`14585`；打开时捕获来源 → 联系人 `17715`、分享面板 `18110`
- 隐藏“建群并发送”识别/应用、诊断与半屏数据源过滤：`DHApplyShareButtonsFrom`、`DHDiagnosisReport`、`setBottomButtons:` → `Tweak.xm:11373`、`1657`、`17733`
- 评论长按分享页按钮动态识别、全组隐藏/扩宽、周期重扫与诊断：`DHShareAddTextButtonClass`、`DHShareAddTextButtonsByLabel`、`DHFixShareButtons`、`DHShareAddTextFixInCommentPanelController`、`DHShareAddTextCommentPanelScanTick`、`DHShareAddTextStartCommentPanelScan` → `Tweak.xm:11626`、`11639`、`11768`、`11904`、`11954`、`11969`；输入区/选区 Hook → `11986`、`12017`；评论面板生命周期 → `18713`、`18714`、`18794`、`18795`；诊断 → `1730`、`1744`
- 区域手势与头像栏拖动区域隔离：`DHAvatarTouchIsInShareList`、`DHHandleGestureAtPoint` → `Tweak.xm:12109`、`14585`
- 双指设置面板单次边缘返回保护：`DHGlassNavController`、`DHGlassBackPopLocked`、`gestureRecognizerShouldBegin:`、`dhEdgePan:` → `Tweak.xm:17103`、`17095`、`17181`、`17245`
- 头像排序设置入口图标、操作方式复用状态、分套编辑/恢复与点击路由：分享设置行 → `Tweak.xm:15112`；设置入口 → `15602`；设置/编辑控制器 → `23283`、`23335`；操作方式行 → `23364`；分类「区域手势」→ `15775`
- 插播广告设置行（关键词/锚点、关键词内容、每段次数）：`tableView:cellForRowAtIndexPath:` → `Tweak.xm:15178`、`15181`、`15184`、`15187`；编辑弹窗 → `15448`、`15466`
- 分享页、广告页与搜索结果：`DHSettingsPage` → 分享 case 3 `Tweak.xm:15727`、广告 page 13 `15752`；`DHSettingsMainLayout` 分类 → `15773`；`DHSettingsSearchIndex`、`dhSearchChanged:` → `15813`、`16272`
- 当前插件版本源：`DH_PLUGIN_VERSION` → `Tweak.xm:475`；control 包版本 → `control:3`
