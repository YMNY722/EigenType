import AppKit
import NaturalLanguage

struct Choice {
    enum Origin { case base, correction, context, language, domain, learned, pinned, expression, completion, literal, system, radical, stroke, emoji }
    let text: String
    let origin: Origin
    var index: Int? = nil
    var score: Double = 0
    var label: String {
        switch origin {
        case .correction: return "纠错"
        case .context: return "上下文"
        case .domain: return "专业词库"
        case .pinned: return "置顶"
        case .learned: return "个人词库"
        case .expression: return "常用表达"
        case .completion: return "补全"
        case .literal: return "原文"
        case .system: return "系统短语"
        case .radical: return "拆字"
        case .stroke: return "笔画"
        case .emoji: return "表情"
        default: return ""
        }
    }
}

enum Filter { case normal, radical, tone(Int) }

final class Ranker {
    let auxiliary: Auxiliary
    let spell: SpellingAid
    let contextual: ContextScorer
    var surrounding = Surroundings()
    var replacements: [String:String] = [:]
    let db: Lexicon
    var options: Options
    private var previousToken = ""
    private var tails: [(String,Spelling)] = []
    func endComposition() { surrounding = Surroundings(); contextual.reset() }
    func resetContext() { endComposition(); previousToken = ""; tails.removeAll(); db.invalidateLinks() }
    var domains: [String:[Choice]] = [:]
    var known: Set<String> = []
    var english: [String:String] = [:]
    var preedit = ""
    var more = false

    init(db: Lexicon, resources: URL) {
        self.db = db
        auxiliary = Auxiliary(resources)
        spell = SpellingAid(resources)
        contextual = ContextScorer(resources)
        self.options = db.options()
        if let data = try? String(contentsOf: resources.appendingPathComponent("terms.txt"), encoding: .utf8) {
            for item in data.split(whereSeparator: \.isNewline) where !item.hasPrefix("#") {
                let parts = item.split(separator:"\t")
                let word = String(parts[0])
                known.insert(word)
                let form = Spelling(word)
                var codes: [String:Double] = [form.full: (word.count >= 3 || !word.contains(where: \.isHan)) ? 111 : 95]
                if form.short.count >= 2 && form.short != form.full {
                    codes[form.short] = form.short.count >= 4 ? 108 : (form.short.count == 3 ? 89 : 75)
                }
                if parts.count > 1 {
                    for token in parts[1].split(separator:" ") { codes[String(token)] = 113 }
                }
                for (code, score) in codes where !code.isEmpty {
                    domains[code,default:[]].append(Choice(text:word,origin:.domain,score:score))
                }
            }
        }
        if let data = try? String(contentsOf: resources.appendingPathComponent("english.tsv"), encoding: .utf8) {
            for line in data.split(separator:"\n") {
                let parts = line.split(separator:"\t")
                if parts.count == 2 { english[String(parts[0])] = String(parts[1]) }
            }
        }
    }

    func lookup(_ raw: String, previous: String, limit: Int = 20, filter: Filter = .normal) -> [Choice] {
        let letters = raw.lowercased()
        let code = Spelling.normalize(letters)
        guard !code.isEmpty else { return [] }
        switch filter {
        case .radical:
            more = false
            preedit = "拆字  " + raw
            return auxiliary.radicals(code).map { Choice(text:$0, origin:.radical) }
        case .tone(let n):
            let base = lookup(raw,previous:previous,limit:max(150,limit*3))
            preedit = preedit + "  ·  " + ["","一声","二声","三声","四声"][n]
            return base.filter { auxiliary.tone($0.text) == n }
        case .normal: break
        }
        if options.emoji, raw == code, code.hasPrefix("emoji") {
            let key = String(code.dropFirst(5))
            let icons = auxiliary.emoji(key,search:true)
            more = false
            preedit = key.isEmpty ? "emoji" : "emoji " + key
            return icons.map { Choice(text:$0,origin:.emoji) } + [Choice(text:raw,origin:.literal)]
        }
        if raw.first == "u", raw.count > 1, raw.dropFirst().allSatisfy({ "hspnzx".contains($0) }) {
            let strokes = String(raw.dropFirst())
            let list = auxiliary.strokes(strokes,limit:limit)
            if !list.isEmpty {
                more = list.count == limit
                preedit = Auxiliary.strokeDisplay(strokes)
                return list.map { Choice(text:$0,origin:.stroke) }
            }
        }
        let base = ZCChoices(letters,0,Int32(limit))
        preedit = ZCPreedit()
        more = base.count == limit
        var pool = [Choice]()
        for (i,t) in base.enumerated() {
            pool.append(Choice(text:t,origin:.base,index:i,score:100 - Double(i)*5))
        }
        if options.professional { pool += domains[code] ?? [] }
        if !options.privateMode && options.replacements, let phrase = replacements[raw], !phrase.isEmpty {
            pool.append(Choice(text:phrase,origin:.system,score:180))
        }
        let chineseInput = raw == code && raw.allSatisfy(\.isRoman)
        let useContext = options.contextual && !options.privateMode
        let context = useContext ? (surrounding.isEmpty ? Surroundings(left:previous) : surrounding) : Surroundings()
        let exact = chineseInput && code.count >= 3 ? spell.readings(code) : []
        let spelled = raw == letters && raw.allSatisfy { $0.isRoman || $0 == "'" }
            && (!exact.isEmpty || spell.fullySpelled(preedit,han:base.first ?? ""))
        var preferenceKeys = Set<String>()
        var customKeys = Set<String>()
        var chosenMixes = Set<String>()
        var abbreviation = false
        if options.english, let word = english[code], code.count > 1 {
            let mixed = word.contains(where: \.isHan)
            let isPinyin = !exact.isEmpty || (base.first.map { Spelling($0).full == code } ?? false)
            abbreviation = word.lowercased()==code && word.contains(where: \.isUppercase)
            let priority:Double
            if abbreviation && !isPinyin && code.count>=3 {
                priority = 123
            } else {
                priority = mixed || (code.count>=5 && !isPinyin) ? 104 : (code.count>=3 ? 91:81)
            }
            pool.append(Choice(text:word,origin:.language,score:priority))
            if abbreviation && raw == letters && word != raw && code.count>=3 {
                pool.append(Choice(text:raw,origin:.literal,score:isPinyin ? 82:98))
            }
        }
        if raw != letters || raw.contains(where: \.isNumber) {
            pool.append(Choice(text:raw,origin:.literal,score:raw != letters ? 145 : 105))
            preedit = raw
        }
        let time = Date().timeIntervalSince1970
        if !options.privateMode {
            if options.sentences && letters == raw && code.count >= 4 {
                for hit in db.combined(code,now:time).prefix(3) {
                    pool.append(Choice(text:hit.text,origin:.expression,score:hit.score))
                }
            }
            for hit in db.matches(code,previous:previous) {
                let w = hit.word
                if w.kind == 2 || hit.source == 3 || w.pinned { customKeys.insert(w.text) }
                if w.picks > 0 && spelled { chosenMixes.insert(w.text) }
                if w.picks > 0 && chineseInput && w.text.allSatisfy(\.isHan) {
                    preferenceKeys.insert(w.code)
                }
                let days = max(0,time - w.updated) / 86400
                let frequency = min(18,log2(1+Double(w.uses))*4)
                let deliberate = min(14,Double(w.picks)*6)
                let familiar = hit.pairs >= 2 || (hit.pairs > 0 && (w.picks > 0 || w.kind == 2))
                let pairBonus = useContext && familiar ? 33 + min(15,Double(hit.pairs)*5) : 0
                let decay = exp(-days/45.0)
                let isShort = hit.source == 0 && code.count < 4
                var priority = (isShort ? 79.0 : 96.0) + decay * (14 + frequency + deliberate) + pairBonus
                if w.text.allSatisfy(\.isHan) {
                    // A single default commit is weak evidence. A deliberate
                    // conversion should beat passive history for the same keys.
                    if w.picks == 0 && w.uses == 1 && w.kind == 0 { priority = min(priority,98) }
                    if w.picks > 0 && !isShort && w.text.count >= 2 {
                        priority += 16 * decay
                    }
                }
                let score = w.pinned ? 220.0 : priority
                pool.append(Choice(text:w.text,origin:w.pinned ? .pinned : (w.kind == 3 ? .expression : .learned),score:score))
            }
            if previousToken != previous {
                previousToken = previous
                tails = db.continuations(after:previous).map { ($0,Spelling($0)) }
            }
            if useContext && raw == letters && !previous.isEmpty {
                for (suffix,form) in tails {
                    if form.full == code || (code.count >= 2 && form.short == code) {
                        pool.append(Choice(text:suffix,origin:.learned,score:138))
                    } else if code.count >= 2 && (form.full.hasPrefix(code) || form.short.hasPrefix(code)) {
                        pool.append(Choice(text:suffix,origin:.completion,score:98))
                    }
                }
            }
            if raw == letters && (code.count >= 3 || (code.count >= 2 && !previous.isEmpty)) {
                var seen = Set<String>()
                for hit in db.matches(code,previous:previous,prefix:true) {
                    guard hit.pairs > 0 || code.count >= 4 || (code.count >= 3 && hit.word.kind != 0) else { continue }
                    guard seen.insert(hit.word.text).inserted else { continue }
                    let baseScore:Double = hit.pairs > 0 ? 116 : (hit.word.kind != 0 ? 98 : 92)
                    pool.append(Choice(text:hit.word.text,origin:.completion,score:baseScore-Double(seen.count)))
                    // A typed prefix that ends exactly at a learned word boundary can
                    // stand on its own. Keep the longer completion beside it.
                    if hit.source == 0 && (hit.pairs > 0 || code.count >= 4) && hit.word.kind == 3 &&
                        hit.word.text.allSatisfy(\.isHan) && code.count < hit.word.text.count {
                        let phrase = hit.word.text
                        let tokenizer = NLTokenizer(unit:.word)
                        tokenizer.setLanguage(.simplifiedChinese)
                        tokenizer.string = phrase
                        let stop = phrase.index(phrase.startIndex,offsetBy:code.count)
                        if tokenizer.tokenRange(at:phrase.index(before:stop)).upperBound == stop {
                            pool.append(Choice(text:String(phrase[..<stop]),origin:.expression,
                                               score:hit.pairs > 0 ? 130:109))
                        }
                    }
                    if seen.count >= 2 { break }
                }
            }
        }
        var repairs = [SpellingFix]()
        if chineseInput && !context.isEmpty {
            pool += contextual.ranked(code:code,in:context,readings:exact,dictionary:spell,db:db)
        }
        if useContext && chineseInput, let phrase = contextual.phrases[code] {
            pool.append(Choice(text:phrase,origin:.context,score:128))
        }
        if options.correction && chineseInput && !abbreviation && !pool.contains(where:{ $0.score >= 112 }) {
            let segments=preedit.split(separator:" ").map(String.init)
            let personal=options.privateMode ? nil:db
            let terms=options.professional ? domains:[:]
            repairs=spell.corrections(raw,original:segments,exact:exact,user:personal,
                                      prior:context.left,professional:terms)
            if repairs.isEmpty && exact.isEmpty && spell.suspiciousTail(segments),
               let ending=repairEnding(segments,personal:personal,terms:terms) { repairs=[ending] }
            let native = repairs.contains { $0.word == base.first }
            for fix in repairs.prefix(3) {
                var score=native ? min(94,fix.priority) : fix.priority
                if let preferred = contextual.hint(fix.correct.replacingOccurrences(of:" ",with:""),in:context),
                   preferred.0==fix.word { score = max(115,score+9) }
                if fix.word != base.first {
                    pool.append(Choice(text:fix.word,origin:.correction,score:score))
                }
            }
        }
        let syllables = preedit.split(separator:" ").map(String.init)
        var sentence = base.first
        if code.count >= 6 && code.count < 72 && !letters.contains("'") {
            let characters = Array(base.first ?? "")
            let aligned = characters.count == syllables.count && syllables.count >= 3 &&
                syllables.count <= 22 && characters.allSatisfy(\.isHan)
            var codes = Set<String>()
            if aligned {
                for i in 0..<(syllables.count-1) {
                    var part = syllables[i]
                    for j in (i+1)..<min(i+10,syllables.count) {
                        part += syllables[j]
                        if part.count >= 4 && part != letters { codes.insert(part) }
                    }
                }
            }
            for length in 3...min(20,letters.count-2) {
                codes.insert(String(letters.prefix(length)))
                codes.insert(String(letters.suffix(length)))
            }
            let custom = options.privateMode ? [:] : db.inlineWords(for:codes)
            if aligned, let assembled = chinesePhrase(syllables,characters,custom:custom,context:context) {
                pool.append(assembled)
                sentence = assembled.text
            }
            if (!spelled || exact.isEmpty), var mixed = mixedPhrase(letters,custom:custom) {
                if raw != letters && mixed.text.contains(where:{ $0.isHan }) { mixed.score = 147 }
                pool.append(mixed)
            }
        }
        if useContext && chineseInput && spelled, let sentence,
           let choice = spell.languageChoice(sentence,syllables:syllables,in:context,exact:exact,singles:base) {
            pool.append(choice)
        }
        if useContext && chineseInput && spelled, let sentence,
           let revised = contextual.resolve(syllables,in:sentence,context:context,
                links:options.sentences && syllables.count >= 2 ? db.phraseLinks() : nil) {
            pool.append(revised)
        }
        if spelled {
            // Apply the same rule to generated, memorized and contextual results.
            // A known acronym alone is not evidence for breaking a Chinese word.
            pool = pool.compactMap { item in
                guard item.origin != .system, item.origin != .pinned, !customKeys.contains(item.text),
                      item.text.contains(where: \.isRoman) else { return item }
                let han = item.text.filter(\.isHan)
                if !han.isEmpty {
                    // Keep natural technical combinations such as GAN模型 when
                    // there is no dictionary word for the complete spelling.
                    if chineseInput && exact.isEmpty && isTechnicalWord(han) { return item }
                    if !chosenMixes.contains(item.text) { return nil }
                }
                var alternative = item
                alternative.score = min(item.score, 92)
                return alternative
            }
        }
        // Resolve a learned full spelling even when the user entered initials.
        // Only consult pairs for personal words that are actually in the pool.
        for key in preferenceKeys {
            let bias = db.preferenceScores(key,left:context.left,now:time)
            if !bias.isEmpty {
                for i in pool.indices where pool[i].origin != .pinned && pool[i].origin != .system {
                    if let adjustment = bias[pool[i].text] {
                        pool[i].score = min(179,pool[i].score + adjustment)
                    }
                }
            }
        }
        var seen = Set<String>()
        var result = pool.sorted { $0.score > $1.score }.filter { seen.insert($0.text).inserted }
        // Put a matching emoji on the first page without replacing the
        // default conversion or changing how much pinyin that conversion uses.
        if options.emoji, chineseInput, code.count >= 2, let first = result.first {
            let icons = auxiliary.emoji(code,preferred:first.text).filter { !seen.contains($0) }
            if let icon = icons.first {
                result.insert(Choice(text:icon,origin:.emoji),at:min(2,result.count))
                if icons.count > 1 {
                    result.insert(contentsOf:icons.dropFirst().prefix(3).map { Choice(text:$0,origin:.emoji) },at:min(5,result.count))
                }
            }
        }
        if result.isEmpty { result = [Choice(text:raw,origin:.literal)] }
        if let first=result.first {
            if first.origin == .correction, let fix=repairs.first(where:{$0.word==first.text}) {
                preedit = fix.display
            } else if first.text.allSatisfy({$0.isRoman || $0.isNumber}) && first.text.lowercased() == code {
                preedit = raw
            }
        }
        return result
    }
    /// When a longer sentence has an error in its last word, decode the fixed
    /// sentence again so earlier syllables can benefit from the repaired ending.
    private func repairEnding(_ parts:[String],personal:Lexicon?,terms:[String:[Choice]]) -> SpellingFix? {
        guard parts.count<=22 else { return nil }
        for split in max(1,parts.count-5)...(parts.count-3) {
            let tail=Array(parts[split...]), key=tail.joined()
            guard key.count>=5 else {continue}
            let opts=spell.corrections(key,original:tail,exact:spell.readings(key),
                user:personal,prior:"",professional:terms)
            guard let top=opts.first,top.priority>100 else {continue}
            let start=parts.prefix(split)
            let corrected=start.joined()+top.correct.replacingOccurrences(of:" ",with:"")
            guard let full=ZCChoices(corrected,0,1).first,full.count==split+top.word.count,full.allSatisfy(\.isHan),
                  ZCConsumed(corrected,0)==corrected.count else {continue}
            let word=String(full.prefix(split))+top.word
            return SpellingFix(word:word,display:start.joined(separator:" ")+" "+top.display,
                correct:start.joined(separator:" ")+" "+top.correct,priority:top.priority-1)
        }
        return nil
    }

    private func chinesePhrase(_ syllables:[String], _ characters:[Character], custom:[String:String], context:Surroundings) -> Choice? {
        // Match longest phrases first. An explicit neighboring phrase wins over
        // a word that was used often in an unrelated context.
        var output = characters
        var i = 0
        var personal = false
        while i+1 < characters.count {
            var advance = 1
            let before = String((context.left + String(output.prefix(i))).suffix(24))
            for n in stride(from:min(10,characters.count-i), through:2, by:-1) {
                if n == characters.count { continue }
                let code = syllables[i..<(i+n)].joined()
                var next: String?
                if options.contextual && !options.privateMode {
                    let nearby = Surroundings(left:before,right:String(output.dropFirst(i+n).prefix(10))+context.right)
                    if let phrase = contextual.phrases[code] { next=phrase }
                    else if let (known,_) = contextual.hint(code,in:nearby) { next = known }
                }
                if next == nil, let user = custom[code], user.count == n, user.allSatisfy(\.isHan) {
                    next = user; personal = true
                }
                if next == nil && options.professional && n >= 3 {
                    next = domains[code]?.first(where:{ $0.score >= 100 && $0.text.count == n && $0.text.allSatisfy(\.isHan) })?.text
                }
                guard let word = next, word.count == n else { continue }
                output.replaceSubrange(i..<(i+n),with:word)
                advance = n; break
            }
            i += advance
        }
        guard output != characters else { return nil }
        return Choice(text:String(output),origin:personal ? .learned:.domain,score:108)
    }

    private func isTechnicalWord(_ han:String) -> Bool {
        han.count >= 2 && (Vocabulary.technicalEndings.contains(han) || (options.professional && known.contains(han)))
    }

    private func mixedPhrase(_ key: String,custom:[String:String]) -> Choice? {
        let chars = Array(key)
        guard chars.count >= 6 else { return nil }
        for n in stride(from: min(20,chars.count - 2), through: 3, by: -1) {
            let first = String(chars.prefix(n))
            let last = String(chars.suffix(n))
            for (abbreviation,startsWith) in [(first,true),(last,false)] {
                let userTerm = custom[abbreviation].flatMap { word -> String? in
                    word.first?.isRoman == true && word.contains(where: \.isUppercase) && !word.contains(where: \.isHan) ? word : nil
                }
                let builtIn = options.professional ? domains[abbreviation]?.first(where:{
                    $0.score > 100 && $0.text.first?.isRoman == true && $0.text.contains(where: \.isUppercase)
                })?.text : nil
                guard let technical = userTerm ?? builtIn else { continue }
                let pinyin = startsWith ? String(chars.dropFirst(n)) : String(chars.dropLast(n))
                if let han = ZCChoices(pinyin,0,1).first, han.allSatisfy(\.isHan), ZCConsumed(pinyin,0) == pinyin.count,
                   Spelling(han).full == pinyin {
                    let name = startsWith ? technical + han : han + technical
                    return Choice(text:name,origin:userTerm == nil ? .domain:.learned,score:isTechnicalWord(han) ? 114:109)
                }
            }
        }
        return nil
    }
}
