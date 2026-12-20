import Foundation
import SQLite3

enum Location {
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/ZhiciPinyin", isDirectory: true)
    static let input: URL = {
        let fm = FileManager.default
        let directory = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Input Methods", isDirectory:true)
        let registered = directory.appendingPathComponent("ZhiciInput.app", isDirectory:true)
        // Keep an existing input source registered at its current location.
        return fm.fileExists(atPath:registered.path) ? registered : directory.appendingPathComponent("EigenTypeInput.app", isDirectory:true)
    }()
    static let center = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Applications/EigenType.app", isDirectory: true)
    static let changed = Notification.Name("com.ymny722.zhici.dictionaryUpdated")
    static let build = "1.7.0"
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
    init(_ text: String) {
        var long = "", initial = "", run = ""
        func flush() {
            guard let c = run.first else { return }
            if c.isHan {
                let latin = (run.applyingTransform(.mandarinToLatin, reverse: false) ?? run)
                    .lowercased().replacingOccurrences(of: "[üǖǘǚǜ]", with: "v", options: .regularExpression)
                    .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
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

struct Options {
    var learning = true
    var compounds = true
    var sentences = true
    var correction = true
    var contextual = true
    var professional = true
    var privateMode = false
    var punctuation = true
    var english = true
    var shiftSwitch = false
    var replacements = true
    var emoji = true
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
    private var handle: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private(set) var error: String?
    let directory: URL

    init(directory: URL = Location.root) {
        self.directory = directory
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
        } catch { self.error = error.localizedDescription; return }
        if sqlite3_open(directory.appendingPathComponent("memory.sqlite3").path, &handle) != SQLITE_OK {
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
        CREATE TABLE IF NOT EXISTS preferences(
            code TEXT NOT NULL, a TEXT NOT NULL, b TEXT NOT NULL, cue TEXT NOT NULL,
            weight REAL NOT NULL, updated REAL NOT NULL, PRIMARY KEY(code,a,b,cue)) WITHOUT ROWID;
        CREATE TRIGGER IF NOT EXISTS forget_preference AFTER DELETE ON words BEGIN
            DELETE FROM preferences WHERE a=OLD.word OR b=OLD.word OR cue=OLD.word;
        END;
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
        sql("SELECT name,value FROM options") { s in values[self.string(s,0)] = self.integer(s,1) != 0 }
        return Options(learning: values["learning"] ?? true, compounds: values["compounds"] ?? true,
                       sentences: values["sentences"] ?? true,
                       correction: values["correction"] ?? true, contextual: values["contextual"] ?? true,
                       professional: values["professional"] ?? true, privateMode: values["privateMode"] ?? false,
                       punctuation: values["punctuation"] ?? true, english: values["english"] ?? true,
                       shiftSwitch: values["shiftSwitch"] ?? false, replacements: values["replacements"] ?? true,
                       emoji: values["emoji"] ?? true)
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
        for row in rows {
            let ok = row.updated == 0
                ? sql("DELETE FROM preferences WHERE code=? AND a=? AND b=? AND cue=?",row.key)
                : sql("INSERT OR REPLACE INTO preferences VALUES(?,?,?,?,?,?)",row.key+[row.weight,row.updated])
            if !ok { sql("ROLLBACK"); return }
        }
        sql("COMMIT")
    }

    // Learn only from an actual choice between two homophones, never from
    // merely showing a prediction. The context feature comes from an IME
    // commit, never an arbitrary substring read from the host application.
    func prefer(_ chosen:String, over other:String, previous:String) -> [Preference] {
        guard !other.isEmpty, chosen != other, chosen.count == other.count,
              chosen.allSatisfy(\.isHan), other.allSatisfy(\.isHan) else { return [] }
        let code = Spelling(chosen).full
        guard code == Spelling(other).full else { return [] }
        let cue = previous.count <= 8 && previous.allSatisfy(\.isHan) ? previous : ""
        let a = min(chosen,other), b = max(chosen,other)
        let existing = preferences(code).filter { $0.a == a && $0.b == b }
        let rows = (cue.isEmpty ? [""] : ["",cue]).map { key in
            existing.first { $0.cue == key } ?? Preference(code:code,a:a,b:b,cue:key,weight:0,updated:0)
        }
        let now = Date().timeIntervalSince1970
        let direction = chosen == a ? 1.0 : -1.0
        // A context-specific correction should transfer only weakly elsewhere.
        let features = cue.isEmpty ? [1.0] : [0.3,1.0]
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

    func neighbors(for code:String) -> [(String,String,Int)] {
        var result = [(String,String,Int)]()
        sql("""
            SELECT p.prev,p.word,p.uses FROM aliases a JOIN pairs p ON a.word=p.word
            JOIN words w ON p.word=w.word
            WHERE a.code=? AND p.uses>0 AND (p.uses>=2 OR w.picks>0 OR w.kind=2 OR w.pinned=1)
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
            SELECT w.*,a.source,ifnull(p.uses,0) FROM aliases AS a
            JOIN words AS w ON a.word=w.word
            LEFT JOIN pairs AS p ON p.prev=? AND p.word=w.word
            WHERE \(condition)
            ORDER BY w.pinned DESC,ifnull(p.uses,0) DESC,w.updated DESC LIMIT 32
            """, params) { s in
            found.append(Match(word: self.word(s), source: self.integer(s,7), pairs: self.integer(s,8)))
        }
        return found
    }

    private var links: PhraseLinks?
    func invalidateLinks() { links = nil }

    func phraseLinks() -> PhraseLinks {
        if let links { return links }
        let index = PhraseLinks()
        sql("""
            SELECT a.word,a.code,(SELECT code FROM aliases WHERE word=a.word AND length(code)=length(a.word) LIMIT 1),
                   b.word,b.code,(SELECT code FROM aliases WHERE word=b.word AND length(code)=length(b.word) LIMIT 1),
                   p.uses,min(a.updated,b.updated) AS last_used
            FROM pairs p JOIN words a ON p.prev=a.word JOIN words b ON p.word=b.word
            WHERE p.uses>0 ORDER BY last_used DESC,p.uses DESC LIMIT 5000
            """) { r in
            index.connect(self.string(r,0),self.string(r,1),self.string(r,2),self.string(r,3),
                          self.string(r,4),self.string(r,5),self.integer(r,6),sqlite3_column_double(r,7))
        }
        links = index
        return index
    }

    func combined(_ code:String, now:Double) -> [PhraseLinks.Result] {
        guard code.count >= 4 else { return [] }
        return phraseLinks().matches(code,now:now)
    }

    // Search the existing word index, never the host application's document.
    func continuations(after prefix:String) -> [String] {
        guard (2...10).contains(prefix.count) else { return [] }
        var suffixes = [String]()
        sql("""
            SELECT word FROM words WHERE word>? AND word<? AND kind IN (1,3)
            ORDER BY uses DESC, updated DESC LIMIT 12
            """,[prefix,prefix+"\u{10ffff}"]) { s in
            let suffix = String(self.string(s,0).dropFirst(prefix.count))
            if suffix.count >= 2 { suffixes.append(suffix) }
        }
        return suffixes
    }

    /// Batch the possible syllable spans in one indexed lookup. This also
    /// handles new terms the base decoder has never seen inside a sentence.
    func inlineWords(for codes:Set<String>) -> [String:String] {
        guard !codes.isEmpty else { return [:] }
        let placeholders = Array(repeating:"?",count:codes.count).joined(separator:",")
        var chosen = [String:String]()
        sql("""
            SELECT a.code,w.word FROM aliases a JOIN words w ON a.word=w.word
            WHERE a.code IN (\(placeholders)) AND (w.kind>0 OR w.picks>0 OR w.uses>=3 OR w.pinned=1
               OR (length(w.word)>=2 AND EXISTS(SELECT 1 FROM pairs p WHERE p.prev=w.word)))
            ORDER BY w.pinned DESC,w.picks DESC,w.uses DESC,w.updated DESC
            """,Array(codes)) { row in
            let key = self.string(row,0)
            if chosen[key] == nil { chosen[key] = self.string(row,1) }
        }
        return chosen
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
            conditions.append("(instr(lower(word),?)>0 OR word IN (SELECT word FROM aliases WHERE instr(code,?)>0))")
            args += [query.lowercased(), query.lowercased()]
        }
        if filter >= 0 { conditions.append(filter == 4 ? "pinned=1" : "kind=\(filter)") }
        let wh = conditions.isEmpty ? "" : " WHERE " + conditions.joined(separator: " AND ")
        sql("SELECT * FROM words" + wh + " ORDER BY pinned DESC, updated DESC, word LIMIT ?", args + [limit]) { s in
            result.append(self.word(s))
        }
        return result
    }
    func counts() -> (Int, Int) {
        var counts = (0,0)
        sql("SELECT count(*),sum(kind=1) FROM words") { s in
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

    /// Updating counts when a word is actually committed avoids learning previews.
    func learn(_ text: String, typed: String, explicit: Bool, term: Bool, previous: String = "") {
        let code = Spelling.normalize(typed)
        let before = get(text)
        let form = before == nil ? Spelling(text) : nil
        let display = form?.full.isEmpty == false ? form!.full : code
        guard sql("BEGIN IMMEDIATE") else { return }
        let ok = sql("""
            INSERT INTO words VALUES(?,?,1,?,?,?,0)
            ON CONFLICT(word) DO UPDATE SET uses=uses+1,picks=picks+excluded.picks,
            updated=excluded.updated,kind=max(kind,excluded.kind)
            """, [text, display, explicit ? 1 : 0, Date().timeIntervalSince1970, term ? 1 : 0])
        if !ok { sql("ROLLBACK"); return }
        if let form { addKeys(text, form, code, manual: false) }
        else if code.count >= 2 { alias(code,text,2) }
        if !previous.isEmpty && previous != text && previous.count <= 8 && text.count <= 10 {
            invalidateLinks()
            sql("""
                INSERT INTO pairs SELECT word,?,1 FROM words WHERE word=?
                ON CONFLICT(prev,word) DO UPDATE SET uses=uses+1
                """, [text, previous])
        }
        sql("COMMIT")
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
            if old?.kind == 2 { continue }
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
                guard sql("INSERT INTO words VALUES(?,?,1,0,?,?,0)",
                          [f.text,form.full,Date().timeIntervalSince1970,k]) else { sql("ROLLBACK"); return 0 }
                addKeys(f.text,form,"",manual:false)
            }
            if !f.follows.isEmpty && allowed.contains(f.follows) && f.follows != f.text {
                invalidateLinks()
                sql("""
                    INSERT INTO pairs SELECT word,?,1 FROM words WHERE word=?
                    ON CONFLICT(prev,word) DO UPDATE SET uses=uses+?
                    """,[f.text,f.follows,skip ? 0:1])
            }
            saved += 1
        }
        guard sql("COMMIT") else { sql("ROLLBACK"); return 0 }
        return saved
    }

    func add(_ text: String, code: String, pinned: Bool = true) {
        let form = Spelling(text)
        let normalized = Spelling.normalize(code)
        let key = normalized.isEmpty ? form.full : normalized
        guard !key.isEmpty, sql("BEGIN IMMEDIATE") else { return }
        sql("""
            INSERT INTO words VALUES(?,?,0,0,?,2,?) ON CONFLICT(word) DO UPDATE SET
            code=excluded.code, updated=excluded.updated, kind=2, pinned=excluded.pinned
            """, [text,key,Date().timeIntervalSince1970,pinned ? 1 : 0])
        sql("DELETE FROM aliases WHERE word=?", [text])
        addKeys(text,form,key,manual:true)
        sql("COMMIT")
    }

    func pin(_ text: String, _ on: Bool) {
        sql("UPDATE words SET pinned=? WHERE word=?", [on ? 1 : 0,text])
    }
    func remove(_ text: String) { invalidateLinks(); sql("DELETE FROM words WHERE word=?", [text]) }
    func clear() { invalidateLinks(); sql("DELETE FROM preferences"); sql("DELETE FROM words"); sql("PRAGMA wal_checkpoint(TRUNCATE)") }
    func undo(_ text: String, before: Word?, previous: String) {
        invalidateLinks()
        guard let live = get(text), live.uses == (before?.uses ?? 0) + 1 else { return }
        if let old = before {
            guard sql("BEGIN IMMEDIATE") else { return }
            sql("UPDATE words SET uses=?,picks=?,updated=?,kind=? WHERE word=?",
                [old.uses, old.picks, old.updated, old.kind, text])
            if !previous.isEmpty && previous != text {
                sql("UPDATE pairs SET uses=uses-1 WHERE prev=? AND word=?", [previous,text])
                sql("DELETE FROM pairs WHERE prev=? AND word=? AND uses<=0", [previous,text])
            }
            sql("COMMIT")
        } else if live.kind != 2 { remove(text) }
    }
}
