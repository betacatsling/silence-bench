# 空椅默录的代码结构

应用使用 Swift 6 和 SwiftUI。SwiftPM 单独编译 FSRS，保留其 Swift 5 语言模式。日常开发先按功能找到入口，再按状态归属决定改动位置。

## 从一次点击看各层分工

用户在词汇列表中点击「开始学习」时，菜单和侧栏都调用同一个 `StudyButton`。它向主窗口的 `Store` 请求开始或继续。浏览范围由 `LibraryBrowser` 提供，学习规则和撤销记录由 `StudySession` 管理，写入由 `LibraryRepository` 完成。

```mermaid
flowchart TD
    Views[资料库、阅读、学习界面和菜单] --> Store[Store 主窗口协调]
    Views --> Settings[AppSettings 界面偏好]
    Store --> Browser[LibraryBrowser 筛选与选中项]
    Store --> Session[StudySession 学习会话]
    Store --> History[StudyHistory 位置恢复]
    Store --> Repo[LibraryRepository 词库与索引]
    Browser -->|查询| Repo
    Session --> Stream[StudyStream 选词]
    Session --> Plan[StudyPlan 评分]
    Plan --> FSRS
    Repo --> DB[LibraryDatabase 事务]
    Repo --> Index[LibraryIndex 和 ReadingIndex]
```

| 要扩展的功能 | 修改入口 | 需要保留的行为 |
| --- | --- | --- |
| 学习模式和选词 | [StudySession](../Sources/Folio/Domain/StudySession.swift)、[StudyPlan](../Sources/Folio/Domain/StudyPlan.swift) | 翻面后才能作答，提前加练不改排期，数据库写入失败时不推进 |
| 资料库筛选 | [LibraryBrowser](../Sources/Folio/Application/LibraryBrowser.swift)、[LibraryIndex](../Sources/Folio/Domain/LibraryIndex.swift) | 筛选、选中项、开始学习和导出使用一致的范围 |
| 阅读与划词 | [ReadingStore](../Sources/Folio/Reading/ReadingStore.swift)、[ReadingArticle](../Sources/Folio/Domain/ReadingArticle.swift)、[ReadingIndex](../Sources/Folio/Domain/ReadingIndex.swift) | 只查词不写入。明确添加才关联卡片，同一卡片可有多处原文 |
| 内置字段与导入格式 | [EntryField](../Sources/Folio/Domain/Fields.swift)、[SheetData](../Sources/Folio/Import/SheetData.swift)、[BookImport](../Sources/Folio/Import/BookImport.swift) | 英文键和无表头列顺序保持兼容，未识别的列可按原名保留 |
| 持久化、数据迁移 | [LibraryRepository](../Sources/Folio/Storage/LibraryRepository.swift)、[LibraryDatabase](../Sources/Folio/Storage/LibraryDatabase.swift) | 先提交事务，再改内存与索引。读取失败时禁止写入 |
| 用户偏好与快捷键 | [AppSettings](../Sources/Folio/Application/AppSettings.swift)、[Shortcuts](../Sources/Folio/Application/Shortcuts.swift) | 复用已有偏好键。测试注入独立 UserDefaults，编辑文字时不拦截输入 |
| 新增词典来源 | [DictionaryLookup](../Sources/Folio/Dictionary/DictionaryLookup.swift)、[ReferencePane](../Sources/Folio/Dictionary/ReferencePane.swift) | 按用户顺序取每个来源的最佳命中，切词时取消旧查询 |
| 发音和更新 | [Speech](../Sources/Folio/Speech)、[Updates](../Sources/Folio/Updates) | 共享发音播放器。学习、导入、编辑和删除确认期间暂缓更新重启 |

## 导航和会话

[Store](../Sources/Folio/Application/Store.swift) 是主窗口协调器。视图通过 `openReading`、`showVocabulary`、`selectLibraryScope` 和 `resumeOrStart` 导航。当前页面由一个 `Destination` 表示。

- 资料库保存当前词书、章节、搜索词、文章筛选和选中项。列表只接受当前筛选结果里的选中项。文章词表保留原文中的具体划线位置。同一张卡片在多篇或多处出现时，返回阅读、学习和收录到单词本优先沿用这处原句。侧栏折叠仅改变 [SidebarDisclosure](../Sources/Folio/Library/LibrarySidebar.swift) 的展开状态。
- 开始学习时，`StudySource` 固定范围，`StudyStream` 保留候选词条的 ID。普通章节学习会延伸到同一本书的其他章节。搜索结果和文章词表仅练习筛选出来的词。
- 阅读器可以暂时保留一个学习会话。即使查看其他书的原文，点击「继续学习」仍会回到原会话。明确切换资料库范围或打开词汇列表时结束会话。
- 作答后按到期时间、错词和新词选择下一张。到期提醒不切走当前词。撤销时只恢复排期与游标，保留之后编辑的笔记和单词本记录。
- [StudyHistory](../Sources/Folio/Application/StudyHistory.swift) 保存范围和位置，重启时从卡片正面恢复。暂停学习后，如果最后浏览的词位于原筛选之外，重开时会选中它并显示所属词书。回到原筛选仍能从暂停处继续学习。旧版全局列表和单词本会话只恢复浏览。原文筛选失效时不会自动扩大到整本书。

## 组件使用约定

[App](../Sources/Folio/Application/App.swift) 向主窗口和设置窗口注入偏好、播放器、配色和材质。[MainWindow](../Sources/Folio/Application/MainWindow.swift) 负责窗口布局，[AppCommands](../Sources/Folio/Application/AppCommands.swift) 负责菜单，[WindowDialogs](../Sources/Folio/Application/WindowDialogs.swift) 统一展示表单和删除确认。

| 界面元素 | 复用组件 |
| --- | --- |
| 顶部工具栏 | [ControlBar](../Sources/Folio/Design/ControlStyle.swift)，靠近窗口按钮时传入 `avoidsWindowButtons: true` |
| 操作按钮与菜单 | `IconAction`、`LabeledAction`、`ToolMenu`。同组控件由 `ToolGroup` 绘制一层材质 |
| 搜索、阅读与词汇切换 | `SearchControl`、[ReadingTabs](../Sources/Folio/Design/ReadingTabs.swift) |
| 表单提交和取消 | [SheetActions](../Sources/Folio/Design/ActionStyle.swift)，统一按钮顺序、大小和快捷键 |
| 词条列表与详情 | [WordListRow、WordDetail、Headword、RatedHeadword 和 PronunciationRow](../Sources/Folio/Library/WordDetail.swift) |
| 例句、译文和出处 | [Passage](../Sources/Folio/Library/Passage.swift)，各页面只提供对应的导航动作 |

[GlassTheme](../Sources/Folio/Design/GlassAppearance.swift) 根据偏好和系统「降低透明度」生成有效材质。macOS 26 支持清透玻璃，主按钮保留着色。旧系统使用标准材质。开启「减弱动态效果」时禁用玻璃交互动画和阅读切换动画。

[ReadingTabs](../Sources/Folio/Design/ReadingTabs.swift) 由 Reader 固定在工具栏左侧。阅读和词汇共用同一组按钮，切换时只有内部高光滑动。[LiquidTrack](../Sources/Folio/Design/LiquidTrack.swift) 将横坐标映射到按钮位置，控制选中项和悬停高光的轻微伸展和减速停靠。工具组共用一层原生玻璃，按钮的点击区域保持固定。减弱动态效果开启时直接切换。

在 macOS 26 或更新版本的 Apple Silicon Mac 上，运行 `./Tools/GlassGuide/build.zsh` 生成 `Preview/Silence Bench · 玻璃图鉴.app`。图鉴直接编译 Design 组件、分栏动画和复习按钮，仅修改示例状态，不加载词库。可以在图鉴里比较深浅外观、移动背景，试用切换条和工具组。

[ReadingSplit](../Sources/Folio/Reading/ReadingSplit.swift) 让两种模式共用一条分隔线。切换时按目标宽度排版，裁切原文并平移右栏。词汇详情和阅读释义中的同一词条共用词头、音标、释义和例句的字号。[WordTextPosition](../Sources/Folio/Reading/TextColumn.swift) 把两种版面的左边距交给同一个分栏动画处理，词头和分隔线一起停靠。窄栏中的长词按原字号换行。往返同一篇文章时保留筛选和词汇列表，隐藏的控件不接收点击。侧栏展开和收起时的词汇栏宽度可以分别调整，首次收起沿用原来的宽度偏好。拖动以屏幕上的分隔线为起点，松手不会再次改变行宽。

[Motion](../Sources/Folio/Design/Motion.swift) 管理动画时长。悬停反馈为 115 ms，切换条为 170 ms，侧栏为 200 ms，阅读分栏为 280 ms。按 60 Hz 计算，侧栏单次开合曲线在连续两个刷新周期内的位移不超过总行程的 24%。[PaneMotion](../Sources/Folio/Reading/PaneMotion.swift) 让 SwiftUI 按目标宽度布局，Core Animation 负责移动分栏图层、裁剪遮罩和淡入淡出。[LibrarySplit](../Sources/Folio/Library/LibrarySplit.swift) 保留系统可拖动的分隔线。侧栏开关固定。侧栏列表保持完整宽度，文字和图标原地淡入淡出，右侧内容随展开进度遮住或露出列表。侧栏开合只向阅读区传递目标布局。词汇列表右边缘和详情分隔线同步移动，只有列表内部的宽度和标题留白由 SwiftUI 逐帧调整。正文、主题背景和工具栏按各自的位移补偿，避免每帧重新排版整个窗口。靠右的工具组抵消栏宽变化，保持与右边缘的距离。[例句气泡](../Sources/Folio/Library/PassageTransition.swift) 在切换阅读与词汇、手动拖动分隔线时共用同一套过渡。拖动时宽度直接跟随分隔线，只有实际行首或高度改变时才过渡到新排版。两套文字保持原字号和换行，续行与译文错开淡入淡出。正文换行时优先保留首个可见字符的垂直位置。侧栏、阅读分栏和玻璃选中块按所在屏幕的刷新率请求帧率，反向时由合成器叠加位移，前一段动画自然结束。侧栏透明度单独从当前可见值继续，避免反向时叠加后闪烁。拖动直接跟手，松手后再停靠。学习翻面、评分和撤销即时生效。系统开启「减弱动态效果」时关闭自定义过渡。普通选词只更新前后两处背景色，显式定位原文时才使用系统查找提示。

[TextColumn](../Sources/Folio/Reading/TextColumn.swift) 根据窗口宽度、展开后的左栏宽度和用户设定的词汇栏宽度计算正文行宽。收放侧栏时，词头、例句、文章和释义只调整居中留白，滚动区域仍占满所在栏。行宽不变时原样保留纵向滚动位置，窗口、栏宽或字号变化导致重新换行时，沿用变化前的可见字符与行内偏移，用户滚动或跳转后重新定位。被覆盖的页面保留原尺寸，切回时再按当前窗口排版。词书学习情况显示在左栏篇章下方，折叠分组不改变中栏列表高度。

[BenchPaper](../Sources/Folio/Design/BenchTheme.swift) 按主窗口的完整宽度绘制背景。带插画或自定义图片的分栏通过 [PanePaper](../Sources/Folio/Reading/ReadingSplit.swift) 抵消外层分栏的位移，再按各自的可见范围裁切。收放左右栏时，图片在窗口内的位置和尺寸保持不变。手动缩放窗口仍会改变构图。纯色背景省略这层位移动画。

构建脚本将 [Resources/Themes](../Resources/Themes) 下的四张插画打包进应用，分别为 `Ember.png`（白绸余烬）、`Lily.png`（百合双影）、`Rosefall.png`（绯红花海）和 `Crayon.png`（蜡笔午后）。启动时逐张优先读取词库目录 `Themes/` 下的同名图片，缺失或无效时使用内置插画。插画由 [IllustratedPaper](../Sources/Folio/Design/IllustratedPaper.swift) 按原比例绘制。绯红花海铺满窗口，侧栏和各分栏共用同一构图，其余三幅位于右下方。自定义背景 `Custom.png` 优先。预览应用的标识符以 `.FolioPreview` 结尾时，词库和用户图片保存在以完整标识符命名的独立应用支持目录。

### 动效回归

`./check.sh` 验证侧栏、释义栏的快速反向、拖宽时跟手、减弱动态效果和文章换行后的阅读位置。逐帧检测单独运行，因为它需要可用的显示器和录屏权限。

在 Apple Silicon Mac 上，从项目根目录运行以下命令。实机模式通过系统辅助功能操作临时 QA 进程，使用 ScreenCaptureKit 只录制该进程的单个窗口。运行时会激活测试窗口。测试程序分别以浅色和深色外观启动临时应用，不修改系统外观。使用简体中文和正常动效，测试输入由 [Coast.csv](../Examples/Coast.csv) 生成。每组使用独立应用标识、临时用户目录和样例词库。测试结束后清理临时进程与数据。录屏、操作时间和报告保存在本地 `Preview/Motion.*` 目录。

| 命令 | 用途 |
| --- | --- |
| `./Tools/check-motion.zsh --suite` | 日常回归只跑一套共用动作，使用第一块屏幕的 920 × 642 深色「蜡笔午后」，同时检查文字和插画。 |
| `./Tools/check-motion.zsh --all-themes` | 构建发布版，在每块屏幕上分别以浅色、深色测试可容纳的窄窗、常规窗和宽窗。每个组合覆盖原色、4 套内置插画主题和 2 种自定义图片布局。设置窗按系统实际尺寸测试。 |
| `./Tools/check-motion.zsh --record 1150 740 0 dark crayon` | 指定宽、高、显示器序号、外观、主题。后两项默认采用 `light` 和 `classic`。 |
| `./Tools/check-motion.zsh 录屏目录` | 按每段录屏旁的 `.events` 记录重放整批检测，无需打开应用。 |
| `./Tools/check-motion.zsh 录屏路径.mp4` | 重放单个窗口。省略路径时读取旧版 `Preview/SidebarMotion.mp4`。 |

主题可选 `classic`、`ember`、`lily`、`rosefall` 和 `crayon`。实录时直接加载应用内置插画。自定义图片测试将 `Resources/AppIcon.png` 复制到临时词库，使用蜡笔午后配色，分别按 `fit`（完整显示）和 `fill`（铺满）渲染。测试覆盖加载和显示已保存的图片，不操作个人图库或文件选择器。每个主题在独立目录中保留实录和 `theme` 标记。旧版没有该标记的录屏按原色解析。

[录制流程](../Tools/Motion/Record.swift) 让独立测试窗口按指定屏幕与尺寸直接打开。点击侧栏前先核对首个窗口的屏幕、尺寸、词汇栏和详情栏外观，尺寸不符时报告失败。这项冷启动检查只在实机模式执行。随后录制 32 个主窗口动作和 9 个设置动作，包括切换全部单词、单词本、词书、分组和章节，从阅读切回词汇后再次收放侧栏，以及在搜索框打开时收起、展开和快速反向切换侧栏。设置页核对所选主题与自定义图片布局，再切换到另一套主题并还原。[画面采样](../Tools/Motion/Sample.swift) 以每点一个像素分析实际窗口，按首帧估算侧栏和词汇栏宽度。每帧通过亮度采样识别外观，分别追踪浅色与深色的文字、分隔线和玻璃高光。录屏与同目录的 `appearance` 标记不符或中途整窗变色时，检测器报告异常。没有标记的旧录屏仍可自动判别。[判定逻辑](../Tools/Motion/Check.swift) 对滑动检查最大单帧位移、方向、落点、词头和标题的水平轨迹、阅读与词汇切换时同一词头的像素宽度、正文行高变化以及固定控件漂移，对搜索、学习和系统设置检查页面是否如期切换、空白帧和旧内容闪回。快速反向允许一次转向。无操作日志时只支持原先约定的八段侧栏录屏。

普通展开和收起会报告分隔线位置变化次数 `positions` 和可见更新率 `dividerFPS`。计算时只保留分隔线坐标发生变化的画面，用相邻变化的间隔数除以首末变化之间的秒数。这个值用于同屏、同尺寸比较，受录屏采样时刻和整数像素取整影响，不能代表整窗每个元素的刷新率。

`marginΔ` 是词头相对居中位置的最大水平偏移。搜索过程中，`magnifier` 是放大镜的最大单帧位移，`markerΔ` 是首行星星与分隔线间距的最大偏差。报告中每行首项为操作时间（毫秒），位移以像素计，`inkΔ` 是前后画面前景像素分布差异，`lineΔ` 是抽样文字行在操作期间的最大纵向位置差。`rowΔ` 是章节操作时列表首行的纵向偏移。

`paperΔ` 是背景变化量。对窗口右下角的像素采样，去除明显的文字笔画及其边缘，计算每帧与操作前明暗差绝对值的第 80 百分位，再取这段操作的最大值。明暗分量范围为 0 到 255，超过 8 或有效采样不足时报警。这项指标不能直接换算为位移或帧率。

录屏本身可能漏帧。失败动作的相邻采样间隔超过 50 毫秒时，报告会注明最大间隔 `sampleGap`，仍保留失败判定。需要对照原始时间戳复核。检测器针对上述示例和两种固定外观，未覆盖任意视频、运行中切换外观或所有辅助功能组合。

## 数据约束

- 个人星级按规范化词头保存。复习排期属于具体卡片。导入预览和正式合并都调用 [Library](../Sources/Folio/Domain/Library.swift) 的匹配逻辑，同一条已有记录只能匹配一次。更新时保留原 ID 和排期。
- 新增单卡和修改划线先提交 SQLite，再更新卡片和出处索引。词头有多个义项时不会按拼写合并。搜索按字段匹配，统一大小写和 Unicode 组合形式。批量替换在事务内完成。删除词书和覆盖非空词库前保留 JSON 备份。首次迁移时，建表、导入旧数据和设置版本号一起提交。
- [旧收藏迁移](../Sources/Folio/Domain/BookmarkMigration.swift) 在文章校验后运行。首次加载时，在同一事务中追加缺少的语境并清除相应卡片的旧星标。后续加载不会重新加入已移出的词。导入与恢复使用相同规则，保持原有星级、笔记和语境顺序。
- SQLite 版本 2 增加文章表，保留版本 1 的词条和个人星级。文章保存不可变文本、样式、配图和 UTF-16 划词位置。新增卡片和划线一起提交，取消划线保留卡片，删除卡片清理相关划线。
- 关联原文时先按例句字面匹配，再按场景标题或原句索引区分重复段落。原稿只读，绝对路径仅保存在本机偏好。独立词典与学习库分开存储。一次查询在每部词典内复用只读连接和语句，查完即释放。词汇和学习页负责设置预览宽度，阅读释义栏不会改写预览尺寸。

## 验证

运行 `./check.sh` 执行 [XCTest](../Tests/FolioTests)。默认用 [Coast.csv](../Examples/Coast.csv) 在临时目录构造文章，检查关联、存储、重新打开和备份。要追加本地大词书验证，可设置 `FOLIO_READING_FIXTURE` 和 `FOLIO_READING_SOURCES`，分别指定已独立备份的 SQLite 样本和词书目录。测试在副本上运行。

运行 `./Tools/benchmark.sh` 单独编译 Domain 和 Storage，检查这两层能够脱离应用界面运行。脚本对 1,500 和 10,000 张合成卡片比较 JSON 全库保存和 SQLite 单行写入、即时搜索与复用索引。同一批卡片还用于测量新增划线及卡片、取消划线和按卡片查找出处。每组取 11 次运行的中位数，并校验回读内容、查询结果及顺序。耗时不含首次建索引、界面渲染和语音播放。CI 校验结果正确性，不设机器相关的耗时门槛。

更改窗口布局时，用普通和窄窗口、展开和折叠侧栏、深浅外观检查词汇列表与原文往返。更改学习流程时，覆盖跨书阅读后继续、搜索后重启、写入失败后重试和撤销。
