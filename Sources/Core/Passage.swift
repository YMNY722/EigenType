import Foundation
import NaturalLanguage

/// A reusable fragment. Passage text itself is not a database entity.
struct Fragment: Identifiable {
    enum Kind: Int { case term = 1, expression = 3 }
    var text: String
    var kind: Kind
    var follows: String = ""
    var repeated = false
    var id: String { text }
    var label: String { kind == .term ? "术语" : "常用表达" }
}

enum Passage {
    private struct Token {
        let value: String
        let part: NLTag
        let range: Range<String.Index>
    }
    private static let questions = try! NSRegularExpression(pattern:"能不能够|能不能|可不可以|会不会|有没有|是不是|要不要|需不需要|是否|能否|可否|如何|为什么|怎么样|怎么做|有无")
    private static let subjects = try! NSRegularExpression(pattern:"[这那]一?(?:部分|[个组种套些项类条篇次块层款份段])|该项|该|上述|以下|对于|针对|基于|关于|通过|采用|引入|使用|考虑|验证|分析|研究|评估|比较|判断|测试|检查|看看|确认|一下|下述")
    private static let requests = try! NSRegularExpression(pattern:"(一下子?|一遍|一下看看|看看|试试|确认|判断|检查|比较|分析|评估|核实|验证|解释|对比|说明|梳理|跑一遍|算一遍|看一看)$")
    private static let suffixes = [
        "化","性","率","值","法","项","层","量","度","模块","策略","门控","约束","表示","聚类","回归",
        "分解","对比","分配","建模","加权","偏好","特征","分支","解耦","映射","分割","匹配","注意力","方差",
        "机制","蒸馏","剪枝","分数","消融","采集","迭代","卷积","打分","对话","切分","检验","数据库"
    ]
    fileprivate static let limits: Set<String> = ["这个","现在","时候","情况","一下","还有","什么","问题","东西","结果","这里","可以","应该","觉得","请问","大家","你们","我们","这样","一个","都是","能够","已经","然后","自己","需要","真正","怎么","不用","这是","如何"]
    fileprivate static let modal: Set<String> = ["能","会","要","可以","能够","需要","应该","真的","已经","还","也","就","再","想","有","得","可能","更","到底"]
    private static let noise: Set<String> = ["吗","嘛","呢","啊","吧","呀","了","的"]
    private static func technical(_ text:String) -> Bool {
        Vocabulary.technical(text) || (text.count >= 3 && suffixes.contains { text.hasSuffix($0) })
    }
    private static func ranges(_ regex:NSRegularExpression, _ text:String) -> [Range<String.Index>] {
        regex.matches(in:text,range:NSRange(text.startIndex...,in:text)).compactMap{ Range($0.range,in:text) }
    }
    private static func words(_ text:String, using tagger:NLTagger) -> [Token] {
        tagger.string = text
        let range = text.startIndex..<text.endIndex
        tagger.setLanguage(.simplifiedChinese,range:range)
        var units = [Token]()
        tagger.enumerateTags(in:range,unit:.word,scheme:.lexicalClass,options:[.omitWhitespace,.omitPunctuation]) { tag, r in
            units.append(Token(value:String(text[r]),part:tag ?? .otherWord,range:r))
            return true
        }
        return units
    }

    /// Use marked grammatical boundaries and local part-of-speech tags, not the
    /// number of times the user happened to press Space while typing.
    static func extract(_ source:String, explicit:Bool = false) -> [Fragment] {
        let tagger = NLTagger(tagSchemes:[.lexicalClass])
        var result = [Fragment]()
        var included = Set<String>()
        func add(_ word:String, _ kind:Fragment.Kind, after:String = "") {
            let text = word.trimmingCharacters(in:.whitespacesAndNewlines)
            guard text.count >= 3, text.count <= (text.contains(where: \.isRoman) ? 32:12),
                  Vocabulary.allowed(text), !limits.contains(text),
                  !text.allSatisfy(\.isNumber), included.insert(text).inserted else { return }
            result.append(Fragment(text:text,kind:kind,follows:after == text ? "" : after))
        }
        let delimiters = CharacterSet(charactersIn:"！？。；，、：,;:!?.…—“”‘’《》【】（）()[]{}<>\n\r\t|/\\")
        for part in source.components(separatedBy:delimiters) {
            let text = part.trimmingCharacters(in:.whitespacesAndNewlines)
            guard text.count >= 3, text.count <= 256, !text.contains("@"),
                  !text.contains(where:{ $0.isNumber && !$0.isHan }) || text.contains(where:\.isRoman) else { continue }
            let units = words(text,using:tagger)
            guard !units.isEmpty else { continue }
            let startCount = result.count
            // Location and scope expressions straddle grammatical words. They can
            // occur in a long conversion, even with no separate candidate selections.
            for (i,unit) in units.enumerated() where unit.value == "在" && unit.part == .preposition {
                var noun = false
                for next in units.dropFirst(i+1).prefix(6) {
                    let part = String(text[unit.range.lowerBound..<next.range.upperBound])
                    if part.count > 11 || [NLTag.conjunction,.preposition,.adverb].contains(next.part) { break }
                    if ["上","下","中","里","内","之间","方面","之中"].contains(next.value) {
                        if noun && part.count >= 4 { add(part,.expression) }
                        break
                    }
                    if next.part == .noun { noun = true }
                }
            }
            let question = ranges(questions,text).last
            let prior = question.map { String(text[..<$0.lowerBound]) } ?? text
            let slots = ranges(subjects,prior)
            var start = prior.startIndex
            var request = ""
            if let slot = slots.last {
                start = slot.upperBound
                let head = String(prior[..<slot.lowerBound])
                let withVerb = String(prior[..<slot.upperBound])
                if !ranges(requests,withVerb).isEmpty { request = withVerb }
                else if !ranges(requests,head).isEmpty { request = head }
            }
            if request.isEmpty && !ranges(requests,prior).isEmpty { request = prior; start = prior.endIndex }
            if !request.isEmpty && request.count <= 12 && !(request.hasPrefix("请") && request.count == 3) {
                add(request,.expression)
                let verbs = units.filter { $0.part == .verb && !modal.contains($0.value) && request.contains($0.value) }
                if let verb = verbs.last, verb.value.count >= 2, request.hasSuffix(verb.value+"一下") {
                    add(verb.value+"一下",.expression)
                }
            }

            var topic = String(prior[start...]).trimmingCharacters(in:.whitespaces)
            if let last = topic.last, noise.contains(String(last)) { topic.removeLast() }
            let bounded = question != nil || (!slots.isEmpty && !request.isEmpty)
            let eligible = (3...12).contains(topic.count) && !topic.contains(where:{"你我他她它吗呢吧请把了和或是有的".contains($0)}) &&
                !limits.contains(topic) && !Vocabulary.functionWords.contains(where:{ $0.count >= 2 && topic.hasPrefix($0) })
            var subject = ""
            if eligible && (bounded || technical(topic)) {
                subject = topic
                add(topic,.term,after:request)
            }
            if let question {
                let tail = String(text[question.lowerBound...])
                let following = units.filter { $0.range.lowerBound >= question.upperBound }
                if (3...12).contains(tail.count) {
                    add(tail,.expression,after:subject)
                }
                if let first = following.first(where:{ !modal.contains($0.value) && $0.part != .adverb }),
                   first.part == .verb, first.value.count > 1,
                   let last = following.last, last.part == .noun, last.range != first.range {
                    let predicate = String(text[first.range.lowerBound..<last.range.upperBound])
                    if (3...8).contains(predicate.count) { add(predicate,.expression) }
                }
            }

            // Find unmarked noun compounds and technical compounds in longer clauses.
            for (i,unit) in units.enumerated() {
                if unit.value.first?.isRoman == true && unit.value.contains(where:\.isUppercase) {
                    add(unit.value,.term)
                }
                if unit.value.count >= 3 && technical(unit.value) && !request.contains(unit.value) {
                    add(unit.value,.term)
                }
                guard i > 0 else { continue }
                let older = units[i-1]
                if [NLTag.pronoun,.particle,.preposition,.conjunction,.adverb].contains(older.part) ||
                    [NLTag.pronoun,.particle,.preposition,.conjunction,.adverb].contains(unit.part) ||
                    limits.contains(older.value) || limits.contains(unit.value) || modal.contains(older.value) { continue }
                let pair = older.value+unit.value
                guard (3...10).contains(pair.count), !request.contains(pair),
                      !subject.contains(pair), !older.value.contains("是否"),
                      !Vocabulary.functionWords.contains(older.value) else { continue }
                let nouns = older.part == .noun && unit.part == .noun && older.value.count > 1
                let specialized = technical(pair) && (older.value.count > 1 || older.part == .adjective) &&
                    !["高于","低于","优于","比起","相比","提升","提高","使用","完成","执行","查看","加入","判断","支持","训练","得到","引入","需要","进行","评估","提出","跑完","基于"].contains(older.value)
                if nouns || specialized { add(pair,.term) }
            }
            if explicit && result.count == startCount && (3...10).contains(text.count) {
                add(text,technical(text) ? .term : .expression)
            }
            if result.count >= 100 { break }
        }
        return result
    }
}

/// Learn expressions without a fixed grammatical trigger when they recur in
/// separate clauses. The first observation lives only in the input session.
final class RecurringPhrases {
    private var once = Set<String>()
    func reset() { once.removeAll() }

    func observe(_ input:String, excluding known:Set<String>) -> [Fragment] {
        guard input.count >= 3 else { return [] }
        let tagger = NLTagger(tagSchemes:[.lexicalClass])
        let range = input.startIndex..<input.endIndex
        tagger.string = input
        tagger.setLanguage(.simplifiedChinese,range:range)
        var tokens = [String](), terms = Set<String>()
        tagger.enumerateTags(in:range,unit:.word,scheme:.lexicalClass,options:[.omitWhitespace,.omitPunctuation]) { tag,r in
            let word = String(input[r])
            // Recover short terms that macOS splits into single characters.
            if let last = tokens.last, last.count == 1, word.count == 1,
               Vocabulary.technicalEndings.contains(last+word) { terms.insert(last+word) }
            if (2...8).contains(word.count), word.allSatisfy(\.isHan),
               !Passage.limits.contains(word), !Vocabulary.functionWords.contains(word),
               tag == .noun || Vocabulary.technicalEndings.contains(word) { terms.insert(word) }
            tokens.append(word)
            return true
        }
        var current = terms
        let particles:Set<String> = ["和","的","在","了","有","一个","就","是","也","把","对","跟","到","与","被","但","而","这个","那个"]
        for i in tokens.indices where !particles.contains(tokens[i]) {
            var candidate = tokens[i]
            for j in (i+1)..<min(tokens.count,i+5) {
                candidate += tokens[j]
                if candidate.count > 9 { break }
                if candidate.count < 4 || particles.contains(tokens[j]) || Passage.modal.contains(tokens[j]) || tokens[j] == "不" { continue }
                if candidate.allSatisfy(\.isHan) && input.contains(candidate) { current.insert(candidate) }
            }
        }
        let shared = current.intersection(once)
        if once.count+current.count > 1800 { once.removeAll(keepingCapacity:true) }
        once.formUnion(current)
        // A containing sentence may itself be in the dictionary. It does
        // not count as a separate entry for the repeated word inside it.
        let words = shared.intersection(terms).subtracting(known).sorted().map {
            Fragment(text:$0,kind:.term,repeated:true)
        }
        var promoted = [Fragment]()
        for text in shared.subtracting(terms).sorted(by:{ $0.count == $1.count ? $0 < $1 : $0.count > $1.count }) {
            if known.contains(where:{ $0.contains(text) }) || promoted.contains(where:{ $0.text.contains(text) }) { continue }
            if text == input && input.count > 7 { continue }
            promoted.append(Fragment(text:text,kind:.expression,repeated:true))
            if promoted.count == 3 { break }
        }
        return words + promoted
    }
}
