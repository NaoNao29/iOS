# DYGlow CODE_MAP

- 分享头像栏探查与数据链 / 标识字段摘要：`DHShareProbeReadObjectIvar`、`DHShareProbeAppendIdentifierFields`、`DHShareProbeAppendModelSample`、`DHShareProbeCollectIdentifierStats`、`DHShareProbeAppendArrayCoverage`、`DHShareProbeAppendDataField` → `Tweak.xm:12134`
- 分享头像栏集合视图查找与探查入口：`DHProbeFindCollectionView` → `Tweak.xm:12349`；`DHRecordShareAvatarOrderProbe` → `Tweak.xm:12359`
- 诊断报告中的头像栏探查输出：`DHDiagnosisReport` → `Tweak.xm:1651`
- 联系人列表 VC 与分享面板 VC 的探查触发点：`viewDidAppear:` → `Tweak.xm:16629`、`Tweak.xm:17000`
- 插播广告设置行（关键词/锚点开关、关键词、每段次数）：`tableView:cellForRowAtIndexPath:` → `Tweak.xm:14026`；行项 `Tweak.xm:14117`、`14120`、`14123`、`14126`
- 广告页 page 13 分组与设置行映射：`DHSettingsPage` → `Tweak.xm:14648`、`Tweak.xm:14688`
- 按标题/说明/主分类自动生成并路由搜索结果：`DHSettingsSearchIndex`、`dhSearchChanged:` → `Tweak.xm:14749`、`Tweak.xm:15208`
