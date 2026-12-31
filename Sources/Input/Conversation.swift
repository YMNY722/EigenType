import Foundation

/// A request for a degree of change. The same slots disambiguate full
/// pinyin and mixed initials without enumerating complete sentences.
enum Adjustment {
    static let requests = "能不能 可以 能否 可不可以 能 能够 要不要 把它 调得 做得 显得 看起来 变得"
    static let quality = "明显 清晰 清楚 详细 具体 简单 仔细 简洁 明确 准确 明白 清爽 直观 突出 醒目 鲜明 鲜艳 自然 柔和 透明 通透 细腻 圆润 平滑 顺滑 丝滑 流畅 连贯 稳定 舒服 美观 好看 好用 生动 真实 精致 活泼 紧凑 轻快 灵活 轻 亮 暗 深 浅 薄 厚 淡 浓 强 弱 大 小 高 低 宽 窄 快 慢 好 早 晚 多 少 近 远 短"
    static let amount = "一点 一些 点 些 一点点 一点儿"
}

/// Reduplicate the verb in a verb-object construction. Applying this to
/// arbitrary repeated sounds would turn 在家加班 or an ordinary name into
/// a different word. The same inventory serves full and abbreviated input.
enum SpokenVerbs {
    static let reduplicated: String = {
        let actions = """
        努力 帮忙 加油 加劲 使劲 散步 跑步 聊天 见面 说话 谈心 唱歌 跳舞 洗澡 睡觉
        吃饭 喝茶 喝水 喝酒 喝咖啡 买菜 做饭 做菜 做题 听歌 听课 听音乐 弹琴 练琴
        打球 踢球 打字 写字 看书 读书 看电影 看电视 刷剧 玩游戏 上网 逛街 兜风 吹风
        动手 动脑 动脑子 搭手 练手 伸手 摆手 招手 挥手 摇头 点头 鼓掌 敲门 抬头
        刷牙 洗脸 洗手 充电 减压 解压 放风 请假 透气 发呆 拍照 晒太阳 养花 浇花
        想办法 提意见 出主意 理思路 理头绪 整资料 写代码 改代码 查资料 翻记录 看效果
        """
        let doubled = "努力 考虑 研究 讨论 商量 练习 检查 确认 了解 学习 休息 放松 分析 交流 沟通 体验 比较 尝试 参考 解释 解决"
        let separated = actions.split(whereSeparator:\.isWhitespace).map { String($0.prefix(1)) + $0 }
        let repeated = doubled.split(separator:" ").map { String($0) + $0 }
        return (separated + repeated).joined(separator:" ")
    }()
    static let particles = "啊 吧 呀 呢 吗 啦 哦 哈 了 呗"
    static let simple = "看 试 等 想 说 听 写 问 练 走 聊 改 找 查 帮 猜 比 谈 玩 坐 算 读 学 挑 尝 选 歇 放 停 缓 理"
    static let repeatedActions = simple.split(separator:" ").flatMap { verb in
        [String(verb)+verb,String(verb)+"一"+verb]
    }.joined(separator:" ")
    static let withPerson = "帮帮 夸夸 陪陪 等等 问问 找找 看看 教教 理理 救救 劝劝 哄哄 听听 想想 催催 叫叫"
}

/// Read conversational shorthand directly from the keys. Rime can merge
/// adjacent initials into a syllable (e.g. h + e in 一会儿). A path must
/// consume every key, with either a syllable or its actual initial per Hanzi.
final class Conversation {
    private struct Word {
        let text: String
        let sounds: [[UInt8]]
        let order: Int
    }
    private struct Slot {
        let group: Int
        let optional: Bool
    }
    private struct Rule {
        let slots: [Slot]
        let weight: Int
        let anchored: Bool
        let technical: Bool
        let needsFullSyllable: Bool
        let minimum: Int
    }
    private var groups = [[UInt8:[Word]]]()
    private var starts = [UInt8:[Rule]]()
    private var follows = [String:[Rule]]()
    private var preamble = 0

    init() {
        var ids = [String:Int]()
        var sounds = [String:[[UInt8]]]()
        var lengths = [Int]()
        var technical = false
        func group(_ key:String) -> Int {
            if let id = ids[key] { return id }
            var words = [UInt8:[Word]]()
            for (index,part) in key.split(separator:" ").enumerated() {
                let text = String(part)
                let parts = sounds[text] ?? Spelling.latin(text).split(separator:" ").map { Array($0.utf8) }
                guard parts.count == text.count, let first = parts.first?.first else { continue }
                sounds[text] = parts
                words[first,default:[]].append(Word(text:text,sounds:parts,order:index))
            }
            let id = groups.count
            groups.append(words)
            lengths.append(words.values.flatMap { $0 }.map { $0.sounds.count }.min() ?? 0)
            ids[key] = id
            return id
        }
        // Optional slots may be skipped. No products of phrases are stored.
        func add(_ fields:String..., weight:Int = 0, needsFullSyllable:Bool = false) {
            let slots = fields.map { field -> Slot in
                let optional = field.hasPrefix("?")
                return Slot(group:group(optional ? String(field.dropFirst()) : field),optional:optional)
            }
            func makeRule(from start:Int) -> Rule {
                let tail = slots[start...]
                let minimum = tail.reduce(0) { $0 + ($1.optional ? 0 : lengths[$1.group]) }
                return Rule(slots:Array(tail),weight:weight+(start > 0 ? 9:0),
                            anchored:start > 0,technical:technical,needsFullSyllable:needsFullSyllable && start == 0,
                            minimum:minimum)
            }
            let rule = makeRule(from:0)
            var letters = Set<UInt8>()
            for slot in slots {
                letters.formUnion(groups[slot.group].keys)
                if !slot.optional { break }
            }
            for key in letters { starts[key,default:[]].append(rule) }
            // A word just before the caret can occupy a slot without
            // being typed again. Index only the remaining part of the rule.
            for i in slots.indices.dropLast() {
                let tail = makeRule(from:i+1)
                for words in groups[slots[i].group].values {
                    for word in words where word.text.count >= 2 || ["先","再","请","把"].contains(word.text) {
                        follows[word.text,default:[]].append(tail)
                    }
                }
            }
        }

        let person = "?你 我 我们 你们 大家 咱们 他 她 他们 她们"
        let time = "?现在 今天 明天 后天 昨天 刚才 最近 这两天 一会儿 一会 等会儿 等会 待会儿 晚点"
        let period = "?下午 晚上 上午 早上 中午 今晚 明早 明晚"
        let later = "等一下 等会 等会儿 一会儿 一会 待会 待会儿 过一会 过一会儿 回头 晚点 晚一点 到时候 明天 下次 有空 忙完 忙完了 等下 下班 下班了 到家 到家了 开完会 忙完之后 吃完饭"
        let request = "?能不能 可以 能 可不可以 能否 能够 要不要 能不能再"
        let polite = "?麻烦 麻烦你 麻烦您 请 请你 请您 方便的话 有空 有空的话 有时间的话"
        let help = "?帮我 帮忙 帮我们 给我 替我 给你"
        let again = "?再 先 也 再去 现在 马上 赶紧 记得 顺便 回去 过去 过来"
        let verbs = "看 试 发 确认 查 说 问 想 解释 改 检查 分析 回复 处理 核对 修改 优化 解决 介绍 讲 读 听 研究 了解 联系 讨论 安排 比较 验证 确定 整理 翻译 改进 调整 总结 对比 弄 找 打扰"
        let doubled = "看看 试试 问问 想想 听听 说说 找找 试试看 看一看 想一想 试一试 查一下 处理好"
        let object = "这个 那个 这个问题 这个文件 这个链接 这个结果 这个方法 这个方案 这个代码 这段话 这段代码 这篇论文 这个实验 这件事 问题 实验结果 模型输出 训练结果 会议记录 方案 文章 文件 链接 代码 图片 照片 消息 地址 时间 结果 有没有问题 怎么回事 哪里有问题 是不是 对不对 行不行"
        let end = "?吗 吧 啊 呢 好吗 可以吗 行吗 好不好 行不行"
        let action = "开会 吃饭 上班 下班 上课 下课 出发 回家 到家 睡觉 起床 见面 回来 过去 过来 到 开始 结束 出门 洗澡 吃个饭 忙 休息 工作 学习 打电话"
        let contact = "说 联系你 联系我 找你 找我 给你发 发给你 发给我 给你打电话 给我打电话 给你回电话 给我回电话 回复你 回复我 告诉你 告诉我 跟你说 跟我说 讨论 来 聊 看 确认 处理 试 联系 给我回消息 给你回消息 打给你 打给我 给你答复 给你电话 给我电话"
        let message = "消息 电话 语音 邮件 地址 位置 定位 链接 截图 图片 照片 文件 通知 短信 文档"
        let send = "发给我 发给你 发给他 发给她 发过来 发过去 发我 发到群里 传给我 转给我 分享给我 给我发 给你发 回复我 回我"
        let ready = "有空 有时间 方便 在家 在吗 忙不忙 有事 有点事 有点忙 有安排 没时间 没空 可以 不方便"
        let state = "在路上 在开会 在家 在忙 在上班 在吃饭 在公司 在学校 在外面 在上课 在工作 在等你 在等我 在写代码 在说什么 在看什么 在干嘛 在干什么 在做什么 在哪 在哪里 在哪儿 在想什么"
        let done = "到 到家 回来 出发 下班 看到 听到 收到 发过去 发给你 发给我 吃饭 知道 明白 忙完 说完 看完 做完 写完"
        let when = "什么时候 几点 大概几点 哪天 多久 多长时间"

        // Requests can contain several independently abbreviated constituents.
        add(person,request,again,help,verbs,"一下 下 一眼 一下子","?"+object,end,weight:5)
        add(polite,request,again,help,verbs,"一下 下 一眼","?"+object,end,weight:5)
        add(person,request,again,help,"开","一下","门 灯 窗 摄像头 麦克风 声音 空调",end,weight:2)
        add(person,request,again,help,"开","一下",end,weight:-6)
        add(person,request,"?再 一起 好好 先 出去 去 也要 得 还得 要不 也 也得 还是 还是要 继续",
            SpokenVerbs.reduplicated,"?"+SpokenVerbs.particles+" 才行 好吗 试试",weight:8)
        add(person,request,"?先 再 也 过来 赶快",SpokenVerbs.withPerson,"我 你 他 她 我们 大家",end,weight:6)
        add(person,request,"?请 先 再 好好",SpokenVerbs.repeatedActions,"?"+SpokenVerbs.particles,weight:3)
        add(person,request,help,"再 先 也 顺便",verbs,"一下 一次 一遍 一眼 下","?"+object,end,weight:5)
        add(polite,help,"再 先 顺便",verbs,"一下 一次 一遍 一眼 下","?"+object,end,weight:4)
        add(person,request,help,"再 先 顺便",doubled,"?"+object,end,weight:4)
        add(person,request,again,help,doubled,"?"+object,end,weight:4)
        add(polite,request,again,help,doubled,"?"+object,end,weight:4)
        add(person,request,again,help,"说 发 读 听 讲 看 写 解释 演示 确认 试","一遍 一次 几遍 一遍吗 一遍吧",weight:6)
        add(person,request,again,help,"试 看 想 问","一下","看看 试试 再说 行不行 能不能 有用吗")
        add(person,"?想 想要 先 再","问 问你 问一下 请教 请教你 确认 帮你看","一下 一个问题 一件事 这个问题 是不是 有没有",end,weight:7)
        add(person,"?稍微 先 再","等 等我 等你 等他 稍等 等等我","一下 一会 一会儿 一下子 一分钟 两分钟 几分钟",end,weight:6)
        add(person,later,"?再 就 先 马上",contact,"?一下 一次 一遍 了 吧")
        add(person,"?先 现在 马上 一会儿 等会儿 今天 明天","?去 要去 就去 一起去 还要去 正在",action,"?了 吗 啊 吧 了吗 没有 了没")
        add(person,time,"?还 也 已经 刚刚 还没",state,"?了 吗 呢 啊 吧",weight:4)
        add(person,"已经 刚 刚刚 终于","?就 已经",done,"?了 啦 吗 了吗 了没 没有",weight:3)
        add(person,"马上 快 就要 快要","?就","到 到家 到了 回来 过去 来 过来 下班 出发 走 到公司","?了 啦 吗 了吗",weight:7)
        add(person,"?还 也 刚才 一直","没 没有 还没 还没有","收到 看到 看懂 听清楚 听见 看见 想好 找到 来得及 确认 明白 搞懂 弄清楚 看清楚 回复","?你的消息 你的邮件 消息 文件 链接 你说的 你的意思")
        add("我这边 你那边 我这里 你那里","?还 也","没有 没 已经 刚刚","收到 看到 发现 找到 确认","?了 吗 消息 文件")
        let doneTime = "到 到家 到了 到家了 回来 下班 下班了 忙完 吃完饭 开完会 看到 收到"
        add(person,doneTime,"以后 之后 了","?我们 咱们 再","一起 一起去 一块 一块去",action,end)
        add("?等 等我 等你 我 你",doneTime,"?以后 之后 的时候 就 再","跟我 和我 跟你 和你","说 说一声 说一下 说一声啊 联系一下",end)
        add("?等 等我 等你 我 你",doneTime,"?以后 之后 的时候 就 再","给我 给你","打电话 打个电话 发消息 发个消息 回个电话 回消息 发个定位",end)

        // Scheduling and short replies.
        add("?请问 想问一下 我想问一下 那 要不",person,time,period,when,"?"+action+" "+ready,end,weight:5)
        add(person,time,"下午 晚上 上午 早上 中午 今晚 明早 明晚",action,end,weight:3)
        add(person,time,"在 正在 还在","练习 学习 研究 讨论 测试 修改 检查 阅读 准备","打字 口语 英语 钢琴 代码 数据 模型 论文 文件 这个问题",end,weight:7)
        add(person,request,"?给我 给你 再","来点 提点 给点 说说 提个 给个","建议 意见 想法 例子 反馈 思路",end,weight:4)
        add("?请问 那 要不",person,time,period,ready,"?说话 接电话 聊天 一起吃饭 见面 过来 一起去 开会",end,weight:2)
        add(person,time,period,"要不要 想不想 能不能 可以 不如 一起","?一起 一起去 去 出去","去 吃饭 吃个饭 出去 试试 看看 见面 过去 出去玩 过来 看电影 讨论一下",end)
        add(person,time,period,"一起 一起去 先去 就去 去",action,end)
        add("?我们 咱们 大家 你们","今天 明天 后天 下周 下次 回头 一会 一会儿",period,"见 见面 联系 再见 再聊 再说 再联系",end,weight:6)
        add(person,time,"到了 到哪 到哪里 到哪儿 到家 吃饭 下班 忙完 开完会 起床 睡觉","了 了吗 了没 没有 了吧 了啊",weight:4)
        add(person,"?也 还 真 都","不知道 知道 明白 觉得 认为 感觉 想知道","?了 啊 吗 怎么办 怎么回事 怎么样 可以 不行 还可以 还不错 没问题 是这样 是什么意思 什么意思 不是这样 应该可以",end,weight:5)
        add(person,"?是 到底","怎么","想的 做的 知道的 知道 解决 处理 理解 操作 使用 办 到的 做到的",end)
        add("?你 我 这个 这样 这里 那个 现在 还有 你那边 我这边","?还 会 也","有 有没有 没有 没 还有 会有","?什么 其他 别的","问题 时间 办法 建议 意见 影响 安排",end)
        add("好的 好 收到 收到了 明白了 知道了 行 好的好的 嗯嗯 没问题 谢谢 辛苦 麻烦","谢谢 谢谢你 谢谢您 辛苦了 你了 您了 好的 没问题 明白了 收到了")
        add(person,request,"?再 先 马上",send,"?一下 一遍 一次 了 吧 吗 了吗 好吗 看看 看一下",weight:4)
        add(polite,request,"?先 再",send,"?一下 一遍 一次 了 吧 吗 了吗 好吗",weight:4)
        add(person,request,"?想 再 先 马上","给你 给我 给他 给她 帮我","发个 发一条 发一个 发一份 回个 回一条 打个 打一个 留个",message,end)
        add(person,request,"?帮我 先 再 记得","把","?这个 那个 刚才的 我的 你的 之前的",message+" 代码 资料 论文 报告 这个 那个 它","?再 先 直接",send,"?一下 一次 一遍","?了 吗 吧 啊 好吗 可以吗")

        // Lead-ins are shared across requests, questions and replies. The
        // inner clause still has to account for every remaining initial.
        preamble = group("那 要不 不过 如果 不知道 所以 然后 那就 我想 我想知道 我想问 我想问一下 我觉得 我感觉 我希望 我发现 我看 我知道 我不知道 我也不知道 我这边 你那边 请问一下 等我 等你 刚才 刚刚 不好意思 不好意思我 其实 麻烦你 方便的话 有空的时候 等一下 稍等一下 说实话 没关系 没事 你先忙 你忙你的 快到了 这件事 这个问题 接下来")
        let subject = "这个 那个 这里 这件事 这句话 这段话 这个问题 这个方法 这个方案 这个项目 这个结果 这个实验 这个模型 这个公式 这个东西 这个功能 这个输入法 这样 这样做 这部分 这个地方 这种情况 这个文件"
        let attitude = "?觉得 认为 感觉 发现 说 说得 做得 看起来 听起来 好像 可能 应该 真的"
        let quality = "好 方便 清楚 不错 好用 难用 对 明白 理解 可行 可以 合适 合理 正确 麻烦 简单 复杂 重要 有用 需要 有帮助 有道理 有问题 有点问题 还可以 没问题 不太好 不太对 不太好用 差一点"
        add("?"+subject,"?应该 该 是 可以 需要 要 到底 还要","怎么 怎么样 如何 该怎么 应该怎么","做 解决 理解 解释 看 往下做 用 使用 改 修改 实现 操作 处理 说 读 写 弄 计算 分析 推导 推导出来的 优化 改进 回答",end)
        add(subject,"?到底 还 可能 是不是 会不会 会 有没有 是 怎么","?有 没有 有什么 有哪些 还有什么 还有 没什么","问题 区别 好处 影响 意思 情况 办法 用处 原因 关系 解决方案",end)
        add(subject,attitude,"?真的 比较 还 不太 太 很 挺 非常 有点 有点不太 是不是 能不能",quality,"?吗 呢 的 了 吧")
        add(person,attitude,"?真的 还 也 可能 很 挺 有点 有点不太 不太 太 完全",quality,"?吗 的 了 吧")
        add(person,time,"?是不是 有没有 还有 还 其实 也 都 一直","有点 有点儿 太 很 比较 特别 不太","累 忙 晚 早 冷 热 饿 困 难受 难 明白 清楚 理解 问题 时间","?了 吗 吧 的")
        add(person,"?可能 应该 还 也 得 大概 需要","要 得 晚点 要再","晚一点 早一点 等一下 等一会 晚点到 晚点回来 晚一点到 早点走","?到 走 来 了")
        add(person,time,period,"?还","有没有 还有没有 有 没有 还有","?更好的 其他的 别的 什么 更多","时间 办法 问题 空 建议 想法 需要 机会 地方","?一起去 一起吃饭 一起去吃饭 见面 聊一聊 聊聊 过来 吗 呢",weight:7)
        add(person,request,"?帮我 再 先","说得 做得 写得 讲得 解释得 描述得 回答得 分析得 想得","?再 更 太 很 比较 特别","慢 快 详细 仔细 清楚 具体 明白 简单 好 不错 对 有道理","?一点 一下 一些 点 吗 吧 了")
        add(person,request,"?再 更","详细 具体 仔细 清楚 简单 认真",verbs,"?一下 一遍 一点 一次",end)
        add(person,"能不能 可以 可不可以 能否 请你 帮我","?再 更","详细 具体 仔细 简单",
            "解释 讲 说 分析 说明 介绍","一下 一遍 一点 一次",end,weight:12)
        add(person,"?正在 在 还在 已经 刚 刚刚 还没 没有 还没有 又","?想 看 考虑 处理 解决 检查 分析 讨论 确认 修改 研究 优化 发现 遇到 碰到 提交了","这个问题 这件事 这个方法 这个方案 这个结果 这个项目 这个模型 这些问题 问题 代码 文件 论文 申请 报告 作业","?了 吗 怎么办")
        add(person,"?刚 刚刚 还没 没有 已经 才 还没有","打完字 写完 看完 吃完饭 忙完 开完会 做完 睡醒 回来 到家 下班 收到 看到","?了 了吗 了没 吗 没有 再说 再联系")
        let arrival = "就到 就来 就去 就回来 就出发 就过去 就回去 就给你发 就发给你 就可以了"
        add(person,"?现在",arrival,"?了 啊 吧")
        add(person,"一会儿 一会 等一下 马上 快 待会儿",arrival,"?了 啊 吧",weight:12)
        add(person,"?想 打算 先 现在 准备 可以","找个 约个 换个 约一个 换一个 找一个","时间 地方","?再聊 聊聊 见面 讨论一下 吃饭 一起吃饭",end)
        add(person,"?想 请你 想请你 可以 可以麻烦你 想让你","帮 帮我 帮忙","一个忙 个忙 看一眼 问一下 确认一下 处理一下 看一下","?吗 行吗 可以吗")
        add(person,"?想 希望 需要 打算","?再 先 重新 直接","试试 试一下 看看 了解一下 找一下 优化 修改 改进 训练 研究 解决 处理 看一下 分析一下 讨论一下 问一下",object+" 这个模型 这个公式 这个实验 这个功能 模型 数据 实验结果 训练结果",end)
        add(person,request,"?给我 给你 帮我","举个 举一个 举几个 写个 写一个 给个 给一个 换个 换一个","?简单的 具体的 详细的","例子 方案 办法 建议 说法 总结 解释 脚本 函数 方法",end)
        add(person,"?会 是不是 要不要 有","什么 其他 任何","问题 事情 困难 事","?都可以 就 可以 随时 直接 再","找我 联系我 跟我说 告诉我 沟通 联系",end)
        add("?如果 有 如果有 要是有 有任何","问题 事情 困难 事","?都可以 可以 就","?随时 及时 直接 马上","联系 联系我 找我 给我打电话 跟我说 告诉我",end)
        add(person,"?先 就 暂时 还是","这样 那样 这么 那么","?定了 说定了 决定了 做 试试 试一下 吧 吧先 可以吗 就好")
        add(person,"?也 还 其实","没关系 没问题 没事 不好意思 知道了 对不起 不要紧 辛苦了 谢谢你 太好了","的 啊 呀 吧 啦 了 谢谢 辛苦了")
        add(person,"?想 要 不想 可以","发个 发一个 发一张 发一条 发一份 转个",message,"?给我 给你 过来 过去 吧 吗")
        add(person,request,"?再 先 记得 马上",contact,"?一下 一遍 一次 吧 了 吗")
        add(person,"?想 也 还","知道 不知道 明白 想知道 清楚","为什么 怎么回事 什么意思 怎么办 怎么做 该怎么办 你说的 你的意思",end,weight:6)
        add(person,time,"?还有 没有 有没有","可能 办法 机会 问题 原因 道理",end,weight:5)
        add("?你 我 这 那 这个 那个 这到底 到底","是 究竟是 到底是","怎么回事 什么意思 什么情况 什么原因 什么问题",end)
        add(person,"?还 先","在等你 在等我 在吗 在干嘛 在做什么 在说什么 在想什么",end,weight:6)
        add(person,"?现在 正在 还在","?再 先","想一想 看一看 试一试 练习 联系 看一下 试一下 说一下 说一声","?一下 一遍 打字 钢琴 口语 英语 他 她 你 吧 吗",weight:5)
        // Require a request, left context or a full syllable for this larger group.
        // Bare initials such as zmxyd also have other common expansions.
        add(person,Adjustment.requests,"再 更",Adjustment.quality,Adjustment.amount,end,weight:8)
        add("再 更",Adjustment.quality,Adjustment.amount,end,weight:6,needsFullSyllable:true)
        add(person,request,"?再 更","详细 具体 简单 仔细 清楚 快 慢","一点 一些 点",end,weight:5)
        add("?请问 请问一下 想问一下","现在 今天 你那边","几点 几点了 什么时间 什么情况 有时间吗 有空吗",weight:6)
        let slots = "一点 两点 三点 四点 五点 六点 七点 八点 九点 十点 十一点 十二点"
        add(person,time,period,slots,"?半 钟 左右 准时 之前 以后 多","?开会 吃饭 上班 下班 上课 下课 出发 见面 回来 开始 结束 见 一起出发 开个会",end)
        add(person,"?定在 约在 大概 定到 改到",period,slots,"到 至",slots)
        add(person,time,"上午 早上", "十点 十一点 八点 九点 七点 六点","?半 钟 左右 之前 以后","?"+action+" 见 开个会",end,weight:4)
        add(person,"?下周一 下周二 下周三 下周四 下周五 周末 周一 周二 周三 周四 周五 周六 周日",period,action,end)

        // Time and recipient can occur on either side of a short clause.
        let location = "这里 那里 这儿 那儿 酒店 公司 楼下 门口 学校 办公室 车站 机场 地铁站 家里"
        let callback = "打电话 打个电话 回电话 回个电话 发消息 发个消息 回消息 发邮件 发个定位 报个平安"
        let finish = "看完 听完 做完 写完 忙完 开完会 到家 下班 收到 到了 有空"
        add(time,period,slots,"?半 钟 左右","我们 咱们 大家 你们","?一起 准时 再",action+" 开个会 碰个面",end,weight:7)
        add(person,"约在 定在 约到 改到",time,period,slots,"?半 钟 左右","?见面 碰面 见 开会",end,weight:9)
        add(person,time,"在 到 去",location,"等你 等我 等一下 见面 开会 取快递 见",end,weight:7)
        add(person,time,period,"回来 回去 回家 过来 过去 出去 一起 来 去","吃饭 吃晚饭 吃个饭 吃午饭 上课 开会 取快递 找我 找你 找他",end,weight:6)
        add(later,"我 我们 你 你们","回来 回去 过来 过去 来 去","找你 找我 接你 接我 上班 开会 吃饭 拿东西",end,weight:6)
        add(person,"?已经 还没 刚","吃过 吃完 吃","早饭 午饭 晚饭 早餐 午餐 晚餐 饭","了 了吗 没 没有 了没 吗",weight:6)
        add(person,"订了 订好 约了 买了 订 预订了",time,period,"的","酒店 车票 机票 火车票 电影票 房间",end,weight:6)
        add(time,period,slots,"?半 钟 左右","到 到了 能到 到达 回",location,end,weight:7)
        add(person,time,"说话 接电话 聊天 打电话 见面 过来 开会","方便吗 方便不方便 方不方便 可以吗 行吗",weight:7)
        add("?等 等我 等你 你 我",finish,"?以后 之后 了 的时候","?再 记得 就 马上 先",
            "给我 给你 给他 给她",callback,end,weight:7)
        add(person,finish,"?以后 之后 了","?再 记得 就","告诉我 告诉你 跟我说 跟你说 通知我 提醒我","一声 一下",end,weight:8)
        add(person,time,"?想 再 先 记得","给我 给你 给他 给她",callback,end,weight:6)
        add(person,"等下 等一下 一会儿 晚点 记得","再 先","试 发 看 读 说 做 确认 考虑 检查","一次 一遍 一下",end,weight:8)
        add("我这边 你那边 我这里 你那里","?现在 刚才 今天","网络 信号 网速 声音 画面",
            "不太好 有点卡 不好 很差 不稳定 断了 听不清楚",end,weight:8)
        add(person,"?已经 刚才 刚刚 才","把",message+" 这个文件 资料 报告 作业",send,"?了 了吗 没有 吧",weight:5)
        let received = "收到 看到 看见 打开 下载 确认 看完 听到"
        let author = "你 我 他 她 你们 他们"
        add(person,"?还没 没有 还没有 已经 刚刚 刚 才",received,"?了",author,
            "?刚 刚才 今天 昨天 刚刚 之前","?发 发来 发过来 发给我 发给你 说 写 转发",
            "的",message+" 回复 报告 资料 内容","?了 了吗 吗 没有",weight:7)
        add(person,"?先 再",verbs,"一下 一遍","再 就 然后",send,"?吧 好吗 可以吗",weight:7)
        add(person,"?先",finish,"?之后 以后 了","再 就",contact+" 发给你 发给我",end,weight:8)
        add(person,"?先 再 帮我 记得","发个 发一条 发一个 发一份 打个 打一个 留个",message,end,weight:5)
        add(person,"?现在 先","有个 有一个 有几个","问题 想法 事情 建议 消息 事",
            "想问你 想问一下 想跟你说 想告诉你 想跟你讨论一下 要问你 要告诉你",end,weight:6)
        add(person,"?真的 还 真 确实 可能 现在","不太 不是很 还不太 不怎么 有点",
            "理解 了解 清楚 明白 方便 舒服 确定 好 对 习惯",end,weight:5)
        add(person,"?稍后 现在 还是","先","忙 走 进去 出去 回家 回去 回来 吃饭 休息 睡觉 去忙","?了 吧 啊 一下 一会儿",weight:4)
        add("?谢谢 辛苦 麻烦","你 您 大家 你们","?再 帮我","跑一趟 跑一趟了 看一下 处理一下 费心了 帮忙了",end)
        add(person,"?已经 刚才 不小心 又","打错字 选错字 按错键 发错消息 输错密码 忘记密码 删错文件","?了",
            "怎么办 怎么改 怎么恢复 怎么撤回 怎么解决",weight:7)
        add(person,"?先 再 直接","把","?这个 那个 这两个 这些","问题 文件 事情 任务 工作",
            "解决掉 解决好 处理好 处理完 做完 完成 发给我 发给你",end,weight:6)
        let item = "耳机 耳机盒 手机 钥匙 充电器 数据线 电脑 快递 钱包 充电宝"
        add("?我的 你的 他的 她的 这个 那个",item,"找不到了 在哪里 在哪 放在哪里了 在哪儿 忘带了 没电了 不见了",weight:6)
        add(person,"记得 别忘了 不要忘了","带 带上 拿上 拿好","?我的 你的",item,end)
        add(person,"?先 还是 就","这样 这么 那么","吧 定了 决定了 说定了",weight:6)
        add("?接下来 然后 现在",person,"应该 可以 需要 该 要","怎么做 怎么办 怎么处理 怎么解决",end,weight:6)

        let document = "这段话 这句话 这段文字 这篇文章 这篇论文 这个文档 这段代码 这封邮件 这个问题 这个文件"
        let language = "中文 英文 汉语 英语 日语 法语 德语"
        add(polite,help,"把 将",document,"翻译成 翻成 改成 换成",language,end,weight:9)
        add(polite,help,"把 将",document,"修改 改 润色 整理 改写 总结 精简 解释 优化","一下 一遍",end,weight:7)
        add(polite,"用",language,"回答 解释 总结 分析 描述 介绍 说明","?一下","我的问题 这个问题 "+document,end,weight:8)
        add("这个问题 这个方法 这个方案 这个实验 这个结果 这篇论文","?到底 现在 还",
            "可不可行 有没有问题 怎么样 做得怎么样 能说明什么 有什么问题 还能改进吗",weight:6)
        add("还有什么 有没有什么 有没有 还有没有","?可以 能 需要 值得 有待",
            "改进 优化 调整 修改 补充 注意","的地方 的问题 的内容",end,weight:6)
        add(person,"?先 来 再",verbs,"一下 一遍",subject,end,weight:4)
        add("这个 那个 这款","输入法 键盘 软件 系统","能不能 能否 可以 会不会 支不支持",
            "?自动 直接","纠错 学习 记住 输入中文 切换 识别 联想",end,weight:8)

        // Respect the professional vocabulary switch, including anchored tails.
        technical = true
        let model = "模型 这个模型 大模型 语言模型 大语言模型 神经网络 卷积神经网络"
        let metric = "准确率 精度 性能 效果 泛化能力 推理能力 推理速度 训练速度 稳定性 鲁棒性"
        let measure = "结果 实验结果 输出 表现 效果 结论 意义 原理"
        let method = "梯度下降 随机梯度下降 反向传播 强化学习 监督学习 深度学习"
        add("这个实验 实验 这个方法 这个模型 这个算法 这个方案 这个项目","的",measure,
            "怎么样 如何 是什么 好不好 能说明什么 怎么解释 有没有问题",weight:9)
        add(person,"?想 想要 打算 需要 准备 来","做 做个 做一个 跑 跑个 跑一个 补一个 进行",
            "消融实验 对照实验 对比实验 实验 测试 分析 验证",end,weight:8)
        add(person,"?想 打算 需要 准备 来","用 使用 通过",method,"?来 进行",
            "训练模型 优化模型 优化参数 更新参数 求解 微调模型",end,weight:9)
        add("?为什么 怎么",model+" "+method+" 损失函数 训练","?为什么 怎么","没有 不 还没 一直不 无法",
            "收敛 下降 稳定 提升 生效",end,weight:8)
        add("怎么 如何 怎样 有没有办法","提高 提升 改善 优化",model,"?的",metric,weight:8)
        add(model+" 模型训练 "+method,"的",metric+" "+measure+" 训练过程 训练方法 训练数据 损失函数 学习率 参数 结构 输出结果",weight:7)
        add(person,"想 需要 希望 可以 打算","?重新 继续 开始","训练 微调 测试 部署 优化",model,end,weight:6)
        add(person,"?想 希望 准备","看看 查看 分析 解释 对比 检查","?一下",model,"的",measure+" "+metric,end,weight:7)
        add(person,"?想 需要 打算","把 将",model,"部署到 部署在 放到 下载到","本地 服务器 服务器上 电脑上",end)
        add(polite,help,"把 将","这两个 两个 这几个 这两组","矩阵 向量 数 相量","相乘 相加 相减 做内积 做外积",end,weight:8)
        add("矩阵 这个矩阵 方阵 协方差矩阵","的","特征值 特征向量 行列式 秩 逆矩阵 转置",weight:8)
        add("训练 推理 运行 部署 测试 调试 安装 更新","的时候 时 过程中","出现了 遇到了 出现 有",
            "?一个 几个 一些","问题 错误 异常",end,weight:6)
        add("?这个 那个 这篇","论文 实验 方法 模型","的","实验部分 方法部分 结果 分析 结论 细节",
            "需要 还需要 还可以 应该","补充 修改 完善 改进 解释 验证",end)
        add("这个问题 这个任务 这个错误","?可以 能不能 能 需要","通过 靠",
            "训练 微调 优化 调参 修改代码 重新训练","解决 改善 完成 修复",end)
    }

    struct Reading {
        let text: String
        let parts: [String]
        let score: Int
        let complete: Bool
        let anchored: Bool
    }
    private struct Step {
        let word: Word
        let parts: [String]
        let end: Int
    }

    func readings(_ code:String, parts:[String], initials:Set<Int>, source:String, fixed:Set<Int>, left:String, professional:Bool) -> [Reading] {
        let bytes = Array(code.utf8)
        guard (2...64).contains(bytes.count) else { return [] }
        let chars = Array(source)
        let aligned = parts.count == chars.count && parts.joined() == code && chars.allSatisfy(\.isHan)
        var offsets = [0]
        for part in parts { offsets.append(offsets.last! + part.utf8.count) }
        // Reuse word matches shared by multiple constructions. Each token
        // permits full pinyin, one-letter initials and zh/ch/sh in any order.
        var cache = [Int:[Step]]()
        func steps(_ id:Int,_ pos:Int) -> [Step] {
            let key = id*(bytes.count+1)+pos
            if let list = cache[key] { return list }
            var list = [Step]()
            for word in groups[id][bytes[pos]] ?? [] {
                func match(_ i:Int, _ at:Int, _ typed:[String]) {
                    if i == word.sounds.count {
                        list.append(Step(word:word,parts:typed,end:at))
                        return
                    }
                    let sound = word.sounds[i]
                    guard at < bytes.count, sound.first == bytes[at] else { return }
                    var n = 1
                    while n < sound.count && at+n < bytes.count && bytes[at+n] == sound[n] { n += 1 }
                    for length in 1...n where length == 1 || length == sound.count ||
                        (length == 2 && sound[1] == 104 && [99,115,122].contains(sound[0])) {
                        let segment = String(decoding:sound.prefix(length),as:UTF8.self)
                        match(i+1,at+length,typed+[segment])
                    }
                }
                match(0,pos,[])
            }
            cache[key] = list
            return list
        }

        var best = [String:Reading]()
        let first = initials.min() ?? 0, last = initials.max() ?? parts.count
        let digraphs = parts.filter { ["ch","sh","zh"].contains($0) }.count
        let contextRules = (1...min(6,max(1,left.count))).compactMap { n in
            n <= left.count ? follows[String(left.suffix(n))] : nil
        }.flatMap { $0 }
        var from:[(Int,Int,String,[String])] = [(0,0,"",[])]
        if aligned && first >= 2 {
            for start in max(2,first-2)...first { from.append((start,offsets[start],"",[])) }
        }
        for lead in steps(preamble,0) where lead.end+3 <= bytes.count {
            from.append((0,lead.end,lead.word.text,lead.parts))
        }
        for (start,begin,lead,spoken) in from {
            guard begin < bytes.count else { continue }
            var rules = starts[bytes[begin]] ?? []
            if begin == 0 { rules += contextRules }
            for rule in rules where rule.minimum <= bytes.count-begin && (!rule.technical || professional) {
                func visit(_ slot:Int, _ pos:Int, _ text:String, _ split:[String], _ priority:Int) {
                    if slot == rule.slots.count {
                        let whole = start == 0 && pos == bytes.count
                        guard split.count-spoken.count >= (rule.anchored ? 2:3), whole || aligned else { return }
                        if rule.needsFullSyllable && !split.dropFirst(spoken.count).contains(where: {
                            $0.utf8.count > 1 && $0 != "zh" && $0 != "ch" && $0 != "sh"
                        }) { return }
                        let end = whole ? parts.count : start+split.count
                        if !whole && (end <= last || end > parts.count || offsets[end] != pos) { return }
                        if !whole && start == 0 && end+1 == parts.count { return }
                        let result = whole ? text : String(chars[..<start])+text+String(chars[end...])
                        if !fixed.isEmpty {
                            guard result.count == chars.count else { return }
                            let next = Array(result)
                            guard fixed.allSatisfy({ chars[$0] == next[$0] }) else { return }
                        }
                        let display = whole ? split : Array(parts[..<start])+split+Array(parts[end...])
                        // When both sentences are idiomatic, keep the decoder's
                        // own reading unless the construction clearly favors another.
                        let prior = result == source ? 7:0
                        let gap = max(0,abs(display.count-parts.count)-digraphs)
                        let score = priority + prior + (whole ? 12:0) + min(10,split.count)*2 - gap*6
                        if score > (best[result]?.score ?? Int.min) {
                            best[result] = Reading(text:result,parts:display,score:score,complete:whole,anchored:rule.anchored)
                        }
                        return
                    }
                    let item = rule.slots[slot]
                    if item.optional { visit(slot+1,pos,text,split,priority) }
                    guard pos < bytes.count else { return }
                    for step in steps(item.group,pos) {
                        visit(slot+1,step.end,text+step.word.text,split+step.parts,priority-min(4,step.word.order))
                    }
                }
                visit(0,begin,lead,spoken,rule.weight - (lead.isEmpty ? 0:3))
            }
        }
        return best.values.sorted { $0.score == $1.score ? $0.text < $1.text : $0.score > $1.score }
    }
}
