<h1 align="center"><img src="docs/icon.png" width="48" height="48" alt=""> EigenType</h1>
<p align="center"><strong>记住常用术语，看上下文选词，长句中多打或漏打一个字母也能纠正。</strong><br>
macOS 离线拼音输入法 · 约 91 万条补充词条 · 本机学习 · 无需账号</p>

<p align="center">
  <a href="https://github.com/YMNY722/EigenType/releases/download/v1.8.3/EigenType-1.8.3-macOS-arm64.dmg"><strong>下载 EigenType 1.8.3</strong></a> ·
  <a href="#安装与启用">安装指南</a> ·
  <a href="docs/guide.md">使用手册</a> ·
  <a href="https://github.com/YMNY722/EigenType/releases">所有版本</a>
  <br><sub>Apple 芯片 Mac · macOS 13 及以上</sub>
</p>

## 和 Mac 自带拼音有什么不同？

| 场景 | 苹果简体拼音 | EigenType |
| --- | --- | --- |
| 记术语 | [给短语设置输入码](https://support.apple.com/zh-hans/guide/chinese-input-method/cim165f83982/mac) | 选过「稀疏」和「矩阵」，再打 `xsjz` 就能优先选到**稀疏矩阵**。也能[从论文批量提取术语](docs/guide.md#让它学习已经写好的文字) |
| 选同音词 | [常用词优先](https://support.apple.com/zh-hans/guide/chinese-input-method/cim21aa5fa50/mac) | 同样打 `gongshi`，在「数学」后首选**公式**，在「达成」后首选**共识** |
| 长句纠错 | [自动纠正拼写](https://support.apple.com/zh-hans/guide/chinese-input-method/cim21aa5fa50/mac) | `tiduxiajangdeguocheng` → **梯度下降的过程**。少打一个 `i`，也能整句输入 |

**误碰相邻键也能选整词。** 打 `tingjian` 时碰到旁边的 `y`，`tyingjian` 仍首选**听见**。连打 `womeityingjian`，首选**我没听见**。

**纠错也会适应你的习惯。** 经常把 `xiao` 打成 `xio`？多次主动改正后，相关建议会更靠前。误拼和个人词条分开保存。

### 同样打 `xsjz`，首选从「学生家长」变成「稀疏矩阵」

连续选中「稀疏」和「矩阵」后，再打 `xsjz`，按空格就能输入整个术语。

| EigenType 学习前 · 第 5 位 | EigenType 学习后 · 第 1 位 |
| :---: | :---: |
| <img src="docs/sparse-matrix-before.png" width="450" alt="EigenType 学习前，学生家长排第一，稀疏矩阵排第五"> | <img src="docs/sparse-matrix-after.png" width="450" alt="EigenType 学习后，稀疏矩阵排第一"> |

<sub>以上为 EigenType 学习前后对比。排序因人而异，读取前后文需应用支持。[试试「策略蒸馏」](docs/guide.md#试打简拼)</sub>

## 安装与启用

打开下载的磁盘映像，双击 **EigenType** → **安装到这台 Mac** → 在菜单栏切换到 **EigenType**。升级会保留个人词库和设置。

**确认后按删除键直接删字。** 想重新选词，在上屏后 5 秒内按 `Shift + 删除`，需应用支持替换原文。

**打到一半想用英文？** 轻按 `Shift`，剩余字母原样上屏并切到英文。再按一次切回中文。

> 1.8.3 尚未通过 Apple 公证。如果提示「Apple 无法验证」，请先核对来源，参阅[首次打开说明](docs/guide.md#安装与启用)。

## 数据与隐私

词库保存在本机。学错的词可以单独删除，开启隐私模式可暂停学习并隐藏个人候选。[管理个人词库](docs/guide.md#数据与隐私)

[快捷键](docs/guide.md#键盘和候选栏) · [升级与卸载](docs/guide.md#更新与移除) · [从源码构建](docs/guide.md#从源码构建) · [反馈问题](https://github.com/YMNY722/EigenType/issues) · [GPL-3.0-only](LICENSE) · [致谢](docs/guide.md#开源许可与致谢)
