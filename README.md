<h1 align="center"><img src="docs/icon.png" width="48" height="48" alt=""> EigenType</h1>
<p align="center"><strong>微博、抖音、知乎、B 站的热词，打简拼就能选。</strong><br>
macOS 拼音输入法 · 记住常用表达 · 结合上下文纠错 · 离线输入数学符号</p>

<p align="center">
  <a href="https://github.com/YMNY722/EigenType/releases/download/v1.9.3/EigenType-1.9.3-macOS-arm64.dmg"><strong>下载 EigenType 1.9.3</strong></a> ·
  <a href="docs/guide.md#云端新词">联网热词</a> ·
  <a href="#安装与升级">安装与升级</a> ·
  <a href="docs/guide.md">使用手册</a> ·
  <a href="https://github.com/YMNY722/EigenType/releases">所有版本</a>
  <br><sub>Apple 芯片 Mac · macOS 13 及以上 · 同一账户升级保留个人词库</sub>
</p>

<p align="center">
  <img src="docs/cloud-words.png" width="566" alt="输入 kncd，首选保留开奶茶店，第二项是带云标记的跨年穿搭"><br>
  <sub>输入 <code>kncd</code>，按 2 选「跨年穿搭」。热榜会变，候选顺序也会因人而异。</sub>
</p>

**开启联网热词**　打开 EigenType 的「输入与设置 → 云端新词」。首次开启会补充近七天的中文热词，之后约每小时更新。全拼和简拼都能用，新词旁有 ☁︎ 标记，原来的本地首选不变。

**输入内容留在 Mac 上。** 联网只下载公开榜单和词表，拼音匹配、上下文判断和个人学习都在本机完成。新用户默认关闭联网，离线也能正常打字。

## 和 Mac 自带拼音有什么不同？

| 场景 | 苹果简体拼音 | 用 EigenType 试一试 |
| --- | --- | --- |
| 记住术语 | [自定义短语和输入码](https://support.apple.com/zh-hans/guide/chinese-input-method/cim165f83982/mac) | 连续选过「稀疏」和「矩阵」，下次打 `xsjz`，**稀疏矩阵**就能排到前面 |
| 区分同音词 | [显示联想词语](https://support.apple.com/zh-hans/guide/chinese-input-method/cim21aa5fa50/mac) | 同样打 `gongshi`，「数学」后优先选**公式**，「达成」后优先选**共识** |
| 纠正误拼 | [自动纠正拼写](https://support.apple.com/zh-hans/guide/chinese-input-method/cim21aa5fa50/mac) | 多按一个键，`tyingjian` → **听见**。句中少打一个字母，`tiduxiajangdeguocheng` → **梯度下降的过程** |

**主动改选比直接按空格更有分量。** 经常把 `xiao` 打成 `xio`？多次改正后，相关建议会更靠前。误键习惯与个人词条分开保存。写论文时，也可以[从文字中批量提取术语](docs/guide.md#让它学习已经写好的文字)。

| 第一次打 `xsjz` | 连续选过「稀疏」「矩阵」后 |
| :---: | :---: |
| <img src="docs/sparse-matrix-before.png" width="450" alt="学习前，稀疏矩阵排第五"> | <img src="docs/sparse-matrix-after.png" width="450" alt="学习后，稀疏矩阵升至首选"> |

<sub>两图均为 EigenType。候选顺序因人而异，读取前后文需应用支持。</sub>

## 试试这几个输入

- **长句简拼**　`wshlcfm` → 晚上回来吃饭吗。全拼和简拼也能混用，`xiaorongsy` → 消融实验。
- **改拼音**　按 ↑ 后用 ← → 移到错字母旁修改。按 ↓ 回到末尾，退格从最后一个字母开始删。再按 ↓ 才展开候选。
- **[数学符号容错](docs/guide.md#数学符号和希腊字母)**　`lambda` → λ。少打一个字母的 `gama` 可选 γ，顺序打反的 `sgima` 可选 σ。短拼写重名时试试 `mathpi` → π。
- **[上屏联想](docs/guide.md#上屏联想)**　确认「北国风光」，按两次 Tab 依次接上「，千里冰封」「，万里雪飘」。内置 6,000 多组唐诗宋词上下句。

在[候选栏动画](docs/guide.md#候选栏动画与透明度)里试试轻滑、舒展、淡映和液态玻璃。液态玻璃有灵动、流光、柔雾、轻快四种风格。

## 安装与升级

**首次安装**　[下载磁盘映像](https://github.com/YMNY722/EigenType/releases/download/v1.9.3/EigenType-1.9.3-macOS-arm64.dmg)并打开，双击 **EigenType** → **安装到这台 Mac**，从菜单栏切换到 EigenType。

**旧用户直接更新，无需卸载或导出词库。** 在原来的 Mac 和 macOS 用户账户下，先切换到 ABC 或苹果拼音，退出旧版设置应用。打开新版磁盘映像里的 EigenType，点击 **更新到 1.9.3**。

**升级保留个人词库。** 安装程序先备份已有记忆，再替换应用。备份失败会停止更新。个人词条、置顶、短码、选词偏好、误键习惯和联网开关继续沿用。热词缓存与个人词库分开保存。[备份与恢复说明](docs/guide.md#更新与移除)

> 安装包使用本地签名，尚未通过 Apple 公证。若提示「Apple 无法验证」，请核对下载来源并参阅[首次打开说明](docs/guide.md#安装与启用)。

按 ↓ 展开候选，← → 移动，空格确认。确认后退格直接删字。轻按 Shift 可以把尚未转换的字母原样输入并切到英文。

## 数据与隐私

每位新用户从空白个人词库开始。学习记录保存在本机，不会自动跨设备或账户同步。隐私模式会暂停学习并隐藏个人候选。[管理个人词库](docs/guide.md#数据与隐私)

[快捷键](docs/guide.md#键盘和候选栏) · [升级与卸载](docs/guide.md#更新与移除) · [从源码构建](docs/guide.md#从源码构建) · [反馈问题](https://github.com/YMNY722/EigenType/issues) · [GPL-3.0-only](LICENSE) · [致谢](docs/guide.md#开源许可与致谢)
