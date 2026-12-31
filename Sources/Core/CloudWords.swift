import Foundation

/// Downloaded data is independent of memory.sqlite3 and contains no user input.
struct CloudWords: Codable {
    struct Term:Codable {
        let word:String
        let full:String
        let initials:String
        var lastSeen:Date? = nil
        var seenOn:[String:Date]? = nil
    }
    var trending = [Term]()
    var dictionary = [Term]()
    var fetched:Date?
    var dictionaryDate:Date?
    var livePlatforms:[String]?
    var archiveThrough:[String:String]?
    static let cache = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("EigenType",isDirectory:true).appendingPathComponent("public-words.json")
    static let refresh = Notification.Name("com.ymny722.eigentype.refreshPublicWords")
    static let changed = Notification.Name("com.ymny722.eigentype.publicWordsUpdated")
    static let lifetime:TimeInterval = 7*86400

    // A historical hit keeps its real timestamp. Multiple boards can credit
    // the same term, but it occupies just one entry in the candidate index.
    mutating func record(_ snapshot:[Term],at now:Date = Date()) {
        guard !snapshot.isEmpty else { return }
        let cutoff = now.addingTimeInterval(-Self.lifetime)
        var merged = [String:Term]()
        var order = [String]()
        func include(_ item:Term, fallback:Date) {
            let date = item.lastSeen ?? fallback
            guard date >= cutoff else { return }
            var entry = merged[item.word] ?? item
            if merged[item.word] == nil { order.append(item.word) }
            entry.lastSeen = max(entry.lastSeen ?? date,date)
            if let sources = item.seenOn {
                var dates = entry.seenOn ?? [:]
                dates.merge(sources,uniquingKeysWith:max)
                entry.seenOn = dates.filter { $0.value >= cutoff }
            }
            merged[item.word] = entry
        }
        for item in snapshot { include(item,fallback:now) }
        for item in trending { include(item,fallback:fetched ?? .distantPast) }
        trending = order.compactMap { merged[$0] }.sorted { ($0.lastSeen ?? now) > ($1.lastSeen ?? now) }
        fetched = now
    }

    static func read(_ path:URL = cache) -> CloudWords {
        guard let data = try? Data(contentsOf:path),
              var result = try? JSONDecoder().decode(CloudWords.self,from:data) else { return CloudWords() }
        let now = Date(), previous = result.fetched
        let cutoff = now.addingTimeInterval(-lifetime)
        result.trending.removeAll { ($0.lastSeen ?? previous ?? .distantPast) < cutoff }
        for i in result.trending.indices {
            result.trending[i].seenOn = result.trending[i].seenOn?.filter { $0.value >= cutoff }
        }
        return result
    }
    func save(_ path:URL = cache) throws {
        try FileManager.default.createDirectory(at:path.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(self).write(to:path,options:.atomic)
    }
    var status:String {
        guard let date = fetched ?? dictionaryDate else { return "等待更新，使用 EigenType 时会自动下载" }
        let summary = "\(date.formatted(date:.numeric,time:.shortened)) · 近七天 \(trending.count) 个热词 · \(dictionary.count) 个网络词"
        guard let livePlatforms else { return summary }
        let sources = ["微博","抖音","知乎","B站"].map { name in
            let count = trending.lazy.filter { $0.seenOn?[name] != nil }.count
            return "\(name) \(count)" + (livePlatforms.contains(name) ? "" : "（缓存）")
        }
        return summary + "\n" + sources.joined(separator:" · ")
    }

    /// The matching hot path has no network or file access.
    struct Index {
        private var terms = [String:[String]]()
        private let trending:Set<String>
        init(_ words:CloudWords = CloudWords()) {
            trending = Set(words.trending.map(\.word))
            for entry in words.trending + words.dictionary {
                if !terms[entry.full,default:[]].contains(entry.word) {
                    terms[entry.full,default:[]].append(entry.word)
                }
                if entry.initials.count >= 3 && entry.initials != entry.full,
                   !terms[entry.initials,default:[]].contains(entry.word) {
                    terms[entry.initials,default:[]].append(entry.word)
                }
            }
        }
        func merge(_ code:String, into choices:inout [Choice], afterAcronym:Bool = false) {
            guard let hits = terms[code], !choices.isEmpty else { return }
            var trailing = afterAcronym
            for word in hits {
                // A second matching trend or one sharing a code with an
                // acronym belongs at the end of the page, after local picks.
                if trailing && !trending.contains(word) { continue }
                if let same = choices.firstIndex(where:{ $0.text == word }) {
                    // An existing first-page match keeps its original source.
                    guard same >= 5, choices[same].origin == .base else { continue }
                    choices.remove(at:same)
                }
                // Never displace the local default, pinned terms or a correction.
                let protected = choices.prefix(5).lastIndex(where:{
                    [.pinned,.learned,.system,.correction,.language,.literal,.domain,.symbol].contains($0.origin)
                })
                let slot = min(choices.count,max(trailing ? 4 : 1,(protected ?? 0)+1))
                choices.insert(Choice(text:word,origin:.cloud),at:slot)
                if trailing || slot >= 4 { return }
                trailing = true
            }
        }
    }
}
