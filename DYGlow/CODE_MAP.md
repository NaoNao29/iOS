# DYGlow CODE_MAP

- 头像排序账号范围与持久化：`DHAvatarOrderAccountToken`、`DHAvatarOrderPreferenceKey`、`DHAvatarOrderMode`、`DHAvatarOrderStoredIDs`、`DHAvatarOrderSaveIDs` → `Tweak.xm:12199`、`12217`、`12233`、`12245`、`12264`
- 头像原生顺序缓存与编辑列表数据：`DHAvatarOrderSaveNativeIDs`、`DHAvatarOrderCurrentNativeKeys`、`DHAvatarOrderEditorIDs` → `Tweak.xm:12302`、`12310`、`12324`
- 联系人排序键、最近分享组合键、原生 indexPath 缓存：`DHAvatarSessionOrderKey`、`DHAvatarRecentCombinationOrderKey`、`DHAvatarSeedPathKeysFromCache`、`DHAvatarSaveNativeMapIfComplete` → `Tweak.xm:12516`、`12520`、`12524`、`12535`
- 头像显示顺序与“更多”固定末尾：`DHAvatarOrderedSourceIndexes`、`DHAvatarOrderFlowLayout`、`DHAvatarInstallLayout` → `Tweak.xm:12564`、`12599`、`12649`
- 头像栏长按拖动：`DHAvatarOrderDragHandler`、`finishDragInCollectionView:destination:`、`DHAvatarConfigureDragGesture` → `Tweak.xm:12686`、`12694`、`12784`
- 联系人数据源探查与排序身份计数：`DHShareProbePrepareDataSource`、`DHShareProbeAppendDataSourceStats`、`DHShareProbeRecordDataSourceCell`、`DHAvatarOrderKeyForCell`、`DHAvatarRecordSelection` → `Tweak.xm:12799`、`12823`、`12902`、`12970`、`12985`
- 选择/取消选择身份探针 Hook：`DHShareAvatarDataSourceProbe`、`DHShareAvatarSelectionProbe`、`DHShareAvatarDeselectionProbe` → `Tweak.xm:13011`、`13021`、`13030`；运行时安装 → `%ctor` `Tweak.xm:23017`、`23047`、`23058`
- 头像探查入口与触发点：`DHProbeFindCollectionView`、`DHRecordShareAvatarOrderProbe` → `Tweak.xm:12999`、`13039`；分享面板/联系人页触发 → `Tweak.xm:17320`、`17694`
- 头像排序设置入口、模式/恢复默认与列表编辑：`tableView:cellForRowAtIndexPath:`、`tableView:didSelectRowAtIndexPath:` → `Tweak.xm:14743`、`15233`；`DHAvatarOrderEditorViewController`、`DHAvatarOrderSettingsViewController` → `Tweak.xm:22792`、`22848`
- 隐藏“建群并发送”按钮识别、无候选时标签回退及计数：`DHApplyShareButtonsFrom`、`DHDiagnosisReport` → `Tweak.xm:11341`、`1672`；半屏数据源过滤 `setBottomButtons:` → `Tweak.xm:17327`
- 插播广告设置行（关键词/锚点、关键词内容、每段次数）：`tableView:cellForRowAtIndexPath:` → `Tweak.xm:14809`、`14812`、`14815`、`14818`；编辑弹窗 → `Tweak.xm:15078`、`15096`
- 分享设置页与广告页分组：`DHSettingsPage` → 分享 `Tweak.xm:15358`、广告 page 13 `Tweak.xm:15383`
- 设置搜索按页面结构自动索引及结果路由：`DHSettingsSearchIndex`、`dhSearchChanged:` → `Tweak.xm:15444`、`15903`
