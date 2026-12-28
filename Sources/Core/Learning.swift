import Foundation

struct Piece {
    let text: String
    let code: String
    // A segment can be clicked even when the final segment uses Space.
    var selected: Bool? = nil
    // Preserve the original keys for editing, never use a repaired typo as an alias.
    var correctedCode: String? = nil
    var learningCode: String { correctedCode ?? code }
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
    private var lastTime: TimeInterval = 0
    private var remaining = 0
    private typealias Conversion = (text:String,previous:String,keys:String)
    private var erasedWord: Conversion?
    private var committed: Conversion?
    private let identifyMistake: ((String,String) -> SpellingHabit?)?
    private var habitUndo: SpellingHabit?
    private var pendingAdded = Set<String>()
    private var preferenceUndo = [Lexicon.Preference]()
    private var changes = [Lexicon.Change]()
    var lastCounted:Set<String> { Set(changes.map { $0.text }).union(pendingAdded) }
    var editableCount:Int { now - lastTime < 12 ? remaining : 0 }
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    var previous: String { now - lastTime < 12 ? recent.last?.text ?? "" : "" }
    init(_ db: Lexicon, identifyMistake: ((String,String) -> SpellingHabit?)? = nil) {
        self.db = db
        self.identifyMistake = identifyMistake
    }
    func boundary() {
        recent.removeAll(); changes.removeAll(); preferenceUndo.removeAll()
        pendingAdded.removeAll(); committed = nil; erasedWord = nil; habitUndo = nil
        remaining = 0; lastTime = 0
    }
    func forgetTransient() { boundary(); db.pendingWords.removeAll() }
    private func repeated(_ word:String) -> Bool {
        if db.pendingWords.count >= 1200 { db.pendingWords.removeAll(keepingCapacity:true) }
        if !db.pendingWords.insert(word).inserted { return true }
        pendingAdded.insert(word)
        return false
    }
    // Retract the last conversion on the first edit, even when only its
    // suffix changes. Keep the old text briefly for comparing a replacement.
    func erased() {
        guard editableCount > 0 else { boundary(); return }
        remaining -= 1
        recent.removeAll()
        guard let last = committed else { return }
        committed = nil
        erasedWord = last
        if let habitUndo { db.undoHabit(habitUndo); self.habitUndo = nil }
        for change in changes.reversed() { db.undo(change) }
        db.savePreferences(preferenceUndo)
        db.pendingWords.subtract(pendingAdded)
        changes.removeAll(); preferenceUndo.removeAll(); pendingAdded.removeAll()
    }

    // A long message is not a vocabulary entry. Keep only a local contrast
    // the user actively resolved, anchored by two *typed* characters. Both
    // sides must be possible for the same keys, including mixed initials.
    private func contrast(_ chosen:String, insteadOf other:String, keys:String) -> [Lexicon.Preference] {
        guard chosen.count >= 6, chosen.count == other.count, chosen != other,
              chosen.allSatisfy(\.isHan), other.allSatisfy(\.isHan) else { return [] }
        let a = Array(chosen), b = Array(other)
        let changed = a.indices.filter { a[$0] != b[$0] }
        guard var start = changed.first, let last = changed.last, start >= 2, last-start < 4 else { return [] }
        var end = last+1
        if end == start+1 {
            let after = String(a[end...].prefix(2))
            if ["一下","一遍","一次","一点","一眼"].contains(after) { end += 2 }
            else if end < a.count && !"吗了呢吧啊".contains(a[end]) { end += 1 }
            else if start > 2 { start -= 1 }
            else { return [] }
        }
        let word = String(a[start..<end]), rejected = String(b[start..<end])
        let cue = String(a[start-2..<start])
        let selected = Spelling(word), alternate = Spelling(rejected)
        guard selected.short == alternate.short,
              Spelling.accepts(keys,for:chosen), Spelling.accepts(keys,for:other) else { return [] }
        let code = selected.full == alternate.full ? selected.full : selected.short
        return db.prefer(word,over:rejected,previous:cue,typed:code,scoped:true)
    }

    func record(_ pieces: [Piece], explicit: Bool, options: Options, isDomain: Bool = false, literal: Bool = false, left:String = "", offered:String = "", editedFrom:String? = nil) {
        var text = pieces.map(\.text).joined()
        var code = pieces.map(\.learningCode).joined()
        guard !options.privateMode, options.learning else { boundary(); return }
        if now - lastTime >= 12 { boundary() }
        let keys = pieces.map(\.code).joined()
        // Explicitly choosing a repair and retyping a misspelling are evidence.
        // A default conversion, a homophone change or Delete alone is not.
        var habit: SpellingHabit?
        if options.correction, !literal, text.allSatisfy(\.isHan), let identifyMistake {
            if let part = pieces.first(where:{ $0.correctedCode != nil && ($0.selected ?? explicit) }) {
                habit = identifyMistake(part.code,part.learningCode)
            } else if editedFrom != nil || erasedWord != nil, keys == code, Spelling(text).full == code {
                if let editedFrom { habit = identifyMistake(editedFrom,code) }
                if habit == nil, let prior = erasedWord {
                    let kept = String(prior.text.prefix(remaining))
                    if kept.isEmpty || left.hasSuffix(kept) {
                        habit = identifyMistake(prior.keys,Spelling(kept).full + code)
                    }
                }
            }
        }
        func rememberConversion(_ previous:String) {
            committed = (text,previous,keys)
            remaining = pieces.reduce(0) { $0 + $1.text.count }
            lastTime = now
            habitUndo = habit
            if let habit { db.recordHabit(habit) }
        }
        func note(_ entry: String, _ key: String, picked: Bool, term: Bool, following: String = "", cue: String? = nil) {
            if let change = db.learn(entry,typed:key,explicit:picked,term:term,previous:following,choiceCue:cue) {
                changes.append(change)
            }
        }
        func noteSegments(restricted:Bool) {
            for (i,part) in pieces.enumerated() where part.text.count > 1 && Vocabulary.allowed(part.text) {
                if restricted && (part.text.count > 8 || !part.text.allSatisfy(\.isHan)
                    || Vocabulary.functionWords.contains(part.text)) { continue }
                let picked = part.selected ?? (i < pieces.count-1 || explicit)
                note(part.text,part.learningCode,picked:picked,term:Vocabulary.technical(part.text),cue:picked ? "" : nil)
            }
        }
        // If a complete sentence is not eligible, keep the shorter Chinese
        // segments the user deliberately converted, never the entire message.
        let blocked = text.count >= 6 && !isDomain && text.allSatisfy(\.isHan) &&
            (Vocabulary.functionWords.contains { $0.count > 1 && text.hasPrefix($0) }
             || text.contains { "吗呢了".contains($0) } || text.hasPrefix("请"))
        if blocked || !Vocabulary.allowed(text) {
            boundary()
            if options.sentences && options.contextual && !literal && (explicit || pieces.contains { $0.selected == true }) {
                preferenceUndo = contrast(text,insteadOf:offered,keys:code)
            }
            // A long sentence can teach a syllable without saving the sentence.
            if options.compounds, !literal, pieces.count > 1 { noteSegments(restricted:true) }
            if habit != nil || !changes.isEmpty || (!literal && text.allSatisfy(\.isHan)) {
                rememberConversion("")
            }
            return
        }
        var prev = previous
        var rejected = ""
        if remaining == 0, !literal, let erasedWord, Lexicon.comparisonKey(text,erasedWord.text,typed:code) != nil {
            rejected = erasedWord.text; prev = erasedWord.previous
        }
        // Backspacing an incorrect suffix and typing its homophone is one
        // deliberate correction. Never learn text copied from the host.
        if options.compounds && !literal, let prior = erasedWord, remaining > 0, prior.text.count <= 12,
           remaining + text.count == prior.text.count, prior.text.allSatisfy(\.isHan), text.allSatisfy(\.isHan) {
            let kept = String(prior.text.prefix(remaining))
            let replacement = kept + text
            if left.hasSuffix(kept), replacement != prior.text {
                let spelling = Spelling(replacement).full
                if spelling == Spelling(prior.text).full {
                    text = replacement; code = spelling; prev = prior.previous
                    rejected = prior.text
                }
            }
        }
        changes.removeAll()
        preferenceUndo.removeAll()
        pendingAdded.removeAll()
        erasedWord = nil
        if !options.compounds && (literal || pieces.count > 1) { boundary(); return }
        rememberConversion(prev)
        let chinese = text.allSatisfy(\.isHan)
        let nativeTerm = isDomain || Vocabulary.technical(text) || pieces.count > 1
        let picked = !rejected.isEmpty || explicit || pieces.count > 1
        let deliberate = picked && chinese && !literal
        // A new inferred phrase or an unrecognized literal is weaker evidence
        // than a click. Require a second, non-retracted use before saving it.
        let inferred = !picked && !nativeTerm && (text.count >= 4 || pieces.first?.correctedCode != nil)
        if (literal && !isDomain || inferred) && db.get(text) == nil && !repeated(text) {
            recent.removeAll()
            return
        }
        let cue = options.contextual && prev.count <= 8 && prev.allSatisfy(\.isHan)
            && (left.isEmpty || left.hasSuffix(prev)) ? prev : ""
        note(text,code,picked:picked,term:nativeTerm || literal,following:prev,cue:deliberate ? cue : nil)
        if deliberate {
            preferenceUndo = db.prefer(text,over:rejected.isEmpty ? offered : rejected,previous:cue,typed:code)
            if options.sentences && options.contextual {
                preferenceUndo += contrast(text,insteadOf:rejected.isEmpty ? offered : rejected,keys:code)
            }
        }
        if options.compounds && pieces.count > 1 {
            noteSegments(restricted:false)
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
                // An existing competing spelling is strong enough to learn
                // immediately. Otherwise require repetition or a technical term.
                if merged.count >= 3 && merged.allSatisfy(\.isHan),
                   db.matches(jointCode,previous:"").contains(where:{
                       $0.word.text != merged && $0.word.text.count == merged.count && $0.word.code == jointCode
                   }), Spelling(merged).full == jointCode {
                    note(merged,jointCode,picked:true,term:Vocabulary.technical(merged))
                    continue
                }
                // Repeated split conversions can also form a two-character
                // term, even if no competing homophone has been recorded yet.
                if hasSingle && (!merged.allSatisfy(\.isHan) || Vocabulary.functionWords.contains(merged)) { continue }
                let technical = Vocabulary.technical(merged) && merged.count <= 9
                if technical || repeated(merged) {
                    note(merged, jointCode, picked:false, term:true)
                }
            }
        }
        recent = Array((recent + [Piece(text:text,code:code)]).suffix(2))
    }
}
