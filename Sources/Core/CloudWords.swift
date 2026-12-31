import Foundation

/// Downloaded data is independent of memory.sqlite3 and contains no user input.
struct CloudWords: Codable {
    struct Term:Codable {
        let word:String
        let full:String
        let initials:String
    }
    var trending = [Term]()
    var dictionary = [Term]()
    var fetched:Date?
    var dictionaryDate:Date?
    static let cache = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("EigenType",isDirectory:true).appendingPathComponent("public-words.json")
    static let refresh = Notification.Name("com.ymny722.eigentype.refreshPublicWords")
    static let changed = Notification.Name("com.ymny722.eigentype.publicWordsUpdated")

    static func read(_ path:URL = cache) -> CloudWords {
        guard let data = try? Data(contentsOf:path),
              var result = try? JSONDecoder().decode(CloudWords.self,from:data) else { return CloudWords() }
        if let date = result.fetched, Date().timeIntervalSince(date) > 7*86400 { result.trending = [] }
        return result
    }
    func save(_ path:URL = cache) throws {
        try FileManager.default.createDirectory(at:path.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(self).write(to:path,options:.atomic)
    }
    var status:String {
        guard let date = fetched ?? dictionaryDate else { return "等待更新，使用 EigenType 时会自动下载" }
        return "\(date.formatted(date:.numeric,time:.shortened)) · \(trending.count) 个热词 · \(dictionary.count) 个网络词"
    }

    /// The matching hot path has no network or file access.
    struct Index {
        private var terms = [String:[String]]()
        init(_ words:CloudWords = CloudWords()) {
            for entry in words.trending + words.dictionary {
                if !terms[entry.full,default:[]].contains(entry.word) {
                    terms[entry.full,default:[]].append(entry.word)
                }
                if entry.initials.count >= 3 && entry.initials != entry.full {
                    terms[entry.initials,default:[]].append(entry.word)
                }
            }
        }
        func merge(_ code:String, into choices:inout [Choice]) {
            guard let hits = terms[code], !choices.isEmpty else { return }
            for word in hits {
                if let same = choices.firstIndex(where:{ $0.text == word }) {
                    // An existing first-page match keeps its original source.
                    guard same >= 5, choices[same].origin == .base else { continue }
                    choices.remove(at:same)
                }
                // Never displace the local default, pinned terms or a correction.
                let slot = choices.prefix(4).lastIndex(where:{ [.pinned,.learned,.system,.correction].contains($0.origin) })
                choices.insert(Choice(text:word,origin:.cloud),at:min(choices.count,max(1,(slot ?? 0)+1)))
                return
            }
        }
    }
}
