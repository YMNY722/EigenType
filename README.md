<h1 align="center"><img src="docs/icon.png" width="48" height="48" alt=""> EigenType</h1>
<p align="center"><strong>从「耳机盒」到「稀疏矩阵」，常用词只打首字母。</strong><br>
macOS 离线拼音输入法 · 约 91 万条补充词条 · 本机学习 · 无需账号</p>

<p align="center">
  <a href="https://github.com/YMNY722/EigenType/releases/download/v1.7.9/EigenType-1.7.9-macOS-arm64.dmg"><strong>下载 EigenType 1.7.9</strong></a> ·
  <a href="#安装与启用">安装指南</a> ·
  <a href="docs/guide.md">使用手册</a> ·
  <a href="https://github.com/YMNY722/EigenType/releases">所有版本</a>
  <br><sub>Apple 芯片 Mac · macOS 13 及以上</sub>
</p>

## 和 Mac 自带拼音有什么不同？

| 场景 | 苹果简体拼音 | EigenType |
| --- | --- | --- |
| 记术语 | [给短语设置输入码](https://support.apple.com/zh-hans/guide/chinese-input-method/cim165f83982/mac) | 边选词边学，也能粘贴一段论文，[批量提取术语](docs/guide.md#让它学习已经写好的文字) |
| 选同音词 | [常用词优先](https://support.apple.com/zh-hans/guide/chinese-input-method/cim21aa5fa50/mac) | 首次输入 `ejh` 或 `erjihe` → **耳机盒**，连打 `erjiheshouji` → **耳机和手机** |
| 漏拼纠错 | [自动纠正拼写](https://support.apple.com/zh-hans/guide/chinese-input-method/cim21aa5fa50/mac) | `tiduxiajang` → **梯度下降**。标明「纠错」，只记正确拼音 |

### 同样打 `xsjz`，首选从「学生家长」变成「稀疏矩阵」

连续选中「稀疏」和「矩阵」后，再打 `xsjz`，按空格就能输入整个术语。

| EigenType 学习前 · 第 5 位 | EigenType 学习后 · 第 1 位 |
| :---: | :---: |
| <img src="docs/sparse-matrix-before.png" width="450" alt="EigenType 学习前，学生家长排第一，稀疏矩阵排第五"> | <img src="docs/sparse-matrix-after.png" width="450" alt="EigenType 学习后，稀疏矩阵排第一"> |

<sub>以上为 EigenType 学习前后对比，1.7.9 已复测。排序因人而异，读取前后文需应用支持。[试试「策略蒸馏」](docs/guide.md#试打简拼)</sub>

## 安装与启用

打开下载的磁盘映像，双击 **EigenType** → **安装到这台 Mac** → 在菜单栏切换到 **EigenType**。可随时切回苹果拼音。

> 1.7.9 尚未通过 Apple 公证。如果提示「Apple 无法验证」，请先核对来源，参阅[首次打开说明](docs/guide.md#安装与启用)。

## 数据与隐私

词库保存在本机。学错的词可以单独删除，开启隐私模式可暂停学习并隐藏个人候选。[管理个人词库](docs/guide.md#数据与隐私)

[快捷键](docs/guide.md#键盘和候选栏) · [升级与卸载](docs/guide.md#更新与移除) · [从源码构建](docs/guide.md#从源码构建) · [反馈问题](https://github.com/YMNY722/EigenType/issues) · [GPL-3.0-only](LICENSE) · [致谢](docs/guide.md#开源许可与致谢)
