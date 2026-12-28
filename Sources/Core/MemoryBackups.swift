import Foundation
import SQLite3

/// A backup is a self-contained SQLite file. The input method always uses
/// its original live database, including after an upgrade or a reinstall.
struct MemoryBackups {
    struct Snapshot: Identifiable {
        let url: URL
        let date: Date
        let version: String
        var id: URL { url }
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message:String) { errorDescription = message }
    }

    private let live: URL
    private let folder: URL
    private let files = FileManager.default

    init(directory: URL = Location.root) {
        live = directory.appendingPathComponent(Lexicon.databaseName)
        folder = directory.appendingPathComponent("UpgradeBackups",isDirectory:true)
    }

    func snapshots() throws -> [Snapshot] {
        guard files.fileExists(atPath:folder.path) else { return [] }
        let urls = try files.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.creationDateKey],
                                                options:.skipsHiddenFiles)
        return try urls.compactMap { url -> Snapshot? in
            let name = url.deletingPathExtension().lastPathComponent.split(separator:"-",maxSplits:2)
            guard url.pathExtension == "sqlite3", name.count == 3, name[0] == "EigenType",
                  UUID(uuidString:String(name[2])) != nil else { return nil }
            let date = try url.resourceValues(forKeys:[.creationDateKey]).creationDate ?? .distantPast
            return Snapshot(url:url,date:date,version:String(name[1]))
        }.sorted { $0.date > $1.date }
    }

    private func open(_ file:URL, _ flags:Int32) throws -> OpaquePointer {
        var db:OpaquePointer?
        guard sqlite3_open_v2(file.path,&db,flags,nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            throw Failure("无法打开词库文件，请检查访问权限。")
        }
        sqlite3_busy_timeout(db,1500)
        return db
    }

    private func run(_ db:OpaquePointer, _ sql:String) throws {
        guard sqlite3_exec(db,sql,nil,nil,nil) == SQLITE_OK else {
            throw Failure(String(cString:sqlite3_errmsg(db)))
        }
    }
    private func scalar(_ db:OpaquePointer, _ sql:String) throws -> String {
        var statement:OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db,sql,-1,&statement,nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW, let text = sqlite3_column_text(statement,0) else {
            throw Failure("无法读取个人词库。")
        }
        return String(cString:text)
    }

    // Copy committed records from the live connection, including any that
    // are still in the write-ahead log. Never copy a bare memory.sqlite3.
    func saveBeforeInstall() throws -> Snapshot? {
        guard files.fileExists(atPath:live.path) else { return nil }
        let source = try open(live,SQLITE_OPEN_READONLY)
        defer { sqlite3_close(source) }
        let state = try scalar(source,"SELECT EXISTS(SELECT 1 FROM words) OR EXISTS(SELECT 1 FROM options)")
        if state == "0" {
            // An installation may only contain a contextual choice or a typing habit.
            var learned = false
            for table in ["spelling_habits","preferences"] {
                let exists = try scalar(source,"SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE type='table' AND name='\(table)')")
                if exists == "1", try scalar(source,"SELECT EXISTS(SELECT 1 FROM \(table))") == "1" {
                    learned = true
                    break
                }
            }
            guard learned else { return nil }
        }
        try files.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let name = "EigenType-\(Location.build)-\(UUID().uuidString).sqlite3"
        let temp = folder.appendingPathComponent("."+name)
        let target = folder.appendingPathComponent(name)
        guard files.createFile(atPath:temp.path,contents:nil,attributes:[.posixPermissions:0o600]) else {
            throw Failure("无法写入备份文件，请检查磁盘空间。")
        }
        defer { try? files.removeItem(at:temp) }
        do {
            let copy = try open(temp,SQLITE_OPEN_READWRITE)
            defer { sqlite3_close(copy) }
            guard let job = sqlite3_backup_init(copy,"main",source,"main") else { throw Failure("无法启动词库备份。") }
            let step = sqlite3_backup_step(job,-1)
            let finish = sqlite3_backup_finish(job)
            guard step == SQLITE_DONE, finish == SQLITE_OK else {
                throw Failure("无法完整备份词库，请检查磁盘空间后重试。")
            }
            try run(copy,"PRAGMA journal_mode=DELETE")
            guard try scalar(copy,"PRAGMA quick_check") == "ok" else { throw Failure("词库备份校验未通过。") }
        }
        try files.moveItem(at:temp,to:target)
        return Snapshot(url:target,date:Date(),version:Location.build)
    }

    func keepRecent() throws {
        for old in try snapshots().dropFirst(3) { try files.removeItem(at:old.url) }
    }

    func removeAll() throws {
        for item in try snapshots() { try files.removeItem(at:item.url) }
    }

    /// Opt-in recovery. Do not replace the live file or overwrite a word,
    /// shortcut, preference or setting that the user has changed since.
    func recover(_ snapshot:Snapshot) throws -> Int {
        let db = try open(live,SQLITE_OPEN_READWRITE | SQLITE_OPEN_URI)
        defer { sqlite3_close(db) }
        let path = snapshot.url.absoluteString.replacingOccurrences(of:"'",with:"''")
        try run(db,"PRAGMA foreign_keys=ON")
        try run(db,"ATTACH DATABASE '\(path)?mode=ro&immutable=1' AS saved")
        try run(db,"BEGIN IMMEDIATE")
        do {
            // Early releases did not yet store choices or spelling habits.
            func exists(_ table:String) throws -> Bool {
                try scalar(db,"SELECT EXISTS(SELECT 1 FROM saved.sqlite_master WHERE type='table' AND name='\(table)')") == "1"
            }
            try run(db,"CREATE TEMP TABLE missing AS SELECT word FROM saved.words EXCEPT SELECT word FROM main.words")
            try run(db,"INSERT OR IGNORE INTO main.words SELECT * FROM saved.words")
            // Keep an existing word's current aliases and cleanup state.
            for table in ["aliases","cleanup"] where try exists(table) {
                try run(db,"INSERT OR IGNORE INTO main.\(table) SELECT * FROM saved.\(table) WHERE word IN missing")
            }
            for table in ["pairs","recent_choices","preferences","spelling_habits","options"] where try exists(table) {
                try run(db,"INSERT OR IGNORE INTO main.\(table) SELECT * FROM saved.\(table)")
            }
            try run(db,"COMMIT")
            return Int(sqlite3_total_changes(db))
        } catch {
            try? run(db,"ROLLBACK")
            throw error
        }
    }
}
