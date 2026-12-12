# DYGlow CODE_MAP

- 分享头像栏探查：对象 ivar 校验 `DHShareProbeReadObjectIvar` → `Tweak.xm:12165`；标识字段摘要 `DHShareProbeAppendIdentifierFields` → `Tweak.xm:12216`；模型抽取 `DHShareProbeExtractModel` → `Tweak.xm:12246`；稳定 ID getter 校验 `DHShareProbeCallStableIDGetter` → `Tweak.xm:12266`
- 分享头像栏 dataSource/cell 层覆盖与唯一性：`DHShareProbePrepareDataSource`、`DHShareProbeAppendDataSourceStats`、`DHShareProbeRecordDataSourceCell` → `Tweak.xm:12309`、`12323`、`12387`；cell 回调 hook `DHShareAvatarDataSourceProbe` → `Tweak.xm:12432`，安装 → `Tweak.xm:22283`
- 分享头像栏集合视图查找与探查入口：`DHProbeFindCollectionView` → `Tweak.xm:12420`；`DHRecordShareAvatarOrderProbe` → `Tweak.xm:12442`
- 诊断报告中的头像栏探查输出：`DHDiagnosisReport` → `Tweak.xm:1659`
- 联系人列表 VC 与分享面板 VC 的探查触发点：`viewDidAppear:` → `Tweak.xm:16708`、`Tweak.xm:17079`
- 插播广告设置行（关键词/锚点开关、关键词、每段次数）：`tableView:cellForRowAtIndexPath:` → `Tweak.xm:14026`；行项 `Tweak.xm:14117`、`14120`、`14123`、`14126`
- 广告页 page 13 分组与设置行映射：`DHSettingsPage` → `Tweak.xm:14648`、`Tweak.xm:14688`
- 按标题/说明/主分类自动生成并路由搜索结果：`DHSettingsSearchIndex`、`dhSearchChanged:` → `Tweak.xm:14749`、`Tweak.xm:15208`
