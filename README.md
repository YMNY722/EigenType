<h1 align="center"><img src="docs/icon.png" width="48" height="48" alt=""> EigenType</h1>
<p align="center"><em>Offline Pinyin for macOS that learns your vocabulary.</em></p>

<p align="center"><strong>让 Mac 记住你的用词习惯。常写的专业词，不用每次都拆开选。</strong></p>
<p align="center">自动学习新词和常用搭配 · 结合上下文推荐同音词 · 离线输入，个人词库只留在本机</p>

<p align="center">
  <a href="https://github.com/YMNY722/EigenType/releases/download/v1.6.4/EigenType-1.6.4-macOS-arm64.dmg"><strong>下载 EigenType 1.6.4</strong></a> ·
  <a href="#安装与启用">安装指南</a> ·
  <a href="#数据与隐私">数据与隐私</a> ·
  <a href="https://github.com/YMNY722/EigenType/releases">所有版本</a>
  <br><sub>Apple 芯片 Mac · macOS 13 及以上 · 无需注册 · GPL-3.0-only 开源</sub>
</p>

## 写数学推导和 AI 论文，常用术语只打四个字母

写「用**稀疏矩阵**表示图的邻接关系」时，先选「稀疏」，再选「矩阵」。写「通过**策略蒸馏**训练学生模型」时，依次选「策略」和「蒸馏」。EigenType 会从这些连续选词中学习，**不用手动维护术语表**。

| 场景与简拼 | 学习前的首选 | 分开选词后，再打相同简拼 |
| :---: | :---: | :---: |
| 线性代数<br>`xsjz` | 学生家长<br><img src="docs/sparse-matrix-before.png" width="450" alt="输入 xsjz，稀疏矩阵排在第五位"> | **稀疏矩阵**<br><img src="docs/sparse-matrix-after.png" width="450" alt="学习后，稀疏矩阵升至首选"> |
| 强化学习<br>`clzl` | 材料种类<br><img src="docs/policy-distillation-before.png" width="450" alt="输入 clzl，前五项没有策略蒸馏"> | **策略蒸馏**<br><img src="docs/policy-distillation-after.png" width="450" alt="学习后，策略蒸馏成为首选"> |

以上是 EigenType 1.6.0 在两个独立的空白个人词库中的实际候选。重新打开词库后，「稀疏矩阵」从第五位升到了第一位，「策略蒸馏」从前五项之外升到了第一位。每个人的排序会随选词习惯而变化，部分搭配需要重复几次才会被记住。

## 同样输入 `jixian`，该选「极限」还是「基线」？

| 写作场景 | 光标前的文字 | 键入 | 首选 |
| --- | --- | --- | --- |
| 数学分析 | 求函数的 | `jixian` | **极限** |
| 机器学习实验 | 复现实验 | `jixian` | **基线** |

连打时，后面的词也能帮你选对前面的字。输入 `laidianjianyi`，首选是「**来点建议**」。换成 `laidianxianshi`，首选就是「**来电显示**」。

写优化算法时，把 `tiduxiajiang` 漏打成 `tiduxiajang`，EigenType 会给出带「纠错」标记的**梯度下降**。

**中文和缩写可以一起用。** 学过 `GAN` 之后，打 `ganjue` 仍然首选「感觉」，打 `GANmoxing` 则能选「GAN模型」。输入 `llm`、`ppo` 可以直接选 **LLM**、**PPO**，也可以按回车保留小写原文。

<p align="center">
  <img src="docs/jixian.gif" width="600" alt="在复现实验后输入 ji xian，基线排在极限之前。按下方向键展开候选并移动高亮。">
  <br><sub>在「复现实验」后输入 jixian，按 ↓ 展开候选，方向键移动，Esc 收起。</sub>
</p>

论文已经写了一半？把方法或实验段落粘贴进「从文字学习」，勾选要保留的术语，之后就能用拼音调出。[查看具体操作](#让它学习已经写好的文字)

## 安装与启用

1. 确认「关于本机」中显示的是 Apple 芯片。当前安装包面向 macOS 13 及以上版本，暂未提供 Intel 版。
2. [下载安装包](https://github.com/YMNY722/EigenType/releases/download/v1.6.4/EigenType-1.6.4-macOS-arm64.dmg)，双击磁盘映像，打开里面的「EigenType」。
3. 点击 **安装到这台 Mac**。EigenType 会将设置应用和输入法安装到当前用户目录。若出现「启用输入法」，再点击一次。
4. 在屏幕右上角的输入法菜单选择 **EigenType**，也可以在设置应用中点击「切换到 EigenType」。打开「文本编辑」或设置页的试打框，输入 `nihao` 并按空格确认。

> **首次打开提示**　1.6.4 使用本地签名，尚未使用 Apple Developer ID 签名或通过 Apple 公证。macOS 可能阻止首次打开。请先核对下载来源，阅读 [Apple 关于安全打开应用的说明](https://support.apple.com/zh-cn/102445)，也可以选择[从源码构建](#从源码构建)。

**菜单中没有 EigenType？** 打开「系统设置 → 键盘 → 文字输入 → 编辑」，点击「＋」添加 EigenType。若仍未出现，保存工作后注销并重新登录。

EigenType 作为独立输入源与苹果简体拼音、ABC 等输入源共存。原有键盘布局和系统切换快捷键可以继续使用。需要苹果输入法专有功能时，在 EigenType 菜单中点「切回苹果简体拼音」。

## 第一次使用，试试这三步

1. **先看默认候选。** 输入 `xsjz`，记下「稀疏矩阵」的位置，按 `Esc` 取消。
2. **分两次选词。** 输入 `xishu`，从候选中选「稀疏」。接着输入 `juzhen`，确认「矩阵」。中间不要额外插入空格或标点。
3. **再试简拼。** 另起一行输入 `xsjz`，看看「稀疏矩阵」是否提前。也可以用 `celve` 选「策略」，用 `zhengliu` 选「蒸馏」，再输入 `clzl` 查看「策略蒸馏」的排序。

普通搭配可能需要重复几次。想让某个名称固定排在最前，可以直接在「个人词库」添加并置顶。

## 它怎样学习你的习惯

### 选词与搭配

确认候选后，EigenType 会根据学习设置更新符合条件的词条。你主动翻到后面选中的词，比直接接受首选更能体现偏好。最近常用的词加分更多，旧习惯的影响会随时间减弱。连续确认的前后两个词也能形成搭配，帮助下次连打。

**打错后怎么让它记住？** 如果刚刚选错了词，可以退格删掉错的部分，再输入同音的正确写法。比如把「来电建议」删到只剩「来」，再选「点建议」。开启「记住选词」「自动学习术语」和「根据上下文选词」后，EigenType 会把这次改选记作对「来点建议」的偏好。下一次可以试试简拼 `ldjy`。

### 术语与整句

- **打字过程中**，EigenType 尝试拼接相邻词语，识别带有“算子”“模型”“梯度”等常见专业词尾的组合。普通组合会参考重复出现的次数。
- **输入标点、结束一句或停顿约 1.2 秒后**，EigenType 在后台分析刚通过它输入的片段，提取适合再次输入的术语和常用表达。分析期间可以继续打字。
- **遇到英文缩写**，可以选择大小写合适的候选，也可以直接按回车保留原文。陌生的小写拼写通常需要重复输入，避免偶尔一次拼错就被优先推荐。
- **内置科研词库**覆盖机器学习、语音和图像处理等方向。用不到时可以单独关闭，继续保留个人学习功能。

这里的学习通过本地词频、最近使用时间、相邻搭配和短语提取实现。EigenType 不会扫描整台 Mac 上的文档，也不会自动读取其他输入法以前打过的内容。

### 上下文与纠错

输入同音词时，EigenType 会参考近期选词和当前光标附近的文字。支持提供上下文的应用中，最多临时读取光标前 40、后 16 个 UTF-16 码元。遇到不提供上下文的编辑器，仍可利用刚通过 EigenType 输入的片段。

缺字母、相邻字母颠倒或按到附近按键时，检查带「纠错」标记的候选。你可以照常用方向键改选。输入框和候选栏按音节分隔拼音，分隔空格只用于显示。候选栏随 macOS 浅色和深色模式自动切换，拼音、候选词和序号会与背景同步换色。

### 让它学习已经写好的文字

| 想怎么学 | 操作 |
| --- | --- |
| 先检查再保存 | 打开 EigenType 设置 →「从文字学习」，粘贴文字，点击「识别词语」，勾选要记住的片段后保存 |
| 从其他应用送入文字 | 选中一段文字，打开该应用的「服务」菜单，选择「用 EigenType 学习所选文字」 |
| 直接提取 | 选中文字，在 EigenType 输入法菜单中点击「学习选中文字」。此入口会直接保存识别出的新词 |
| 明确指定一个名称 | 打开「个人词库」→「添加词条」，填写名称和可选短码，按需置顶 |

较长文章可以分批处理。「从文字学习」每次分析前 16,000 字，最多展示约 100 个片段。如果应用不支持读取选区，直接粘贴即可。

## 直接输入表情

在中文输入状态下，输入 `emoji` 就能看到常用表情。按 ↓ 展开，方向键移动，空格确认，也可以按数字键直接选。想保留输入的英文字母，直接按回车。

| 想输入 | 按键 |
| --- | --- |
| 😂 | `emojixiaoku` 后按空格 |
| 👍 | `emojidianzan` 后按空格 |
| ❤️ | `emojiaixin` 或 `emojiheart` 后按空格 |
| 🚀 | `emojirocket` 后按空格 |

直接输入 `xiaoku`、`dianzan`、`aixin` 也会在中文候选旁显示对应表情。可在设置中关闭「表情符号候选」。

## 键盘和候选栏

候选栏默认每行 5 项。支持鼠标点选、触控板滚动和键盘翻页。展开动画还在播放时就能选词或收起面板。开启 macOS 的「减弱动态效果」后，EigenType 会跟随系统设置。

| 按键 | 功能 |
| --- | --- |
| `←` / `→` | 上一个或下一个候选，可连续跨页 |
| `↓` | 从单行展开，再按移到下一行 |
| `↑` | 展开后移到上一行 |
| `空格` / `1` 至 `5` | 确认高亮项，或选择高亮行内对应序号的词 |
| `Tab` / `Shift + Tab` | 下一个或上一个候选 |
| `-` / `=` 或 `[` / `]` | 前后翻页 |
| `Option + ←` / `Option + →` | 在当前拼音中移动光标，方便改一个字母 |
| `回车` | 直接按保留原文，移动候选或展开后按则确认选词 |
| `Esc` | 先收起展开面板，再按取消输入 |
| `Shift + 删除` | 刚选错词时恢复拼音，需要当前应用支持读取选区 |
| `Shift` | 按住输入大写，可在设置中开启轻按切换中英文 |
| `Option + 数字` | 在拼音串中插入数字 |
| `Option + Tab` | 按首字声调筛选，连续按可切换 |
| `Shift + 空格` | 拆字查找，例如先打 `jiji` 再按组合键查找“喆” |
| `u` 加笔画 | 横 `h`、竖 `s`、撇 `p`、捺 `n`、折 `z`、通配 `x` |
| `Option + Shift + H` | 切换中文与半角标点 |

## 数据与隐私

**每个 macOS 用户都有自己的个人词库。** 安装包附带基础词典和通用术语，新用户从空白个人词库开始。EigenType 在本机完成输入、纠错、排序和学习，无需账号，也不向项目维护者上传个人输入。

| 设置 | 对学习和候选的影响 |
| --- | --- |
| 关闭「记住选词」 | 停止新增自动学习记录，已有个人词条仍可使用 |
| 关闭「自动学习术语」 | 减少自动合并新词，保留基础选词记忆 |
| 关闭「从已输入的句子学习」 | 关闭句子分析与相邻词连打推荐，基础选词和术语开关独立控制 |
| 关闭「根据上下文选词」 | 停止读取光标附近文字，已学到的搭配仍可参与排序 |
| 打开「隐私模式」 | 暂停学习，隐藏个人候选，停用上下文读取和系统自定义短语。关闭后可继续使用原有词库 |

个人词库保存在 `~/Library/Application Support/ZhiciPinyin/memory.sqlite3`。它包含已学词语、输入码、使用次数、最近使用时间、前后搭配、置顶状态及偏好设置。输入时临时分析的上下文不会作为文档存档。自动学习可能保留有意义的短语，手动选择「同时把整段保存为短语」时会保存所选原文。

- **查看与纠正**　在「个人词库」按文字、拼音或短码搜索，可筛选自动术语、选词记忆、常用表达和手动词条。可以编辑、置顶或忘记某个词。基础词典中本来就有的词仍可能出现。
- **导入与导出**　支持 UTF-8 纯文本，每行一个词，词和自定义短码之间用制表符分隔。导出的是词语和输入码，不包含使用频率和搭配历史。请妥善保管导出的文件。
- **清除数据**　在「使用帮助」中点击「清空记忆」可删除个人词条，包括手动添加的词。隐私模式不会删除数据。

## 更新与移除

**从 1.6.0 至 1.6.3 升级**　打开新版磁盘映像中的 EigenType，切换到其他输入源后点击「更新到 1.6.4」。已有的个人词库、置顶词和设置会继续保留。

先切换到其他输入源。需要重新安装时，在「使用帮助」中点击「重新安装」。如需卸载，在同一页面点击「移除输入法」。移除操作会保留设置应用和个人词库，便于以后重新安装。如果还要删除个人词条，请在移除前按需导出并清空记忆。

## 从源码构建

在 Apple 芯片 Mac 上使用原生终端，准备好 Xcode 命令行工具、Swift 编译器和 Python 3。首次构建会从 [librime 官方发行页](https://github.com/rime/librime/releases/tag/1.19.0) 下载 1.19.0 的 macOS 通用二进制包，基础词典源码随仓库提供。

```bash
git clone https://github.com/YMNY722/EigenType.git
cd EigenType
./build.sh
```

构建完成后，打开 `Release` 目录下对应版本的 `EigenType-<版本号>-macOS-arm64.dmg`。构建脚本只生成安装包，安装和启用由你在应用中完成。

| 想了解或修改 | 代码入口 |
| --- | --- |
| 按键处理、拼音分段、系统输入接口 | [Controller.swift](Sources/Input/Controller.swift) · [Bridge.m](Sources/Input/Bridge.m) |
| 个人词库、选词学习、相邻词连打 | [Lexicon.swift](Sources/Core/Lexicon.swift) · [Learning.swift](Sources/Core/Learning.swift) · [PhraseLinks.swift](Sources/Core/PhraseLinks.swift) |
| 句子提取、停顿触发 | [Passage.swift](Sources/Core/Passage.swift) · [SentenceDraft.swift](Sources/Input/SentenceDraft.swift) |
| 候选排序、同音消歧、拼音纠错 | [Ranker.swift](Sources/Input/Ranker.swift) · [WritingContext.swift](Sources/Input/WritingContext.swift) · [SpellingAid.swift](Sources/Input/SpellingAid.swift) |
| 候选窗与动画 | [Panel.swift](Sources/Input/Panel.swift) · [Motion.swift](Sources/Input/Motion.swift) |
| 默认术语与上下文示例 | [terms.txt](Assets/terms.txt) · [context.tsv](Assets/context.tsv) |
| 安装、设置和词库管理 | [Sources/Center](Sources/Center) |

## 反馈与贡献

欢迎在 [Issues](https://github.com/YMNY722/EigenType/issues) 提交复现步骤、建议或词库改进。遇到排序问题时，附上 macOS 版本、使用的应用、输入的拼音、当前首选和期望候选即可。请用虚构例句复现，避免上传私人对话、未公开的项目资料或个人词库。

## 开源许可与致谢

EigenType 的原创代码和资源采用 [GNU GPL 第 3 版（GPL-3.0-only）](LICENSE)。第三方组件沿用各自的许可，原始声明见 [Vendor/Licenses](Vendor/Licenses)。

感谢 [librime](https://github.com/rime/librime) 提供拼音解码引擎，[雾凇拼音](https://github.com/iDvel/rime-ice) 提供基础词典及中英文数据，[五笔画](https://github.com/rime/rime-stroke) 和 [部件拆字字典](https://github.com/mirtlecn/rime_radical_pinyin) 提供辅助输入数据。
