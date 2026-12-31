import Foundation

/// A small grammar of everyday constructions. Each slot is a set of alternatives,
/// not an enumeration of sentences. Match existing text literally and the active
/// range by whole syllables. No text outside the active range can be replaced.
final class PhraseGrammar {
    private struct Token {
        let chars: [Character]
        let sounds: [String]
    }
    private struct Pattern {
        let slots: [[Token]]
        let strength: Int
        let final: Bool
    }
    private var starts = [String:[Pattern]]()
    private var longest = 0

    init() {
        var sounds: [Character:String] = ["地":"di", "得":"de", "的":"de", "了":"le", "还":"hai",
                                          "行":"xing", "给":"gei", "说":"shuo", "长":"chang", "重":"chong", "哦":"o"]
        func token(_ word: Substring) -> Token {
            let chars = Array(word)
            return Token(chars:chars, sounds:chars.map { c in
                if let reading = sounds[c] { return reading }
                let reading = Spelling(String(c)).full
                sounds[c] = reading
                return reading
            })
        }
        func add(_ groups: String..., strength: Int = 1, final: Bool = false) {
            let slots = groups.map { $0.split(separator:" ").map(token) }
            longest = max(longest, slots.reduce(0) { $0 + ($1.map { $0.chars.count }.max() ?? 0) })
            // Only try tokens with the right onset. A large group of verbs
            // should not be scanned in full for every syllable of a sentence.
            for key in [({ (word:Token) in word.sounds[0] }),({ (word:Token) in String(word.chars[0]) })] {
                for (initial,head) in Dictionary(grouping:slots[0],by:key) {
                    let rule = Pattern(slots:[head]+slots.dropFirst(),strength:strength,final:final)
                    starts[initial,default:[]].append(rule)
                }
            }
        }

        // Clock times, appointments, and ranges. Bare 酒店, 起点 and 试点
        // stay available without a time anchor.
        let hours = "一点 两点 三点 四点 五点 六点 七点 八点 九点 十点 十一点 十二点"
        let period = "凌晨 清晨 早晨 早上 上午 中午 下午 傍晚 晚上 今早 今晚 明早 明晚 昨晚"
        add(period, hours, final:true)
        add(period, hours, "多 前 后 之前 以后 左右 我 你 我们 见 有 在 到 能 可以 开始 结束 出门 回来 睡觉 起床")
        add(hours, "半 一刻 三刻", "到 之前 以后 出发 开会 回来 见")
        add("今天 明天 后天 昨天 定在 约在 改到 推迟到 提前到 大概 大约 准时", hours,
            "半 钟 多 左右 之前 以后 开始 见 开会 出发 到 结束 上课 下课 下班 上班 吃饭")
        add(hours, "半 钟 一刻 三刻 整 准时 集合 见面 开会 出发 上课 下课 下班 上班 吃饭")
        add(hours, "到 至", hours, strength:3)
        add("几点 什么时候", "开会 见面 出发 方便 有空 下班 上班 回来 到家 能到 开始 结束")
        add("有没有 还有没有 你有没有 大家有没有", "时间 空 办法 可能 问题 建议 意见 兴趣 想过 发现 看到 收到")
        add("怎么 为什么 结果 这次 居然 竟然 却", "又没有",
            "告诉 说 通知 回复 收到 想到 看见 听见 找到 发给 做完 赶上 保存 记住", strength:4)
        add("请问 问一下 我想知道 确认一下 到底 究竟", "你有没有 有没有",
            "告诉 通知 说 发给 收到 看到 做过 试过", strength:4)

        // A promise ends with 的. Before a noun the same syllables can
        // describe going back to look at someone's work (回去看你的报告).
        let visits = "看 找 接 陪 帮 等 见 送"
        add("会去", visits, "你的 您的 你们的 大家的", strength:4,final:true)
        add("一定 肯定 保证 应该 可能 以后 下次 下周 有空 到时候", "会去",
            visits + " 处理 参加 了解 确认 解决 试试", strength:3)
        add("有空 有时间 到时候 放心吧", "我 我们", "会去", visits + " 参加 处理 解决", strength:3)
        add("先 等会 等一下 一会儿 待会儿 马上 现在", "回去", "再 看 查 拿 取 问 找 收拾 处理", strength:3)
        add("回去", "再", "看 查 找 想 试 确认 讨论 问 处理", strength:4)

        // Treat an AAB or ABAB verb as one unit, including when the user
        // appends a particle after the decoder has already found the verb.
        let repeated = SpokenVerbs.reduplicated
        add(repeated, final:true)
        add(repeated, SpokenVerbs.particles, strength:5,final:true)
        add("一起 也要 还要 大家 你们 可以 先 试着 继续 都要 好好 出去",repeated,strength:3)
        add("再",repeated,strength:4,final:true)
        let tail = "才行 就好 就好了 看看 试试 也好 也行 一下 的时候 就可以 就能 就会 的话 还能"
        add("再",repeated,SpokenVerbs.particles+" "+tail,strength:5)
        add(repeated,tail,strength:3)
        add(repeated,"的",final:true)
        add(SpokenVerbs.withPerson,"我 你 他 她 我们 大家",SpokenVerbs.particles,strength:4,final:true)
        add(SpokenVerbs.repeatedActions,SpokenVerbs.particles,strength:3,final:true)
        add("再 好好 先", SpokenVerbs.repeatedActions, strength:3)
        add("好好 认真 慢慢 直接 赶紧", "说话 吃饭 睡觉 休息 说 回去 回来", "吧",final:true)
        add("再 一起 大家 继续", "加把劲 加把油 努力一下 坚持一下 坚持一会儿 练练 看一眼",strength:4)

        // Repetition vs. an action in progress. Require evidence on at least
        // one side of 在/再. A following repetition or measure is stronger.
        let later = "到时候 回头 改天 过会儿 过一会 等一会 等会 等会儿 等下 等一下 稍后 晚点 晚一点 一会儿 下次 有空 有空了 下班后 有时间了 之后 以后 然后 忙完 忙完了 看完 吃完 开完会"
        let retry = "试 看 说 想 做 改 写 读 听 问 找 发 核对 确认 检查 解释 演示 测试 验证 运行 讨论 考虑 研究 分析 练习 努力"
        let repeatVerbs = "试试 看看 想想 听听 问问 找找 说说 等等 改改 商量商量 考虑考虑"
        add(later, "再", "联系 说 试 看 想 找 来 去 回 聊 确认 考虑 决定 讨论 告诉 给 帮 见 发 处理 安排 商量 约 问 一起 继续")
        add("麻烦你 麻烦您 请你 请您 能不能 可以 能否 能 需要 要不要 还要 请", "再", retry + " 帮我 给我 发给 来 来个")
        add("我 你 他 我们 你们 大家 可以 麻烦 请", "再", repeatVerbs)
        add("再", retry, "一下 一次 一遍 一下子 一会 一会儿 几次 几遍 一点", strength:3)
        add("再", "认真 好好 仔细 详细 重新",retry,"一下 一遍 一次 几次 看看 试试",strength:4)
        add("再", "认真 好好 仔细", SpokenVerbs.repeatedActions,strength:4)
        add("正在 还在 一直在", "认真 好好 仔细",retry+" 学习 工作 看书",strength:6)
        add("在家","加班 工作 学习 办公 吃饭 睡觉 带孩子 等你 等我 还是 休息 做饭",strength:5)
        // 家再 and 加载 sound identical. Anchor to both the location and
        // the following action, including when the location is already committed.
        add("到家 回家 到公司 到学校 到办公室 回去 到了 到站 下班 忙完 开完会 看完 吃完饭",
            "再","给 跟 和 找 告诉 发 回 说 聊 讨论 处理 联系 打电话 报平安 睡觉 看 试 决定 商量 一起 过去",strength:7)
        add("到家 回家 在家","在","厨房 客厅 卧室 书房 阳台 楼下 门口 看书 看电视 做饭",strength:6)
        add("正在 还在 重新 需要 等待 开始 正在重新 无法 自动 点击 可以","加载",
            "模型 数据 数据集 文件 图片 页面 网页 资源 视频 权重 配置 参数 插件 词库",strength:7)
        add("我 你 他 她 我们 你们 现在 正 目前 还 一直",
            "在用","这个 那个 这款 哪个 什么 哪种 什么样 的 手机 电脑 键盘 输入法 模型 软件 方法",strength:5)
        add("我 你 我们 你们 大家 可以 要不要 能不能 试着 下次",
            "再用","一下 一次 一遍 一会儿 一会 几次 几天",strength:6)
        add("我 你 他 她 我们 你们","想用","这个 那个 一下 什么 哪个 这种 那种",strength:4)
        add("你 我 我们 你们 大家","有空 方便 到家 忙完 有时间","的时候","告诉我 跟我说 给我 回我 帮我 联系我",strength:5)
        add("明天 后天 下周 下个月 下班 忙完 等会儿 等一下 之后 到时候 晚点",
            "再", "联系你 联系我 联系他 联系大家 联系我们 说吧 聊吧 见吧 确认一次 告诉你 问你")
        add("先试", "一下 一次 一遍",final:true)
        add("先试", "一下 一次 一遍",SpokenVerbs.particles,final:true)
        add("再", "试一试 看一看 想一想 听一听 问一问 找一找 等一等 看看 试试看", strength:3)
        add(retry, "一遍 两遍 三遍 几遍 多遍 好几遍")
        add("再", "帮我 帮忙 帮他 给我 给你 给他", retry + " 发 看看 回复 联系 一次")
        add("我 你 他 她 我们 他们", "在", "学习 工作 读书 开会 上课 开车 吃饭 睡觉 加班 等人 聊天 写代码 打字 听课")
        add("再", "发个 发一条 发一份 给我发个 给我发一条", "消息 短信 邮件 链接 通知 文件 位置 语音 图片 截图 地址 定位")
        add("正在 还在 一直在", "看 写 做 试 找 查 等 用 忙 开会 研究 考虑 讨论 学习 练习 处理 修改 工作 路上", strength:4)
        add("在", "想 考虑 讨论 研究 处理", "这个问题 这件事 什么 办法")
        add("在", "练习", "打字 口语 英语 唱歌 弹琴 写字 说话 听力 跑步")
        add("再", "联系", "一下 吧 好吗")
        add("正在 还在 一直在", "联系", "对方 客户 老师 你 他 她 我 我们", strength:5)
        add("我们 我 你 大家", "回头再 有空再 到时候再 下次再", "见 联系 说 聊 约 吧")

        // Aspect and complements. A generic adjective or noun alone is not
        // enough to change 的, 晚, or 边.
        let finished = "刚 刚刚 刚才 已经 等 等我 等你 等他 才 还没 还没有 没有 一会儿"
        add(finished, "开完会 打完字 吃完饭 写完了 做完了 看完了 忙完了 回完消息")
        add("开完会 打完字 吃完饭 写完 做完 看完 忙完", "再 之后 以后 就 了 没有 的时候 了吗")
        add("打完字", "按 删除 直接 马上 立刻")
        add("说得 讲得 写得 解释得 表达得 做得 看得 听得 跑得 学得 过得 处理得 回答得",
            "更 再 不错 清楚 怎么样 好 对 有道理")
        add("说得 讲得 写得 解释得 做得 看得 听得 跑得 学得 处理得",
            "很 太 真 够 这么 那么 比较 特别 十分", "好 对 快 慢 清楚 详细 简单 明白 棒 不错 有道理")
        add("说得 讲得 写得 开得 解释得 表达得 做得 跑得 回答得",
            "慢 快 好 详细 清楚 具体 简单 明白 早 晚", "一点 一些 点 些")
        add("再 更", "详细 具体 清楚 简单 仔细", "解释 介绍 说明 分析 描述 看 讲 说 检查 一点 一些", strength:3)
        add("一边", retry, "一边", strength:4)
        add("一边", "笑 唱 说 哭 走 听 看 吃 跑 打字 工作 聊天 学习", final:true)
        add("再 更",Adjustment.quality,Adjustment.amount,strength:5)
        add(Adjustment.requests,"再 更",Adjustment.quality,strength:5,final:true)
        add(Adjustment.requests,"再 更",Adjustment.quality,Adjustment.amount,strength:7)
        add("在","高 低 近 远 大 小 宽 窄 明显 醒目",Adjustment.amount,"的位置 的地方 的位置上 的区域",strength:9)
        let food = "菜 汤 口味 味道 饭 汤底 饮料 咖啡"
        let taste = "咸 淡 甜 酸 辣 浓 热 凉"
        add(food,"再",taste,Adjustment.amount,strength:8)
        add(food,"能不能 可以 能否","再",taste,Adjustment.amount,strength:8)
        add("我想 想 请问 想要 能不能 可以 能", "问你 问您 问大家 问一下 请教你", "一件事 一个问题 件事 个问题 一下 这个问题 是不是 有没有 怎么 为什么")
        add("问你 问我 问他 问她 问您", "一件事 一个问题 件事 个问题 几个问题")
        add("我刚 刚 刚刚 已经 还没 没有 没", "看到 收到 发出 发了 回复 回了", "消息 你的消息 你的邮件 通知 短信 文件 链接")
        add("收到 收到了 看见 看到 看到了 等到 回复 转发 没有收到", "你的 他的 她的 你发的 他发的", "消息 邮件 文件 通知 链接")
        add("你把 我把 请把 麻烦把 帮我把 能不能把 把", "地址 位置 定位 文件 消息 链接 照片 图片 代码 资料 论文 邮件 文档 截图 结果 报告",
            "发给 发我 给我 发到 发过来 发出去 发过去 传给 传过来 分享给 转给 告诉 复制 放到")
        add("给我发 发给我 发一下 发个 发个消息 留个 回个 回一下", "地址 位置 定位 文件 消息 链接 照片 截图 邮件")
        add("有事 有问题 随时 直接 及时 尽快 方便的话 保持 取得 电话 微信", "联系 联系我 联系你 联系他 联系我们")
        add("想问 请问 问下 问一下 确认一下 我想知道", "你有没有 有没有 什么时候 怎么样 能不能 是不是 可不可以")
        add("帮我 麻烦你 请你 请您 能不能 能否", "看一下 看看 检查一下 确认一下 试一下 分析一下 解释一下 处理一下 修改一下 优化一下")

        // Keep the two roles of ba apart. A disposal construction introduces
        // an object, while an invitation or suggestion can end with 吧.
        let send = "发给 发到 发送 转给 转发 传给 复制 打开 分享 发我 发过来 发过去 发一下"
        let items = "地址 位置 定位 链接 文件 资料 截图 照片 图片 消息 论文 文档 邮件 视频 代码 报告"
        let pointers = "这个 那个 这些 那些 这份 那份 这篇 那篇 这段 那段 刚才的 之前的"
        add("帮我 麻烦你 请你 记得 先 直接 能不能 能否 可以 一会儿 待会儿 等会儿", "把", pointers+" "+items, strength:3)
        add("把", pointers, items, strength:3)
        add("把", items, "再 先 直接 也 "+send, strength:4)
        add("把它", "发到 发给 发过来 发过去 复制到 放到 存到 转发给 打开 下载 保存 删除 关掉", strength:3)
        add("再 先 直接 记得 赶紧 已经 马上 刚刚 一会儿 稍后 就", "发过来 发过去 发出去 发给我 发给你 发到群里 发邮件", strength:3)
        add("发给我 发给你 发给他 发给大家 发到群里 发过去 发过来 回消息 打电话 回电话 发个消息 说一声 看一下 试一下 确认一下 一起去 先走 先忙 再聊 再说 回头见 一起吃饭 到家了", "吧", strength:4,final:true)
        let endings = "上班 下班 加班 出发 见面 开会 吃饭 上课 睡觉 到家 休息 试试 方便 可以 合适 有空 有时间 没问题 收到 发消息 联系你 联系我"
        add(endings, "吗 吧",strength:4,final:true)
        add("在 到 去 来 回","家 公司 学校 办公室 教室 宿舍 酒店 机场 车站 路上 外面 那边 这里 那里",
            "吗 吧 呢",strength:5,final:true)
        add("说说 谈谈 听听 分享一下 给我 提点 说一下","你的 你的新 自己的 一个 一点",
            "看法 想法 建议 意见 机会 方案 理由 例子 解释","吧",strength:4,final:true)
        add("去 到 在 到了 附近的 一家 那家 这家 找个 去了 带你去",
            "酒吧 网吧 清吧",strength:5)
        add("会 喜欢 一起去 还想去 学 练习 第一次 不会 试试 去","骑马",strength:4)
        add("发我 发给我 给我发 读 说 讲 解释 重复 看 听 运行 确认", "一遍 一次", "吗 吧 呢 好吗 可以吗 行吗", strength:4)
        add("论文 文章 网页 会议 资料 文件 视频 下载 项目 仓库 代码 邀请 网盘", "的", "链接", strength:4)
        add("链接", "发我 发给 发到 发过来 发过去 发一下 打不开 已过期 失效 点开 点击 在哪里", strength:4)
        add("网络 数据库 蓝牙 设备 无线 服务器 手机 耳机", "连接 连接不上 已连接 断开连接", strength:4)
        add("我去 你去 帮我 想去 顺便 出去 下楼 准备去", "买点 买些 买个 买一份", "东西 吃的 喝的 水 菜 水果 零食 早餐 早饭 午饭 晚饭")
        add("麻烦你 请你 帮我 可以 能不能 要不要 记得", "写一个 写个 写一段 写一份 写一下", "函数 脚本 程序 例子 代码 方法 报告 说明 总结 文档 计划", strength:4)
        add("再", "解释得 说得 写得 讲得 描述得 介绍得 分析得", "更 详细 清楚 具体 简单 明白 仔细", strength:4)
        add("我的 你的 他的 她的 我们的 自己的 这位 那位 博士 硕士 研究生", "导师", strength:3)
        add("给我 给你 给他 找我 咨询我 问我 联系我", "导师", "看 问 说 回 发 商量 沟通 讨论 确认 联系 的", strength:3)

        add("我 你 他 她 我们 咱们 你们 大家 今天 那 那么 要不", "就先",
            "到 这样 走 去 看 做 说 吃 回 来 用 写 把 给 等 试 放 休息 不 聊 确认 处理 讨论")
        add("我 你 他 她 刚 才 刚才 刚刚 又 好像 不小心 可能 经常 总是",
            "输错 打错 写错 读错 看错 听错 选错 发错 点错 拼错 按错 填错", "了 过 一个 字 词 数字 拼音 名字 地址 位置 文件")
        add("这 那 几 这个 那个 一个 几个 每个 这些 那些 有些 部分",
            "实验 模型 方案 项目 任务 步骤 问题 文件 数据 函数 方法 结果 公式 系统 功能 设置 过程",
            "需要 还需要 需不需要 已经 还没 可能 可以 应该 不能 能不能 要不要 是不是 必须 不用 有没有")
        add("我 你 他 我们 你们 让他 自己 马上 一会儿 等下",
            "过去 过来 回来", "找 接 看 拿 帮 吧 等 问 陪 见 取 一趟 买 送 一下 跟 给")
        add("给你 给我 给您 给他 给对方 等你的 给个", "答复 回复 回信 消息 反馈 确切的答复 明确的答复 一个答复")
        add("是不是 到底 究竟 不知道 看看 确认一下", "哪里 哪儿", "出错 错了 有问题 出了问题 出问题 不对 不一样 需要 可以")
        add("换个 换一个 改个 定个 约个 有点 有 有没有 还有", "时间", "吗 呢 吧 可以吗")
        add("哪里 哪里有 这个问题 这种情况 这种问题 这个错误 这个方法 这件事 这个", "怎么 如何 该怎么 应该怎么", "解决 处理 理解 解释 修改 使用 修复 操作 改进")
        add("盒 包 箱 柜子 袋子 房间 教室 群 文档 文件夹 列表 词库", "里 里面", "有 还有 没有 是 还是 放着 装着 都是 可以 能 还剩")
        add("正在 目前 现在", "向", "东 南 西 北 左 右 前 后", strength:5)
        add("再", "向东 向南 向西 向北 向上 向下 向左 向右 向前 向后", "走 转 移 退 看 挪", strength:4)
        add("拼音 字母 汉字 英文 名字 单词 打字 输入 输入法 键盘", "容易 经常 经常会 总是 老是 有时会 可能会 不小心", "打错 输错 选错")
        add("经常 有时 偶尔 容易 不小心", "会打错 会输错 会选错", "字 拼音 字母 单词 词")

        // Bidirectional cues. Both ambiguous ends may be wrong in the same
        // candidate, so matching a literal neighbor in the decoder is insufficient.
        let math = "公式 方程 定理 函数 导数 梯度 矩阵 不等式 等式 表达式 损失函数"
        add(math, "是怎么 是如何 怎么 如何 的 可以 需要 要 进行 一步一步", "推导 证明 计算 求解 得到 推出来")
        add("推导 代入 计算 使用 根据 套用 验证 化简 推导一下 分析一下 解释一下 看一下", "这个 该 这些 上面的 下面的 这个数学", math)
        add("公式 方程 定理", "推导 证明 计算 成立 里面 中 是什么 怎么写")
        add("达成 形成 取得 凝聚", "一致 初步 广泛 重要 基本", "共识")
        add("模型 网络 训练 算法 损失函数 梯度", "已经 没有 还没有 不能 没法 很难 开始 还没 无法 不", "收敛")
        add("做 做个 进行 补 设计 跑 需要 加上 加一个 做一个 进行一个", "消融 对照 对比 复现 验证", "实验")
        add("结果 实验 数据 证据 足以 能否 能不能 可以 能 能够 是否 足够 无法 不能 不足以", "支撑", "论文 结论 观点 理论 论点 工作 假设 这个 这篇 我的 我们的", strength:4)
        add("矩阵 线性变换 算子 协方差矩阵", "的 所有 最大 最小", "特征值 特征向量 行列式", strength:4)
    }

    func revise(_ text: String, syllables: [String], context: Surroundings,
                initials: Set<Int>, dictionary: SpellingAid, fixed:Set<Int>) -> Choice? {
        let source = Array(text)
        guard source.count == syllables.count, source.allSatisfy(\.isHan) else { return nil }
        let before = Array(context.left.suffix(longest-1))
        let chars = before + source + context.right.prefix(longest-1)
        let active = before.count..<(before.count+source.count)
        let short = Set(initials.map { $0+active.lowerBound })
        struct Match {
            let range: Range<Int>
            let chars: [Character]
            let strength: Int
        }
        var matches = [Match]()
        for start in 0..<active.upperBound {
            let key = start < active.lowerBound ? String(chars[start]) : syllables[start-active.lowerBound]
            guard let rules = starts[key] else { continue }
            for rule in rules {
                func extend(_ slot:Int, _ offset:Int, _ phrase:[Character]) {
                    for word in rule.slots[slot] {
                        let end = offset + word.chars.count
                        if end > chars.count { continue }
                        guard word.chars.indices.allSatisfy({ i in
                            let p = offset+i
                            if !active.contains(p) { return chars[p] == word.chars[i] }
                            let typed = syllables[p-active.lowerBound]
                            return short.contains(p) ? word.sounds[i].hasPrefix(typed) : typed == word.sounds[i]
                        }) else { continue }
                        if slot+1 < rule.slots.count {
                            extend(slot+1,end,phrase+word.chars)
                        } else if end > active.lowerBound && (!rule.final || end == chars.count || !chars[end].isHan) {
                            matches.append(Match(range:start..<end,chars:phrase+word.chars,strength:rule.strength))
                        }
                    }
                }
                extend(0,start,[])
            }
        }
        // Do not guess a whole abbreviation from one initial. A single
        // unambiguous construction must explain all of the short syllables.
        if !short.isEmpty {
            let strong = matches.filter { match in
                match.range.count >= short.count+2 && short.allSatisfy(match.range.contains)
            }
            let expansions = Set(strong.map { match in
                String(short.sorted().map { match.chars[$0-match.range.lowerBound] })
            })
            guard expansions.count == 1 else { return nil }
            matches = matches.filter { short.isDisjoint(with:$0.range) } + strong
        }
        // Keep compatible overlaps (e.g. 上午十点 and 十点开会), and allow
        // several independent joins to improve one candidate together.
        var result = chars, covered = Set<Int>(), external = false
        for match in matches.sorted(by:{ ($0.strength,$0.range.count) > ($1.strength,$1.range.count) }) {
            let range = match.range.clamped(to:active)
            guard range.allSatisfy({ i in
                let locked = covered.contains(i) || fixed.contains(i-active.lowerBound)
                return !locked || result[i] == match.chars[i-match.range.lowerBound]
            }) else { continue }
            // A match starting at 在 in 现在看一下 must not split 现在.
            // Compare only the two external joins, not the matched words.
            let old = String(chars[match.range])
            let new = String(match.chars)
            if old != new && (old.first != new.first || old.last != new.last) &&
                dictionary.breaksPhrase(old,replacingWith:new,
                    left:String(chars[..<match.range.lowerBound].suffix(2)),
                    right:String(chars[match.range.upperBound...].prefix(2)),threshold:285) { continue }
            if range != match.range && (old != new || range == active) { external = true }
            for i in range { result[i] = match.chars[i-match.range.lowerBound] }
            covered.formUnion(range)
        }
        let word = String(result[active])
        guard short.isSubset(of:covered), text != word || !short.isEmpty || external else { return nil }
        return Choice(text:word,origin:.context,score:external ? 166:135)
    }
}
