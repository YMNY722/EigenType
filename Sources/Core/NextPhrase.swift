import Foundation

/// Only suggest after a confirmed conversion. A suggestion is never another
/// composition, a new spelling, or evidence for changing the personal ranking.
enum NextPhrase {
    // Punctuation belongs to the suggestion, so a user-typed separator
    // can consume it without accepting or duplicating the next clause.
    private static let lines:[String:String] = {
        var links = [String:String]()
        // Load the offline anthology once. Curated modern spellings take priority.
        if let url = Bundle.main.url(forResource:"poetry",withExtension:"tsv"),
           let data = try? String(contentsOf:url,encoding:.utf8) {
            for row in data.split(separator:"\n") {
                let fields = row.split(separator:"\t",maxSplits:1)
                if fields.count == 2 { links[String(fields[0])] = String(fields[1]) }
            }
        }
        let passages = [
            "北国风光，千里冰封，万里雪飘。望长城内外，惟余莽莽；大河上下，顿失滔滔",
            "山舞银蛇，原驰蜡象，欲与天公试比高", "俱往矣，数风流人物，还看今朝",
            "红军不怕远征难，万水千山只等闲。五岭逶迤腾细浪，乌蒙磅礴走泥丸。金沙水拍云崖暖，大渡桥横铁索寒。更喜岷山千里雪，三军过后尽开颜",
            "不以物喜，不以己悲。居庙堂之高则忧其民，处江湖之远则忧其君",
            "先天下之忧而忧，后天下之乐而乐", "醉翁之意不在酒，在乎山水之间也",
            "天行健，君子以自强不息。地势坤，君子以厚德载物",
            "长太息以掩涕兮，哀民生之多艰", "路漫漫其修远兮，吾将上下而求索",
            "大江东去，浪淘尽，千古风流人物", "明月几时有，把酒问青天。不知天上宫阙，今夕是何年",
            "人有悲欢离合，月有阴晴圆缺，此事古难全。但愿人长久，千里共婵娟",
            "山不在高，有仙则名。水不在深，有龙则灵。斯是陋室，惟吾德馨",
            "生当作人杰，死亦为鬼雄。至今思项羽，不肯过江东",
            "人生自古谁无死，留取丹心照汗青", "两情若是久长时，又岂在朝朝暮暮",
            "白日依山尽，黄河入海流。欲穷千里目，更上一层楼",
            "床前明月光，疑是地上霜。举头望明月，低头思故乡",
            "春眠不觉晓，处处闻啼鸟。夜来风雨声，花落知多少",
            "千山鸟飞绝，万径人踪灭。孤舟蓑笠翁，独钓寒江雪",
            "锄禾日当午，汗滴禾下土。谁知盘中餐，粒粒皆辛苦",
            "春种一粒粟，秋收万颗子。四海无闲田，农夫犹饿死",
            "松下问童子，言师采药去。只在此山中，云深不知处",
            "空山不见人，但闻人语响。返景入深林，复照青苔上",
            "红豆生南国，春来发几枝。愿君多采撷，此物最相思",
            "独坐幽篁里，弹琴复长啸。深林人不知，明月来相照",
            "迟日江山丽，春风花草香。泥融飞燕子，沙暖睡鸳鸯",
            "离离原上草，一岁一枯荣。野火烧不尽，春风吹又生",
            "海上生明月，天涯共此时", "大漠孤烟直，长河落日圆",
            "海内存知己，天涯若比邻", "少壮不努力，老大徒伤悲",
            "好雨知时节，当春乃发生。随风潜入夜，润物细无声",
            "明月松间照，清泉石上流", "采菊东篱下，悠然见南山",
            "会当凌绝顶，一览众山小", "读书破万卷，下笔如有神",
            "日照香炉生紫烟，遥看瀑布挂前川。飞流直下三千尺，疑是银河落九天",
            "两个黄鹂鸣翠柳，一行白鹭上青天。窗含西岭千秋雪，门泊东吴万里船",
            "朝辞白帝彩云间，千里江陵一日还。两岸猿声啼不住，轻舟已过万重山",
            "李白乘舟将欲行，忽闻岸上踏歌声。桃花潭水深千尺，不及汪伦送我情",
            "故人西辞黄鹤楼，烟花三月下扬州。孤帆远影碧空尽，唯见长江天际流",
            "独在异乡为异客，每逢佳节倍思亲。遥知兄弟登高处，遍插茱萸少一人",
            "清明时节雨纷纷，路上行人欲断魂。借问酒家何处有，牧童遥指杏花村",
            "横看成岭侧成峰，远近高低各不同。不识庐山真面目，只缘身在此山中",
            "山重水复疑无路，柳暗花明又一村", "纸上得来终觉浅，绝知此事要躬行",
            "长风破浪会有时，直挂云帆济沧海", "天生我材必有用，千金散尽还复来",
            "人生得意须尽欢，莫使金樽空对月", "忽如一夜春风来，千树万树梨花开",
            "落霞与孤鹜齐飞，秋水共长天一色", "春风又绿江南岸，明月何时照我还",
            "接天莲叶无穷碧，映日荷花别样红", "小荷才露尖尖角，早有蜻蜓立上头",
            "停车坐爱枫林晚，霜叶红于二月花", "春风得意马蹄疾，一日看尽长安花",
            "无边落木萧萧下，不尽长江滚滚来", "问渠那得清如许，为有源头活水来",
            "但愿人长久，千里共婵娟", "明月几时有，把酒问青天",
            "学而时习之，不亦说乎", "学而不思则罔，思而不学则殆",
            "三人行，必有我师焉", "温故而知新，可以为师矣", "知之为知之，不知为不知",
            "千里之行，始于足下", "不积跬步，无以至千里。不积小流，无以成江海",
            "己所不欲，勿施于人", "工欲善其事，必先利其器", "临渊羡鱼，不如退而结网",
            "海纳百川，有容乃大", "天道酬勤，厚德载物", "塞翁失马，焉知非福",
            "一言既出，驷马难追", "百尺竿头，更进一步", "众人拾柴，火焰高",
            "万事俱备，只欠东风", "一分耕耘，一分收获", "精诚所至，金石为开",
            "前人栽树，后人乘凉", "八仙过海，各显神通", "不入虎穴，焉得虎子",
            "路遥知马力，日久见人心", "有志者，事竟成", "只要功夫深，铁杵磨成针",
            "新年快乐，万事如意", "恭喜发财，红包拿来", "好久不见，最近怎么样",
            "辛苦你了，非常感谢", "收到消息，请回复", "有任何问题，随时联系我"
        ]
        for passage in passages {
            let parts = passage.split(whereSeparator:{ !$0.isHan }).map(String.init)
            for (mark,pair) in zip(passage.filter { !$0.isHan },zip(parts,parts.dropFirst())) {
                links[pair.0] = String(mark) + pair.1
            }
        }
        return links
    }()
    private static let phrases = [
        "祝你生日":"快乐", "祝你工作":"顺利", "祝你身体":"健康", "祝你一路":"顺风",
        "感谢你的":"帮助", "感谢您的":"支持", "麻烦帮我":"看一下", "请查收":"附件",
        "等我一下":"，马上就好", "有空一起":"吃饭", "我到家了":"，放心吧", "我马上就":"到",
        "实验结果":"表明", "由此可以":"得出", "综上所述":"，我们认为", "由此可见":"，该方法",
        "随机梯度":"下降", "梯度下降":"算法", "卷积神经":"网络", "深度神经":"网络",
        "大语言":"模型", "自注意力":"机制", "多头注意力":"机制", "生成对抗":"网络",
        "自然语言":"处理", "计算机视":"觉", "强化学习":"算法", "大规模语言":"模型",
        "偏微分":"方程", "傅里叶":"变换", "拉普拉斯":"算子", "最大似然":"估计",
        "中心极限":"定理", "线性方程":"组", "最小二乘":"法", "矩阵特征":"值"
    ]

    static func suggestion(after text:String,left:String,options:Options,db:Lexicon,allowPersonal:Bool = true) -> String? {
        guard options.nextPhrase, !options.privateMode, !text.isEmpty, text.allSatisfy(\.isHan) else { return nil }
        let context = String(((options.contextual ? left : "") + text).suffix(15))
        // A complete line can be composed in one go, in parts or by initials.
        if context.count >= 3 {
            for n in stride(from:context.count,through:3,by:-1) {
                if let match = lines[String(context.suffix(n))] {
                    return options.punctuation ? match : String(match.dropFirst())
                }
            }
        }
        if allowPersonal, options.contextual, let word = db.likelyNext(after:text) { return word }
        guard let phrase = phrases[text] else { return nil }
        if !options.punctuation && phrase.hasPrefix("，") { return String(phrase.dropFirst()) }
        return phrase
    }
}
