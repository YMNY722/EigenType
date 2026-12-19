import Foundation
import NaturalLanguage

struct Surroundings {
    var left = ""
    var right = ""
    static let breaks = CharacterSet(charactersIn:"\n\r。！？!?；;")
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
    private(set) var phrases = [String:String]()
    private var last = Surroundings()
    private var tokens = [(String,Int)]()
    private lazy var embedding = NLEmbedding.wordEmbedding(for:.simplifiedChinese)
    init(_ resources:URL) {
        if let data=try? String(contentsOf:resources.appendingPathComponent("context.tsv"),encoding:.utf8) {
            for row in data.split(separator:"\n") where !row.hasPrefix("#") {
                let parts=row.split(separator:"\t")
                guard parts.count==2 else { continue }
                let word=String(parts[1]), code=Spelling(word).full
                for item in parts[0].split(separator:" ") {
                    let left=String(item)
                    hints[code,default:[]].append(Cue(context:left,word:word))
                    if left.count>=2 && left.allSatisfy(\.isHan) && word.count>=2 {
                        phrases[Spelling(left).full+code] = left+word
                    }
                }
            }
        }
    }
    func reset() { last=Surroundings();tokens.removeAll() }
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
    func hint(_ code:String, in context:Surroundings) -> (String,Double)? {
        guard let cues=hints[code], !context.isEmpty else { return nil }
        var best:(String,Double)?
        for cue in cues {
            let directed=cue.context.count==1
            guard let d=context.near(cue.context,both:!directed), d<=(directed ? 0:18) else { continue }
            let score = 154.0 - min(28,Double(d)*2.4) + (directed ? -4:0)
            if score > best?.1 ?? 0 { best=(cue.word,score) }
        }
        return best
    }
    func ranked(code:String, in context:Surroundings, readings:[Reading],
                dictionary:SpellingAid, db:Lexicon) -> [Choice] {
        guard !context.isEmpty, code.count>=2 else { return [] }
        var out=[Choice]()
        if let (word,score)=hint(code,in:context) {
            out.append(Choice(text:word,origin:.context,score:score))
        }
        for (previous,next,count) in db.neighbors(for:code) {
            guard let d=context.near(previous,both:false), d==0 || previous.count>=2 && d<=9 else { continue }
            let priority = (d==0 ? 161.0:131.0)+min(18,Double(count)*4)-Double(d)
            out.append(Choice(text:next,origin:.learned,score:priority))
        }
        guard readings.count >= 2 else { return out }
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
