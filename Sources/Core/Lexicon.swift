import Foundation
import SQLite3

struct UserLocations {
    let root:URL
    let input:URL
    let center:URL

    init(home:URL) {
        root = home.appendingPathComponent("Library/Application Support/ZhiciPinyin",isDirectory:true)
        center = home.appendingPathComponent("Applications/EigenType.app",isDirectory:true)
        let folder = home.appendingPathComponent("Library/Input Methods",isDirectory:true)
        let registered = folder.appendingPathComponent("ZhiciInput.app",isDirectory:true)
        // Older releases must retain the path registered with macOS.
        input = FileManager.default.fileExists(atPath:registered.path) ? registered
            : folder.appendingPathComponent("EigenTypeInput.app",isDirectory:true)
    }
}

enum Location {
    static let current = UserLocations(home:FileManager.default.homeDirectoryForCurrentUser)
    static let root = current.root
    static let input = current.input
    static let center = current.center
    static let changed = Notification.Name("com.ymny722.zhici.dictionaryUpdated")
    static let build = "1.9.0"
}

extension Character {
    var isHan: Bool {
        guard let n = unicodeScalars.first?.value else { return false }
        return (0x3400...0x9fff).contains(n) || (0x20000...0x323af).contains(n) || n == 0x3007
    }
    var isRoman: Bool { isASCII && isLetter }
}

struct Spelling {
    let full: String
    let short: String
    static func normalize(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "ü", with: "v")
            .filter { $0.isRoman || ($0.isASCII && $0.isNumber) }
    }
    static func latin(_ text:String) -> String {
        (text.applyingTransform(.mandarinToLatin, reverse: false) ?? text)
            .lowercased().replacingOccurrences(of: "[üǖǘǚǜ]", with: "v", options: .regularExpression)
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    }
    static func accepts(_ key:String, for word:String) -> Bool {
        let sounds = latin(word).split(separator:" ")
        guard sounds.count == word.count else { return false }
        var starts: Set<String.Index> = [key.startIndex]
        for sound in sounds {
            var next = Set<String.Index>()
            for offset in starts {
                let rest = key[offset...]
                guard rest.first == sound.first else { continue }
                next.insert(key.index(after:offset))
                if rest.hasPrefix(sound) { next.insert(key.index(offset,offsetBy:sound.count)) }
                let onset = sound.prefix(2)
                if ["zh","sh","ch"].contains(onset), rest.hasPrefix(onset) {
                    next.insert(key.index(offset,offsetBy:2))
                }
            }
            if next.isEmpty { return false }
            starts = next
        }
        return starts.contains(key.endIndex)
    }
    init(_ text: String) {
        var long = "", initial = "", run = ""
        func flush() {
            guard let c = run.first else { return }
            if c.isHan {
                let latin = Self.latin(run)
                long += Self.normalize(latin)
                initial += latin.split(separator: " ").compactMap { $0.first }.map(String.init).joined()
            } else {
                let code = Self.normalize(run)
                long += code
                let upper = run.filter { $0.isUppercase }
                if upper.count >= 2 && upper.count < run.count {
                    initial += upper.lowercased()
                } else if code.count <= 6 && code == run.lowercased() && run == run.uppercased() {
                    initial += code
                } else {
                    initial += String(code.prefix(1))
                }
            }
            run = ""
        }
        for c in text {
            if !(c.isHan || c.isRoman || (c.isNumber && c.isASCII)) { flush(); continue }
            if let last = run.last, last.isHan != c.isHan { flush() }
            run.append(c)
        }
        flush()
        full = long
        short = initial
    }
}

struct SpellingHabit: Hashable {
    let typed:String
    let intended:String
}

struct Options {
    static let defaultGlassTransparency = 80
    var learning = true
    var compounds = true
    var sentences = true
    var correction = true
    var contextual = true
    var nextPhrase = true
    var cloudWords = false
    var professional = true
    var privateMode = false
    var punctuation = true
    var english = true
    var shiftSwitch = true
    var replacements = true
    var emoji = true
    var mathSymbols = true
    var panelStyle = PanelStyle.glide
    var glassTransparency = Options.defaultGlassTransparency
    var glassFinish = GlassFinish.clear
    var glassProfile = GlassProfile.island
}

struct Word: Identifiable, Hashable {
    var text: String
    var id: String { text }
    var code: String
    var uses: Int
    var picks: Int
    var updated: Double
    var kind: Int   // 0 选词、1 自动术语、2 手动添加、3 常用表达
    var pinned: Bool
}

struct Match {
    let word: Word
    let source: Int // 0 首字母、1 全拼、2 实际输入、3 指定短码
    let pairs: Int
}

/// No keystroke or sentence log. Each word has one row and a set of lookup keys.
/// WAL allows the control panel and IMK process to use the same dictionary.
final class Lexicon {
    static let databaseName = "memory.sqlite3"
    private var handle: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private(set) var error: String?
    let directory: URL
    // Shared by the IMK clients for this process. Never persist one-off inputs.
    var pendingWords = Set<String>()

    init(directory: URL = Location.root) {
        self.directory = directory
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
        } catch { self.error = error.localizedDescription; return }
        if sqlite3_open(directory.appendingPathComponent(Self.databaseName).path, &handle) != SQLITE_OK {
            self.error = "无法打开本地词库"; return
        }
        sqlite3_busy_timeout(handle, 100)
        let schema = """
        PRAGMA journal_mode=WAL;
        PRAGMA synchronous=NORMAL;
        PRAGMA foreign_keys=ON;
        PRAGMA secure_delete=ON;
        CREATE TABLE IF NOT EXISTS words(
            word TEXT PRIMARY KEY, code TEXT NOT NULL, uses INTEGER NOT NULL,
            picks INTEGER NOT NULL, updated REAL NOT NULL, kind INTEGER NOT NULL, pinned INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS aliases(
            code TEXT NOT NULL, word TEXT REFERENCES words(word) ON DELETE CASCADE,
            source INTEGER NOT NULL, PRIMARY KEY(code,word)) WITHOUT ROWID;
        CREATE INDEX IF NOT EXISTS by_word ON aliases(word);
        CREATE TABLE IF NOT EXISTS pairs(
            prev TEXT REFERENCES words(word) ON DELETE CASCADE,
            word TEXT REFERENCES words(word) ON DELETE CASCADE,
            uses INTEGER NOT NULL, PRIMARY KEY(prev,word)) WITHOUT ROWID;
        CREATE INDEX IF NOT EXISTS pairs_by_word ON pairs(word);
        CREATE TABLE IF NOT EXISTS recent_choices(
            code TEXT NOT NULL, cue TEXT NOT NULL, word TEXT NOT NULL REFERENCES words(word) ON DELETE CASCADE,
            updated REAL NOT NULL, PRIMARY KEY(code,cue)) WITHOUT ROWID;
        CREATE TRIGGER IF NOT EXISTS forget_recent_cue AFTER DELETE ON words BEGIN
            DELETE FROM recent_choices WHERE cue=OLD.word;
        END;
        CREATE TABLE IF NOT EXISTS preferences(
            code TEXT NOT NULL, a TEXT NOT NULL, b TEXT NOT NULL, cue TEXT NOT NULL,
            weight REAL NOT NULL, updated REAL NOT NULL, PRIMARY KEY(code,a,b,cue)) WITHOUT ROWID;
        CREATE TABLE IF NOT EXISTS spelling_habits(
            typed TEXT NOT NULL, intended TEXT NOT NULL, uses INTEGER NOT NULL,
            PRIMARY KEY(typed,intended)) WITHOUT ROWID;
        CREATE TRIGGER IF NOT EXISTS forget_preference AFTER DELETE ON words BEGIN
            DELETE FROM preferences WHERE a=OLD.word OR b=OLD.word OR cue=OLD.word;
        END;
        CREATE TABLE IF NOT EXISTS cleanup(
            word TEXT NOT NULL REFERENCES words(word) ON DELETE CASCADE,
            code TEXT NOT NULL, reason TEXT NOT NULL, restored INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY(word,code)) WITHOUT ROWID;
        CREATE TEMP VIEW hidden_memory AS
            SELECT c.* FROM cleanup c JOIN words w ON w.word=c.word
            WHERE c.restored=0 AND w.kind<>2 AND w.pinned=0
              AND (c.code<>'' OR (w.picks=0 AND w.uses<3));
        CREATE TEMP VIEW active_words AS SELECT w.* FROM words w WHERE NOT EXISTS
            (SELECT 1 FROM hidden_memory h WHERE h.word=w.word AND h.code='');
        CREATE TEMP VIEW active_aliases AS SELECT a.* FROM aliases a WHERE a.source<>2 OR NOT EXISTS
            (SELECT 1 FROM hidden_memory h WHERE h.word=a.word AND h.code=a.code);
        CREATE TABLE IF NOT EXISTS options(name TEXT PRIMARY KEY, value INTEGER NOT NULL);
        """
        if sqlite3_exec(handle, schema, nil, nil, nil) != SQLITE_OK { failure() }
    }

    deinit { sqlite3_close(handle) }
    private func failure() { if let handle { error = String(cString: sqlite3_errmsg(handle)) } }

    @discardableResult
    private func sql(_ query: String, _ args: [Any] = [], _ row: ((OpaquePointer) -> Void)? = nil) -> Bool {
        guard let handle else { return false }
        var raw: OpaquePointer?
        guard sqlite3_prepare_v2(handle, query, -1, &raw, nil) == SQLITE_OK, let stmt = raw else {
            failure(); return false
        }
        defer { sqlite3_finalize(stmt) }
        for (off, arg) in args.enumerated() {
            let i = Int32(off + 1)
            if let n = arg as? Int { sqlite3_bind_int64(stmt, i, Int64(n)) }
            else if let n = arg as? Double { sqlite3_bind_double(stmt, i, n) }
            else if let s = arg as? String { sqlite3_bind_text(stmt, i, s, -1, transient) }
        }
        var status = sqlite3_step(stmt)
        while status == SQLITE_ROW { row?(stmt); status = sqlite3_step(stmt) }
        if status != SQLITE_DONE { failure(); return false }
        return true
    }
    private func string(_ s: OpaquePointer, _ i: Int32) -> String {
        guard let p = sqlite3_column_text(s, i) else { return "" }
        return String(cString: p)
    }
    private func integer(_ s: OpaquePointer, _ i: Int32) -> Int { Int(sqlite3_column_int64(s, i)) }
    private func word(_ s: OpaquePointer) -> Word {
        Word(text: string(s,0), code: string(s,1), uses: integer(s,2), picks: integer(s,3),
             updated: sqlite3_column_double(s,4), kind: integer(s,5), pinned: integer(s,6) > 0)
    }

    func options() -> Options {
        var values = [String:Bool]()
        var style = PanelStyle.glide
        var transparency = Options.defaultGlassTransparency
        var finish = GlassFinish.clear
        var profile = GlassProfile.island
        sql("SELECT name,value FROM options") { s in
            let name = self.string(s,0), value = self.integer(s,1)
            if name == "panelStyle" { style = PanelStyle(rawValue:value) ?? .glide }
            else if name == "glassTransparency" { transparency = value }
            else if name == "glassFinish" { finish = GlassFinish(rawValue:value) ?? .clear }
            else if name == "glassProfile" { profile = GlassProfile(rawValue:value) ?? .island }
            else { values[name] = value != 0 }
        }
        return Options(learning: values["learning"] ?? true, compounds: values["compounds"] ?? true,
                       sentences: values["sentences"] ?? true,
                       correction: values["correction"] ?? true, contextual: values["contextual"] ?? true,
                       nextPhrase: values["nextPhrase"] ?? true, cloudWords: values["cloudWords"] ?? false,
                       professional: values["professional"] ?? true, privateMode: values["privateMode"] ?? false,
                       punctuation: values["punctuation"] ?? true, english: values["english"] ?? true,
                       shiftSwitch: values["shiftSwitch"] ?? true,
                       replacements: values["replacements"] ?? true,
                       emoji: values["emoji"] ?? true,
                       mathSymbols: values["mathSymbols"] ?? true, panelStyle: style, glassTransparency:transparency,
                       glassFinish:finish,glassProfile:profile)
    }
    func setPanelStyle(_ style:PanelStyle, transparency:Int = Options.defaultGlassTransparency,
                       finish:GlassFinish = .clear,profile:GlassProfile = .island) -> Bool {
        if style == .glass {
            return sql("INSERT OR REPLACE INTO options VALUES('panelStyle',?),('glassTransparency',?),('glassFinish',?),('glassProfile',?)",
                       [style.rawValue,transparency,finish.rawValue,profile.rawValue])
        }
        return sql("INSERT OR REPLACE INTO options VALUES('panelStyle',?)", [style.rawValue])
    }
    func set(_ name: String, _ on: Bool) {
        sql("INSERT OR REPLACE INTO options VALUES(?,?)", [name, on ? 1 : 0])
    }

    // A sparse pairwise logistic model. A and B are stored in canonical
    // order so choosing the reverse updates the same parameters.
    struct Preference {
        let code:String, a:String, b:String, cue:String
        var weight:Double, updated:Double
        var key:[Any] { [code,a,b,cue] }
        func value(at now:Double) -> Double {
            weight * exp(-max(0,now-updated)/(60*86400))
        }
    }

    private func preferences(_ code:String) -> [Preference] {
        var result = [Preference]()
        sql("SELECT a,b,cue,weight,updated FROM preferences WHERE code=?",[code]) { r in
            result.append(Preference(code:code,a:self.string(r,0),b:self.string(r,1),cue:self.string(r,2),
                                     weight:sqlite3_column_double(r,3),updated:sqlite3_column_double(r,4)))
        }
        return result
    }

    func preferenceScores(_ code:String, left:String, now:Double) -> [String:Double] {
        var scores = [String:Double]()
        for row in preferences(code) where row.cue.isEmpty || left.hasSuffix(row.cue) {
            let delta = row.value(at:now) * (row.cue.isEmpty && !left.isEmpty ? 6 : 11)
            scores[row.a,default:0] += delta
            scores[row.b,default:0] -= delta
        }
        return scores.mapValues { max(-26,min(26,$0)) }
    }

    func savePreferences(_ rows:[Preference]) {
        guard !rows.isEmpty, sql("BEGIN IMMEDIATE") else { return }
        inlineBias = nil
        for row in rows {
            let ok = row.updated == 0
                ? sql("DELETE FROM preferences WHERE code=? AND a=? AND b=? AND cue=?",row.key)
                : sql("INSERT OR REPLACE INTO preferences VALUES(?,?,?,?,?,?)",row.key+[row.weight,row.updated])
            if !ok { sql("ROLLBACK"); return }
        }
        sql("COMMIT")
    }

    // Initials can identify a choice between words with different readings.
    // Scope that feedback to the shortcut, never to either full spelling.
    static func comparisonKey(_ chosen:String, _ other:String, typed:String) -> String? {
        guard !other.isEmpty, chosen != other, chosen.count == other.count,
              chosen.allSatisfy(\.isHan), other.allSatisfy(\.isHan) else { return nil }
        let a = Spelling(chosen), b = Spelling(other)
        let key = Spelling.normalize(typed)
        if key.count >= 2 && key == a.short && key == b.short { return key }
        return a.full == b.full ? a.full : nil
    }
    func prefer(_ chosen:String, over other:String, previous:String, typed:String = "", scoped:Bool = false) -> [Preference] {
        guard let code = Self.comparisonKey(chosen,other,typed:typed) else { return [] }
        let cue = previous.count <= 8 && previous.allSatisfy(\.isHan) ? previous : ""
        let a = min(chosen,other), b = max(chosen,other)
        let existing = preferences(code).filter { $0.a == a && $0.b == b }
        let rows = (cue.isEmpty || scoped ? [cue] : ["",cue]).map { key in
            existing.first { $0.cue == key } ?? Preference(code:code,a:a,b:b,cue:key,weight:0,updated:0)
        }
        let now = Date().timeIntervalSince1970
        let direction = chosen == a ? 1.0 : -1.0
        // A context-specific correction should transfer only weakly elsewhere.
        let features = rows.count == 1 ? [1.0] : [0.3,1.0]
        let margin = zip(rows,features).reduce(0.0) { $0 + $1.0.value(at:now) * $1.1 }
        let step = 2.6 * direction / (1 + exp(direction * margin))
        let updated = zip(rows,features).map { row, feature -> Preference in
            var next = row
            next.weight = max(-2.5,min(2.5,row.value(at:now) + step * feature))
            next.updated = now
            return next
        }
        savePreferences(updated)
        return rows
    }

    // A deliberate choice such as 下午四点 over 下午三点 should carry
    // into longer sentences. Index short contrasts by the losing reading,
    // so lookup only considers a choice when that reading actually occurs.
    private var inlineBias: [String:[Preference]]?
    func inlinePreferences() -> [String:[Preference]] {
        if let inlineBias { return inlineBias }
        var index = [String:[Preference]]()
        let ok = sql("""
            SELECT code,a,b,cue,weight,updated FROM preferences
            WHERE length(cue)>=2 AND length(a) BETWEEN 2 AND 4 AND length(a)=length(b)
              AND NOT EXISTS(SELECT 1 FROM hidden_memory h WHERE h.word IN (a,b) AND (h.code='' OR h.code=preferences.code))
            ORDER BY updated DESC
            """) { r in
            let p = Preference(code:self.string(r,0),a:self.string(r,1),b:self.string(r,2),cue:self.string(r,3),
                               weight:sqlite3_column_double(r,4),updated:sqlite3_column_double(r,5))
            index[p.weight > 0 ? p.b : p.a,default:[]].append(p)
        }
        if ok { inlineBias = index }
        return index
    }

    func neighbors(for code:String) -> [(String,String,Int)] {
        var result = [(String,String,Int)]()
        sql("""
            SELECT p.prev,p.word,p.uses FROM active_aliases a JOIN pairs p ON a.word=p.word
            JOIN active_words w ON p.word=w.word
            WHERE a.code=? AND NOT EXISTS (SELECT 1 FROM hidden_memory h WHERE h.word=p.prev AND h.code='') AND p.uses>0 AND (p.uses>=2 OR w.picks>0 OR w.kind=2 OR w.pinned=1)
            ORDER BY p.uses DESC LIMIT 32
            """,[code]) { row in
                result.append((self.string(row,0), self.string(row,1), self.integer(row,2)))
            }
        return result
    }

    func matches(_ code: String, previous: String, prefix: Bool = false) -> [Match] {
        var found: [Match] = []
        let condition = prefix ? "a.code > ? AND a.code < ?" : "a.code = ?"
        let params: [Any] = prefix ? [previous, code, code + "{"] : [previous, code]
        sql("""
            SELECT w.*,a.source,ifnull(p.uses,0) FROM active_aliases AS a
            JOIN active_words AS w ON a.word=w.word
            LEFT JOIN pairs AS p ON p.prev=? AND p.word=w.word AND NOT EXISTS (SELECT 1 FROM hidden_memory h WHERE h.word=p.prev AND h.code='')
            WHERE \(condition)
            ORDER BY w.pinned DESC,ifnull(p.uses,0) DESC,w.updated DESC LIMIT 32
            """, params) { s in
            found.append(Match(word: self.word(s), source: self.integer(s,7), pairs: self.integer(s,8)))
        }
        return found
    }

    private var links: PhraseLinks?
    private var changedLinks = Set<String>()
    func invalidateLinks() { links = nil; changedLinks.removeAll(); inlineBias = nil }

    // Learning only adds or strengthens links. Refresh the affected rows
    // together on the next lookup. Undo, deletion and edits rebuild instead.
    private func markChanged(_ word:String) {
        guard let links else { return }
        if links.count >= 5256 || changedLinks.count >= 32 { invalidateLinks() }
        else { changedLinks.insert(word) }
    }

    func phraseLinks() -> PhraseLinks {
        if let links, changedLinks.isEmpty { return links }
        let index = links ?? PhraseLinks()
        let words = Array(changedLinks)
        let slots = Array(repeating:"?",count:words.count).joined(separator:",")
        let filter = words.isEmpty ? "" : "AND (p.word IN (\(slots)) OR p.prev IN (\(slots)))"
        let ok = sql("""
            SELECT a.word,a.code,(SELECT code FROM active_aliases WHERE word=a.word AND length(code)=length(a.word) LIMIT 1),
                   b.word,b.code,(SELECT code FROM active_aliases WHERE word=b.word AND length(code)=length(b.word) LIMIT 1),
                   p.uses,min(a.updated,b.updated) AS last_used
            FROM pairs p JOIN active_words a ON p.prev=a.word JOIN active_words b ON p.word=b.word
            WHERE p.uses>0 \(filter) ORDER BY last_used DESC,p.uses DESC LIMIT 5000
            """,words + words) { r in
            index.connect(self.string(r,0),self.string(r,1),self.string(r,2),self.string(r,3),
                          self.string(r,4),self.string(r,5),self.integer(r,6),sqlite3_column_double(r,7),
                          refreshing:!words.isEmpty)
        }
        if ok { links = index; changedLinks.removeAll() }
        return index
    }

    func combined(_ code:String, now:Double) -> [PhraseLinks.Result] {
        guard code.count >= 4 else { return [] }
        return phraseLinks().matches(code,now:now)
    }

    // Reuse the same editable word pairs as normal ranking. Only surface a
    // repeated, clearly preferred continuation, never an arbitrary sentence.
    func likelyNext(after previous:String) -> String? {
        guard (2...10).contains(previous.count), !Vocabulary.functionWords.contains(previous) else { return nil }
        var matches = [(word:String,uses:Int)]()
        sql("""
            SELECT p.word, p.uses FROM pairs p
            JOIN active_words a ON a.word=p.prev JOIN active_words b ON b.word=p.word
            WHERE p.prev=? AND p.uses>=2 AND p.word<>p.prev
            ORDER BY p.uses DESC, b.updated DESC LIMIT 2
            """,[previous]) { row in matches.append((self.string(row,0),self.integer(row,1))) }
        guard let best = matches.first, best.uses >= 3,
              matches.count == 1 || best.uses >= 2*matches[1].uses,
              (2...8).contains(best.word.count), best.word.allSatisfy(\.isHan),
              !Vocabulary.functionWords.contains(best.word) else { return nil }
        return best.word
    }

    // Search the existing word index, never the host application's document.
    func continuations(after prefix:String) -> [(text:String,tentative:Bool)] {
        guard (2...10).contains(prefix.count) else { return [] }
        var suffixes = [(String,Bool)]()
        sql("""
            SELECT word,kind=3 AND uses=1 AND picks=0 AND pinned=0
            FROM active_words WHERE word>? AND word<? AND kind IN (1,3)
            ORDER BY uses DESC, updated DESC LIMIT 12
            """,[prefix,prefix+"\u{10ffff}"]) { s in
            let suffix = String(self.string(s,0).dropFirst(prefix.count))
            if suffix.count >= 2 { suffixes.append((suffix,self.integer(s,1) != 0)) }
        }
        return suffixes
    }

    /// Batch the possible syllable spans in one indexed lookup. This also
    /// handles new terms the base decoder has never seen inside a sentence.
    func inlineEntries(for codes:Set<String>, canonicalOnly:Bool) -> [String:Word] {
        guard !codes.isEmpty else { return [:] }
        let placeholders = Array(repeating:"?",count:codes.count).joined(separator:",")
        var chosen = [String:Word]()
        sql("""
            SELECT w.*,a.code FROM active_aliases a JOIN active_words w ON a.word=w.word
            WHERE a.code IN (\(placeholders)) \(canonicalOnly ? "AND w.code=a.code" : "") AND (w.kind>0 OR w.picks>0 OR w.uses>=3 OR w.pinned=1
               OR (length(w.word)>=2 AND EXISTS(SELECT 1 FROM pairs p JOIN active_words next ON next.word=p.word WHERE p.prev=w.word)))
            ORDER BY w.pinned DESC,w.picks DESC,w.uses DESC,w.updated DESC
            """,Array(codes)) { row in
            let key = self.string(row,7)
            if chosen[key] == nil { chosen[key] = self.word(row) }
        }
        return chosen
    }

    func inlineWords(for codes:Set<String>) -> [String:String] {
        inlineEntries(for:codes,canonicalOnly:false).mapValues(\.text)
    }

    func get(_ text: String) -> Word? {
        var w: Word?
        sql("SELECT * FROM words WHERE word=?", [text]) { s in w = self.word(s) }
        return w
    }

    func browse(_ search: String = "", filter: Int = -1, limit: Int = 500) -> [Word] {
        var result = [Word]()
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var conditions: [String] = []
        var args: [Any] = []
        if !query.isEmpty {
            conditions.append("(instr(lower(word),?)>0 OR word IN (SELECT word FROM active_aliases WHERE instr(code,?)>0))")
            args += [query.lowercased(), query.lowercased()]
        }
        if filter >= 0 { conditions.append(filter == 4 ? "pinned=1" : "kind=\(filter)") }
        let wh = conditions.isEmpty ? "" : " WHERE " + conditions.joined(separator: " AND ")
        sql("SELECT * FROM active_words" + wh + " ORDER BY pinned DESC, updated DESC, word LIMIT ?", args + [limit]) { s in
            result.append(self.word(s))
        }
        return result
    }
    func counts() -> (Int, Int) {
        var counts = (0,0)
        sql("SELECT count(*),sum(kind=1) FROM active_words") { s in
            counts = (self.integer(s,0), self.integer(s,1))
        }
        return counts
    }
    private func alias(_ code: String, _ text: String, _ source: Int) {
        guard !code.isEmpty else { return }
        sql("""
            INSERT INTO aliases VALUES(?,?,?) ON CONFLICT(code,word)
            DO UPDATE SET source=max(source,excluded.source)
            """, [code, text, source])
    }
    private func addKeys(_ text: String, _ form: Spelling, _ code: String, manual: Bool) {
        alias(form.full, text, 1)
        if form.short.count > 1 { alias(form.short, text, 0) }
        if code.count > 1 || manual || text.count == 1 { alias(code, text, manual ? 3 : 2) }
    }

    struct Selection {
        let word: String
        let updated: Double
    }
    struct Change {
        let text: String
        let old: Word?
        let previous: String
        let code: String
        let source: Int?
        let cue: String?
        let priorChoice: Selection?
    }

    func selection(_ code:String, cue:String?) -> Selection? {
        var result: Selection?
        let query = cue == nil ? "SELECT word,updated FROM recent_choices WHERE code=? ORDER BY updated DESC LIMIT 1"
                               : "SELECT word,updated FROM recent_choices WHERE code=? AND cue=?"
        sql(query, cue.map { [code,$0] } ?? [code]) { r in
            result = Selection(word:self.string(r,0),updated:sqlite3_column_double(r,1))
        }
        return result
    }

    // Match previously learned cues even after moving the caret or reopening
    // a document. Compare locally, never store a host substring as a new cue.
    func selection(_ code:String, matchingLeft left:String, previous:String) -> Selection? {
        guard !left.isEmpty else { return nil }
        var best:Selection?
        sql("""
            SELECT cue,word,updated FROM recent_choices WHERE code=? AND cue<>''
            ORDER BY length(cue) DESC, updated DESC
            """,[code]) { row in
            let cue = self.string(row,0)
            if best == nil && (cue.count > 1 || cue == previous) && left.hasSuffix(cue) {
                best = Selection(word:self.string(row,1),updated:sqlite3_column_double(row,2))
            }
        }
        return best
    }

    /// Updating counts when a word is actually committed avoids learning previews.
    @discardableResult
    func learn(_ text: String, typed: String, explicit: Bool, term: Bool, previous: String = "",
               choiceCue: String? = nil) -> Change? {
        let code = Spelling.normalize(typed)
        guard sql("BEGIN IMMEDIATE") else { return nil }
        let before = get(text)
        var source: Int?
        if before != nil && code.count >= 2 {
            sql("SELECT source FROM aliases WHERE code=? AND word=?", [code,text]) { source = self.integer($0,0) }
        }
        let cue = explicit && code.count >= 2 && text.count >= 2 && text.allSatisfy(\.isHan) ? choiceCue : nil
        let prior = cue.flatMap { selection(code,cue:$0) }
        let form = before == nil ? Spelling(text) : nil
        let display = form?.full.isEmpty == false ? form!.full : code
        let ok = sql("""
            INSERT INTO words VALUES(?,?,1,?,?,?,0)
            ON CONFLICT(word) DO UPDATE SET uses=uses+1,picks=picks+excluded.picks,
            updated=excluded.updated,kind=max(kind,excluded.kind)
            """, [text, display, explicit ? 1 : 0, Date().timeIntervalSince1970, term ? 1 : 0])
        if !ok { sql("ROLLBACK"); return nil }
        if let cue {
            sql("INSERT OR REPLACE INTO recent_choices VALUES(?,?,?,?)",
                [code,cue,text,Date().timeIntervalSince1970])
        }
        if let form { addKeys(text, form, code, manual: false) }
        else if code.count >= 2 { alias(code,text,2) }
        if !previous.isEmpty && previous != text && previous.count <= 8 && text.count <= 10 {
            sql("""
                INSERT INTO pairs SELECT word,?,1 FROM words WHERE word=?
                ON CONFLICT(prev,word) DO UPDATE SET uses=uses+1
                """, [text, previous])
        }
        guard sql("COMMIT") else { sql("ROLLBACK"); return nil }
        markChanged(text)
        return Change(text:text,old:before,previous:previous,code:code,source:source,cue:cue,priorChoice:prior)
    }

    /// Store reusable fragments only. A word selected during this same clause
    /// is classified here, but its frequency is not counted twice.
    @discardableResult
    func remember(_ fragments:[Fragment], counted:Set<String> = [], onlyNew:Bool = false) -> Int {
        guard !fragments.isEmpty, sql("BEGIN IMMEDIATE") else { return 0 }
        var saved = 0
        let allowed = Set(fragments.map(\.text))
        for f in fragments {
            let old = get(f.text)
            // A tentative word must not be promoted by a second pass over
            // the same clause, or resurrected after it was forgotten.
            if old?.kind == 2 || (old == nil && counted.contains(f.text)) { continue }
            let skip = old != nil && (counted.contains(f.text) || onlyNew)
            let k = old?.kind == 1 ? 1 : f.kind.rawValue
            if skip {
                if old?.kind == 0 { sql("UPDATE words SET kind=? WHERE word=?", [k,f.text]) }
            } else if old != nil {
                guard sql("UPDATE words SET uses=uses+1,kind=?,updated=? WHERE word=?",
                          [k,Date().timeIntervalSince1970,f.text]) else { sql("ROLLBACK"); return 0 }
            } else {
                let form = Spelling(f.text)
                guard !form.full.isEmpty else { continue }
                guard sql("INSERT INTO words VALUES(?,?,?,0,?,?,0)",
                          [f.text,form.full,f.repeated ? 2 : 1,Date().timeIntervalSince1970,k]) else { sql("ROLLBACK"); return 0 }
                addKeys(f.text,form,"",manual:false)
            }
            if !f.follows.isEmpty && allowed.contains(f.follows) && f.follows != f.text {
                sql("""
                    INSERT INTO pairs SELECT word,?,1 FROM words WHERE word=?
                    ON CONFLICT(prev,word) DO UPDATE SET uses=uses+?
                    """,[f.text,f.follows,skip ? 0:1])
            }
            markChanged(f.text)
            saved += 1
        }
        guard sql("COMMIT") else { sql("ROLLBACK"); return 0 }
        return saved
    }

    func add(_ text: String, code: String, pinned: Bool = true) {
        invalidateLinks()
        let form = Spelling(text)
        let normalized = Spelling.normalize(code)
        let key = normalized.isEmpty ? form.full : normalized
        guard !key.isEmpty, sql("BEGIN IMMEDIATE") else { return }
        sql("""
            INSERT INTO words VALUES(?,?,0,0,?,2,?) ON CONFLICT(word) DO UPDATE SET
            code=excluded.code, updated=excluded.updated, kind=2, pinned=excluded.pinned
            """, [text,key,Date().timeIntervalSince1970,pinned ? 1 : 0])
        sql("DELETE FROM cleanup WHERE word=?", [text])
        sql("DELETE FROM aliases WHERE word=?", [text])
        addKeys(text,form,key,manual:true)
        sql("COMMIT")
    }

    func pin(_ text: String, _ on: Bool) {
        invalidateLinks()
        sql("UPDATE words SET pinned=? WHERE word=?", [on ? 1 : 0,text])
    }
    func remove(_ text: String) { invalidateLinks(); sql("DELETE FROM words WHERE word=?", [text]) }
    // Store only one misspelled syllable and its confirmed reading. A habit
    // is never a shortcut or a source of text candidates.
    func spellingHabits(for typed:Set<String>) -> [SpellingHabit:Int] {
        guard !typed.isEmpty else { return [:] }
        let marks = Array(repeating:"?",count:typed.count).joined(separator:",")
        var counts = [SpellingHabit:Int]()
        sql("SELECT typed,intended,uses FROM spelling_habits WHERE typed IN (\(marks))",Array(typed)) { row in
            counts[SpellingHabit(typed:self.string(row,0),intended:self.string(row,1))] = self.integer(row,2)
        }
        return counts
    }
    func recordHabit(_ habit:SpellingHabit) {
        sql("""
            INSERT INTO spelling_habits VALUES(?,?,1)
            ON CONFLICT(typed,intended) DO UPDATE SET uses=uses+1
            """,[habit.typed,habit.intended])
    }
    func undoHabit(_ habit:SpellingHabit) {
        let keys = [habit.typed,habit.intended]
        sql("UPDATE spelling_habits SET uses=uses-1 WHERE typed=? AND intended=?",keys)
        sql("DELETE FROM spelling_habits WHERE typed=? AND intended=? AND uses<=0",keys)
    }
    @discardableResult
    func clear() -> Bool {
        guard sql("BEGIN IMMEDIATE") else { return false }
        guard sql("DELETE FROM spelling_habits"), sql("DELETE FROM preferences"),
              sql("DELETE FROM words"), sql("COMMIT") else { sql("ROLLBACK"); return false }
        pendingWords.removeAll(); invalidateLinks()
        sql("PRAGMA wal_checkpoint(TRUNCATE)")
        return true
    }
    func undo(_ change:Change) {
        invalidateLinks()
        let text = change.text, previous = change.previous
        guard let live = get(text), live.uses == (change.old?.uses ?? 0) + 1,
              sql("BEGIN IMMEDIATE") else { return }
        if let cue = change.cue, selection(change.code,cue:cue)?.word == text {
            if let prior = change.priorChoice {
                sql("INSERT OR REPLACE INTO recent_choices VALUES(?,?,?,?)",
                    [change.code,cue,prior.word,prior.updated])
            } else {
                sql("DELETE FROM recent_choices WHERE code=? AND cue=?",[change.code,cue])
            }
        }
        if let old = change.old {
            sql("UPDATE words SET uses=?,picks=?,updated=?,kind=? WHERE word=?",
                [old.uses, old.picks, old.updated, old.kind, text])
            if change.code.count >= 2 {
                if let source = change.source {
                    sql("UPDATE aliases SET source=? WHERE code=? AND word=?", [source,change.code,text])
                } else {
                    sql("DELETE FROM aliases WHERE code=? AND word=? AND source=2", [change.code,text])
                }
            }
            if !previous.isEmpty && previous != text {
                sql("UPDATE pairs SET uses=uses-1 WHERE prev=? AND word=?", [previous,text])
                sql("DELETE FROM pairs WHERE prev=? AND word=? AND uses<=0", [previous,text])
            }
        } else if live.kind != 2 { remove(text) }
        sql("COMMIT")
    }
}

// A blank code removes just the personal boosts for a word. A nonempty code
// removes only a mistyped alias. All original counts and links stay intact.
extension Lexicon {
    struct Retired: Identifiable {
        let word:String, code:String, reason:String
        var id:[String] { [word,code] }
    }

    func retired() -> [Retired] {
        var result = [Retired]()
        sql("SELECT word,code,reason FROM hidden_memory ORDER BY code,word") { s in
            result.append(Retired(word:self.string(s,0),code:self.string(s,1),reason:self.string(s,2)))
        }
        return result
    }

    func restoreMemory(_ item:Retired?) {
        if let item {
            sql("UPDATE cleanup SET restored=1 WHERE word=? AND code=?", [item.word,item.code])
        } else {
            sql("UPDATE cleanup SET restored=1 WHERE restored=0")
        }
        invalidateLinks()
    }

    func reviewMemory(known:@escaping (String,String)->Bool, typo:@escaping (String,String)->Bool) -> Int {
        guard !options().privateMode else { return 0 }
        var findings = [Retired]()
        // Require a later, deliberate choice on the identical full spelling.
        // An alternate pronunciation, a shortcut or mere rarity is insufficient.
        let eligible = """
            w.uses=1 AND w.picks=0 AND w.pinned=0 AND w.kind IN (0,1)
            AND NOT EXISTS(SELECT 1 FROM cleanup c WHERE c.word=w.word)
            AND NOT EXISTS(SELECT 1 FROM aliases m WHERE m.word=w.word AND m.source=3)
            """
        sql("""
            SELECT w.word,w.code,w.kind,b.word,b.picks,b.updated-w.updated,
                EXISTS(SELECT 1 FROM preferences p WHERE p.code=w.code AND p.cue=''
                   AND ((p.a=b.word AND p.b=w.word AND p.weight>0)
                     OR (p.b=b.word AND p.a=w.word AND p.weight<0)))
            FROM words w JOIN aliases a ON a.code=w.code AND a.source=2
            JOIN words b ON b.word=a.word AND b.code=w.code
            WHERE \(eligible) AND b.picks>0 AND b.updated>w.updated
              AND EXISTS(SELECT 1 FROM aliases old WHERE old.word=w.word AND old.code=w.code AND old.source=2)
            """) { s in
            let old = self.string(s,0), code = self.string(s,1), winner = self.string(s,3)
            guard winner.allSatisfy(\.isHan), !known(code,old) else { return }
            let han = old.filter(\.isHan)
            if han.count == 1 && old.filter(\.isRoman).count >= 2 && old.filter(\.isRoman).allSatisfy(\.isUppercase)
                && self.integer(s,4) >= 2 && known(code,winner) && !Vocabulary.technicalEndings.contains(han) {
                findings.append(Retired(word:old,code:"",reason:"疑似英文缩写误拆，后来多次改选了中文词"))
                return
            }
            guard self.integer(s,2)==0, han==old, old.count==winner.count,
                  !Vocabulary.technical(old), !Vocabulary.functionWords.contains(old) else { return }
            let gap = sqlite3_column_double(s,5)
            let direct = gap <= 12 && self.integer(s,6) != 0
            let phrase = old.count >= 4 && gap <= 600 && zip(old,winner).filter { $0 != $1 }.count == 1
            if direct || phrase {
                findings.append(Retired(word:old,code:"",reason:"仅自动上屏一次，随后改选了同音词"))
            }
        }
        sql("""
            SELECT w.word,w.code,a.code FROM words w JOIN aliases a ON a.word=w.word
            WHERE \(eligible) AND w.kind=0 AND a.source=2 AND a.code<>w.code
              AND length(w.word)>=2 AND length(a.code)>length(w.word)
            """) { s in
            let word = self.string(s,0), full = self.string(s,1), alias = self.string(s,2)
            guard word.allSatisfy(\.isHan), !Vocabulary.technical(word),
                  typo(alias,full), known(full,word) else { return }
            findings.append(Retired(word:word,code:alias,reason:"疑似误拼，保留全拼 \(full) 和简拼"))
        }
        guard !findings.isEmpty, sql("BEGIN IMMEDIATE") else { return 0 }
        guard !options().privateMode else { sql("ROLLBACK"); return 0 }
        var added = 0
        for item in findings {
            // Recheck eligibility inside the transaction in case typing continued.
            guard sql("""
                INSERT OR IGNORE INTO cleanup(word,code,reason)
                SELECT word,?,? FROM words w WHERE w.word=? AND \(eligible)
                """,[item.code,item.reason,item.word]) else { sql("ROLLBACK"); return 0 }
            added += Int(sqlite3_changes(handle))
        }
        guard sql("COMMIT") else { sql("ROLLBACK"); return 0 }
        invalidateLinks()
        return added
    }
}
