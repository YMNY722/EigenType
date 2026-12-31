import Foundation
import NaturalLanguage

/// This downloader only knows the public dictionaries. No client, typed key,
/// personal lexicon or surrounding text can be passed into the requests.
enum CloudFeed {
    private struct Snapshot:Decodable {
        struct Board:Decodable {
            struct Item:Decodable { let title:String }
            let ok:Bool
            let items:[Item]?
        }
        let boards:[Board]
    }
    enum Source:String {
        case live = "https://solarhell.github.io/hot-search-crawler/latest.json"
        case hourly = "https://raw.githubusercontent.com/solarhell/hot-search-crawler/main/data/latest-hourly.json"
        case dictionary = "https://raw.githubusercontent.com/gaboolic/rime-frost/master/cn_dicts_cell/exthot.dict.yaml"
    }
    static func terms(_ data:Data) -> [CloudWords.Term] {
        guard let feed = try? JSONDecoder().decode(Snapshot.self,from:data) else { return [] }
        var seen = Set<String>()
        var terms = [CloudWords.Term]()
        func add(_ word:String) {
            guard (3...10).contains(word.count), word.allSatisfy(\.isHan),
                  !Vocabulary.functionWords.contains(word), seen.insert(word).inserted else { return }
            let form = Spelling(word)
            guard form.short.count == word.count else { return }
            terms.append(.init(word:word,full:form.full,initials:form.short))
        }
        let splitter = NLTokenizer(unit:.word)
        splitter.setLanguage(.simplifiedChinese)
        for board in feed.boards where board.ok {
            for item in (board.items ?? []).prefix(100) {
                let title = item.title
                guard (3...70).contains(title.count) else { continue }
                add(title)
                // Extract self-contained terms from longer headlines. Only
                // keep words, never source URLs, hot scores or entire feeds.
                splitter.string = title
                splitter.enumerateTokens(in:title.startIndex..<title.endIndex) { range,_ in
                    add(String(title[range]))
                    return true
                }
                // Splitting on digits would turn “12颗葡萄许愿” into an
                // incomplete phrase. Split only at real clause boundaries.
                for fragment in title.split(whereSeparator:{ $0.isPunctuation || $0.isWhitespace }) where fragment.count >= 4 {
                    add(String(fragment))
                }
            }
        }
        return terms
    }
    static func dictionary(_ data:Data) -> [CloudWords.Term] {
        guard let text = String(data:data,encoding:.utf8) else { return [] }
        return text.split(whereSeparator:\.isNewline).prefix(25000).compactMap { line in
            let parts = line.split(separator:"\t")
            guard parts.count >= 2, (2...10).contains(parts[0].count), parts[0].allSatisfy(\.isHan) else { return nil }
            let sounds = parts[1].split(separator:" ")
            let full = sounds.joined()
            guard sounds.count == parts[0].count, full.count <= 60, full.allSatisfy({ $0.isRoman && $0.isLowercase }) else { return nil }
            return CloudWords.Term(word:String(parts[0]),full:full,initials:String(sounds.compactMap(\.first)))
        }
    }
    private static func fetch(_ source:Source,session:URLSession) async -> Data? {
        guard !Task.isCancelled, let url = URL(string:source.rawValue),
              let (data,response) = try? await session.data(from:url),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 2_000_000 else { return nil }
        return data
    }
    static func update(_ cached:CloudWords, force:Bool = false) async -> CloudWords {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 9
        config.timeoutIntervalForResource = 15
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        var words = cached
        for source:Source in [.live,.hourly] {
            guard let data = await fetch(source,session:session) else { continue }
            let recent = terms(data)
            if !recent.isEmpty {
                words.trending = recent
                words.fetched = Date()
                break
            }
        }
        if force || cached.dictionaryDate.map({ -$0.timeIntervalSinceNow > 86400 }) ?? true,
           let data = await fetch(.dictionary,session:session) {
            let list = dictionary(data)
            if !list.isEmpty { words.dictionary = list; words.dictionaryDate = Date() }
        }
        return words
    }
}

/// Owned by the input process. The opt-in switch and privacy mode gate
/// loading, scheduling, in-flight requests, and the result published to Ranker.
final class CloudUpdater {
    private let ranker:Ranker
    private var enabled = false
    private var request:Task<Void,Never>?
    private var timer:Timer?
    init(_ ranker:Ranker) { self.ranker = ranker }
    func configure() {
        let on = ranker.options.cloudWords && !ranker.options.privateMode
        guard on != enabled else { return }
        enabled = on
        if on {
            refresh(force:false)
            timer = Timer.scheduledTimer(withTimeInterval:3600,repeats:true) { [weak self] _ in
                self?.refresh(force:false)
            }
            timer?.tolerance = 120
        } else {
            timer?.invalidate(); timer = nil
            request?.cancel(); request = nil
            ranker.cloud = CloudWords.Index()
            if !ranker.options.cloudWords { try? FileManager.default.removeItem(at:CloudWords.cache) }
        }
    }
    private func report(_ status:String) {
        DistributedNotificationCenter.default().postNotificationName(CloudWords.changed,object:nil,
            userInfo:["status":status],deliverImmediately:true)
    }
    func refresh(force:Bool) {
        guard enabled, request == nil else { return }
        request = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            let (cached,index) = await Task.detached(priority:.utility) {
                let snapshot = CloudWords.read()
                return (snapshot,CloudWords.Index(snapshot))
            }.value
            guard !Task.isCancelled, self.enabled else { return }
            self.ranker.cloud = index
            if !force, let last = cached.fetched, -last.timeIntervalSinceNow < 3300 {
                self.report(cached.status)
                self.request = nil
                return
            }
            self.report("正在获取公开词表…")
            let fresh = await CloudFeed.update(cached,force:force)
            let updated = await Task.detached(priority:.utility) { CloudWords.Index(fresh) }.value
            guard !Task.isCancelled, self.enabled else { return }
            self.request = nil
            self.ranker.cloud = updated
            if fresh.fetched != cached.fetched || fresh.dictionaryDate != cached.dictionaryDate {
                do { try fresh.save() }
                catch { self.report("已更新，未能写入本机缓存"); return }
            }
            if fresh.fetched != cached.fetched { self.report(fresh.status) }
            else if fresh.fetched != nil || fresh.dictionaryDate != nil { self.report("热榜暂不可用，继续使用已缓存的词表") }
            else { self.report("暂时无法下载，原有词库可正常使用") }
        }
    }
}
