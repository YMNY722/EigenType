import Foundation
import NaturalLanguage

/// Only public boards and calendar dates determine these requests. Input,
/// surrounding text and the user's dictionary stay outside this component.
enum CloudFeed {
    private enum Platform:String {
        case weibo, douyin, zhihu, bilibili, xiaohongshu
        var name:String {
            switch self {
            case .weibo: return "微博"
            case .douyin: return "抖音"
            case .zhihu: return "知乎"
            case .bilibili: return "B站"
            case .xiaohongshu: return "小红书"
            }
        }
    }
    private struct Topic {
        let platform:Platform
        let title:String
        let date:Date
    }
    private struct Snapshot:Decodable {
        struct Board:Decodable {
            struct Item:Decodable { let title:String; let last_seen:String? }
            let platform:String
            let ok:Bool?
            let items:[Item]?
            let fetched_at:String?
        }
        let boards:[Board]
    }
    private struct ZhihuSearch:Decodable {
        struct Query:Decodable { let query:String }
        let hot_search_queries:[Query]
    }
    private struct ZhihuTopics:Decodable {
        struct Item:Decodable {
            struct Target:Decodable { let title:String? }
            let target:Target?
        }
        let data:[Item]
    }
    private struct Bilibili:Decodable {
        struct Item:Decodable { let keyword:String }
        struct List:Decodable { let list:[Item] }
        struct Content:Decodable { let trending:List? }
        let data:Content?
        let list:[Item]?
    }
    enum Source:String {
        case live = "https://solarhell.github.io/hot-search-crawler/latest.json"
        case hourly = "https://raw.githubusercontent.com/solarhell/hot-search-crawler/main/data/latest-hourly.json"
        case zhihuSearch = "https://www.zhihu.com/api/v4/search/hot_search"
        case zhihuTopics = "https://api.zhihu.com/topstory/hot-list"
        case bilibili = "https://api.bilibili.com/x/web-interface/search/square?limit=50"
        case biliBackup = "https://s.search.bilibili.com/main/hotword?limit=50"
        case dictionary = "https://raw.githubusercontent.com/gaboolic/rime-frost/master/cn_dicts_cell/exthot.dict.yaml"
    }

    private static func topics(_ data:Data, from source:Source, now:Date, daily:Bool = false) -> [Topic] {
        let decoder = JSONDecoder()
        switch source {
        case .live,.hourly:
            guard let feed = try? decoder.decode(Snapshot.self,from:data) else { return [] }
            let clock = ISO8601DateFormatter()
            clock.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
            var result = [Topic]()
            for board in feed.boards where daily || board.ok == true {
                guard let platform = Platform(rawValue:board.platform) else { continue }
                let at = board.fetched_at.flatMap(clock.date(from:)) ?? now
                guard now.timeIntervalSince(at) < 86400 else { continue }
                if daily && platform != .weibo && platform != .douyin { continue }
                for item in (board.items ?? []).prefix(daily ? 500 : 100) {
                    let last = item.last_seen.flatMap(clock.date(from:)) ?? at
                    result.append(Topic(platform:platform,title:item.title,date:last))
                }
            }
            return result
        case .zhihuSearch:
            guard let feed = try? decoder.decode(ZhihuSearch.self,from:data) else { return [] }
            return feed.hot_search_queries.prefix(100).map { Topic(platform:.zhihu,title:$0.query,date:now) }
        case .zhihuTopics:
            guard let feed = try? decoder.decode(ZhihuTopics.self,from:data) else { return [] }
            return feed.data.prefix(100).compactMap { $0.target?.title }.map { Topic(platform:.zhihu,title:$0,date:now) }
        case .bilibili,.biliBackup:
            guard let feed = try? decoder.decode(Bilibili.self,from:data),
                  let items = feed.data?.trending?.list ?? feed.list else { return [] }
            return items.prefix(100).map { Topic(platform:.bilibili,title:$0.keyword,date:now) }
        case .dictionary: return []
        }
    }
    static func terms(_ data:Data) -> [CloudWords.Term] {
        extract(topics(data,from:.live,now:Date())).entries
    }
    private static func extract(_ topics:[Topic]) -> (entries:[CloudWords.Term],fragments:Set<String>) {
        let tokenizer = NLTokenizer(unit:.word)
        tokenizer.setLanguage(.simplifiedChinese)
        let stop:Set<String> = ["为什么","怎么看","怎么办","怎么样","如何评价","如何看待","意味着什么","有哪些","有没有","是不是","什么时候","什么样","怎么回事","有什么影响"]
        var entries = [CloudWords.Term]()
        var fragments = Set<String>()
        var positions = [String:Int]()
        func add(_ word:String, from topic:Topic) {
            guard (3...10).contains(word.count), word.allSatisfy(\.isHan),
                  !Vocabulary.functionWords.contains(word), !stop.contains(word) else { return }
            let name = topic.platform.name
            if let index = positions[word] {
                let prior = entries[index].seenOn?[name] ?? .distantPast
                entries[index].seenOn?[name] = max(prior,topic.date)
                entries[index].lastSeen = max(entries[index].lastSeen ?? .distantPast,topic.date)
            } else {
                let form = Spelling(word)
                guard form.short.count == word.count else { return }
                positions[word] = entries.count
                entries.append(.init(word:word,full:form.full,initials:form.short,
                                     lastSeen:topic.date,seenOn:[name:topic.date]))
            }
        }
        var compounds = [String:[Int]]()
        for (index,topic) in topics.enumerated() {
            let title = topic.title.trimmingCharacters(in:.whitespacesAndNewlines)
            guard (3...180).contains(title.count) else { continue }
            add(title,from:topic)
            tokenizer.string = title
            let tokens = tokenizer.tokens(for:title.startIndex..<title.endIndex)
            for (i,range) in tokens.enumerated() {
                add(String(title[range]),from:topic)
                // Discover recurring multi-word names without splitting a word
                // or joining across spaces, punctuation or Latin text.
                for j in (i+1)..<min(i+4,tokens.count) {
                    let phrase = title[range.lowerBound..<tokens[j].upperBound]
                    guard phrase.count <= 9, phrase.allSatisfy(\.isHan) else { break }
                    if phrase.count >= 3 { compounds[String(phrase),default:[]].append(index) }
                }
            }
            // Keep named works and quoted expressions in longer questions.
            // Do not manufacture phrases by stripping digits or Latin letters.
            for match in title.matches(of: #/[《「“【]([\p{Han}]{3,10})[》」”】]/#) {
                add(String(match.1),from:topic)
            }
            if title.count <= 32 && !title.contains("？") && !title.contains("?") {
                for part in title.split(whereSeparator:{ $0.isWhitespace || "，、：！".contains($0) }) where part.count >= 4 {
                    add(String(part),from:topic)
                }
            }
        }
        // Repetition in mirrors of one headline is not independent evidence.
        // Varying neighbors on both sides help reject incomplete fragments.
        for word in compounds.keys.sorted() {
            guard let hits = compounds[word], hits.count >= 3, Vocabulary.combinable(word),
                  let first = word.first, let last = word.last,
                  !"因被对与岁版案元这那你".contains(first), !"有被对与称于一这那首后".contains(last) else { continue }
            let titles = Set(hits.map { topics[$0].title })
            guard titles.count >= 3, !["如何","哪些","什么","怎么","为何","看待","这些","值得关注"].contains(where:word.contains) else { continue }
            let contexts = titles.compactMap { title -> (Character?,Character?)? in
                guard let range = title.range(of:word) else { return nil }
                return (title[..<range.lowerBound].last,title[range.upperBound...].first)
            }
            let left = Set(contexts.map(\.0))
            let right = Set(contexts.map(\.1))
            let atStart = left.contains { $0 == nil || $0?.isPunctuation == true }
            let atEnd = right.contains { $0 == nil || $0?.isPunctuation == true }
            // One unusual headline should not turn a common prefix into a
            // term (e.g. 央视跨年 and 央视跨晚). Respect standalone titles.
            if positions[word] == nil {
                let following = Dictionary(grouping:contexts.compactMap(\.1),by:{ $0 })
                let truncated = !atEnd && following.contains { suffix,uses in
                    uses.count >= 3 && uses.count * 3 >= contexts.count * 2 &&
                    (compounds[word + String(suffix)]?.count ?? 0) >= 3
                }
                var reportingVerb = false
                if word.last == "说" && !right.contains(nil) {
                    tokenizer.string = word
                    reportingVerb = tokenizer.tokens(for:word.startIndex..<word.endIndex).last.map { word[$0] == "说" } ?? false
                }
                if truncated || reportingVerb {
                    fragments.insert(word)
                    continue
                }
            }
            guard left.count > 1, right.count > 1 else { continue }
            if !atStart && !(word.count >= 4 && atEnd) {
                tokenizer.string = word
                let parts = tokenizer.tokens(for:word.startIndex..<word.endIndex)
                guard parts.count >= 2, parts.allSatisfy({ word[$0].count >= 2 }) else { continue }
            }
            for index in hits { add(word,from:topics[index]) }
        }
        return (entries,fragments)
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

    private static func fetch(_ address:String,session:URLSession) async -> Data? {
        guard !Task.isCancelled, let url = URL(string:address),
              let (data,response) = try? await session.data(from:url),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 2_000_000 else { return nil }
        return data
    }
    private static func live(_ source:Source,session:URLSession,now:Date) async -> [Topic] {
        let data = await fetch(source.rawValue,session:session)
        var result = data.map { topics($0,from:source,now:now) } ?? []
        if source == .live {
            let available = Set(result.map(\.platform))
            if !available.isSuperset(of:[.weibo,.douyin]),
               let backup = await fetch(Source.hourly.rawValue,session:session) {
                result += topics(backup,from:.hourly,now:now).filter { !available.contains($0.platform) }
            }
        } else if source == .bilibili && result.isEmpty,
                  let backup = await fetch(Source.biliBackup.rawValue,session:session) {
            result = topics(backup,from:.biliBackup,now:now)
        }
        return result
    }

    // Today's partial summary fills gaps when the Mac was asleep or the
    // feature was just enabled. The four-platform archive ends yesterday.
    private static func today(_ last:Date?,now:Date,session:URLSession) async -> [Topic] {
        if let last, now.timeIntervalSince(last) < 7200 { return [] }
        let address = "https://raw.githubusercontent.com/solarhell/hot-search-crawler/main/data/\(dayFormat().string(from:now))/summary.json"
        guard let data = await fetch(address,session:session) else { return [] }
        return topics(data,from:.hourly,now:now,daily:true)
    }

    private static func dayFormat() -> DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier:"en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT:8*3600)
        format.dateFormat = "yyyy-MM-dd"
        return format
    }

    // DataXAPI archives use Beijing time. Keep the original last_seen to
    // prevent a repeated download from extending the life of old headlines.
    private static func history(_ platform:Platform, after:String, now:Date, session:URLSession) async -> ([Topic],String) {
        let format = dayFormat()
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = format.timeZone
        let today = calendar.startOfDay(for:now)
        var days = [String:Date]()
        for offset in 1...7 {
            let day = today.addingTimeInterval(-86400 * Double(offset))
            let key = format.string(from:day)
            if key > after { days[key] = day }
        }
        var result = [Topic]()
        var through = after
        for month in Set(days.keys.map { String($0.prefix(7)) }).sorted() {
            let address = "https://raw.githubusercontent.com/data-x-api/hot-search-archive/main/data/\(platform.rawValue)/\(month).csv"
            guard let data = await fetch(address,session:session), let csv = String(data:data,encoding:.utf8),
                  csv.hasPrefix("date,topic,best_rank,peak_heat,first_seen,last_seen,") else { continue }
            for row in csv.split(whereSeparator:\.isNewline) {
                guard let day = days[String(row.prefix(10))] else { continue }
                // Date and six trailing scalar fields enclose the only text
                // column. A quoted title may contain commas and doubled quotes.
                let fields = row.split(separator:",",omittingEmptySubsequences:false)
                guard fields.count >= 8 else { continue }
                let time = fields[fields.count-3].split(separator:":")
                guard time.count >= 2, let h = Int(time[0]), let m = Int(time[1]),
                      (0...23).contains(h), (0...59).contains(m) else { continue }
                let at = day.addingTimeInterval(Double(h*3600+m*60))
                guard now.timeIntervalSince(at) <= CloudWords.lifetime else { continue }
                var title = fields.dropFirst().dropLast(6).joined(separator:",")
                if title.hasPrefix("\""), title.hasSuffix("\"") {
                    title = title.dropFirst().dropLast().replacingOccurrences(of:"\"\"",with:"\"")
                }
                result.append(Topic(platform:platform,title:title,date:at))
                through = max(through,String(fields[0]))
            }
        }
        return (result,through)
    }

    static func update(_ cached:CloudWords, force:Bool = false) async -> CloudWords {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 9
        config.timeoutIntervalForResource = 15
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        let now = Date()
        var words = cached
        let last = force || cached.livePlatforms == nil ? nil : cached.fetched
        async let earlier = today(last,now:now,session:session)
        async let dual = live(.live,session:session,now:now)
        async let searches = live(.zhihuSearch,session:session,now:now)
        async let questions = live(.zhihuTopics,session:session,now:now)
        async let bili = live(.bilibili,session:session,now:now)
        let archive = await withTaskGroup(of:(Platform,[Topic],String).self) { group in
            for platform:Platform in [.weibo,.douyin,.zhihu,.bilibili] {
                let after = force ? "" : (cached.archiveThrough?[platform.rawValue] ?? "")
                group.addTask {
                    let (items,day) = await history(platform,after:after,now:now,session:session)
                    return (platform,items,day)
                }
            }
            var topics = [Topic]()
            var dates = cached.archiveThrough ?? [:]
            for await (platform,items,day) in group {
                topics += items
                dates[platform.rawValue] = max(day,dates[platform.rawValue] ?? "")
            }
            return (topics,dates)
        }
        let current = await dual + searches + questions + bili
        guard !Task.isCancelled else { return cached }
        let summary = await earlier
        let recent = extract(current + summary + archive.0.sorted { $0.date > $1.date })
        if !recent.entries.isEmpty {
            words.livePlatforms = Set(current.map { $0.platform.name }).sorted()
            words.archiveThrough = archive.1
            words.trending.removeAll { recent.fragments.contains($0.word) }
            words.record(recent.entries,at:now)
        }
        if force || cached.dictionaryDate.map({ -$0.timeIntervalSinceNow > 86400 }) ?? true,
           let data = await fetch(Source.dictionary.rawValue,session:session) {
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
            if !force, cached.livePlatforms != nil, let last = cached.fetched, -last.timeIntervalSinceNow < 3300 {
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
