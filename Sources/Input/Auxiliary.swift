import Cocoa
import SQLite3

/// Component spelling, five-stroke lookup and emoji use a read-only bundle.
/// Only SQL parameters for the current composition reach this object.
final class Auxiliary {
    private var connection: OpaquePointer?
    private var tones: [Character:Int] = [:]
    private let copyValue = unsafeBitCast(-1,to:sqlite3_destructor_type.self)
    init(_ directory:URL) {
        let url = directory.appendingPathComponent("supplement.db")
        sqlite3_open_v2(url.path,&connection,SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX,nil)
    }
    deinit { sqlite3_close(connection) }
    private func query(_ text:String,_ key:String, limit:Int = 100) -> [String] {
        var cursor:OpaquePointer?
        var output: [String] = []
        guard sqlite3_prepare_v2(connection,text,-1,&cursor,nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(cursor) }
        sqlite3_bind_text(cursor,1,key,-1,copyValue)
        if sqlite3_bind_parameter_count(cursor)>1 { sqlite3_bind_int(cursor,2,Int32(limit)) }
        while sqlite3_step(cursor) == SQLITE_ROW {
            if let data = sqlite3_column_text(cursor,0) { output.append(String(cString:data)) }
        }
        return output
    }
    func radicals(_ code:String) -> [String] {
        query("SELECT word FROM radical WHERE code=?1 ORDER BY freq DESC,word",code)
    }
    func strokes(_ code:String, limit:Int) -> [String] {
        let mask = code.replacingOccurrences(of:"x",with:"?")
        return query("""
            SELECT word FROM stroke WHERE code GLOB ?1 GROUP BY word
            ORDER BY min(length(code)) = length(?1) - 1 DESC, max(freq) DESC, min(length(code)), word LIMIT ?2
            """,mask+"*",limit:limit)
    }
    private static let common = "😂 😄 😊 🤣 👍 ❤️ 🥰 😍 😘 🤗 😅 🙏 👏 🎉 🔥 🤔 🤦 😭 🥹 😎 🥳 😁 🙃 🥲 😋 🫶 👌 💪 ✨ 💯 🌹 🎂 ☕️ 🍻 🐶 🐱 🌙 😴 😡 😮 🚀 ✅ ❌ 🤝 💡 🎁 🤩 🥺 😜 😇".split(separator:" ").map(String.init)
    private static let shortcuts = Set("笑 哭 赞 爱 心 火 猫 狗 笑哭 哈哈 哈哈哈 开心 亲亲 点赞 抱抱 捂脸 比心 爱心 微笑 笑脸 鼓掌 生气 思考 大哭 尴尬 玫瑰 加油 谢谢 生日快乐 晚安".split(separator:" "))
    private static let aliases = [
        "smile":"😊 😄 😀", "laugh":"😂 🤣 😆", "love":"❤️ 🥰 😍", "heart":"❤️ 💕 💖",
        "fire":"🔥", "thumbsup":"👍", "thanks":"🙏", "cry":"😭 😢", "happy":"😄 😊 🥳",
        "party":"🎉 🥳", "rocket":"🚀", "cat":"🐱 🐈", "dog":"🐶 🐕", "sad":"😢 😭",
        "ok":"👌", "yes":"✅ 👍", "no":"❌ 👎", "check":"✅ ✔️", "wave":"👋"
    ]
    func emoji(_ key:String, preferred:String = "", search:Bool = false) -> [String] {
        if key.isEmpty { return search ? Self.common : [] }
        var icons = [String]()
        if let alias = Self.aliases[key] { icons += alias.split(separator:" ").map(String.init) }
        let rows = query("SELECT word || ' ' || symbols FROM emoji WHERE code=?1",key)
        for row in rows {
            let parts = row.split(separator:" ")
            guard let name = parts.first else { continue }
            let matches = name == preferred
            if !search && !Self.shortcuts.contains(name) && !(matches && name.count > 1) { continue }
            let values = parts.dropFirst().map(String.init)
            if Self.shortcuts.contains(name) || matches { icons.insert(contentsOf:values,at:0) } else { icons += values }
        }
        if search {
            let extra = query("SELECT symbols FROM emoji WHERE code>=?1 AND code<?1||'{' ORDER BY length(code),code LIMIT 80",key)
            icons += extra.flatMap { $0.split(separator:" ").map(String.init) }
        }
        var seen = Set<String>()
        return icons.filter { seen.insert($0).inserted }
    }
    func tone(_ word:String) -> Int {
        guard let initial = word.first, initial.isHan else { return 0 }
        if word.count == 1, let cached = tones[initial] { return cached }
        let marked = word.applyingTransform(.mandarinToLatin,reverse:false) ?? word
        let syllable = marked.split(separator:" ").first ?? ""
        let tone = zip(["āēīōūǖ","áéíóúǘń","ǎěǐǒǔǚň","àèìòùǜǹ"],1...4).first { chars,_ in
            syllable.contains(where:{ chars.contains($0) })
        }?.1 ?? 0
        if word.count == 1 { tones[initial] = tone }
        return tone
    }
    static func strokeDisplay(_ s:String) -> String {
        let glyphs:[Character:String] = ["h":"一","s":"丨","p":"丿","n":"丶","z":"乛","x":"＊"]
        return "笔画  " + s.compactMap { glyphs[$0] }.joined(separator:" ")
    }
}
