# DYGlow CODE_MAP

- 头像排序账号范围、两套偏好键与 v2.1-10 顺序迁移：`DHAvatarOrderAccountToken`、`DHAvatarOrderIDsPreferenceKeyForSet`、`DHAvatarOrderStoredIDsForSet`、`DHAvatarOrderSaveIDsForSet` → `Tweak.xm:12325`、`12347`、`12379`、`12415`
- 排序套名称、模式、原生顺序缓存和分套编辑数据：`DHAvatarOrderSetName`、`DHAvatarOrderMode`、`DHAvatarOrderSaveNativeIDs`、`DHAvatarOrderCurrentNativeKeys`、`DHAvatarOrderEditorIDsForSet` → `Tweak.xm:12351`、`12367`、`12453`、`12461`、`12475`
- 联系人排序键、最近分享组合键与原生 indexPath 缓存：`DHAvatarSessionOrderKey`、`DHAvatarRecentCombinationOrderKey`、`DHAvatarSeedPathKeysFromCache`、`DHAvatarSaveNativeMapIfComplete` → `Tweak.xm:12667`、`12671`、`12675`、`12686`
- 头像显示顺序、“更多”固定末尾与两套顺序应用：`DHAvatarOrderedSourceIndexes`、`DHAvatarOrderFlowLayout`、`DHAvatarInstallLayout` → `Tweak.xm:12715`、`12749`、`12799`
- 头像栏拖动触觉、实时换位/落位动画与分套保存：`DHAvatarOrderDragHandler`、`updateTransientOrderInCollectionView:point:`、`finishDragInCollectionView:commit:`、`DHAvatarConfigureDragGesture` → `Tweak.xm:12847`、`12851`、`12875`、`12974`
- 联系人数据源探查、可见 cell 补录与选择身份计数：`DHShareProbePrepareDataSource`、`DHShareProbeAppendDataSourceStats`、`DHShareProbeRecordDataSourceCell`、`DHAvatarOrderKeyForCell`、`DHAvatarRecordSelection` → `Tweak.xm:12989`、`13013`、`13092`、`13160`、`13175`
- 头像栏即时准备和布局补录：`DHProbeFindCollectionView`、`DHAvatarPrepareVisibleCollectionView`、`DHAvatarRecordLaidOutCell` → `Tweak.xm:13189`、`13199`、`13211`；全局 cell 调用 → `Tweak.xm:21282`
- 评论长按分享头像栏排序（固定归第二套）、兼容列表查找/布局应用与诊断：`DHAvatarPrepareCommentPanel` → `Tweak.xm:18452`；生命周期调用 → `18541`、`18613`；诊断计数 → `1718`
- 选择/取消选择身份探针 Hook 与运行时安装：`DHShareAvatarDataSourceProbe`、`DHShareAvatarSelectionProbe`、`DHShareAvatarDeselectionProbe` → `Tweak.xm:13224`、`13234`、`13243`；`%ctor` 安装 → `Tweak.xm:23351`、`23366`、`23378`
- 头像排序来源判定（1/3区与2/4区/原生/评论）和诊断：`DHRecordShareAvatarOrderProbe`、来源保存 `DHHandleGestureAtPoint` → `Tweak.xm:13252`、`14433`；打开时捕获来源 → 联系人 `17545`、分享面板 `17940`
- 隐藏“建群并发送”识别/应用、诊断与半屏数据源过滤：`DHApplyShareButtonsFrom`、`DHDiagnosisReport`、`setBottomButtons:` → `Tweak.xm:11365`、`1651`、`17563`
- 评论长按分享页按钮类识别、配对/隐藏扩宽与根树分阶段计数：`DHShareAddTextButtonClass`、`DHShareAddTextButtonByLabel`、`DHFixShareButtons`、`DHShareAddTextFixInCommentPanelController` → `Tweak.xm:11617`、`11626`、`11716`、`11802`；输入区/选区 Hook → `11852`、`11883`；评论面板兜底 → `18596`、`18614`；诊断 → `1718`
- 四区手势与头像栏拖动区域隔离：`DHAvatarTouchIsInShareList`、`DHHandleGestureAtPoint` → `Tweak.xm:11975`、`14433`
- 双指设置面板边缘返回：`DHGlassNavController`、`gestureRecognizerShouldBegin:`、`dhEdgePan:` → `Tweak.xm:16941`、`17019`、`17082`
- 头像排序设置入口图标、分套编辑/恢复与点击路由：分享设置行 → `Tweak.xm:14960`；设置入口 → `15459`；设置/编辑控制器 → `23102`、`23154`；分套编辑行 → `23185`
- 插播广告设置行（关键词/锚点、关键词内容、每段次数）：`tableView:cellForRowAtIndexPath:` → `Tweak.xm:15026`、`15029`、`15032`、`15035`；编辑弹窗 → `15296`、`15314`
- 分享页、广告页与搜索结果：`DHSettingsPage` → 分享 case 3 `Tweak.xm:15575`、广告 page 13 `15600`、状态 `15649`；`DHSettingsSearchIndex`、`dhSearchChanged:` → `15661`、`16120`
- 当前插件版本源：`DH_PLUGIN_VERSION` → `Tweak.xm:475`；control 包版本 → `control:3`
