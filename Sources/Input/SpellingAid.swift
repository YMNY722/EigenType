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
    let word:String
    let display:String
    let correct:String
    var priority:Double
}

final class SpellingAid {
    private var db:OpaquePointer?
    private var syllables = Set<String>()
    private var variants = [String:[(String,Int)]]()
    private let copy = unsafeBitCast(-1,to:sqlite3_destructor_type.self)
    private struct Edit {
        let display:String
        let corrected:String
        let penalty:Int
        let broken:Bool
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

    /// Keep each unchanged section on a valid syllable boundary. This permits
    /// a wrong letter to have split a syllable in the original decoder output.
    private func repairs(_ input:String) -> [String:Edit] {
        let keys=Array(input.utf8), n=keys.count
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
        var edits = [String:Edit]()
        for i in 0..<n {
            guard let prefix=before[i] else { continue }
            for j in (i+1)...min(n,i+7) {
                guard let suffix=after[j] else { continue }
                let typed=String(decoding:keys[i..<j],as:UTF8.self)
                guard let possible=variants[typed] else { continue }
                let broken = !syllables.contains(typed)
                for (good,cost) in possible {
                    let correct = prefix+[good]+suffix
                    guard correct.count >= 2 else { continue }
                    let key=correct.joined()
                    let loss = cost + (broken ? 0:6) + (typed.count==1 ? 5:0)
                    if let old=edits[key], old.penalty < loss ||
                        (old.penalty == loss && old.corrected.split(separator:" ").count <= correct.count) { continue }
                    edits[key]=Edit(display:(prefix+[typed]+suffix).joined(separator:" "),
                        corrected:correct.joined(separator:" "),penalty:loss,broken:broken)
                }
            }
        }
        return edits
    }

    func suspiciousTail(_ parts:[String]) -> Bool {
        parts.count >= 4 && parts.suffix(3).contains { !syllables.contains($0) || $0=="o" || $0=="e" || $0=="a" }
    }

    func corrections(_ raw:String, original:[String], exact:[Reading], user:Lexicon?, prior:String,
                     professional:[String:[Choice]]) -> [SpellingFix] {
        guard (4...22).contains(raw.count), raw.allSatisfy({$0.isRoman && $0.isLowercase}),
              exact.isEmpty, original.count >= 2 else { return [] }
        let edits=repairs(raw)
        guard !edits.isEmpty else { return [] }
        let keys=Array(edits.keys)
        var words=query("SELECT code,word,weight FROM sound WHERE code IN (\(marks(keys.count)))",keys:keys)
        let personal=user?.inlineWords(for:Set(keys)) ?? [:]
        for key in keys {
            if let preferred=personal[key], preferred.allSatisfy(\.isHan) {
                words.append(Reading(code:key,word:preferred,weight:250000))
            }
            if let item=professional[key]?.first, item.text.allSatisfy(\.isHan) {
                words.append(Reading(code:key,word:item.text,weight:80000))
            }
        }
        var best = [String:SpellingFix]()
        for entry in words {
            guard let change=edits[entry.code], entry.word.count == change.corrected.split(separator:" ").count else { continue }
            let failed = change.broken && (original.count > entry.word.count || original.contains(where:{!syllables.contains($0)}))
            let learned=personal[entry.code] == entry.word
            let quality = min(7,max(0,log10(Double(entry.weight))-2)*2)
            var priority = 96 + quality - Double(change.penalty)*0.47
            if failed { priority += 11 }
            // A complete series of initials is a valid input by itself.
            if original.count == entry.word.count && original.contains(where:{$0.count==1 && !syllables.contains($0)}) {
                priority = min(priority,93)
            }
            if learned { priority += 5 }
            if let final=original.last, final.count == 1, !syllables.contains(final),
               change.display.hasSuffix(" "+final) { priority = min(94,priority) }
            if !prior.isEmpty && prior.hasSuffix(entry.word) { priority += 7 }
            guard priority >= 88, priority > (best[entry.word]?.priority ?? 0) else { continue }
            best[entry.word]=SpellingFix(word:entry.word,display:change.display,correct:change.corrected,priority:priority)
        }
        return best.values.sorted { $0.priority == $1.priority ? $0.word<$1.word : $0.priority>$1.priority }
    }
}
