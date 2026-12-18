# CODE_MAP — 牛马日记 (OvertimeTracker)

功能 -> 类型/函数 -> 文件:行号。改完代码同步更新行号。

## 入口与全局
- App 入口 -> OvertimeTrackerApp -> OvertimeTracker/OvertimeTrackerApp.swift:1
- 主界面/四 tab（首页0 明细1 备忘2 照片3）-> ContentView -> OvertimeTracker/ContentView.swift:137（照片 tab 在 305-313）
- 液态玻璃 helper（iOS26 glassEffect，老系统磨砂）-> View.liquidGlass/liquidGlassCapsule/liquidGlassTint -> OvertimeTracker/ContentView.swift:95
- 点按回弹按钮样式 -> PressSpringButtonStyle / .pressSpring -> OvertimeTracker/ContentView.swift:124

## 加班
- 数据（UserDefaults）-> OvertimeStore -> OvertimeTracker/OvertimeStore.swift:17
- 首页/明细 UI -> ContentView 内各 card -> OvertimeTracker/ContentView.swift:137

## 备忘（账号/文案）
- 数据模型+脚本 -> VaultStore -> OvertimeTracker/VaultStore.swift:145
- 左右两列 UI/面板/排序 -> VaultView -> OvertimeTracker/VaultView.swift:17

## 照片（v9.18 新增，v9.20 扩）
- 数据：原图存 Documents/Photos/，元数据 photos.json -> PhotoStore -> OvertimeTracker/PhotoStore.swift:102
- EXIF 识别（品牌/机型/镜头/焦距35mm优先/光圈/快门/ISO/时间/尺寸）-> PhotoStore.parseEXIF -> OvertimeTracker/PhotoStore.swift:206
- 每张照片设置（模糊/阴影大小/阴影重度/圆角/参数开关）-> PhotoSettings -> OvertimeTracker/PhotoStore.swift:31
- 网格+多选添加+长按删除 -> PhotoView -> OvertimeTracker/PhotoView.swift:7
- 合成图（扩大模糊底+本体圆角阴影+底部参数白字，按画布宽等比）-> PhotoCompositionView -> OvertimeTracker/PhotoView.swift:233
- 导出画布尺寸（本体按原图像素宽，PNG 保存）-> PhotoCompositionView.exportSize -> OvertimeTracker/PhotoView.swift:427
- 详情大图+调节面板+保存相册/分享/删除 -> PhotoDetailView -> OvertimeTracker/PhotoView.swift:517

## 剪贴板（v9.55 新增 tab，v9.56 改版，v9.57 分类紧凑+自动识别/清空移顶部）
- 数据+自动识别（changeCount 去重，Documents/Clipboard/，clipboard.json）-> ClipboardStore -> OvertimeTracker/ClipboardView.swift
- 左竖列分类（全部/文本/号码/图片，液态玻璃）+ 右内容；号码识别去空格（normalizedNumber）；选择多选删除；长按编辑 -> ClipboardView -> OvertimeTracker/ClipboardView.swift
- iOS 剪贴板不提供复制来源 App，卡片图标按类型（文本/号码/图片 SF Symbol）

## 构建
- XcodeGen 配置（版本/plist 键写这里，Info.plist 同步）-> project.yml
- GitHub Actions -> .github/workflows/build-overtime.yml（仓库根，本地副本 build-overtime.yml）
- Bundle ID 永远 com.naonao.overtime
