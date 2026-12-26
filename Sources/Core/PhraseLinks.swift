import Foundation

/// Only existing word pairs may be followed. A phrase assembled at lookup time
/// is not written back to the dictionary unless the user actually chooses it.
final class PhraseLinks {
    private struct Entry {
        let full: String
        let short: String
    }
    private struct Next {
        let word:String
        let uses:Int
        let date:Double
    }
    private var entries = [String:Entry]()
    private var starts = [Character:[String]]()
    private var following = [String:[Next]]()
    private var preceding = [String:[Next]]()
    private(set) var count = 0
    private var byCode = [String:[String]]()
    private func add(_ word:String, _ full:String, _ short:String) {
        guard entries[word] == nil, let head = full.first else { return }
        let initials = word.count == 1 ? String(head) : short
        entries[word] = Entry(full:full,short:initials)
        byCode[full,default:[]].append(word)
        starts[head,default:[]].append(word)
        if let s = initials.first, s != head { starts[s,default:[]].append(word) }
    }
    func connect(_ left:String, _ full:String, _ initials:String, _ right:String, _ code:String, _ short:String, _ uses:Int, _ date:Double, refreshing:Bool = false) {
        guard uses > 0, left.allSatisfy(\.isHan), right.allSatisfy(\.isHan), !full.isEmpty, !code.isEmpty else { return }
        add(left,full,initials)
        add(right,code,short)
        if refreshing, let i = following[left]?.firstIndex(where:{ $0.word == right }),
           let j = preceding[right]?.firstIndex(where:{ $0.word == left }) {
            following[left]![i] = Next(word:right,uses:uses,date:date)
            preceding[right]![j] = Next(word:left,uses:uses,date:date)
            return
        }
        count += 1
        following[left,default:[]].append(Next(word:right,uses:uses,date:date))
        preceding[right,default:[]].append(Next(word:left,uses:uses,date:date))
    }

    // A repeated pair can disambiguate either half inside a longer sentence,
    // even if the other half is already committed or just after the caret.
    func preferred(_ code:String, length:Int, left:String, right:String) -> String? {
        guard let words = byCode[code] else { return nil }
        var best = 0, winner:String?
        for word in words where word.count == length {
            var before = 0, after = 0
            for edge in preceding[word] ?? [] where edge.uses >= 2 && left.hasSuffix(edge.word) {
                before = max(before,edge.uses)
            }
            for edge in following[word] ?? [] where edge.uses >= 2 && right.hasPrefix(edge.word) {
                after = max(after,edge.uses)
            }
            let strength = before + after
            if strength > best { winner = word; best = strength }
            else if strength == best { winner = nil }
        }
        return winner
    }
    struct Result { var text:String; var score:Double }
    func matches(_ key:String, now:Double) -> [Result] {
        guard (4...64).contains(key.count), let head = key.first, let roots = starts[head] else { return [] }
        var matches = [String:Double]()
        var budget = 640
        func walk(_ word:String, _ remaining:Substring, _ phrase:String, _ depth:Int, _ strength:Int, _ recent:Double, _ abbreviated:Bool) {
            guard let entry = entries[word], depth < 7, budget > 0 else { return }
            let full = remaining.hasPrefix(entry.full)
            let short = !entry.short.isEmpty && entry.short != entry.full && remaining.hasPrefix(entry.short)
            if !full && !short { return }
            budget -= 1
            let combined = phrase + word
            guard combined.count <= 18 else { return }
            func consume(_ count:Int, _ compressed:Bool) {
                let rest = remaining.dropFirst(count)
                if rest.isEmpty {
                    guard depth > 0, combined.count >= 3 else { return }
                    let freshness = exp(-max(0,now-recent)/(86400*21))
                    let confidence = min(10,log2(Double(strength+1))*3)
                    let score = (compressed ? 99.0:104.0) + 13*freshness + confidence
                    matches[combined] = max(score,matches[combined] ?? 0)
                    return
                }
                guard let next = following[word] else { return }
                for edge in next {
                    walk(edge.word,rest,combined,depth+1,min(strength,edge.uses),min(recent,edge.date),compressed)
                    if budget <= 0 { break }
                }
            }
            if full { consume(entry.full.count,abbreviated) }
            if short { consume(entry.short.count,true) }
        }
        // Full spellings take priority over the much wider initial-letter search.
        let code = key[...]
        for root in roots where following[root] != nil && code.hasPrefix(entries[root]!.full) {
            walk(root,code,"",0,Int.max,now,false)
        }
        for root in roots where following[root] != nil && !code.hasPrefix(entries[root]!.full) {
            walk(root,code,"",0,Int.max,now,false)
            if budget <= 0 { break }
        }
        return matches.map{ Result(text:$0.key,score:$0.value) }
            .sorted { $0.score == $1.score ? $0.text < $1.text : $0.score > $1.score }
    }
}
