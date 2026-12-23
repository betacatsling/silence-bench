# 空椅默录

在读过的句子里背单词。空椅默录是一款原生 macOS 应用，能把自己的例句、场景和笔记放在词典释义旁边，按记忆情况安排复习。

Silence Bench is a native macOS vocabulary app built with SwiftUI. Import your own reading notes, compare definitions, and review with FSRS. Works offline, with a Chinese or English interface.

[下载 Apple Silicon 版](https://github.com/betacatsling/silence-bench/releases/latest) · [试用示例词书](Examples/Coast.csv) · [构建与测试](#构建与测试) · [代码结构](docs/Architecture.md)

![空椅默录的资料库，左侧是词书和篇章，中栏是单词列表，右侧显示释义和上下文](docs/images/library.png)

## 开始学习

要求 macOS 15 或更高版本。解压后将 `Silence Bench.app` 拖进「应用程序」。中文环境下显示为「空椅默录」，英文环境下显示为「Silence Bench」。发布包使用本机临时签名，未经 Apple 公证，macOS 可能阻止首次打开。也可以按下文从源码构建。

1. 选择「内置词书」，或用 ⌘I 导入 [海岸手记](Examples/Coast.csv)。预览时可以改词书名、调整列的对应关系。
2. 选中一本词书或其中一篇，按 ⌘↩ 开始。本轮优先安排到期词，再加入新词。
3. 先看英文例句，按空格看释义。翻面后按 ← 选「忘了」，按 → 选「记得」。每次选择都会保存。按 ⌘L 返回资料库。

在资料库或翻面后的学习卡上，点「笔记」正文就能直接修改。没有笔记时，点「添加笔记…」开始写。点「完成」、点到别处或切换卡片都会自动保存。笔记只改动当前词条，同一拼写在其他词书里的笔记和复习进度不受影响。

![学习界面，单词和原句居中，顶部显示本轮进度](docs/images/review.png)

## 应用内更新

从 1.7.0 起，应用默认每 4 小时向 GitHub Releases 检查稳定版。检查只读取版本清单，不上传词书、学习记录或系统配置。离线时可以照常背词。

- 将鼠标移到左下角「设置」一行，点击右侧出现的刷新图标即可立即检查。侧栏折叠时，也可以从「空椅默录」菜单检查。
- 发现新版时，按钮会变为「更新至 …」。点击后下载，验证签名，通过后安装并重新打开应用。学习或导入尚未结束时会暂缓重启。
- 1.6.0 没有内置更新器，需手动安装一次新版。请将应用放在可写的「应用程序」文件夹再更新。可选离线语音会在更新前保留到本机数据目录。

## 窗口与设置

按 ⌘, 切换中英文界面、外观、每轮词数、进度显示和例句显示。切换界面语言不会改写词书和词典原文。

点击「美」或「英」对比发音。点击英文例句末尾的喇叭朗读整句，右键可临时切换口音。标准版使用 macOS 系统语音，音色取决于本机安装的语音。可选的本地模型见下方构建说明。

### 快捷键

按 ⌘, 打开设置，选「快捷键」，点击要改的按键并按下新键。Esc 取消录入，⌫ 清除绑定。点该行的回转箭头可恢复单项默认值，也可以全部恢复默认。改动立即生效并保存在本机。

复习、朗读、收藏和复制可以用单键。不含 ⌘ 的快捷键只在学习时生效，方便在资料库里搜索和浏览。资料库操作需搭配 ⌘。

| 默认快捷键 | 操作 |
| --- | --- |
| 空格 | 看释义 |
| ← / → | 翻面后选「忘了」/「记得」 |
| ⌘↩ / ⌘L | 开始学习 / 返回资料库 |
| ⌘F | 搜索单词、释义、场景、例句或笔记 |
| ⌘D | 收藏当前卡片或取消收藏 |
| ⌘R / ⇧⌘R | 朗读单词 / 例句 |
| ⇧⌘C | 复制当前单词 |
| ⌘N | 新建词条 |
| ⇧⌘B | 浏览内置词书 |
| ⌘I / ⇧⌘E | 导入词书 / 导出筛选后的 CSV |

## 个人星级和单词本

词典词头旁的五颗星只表示个人星级，默认为 0。点击第几颗星就标为几星，再点当前亮起的最后一颗即可清零。同一拼写在不同词书和词典中共用一个星级，忽略大小写和首尾空格。不同词形、短语分开记录。

左栏「单词本」按星级从高到低列出已打星的词，支持搜索、按星级筛选和移出。查到的新词也可以直接打星。个人星级不会创建学习卡、改变复习安排或改写原词典。原来词书里的星标以「收藏单词」和书签图标保留。完整 JSON 备份包含个人星级。

在「单词本」中，按星级或搜索词筛选后，点「开始学习」即可练习当前列表。没有符合条件的单词时，按钮会变灰。同一拼写只练一次，优先使用已有的词书语境，只有词典释义的单词也能练习。每轮结束后可以单独重练忘记的词。单词本练习不改星级，也不改变词书的复习时间。

## 多词典联合查询

资料库、单词本和学习页共用同一套查词规则。应用在本机查询已导入的词典、WordNet 和 macOS 系统词典，按以下顺序选择结果。

1. 完整词条或词条中的短语释义。同类结果按词典优先级排列。
2. 包含短语的例句，标为「例句匹配」。
3. 相关单词。仅能查到组成短语的单词时，显示「参见词条」。

例如，查询 `in her stead` 时也会寻找 `in someone’s stead`。识别到匹配段落后，点击「完整词条」可以查看其他义项，再点击「仅看匹配」返回。不同 MDX 的排版和标记会影响定位效果。找不到独立义项时，仍可打开原词条查看。

点击释义右上角的词典名称即可查看其他来源和匹配类型。临时切换只影响当前词条。按 ⌘, 打开「词典」，拖动或点击箭头调整长期优先级。首次升级沿用原首选词典，新导入的词典会追加在现有顺序后面。个人星级仍关联原词或完整短语，切换释义不会影响复习。

## 词典与词书

词书决定背什么，词典提供可在不同词书复用的释义。右侧查词不会改写个人卡片。

对于能识别结构的双语词典，应用会分行显示中英文释义，并在例句中突出当前单词。新牛津的部分词条还可以点击「细分义项」展开或收起更多解释和例句。

- 系统词典通过 macOS Dictionary Services 返回当前启用的词典释义。显示内容取决于系统词典顺序。点击箭头可进入系统词典应用查看其他来源。
- [WordNet 3.0](https://wordnet.princeton.edu/) 提供英文释义和同义词。随应用附带 147,306 个不同词头、206,941 条词义记录。用 Tools/wordnet.py 和 [NLTK 数据包](https://raw.githubusercontent.com/nltk/nltk_data/gh-pages/packages/corpora/wordnet.zip) 重建，许可在 Resources/WordNet-LICENSE.txt。
- 自己的参考词典从「文件 → 导入独立词典」导入。使用 [UTF-8 制表符模板](Examples/独立词典.tsv)，每行词头和释义用 Tab 分隔。同一词头可有多行，释义内部的换行写成字面量 `\n`。以文件名命名，保存在数据目录的 Dictionaries 文件夹，单独备份。

### 导入 MDict 词典

将同名的 MDX 和 MDD 放在同一目录，选择「文件 → 导入独立词典」，也可以直接拖入 MDX。会一起读入同名 MDD 和形如 `书名.1.mdd` 的分卷。导入成功后自动加入联合查询。若后续补充资源，请将整套文件统一换一个名称重新导入。只打开 MDD 时仍需同目录的主文件。

独立导入进程使用本机 Xcode 或命令行工具的 /usr/bin/python3 和 [mdict-utils 1.3.14](https://pypi.org/project/mdict-utils/1.3.14/) 阅读组件。导入结果保存在本机 SQLite 文件，查词无需 Python 或联网。正文按 HTML 显示，可以使用包内的样式、图片和兼容的音频资源，支持词条跳转。禁用词典网页脚本和外部网络资源，依赖脚本的交互功能可能不显示。实际测试使用 MDict 2.0，未覆盖所有版本和需要注册的词典。


## 导入自己的词书

按 ⌘I 或拖入一个文件。导入前可修改词书名、检查首行和重新分配各列。只提供英文也可以，勾选离线补全会查询内置词典，未命中时留空。用 **双星号** 标出例句里实际出现的词形。参见 [CSV](Examples/词库模板.csv)、[JSON](Examples/词库模板.json) 和 [Markdown](Examples/词库模板.md)。

- UTF-8 CSV、TSV 或每行一词的 TXT。表格可无表头。使用 Numbers 或 Excel 时请先导出 CSV。含英文逗号、换行或引号的字段请用双引号包围，内部双引号写两次。
- JSON 支持对象数组、字符串数组或带 words 数组的对象。自定义字段可任意命名。数组与嵌套对象会转为多行文字，若要保留结构请保留原始文件。
- Markdown 可用一级标题分组，二级标题写单词，正文按模板逐行填写。也支持含单词列的简单竖线表格。直接选文件夹会按文件名读取本层 Markdown，跳过 README.md。请将词表和普通文章分开。

导入只读取原稿，不监听或回写。词书名、分组、英文、场景一起决定匹配关系，同一组合下多条记录按顺序匹配。默认跳过已匹配项，勾选更新会合并非空字段，保留复习进度。改了分组或场景会产生新条目，原稿删词不会自动删除本机记录。

## 导出与恢复

应用更名后仍从 `~/Library/Application Support/Folio/` 读取原有词库和进度，无需手动迁移。首次升级时自动从旧版 `Library.json` 迁移到 `Library.sqlite`，原文件保留。之后新增的进度只写入数据库。

- 完整迁移词书、复习进度和个人星级，请用「文件」菜单导出 JSON 备份。用 ⌘I 恢复会替换全部词书，替换前会自动保存一份副本。
- CSV 适合分享词表，不含复习进度。独立词典位于 `Dictionaries/`，请单独备份。发布包不含个人词书、个人学习记录或商业词典。

## 构建与测试

使用 Xcode 26 或更高版本的 macOS SDK 和 Swift 6。词典数据和 FSRS 随仓库提供。SwiftPM 首次构建会下载并校验 Sparkle。

```sh
git clone https://github.com/betacatsling/silence-bench.git
cd silence-bench
./check.sh
./build.sh release
open ".build/Silence Bench.app"
```

Apple Silicon 可选用本地合成语音 Amy（美式）和 Cori（英式）。首次构建会下载并校验[语音依赖](Vendor/Speech/SOURCES.md)，播放时无需联网。

```sh
./build.sh release --voices
./Tools/check-voices.sh
```

发布流程参见[签名和发布更新](docs/Releases.md)。

## 第三方组件

- [Sparkle](https://sparkle-project.org/documentation/) 负责更新检查、签名验证和重启安装。[许可](https://github.com/sparkle-project/Sparkle/blob/2.11.1/LICENSE)

- [swift-fsrs](https://github.com/open-spaced-repetition/swift-fsrs/tree/74cb02977ba94dd505aa2a13149238b5f5d48a1b) 提供 FSRS-6 排期。[许可](Resources/FSRS-LICENSE.txt)
- [ECDICT](https://github.com/skywind3000/ECDICT) 提供离线补全和七本内置选词集。选词依据词频和标签，仅供练习。运行 `python3 Tools/dictionary.py ecdict.csv` 可重建。[许可](Resources/ECDICT-LICENSE.txt)
- [WordNet](https://wordnet.princeton.edu/) 提供英文词义和同义词。[许可](Resources/WordNet-LICENSE.txt)
- [MDict 阅读组件与许可说明](Tools/MDict/NOTICE.txt) 随独立导入程序提供。
