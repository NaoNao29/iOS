# DYGlow CODE_MAP

- 头像排序账号范围与持久化：`DHAvatarOrderAccountToken`、`DHAvatarOrderPreferenceKey`、`DHAvatarOrderMode`、`DHAvatarOrderStoredIDs`、`DHAvatarOrderSaveIDs` → `Tweak.xm:12249`、`12267`、`12283`、`12295`、`12314`
- 头像原生顺序缓存与编辑列表数据：`DHAvatarOrderSaveNativeIDs`、`DHAvatarOrderCurrentNativeKeys`、`DHAvatarOrderEditorIDs` → `Tweak.xm:12352`、`12360`、`12374`
- 联系人排序键、最近分享组合键、原生 indexPath 缓存：`DHAvatarSessionOrderKey`、`DHAvatarRecentCombinationOrderKey`、`DHAvatarSeedPathKeysFromCache`、`DHAvatarSaveNativeMapIfComplete` → `Tweak.xm:12566`、`12570`、`12574`、`12585`
- 头像显示顺序与“更多”固定末尾、部分映射排序：`DHAvatarOrderedSourceIndexes`、`DHAvatarOrderFlowLayout`、`DHAvatarInstallLayout` → `Tweak.xm:12614`、`12648`、`12698`
- 头像栏长按拖动与保存顺序：`DHAvatarOrderDragHandler`、`finishDragInCollectionView:destination:`、`DHAvatarConfigureDragGesture` → `Tweak.xm:12740`、`12748`、`12840`
- 联系人数据源探查、可见 cell 补录与排序身份计数：`DHShareProbePrepareDataSource`、`DHShareProbeAppendDataSourceStats`、`DHShareProbeRecordDataSourceCell`、`DHAvatarOrderKeyForCell`、`DHAvatarRecordSelection` → `Tweak.xm:12855`、`12879`、`12958`、`13026`、`13041`
- 头像栏即时准备与 cell 布局补录：`DHProbeFindCollectionView`、`DHAvatarPrepareVisibleCollectionView`、`DHAvatarRecordLaidOutCell` → `Tweak.xm:13055`、`13065`、`13077`；全局 cell 调用 → `Tweak.xm:21081`
- 选择/取消选择身份探针 Hook：`DHShareAvatarDataSourceProbe`、`DHShareAvatarSelectionProbe`、`DHShareAvatarDeselectionProbe` → `Tweak.xm:13090`、`13100`、`13109`；运行时安装 → `%ctor` `Tweak.xm:23143`、`23158`、`23170`
- 头像探查入口及触发点：`DHRecordShareAvatarOrderProbe` → `Tweak.xm:13118`；联系人页即时准备/触发 → `Tweak.xm:17405`、`17412`；视频分享页即时准备/触发 → `Tweak.xm:17782`、`17794`
- 隐藏“建群并发送”按钮识别、无候选时标签回退及计数：`DHApplyShareButtonsFrom`、`DHDiagnosisReport` → `Tweak.xm:11343`、`1639`；半屏数据源过滤 `setBottomButtons:` → `Tweak.xm:17421`
- 评论长按分享页隐藏与按钮类动态解析、标签回退：`DHShareAddTextButtonClass`、`DHShareAddTextButtonByLabel`、`DHFixShareButtons`、`DHShareAddTextFixInCommentPanelController` → `Tweak.xm:11594`、`11603`、`11685`、`11756`；输入区/状态 Hook → `Tweak.xm:11776`、`11807`；通用评论面板兜底 → `Tweak.xm:18388`
- 四区手势与头像栏区域隔离：`DHAvatarTouchIsInShareList`、`DHHandleGestureAtPoint` → `Tweak.xm:11899`、`14298`
- 双指设置面板右滑返回：`DHGlassNavController`、`gestureRecognizerShouldBegin:`、`dhEdgePan:` → `Tweak.xm:16806`、`16884`、`16947`
- 头像排序设置入口、模式/恢复默认与列表编辑：设置行/路由 → `Tweak.xm:14826`、`15316`；`DHAvatarOrderEditorViewController`、`DHAvatarOrderSettingsViewController` → `Tweak.xm:22896`、`22952`
- 插播广告设置行（关键词/锚点、关键词内容、每段次数）：`tableView:cellForRowAtIndexPath:` → `Tweak.xm:14891`、`14894`、`14897`、`14900`；编辑弹窗 → `Tweak.xm:15160`、`15178`
- 分享设置页与广告页分组：`DHSettingsPage` → 分享 `Tweak.xm:15441`、广告 page 13 `Tweak.xm:15465`
- 设置搜索按页面结构自动索引及结果路由：`DHSettingsSearchIndex`、`dhSearchChanged:` → `Tweak.xm:15526`、`15985`
