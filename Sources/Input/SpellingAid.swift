import Foundation
import SQLite3

/// Visible separators exist only in marked text. IMK takes an offset in UTF-16,
/// whereas the controller edits the original, unspaced keystrokes.
struct MarkedPinyin {
    let text:String
    let caret:Int
    init(prefix:String,raw:String,spelling:String,at offset:Int) {
        let marked = spelling.components(separatedBy:"  ·  ").first ?? raw
        let compact = marked.filter { $0 != " " }
        let valid = compact.count == raw.count && zip(raw,compact).allSatisfy { a,b in
            a == b || a == "v" && (b == "ü" || b == "u")
        }
        let body = valid ? marked : raw
        if offset >= raw.count {
            text = prefix+body
            caret = text.utf16.count
        } else {
            var n = 0, pos = 0
            for c in body {
                if c != " " && n >= offset { break }
                pos += c.utf16.count
                if c != " " { n += 1 }
            }
            text = prefix+body
            caret = prefix.utf16.count+pos
        }
    }
}

struct Reading {
    let code:String
    let word:String
    let weight:Int
}

struct SpellingFix {
    let word:String             // dictionary anchor inside the sentence
    let start:Int
    let syllables:[String]
    let display:String
    let priority:Double
    var correct:String { syllables.joined() }
}

final class SpellingAid {
    private var db:OpaquePointer?
    private var syllables = Set<String>()
    private var variants = [String:[(String,Int)]]()
    private let copy = unsafeBitCast(-1,to:sqlite3_destructor_type.self)
    private struct Edit {
        let parts:[String]
        let position:Int
        let typed:String
        let penalty:Int
        let broken:Bool
        var habit:SpellingHabit { SpellingHabit(typed:typed,intended:parts[position]) }
        var display:String {
            var original = parts
            original[position] = typed
            return original.joined(separator:" ")
        }
    }

    init(_ resources:URL) {
        let file = resources.appendingPathComponent("phonetics.db")
        sqlite3_open_v2(file.path,&db,SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX,nil)
        if let data = try? String(contentsOf:resources.appendingPathComponent("spellings.tsv"),encoding:.utf8) {
            let rows = data.split(separator:"\n")
            if let first = rows.first { syllables = Set(first.split(separator:" ").map(String.init)) }
            for row in rows.dropFirst() {
                let row = row.split(separator:"\t")
                if row.count == 3, let cost=Int(row[2]) {
                    variants[String(row[0]),default:[]].append((String(row[1]),cost))
                }
            }
        }
    }
    deinit { sqlite3_close(db) }

    private func query(_ sql:String, keys:[String]) -> [Reading] {
        var p:OpaquePointer?
        guard !keys.isEmpty,sqlite3_prepare_v2(db,sql,-1,&p,nil)==SQLITE_OK else { return [] }
        defer { sqlite3_finalize(p) }
        for (i,key) in keys.enumerated() { sqlite3_bind_text(p,Int32(i+1),key,-1,copy) }
        var result = [Reading]()
        while sqlite3_step(p)==SQLITE_ROW {
            result.append(Reading(code:String(cString:sqlite3_column_text(p,0)),
                                  word:String(cString:sqlite3_column_text(p,1)),weight:Int(sqlite3_column_int(p,2))))
        }
        return result
    }
    private func marks(_ count:Int) -> String { Array(repeating:"?",count:count).joined(separator:",") }
    // Rime also accepts initials. A complete reading must account for every
    // syllable, so codes like nba and llmmoxing still allow abbreviations.
    func fullySpelled(_ preedit:String, han:String) -> Bool {
        let parts = preedit.split { $0 == " " || $0 == "'" }
        return !parts.isEmpty && parts.count == han.count && han.allSatisfy(\.isHan)
            && parts.allSatisfy { syllables.contains(Spelling.normalize(String($0))) }
    }
    func readings(_ code:String) -> [Reading] {
        query("SELECT code,word,weight FROM sound WHERE code=? ORDER BY weight DESC LIMIT 15",keys:[code])
    }
    func after(_ left:String, code:String) -> [Reading] {
        guard !left.isEmpty else { return [] }
        let suffixes = (1...min(5,left.count)).map {String(left.suffix($0))}
        return query("SELECT leftPart,rightPart,weight FROM context WHERE code=? AND leftPart IN (\(marks(suffixes.count)))",keys:[code]+suffixes)
    }

    private func boundaryGrams(_ a:String, _ b:String) -> [String] {
        guard let last = a.last, let first = b.first, last.isHan, first.isHan else { return [] }
        var result = [String(last)+String(first)]
        if a.count >= 2 { result.append(String(a.suffix(2))+String(first)) }
        if b.count >= 2 { result.append(String(last)+String(b.prefix(2))) }
        return result
    }

    // Compare only the joins changed by the substitution. A word's own
    // frequency says nothing about whether it fits its neighbors.
    func breaksPhrase(_ original:String, replacingWith word:String, left:String, right:String) -> Bool {
        let old = boundaryGrams(left,original) + boundaryGrams(original,right)
        let new = boundaryGrams(left,word) + boundaryGrams(word,right)
        let keys = Array(Set(old + new))
        let rows = query("SELECT gram,'',gain FROM grams WHERE gram IN (\(marks(keys.count)))",keys:keys)
        let gains = Dictionary(uniqueKeysWithValues:rows.map { ($0.code,$0.weight) })
        let lost = old.reduce(0) { $0 + (gains[$1] ?? 0) } - new.reduce(0) { $0 + (gains[$1] ?? 0) }
        return lost >= 100
    }

    func joinSupport(_ word:String, in context:Surroundings) -> Double {
        let keys = boundaryGrams(context.left,word) + boundaryGrams(word,context.right)
        guard !keys.isEmpty else { return 0 }
        let grams = query("SELECT gram,'',gain FROM grams WHERE gram IN (\(marks(keys.count)))",keys:keys)
        return min(3,Double(grams.reduce(0) { $0 + $1.weight })/100)
    }

    // Estimate the gain over a shorter history at each word boundary.
    // Keep the decoder's internal word frequencies as the prior. Only the
    // two- and three-character windows crossing the boundary add evidence.
    func languageChoice(_ source:String, syllables:[String], in context:Surroundings,
                        exact:[Reading], singles:[String]) -> Choice? {
        let chars = Array(source), n = chars.count
        guard n == syllables.count, (1...18).contains(n), chars.allSatisfy(\.isHan),
              n > 2 || !context.isEmpty else { return nil }
        let left = String(context.left.suffix(2)), right = String(context.right.prefix(2))
        var alternatives = [String:[String]]()
        if n > 2 {
            // Look up all ambiguous two-syllable spans in a single query.
            let codes = Set((1..<n).map { syllables[$0-1]+syllables[$0] })
            let words = query("SELECT code,word,weight FROM sound WHERE code IN (\(marks(codes.count))) AND length(word)=2 AND weight>=500 ORDER BY weight DESC",keys:Array(codes))
            for r in words { alternatives[r.code,default:[]].append(r.word) }
        }
        struct Span {
            let range:Range<Int>
            let words:[String]
            let windows:[[String]]
        }
        var spans = [Span](), keys = Set<String>()
        func add(_ range:Range<Int>, _ options:[String]) {
            let original = String(chars[range])
            let words = [original] + options.filter { $0.count == range.count && $0 != original }.prefix(6)
            guard words.count > 1 else { return }
            let before = String((left + String(chars[..<range.lowerBound])).suffix(2))
            let after = String((String(chars[range.upperBound...]) + right).prefix(2))
            let windows = words.map { boundaryGrams(before,$0) + boundaryGrams($0,after) }
            for grams in windows { keys.formUnion(grams) }
            spans.append(Span(range:range,words:words,windows:windows))
        }
        if !context.isEmpty {
            add(0..<n,n == 1 ? singles.filter { $0.first?.isHan == true } : exact.map(\.word))
        }
        for i in 1..<n {
            guard let options = alternatives[syllables[i-1]+syllables[i]],
                  options.contains(String(chars[i-1...i])) else { continue }
            add((i-1)..<(i+1),options)
        }
        guard !keys.isEmpty else { return nil }
        let rows = query("SELECT gram,'',gain FROM grams WHERE gram IN (\(marks(keys.count)))",keys:Array(keys))
        let gains = Dictionary(uniqueKeysWithValues:rows.map { ($0.code,Double($0.weight)/100) })
        var best:Choice?
        for span in spans {
            let scores = span.windows.map { grams in grams.reduce(0.0) { $0 + (gains[$1] ?? 0) } }
            guard let winner = scores.indices.max(by:{scores[$0]<scores[$1]}) else { continue }
            let runner = scores.indices.filter{$0 != winner}.map{ scores[$0] }.max() ?? 0
            let margin = scores[winner] - runner
            // Avoid replacing a fluent phrase on the strength of one weak bigram.
            guard scores[winner] >= 1.5, margin >= (n > 2 ? 1.6 : 0.85),
                  span.windows[winner].contains(where:{ $0.count == 3 && gains[$0] != nil }) ||
                    (n <= 2 && margin >= 2.6) else { continue }
            var output = chars
            output.replaceSubrange(span.range,with:span.words[winner])
            // A distinctive three-character join with existing text is
            // stronger evidence than a recent pick from a different sentence.
            var joins = [String]()
            if span.range.lowerBound == 0 { joins += boundaryGrams(left,span.words[winner]) }
            if span.range.upperBound == n { joins += boundaryGrams(span.words[winner],right) }
            let strongJoin = margin >= 1.5 && joins.contains { $0.count == 3 && (gains[$0] ?? 0) >= 1 }
            let score = strongJoin ? 161 + min(8,margin*2) : 109 + min(18,margin*5)
            if score > best?.score ?? 0 {
                best = Choice(text:String(output),origin:.context,score:score)
            }
        }
        return best
    }

    // Valid Chinese on either side of an edit or a literal English word.
    func boundaries(_ keys:[UInt8]) -> (before:[[String]?],after:[[String]?]) {
        let n = keys.count
        var before = [[String]?](repeating:nil,count:n+1)
        var after = before
        before[0]=[]; after[n]=[]
        for i in 0..<n where before[i] != nil {
            for j in (i+1)...min(n,i+6) {
                let word=String(decoding:keys[i..<j],as:UTF8.self)
                if syllables.contains(word), let earlier=before[i],
                   earlier.count+1 < (before[j]?.count ?? Int.max) { before[j]=earlier+[word] }
            }
        }
        for i in stride(from:n-1,through:0,by:-1) {
            for j in (i+1)...min(n,i+6) where after[j] != nil {
                let word=String(decoding:keys[i..<j],as:UTF8.self)
                if syllables.contains(word), let later=after[j],
                   later.count+1 < (after[i]?.count ?? Int.max) { after[i]=[word]+later }
            }
        }
        return (before,after)
    }

    /// Keep each unchanged section on a valid syllable boundary. This permits
    /// a wrong letter to have split a syllable in the original decoder output.
    private func repairs(_ input:String, brokenOnly:Bool = false) -> [String:Edit] {
        let keys=Array(input.utf8), n=keys.count
        let (before,after) = boundaries(keys)
        var edits = [String:Edit]()
        for i in 0..<n {
            guard let prefix=before[i] else { continue }
            for j in (i+1)...min(n,i+7) {
                guard let suffix=after[j] else { continue }
                let typed=String(decoding:keys[i..<j],as:UTF8.self)
                guard let possible=variants[typed] else { continue }
                let broken = !syllables.contains(typed)
                if brokenOnly && (!broken || typed.count < 2) { continue }
                for (good,cost) in possible {
                    let correct = prefix+[good]+suffix
                    guard correct.count >= 2 else { continue }
                    let key=correct.joined()
                    let loss = cost + (broken ? 0:6) + (typed.count==1 ? 5:0)
                    if let old=edits[key], old.penalty < loss ||
                        (old.penalty == loss && old.parts.count <= correct.count) { continue }
                    edits[key]=Edit(parts:correct,position:prefix.count,typed:typed,penalty:loss,broken:broken)
                }
            }
        }
        return edits
    }

    func mistake(_ typed:String, _ intended:String) -> SpellingHabit? {
        guard typed != intended, (3...96).contains(typed.count), abs(typed.count-intended.count) <= 1,
              typed.allSatisfy({ $0.isRoman && $0.isLowercase }), readings(typed).isEmpty else { return nil }
        if !syllables.contains(typed), variants[typed]?.contains(where:{ $0.0 == intended }) == true {
            return SpellingHabit(typed:typed,intended:intended)
        }
        return repairs(typed,brokenOnly:true)[intended]?.habit
    }

    // A single syllable lacks a dictionary word to anchor it. Offer a weak
    // suggestion first and promote it only after repeat confirmations.
    func singleRepair(_ raw:String, user:Lexicon?) -> (key:String,score:Double)? {
        guard (3...7).contains(raw.count), !syllables.contains(raw), raw.contains(where:{"aeiouv".contains($0)}),
              let options = variants[raw] else { return nil }
        let counts = user?.spellingHabits(for:[raw]) ?? [:]
        var best:(key:String,score:Double)?
        for (key,cost) in options {
            let uses = counts[SpellingHabit(typed:raw,intended:key)] ?? 0
            guard uses >= 2 || cost <= 10 && key.count >= raw.count else { continue }
            let score = uses >= 2 ? 106 + min(4,Double(uses)) : 101 - Double(cost)/10
            if score > best?.score ?? 0 { best = (key,score) }
        }
        return best
    }

    // Each hypothesis changes one syllable, with a valid reading on BOTH
    // sides. Look up all overlapping words in batches, never one query or a
    // full sentence decode per possible segmentation.
    func corrections(_ raw:String, original:[String], user:Lexicon?,
                     professional:[String:[Choice]]) -> [SpellingFix] {
        guard (4...96).contains(raw.count), original.count >= 2 else { return [] }
        let invalid = original.filter { !syllables.contains($0) }
        let weakVowel = original.contains { $0 == "o" || $0 == "e" || $0 == "a" }
        let partial = invalid.contains { $0.count == 1 }
        // Keep fluent pinyin intact. An isolated vowel can be the second part
        // of a broken syllable, e.g. "xi o" after omitting the 'a' in xiao.
        guard !invalid.isEmpty || weakVowel else { return [] }
        if invalid.count >= 2 && invalid.count == original.count { return [] }
        let edits = repairs(raw,brokenOnly:true)
        var suspect = Set<Int>(), cursor = 0
        for part in original {
            let end = cursor + part.count
            if !syllables.contains(part) || invalid.isEmpty && ["o","e","a"].contains(part) {
                suspect.formUnion(cursor..<end)
            }
            cursor = end
        }
        var spans = [String:[(Edit,Int)]]()
        for (key,change) in edits {
            let n = change.parts.count, pos = change.position
            guard !invalid.isEmpty || original.count > n else { continue }
            let offset = change.parts.prefix(pos).reduce(0) { $0 + $1.count }
            guard !suspect.isDisjoint(with:offset..<(offset+change.typed.count)) else { continue }
            if n <= 10 { spans[key,default:[]].append((change,0)) }
            guard n >= 3 else { continue }
            for start in max(0,pos-5)...pos {
                let last = min(n,start+6)
                let first = max(pos+1,start+2)
                guard first <= last else { continue }
                for stop in first...last where stop-start < n {
                    let segment = change.parts[start..<stop].joined()
                    if segment.count >= 4 { spans[segment,default:[]].append((change,start)) }
                }
            }
        }
        guard !spans.isEmpty else { return [] }
        let habits = user?.spellingHabits(for:Set(edits.values.map(\.typed))) ?? [:]
        let keys = Array(spans.keys)
        var hits = [SpellingFix]()
        for offset in stride(from:0,to:keys.count,by:400) {
            let batch = Array(keys[offset...].prefix(400))
            let personal = user?.inlineWords(for:Set(batch)) ?? [:]
            var words = query("SELECT code,word,weight FROM sound WHERE code IN (\(marks(batch.count)))",keys:batch)
            for key in batch {
                if let word=personal[key], word.allSatisfy(\.isHan), Spelling(word).full == key {
                    words.append(Reading(code:key,word:word,weight:250000))
                }
                if let item=professional[key]?.first, item.score >= 100, item.text.allSatisfy(\.isHan) {
                    words.append(Reading(code:key,word:item.text,weight:80000))
                }
            }
            for entry in words {
                let length = entry.word.count
                for (change,start) in spans[entry.code] ?? [] {
                    let end = start + length
                    guard end <= change.parts.count, change.parts[start..<end].joined() == entry.code else { continue }
                    let local = length < change.parts.count
                    let uses = habits[change.habit] ?? 0
                    let familiar = uses >= 2
                    let quality = min(7,max(0,log10(Double(entry.weight))-2)*2)
                    var priority = 107 + quality - Double(change.penalty)*0.47
                    if local { priority += Double(min(3,length-2))*3 - 2 }
                    if personal[entry.code] == entry.word { priority += 5 }
                    if familiar { priority += min(6,2+Double(uses)) }
                    // A lone initial can be intentional. A single occurrence
                    // never promotes an uncertain edit over a valid shortcut.
                    if partial && !familiar {
                        if length == 2 { continue }
                        if original.count == change.parts.count { priority = min(98,priority) }
                    }
                    if local && length == 2 && entry.weight < 1000 && !familiar { priority -= 7 }
                    guard priority >= 96 else { continue }
                    hits.append(SpellingFix(word:entry.word,start:start,syllables:change.parts,
                                           display:change.display,priority:priority))
                }
            }
        }
        return hits.sorted {
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            if $0.correct != $1.correct { return $0.correct < $1.correct }
            return $0.word < $1.word
        }
    }
}

extension SpellingAid {
    func cleanPastInput(_ lexicon:Lexicon) -> Int {
        guard db != nil, !syllables.isEmpty else { return 0 }
        return lexicon.reviewMemory(known:{ code,word in
            !self.query("SELECT code,word,weight FROM sound WHERE code=? AND word=?",keys:[code,word]).isEmpty
        },typo:{ alias,full in
            // Only high-confidence keyboard edits. Preserve full syllables,
            // initialisms, prefix completions and ordinary omitted endings.
            guard (5...24).contains(alias.count), abs(alias.count-full.count)<=1,
                  !full.hasPrefix(alias), !alias.hasPrefix(full),
                  self.boundaries(Array(alias.utf8)).before[alias.count] == nil,
                  let edit = self.repairs(alias)[full], edit.broken, edit.penalty <= 12 else { return false }
            return true
        })
    }
}
