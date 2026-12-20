import Foundation

struct Piece {
    let text: String
    let code: String
}

struct Vocabulary {
    static let technicalEndings = [
        "学习","模型","奖励","归因","策略","算法","算子","实验","函数","估计","惩罚","梯度","蒸馏","量化",
        "对齐","系数","损失","指标","基线","数据集","词库","解码","编码","检测","生成","校准","采样",
        "特征","向量","适配","语义","反馈","参数","调度","优化","训练","评估","注意力","模块","嵌入",
        "融合","聚合","归一化","分布","机制","重建","网络","验证","泛化","权重","矩阵","预测","表征",
        "检索","推理","引擎","鲁棒性","准确率","智能体","微调","正则化","评测","器","损失项","架构"
    ]
    static let functionWords: Set<String> = Set("我 我们 你 他们 这个 这是 那个 它 我的 今天 明天 现在 然后 可以 已经 如果 还有 不要 要求 需要 应该 帮我 目前 进行 支持 使用 一个 我想 直接 首先 能不能 希望 这里 你们 请问 还有就是 觉得 通过 开始 选择 完成 查看 运行 继续 关于 如何 以及".split(separator: " ").map(String.init))
    static func allowed(_ s: String) -> Bool {
        guard !s.isEmpty, s.allSatisfy({ $0.isHan || $0.isRoman || $0.isNumber || $0 == "-" || $0 == "." || $0 == "π" }) else { return false }
        if s.allSatisfy({ $0.isHan }) { return s.count <= 12 }
        let digits = s.filter { $0.isNumber }.count
        return (2...36).contains(s.count) && s.filter { $0.isRoman }.count >= 2 && digits <= 3 &&
            !s.contains("..") && s.filter({ $0 == "." }).count <= 1
    }
    static func technical(_ s: String) -> Bool {
        if s.contains(where: { $0.isRoman }) {
            return s.contains(where: { $0.isUppercase }) || s.contains(where: { $0.isHan })
        }
        return s.count >= 3 && technicalEndings.contains(where: { s.hasSuffix($0) })
    }
    static func combinable(_ s: String) -> Bool {
        guard (2...10).contains(s.count), !functionWords.contains(s) else { return false }
        return !s.contains(where: { "的了是在和把就吗给呢跟啊不".contains($0) })
    }
}

/// Short-lived fragments stay in RAM. Repeated compounds and technical names
/// are promoted to the dictionary, not a transcript of what the user typed.
final class Learning {
    let db: Lexicon
    private var recent: [Piece] = []
    private var seen: [String: Int] = [:]
    private var lastTime: TimeInterval = 0
    private var remaining = 0
    private var erasedWord: (text:String,previous:String)?
    private var preferenceUndo = [Lexicon.Preference]()
    private var changes: [(String, Word?, String)] = []
    var lastCounted:Set<String> { Set(changes.map { $0.0 }) }
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    var previous: String { now - lastTime < 12 ? recent.last?.text ?? "" : "" }
    init(_ db: Lexicon) { self.db = db }
    func boundary() { recent.removeAll(); changes.removeAll(); remaining = 0; preferenceUndo.removeAll(); erasedWord = nil; lastTime = 0 }
    func forgetTransient() { boundary(); seen.removeAll() }
    private func undoLast() {
        for (text,word,prev) in changes.reversed() { db.undo(text,before:word,previous:prev) }
        db.savePreferences(preferenceUndo)
        preferenceUndo.removeAll()
    }
    func erased() {
        guard remaining > 0 && now - lastTime < 12 else { boundary(); return }
        remaining -= 1
        recent.removeAll()
        if remaining == 0 {
            erasedWord = changes.first.map { ($0.0,$0.2) }
            undoLast()
            changes.removeAll()
        }
    }

    func record(_ pieces: [Piece], explicit: Bool, options: Options, isDomain: Bool = false, literal: Bool = false, left:String = "", offered:String = "") {
        var text = pieces.map(\.text).joined()
        var code = pieces.map(\.code).joined()
        guard !options.privateMode, options.learning, Vocabulary.allowed(text) else { boundary(); return }
        if now - lastTime >= 12 { boundary() }
        var prev = previous
        var rejected = ""
        if !literal, let erasedWord, erasedWord.text != text, erasedWord.text.count == text.count,
           text.allSatisfy(\.isHan), erasedWord.text.allSatisfy(\.isHan),
           Spelling(erasedWord.text).full == Spelling(text).full {
            rejected = erasedWord.text; prev = erasedWord.previous
        }
        erasedWord = nil
        // Backspacing an incorrect suffix and typing its homophone is one
        // deliberate correction. Never learn text copied from the host.
        if options.compounds && !literal, let prior = changes.first, remaining > 0,
           remaining + text.count == prior.0.count, prior.0.allSatisfy(\.isHan), text.allSatisfy(\.isHan) {
            let kept = String(prior.0.prefix(remaining))
            let replacement = kept + text
            if left.hasSuffix(kept), replacement != prior.0 {
                let spelling = Spelling(replacement).full
                if spelling == Spelling(prior.0).full {
                    undoLast()
                    text = replacement; code = spelling; prev = prior.2
                    rejected = prior.0
                }
            }
        }
        changes.removeAll()
        preferenceUndo.removeAll()
        func note(_ entry: String, _ key: String, picked: Bool, term: Bool, following: String = "") {
            changes.append((entry, db.get(entry), following))
            db.learn(entry, typed: key, explicit: picked, term: term, previous: following)
        }
        let chinese = text.allSatisfy(\.isHan)
        if chinese && text.count >= 6 && !isDomain && (Vocabulary.functionWords.contains(where:{
            $0.count > 1 && text.hasPrefix($0)
        }) || text.contains(where:{ "吗呢了".contains($0) }) || text.hasPrefix("请")) {
            boundary(); return
        }
        let nativeTerm = isDomain || Vocabulary.technical(text) || pieces.count > 1
        // Lowercase English entered with Return is intentional raw input. Learn
        // it after repetition, without letting a one-off spelling replace Chinese.
        if literal && !nativeTerm && db.get(text) == nil {
            guard options.compounds else { boundary(); return }
            seen[text, default:0] += 1
            if seen[text, default:0] < 2 { boundary(); return }
        }
        if !options.compounds && (literal || pieces.count > 1) { boundary(); return }
        let picked = !rejected.isEmpty || explicit || pieces.count > 1
        note(text, code, picked: picked, term: nativeTerm || literal, following: prev)
        if picked && chinese && !literal {
            let cue = options.contextual && (left.isEmpty || left.hasSuffix(prev)) ? prev : ""
            preferenceUndo = db.prefer(text,over:rejected.isEmpty ? offered : rejected,previous:cue)
        }
        if options.compounds && pieces.count > 1 {
            for part in pieces where part.text.count > 1 && Vocabulary.allowed(part.text) {
                note(part.text, part.code, picked: false, term: Vocabulary.technical(part.text))
            }
        }
        if options.compounds && (Vocabulary.combinable(text) || text.count == 1 && chinese) {
            var merged = text, jointCode = code
            var hasSingle = text.count == 1
            for old in recent.suffix(2).reversed() {
                let single = old.text.count == 1 && old.text.first?.isHan == true
                guard (Vocabulary.combinable(old.text) || single), old.text != text else { break }
                hasSingle = hasSingle || single
                merged = old.text + merged
                jointCode = old.code + jointCode
                guard merged.count <= 12, Vocabulary.allowed(merged) else { break }
                // Separate commits may be an intentional respelling of an
                // existing phrase. Require a competing full spelling before
                // persisting a merge containing individual characters.
                if merged.count >= 3 && merged.allSatisfy(\.isHan),
                   db.matches(jointCode,previous:"").contains(where:{
                       $0.word.text != merged && $0.word.text.count == merged.count && $0.word.code == jointCode
                   }), Spelling(merged).full == jointCode {
                    note(merged,jointCode,picked:true,term:Vocabulary.technical(merged))
                    continue
                }
                if hasSingle { continue }
                if seen.count > 1200 { seen.removeAll(keepingCapacity:true) }
                seen[merged,default:0] += 1
                let technical = Vocabulary.technical(merged) && merged.count <= 9
                if technical || seen[merged,default:0] >= 2 {
                    note(merged, jointCode, picked:false, term:true)
                }
            }
        }
        recent = Array((recent + [Piece(text:text,code:code)]).suffix(2))
        lastTime = now
        remaining = text.count
    }
}
