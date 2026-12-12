# DYGlow CODE_MAP

- 分享头像栏探查：对象 ivar 校验 `DHShareProbeReadObjectIvar` → `Tweak.xm:12157`；模型抽取 `DHShareProbeExtractModel` → `Tweak.xm:12238`；稳定 ID getter 校验 `DHShareProbeCallStableIDGetter` → `Tweak.xm:12258`；覆盖率/唯一性 `DHShareProbeAnalyzeModelArray` → `Tweak.xm:12301`；列表读取 `DHShareProbeAppendDataField` → `Tweak.xm:12373`；可见 cell 匹配 `DHShareProbeAppendVisibleIDMatches` → `Tweak.xm:12397`
- 分享头像栏标识字段元数据与集合视图/探查入口：`DHShareProbeAppendIdentifierFields` → `Tweak.xm:12208`；`DHProbeFindCollectionView` → `Tweak.xm:12452`；`DHRecordShareAvatarOrderProbe` → `Tweak.xm:12462`
- 诊断报告中的头像栏探查输出：`DHDiagnosisReport` → `Tweak.xm:1651`
- 联系人列表 VC 与分享面板 VC 的探查触发点：`viewDidAppear:` → `Tweak.xm:16725`、`Tweak.xm:17096`
- 插播广告设置行（关键词/锚点开关、关键词、每段次数）：`tableView:cellForRowAtIndexPath:` → `Tweak.xm:14026`；行项 `Tweak.xm:14117`、`14120`、`14123`、`14126`
- 广告页 page 13 分组与设置行映射：`DHSettingsPage` → `Tweak.xm:14648`、`Tweak.xm:14688`
- 按标题/说明/主分类自动生成并路由搜索结果：`DHSettingsSearchIndex`、`dhSearchChanged:` → `Tweak.xm:14749`、`Tweak.xm:15208`
