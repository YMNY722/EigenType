import Foundation
import NaturalLanguage

struct Surroundings {
    var left = ""
    var right = ""
    static let breaks = CharacterSet(charactersIn:"\n\r。！？!?；;")
    static func around(left:String,right:String) -> Surroundings {
        let before = left.components(separatedBy:breaks).last ?? ""
        let after = right.components(separatedBy:breaks).first ?? ""
        return Surroundings(left:before.trimmingCharacters(in:.whitespaces),
                            right:after.trimmingCharacters(in:.whitespaces))
    }
    var isEmpty:Bool { left.isEmpty && right.isEmpty }
    func near(_ word:String, both:Bool = true) -> Int? {
        guard !word.isEmpty else { return nil }
        var best:Int?
        if let found = left.range(of:word,options:.backwards) {
            best = left[found.upperBound...].count
        }
        if both,let found=right.range(of:word) {
            best = min(best ?? 100,right[..<found.lowerBound].count+1)
        }
        return best
    }
    func adding(_ prefix:String) -> Surroundings {
        Surroundings(left:String((left+prefix).suffix(40)),right:right)
    }
}

/// Rank exact homophones against explicit phrases, personal transitions and
/// nearby words. The host text is transient and never enters the dictionary.
final class ContextScorer {
    private struct Cue {
        let context:String
        let word:String
    }
    private var hints = [String:[Cue]]()
    private var shortcuts = [String:[Cue]]()
    private(set) var phrases = [String:String]()
    private var last = Surroundings()
    private var tokens = [(String,Int)]()
    private lazy var embedding = NLEmbedding.wordEmbedding(for:.simplifiedChinese)
    init(_ resources:URL) {
        if let data=try? String(contentsOf:resources.appendingPathComponent("context.tsv"),encoding:.utf8) {
            for row in data.split(separator:"\n") where !row.hasPrefix("#") {
                let parts=row.split(separator:"\t")
                guard (2...3).contains(parts.count) else { continue }
                let word=String(parts[1])
                let code=parts.count == 3 ? String(parts[2]) : Spelling(word).full
                let short = Self.shortForms(word,full:code)
                for item in parts[0].split(separator:" ") {
                    let left=String(item)
                    let cue = Cue(context:left,word:word)
                    hints[code,default:[]].append(cue)
                    for key in short { shortcuts[key,default:[]].append(cue) }
                    if left.count>=2 && left.allSatisfy(\.isHan) && word.count>=2 {
                        phrases[Spelling(left).full+code] = left+word
                    }
                }
            }
        }
    }
    // Index only the short, curated cue vocabulary. A term such as 公式
    // can follow 数学 even if entered as gs, gshi, gsh or gongs.
    private static func shortForms(_ word:String, full:String) -> Set<String> {
        guard (2...5).contains(word.count), word.allSatisfy(\.isHan) else { return [] }
        let sounds = Spelling.latin(word).split(separator:" ")
        guard sounds.count == word.count, sounds.joined() == full else { return [] }
        var keys:Set<String> = [""]
        for sound in sounds {
            var forms = [sound.prefix(1),sound]
            let onset = sound.prefix(2)
            if ["zh","ch","sh"].contains(onset) { forms.append(onset) }
            keys = Set(keys.flatMap { prefix in forms.map { prefix + $0 } })
        }
        keys.remove(full)
        return keys
    }
    func reset() { last=Surroundings();tokens.removeAll() }

    // xia + o can be collapsed to xiao. Only reopen the last syllable
    // after a verb that takes 一下, leaving 相视一笑 and names intact.
    static func finalParticle(_ parts:[String], source:String, in context:Surroundings) -> (text:String,display:String)? {
        guard source.count == parts.count, source.allSatisfy(\.isHan),
              parts.suffix(2).elementsEqual(["yi","xiao"]), context.right.first?.isHan != true else { return nil }
        let stem = source.dropLast(2)
        let left = context.left + stem
        let verbs = ["等我","等他","等你","稍等","等","看","查","试","问","想","找","帮我","说","讲","改",
                     "发","听","确认","检查","联系","告诉我","提醒我","注意","处理","考虑","核对","解释","回复我"]
        guard verbs.contains(where:left.hasSuffix) else { return nil }
        return (stem+"一下哦",(parts.dropLast()+["xia","o"]).joined(separator:" "))
    }

    // "nian" can encode either one syllable or two. The difference changes
    // the number of characters, so a homophone substitution cannot resolve it.
    // Keep the decoder's object and any following sentence intact.
    static func keyPress(_ spelling:String, source:String, in context:Surroundings) -> (text:String,display:String)? {
        var parts = spelling.split { $0 == " " || $0 == "'" }.map(String.init)
        let prefix = parts.first == "qing" ? 1 : 0
        guard parts.indices.contains(prefix), parts[prefix] == "nian" else { return nil }
        let before = prefix == 1 ? "请" : ""
        let head = String(source.prefix(prefix+1))
        guard ["年","念","黏","青年","请念","请年"].contains(head) else { return nil }
        var tail = String(source.dropFirst(prefix+1))
        let suffix = parts.dropFirst(prefix+1)
        let keys = suffix.joined().lowercased()
        let objects = ["按钮","键盘","按键","回车","空格","快捷键","切换键","方向键","删除键","退格键",
                       "确认键","开关","电源键","中英文","音量键","鼠标","左键","右键"]
        let nearby = String((tail+context.right).prefix(12))
        let keyNames = ["shift","option","command","control","ctrl","alt","enter","return","tab","esc","fn"]
        let physical = suffix.first { keyNames.contains($0.lowercased()) }
        let button = objects.contains(where:nearby.contains) || physical != nil
        let prompted = ["请","让","麻烦","建议","需要"].contains { context.left.hasSuffix($0) }
        let pointing = ["nage","zhege"].contains { word in
            keys.hasPrefix(word) && ["","jian","shishi","jianshishi"].contains(String(keys.dropFirst(word.count)))
        }
        guard button || pointing || prompted && keys.isEmpty || keys == "liangxia" else { return nil }
        // Preserve the year in phrases like "2026 年那个时候".
        if prefix == 0, let last = context.left.last, last.isNumber || "今去明每那这".contains(last) { return nil }
        if suffix.first == "zhu", button, !tail.isEmpty {
            tail = "住" + tail.dropFirst()
        }
        if let physical, let range = tail.range(of:physical,options:.caseInsensitive) {
            let name = physical.lowercased() == "shift" ? "Shift" : physical
            tail.replaceSubrange(range,with:name)
        }
        let trial = suffix.suffix(2).elementsEqual(["shi","shi"])
        let object = suffix.dropLast(trial ? 2 : 0)
        let key = object.last == "jian" && (pointing || physical != nil || object.suffix(3).elementsEqual(["qie","huan","jian"]))
        let ending = (key ? "键" : "") + (trial ? "试试" : "")
        if !ending.isEmpty {
            guard tail.count >= ending.count else { return nil }
            tail = String(tail.dropLast(ending.count)) + ending
        }
        parts.replaceSubrange(prefix...prefix,with:["ni","an"])
        return (before+"你按"+tail,parts.joined(separator:" "))
    }
    private func terms(_ context:Surroundings) -> [(String,Int)] {
        if last.left == context.left && last.right == context.right { return tokens }
        last = context
        let tokenizer=NLTokenizer(unit:.word)
        tokenizer.setLanguage(.simplifiedChinese)
        var found = [(String,Int)]()
        for s in [context.left, context.right] where !s.isEmpty {
            tokenizer.string=s
            tokenizer.enumerateTokens(in:s.startIndex..<s.endIndex) { range,_ in
                let item=String(s[range])
                if (2...6).contains(item.count),item.allSatisfy(\.isHan),!Vocabulary.functionWords.contains(item),
                   let dist=context.near(item), dist<18 {
                    found.append((item,dist))
                }
                return true
            }
        }
        tokens=Array(found.sorted{$0.1<$1.1}.prefix(6))
        return tokens
    }
    func hint(_ code:String, in context:Surroundings, abbreviated:Bool = false) -> (String,Double)? {
        guard let cues = abbreviated ? shortcuts[code] : hints[code], !context.isEmpty else { return nil }
        var best:(String,Double)?
        for cue in cues {
            let directed=cue.context.count==1
            guard let d=context.near(cue.context,both:!directed), d<=(directed ? 0:(abbreviated ? 4:18)) else { continue }
            if abbreviated {
                // A distant cue such as 没有 in 有没有什么推荐的 must not
                // turn tj into 听见. Only bridge a short grammatical link.
                if d > 0 {
                    let gap = context.left.suffix(d)
                    let adjacent = context.left.dropLast(d).hasSuffix(cue.context) &&
                        gap.allSatisfy { "的我你他她还也在再就都刚了没又".contains($0) }
                    guard adjacent || context.right.hasPrefix(cue.context) else { continue }
                }
                let score = 165.0 - Double(d) + Double(min(4,cue.context.count))
                if score > best?.1 ?? 0 { best=(cue.word,score) }
                continue
            }
            // A nearby topic outweighs an unrelated global pick. Distant
            // topics remain useful as suggestions, not overrides.
            let score = d <= 8 ? 170.0 - Double(d) - (directed ? 5:0) : 144.0 - Double(d)
            if score > best?.1 ?? 0 { best=(cue.word,score) }
        }
        return best
    }
    // Each span sees the committed text AND the rest of the current conversion.
    // Match on syllable boundaries so a replacement cannot consume extra keys.
    func resolve(_ syllables:[String], in source:String, context:Surroundings, dictionary:SpellingAid, fixed:Set<Int>, links:PhraseLinks?) -> Choice? {
        var output = Array(source)
        guard output.count == syllables.count, !output.isEmpty, output.count <= 22,
              output.allSatisfy(\.isHan) else { return nil }
        var i = 0, learned = false, matched = false
        while i < output.count {
            let left = String((context.left + String(output.prefix(i))).suffix(24))
            var length = 0
            if let links {
                for n in stride(from:min(8,output.count-i),through:1,by:-1) {
                    if n == output.count { continue }
                    let code = syllables[i..<(i+n)].joined()
                    let right = String(output.dropFirst(i+n)) + context.right
                    if let word = links.preferred(code,length:n,left:left,right:right) {
                        let old = String(output[i..<(i+n)])
                        // A frequent pair ending in 是 must not cut through
                        // the following 实验. Check the opposite join too.
                        if old != word {
                            if !fixed.isDisjoint(with:i..<(i+n)) { continue }
                            if dictionary.breaksPhrase(old,replacingWith:word,left:left,right:"") ||
                               dictionary.breaksPhrase(old,replacingWith:word,left:"",right:right) { continue }
                        }
                        output.replaceSubrange(i..<(i+n),with:word)
                        length = n; matched = true; learned = true
                        break
                    }
                }
            }
            if length == 0 {
                length = 1
                let right = String(output.dropFirst(i+1)) + context.right
                if !fixed.contains(i), let word = Self.localReading(syllables[i],left:left,right:right) {
                    output[i] = word
                    matched = true
                }
            }
            i += length
        }
        guard matched else { return nil }
        return Choice(text:String(output),origin:learned ? .learned:.context,score:learned ? 139:(output.count == 1 && !context.isEmpty ? 166:130))
    }

    // Directional cues for colloquial single-syllable words. A neighboring
    // noun can distinguish a request for a quantity from a telephone call.
    private static func localReading(_ syllable:String,left:String,right:String) -> Character? {
        func follows(_ words:[String]) -> Bool { words.contains { left.hasSuffix($0) } }
        func precedes(_ words:[String]) -> Bool { words.contains { right.hasPrefix($0) } }
        switch syllable {
        // The same syllable can finish a noun or join two items. Leave
        // the object intact in 「耳机盒没电了」 and 「出示付款码」.
        case "he":
            if follows(["耳机","眼镜","手表","手机","相机","充电"]),
               precedes(["手机","平板","电脑","键盘","鼠标","音响","音箱","充电器","充电线","充电宝","数据线","手表","耳机","眼镜","相机","麦克风","显示器"]) {
                return "和"
            }
        case "ma":
            if right.isEmpty || precedes(["？","?"]) {
                for verb in ["取件","取货","取餐","取票","寄件","付款","收款","支付","停车","乘车"] where left.hasSuffix(verb) {
                    let prefix = left.dropLast(verb.count)
                    if ["可以","能","需要","已经","先","现在","还没","你","你们","去","来","要"].contains(where:{ prefix.hasSuffix($0) }) {
                        return "吗"
                    }
                }
            }
        case "na":
            if follows(["盒在","包在","柜在","线在","卡在","耳机在","手机在","电脑在","钥匙在","快递在","外卖在","充电器在","充电宝在"]),
               ["","里","儿","呢","里呢","呀","里呀"].contains(right) {
                return "哪"
            }
        case "dian":
            if left.hasSuffix("来") && precedes(["显示","提醒","记录","号码","铃声","拦截","转接","咨询","通知","者","接听","拒接"]) { return "电" }
            if follows(["客户来","用户来","热线来","收到来","接到来","陌生来"]) { return nil }
            if follows(["来","给","提","说","找","买","吃","喝","加","写","听","学","做","借","带","留","要","有","整","补","多","少","一","几"]),
               precedes(["建议","意见","想法","灵感","反馈","思路","提示","帮助","评价","例子","例句","素材","信息","数据","资料","代码","时间","耐心","东西","吃的","喝的","零食","水","咖啡","音乐","钱","干货","启发","技巧","创意","参考","面子","信心","好处","办法","乐子"]) {
                return "点"
            }
        case "xia":
            if precedes(["我一跳","人一跳","你一跳","死","坏","唬","到了","一跳"]) { return nil }
            if follows(["吓","恐","别","不要","不许","故意","总是","突然","又来","别来","不要来"]) { return nil }
            if follows(["看一","试一","用一","查一","说一","问一","帮一","想一","测一","点一","验一","听一","跑一","下一","看","试","测试","检查","分析","验证","确认","帮","尝试","体验","研究","评价"]) &&
                precedes(["我","你","他","她","这","那","这个","那个"]) { return "下" }
            // In a request, look past a possessive or a demonstrative to the
            // object. The noun may be in the text after the cursor.
            var noun = right[...]
            for group in [["一下"],["我们","你们","他们","她们","我","你","他","她"],["的"],["这个","那个","这款","那款","这套","那套","这份","那份","这部","那部","一个","这","那"]] {
                if let token = group.first(where:{ noun.hasPrefix($0) }) { noun = noun.dropFirst(token.count) }
            }
            if ["软件","键盘","输入法","程序","应用","游戏","插件","文件","附件","视频","电影","音乐","图片","安装包","数据集","模型","代码","项目","工具","客户端","文档","资源","压缩包","驱动","新版","版本","链接","资料","课件","论文","脚本","字体","壁纸"].contains(where:{ noun.hasPrefix($0) }) {
                return "下"
            }
            if follows(["谁来","帮我","能不能","麻烦","请你","试着","帮忙","能帮我","先来"]) &&
                precedes(["我这个","我这款","我那个","我这套","我们这个","我们这款"]) && noun.isEmpty { return "下" }
        case "ba":
            if right.isEmpty && follows(["建议","意见","想法","反馈","试试","看看","一下","试下","好","可以","算了","这样","再说","走","来","去","开会","开个会","讨论","吃饭","休息","回家","再聊","联系","开始","出发","一起","明天见"]) { return "吧" }
        default: break
        }
        return nil
    }

    func ranked(code:String, in context:Surroundings, readings:[Reading],
                dictionary:SpellingAid, db:Lexicon, useLinks:Bool) -> [Choice] {
        guard !context.isEmpty, code.count>=2 else { return [] }
        var out=[Choice]()
        if let (word,score)=hint(code,in:context) {
            out.append(Choice(text:word,origin:.context,score:score))
        }
        for (previous,next,count) in db.neighbors(for:code) {
            guard let d=context.near(previous,both:false), d==0 || previous.count>=2 && d<=9 else { continue }
            let priority = d == 0 ? 172.0 + min(6,Double(count)) : 131 + min(18,Double(count)*4)-Double(d)
            out.append(Choice(text:next,origin:.learned,score:priority))
        }
        if useLinks, let n = readings.first?.word.count,
           let paired = db.phraseLinks().preferred(code,length:n,left:context.left,right:context.right) {
            out.append(Choice(text:paired,origin:.learned,score:177))
        }
        guard readings.count >= 2 else { return out }
        // Reuse a local spelling in a paragraph without teaching the lexicon
        // anything about text the user merely opened or pasted.
        for item in readings where item.word.count >= 2 {
            if let distance = context.near(item.word), distance > 1 && distance <= 18 {
                out.append(Choice(text:item.word,origin:.context,score:163.0 - Double(distance)*0.12))
            }
        }
        for phrase in dictionary.after(context.left,code:code) {
            let strong=phrase.weight>=1500 && phrase.code.count>=2
            let score = strong ? 164.0:(phrase.code.count>=2 ? 144:119)
            out.append(Choice(text:phrase.word,origin:.context,score:score+min(5,log10(Double(phrase.weight)+1))))
        }
        guard out.isEmpty, let model=embedding else { return out }
        let words=readings.prefix(8).filter { $0.weight>=1000 && model.contains($0.word) }
        guard words.count >= 2 else { return out }
        let nearby=terms(context).filter { model.contains($0.0) }
        guard !nearby.isEmpty else { return out }
        var scored = [(String,Double)]()
        for word in words {
            var highest = -2.0
            for (term,d) in nearby where term != word.word {
                let related = 1.0-model.distance(between:term,and:word.word)-Double(d)*0.012
                highest=max(highest,related)
            }
            scored.append((word.word,highest))
        }
        scored.sort { $0.1>$1.1 }
        if let winner=scored.first, winner.1 > -0.19, winner.1-scored[1].1>0.09 {
            out.append(Choice(text:winner.0,origin:.context,score:123+min(9,(winner.1-scored[1].1)*24)))
        }
        return out
    }
}
