import AppKit
import NaturalLanguage

enum Filter { case normal, radical, tone(Int) }

final class Ranker {
    let auxiliary: Auxiliary
    let spell: SpellingAid
    let contextual: ContextScorer
    var surrounding = Surroundings()
    var replacements: [String:String] = [:]
    let db: Lexicon
    var options: Options
    var cloud = CloudWords.Index()
    private var previousToken = ""
    private var tails: [(String,Spelling,Bool)] = []
    func endComposition() { surrounding = Surroundings(); contextual.reset() }
    func resetContext() { endComposition(); previousToken = ""; tails.removeAll() }
    var domains: [String:[Choice]] = [:]
    var known: Set<String> = []
    var english: [String:String] = [:]
    private let grammar = PhraseGrammar()
    private let conversation = Conversation()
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

    func lookup(_ raw: String, previous: String, limit: Int = 20, filter: Filter = .normal, allowRepair: Bool = true) -> [Choice] {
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
        var passiveDefaults = Set<String>()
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
                    if code != w.code && hit.source == 2 { preferenceKeys.insert(code) }
                }
                let days = max(0,time - w.updated) / 86400
                let frequency = min(18,log2(1+Double(w.uses))*4)
                let deliberate = min(14,Double(w.picks)*6)
                let familiar = hit.pairs >= 2 || (hit.pairs > 0 && (w.picks > 0 || w.kind == 2))
                if w.kind == 0 && w.picks == 0 && !w.pinned && hit.source != 3 && !(useContext && familiar) {
                    passiveDefaults.insert(w.text)
                }
                let pairBonus = useContext && familiar ? 33 + min(15,Double(hit.pairs)*5) : 0
                let decay = exp(-days/45.0)
                let isShort = hit.source == 0 && code.count < 4
                // Repeated words should beat the generic first candidate on
                // initials. Retain the discount when the input is full pinyin.
                let weakShortcut = isShort && (w.uses < 2 || spelled || !w.text.allSatisfy(\.isHan))
                var priority = (weakShortcut ? 79.0 : 96.0) + decay * (14 + frequency + deliberate) + pairBonus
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
                tails = db.continuations(after:previous).map { ($0.text,Spelling($0.text),$0.tentative) }
            }
            if useContext && raw == letters && !previous.isEmpty {
                for (suffix,form,tentative) in tails {
                    if form.full == code || (code.count >= 2 && form.short == code) {
                        // Cutting a prefix off a once-observed sentence is
                        // weaker evidence than actively choosing the suffix.
                        pool.append(Choice(text:suffix,origin:.learned,score:tentative ? 98:138))
                    } else if code.count >= 2 && (form.full.hasPrefix(code) || form.short.hasPrefix(code)) {
                        pool.append(Choice(text:suffix,origin:.completion,score:98))
                    }
                }
            }
            if raw == letters && (code.count >= 3 || (code.count >= 2 && !previous.isEmpty)) {
                var seen = Set<String>()
                for hit in db.matches(code,previous:useContext ? previous : "",prefix:true) {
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
        if chineseInput && !context.isEmpty {
            pool += contextual.ranked(code:code,in:context,readings:exact,dictionary:spell,db:db,useLinks:options.sentences)
        }
        if useContext && chineseInput, let phrase = contextual.phrases[code] {
            pool.append(Choice(text:phrase,origin:.context,score:128))
        }
        let syllables = preedit.split { $0 == " " || $0 == "'" }.map {
            $0.contains("ü") ? Spelling.normalize(String($0)) : String($0)
        }
        let initials = Set(syllables.indices.filter { i in
            let part = syllables[i]
            return (part.count == 1 && !"aeo".contains(part)) || ["zh","ch","sh"].contains(part)
        })
        let partial = chineseInput && !spelled && !initials.isEmpty && syllables.count-initials.count >= 2 &&
            syllables.joined() == code && english[code] == nil
        var verified = Set<String>()
        if useContext && chineseInput && !spelled && !initials.isEmpty && english[code] == nil,
           let (text,score) = contextual.hint(code,in:context,abbreviated:true) {
            pool.append(Choice(text:text,origin:.context,score:score))
            verified.insert(text)
        }
        if partial {
            for item in abbreviatedTerms(syllables,initials:initials,previous:previous) {
                pool.append(item)
                verified.insert(item.text)
            }
        }
        var sentence = base.first
        var fixed = Set<Int>()
        if code.count >= 6 && code.count < 72 {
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
            // Prefer a complete dictionary reading to guesses assembled from
            // shorter personal words. Full personal matches still compete above.
            let complete = exact.contains { $0.word == base.first }
            let custom = options.privateMode || complete ? [:] : db.inlineEntries(for:codes,canonicalOnly:true)
            if aligned, let assembled = chinesePhrase(syllables,characters,custom:custom,context:context,initials:initials,fixed:&fixed) {
                pool.append(assembled)
                sentence = assembled.text
            }
        }
        let mixed = exact.isEmpty && (5...71).contains(raw.count) && raw.allSatisfy(\.isRoman)
            ? mixedPhrase(raw, spelled:spelled, context:context) : nil
        if let mixed { pool.append(mixed.choice) }
        if options.contextual && chineseInput && (spelled || partial || syllables.count >= 4), var reading = sentence {
            // Each pass sees the previous one. Independent homophones, function
            // words and personal links must not compete as separate sentences.
            var revision:Choice?
            if spelled, let choice = spell.languageChoice(reading,syllables:syllables,in:context,exact:exact,
                    singles:base,allowReconnect:sentence == base.first,fixed:fixed) {
                reading = choice.text
                revision = choice
            }
            if let choice = contextual.resolve(syllables,in:reading,context:context,dictionary:spell,fixed:fixed,
                    links:useContext && spelled && options.sentences && syllables.count >= 2 ? db.phraseLinks() : nil) {
                reading = choice.text
                revision = choice
            }
            if spelled || partial, let choice = grammar.revise(reading,syllables:syllables,
                    context:context,initials:initials,dictionary:spell,fixed:fixed) {
                revision = choice
                if partial { verified.insert(choice.text) }
            }
            if let revision {
                // A legacy first choice can accumulate many passive commits.
                // If the decoder and local context agree, keep that reading
                // ahead of passive history without modifying the saved word.
                if spelled && syllables.count >= 3 && revision.origin == .context &&
                   revision.text == base.first && !passiveDefaults.isEmpty {
                    for i in pool.indices where pool[i].origin == .learned && pool[i].score < 138 &&
                            passiveDefaults.contains(pool[i].text) {
                        pool[i].score = min(pool[i].score,revision.score-1)
                    }
                }
                pool.append(revision)
            }
        }
        var shortcuts = [Conversation.Reading]()
        if options.contextual && chineseInput && !spelled && english[code] == nil &&
            (mixed == nil || mixed?.choice.origin == .language) {
            shortcuts = conversation.readings(code,parts:syllables,initials:initials,source:sentence ?? "",
                                              fixed:fixed,left:context.left,professional:options.professional)
            // Personal choices, explicit terms and stronger context have
            // priority. Keep another complete reading near the top as well.
            let knownTerm = options.professional && domains[code] != nil
            var common = false
            if let proposed = shortcuts.first, let current = base.first,
               proposed.text != current && current.count == syllables.count && current.allSatisfy(\.isHan) {
                let sound = Spelling(current)
                common = spell.readings(sound.full).contains { $0.word == current && $0.weight >= 80000 }
            }
            for (position,reading) in shortcuts.prefix(3).enumerated() {
                let strong = reading.complete && reading.parts.count >= 4 && initials.count >= 2
                let priority:Double
                if knownTerm { priority = 102 }
                else if reading.anchored && reading.complete { priority = 145 }
                else if common || code.count <= 3 { priority = 98 }
                else { priority = strong ? 136 : 112 }
                let alternate:Double = strong && !knownTerm && !common ? 102:98
                let score = position == 0 ? priority : alternate - Double(position)/2
                pool.append(Choice(text:reading.text,origin:.context,score:score))
                verified.insert(reading.text)
            }
        }
        if !verified.isEmpty, let mixed, mixed.choice.origin == .language {
            // Do not split the last syllable of an anchored Chinese phrase
            // to manufacture a longer English word out of the remaining keys.
            pool.removeAll { $0.origin == .language && $0.text == mixed.choice.text && !chosenMixes.contains($0.text) }
        }
        if spelled && raw.contains("'") {
            // Explicit boundaries (xi'an) take precedence over a learned
            // single-syllable alias (xian). Keep Rime's partial conversions.
            pool.removeAll { item in
                item.index == nil && item.origin != .system && item.text.allSatisfy(\.isHan) && item.text.count != syllables.count
            }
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
                    if item.text == mixed?.choice.text || chineseInput && exact.isEmpty && isTechnicalWord(han) { return item }
                    if !chosenMixes.contains(item.text) { return nil }
                }
                var alternative = item
                alternative.score = min(item.score, 92)
                return alternative
            }
        }
        // Resolve a learned full spelling even when the user entered initials.
        // Only consult pairs for personal words that are actually in the pool.
        let strongContext = !context.isEmpty && pool.contains { $0.origin == .context && $0.score > 160 }
        for key in preferenceKeys {
            let bias = db.preferenceScores(key,left:context.left,now:time)
            if !bias.isEmpty {
                for i in pool.indices where pool[i].origin != .pinned && pool[i].origin != .system {
                    if let adjustment = bias[pool[i].text] {
                        // Do not let a general preference cancel a clear cue
                        // or inflate a weak homophone above a contextual match.
                        if strongContext && pool[i].score > 160 { continue }
                        pool[i].score = min(strongContext ? 160 : 179,pool[i].score + adjustment)
                    }
                }
            }
        }
        // Recent deliberate picks compete only for the actual keys used.
        // A specific preceding word beats a general habit. Leave room for
        // contextual evidence, system replacements and pinned entries.
        if !options.privateMode && preferenceKeys.contains(code) {
            let scoped = db.selection(code,matchingLeft:context.left,previous:previous)
            // Initials are reused across apps even if the previous word changed.
            let shortcut = useContext && !spelled && code.count <= 4
            if let choice = scoped ?? db.selection(code,cue:shortcut ? nil : "") {
                let freshness = exp(-max(0,time-choice.updated)/(7*86400))
                let target = scoped != nil || context.isEmpty ? 179.5 : 160.0
                for i in pool.indices where pool[i].text == choice.word && (pool[i].origin == .learned || pool[i].origin == .expression) {
                    pool[i].score += max(0,target-pool[i].score) * freshness
                }
            }
        }
        // Offer both readings even before the next word disambiguates them.
        // A typed apostrophe explicitly requests the two-syllable reading.
        if raw == "nian" || raw == "ni'an" {
            pool.append(Choice(text:"你按",origin:.base,score:raw == "ni'an" ? 179.75 : 98))
            if raw == "nian", let last = context.left.last, last.isNumber || "今去明每那这".contains(last) {
                pool.append(Choice(text:"年",origin:.context,score:176))
            }
        }
        var boundary:(text:String,display:String)?
        if options.contextual, letters.hasPrefix("nian") || letters.hasPrefix("qingnian") || letters.hasSuffix("yixiao"),
           let original = pool.max(by:{ $0.score < $1.score }),
           ![.system,.pinned,.literal,.completion].contains(original.origin),
           original.index.map({ ZCConsumed(letters,Int32($0)) == letters.count }) ?? true {
            let reading = mixed?.choice.text == original.text ? mixed?.display ?? preedit : preedit
            boundary = ContextScorer.keyPress(reading,source:original.text,in:context)
            if boundary == nil && chineseInput && !customKeys.contains(original.text) &&
               fixed.isDisjoint(with:syllables.indices.suffix(2)) {
                boundary = ContextScorer.finalParticle(syllables,source:original.text,in:context)
            }
            if let boundary {
                pool.append(Choice(text:boundary.text,origin:.context,score:171))
                verified.insert(boundary.text)
            }
        }
        var seen = Set<String>()
        var result = pool.sorted { $0.score > $1.score }.filter { seen.insert($0.text).inserted }
        if useContext && options.sentences && chineseInput && syllables.count >= 2,
           let first = result.first, first.score < 160, !customKeys.contains(first.text),
           first.origin == .base || first.origin == .context || first.origin == .language,
           first.index.map({ ZCConsumed(letters,Int32($0)) == letters.count }) ?? true {
            let parts = shortcuts.first { $0.text == first.text }?.parts ?? syllables
            if parts.joined() == code, let preferred = localChoice(first.text,parts:parts,left:context.left,
                                                                  fixed:fixed,now:time) {
                result.removeAll { $0.text == preferred }
                result.insert(Choice(text:preferred,origin:.learned,score:158),at:0)
                seen.insert(preferred)
                verified.insert(preferred)
                preedit = parts.joined(separator:" ")
            }
        }
        // A typo at the start may leave Rime with no candidates at all.
        let noReading = result.isEmpty
        if noReading { result = [Choice(text:raw,origin:.literal)] }
        // Decide after normal ranking. The uncorrected sentence remains
        // selectable and an unrelated homophone boost cannot hide a repair.
        if allowRepair && options.correction && chineseInput && !abbreviation && exact.isEmpty,
           let first = result.first,
           first.origin != .system, first.origin != .pinned, !customKeys.contains(first.text), !verified.contains(first.text),
           !options.professional || domains[code] == nil,
           !options.english || english[code]?.lowercased() != code {
            let strayLetter = !spelled && first.origin == .learned && passiveDefaults.contains(first.text) &&
                first.text.contains(where:\.isHan) && first.text.filter(\.isRoman).count == 1
            if mixed == nil && (noReading || first.text.allSatisfy(\.isHan) || strayLetter) {
                applyRepair(raw,segments:syllables,previous:previous,context:context,to:&result)
            } else if let mixed, mixed.choice.origin == .language, first.origin == .language,
                      first.text == mixed.choice.text {
                // A broken syllable may itself be an English word (e.g. tying).
                // Leave explicit English, personal and technical terms alone.
                let token = mixed.choice.text.filter(\.isRoman)
                applyRepair(raw,segments:syllables,previous:previous,context:context,englishGuess:token,to:&result)
            }
            // Preserve a complete reading, a possible English name or a
            // shortcut. Only fill a missing suggestion, never displace it.
            if (first.origin == .base || first.origin == .language || noReading),
               !result.contains(where:{ $0.correctedCode != nil }),
               let word = spell.alternateWord(raw,segments:syllables) {
                let best = repairedReading(word.code,previous:previous,length:word.word.count)?.text ?? word.word
                if !seen.contains(best) {
                    result.insert(Choice(text:best,origin:.correction,correctedCode:word.code),at:noReading ? 0 : 1)
                }
            }
        }
        // Keep both complete readings within reach instead of making the
        // user select a homophone and reassemble the rest of the sentence.
        if useContext && spelled && chineseInput && syllables.count >= 4, let first = result.first,
           first.text == base.first, first.text.count == syllables.count, first.text.allSatisfy(\.isHan),
           let second = result.dropFirst().first, second.origin == .base, second.text.count < syllables.count,
           let alternate = spell.alternateSentence(first.text,syllables:syllables,prefixes:base.dropFirst().prefix(4)),
           !seen.contains(alternate) {
            result.insert(Choice(text:alternate,origin:.context,score:98),at:1)
        }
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
        if let first=result.first {
            if let boundary, first.text == boundary.text {
                preedit = boundary.display
            } else if raw == "nian" && first.text == "你按" {
                preedit = "ni an"
            } else if let mixed, first.text == mixed.choice.text {
                preedit = mixed.display
            } else if let reading = shortcuts.first(where:{ $0.text == first.text }) {
                preedit = reading.parts.joined(separator:" ")
            } else if first.text.allSatisfy({$0.isRoman || $0.isNumber}) && first.text.lowercased() == code {
                preedit = raw
            }
        }
        if allowRepair, chineseInput, options.mathSymbols, MathSymbols.merge(code,into:&result,knownWord:spelled || english[code] != nil) {
            preedit = raw
            if code.hasPrefix("math") { more = false }
        } else if allowRepair, chineseInput, options.cloudWords, !options.privateMode,
                  code.count >= 3, english[code] == nil || abbreviation, !code.hasPrefix("math"),
                  !result.prefix(2).contains(where:{ $0.origin == .symbol }) {
            cloud.merge(code,into:&result,afterAcronym:abbreviation)
        }
        return result
    }
    private func localChoice(_ source:String, parts:[String], left:String, fixed:Set<Int>, now:Double) -> String? {
        let rules = db.inlinePreferences()
        guard !rules.isEmpty, source.count == parts.count, source.allSatisfy(\.isHan) else { return nil }
        var chars = Array(source), changed = false, i = 0
        while i+1 < parts.count {
            let before = String((left + String(chars[..<i])).suffix(8))
            var count = 1
            for n in stride(from:min(4,parts.count-i),through:2,by:-1) {
                let range = i..<(i+n)
                guard fixed.isDisjoint(with:range), let rows = rules[String(chars[range])] else { continue }
                let key = parts[range].joined()
                for p in rows where before.hasSuffix(p.cue) && abs(p.value(at:now)) >= 0.5 {
                    let word = p.weight > 0 ? p.a : p.b
                    // Explicitly typing san must still choose 三 after learning
                    // that this user normally means 四 for a bare s.
                    guard Spelling.accepts(key,for:word) else { continue }
                    chars.replaceSubrange(range,with:word)
                    changed = true
                    count = n
                    break
                }
                if count > 1 { break }
            }
            i += count
        }
        return changed ? String(chars) : nil
    }
    // Reuse the same decoder, context, personal vocabulary and homophone
    // ranking as a correctly typed sentence. Do not recurse into correction or
    // change the active composition's paging and marked text.
    private func repairedReading(_ code:String, previous:String, length:Int) -> Choice? {
        let saved = (preedit,more)
        defer { (preedit,more) = saved }
        let choices = lookup(code,previous:previous,limit:8,allowRepair:false)
        return choices.first { item in
            guard item.text.count == length, item.text.allSatisfy(\.isHan),
                  item.origin != .completion && item.origin != .system else { return false }
            if let index=item.index { return ZCConsumed(code,Int32(index)) == code.count }
            return true
        }
    }

    private func applyRepair(_ raw:String, segments:[String], previous:String, context:Surroundings,
                             englishGuess:String? = nil, to result:inout [Choice]) {
        let user = options.privateMode ? nil : db
        var hits = spell.corrections(raw,original:segments,user:user,professional:options.professional ? domains:[:],
                                    englishGuess:englishGuess)
        if englishGuess == nil || hits.contains(where: \.adjacentExtra),
           let base = result.first(where:{ $0.origin == .base && $0.index == 0 }),
           let phrase = spell.abbreviatedRepair(segments,base:base.text) {
            hits.insert(phrase,at:0)
        }
        if hits.isEmpty, englishGuess == nil, let single = spell.singleRepair(raw,user:user),
           let word = ZCChoices(single.key,0,1).first, word.count == 1, word.allSatisfy(\.isHan) {
            hits.append(SpellingFix(word:word,start:0,syllables:[single.key],display:raw,priority:single.score))
        }
        guard !hits.isEmpty, let first = result.first else { return }
        let groups = Dictionary(grouping:hits,by:\.correct)
        var tried = Set<String>()
        var candidates = [(text:String,fix:SpellingFix,score:Double)]()
        for hit in hits where tried.insert(hit.correct).inserted {
            if tried.count > 3 { break }
            let count = hit.syllables.count
            let reading = repairedReading(hit.correct,previous:previous,length:count)
            let decoded = reading?.text ?? (hit.word.count == count ? hit.word : "")
            guard decoded.count == count else { continue }
            var best:(text:String,fix:SpellingFix,score:Double)?
            var supportingSpans = Set<Range<Int>>()
            for anchor in groups[hit.correct] ?? [] {
                let start = anchor.start, end = start + anchor.word.count
                let before = String(decoded.prefix(start)), after = String(decoded.dropFirst(end))
                let joins = Surroundings(left:context.left+before,right:after+context.right)
                let key = anchor.syllables[start..<end].joined()
                let preferred = options.contextual && !options.privateMode ? contextual.hint(key,in:joins)?.0 : nil
                let agrees = decoded == before + anchor.word + after
                if agrees { supportingSpans.insert(start..<end) }
                var score = anchor.priority + (agrees ? 2 : 0)
                var text = decoded
                if let preferred, preferred.count == anchor.word.count {
                    text = before + preferred + after
                    score += 7
                } else if !agrees {
                    guard (reading?.score ?? 0) <= 100 else { continue }
                    let old = String(decoded.dropFirst(start).prefix(anchor.word.count))
                    if spell.breaksPhrase(old,replacingWith:anchor.word,left:before,right:after) { continue }
                    text = before + anchor.word + after
                }
                if score > best?.score ?? 0 { best = (text,anchor,score) }
            }
            if var best {
                let start = best.fix.start, length = best.fix.word.count
                // Overlapping dictionary phrases supporting the same reading
                // carry more evidence than a high-frequency pair by itself.
                if best.text == decoded && supportingSpans.count > 1 { best.score += 2.5 }
                if options.contextual && !options.privateMode {
                    let nearby = Surroundings(left:context.left + best.text.prefix(start),
                        right:String(best.text.dropFirst(start+length)) + context.right)
                    let word = String(best.text.dropFirst(start).prefix(length))
                    best.score += spell.joinSupport(word,in:nearby)
                }
                // A collapsed preedit leaves just the decoded prefix. It is
                // not a competing full reading of the original syllables.
                if length == 2 && first.text.count < count && segments.count >= count {
                    best.score = min(104,best.score)
                }
                candidates.append(best)
            }
        }
        candidates.sort { $0.score > $1.score }
        guard let winner = candidates.first else { return }
        let runner = candidates.dropFirst().first { $0.text != winner.text }?.score ?? 0
        var protected = first.origin == .learned && first.score >= 138 || first.origin == .expression ||
                        first.origin == .context && (first.score > 160 || winner.fix.fallback)
        // The last a in hua a or xia a is a complete spoken particle.
        // Keep the shorter repair selectable. Don't block a missing vowel
        // inside xio -> xiao, which is not a deletion of the final o.
        if first.text.count == segments.count, first.text.allSatisfy(\.isHan) {
            if segments.last == "a" && first.text.last == "啊" ||
               segments.last == "o" && first.text.last == "哦" && winner.fix.correct == raw.dropLast() {
                protected = true
            }
        }
        // A single initial can be intentional, as in "t yi jing" (他已经).
        // Keep a dictionary-backed full phrase ahead of the shorter repair.
        if winner.fix.adjacentExtra, segments.count > winner.fix.syllables.count,
           first.origin == .base || englishGuess != nil,
           let i = result.firstIndex(where:{ $0.origin == .base && $0.index == 0 }),
           result[i].text.count == segments.count {
            let word = result[i].text, spelling = Spelling(word)
            if spelling.short == String(segments.compactMap(\.first)),
               spell.readings(spelling.full).contains(where:{ $0.word == word && $0.weight >= 10000 }) {
                if i > 0 { result.insert(result.remove(at:i),at:0) }
                protected = true
            }
        }
        let whole = winner.fix.word.count == winner.text.count
        let incomplete = segments.count < winner.fix.syllables.count && first.text.count < winner.text.count &&
            !candidates.contains { $0.text == first.text }
        let confident = !protected && (incomplete ? winner.score >= 101 :
            winner.score >= 105 && (englishGuess != nil || winner.score-runner >= (whole ? 1.25 : 2)))
        let same = first.text == winner.text
        guard same || winner.score >= 99 else { return }
        // Never teach Rime's implicit repair as a shortcut for the mistyped keys.
        if same && protected { return }
        // An explicit choice of a different homophone must also learn the
        // corrected spelling, even if that choice came from the base decoder.
        let homophones = Set((groups[winner.fix.correct] ?? []).filter {
            $0.word.count == winner.text.count
        }.map(\.word))
        for i in result.indices where result[i].origin == .base && homophones.contains(result[i].text) {
            result[i].correctedCode = winner.fix.correct
        }
        if same && !confident {
            result[0].correctedCode = winner.fix.correct
            return
        }
        let position = same || confident || first.origin == .literal ? 0 : 1
        result.removeAll { $0.text == winner.text }
        let choice = Choice(text:winner.text,origin:.correction,score:winner.score,correctedCode:winner.fix.correct)
        result.insert(choice,at:position)
        if position == 0 { preedit = winner.fix.display }
        // Either of two adjacent letters can be the unintended one. Keep
        // both readings selectable and learn the spelling actually chosen.
        if winner.fix.abbreviated || (winner.fix.adjacentExtra && segments.count > winner.fix.syllables.count) {
            var shown = Set(result.map(\.text))
            let alternatives = candidates.dropFirst().filter {
                ($0.fix.adjacentExtra || $0.fix.abbreviated) && $0.score >= 99 && shown.insert($0.text).inserted
            }.map { Choice(text:$0.text,origin:.correction,score:$0.score,correctedCode:$0.fix.correct) }
            result.insert(contentsOf:alternatives,at:position+1)
        }
        if position == 0 && segments.count < winner.fix.syllables.count {
            // Keep alternative whole words selectable even when the original
            // decoder only offered a single character for the first syllable.
            var shown = Set(result.map(\.text))
            var alternatives = (groups[winner.fix.correct] ?? []).filter {
                homophones.contains($0.word) && shown.insert($0.word).inserted
            }.prefix(2).map {
                Choice(text:$0.word,origin:.correction,score:$0.priority,correctedCode:winner.fix.correct)
            }
            if let next = candidates.dropFirst().first(where: {
                $0.score >= winner.score - 2 && !shown.contains($0.text)
            }) {
                alternatives.insert(Choice(text:next.text,origin:.correction,score:next.score,
                                           correctedCode:next.fix.correct),at:0)
            }
            result.insert(contentsOf:alternatives,at:1)
        }
    }

    private func chinesePhrase(_ syllables:[String], _ characters:[Character], custom:[String:Word], context:Surroundings, initials:Set<Int>, fixed:inout Set<Int>) -> Choice? {
        // Match longest phrases first. An explicit neighboring phrase wins over
        // a word that was used often in an unrelated context.
        var output = characters
        var i = 0
        var personal = false
        var contextScore:Double = 0
        while i+1 < characters.count {
            var advance = 1
            let before = String((context.left + String(output.prefix(i))).suffix(24))
            for n in stride(from:min(10,characters.count-i), through:2, by:-1) {
                if n == characters.count { continue }
                let code = syllables[i..<(i+n)].joined()
                var next: String?
                if options.contextual && !options.privateMode {
                    let nearby = Surroundings(left:before,right:String(output.dropFirst(i+n).prefix(10))+context.right)
                    let short = !initials.isDisjoint(with:i..<(i+n))
                    if let phrase = contextual.phrases[code] { next=phrase }
                    else if let (known,score) = contextual.hint(code,in:nearby,abbreviated:short), known.count == n {
                        next = known
                        if !context.isEmpty && contextual.hint(code,in:context,abbreviated:short)?.0 == known {
                            contextScore = max(contextScore,score)
                        } else if short {
                            contextScore = max(contextScore,130)
                        }
                    }
                }
                if next == nil, let saved = custom[code], saved.text.count == n, saved.text.allSatisfy(\.isHan) {
                    let user = saved.text
                    let original = String(characters[i..<(i+n)])
                    let after = String(characters.dropFirst(i+n).prefix(2))
                    let manual = saved.pinned || saved.kind == 2
                    // Reusing 我再 alone is not a reason to change 我在看书.
                    // Ordinary competing words need a specific neighboring
                    // link. New terms still work without a dictionary entry.
                    var competing = false
                    if n <= 3 && user != original && !manual {
                        let readings = spell.readings(code).filter { $0.weight >= 500 }
                        let common = readings.contains { $0.word == user }
                        let incumbent = readings.contains { $0.word == original }
                        competing = (common && saved.kind == 0 && saved.picks == 0) ||
                                    (incumbent && (common || n == 2 && saved.picks < 2))
                    }
                    if manual || user == original || (!competing && !spell.breaksPhrase(original,replacingWith:user,
                                                               left:String(output.prefix(i).suffix(2)),right:after)) {
                        next = user
                        if manual { fixed.formUnion(i..<(i+n)) }
                        if user != original { personal = true }
                    }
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
        if contextScore > 0 { return Choice(text:String(output),origin:.context,score:contextScore) }
        return Choice(text:String(output),origin:personal ? .learned:.domain,score:108)
    }

    // Use the initials index to find the small set of possible terms, then
    // verify every typed syllable. A shortcut is never treated as a typo.
    private func abbreviatedTerms(_ parts:[String], initials:Set<Int>, previous:String) -> [Choice] {
        let key = String(parts.compactMap(\.first))
        func matches(_ word:String) -> Bool {
            guard word.count == parts.count, word.allSatisfy(\.isHan) else { return false }
            let sounds = Spelling.latin(word).split(separator:" ")
            return sounds.count == parts.count && parts.indices.allSatisfy { i in
                initials.contains(i) ? sounds[i].hasPrefix(parts[i]) : sounds[i] == parts[i]
            }
        }
        var terms = [Choice]()
        if options.professional {
            for term in domains[key] ?? [] where matches(term.text) {
                terms.append(Choice(text:term.text,origin:.domain,score:114))
            }
        }
        if !options.privateMode {
            for hit in db.matches(key,previous:previous) {
                let word = hit.word
                guard word.kind > 0 || word.pinned || word.picks > 0 || word.uses >= 3, matches(word.text) else { continue }
                let bonus = min(12,Double(word.uses+word.picks*2))
                terms.append(Choice(text:word.text,origin:word.pinned ? .pinned:.learned,score:word.pinned ? 178:116+bonus))
            }
        }
        return terms
    }

    private func isTechnicalWord(_ han:String) -> Bool {
        han.count >= 2 && (Vocabulary.technicalEndings.contains(han) || (options.professional && known.contains(han)))
    }

    // Only the Chinese portions go through Rime. Returning a choice without a
    // Rime index commits the entire input, including the literal middle span.
    private func mixedPhrase(_ raw:String, spelled:Bool, context:Surroundings, remaining:Int = 3) -> (choice:Choice,display:String)? {
        let code = raw.lowercased()
        let bytes = Array(code.utf8), typed = Array(raw.utf8), n = bytes.count
        if english[code]?.lowercased() == code || known.contains(raw) { return nil }
        // An exact mixed entry such as lambda演算 is stronger evidence than
        // decoding the Chinese tail in isolation (演算 and 盐酸 sound alike).
        if options.english, raw == code, let entry = english[code] {
            let token = entry.prefix(while:\.isRoman), han = entry.dropFirst(token.count)
            if token.count >= 3, !han.isEmpty, han.allSatisfy(\.isHan) {
                let parts = Spelling.latin(String(han))
                if token.lowercased()+parts.replacingOccurrences(of:" ",with:"") == code {
                    return (Choice(text:entry,origin:.language,score:139),token.lowercased()+" "+parts)
                }
            }
        }
        let (before,after) = spell.boundaries(bytes)
        let full = before[n]
        let upper = raw != code
        let protectChinese = !upper && (spelled || full != nil)
        // A lone vowel inside an English word (e.g. me e ting) is weak
        // evidence for Chinese. Do not relax protection elsewhere in the line.
        let weak = full?.contains(where:{ $0 == "e" || $0 == "o" }) == true
        var spans = [(start:Int,end:Int,key:String)]()
        for i in 0...(n-2) where before[i] != nil {
            if i == 0 && remaining < 3 { continue }
            if upper && !typed[..<i].elementsEqual(bytes[..<i]) { break }
            for j in (i+2)...min(n,i+24) {
                if i == 0 && j == n { continue }
                if !upper && j-i < 3 { continue }
                let key = String(decoding:bytes[i..<j],as:UTF8.self)
                if after[j] == nil || (upper && !typed[j...].elementsEqual(bytes[j...])) {
                    // A second English word needs its own Chinese boundary.
                    guard remaining > 1, !protectChinese, n-j >= 5, before[j] == nil,
                          english[key] != nil || domains[key] != nil else { continue }
                }
                if protectChinese && !weak && domains[key] == nil { continue }
                spans.append((i,j,key))
            }
        }
        guard !spans.isEmpty else { return nil }
        let personal = options.privateMode ? [:] : db.inlineWords(for:Set(spans.map(\.key)))
        typealias Match = (i:Int,j:Int,word:String,origin:Choice.Origin,quality:Int)
        var best:Match?
        var partial = [Match]()
        for (i,j,key) in spans {
            let user = personal[key].flatMap { $0.lowercased() == key ? $0 : nil }
            let domain = options.professional ? domains[key]?.first(where:{ $0.text.lowercased() == key })?.text : nil
            let general = options.english ? english[key] : nil
            guard let word = user ?? domain ?? general, word.lowercased() == key else { continue }
            let acronym = word.contains(where: \.isUppercase)
            // Preserve normal Chinese readings, especially GAN in gan jue.
            // A complete technical combination is checked again after decoding.
            if protectChinese && !(domain != nil && acronym) {
                guard weak, key.count >= 5, let split = spell.boundaries(Array(key.utf8)).before[key.count],
                      split.contains(where:{ $0 == "e" || $0 == "o" }) else { continue }
            }
            let literal = String(decoding:typed[i..<j],as:UTF8.self)
            let display = literal == key ? word : literal
            let origin:Choice.Origin = user != nil ? .learned : (domain != nil ? .domain : .language)
            var quality = min(j-i,12) + (user != nil ? 5 : 0) + (domain != nil ? 2 : 0)
            // Avoid swallowing the onset of sh/ch/zh as a plural ending.
            if j < n && bytes[j] == Character("h").asciiValue && "scz".utf8.contains(bytes[j-1]) { quality -= 3 }
            if after[j] == nil || !typed[j...].elementsEqual(bytes[j...]) {
                if j-i >= 4 || acronym { partial.append((i,j,display,origin,quality)) }
            } else if quality > (best?.quality ?? Int.min) { best = (i,j,display,origin,quality) }
        }
        func convert(_ parts:[String], left:String, right:String) -> String? {
            guard !parts.isEmpty else { return "" }
            let key = parts.joined()
            guard var han = ZCChoices(key,0,1).first, han.allSatisfy(\.isHan),
                  ZCConsumed(key,0) == key.count, spell.fullySpelled(ZCPreedit(),han:han) else { return nil }
            if options.contextual, right.first?.isRoman == true {
                // A following tool name resolves the last verb without
                // rewriting earlier characters or later English tokens.
                for (suffix,verb) in [("zhengzaiyong","正在用"),("xiangyong","想用"),("zaiyong","在用")] {
                    guard key.hasSuffix(suffix), han.count >= verb.count,
                          parts.suffix(verb.count).joined() == suffix else { continue }
                    let head = String(han.dropLast(verb.count))
                    let repeated = suffix == "zaiyong" &&
                        (["然后","接着","之后","下次","以后","待会儿","等会儿"].contains(where:(left+head).hasSuffix)
                            || ["试一次","再试","试一遍","算一遍","跑一次","重新"].contains(where:right.contains))
                    han = head + (repeated ? "再用":verb)
                    break
                }
            }
            if options.professional && left.hasSuffix("API") {
                if key == "jiekou" { return "接口" }
                if key == "fanhuizhi" { return "返回值" }
            }
            if options.contextual && !options.privateMode {
                let local = Surroundings(left:left,right:right)
                if let phrase = contextual.phrases[key] { return phrase }
                if let hint = contextual.hint(key,in:local)?.0 { return hint }
            }
            return han
        }
        guard let best else {
            for token in partial.sorted(by:{ $0.quality > $1.quality }).prefix(3) {
                let tail = String(decoding:typed[token.j...],as:UTF8.self)
                let next = Surroundings(left:token.word,right:context.right)
                guard let rest = mixedPhrase(tail,spelled:false,context:next,remaining:remaining-1),
                      let prefix = before[token.i],
                      let left = convert(prefix,left:context.left,right:token.word) else { continue }
                let literal = String(decoding:typed[token.i..<token.j],as:UTF8.self)
                let display = (prefix + [literal,rest.display]).joined(separator:" ")
                return (Choice(text:left+token.word+rest.choice.text,origin:token.origin,score:upper ? 148:132),display)
            }
            return nil
        }
        guard let prefix = before[best.i], let suffix = after[best.j] else { return nil }
        guard var right = convert(suffix,left:best.word,right:context.right),
              let left = convert(prefix,left:context.left,right:best.word+right) else { return nil }
        if protectChinese && !weak && !isTechnicalWord(left+right) {
            // Do not admit arbitrary roman syllables (e.g. GAN in 感觉).
            let apiContext = best.word == "API" && (["调用","这个","那个","该","访问","请求","测试","使用","开放","提供","接口"].contains(where:left.hasSuffix)
                || ["接口","文档","密钥","调用","请求","返回","报错","服务","地址"].contains(where:right.hasPrefix))
            guard apiContext else { return nil }
        }
        if left.hasSuffix("用") && suffix == ["xie"] { right = "写" }
        let display = (prefix + [String(decoding:typed[best.i..<best.j],as:UTF8.self)] + suffix).joined(separator:" ")
        let choice = Choice(text:left+best.word+right,origin:best.origin,score:upper ? 148 : 132)
        return (choice,display)
    }
}
