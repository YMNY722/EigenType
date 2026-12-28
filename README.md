<h1 align="center"><img src="docs/icon.png" width="48" height="48" alt=""> EigenType</h1>
<p align="center"><strong>分开选过的术语，下次用简拼连打。遇到同音词看上下文，打错一个字母也能接着写。</strong><br>
macOS 离线拼音输入法 · 约 91 万条补充词条 · 本机学习 · 无需账号</p>

<p align="center">
  <a href="https://github.com/YMNY722/EigenType/releases/download/v1.8.8/EigenType-1.8.8-macOS-arm64.dmg"><strong>下载 EigenType 1.8.8</strong></a> ·
  <a href="#安装与启用">安装与升级</a> ·
  <a href="docs/guide.md">使用手册</a> ·
  <a href="https://github.com/YMNY722/EigenType/releases">所有版本</a>
  <br><sub>Apple 芯片 Mac · macOS 13 及以上</sub>
</p>

## 和 Mac 自带拼音有什么不同？

| 场景 | 苹果简体拼音 | EigenType |
| --- | --- | --- |
| 记术语 | [自定义短语和输入码](https://support.apple.com/zh-hans/guide/chinese-input-method/cim165f83982/mac) | 连续选过「稀疏」和「矩阵」，再打 `xsjz` 就能优先选到**稀疏矩阵**。也能[从论文批量提取术语](docs/guide.md#让它学习已经写好的文字) |
| 看上下文 | [显示联想词语](https://support.apple.com/zh-hans/guide/chinese-input-method/cim21aa5fa50/mac) | 同样打 `gongshi`，「数学」后优先给出**公式**，「达成」后优先给出**共识** |
| 纠正误拼 | [自动纠正拼写](https://support.apple.com/zh-hans/guide/chinese-input-method/cim21aa5fa50/mac) | `tyingjian` → **听见**。长句中间漏了一个 `i`，`tiduxiajangdeguocheng` → **梯度下降的过程** |

**全拼和简拼可以混着打。** `xiaorongsy` → **消融实验**，`mingtianshangwushidiankh` → **明天上午十点开会**。

**写公式不用切输入法。** `lambda` → **λ**，`alpha` → **α**，`beta` → **β**。输入 `math` 按 ↓ 浏览[数学符号和希腊字母](docs/guide.md#数学符号和希腊字母)。

**主动改选比默认上屏更能说明你的偏好。** 经常把 `xiao` 打成 `xio`？多次主动改正后，相关建议会更靠前。误键习惯与个人词条分开保存。

### 同样打 `xsjz`，学习前后有什么不同？

| 学习前 · 稀疏矩阵排第 5 | 连续选过「稀疏」「矩阵」后 · 排第 1 |
| :---: | :---: |
| <img src="docs/sparse-matrix-before.png" width="450" alt="EigenType 学习前，学生家长排第一，稀疏矩阵排第五"> | <img src="docs/sparse-matrix-after.png" width="450" alt="EigenType 学习后，稀疏矩阵升至首选"> |

<sub>两图均为 EigenType。候选顺序因人而异，读取前后文需应用支持。[试试「策略蒸馏」](docs/guide.md#试打简拼)</sub>

## 安装与启用

**首次安装**　打开磁盘映像，双击 **EigenType** → **安装到这台 Mac** → 在菜单栏切换到 **EigenType**。

**旧用户直接升级，保留个人记忆。** 在同一台 Mac、同一 macOS 用户下，切到 ABC 或苹果拼音，打开新版磁盘映像中的 EigenType，点 **更新到 1.8.8**。无需卸载或导出词表。安装程序会先备份，再更新程序。[查看备份与恢复](docs/guide.md#更新与移除)

> 当前版本使用本地签名，尚未通过 Apple 公证。如果提示「Apple 无法验证」，请先核对来源并阅读[首次打开说明](docs/guide.md#安装与启用)。

按 `↓` 展开候选，`←` `→` 移动，空格确认。确认后直接退格删字。轻按 `Shift` 可让还没选词的字母原样上屏并切到英文。

## 数据与隐私

每位用户从自己的空白个人词库开始，输入和学习都在本机完成。记忆不会自动跨设备或账户同步。可单独忘记某个词，或用隐私模式暂停学习并隐藏个人候选。[管理个人词库](docs/guide.md#数据与隐私)

[快捷键](docs/guide.md#键盘和候选栏) · [升级与卸载](docs/guide.md#更新与移除) · [从源码构建](docs/guide.md#从源码构建) · [反馈问题](https://github.com/YMNY722/EigenType/issues) · [GPL-3.0-only](LICENSE) · [致谢](docs/guide.md#开源许可与致谢)
