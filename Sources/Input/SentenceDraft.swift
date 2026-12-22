import Foundation

/// Track only the composition committed by this client. Word-pair predictions
/// are immediate. Linguistic analysis runs off the key-event and animation path.
final class SentenceDraft {
    static let reconversionWindow: TimeInterval = 5
    private static let analysis = DispatchQueue(label:"com.ymny722.eigentype.phrases",qos:.userInitiated)
    private final class Session {
        let recurring = RecurringPhrases() // used only on the analysis queue
        var enabled = true                 // used only by the main thread
    }
    private final class Clause {
        var counted = Set<String>()
        var revision = 0
    }
    private let db: Lexicon
    private var session = Session()
    private var clause = Clause()
    private var text = ""
    private var pending: DispatchWorkItem?
    private var last = 0.0
    private var dirty = false
    private var now:Double { ProcessInfo.processInfo.systemUptime }

    var recentText:String { now-last < 30 ? String(text.suffix(40)):"" }

    init(_ db:Lexicon) { self.db = db }

    func append(_ value:String, counted words:Set<String>, options:Options) {
        guard options.learning, options.sentences, !options.privateMode else { reset(); return }
        if now-last > 30 || text.count+value.count > 180 { end() }
        guard value.count <= 100 else { discard(); return }
        text += value
        clause.counted.formUnion(words)
        last = now
        schedule()
    }
    private func schedule() {
        dirty = true
        clause.revision += 1
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.analyze(final:false) }
        pending = work
        // A re-conversion can still retract this entire commit. Flush earlier
        // on punctuation or focus loss, when re-conversion is no longer possible.
        DispatchQueue.main.asyncAfter(deadline:.now()+Self.reconversionWindow,execute:work)
    }
    func erase(_ count:Int = 1) {
        guard !text.isEmpty else { return }
        text.removeLast(min(text.count,count))
        clause.counted = clause.counted.filter { text.contains($0) }
        if text.isEmpty { clause.revision += 1; discard() } else { schedule() }
    }
    func end() {
        pending?.cancel()
        if !text.isEmpty { analyze(final:true); discard() }
    }
    func reset() {
        session.enabled = false
        session = Session()
        discard()
    }
    private func discard() {
        pending?.cancel(); pending = nil
        text = ""; clause = Clause(); dirty = false; last = 0
    }
    private func analyze(final:Bool) {
        guard (dirty || final), text.count >= 3, text.contains(where:\.isHan) else { return }
        let input = text, revision = clause.revision, counted = clause.counted
        let changed = dirty
        dirty = false
        Self.analysis.async { [session,clause,db] in
            let extracted = changed ? Passage.extract(input) : []
            let known = counted.union(extracted.map(\.text))
            let recurring = final ? session.recurring.observe(input,excluding:known) : []
            guard !extracted.isEmpty || !recurring.isEmpty else { return }
            DispatchQueue.main.async {
                guard session.enabled, revision == clause.revision else { return }
                let flags = db.options()
                guard flags.learning, flags.sentences, !flags.privateMode else { return }
                let words = (extracted + recurring).filter { flags.compounds || $0.kind == .expression }
                db.remember(words,counted:clause.counted)
                clause.counted.formUnion(words.map(\.text))
            }
        }
    }
}
