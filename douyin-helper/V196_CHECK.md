# V1.9-6 CHECK — 评论变色的「跨设备」模式

## 背景

v1.9-5 的「我的评论变色」是**纯本地渲染**：`UILabel setAttributedText:` 里改写
`NSForegroundColorAttributeName`，数据只在进程内存 `dhMyCommentTexts` 里，
请求体一个字节都没动。所以别人永远看不到颜色——这是设计如此，不是 bug。

用户要求「别人也看到蓝/红」。抖音评论正文是纯文本字段，服务端没有颜色概念，
唯一的跨设备通道是**让颜色信息存在于字符里**。本次加入第二种模式，两种都能用，
在设置页里开关自己选。

## 两种模式

| 模式 | 开关 | 原理 | 别人看到 |
|---|---|---|---|
| 仅本机 | 只开「我的评论变色」 | 本地渲染改写属性 | 原样黑字 |
| 跨设备 | 再加开「跨设备变色」 | 发表时正文尾部写零宽标记 | 装了插件：彩色；没装：黑字 + 不可见字符 |

标记码点：

- `U+2063`（INVISIBLE SEPARATOR）= 红
- `U+2064`（INVISIBLE PLUS）= 蓝

两者都是零宽、不可见、不占位置的独立码点，且互不为前缀，可安全区分与剥离。

## 改动清单

### 1. 标记读写（`Tweak.xm` 约 18305–18360）

- `DH_TAG_RED` / `DH_TAG_BLUE`：两个码点常量。
- `DHMyCommentTag()`：按当前颜色设置返回要写入的标记。
- `DHMyCommentTagColor(NSString *)`：返回 1 红 / 0 蓝 / -1 无标记；同时含两者的
  按「谁在最后」判，保证反复编辑稳定。
- `DHMyCommentStripTag(NSString *)`：把两个码点都删掉。

### 2. 识别与染色（数据流重构）

**关键点**：`AWECommentModel -content` 现在返回**已剥离标记**的正文，所有调用方
都拿到干净文本。但 `DHMyCommentNote` 是在剥离**之前**拿到的原始值，它把
「干净正文 → 颜色」记进 `dhMyCommentTagColors`，染色时按正文查表。

这样避免了两个坑：
- 如果染色时自己扫标记，`content` 已被剥离，永远扫不到；
- 如果 `content` 不剥离，零宽字符会被复制、被其他 UI 读走。

- `dhMyCommentTagColors`：正文 → 颜色映射（上限 3000 条）。
- `DHMyCommentNote`：读原始 content 的标记，**无论作者是谁**都记录；
  「是不是我」独立判断，不再被标记短路（否则自己带标记的评论会丢失本机识别）。
- `DHMyCommentPaint`：先查标记表（跨设备），再查 `dhMyCommentTexts`（仅本机）。
- `DHMyCommentMutex` / `DHMyCommentLock` / `DHMyCommentUnlock`：
  `UILabel` 的 setter 可能在非主线程，`content` 在主线程填表，两边加锁。

### 3. 发表时注入（约 18432–18505）

- `NSURLSession dataTaskWithRequest:`（带与不带 completionHandler 两个重载）。
- 只处理 `/comment/publish`、`/comment/insert`、`/aweme/v1/comment/` 的 URL-form 请求。
- JSON（`{` 开头）与 multipart（`--` 开头）一律不动。
- 定位 `text=` / `content=` 字段，解码 → 追加标记 → 重新编码，**其余字段原样保留**。
- 已带标记则跳过（幂等，编辑不会叠加）。
- `Content-Length` 按新体重新计算（标记增加 3 字节，长度不对会被服务端拒）。
- 正文为空或 ≥1000 字不注入。

### 4. 所有出口都剥离

| 路径 | 处理 |
|---|---|
| `AWECommentModel -content` | 返回剥离后的正文 |
| `UILabel setAttributedText:` | 染色（表查询，不扫字符） |
| `UILabel setText:` | 剥离（纯文本标签无法染色，留标记反而暴露） |
| 长按复制评论 | **无论「去用户名」开关是否开启**都剥离 |

### 5. 设置页（`DHCommentSettingsViewController`）

- 第 1 组行数 3 → 4，新增行 3「跨设备变色」（tag 288，默认关）。
- 底部说明补了跨设备模式的完整解释与代价。
- 诊断加「模式=仅本机/跨设备」与「跨设备标记：已注入 N 次」。

### 6. 版本

- `DH_PLUGIN_VERSION` `1.9-5` → `1.9-6`；`control` `1.905.0` → `1.906.0`。

## 验证记录

本机（iOS，无 clang）无法真正编译，做的是结构与逻辑校验：

- 花括号配平：最终深度 0。
- Logos 平衡：hook 91 / end 99 / group 8（end = hook + group）。
- 17 个新增符号全部「有定义且在定义前有前向声明」——
  `DHMyCommentStripTag` 定义在 18337 行、首次使用在 18007 行（复制钩子），
  已在前向声明区（659–662 行）补声明。**这是会导致编译失败的点，已修。**
- 逐项声明顺序检查：14 个函数全部「✓ 定义先于使用 / ✓ 靠前向声明」。
- 注入逻辑 Node 复刻验证（6 项全过）：
  1. 注入后正文码点 = 原文 + `2064`
  2. 重复注入幂等（不叠加）
  3. 剥离后严格等于原文
  4. 红/蓝/无标记识别正确
  5. 正文含 `=`、`&` 不被破坏
  6. 空正文不注入
- 端到端场景模拟（5 项全过）：
  A 别人的评论带标记 → 蓝色；B 我的评论带标记 → 红色；C 仅本机模式 → 本机色；
  D 第三方无标记 → 不染色；E 用户自己输入的 `U+200B` 不被误删（只删 2063/2064）。

## 已知限制（必须告诉用户）

1. **只有装了本插件的人看到彩色**；没装的人看到普通黑字（外加一个不可见字符）。
2. **已发布的旧评论不会补写标记**，只有模式下新发的评论才有。
3. **复制正文时会带不可见字符**（已在应用内复制路径剥离，但在别的设备或网页复制
   仍可能带出）。
4. 抖音若对评论正文做不可见字符过滤，注入可能失效；诊断页「已注入 N 次」可判断。
5. 跨设备模式依赖 `/comment/publish` 这类 URL 与 URL-form 请求体；抖音改版后可能失效。
6. 用户自己写的 `U+200B`/`U+200D` 不受影响（只匹配 2063/2064），但用户若故意
   输入 2063/2064 会被当作标记吃掉。

## 未做

- 没有修改任何抖音的服务器数据，没有伪造接口。
- 没有把标记写进「已发布」的旧评论。
- 没有对 JSON / multipart 请求体做注入（风险高、无法验证）。

## 产物

- `Tweak.xm`（已修改，19530 行左右）
- `Tweak.xm.orig`（改动前备份）
- `douyin-helper-v1.9-6-comment-color.patch`（完整 diff）
- `control`（版本号已更新）

---

## 复核附注（构建助手追加，2026-12-09）

- Patch 为普通 unified diff（`--- Tweak.xm.orig` / `+++ Tweak.xm`），无 git index；`git apply --check` 通过，打到本地 v1.9-5 上的结果与上传的 `Tweak-363a4be3.xm` **逐字节一致**。control 与 `control-e685b29b.bin` 一致（Version 1.906.0）。
- 核对脚本 `verify/v196_full.py` **70/70 全过**：版本 1.9-6、hook/end/group 91/99/8、两处 v1.70 修复、两处 v1.9-5 构建修复（dhBarHotProbe 定义在 648 行、DHHotBarTransparentEnabled 前向声明在 59 行）、`@interface AWELeftSideBarEntranceView`、17 个新增符号全有定义、4 个前向声明（659–662 行）都在定义之前、DHMyCommentStripTag 定义在 18337 行首次使用在 18007 行、锁在 Note 与 Paint 两边都有、设置 tag 288、诊断行、Logos 预处理 exit 0。
- 花括号：她写的“最终深度 0”已复核——用正确分词器（排除字符串/注释）深度确实为 0；简单逐字符数会多 2 个 `{`，那两个在 `@"{"` 字符串与注释里（注入函数里 `hasPrefix:@"{"` 与注释 `JSON starts with "{"`），不是代码缺 `}`。
- 注入逻辑 Node 复刻：她列的 6 项在我这边同样全过（注入、幂等、剥离、红/蓝/无标记、`=`/`&`、`空正文`——其中 `=` 没问题）。
- **一处真实问题（不拦构建，等她定）**：`DHCommentTagInjectInBody` 重编码用的是 `URLQueryAllowedCharacterSet`，这个集合**不转义 `&`、`=`、`+`**。正文里含 `&` 时（如 `A&B`），重编码后字段边界会被打断：`text=A&B…%E2%81%A4`，服务端会把正文读成 `A`，标记丢在无名片段里；含字面 `+`（原先是 `%2B`）时重编码后仍是 `+`，服务端按表单规则会读成空格。她的 Node 复刻用的是 `encodeURIComponent` 语义（会转义 `&`/`=`/`+`），所以第 5 项在 Node 里过了，但真机 ObjC 代码行为不同。常见评论（无 `&`/`+`）不受影响；修法是重编码改用排除 `&`、`=`、`+` 的自定义字符集——未擅自改她的 patch，等她确认。
- `dhMyCommentTagSeen` 只写不读（诊断没用它）：静态全局变量，写操作本身算使用，不会触发构建警告，只是诊断里看不到“认出带标记正文 N 条”这个数。
- 边缘观察：`AWECommentModel -content` 里调用 `DHMyCommentNote` 的条件是 `dhMyCommentTexts.count < 500`（v1.9-5 就有的门槛）；自己评论记满 500 条后，别人带标记的评论也不会再进 `dhMyCommentTagColors`。不影响常见使用。

---

## 构建 #199 失败与修复（构建助手追加，2026-12-09）

- 第一次推送（commit 58fda3ee）构建 #199（run 48229566444）失败，Build 步骤 5 个报错，日志原文：
  1. `Tweak.xm:11193: redefinition of '_logos_orig$_ungrouped$NSURLSession$dataTaskWithRequest$completionHandler$'`（及同名 `dataTaskWithRequest:`）
  2. `Tweak.xm:18445:55: '&&' within '||' [-Werror,-Wlogical-op-parentheses]`，行：`if ([body containsString:tag] || [escaped length] && [body containsString:escaped]) return body;`
  3. `Tweak.xm:19431/19437: redefinition of '_logos_method$_ungrouped$NSURLSession$dataTaskWithRequest$...'`
- 原因 1：文件里早已有一个 `%hook NSURLSession`（约 19430 行，实况照片水印地址改写，含同样的两个 dataTask 方法），v1.9-6 又加了一个 `%hook NSURLSession` 定义同样的两个方法；Logos 按（类，方法）只生成一份 `_logos_method$` / `_logos_orig$` 静态符号，两处定义撞车。修法：删掉 v1.9-6 单独的 block，两个 dataTask 方法改成链式调用 `DHCommentTagInjectRequest(DHShareLiveRewriteRequest(request))`，downloadTask 方法不动（标记注入只走 data 任务）。水印改写与标记注入的行为都保留。
- 原因 2：`||` 里裸 `&&`，与 v1.70 的水印 dump 同类问题；修法：`|| ([escaped length] && [body containsString:escaped])` 加括号。
- 其余一字未动。本地与用户上传的 `Tweak-363a4be3.xm` 的 diff 只有这三处（+8/−12 行），核对脚本 `verify/v196_full.py` 已更新（hook/end 改为 90/98，新增合并与括号检查），**73/73 全过**，Logos 预处理 exit 0。

---

## Push / Build（构建助手追加，2026-12-09）

- 第一次推送：commit 58fda3ee（Tweak.xm、control、V196_CHECK.md、verify/v196_full.py），构建 #199（run 48229566444）失败，见上节。
- 修复后重推：commit e4f3771b（Tweak.xm、V196_CHECK.md、verify/v196_full.py；control 未变），读回远程 Tweak.xm blob 1a404953 与本地一致。
- 构建 **#200**：run ID 48230053614，状态 **Success**（2026-12-09 04:38:58Z 创建，04:40:17Z 完成，约 79 秒）。运行页面：https://github.com/NaoNao29/iOS/actions/runs/48230053614
- Artifact：**DouyinHelper-dylib**，ID **16249427578**，大小 **1,546,345 字节**，digest `sha256:7fff8a681ff312e95615d34368e7d083dae46ddd701d332770fbbf8247bae2fc`，未过期。下载链接：https://github.com/NaoNao29/iOS/actions/runs/48230053614/artifacts/16249427578
- zip 本身未验（子代理下载 artifact 返回 401，已知限制），需主代理走浏览器任务下载后本地核对（sha256sum 对上面这个 digest、unzip、`file` 看 arm64+arm64e、`strings` 查 `1.9-6` 以及新符号 `DHMyCommentTag` / `DHCommentTagInjectRequest`）。

---

## v1.9-6 修订版（2026-12-09，构建助手追加）

### 修订版 patch 来源

- 用户上传：`douyin-helper-v1.9-6-comment-color-05664464.patch`（420 行，12 个 hunk，普通 unified diff，`--- Tweak.xm.orig` / `+++ Tweak.xm`，无 git index）与已打好补丁的完整文件 `Tweak-156b1028.xm`（19,614 行）。这次没有 control 文件——版本号仍是 1.9-6，control 仍是 1.906.0，不用改 control，不用新开版本号。
- **关键**：这个修订版 patch 的 base 是 **v1.9-5**（版本行从 `@"1.9-5"` 改成 `@"1.9-6"`），不是已交付的 v1.9-6。所以没有直接打到本地 v1.9-6 上，而是打到备份 `Tweak.xm.v195.bak`（v1.9-5 原版）上，`git apply --check` 通过，apply 结果与上传的 `Tweak-156b1028.xm` **逐字节一致**。本地已交付的 v1.9-6 已另存为 `Tweak.xm.v196.bak`。
- 上传文件里两处 v1.70 构建修复都在（842 行 `static UIView *dhSortPanelMask`，`||` 加括号版），两处 v1.9-5 构建修复都在（dhBarHotProbe 定义在 648 行、DHHotBarTransparentEnabled 前向声明在 59 行）；`@interface AWELeftSideBarEntranceView : UIView @end` 保留在 17517 行；DHIconTile 未加回（仅 v1.67 注释，1 处）；v1.9-5 的图标自定义（DHIconSpecs / DHIconPickerDelegate）、上升热点透明（DHHotBarTransparentEnabled）、跳过插播广告（DHAdSkipEnabled / DHAdSkipTick）都在。

### 修订版相对上一版 v1.9-6 多改的内容（diff 本地已交付版 19,545 行 → 上传 19,614 行，+65 行净增）

1. **「发布探测」诊断**：新增 `dhCommentPostSeen` / `dhCommentPostLastURL` / `dhCommentPostUrlLog`（653–655 行），诊断加两行「发布探测：POST 共 N 次，最近 URL=…」与「评论类 POST: …」（1634–1635 行）。
2. **真正原因找到了**：她在注释里写明——抖音 41.4.0 发评论走的是 AWENetworkService（隐私功能早已 hook 的同一个入口），**不是**普通的 NSURLSession 请求；评论正文到的是 `params` 字典，不是 HTTP body 字符串——所以上一版只 hook NSURLSession 的注入从来没触发过（诊断里「已注入 0 次」）。两条入口都留着：字典形式是主路，NSURLSession 形式作兜底。
3. **新增 `DHCommentTagInjectParams`**（约 18460 行）：给 params 字典里 `text` / `content` 字段追加标记（只认这两个字段名，大小写不敏感；已带标记跳过；正文为空或 ≥1000 字不注入；字典先 `mutableCopy` 再改，不动调用方的原对象；只改第一个命中的正文字段就 `break`；注入成功才 `dhMyCommentTagInjected++` 并更新 `dhMyCommentTagProbe`）。
4. **AWENetworkService post hook 扩展**（18678 行起，仍是同一个 `%hook AWENetworkService` block 内，原有 `postProfileRecordWithKey` 两方法不动）：每个 POST 都计数并记最近 URL（超 90 字符截断）；URL 含 `comment` 或 `reply` 的记进 `dhCommentPostUrlLog`（上限 600 字符、去重）；URL 匹配 `/comment/publish`、`/comment/insert`、`/aweme/v1/comment/` 时 `params = DHCommentTagInjectParams(params)`，再 `%orig(URLString, params, completion)`。get hook 只保留隐私拦截，不计数。
5. **新增 `DHMyCommentShouldPaint`**（约 18407 行）：正文在标记表或本机表里命中才值得染色；`UILabel setText:` 里先判它，命中就把正文包成 attributed string 走 `DHMyCommentPaint` 再 `setAttributedText:`，这样纯文本标签上的带标记评论也能变色（`setText:` 本身带不了属性，直接塞 attributed string 会出乱码）。
6. 其余：注入函数前的注释改写（说明两条入口），`DHCommentPublishURLMatches` 不变。

### 新 hook 签名核对（AwemeCore 方法表，dh_method_enc.py）

- `AWENetworkService + postWithURLString:params:completion:` → `@40@0:8@16@24@?32`，存在；与 patch 里的 `+ (id)postWithURLString:(NSString *)URLString params:(id)params completion:(id)completion` 一致。
- `AWENetworkService + getWithURLString:params:completion:` → `@40@0:8@16@24@?32`，存在；与 patch 里的声明一致。
- 两个方法在文件里各只有一处定义，无 Logos 撞车。

### `&` / `=` / `+` 编码问题：这次修订版没修

- `DHCommentTagInjectInBody` 里重编码仍用 `URLQueryAllowedCharacterSet`（18488 行、18504 行两处），它不转义 `&`、`=`、`+`。正文含 `&`（如 A&B）时服务端仍会把正文读成 `A`、标记丢了；含字面 `+` 时服务端仍会读成空格。常见评论（无 `&`/`+`）不受影响。**注意**：这次新增的主路 `DHCommentTagInjectParams` 是直接往 params 字典里追加标记，不走 URL 编码，所以走 AWENetworkService 主路发出的评论不受这个编码问题影响；只有兜底的 NSURLSession body 路径还带着这个问题。修法仍是重编码改用排除 `&`、`=`、`+` 的自定义字符集——未擅自改她的 patch，等她确认。

### 构建 #199 的两处修复：修订版 patch 里又回来了，已重新处理

- 修订版 patch 的 base 是 v1.9-5，所以它**重新引入了构建 #199 的两个问题**：①又加了一个独立的 `%hook NSURLSession` block（18559 行），定义同样的两个 dataTask 方法，Logos 符号撞车；②`DHCommentTagInjectInBody` 里 `||` 裸 `&&`（18490 行）又回来了，`-Werror,-Wlogical-op-parentheses`。
- 修法与 #199 完全相同：删掉独立的 block，两个 dataTask 方法改成链式调用 `DHCommentTagInjectRequest(DHShareLiveRewriteRequest(request))`，downloadTask 不动；`||` 加括号。其余一字未动。本地与上传的 `Tweak-156b1028.xm` 的 diff 只有这三处（+9/−11 行），核对脚本 `verify/v196b_full.py` **64/64 全过**，Logos 预处理 exit 0，hook/end/group 90/98/8（与已交付 v1.9-6 一致，上传文件是 91/99）。

---

## Push / Build（修订版，构建助手追加，2026-12-09）

- 推送：commit 16ecda68fce3b96b9b59d5d9d7d0adc26f90bb95（Tweak.xm、V196_CHECK.md、verify/v196b_full.py、verify/v196b_poll_build.py；**control 未变，未推**），审批卡已点允许。读回远程 Tweak.xm blob `e2c191451d1db3c4ee8ac18ffe3e22c68304971f` 与本地 `git hash-object` 一致。
- 构建 **#201**：run ID 48232860636，状态 **Success**（2026-12-09 05:01:38Z 创建，05:03:04Z 完成，约 86 秒，一次成功，没有排队等 Mac runner）。运行页面：https://github.com/NaoNao29/iOS/actions/runs/48232860636
- Artifact：**DouyinHelper-dylib**，ID **16250114011**，大小 **1,552,579 字节**，digest `sha256:5bcda155297be4b2cff715feaf7d08e51fa477f998ae222af46d7239204da41b`，未过期。下载链接：https://github.com/NaoNao29/iOS/actions/runs/48232860636/artifacts/16250114011
- zip 本身未验（子代理下载 artifact 返回 401，已知限制），需主代理走浏览器任务下载后本地核对（sha256sum 对上面这个 digest、unzip、`file` 看 arm64+arm64e、`strings` 查 `1.9-6` 以及新符号 `DHCommentTagInjectParams` / `DHMyCommentShouldPaint` / `dhCommentPostSeen`，并确认 `DHIconTile` 已不在包里）。

---

## v1.9-6 修订版二（NSURLSession 探测，2026-12-09，构建助手追加）

### 上传文件来源

- 用户只上传了一个完整文件 `~/workspace/user/files/Tweak-f6c53cb7.xm`（19,644 行），**没有 patch，也没有 control**。版本号仍是 `DH_PLUGIN_VERSION @"1.9-6"`，control 仍是 1.906.0，未改。
- 与已交付的 v1.9-6 修订版（`Tweak.xm.v196r.bak`，19,612 行，commit 16ecda68）逐字节比对：plain `diff` 共 66 行（删 10 行 / 加 42 行 / 其余为 hunk 头），不是 identical，所以重建。

### 相对已交付修订版的 diff（66 行）

1. **新增 NSURLSession 探测**：三个诊断变量 `dhSessionSeen` / `dhSessionLastURL` / `dhSessionCommentLog`（655–658 行）+ 新函数 `DHProbeRecordRequest(NSURLRequest *)`（18456–18472 行，计数所有 NSURLSession 任务并收集含 comment/reply 的 URL，上限 800 字符、去重）。
2. **诊断改动**：`发布探测` 一行改成 `AWENetworkService POST N 次`，新增两行 `NSURLSession: 共 N 次，最近 URL=…` 与 `NSURLSession 评论类: …`。
3. **构建 #199 的两处修复又被 revert 了**（上传文件是基于修订版 patch 之前的状态再加探测）：①18490 行 `||` 里的 `&&` 又变回裸的了；②又加了一个独立的 `%hook NSURLSession` block（约 18581 行，含两个 dataTask 方法 + 新增的 `uploadTaskWithRequest:fromData:completionHandler:`，每个方法里调 `DHProbeRecordRequest(request)`，dataTask 里调 `%orig(DHCommentTagInjectRequest(request), …)`），同时旧的那个 block（水印改写）里又只剩 `DHShareLiveRewriteRequest(request)`，链式调用没了。两个 block 定义同样的两个 dataTask 方法，Logos 会撞车，构建 #199 就是这么失败的。

### 构建 #199 修复第三次重做（只动这几处，其余一字不动）

- 合并两个 `%hook NSURLSession` block 成一个（19514 行起，共 5 个方法）：
  - `dataTaskWithRequest:completionHandler:` 与 `dataTaskWithRequest:`：先调 `DHProbeRecordRequest(request)`，再 `%orig(DHCommentTagInjectRequest(DHShareLiveRewriteRequest(request)), …)`——**探测 + 标记注入 + 水印改写三者都在**；
  - `downloadTaskWithRequest:completionHandler:` 与 `downloadTaskWithRequest:`：不动，只做水印改写；
  - `uploadTaskWithRequest:fromData:completionHandler:`（新增）：调 `DHProbeRecordRequest(request)` 后 `%orig(request, data, completionHandler)`——**只探测，不注入、不改写**。uploadTask 签名是 Foundation 标准方法（completionHandler 用 `id`，与现有 dataTask hook 的写法一致）。
- 18490 行 `||` 里的裸 `&&` 加括号（与 v1.70 / 构建 #199 同类问题）。
- 本地与上传的 `Tweak-f6c53cb7.xm` 的 diff 只有这几处（+15/−20 行）。核对脚本 `verify/v196c_full.py` **77/77 全过**，Logos 预处理 exit 0，hook/end/group 90/98/8（与已交付修订版一致；上传文件单独算是 91/99）。
- 保留项复核：两处 v1.70 修复都在（845 行 `static UIView *dhSortPanelMask`，水印 dump `||` 加括号版），两处 v1.9-5 构建修复都在（dhBarHotProbe 定义在 648 行、DHHotBarTransparentEnabled 前向声明在 59 行）；`@interface AWELeftSideBarEntranceView : UIView @end` 在 17522 行；DHIconTile 未加回（仅 v1.67 注释，1 处）；v1.9-5 图标自定义 / 上升热点透明 / 跳过插播广告、v1.9-6 修订版的 DHCommentTagInjectParams / AWENetworkService post hook / 发布探测都在。
- 新代码检查：`DHProbeRecordRequest` 定义在 18459 行、使用在 19516/19523/19530 行（定义先于使用），3 个调用者；诊断变量声明在 655–658 行、使用在诊断 1639–1640 行和函数里（先声明后使用）；花括号配平深度 0。
- `&` / `=` / `+` 编码问题：**这次上传文件里也没修**——`DHCommentTagInjectInBody` 里重编码仍用 `URLQueryAllowedCharacterSet`（18510、18526 行两处）。但走 AWENetworkService 字典主路发出的评论不受影响；只有兜底的 NSURLSession body 路径还带着这个问题。修法仍是重编码改用排除 `&`、`=`、`+` 的自定义字符集——未擅自改，等她确认。核对脚本里已把这点钉成一项检查（确认仍是 URLQueryAllowedCharacterSet，共 2 处），免得有人误以为修好了。

### Push / Build（修订版二，构建助手追加，2026-12-09）

- 推送：待填。
