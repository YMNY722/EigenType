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
    private func add(_ word:String, _ full:String, _ short:String) {
        guard entries[word] == nil, let head = full.first else { return }
        let initials = word.count == 1 ? String(head) : short
        entries[word] = Entry(full:full,short:initials)
        starts[head,default:[]].append(word)
        if let s = initials.first, s != head { starts[s,default:[]].append(word) }
    }
    func connect(_ left:String, _ full:String, _ initials:String, _ right:String, _ code:String, _ short:String, _ uses:Int, _ date:Double) {
        guard left.allSatisfy(\.isHan), right.allSatisfy(\.isHan), !full.isEmpty, !code.isEmpty else { return }
        add(left,full,initials)
        add(right,code,short)
        following[left,default:[]].append(Next(word:right,uses:uses,date:date))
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
