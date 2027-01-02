import Cocoa
import InputMethodKit

// Some IMK clients omit the physical key code on modifier changes.
// Any intervening key or other modifier cancels the tap.
struct ShiftTap {
    private var down:TimeInterval?
    private var held = false
    mutating func handle(_ event:NSEvent) -> Bool {
        guard event.type == .flagsChanged else {
            down = nil // Shift was used with a key. Do not re-arm until release.
            return false
        }
        let flags = event.modifierFlags.intersection([.shift,.option,.control,.command,.capsLock,.function])
        let shiftEvent = [0,56,60,UInt16.max].contains(event.keyCode)
        if flags.contains(.shift) {
            if flags != .shift || !shiftEvent { down = nil }
            else if !held { down = event.timestamp }
            held = true
            return false
        }
        defer { held = false; down = nil }
        guard flags.isEmpty, shiftEvent, let start = down else { return false }
        return (0...0.5).contains(event.timestamp - start)
    }
}

private enum InputPosition {
    // IMK line offsets are relative to the current inline session. In contrast,
    // firstRect takes a document range. Zero also means the current selection
    // when there is no marked text (continuations and mode changes).
    static func line(_ client: IMKTextInput, documentIndex: Int? = nil) -> NSRect? {
        let screens = NSScreen.screens
        func visible(_ rect: NSRect) -> Bool {
            guard rect.height > 0, rect.height.isFinite else { return false }
            let point = NSPoint(x:rect.origin.x,y:rect.midY)
            return screens.contains { $0.frame.insetBy(dx:-1,dy:-1).contains(point) }
        }
        var rect = NSRect.zero
        _ = client.attributes(forCharacterIndex:0,lineHeightRectangle:&rect)
        if visible(rect) { return rect }
        func at(_ index: Int) -> NSRect? {
            guard index != NSNotFound else { return nil }
            var actual = NSRange()
            let line = client.firstRect(forCharacterRange:NSRange(location:index,length:0),actualRange:&actual)
            return visible(line) ? line : nil
        }
        if let index = documentIndex, let line = at(index) { return line }
        let selection = client.selectedRange().location
        return selection == documentIndex ? nil : at(selection)
    }
}

@objc(EigenTypeInputController)
final class EigenTypeInputController: IMKInputController {
    static weak var active: EigenTypeInputController?
    private var romanMode = false
    private lazy var learner = Learning(lexicon,identifyMistake:ranker.spell.mistake)
    private lazy var sentence = SentenceDraft(lexicon)
    private var raw = ""
    private var editedFrom: String?
    private var caret = 0
    private var editingPinyin = false
    private var confirmed = [Piece]()
    // A conversion is one editing step, even when unconverted keys follow it.
    private var undoSegmentFirst = false
    private var candidates = [Choice]()
    private var initialSuggestion = ""
    // Keep one expanded page ready so pressing Down does not rerun the decoder.
    private static let initialLimit = 28
    private var page = 0, selected = 0, requested = initialLimit
    private var expanded = false
    private var navigated = false
    private var anchor = NSRect.zero
    private var positionRetry: DispatchWorkItem?
    private var markedStart: Int?
    private var commitEnd: Int?
    private struct Continuation {
        let trigger:String
        let text:String
        var end:Int?
        var visible = false
    }
    private var continuation:Continuation?
    private var pending:DispatchWorkItem?
    private var nearby = Surroundings()
    private var filter: Filter = .normal
    private var lastConversion: (text:String, keys:String, time:TimeInterval)?
    private var precedingWord = ""
    private var previous: String { confirmed.last?.text ?? precedingWord }
    private func readSystemShortcuts() {
        ranker.replacements = ranker.options.replacements && !ranker.options.privateMode ?
            NSSpellChecker.shared.userReplacementsDictionary : [:]
    }
    private let columns = 5
    private var size: Int { expanded ? 25 : columns }
    private var shiftTap = ShiftTap()
    private var openDouble = true, openSingle = true
    private var decimal = false
    private var replacing = false
    private let noRange = NSRange(location:NSNotFound,length:0)
    private var composing: Bool { !raw.isEmpty || !confirmed.isEmpty }
    private var prefix: String { confirmed.map(\.text).joined() }
    private var visible: [Choice] { Array(candidates.dropFirst(size*page).prefix(size)) }
    private var hasMore: Bool { (page+1)*size < candidates.count || ranker.more }
    private var isLiteral: Bool { raw.contains(where: { $0.isUppercase || $0.isNumber }) }

    override func recognizedEvents(_ sender: Any!) -> Int {
        Int(NSEvent.EventTypeMask.keyDown.rawValue | NSEvent.EventTypeMask.flagsChanged.rawValue)
    }
    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        dismissContinuation()
        if !composing { anchor = .zero }
        // IMK may activate the same client twice while a modifier is down.
        // A new input session must always be able to return to Chinese.
        if Self.active !== self {
            romanMode = false
            shiftTap = ShiftTap()
        }
        Self.active = self
        lastConversion = nil
        commitEnd = nil
        ranker.resetContext()
        ranker.options = lexicon.options()
        readSystemShortcuts()
        decimal = false
        learner.boundary()
    }
    override func deactivateServer(_ sender: Any!) {
        if Self.active === self { ModeIndicator.dismissLanguage() }
        dismissContinuation()
        sentence.end()
        if composing { commitComposition(sender) }
        CandidatePanel.shared.dismiss(self)
        if Self.active === self { Self.active = nil; ranker.replacements.removeAll() }
        lastConversion = nil
        learner.boundary()
        romanMode = false
        shiftTap = ShiftTap()
        super.deactivateServer(sender)
    }
    override func inputControllerWillClose() {
        positionRetry?.cancel()
        dismissContinuation()
        if Self.active === self { Self.active = nil }
        romanMode = false
        shiftTap = ShiftTap()
        sentence.end()
        CandidatePanel.shared.dismiss(self)
        super.inputControllerWillClose()
    }
    override func hidePalettes() {
        positionRetry?.cancel()
        dismissContinuation()
        CandidatePanel.shared.dismiss(self)
    }

    private func reset() {
        positionRetry?.cancel()
        positionRetry = nil
        dismissContinuation()
        raw = ""; editedFrom = nil; editingPinyin = false; caret = 0; page = 0; selected = 0; expanded = false; navigated = false
        filter = .normal
        undoSegmentFirst = false
        precedingWord = ""
        confirmed.removeAll(); candidates.removeAll(); initialSuggestion = ""
        nearby = Surroundings(); ranker.endComposition()
        CandidatePanel.shared.dismiss(self)
        ZCReset()
    }
    private func write(_ text:String) {
        guard let target = client() else { return }
        let previousOffer = continuation
        dismissContinuation()
        replacing = true
        lastConversion = nil
        target.insertText(text, replacementRange:noRange)
        replacing = false
        if let old = previousOffer, (text == "，" || text == "。"), old.text.hasPrefix(text) {
            let next = Continuation(trigger:old.trigger+text,text:String(old.text.dropFirst()),end:old.end.map { $0+1 })
            schedule(next)
        }
    }
    private func cancel() {
        reset()
        client()?.setMarkedText("",selectionRange:NSRange(location:0,length:0),replacementRange:noRange)
    }
    override func commitComposition(_ sender:Any!) {
        guard !replacing, composing else { return }
        // When the host moves focus, preserve unfinished typing without teaching it.
        let text = prefix + raw
        reset(); write(text)
        learner.boundary()
    }
    // Read only once per composition, excluding either the selection or the
    // previous conversion being reopened. Never learn text fetched from a client.
    private func readContext(replacing range:NSRange? = nil) {
        // Only reuse a known position within this composition and its continuation.
        anchor = .zero
        nearby = Surroundings()
        precedingWord = ""
        guard ranker.options.contextual, !ranker.options.privateMode, let target = client() else { return }
        let selection = range ?? target.selectedRange()
        let bounds = ZCNearby(target,selection)
        if range == nil, selection.location != NSNotFound {
            let moved = commitEnd.map { selection.location != $0 } ?? false
            let stale = !learner.previous.isEmpty && !bounds[0].isEmpty && !bounds[0].hasSuffix(learner.previous)
            if selection.length > 0 || moved || stale {
                sentence.end()
                learner.boundary()
            }
        }
        // An empty field and a client that does not expose text are different.
        let fallback = selection.location != 0 && bounds[0].isEmpty
        let left = fallback ? sentence.recentText : bounds[0]
        nearby = Surroundings.around(left:left,right:bounds[1])
        let word = learner.previous
        if nearby.left.hasSuffix(word) || (fallback && left.isEmpty) { precedingWord = word }
    }
    private func refresh(replacement:NSRange? = nil) {
        guard !raw.isEmpty else { cancel(); return }
        filter = .normal; page = 0; selected = 0; requested = Self.initialLimit; expanded = false; navigated = false
        ranker.surrounding = nearby.adding(prefix)
        candidates = ranker.lookup(raw,previous:previous,limit:requested,filter:filter)
        drawPanel(mark:true,replacement:replacement)
    }
    private func applyFilter(_ kind:Filter) {
        let choices = ranker.lookup(raw,previous:previous,limit:32,filter:kind)
        if choices.isEmpty {
            if case .tone(let n) = kind, n < 4 { applyFilter(.tone(n+1)); return }
            refresh()
            return
        }
        filter = kind
        editingPinyin = false
        expanded = true; selected = 0; page = 0; requested = 32
        candidates = choices
        drawPanel()
    }
    private func restoreConversion() -> Bool {
        guard let last = lastConversion,
              ProcessInfo.processInfo.systemUptime-last.time < SentenceDraft.reconversionWindow,
              let target = client() else { return false }
        let selection = target.selectedRange()
        let count = last.text.utf16.count
        guard selection.location != NSNotFound, selection.length == 0, selection.location >= count,
              commitEnd == nil || commitEnd == selection.location else { return false }
        let range = NSRange(location:selection.location-count,length:count)
        guard ZCMatchesText(target,range,last.text) else { return false }
        lastConversion = nil
        raw = last.keys
        caret = raw.count
        readContext(replacing:range)
        refresh(replacement:range)
        // Some editors append the marked text even when given a replacement
        // range. Discard only that extra composition and keep the original.
        if markedStart != range.location && ZCMatchesText(target,range,last.text) {
            cancel()
            return true
        }
        sentence.erase(last.text.count)
        for _ in last.text { learner.erased() }
        commitEnd = nil
        return true
    }
    private func drawPanel(mark:Bool = false,replacement:NSRange? = nil,retry:Bool = false) {
        guard let target = client(), composing else { return }
        let spelling = ranker.preedit.isEmpty ? raw : ranker.preedit
        var header = prefix + spelling
        if mark || editingPinyin {
            let display = MarkedPinyin(prefix:prefix,raw:raw,spelling:spelling,at:caret)
            if editingPinyin {
                // Some clients hide the inline caret. The guide never enters marked text.
                header = display.text
                header.insert("│",at:String.Index(utf16Offset:display.caret,in:header))
            }
            if mark {
                replacing = true
                target.setMarkedText(display.text,selectionRange:NSRange(location:display.caret,length:0),
                                     replacementRange:replacement ?? noRange)
                replacing = false
            }
        }
        // A selection change leaves the marked range in place. Avoid synchronous
        // calls back into the host application for every arrow-key repeat.
        if mark || retry {
            positionRetry?.cancel()
            positionRetry = nil
            let range = target.markedRange()
            markedStart = range.location == NSNotFound ? nil : range.location
            if let line = InputPosition.line(target,documentIndex:markedStart) {
                anchor = line
            } else if !retry {
                // Some editors publish geometry one layout pass after setMarkedText.
                // Query it once more without writing the marked text a second time.
                let work = DispatchWorkItem { [weak self] in
                    guard let self, Self.active === self else { return }
                    self.drawPanel(retry:true)
                }
                positionRetry = work
                DispatchQueue.main.asyncAfter(deadline:.now()+0.025,execute:work)
                if anchor == .zero { return }
            }
        }
        CandidatePanel.shared.show(controller:self,caret:anchor,spelling:header,choices:visible,
             page:page,active:selected,more:hasMore,privacy:ranker.options.privateMode,expanded:expanded)
    }
    private func loadThrough(_ end:Int) {
        guard ranker.more, end > candidates.count else { return }
        requested = max(requested + 25, end + 5)
        candidates = ranker.lookup(raw,previous:previous,limit:requested,filter:filter)
    }
    private func leavePinyinEditing() {
        editingPinyin = false
        caret = raw.count
        undoSegmentFirst = false
        drawPanel(mark:true)
    }
    func toggleGrid() {
        guard composing else { return }
        let absolute = page * size + selected
        editingPinyin = false
        expanded.toggle()
        page = absolute / size
        selected = absolute % size
        loadThrough((page+1)*size+1)
        drawPanel()
    }
    func turn(_ by:Int) {
        let next = page + by
        guard next >= 0 else { return }
        loadThrough((next+1)*size+1)
        guard next*size < candidates.count else { return }
        page = next; selected = 0; navigated = true
        drawPanel()
    }
    func navigate(_ delta:Int) {
        let absolute = page * size + selected
        let target = absolute + delta
        if target < 0 {
            if expanded && delta == -columns { toggleGrid() }
            return
        }
        if target / size != page || target >= candidates.count {
            loadThrough((target/size+1)*size+1)
        }
        let last = candidates.count - 1
        guard last >= 0 else { return }
        if target > last && (delta != columns || absolute / columns == last / columns) { return }
        let next = min(target,last)
        guard next != absolute else { return }
        let oldPage = page
        page = next / size
        selected = next % size
        navigated = true
        if page == oldPage && CandidatePanel.shared.select(selected, for:self) { return }
        drawPanel()
    }
    func clicked(_ index:Int) {
        if continuation != nil { _ = acceptContinuation(); return }
        choose(index, explicit:true)
    }

    private func dismissContinuation() {
        guard let old = continuation else { return }
        pending?.cancel()
        pending = nil
        continuation = nil
        if old.visible { CandidatePanel.shared.dismiss(self) }
    }

    private func offer(after text:String, left:String, personal:Bool = true) {
        guard let next = NextPhrase.suggestion(after:text,left:left,options:ranker.options,db:lexicon,
                                               allowPersonal:personal) else { return }
        schedule(Continuation(trigger:String(text.suffix(7)),text:next,end:commitEnd))
    }

    // Validate the insertion point again on Tab or click. Never put a
    // suggestion in the marked range or replace a selection in the host.
    private func position(for item:Continuation) -> NSRange? {
        guard Self.active === self, !composing, !romanMode, ranker.options.nextPhrase,
              !ranker.options.privateMode, let target = client() else { return nil }
        let cursor = target.selectedRange()
        guard cursor.length == 0, cursor.location != NSNotFound,
              item.end == nil || item.end == cursor.location else { return nil }
        if ranker.options.contextual {
            let around = ZCNearby(target,cursor)
            guard around[0].isEmpty ? item.end != nil : around[0].hasSuffix(item.trigger),
                  !around[1].hasPrefix(item.text) else { return nil }
        }
        return cursor
    }

    private func schedule(_ item:Continuation) {
        dismissContinuation()
        continuation = item
        // Skip transient prompts while the next syllable is already being typed.
        let display = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard let cursor = self.position(for:item), let target = self.client() else {
                self.dismissContinuation(); return
            }
            let rect = InputPosition.line(target,documentIndex:cursor.location) ?? self.anchor
            self.continuation?.end = cursor.location
            self.continuation?.visible = true
            CandidatePanel.shared.show(controller:self,caret:rect,spelling:"",choices:[Choice(text:item.text,origin:.continuation)],
                                       page:0,active:0,more:false,privacy:false,expanded:false)
            let expiry = DispatchWorkItem { [weak self] in self?.dismissContinuation() }
            self.pending = expiry
            DispatchQueue.main.asyncAfter(deadline:.now()+7,execute:expiry)
        }
        pending = display
        DispatchQueue.main.asyncAfter(deadline:.now()+0.09,execute:display)
    }

    private func acceptContinuation() -> Bool {
        guard let item = continuation, item.visible, let cursor = position(for:item) else {
            dismissContinuation(); return false
        }
        dismissContinuation()
        sentence.end(); learner.boundary()
        write(item.text)
        commitEnd = cursor.location+item.text.utf16.count
        // A linked poem can continue. Selecting an automatic suggestion
        // must not train a circular association in the personal dictionary.
        offer(after:String(item.text.drop(while:{ !$0.isHan })),left:"",personal:false)
        return true
    }

    private func finish(_ parts:[Piece], explicit:Bool, literal:Bool = false, learning:Bool = true) {
        let text = parts.map(\.text).joined()
        let keys = parts.map(\.code).joined()
        let left = nearby.left
        let offered = initialSuggestion
        let revision = editedFrom
        commitEnd = markedStart.map { $0 + text.utf16.count }
        reset()
        write(text)
        if !literal && learning && !ranker.options.privateMode && keys != text {
            lastConversion = (text,keys,ProcessInfo.processInfo.systemUptime)
        }
        if learning {
            let knownEnglish = ranker.english[text.lowercased()]?.lowercased() == text.lowercased()
            learner.record(parts,explicit:explicit,options:ranker.options,isDomain:ranker.known.contains(text) || knownEnglish,literal:literal,left:left,offered:offered,editedFrom:revision)
            sentence.append(text,counted:learner.lastCounted,options:ranker.options)
            if !literal && keys != text { offer(after:text,left:left) }
        } else { sentence.end(); learner.boundary() }
    }
    private func literal() {
        finish(confirmed + [Piece(text:raw,code:raw)], explicit:true, literal:true)
    }
    private func choose(_ i:Int,explicit:Bool) {
        guard visible.indices.contains(i) else { return }
        if confirmed.isEmpty {
            if let top = candidates.first, ![.pinned,.system,.completion,.symbol,.cloud].contains(top.origin) {
                initialSuggestion = top.text
            } else { initialSuggestion = "" }
        }
        let value = visible[i]
        if value.origin == .cloud { initialSuggestion = "" }
        let used = value.index.map { Int(ZCConsumed(raw.lowercased(),Int32($0))) } ?? raw.count
        let n = used > 0 ? used : raw.count
        let picked = explicit || page > 0 || i > 0
        let rest = String(raw.dropFirst(n).drop(while: { $0 == "'" }))
        var corrected = rest.isEmpty ? value.correctedCode : nil
        if rest.isEmpty, picked, corrected == nil, value.origin == .base,
           value.text.allSatisfy(\.isHan), candidates.contains(where:{ $0.correctedCode != nil }) {
            let full = Spelling(value.text).full
            if ranker.spell.mistake(raw,full) != nil { corrected = full }
        }
        let piece = Piece(text:value.text,code:String(raw.dropLast(rest.count)),selected:picked,
                          correctedCode:corrected)
        if !rest.isEmpty {
            editingPinyin = false
            confirmed.append(piece); raw = rest; caret = rest.count
            undoSegmentFirst = true
            refresh()
        } else {
            finish(confirmed+[piece],explicit:picked,literal:value.origin == .literal,
                   learning:![.system,.emoji,.symbol,.stroke,.radical].contains(value.origin))
        }
    }
    private func flush(keepContinuation:Bool = false) {
        guard composing else { return }
        defer { if !keepContinuation { dismissContinuation() } }
        if isLiteral {
            let top = visible.first?.text ?? ""
            if !top.contains(where: \.isHan) || !top.contains(where: \.isRoman) { literal(); return }
        }
        while composing && !visible.isEmpty { choose(selected,explicit:false) }
        if composing { commitComposition(nil) }
    }
    private func insert(_ c:Character) {
        if raw.count >= 96 { flush(); lastConversion = nil }
        if !composing { readContext() }
        undoSegmentFirst = false
        if caret < raw.count { rememberEdit() }
        raw.insert(c,at:raw.index(raw.startIndex,offsetBy:caret))
        caret += 1; refresh()
    }
    private func rememberEdit() {
        guard editedFrom == nil, ranker.options.learning, ranker.options.correction,
              !ranker.options.privateMode else { return }
        editedFrom = confirmed.map(\.code).joined() + raw
    }
    private func backspace() -> Bool {
        guard composing else {
            var count = 1
            if learner.editableCount > 0, let end = commitEnd, let selection = client()?.selectedRange(),
               selection.location != NSNotFound {
                // A click elsewhere followed by Delete is unrelated to our commit.
                guard NSMaxRange(selection) == end, selection.length <= learner.editableCount else {
                    sentence.end(); learner.boundary(); commitEnd = nil
                    return false
                }
                count = max(1,selection.length)
                commitEnd = end - count
            }
            sentence.erase(count)
            for _ in 0..<count { learner.erased() }
            return false
        }
        if undoSegmentFirst || caret == 0 || raw.isEmpty, let piece = confirmed.popLast() {
            raw = piece.code + raw
            caret = undoSegmentFirst ? raw.count : piece.code.count
            undoSegmentFirst = !confirmed.isEmpty
            if confirmed.isEmpty { initialSuggestion = "" }
        } else if caret > 0 {
            rememberEdit()
            caret -= 1
            raw.remove(at:raw.index(raw.startIndex,offsetBy:caret))
            if raw.isEmpty, let piece = confirmed.popLast() {
                raw = piece.code; caret = raw.count; undoSegmentFirst = !confirmed.isEmpty
            }
        }
        refresh()
        return true
    }
    func settingsChanged() {
        dismissContinuation()
        if !ranker.options.shiftSwitch { romanMode = false }
        shiftTap = ShiftTap()
        editedFrom = nil
        nearby = Surroundings()
        precedingWord = ""
        sentence.reset(); ranker.resetContext()
        lastConversion = nil; readSystemShortcuts()
        learner.forgetTransient()
        if composing { refresh() }
    }
    private func toggleRoman() {
        dismissContinuation()
        // Commit the confirmed prefix and exact remaining keys once. A mode
        // change is not an English vocabulary pick or a spelling correction.
        if composing { commitComposition(nil) }
        sentence.end()
        lastConversion = nil
        commitEnd = nil
        decimal = false
        romanMode.toggle()
        learner.boundary()
        ModeIndicator.show(romanMode ? "英" : "中",at:client(),language:ranker.options)
    }

    override func handle(_ event:NSEvent!, client sender:Any!) -> Bool {
        guard let event else { return false }
        let key = Int(event.keyCode)
        let flags = event.modifierFlags
        if ranker.options.shiftSwitch && shiftTap.handle(event) { toggleRoman() }
        guard event.type == .keyDown else { return false }
        ModeIndicator.dismissLanguage()
        let modifiers = flags.intersection([.command,.option,.control,.shift])
        if let item = continuation {
            let plain = modifiers.isEmpty && !flags.contains(.capsLock)
            if plain && key == 48 && !event.isARepeat && acceptContinuation() { return true }
            if plain && key == 53 && item.visible { dismissContinuation(); return true }
            let separator = (event.characters == "," && item.text.hasPrefix("，")) ||
                            (event.characters == "." && item.text.hasPrefix("。"))
            if !plain || !separator || !ranker.options.punctuation { dismissContinuation() }
        }
        // After commit, plain Delete belongs to the editor. Only an explicit
        // Shift-Delete can turn committed text back into marked pinyin.
        if key == 51, modifiers == [.shift], !composing, !romanMode,
           !flags.contains(.capsLock), !event.isARepeat, restoreConversion() { return true }
        lastConversion = nil
        if composing && (key == 123 || key == 124) && (modifiers == [.option] || (editingPinyin && modifiers.isEmpty)) {
            undoSegmentFirst = false
            caret = min(raw.count,max(0,caret + (key == 123 ? -1 : 1)))
            drawPanel(mark:true)
            return true
        }
        if composing && key == 48 && modifiers == [.option] {
            let previous: Int
            if case .tone(let n) = filter { previous = n } else { previous = 0 }
            applyFilter(previous == 4 ? .normal : .tone(previous + 1))
            return true
        }
        if !romanMode && modifiers == [.option,.shift] && key == 4 {
            lexicon.set("punctuation",!ranker.options.punctuation)
            ranker.options = lexicon.options()
            DistributedNotificationCenter.default().postNotificationName(Location.changed,object:nil,userInfo:nil,deliverImmediately:true)
            ModeIndicator.show(ranker.options.punctuation ? "。" : ".",at:client())
            return true
        }
        if composing && flags.intersection([.command,.option,.control,.shift]) == [.option],
           let c = event.charactersIgnoringModifiers?.first, c.isNumber && c.isASCII {
            insert(c); return true
        }
        if !flags.intersection([.command,.control,.option]).isEmpty {
            if !composing { sentence.end(); learner.boundary() }
            return false
        }
        if romanMode || flags.contains(.capsLock) {
            if composing { literal() }
            sentence.end()
            return false
        }
        let input = event.characters ?? ""
        if key == 51 { decimal = false; return backspace() }
        if composing {
            if key == 49 && modifiers == [.shift] {
                if case .radical = filter { refresh() } else { applyFilter(.radical) }
                return true
            }
            switch key {
            case 36,76:
                if expanded || navigated { choose(selected,explicit:true) } else { literal() }
                return true
            case 49: choose(selected, explicit:expanded || navigated || selected != 0); return true
            case 53:
                if editingPinyin { leavePinyinEditing(); return true }
                if case .normal = filter {
                    if expanded { toggleGrid() } else { cancel() }
                } else { refresh() }
                return true
            case 123,124:
                navigate(key == 123 ? -1 : 1)
                return true
            case 115: undoSegmentFirst = false; caret = 0; drawPanel(mark:true); return true
            case 119: undoSegmentFirst = false; caret = raw.count; drawPanel(mark:true); return true
            case 117:
                if caret < raw.count { rememberEdit(); undoSegmentFirst = false; raw.remove(at:raw.index(raw.startIndex,offsetBy:caret)); refresh() }
                return true
            case 125:
                if editingPinyin { leavePinyinEditing() }
                else if expanded { navigate(columns) }
                else if !event.isARepeat { toggleGrid() }
                return true
            case 126:
                if expanded { navigate(-columns) }
                else if !event.isARepeat {
                    if editingPinyin { leavePinyinEditing(); return true }
                    editingPinyin = true
                    undoSegmentFirst = false
                    drawPanel(mark:true)
                }
                return true
            case 48: navigate(flags.contains(.shift) ? -1 : 1); return true
            case 116: turn(-1); return true
            case 121: turn(1); return true
            default: break
            }
            if input == "[" || (input == "-" && (!isLiteral || expanded)) { turn(-1); return true }
            if input == "]" || (input == "=" && (!isLiteral || expanded)) { turn(1); return true }
        }
        guard input.count == 1, let c = input.first else {
            if composing { flush() }
            sentence.end(); learner.boundary()
            return false
        }
        if c.isRoman || (c == "'" && composing) {
            decimal = false; insert(c); return true
        }
        if c.isNumber && c.isASCII {
            if composing {
                if !expanded && (isLiteral || c == "0" || raw.lowercased() == "qwen" || raw.lowercased() == "gpt") {
                    insert(c)
                } else if let n = c.wholeNumberValue, (1...columns).contains(n) {
                    choose((selected/columns)*columns+n-1,explicit:true)
                } else {
                    flush(); write(input)
                }
                return true
            }
            sentence.end(); learner.boundary(); decimal = true
            return false
        }
        if isLiteral && (c == "-" || c == "_" || c == "." && raw.last?.isNumber == true) {
            insert(c); return true
        }
        if composing { flush(keepContinuation:ranker.options.punctuation && (c == "," || c == ".")) }
        sentence.end(); learner.boundary()
        let afterDigit = decimal
        decimal = false
        guard ranker.options.punctuation, !(afterDigit && ".,:".contains(c)) else { return false }
        let table: [Character:String] = [",":"，",".":"。","?":"？","!":"！",":":"：",";":"；",
              "(":"（",")":"）","[":"【","]":"】","<":"《",">":"》","\\":"、","~":"～","^":"……","_":"——"]
        if let punct = table[c] { write(punct); return true }
        if c == "\"" { write(openDouble ? "“":"”"); openDouble.toggle(); return true }
        if c == "'" { write(openSingle ? "‘":"’"); openSingle.toggle(); return true }
        return false
    }
    override func menu() -> NSMenu! {
        let m = NSMenu()
        m.addItem(withTitle:"EigenType 设置与个人词库…",action:#selector(showCenter(_:)),keyEquivalent:"")
        m.addItem(withTitle:"学习选中文字",action:#selector(learnSelection(_:)),keyEquivalent:"")
        let priv = m.addItem(withTitle:"隐私模式",action:#selector(togglePrivacy(_:)),keyEquivalent:"")
        priv.state = ranker.options.privateMode ? .on : .off
        m.addItem(.separator())
        m.addItem(withTitle: (Self.active ?? self).romanMode ? "切换到中文" : "切换到英文",action:#selector(mode(_:)),keyEquivalent:"")
        m.addItem(withTitle:"切回苹果简体拼音",action:#selector(useApple(_:)),keyEquivalent:"")
        return m
    }
    @objc func learnSelection(_ sender:Any?) {
        let context = (sender as? NSDictionary)?[kIMKCommandClientName] as? IMKTextInput
        guard let target = context ?? client() else { return }
        let flags = lexicon.options()
        guard !flags.privateMode else { ModeIndicator.show("隐私模式已开启",at:target); return }
        let range = target.selectedRange()
        guard range.location != NSNotFound, (1...16000).contains(range.length),
              let selection = target.attributedSubstring(from:range)?.string, !selection.isEmpty else {
            ModeIndicator.show("请先选中文字，或在设置中粘贴学习",at:target)
            return
        }
        sentence.end()
        let parts = Passage.extract(selection,explicit:true)
        let saved = lexicon.remember(parts,onlyNew:true)
        ranker.resetContext()
        ModeIndicator.show(saved == 0 ? "未发现合适的短语" : "已学习 \(saved) 个词语和表达",at:target)
    }
    @objc func useApple(_ sender:Any?) {
        DispatchQueue.main.async { AppleInput.selectPinyin() }
    }
    @objc func showCenter(_ sender:Any?) {
        NSWorkspace.shared.open(Location.center)
    }
    @objc func togglePrivacy(_ sender:Any?) {
        lexicon.set("privateMode",!ranker.options.privateMode)
        ranker.options = lexicon.options(); settingsChanged()
        DistributedNotificationCenter.default().postNotificationName(Location.changed,object:nil,userInfo:nil,deliverImmediately:true)
    }
    @objc func mode(_ sender:Any?) { (Self.active ?? self).toggleRoman() }
}

enum ModeIndicator {
    private static var panel: NSPanel?
    private static var languageVisible = false
    static func dismissLanguage() {
        guard languageVisible else { return }
        panel?.orderOut(nil)
        panel = nil
        languageVisible = false
    }
    static func show(_ mode:String, at client:IMKTextInput?,language options:Options? = nil) {
        let line = client.flatMap { InputPosition.line($0) }
        let point = line?.origin
        panel?.orderOut(nil)
        let brief = options != nil
        let font = NSFont.systemFont(ofSize:brief ? 13 : mode.count > 2 ? 13:16,weight:.semibold)
        let width:CGFloat = brief ? 42:max(36,ceil((mode as NSString).size(withAttributes:[.font:font]).width)+20)
        let height:CGFloat = brief ? 26:32
        let screen = point.flatMap { p in NSScreen.screens.first { $0.frame.contains(p) } }?.visibleFrame
            ?? NSScreen.main?.visibleFrame ?? .zero
        let p = point ?? NSPoint(x:screen.midX-width/2,y:screen.minY+90)
        let x = min(max(screen.minX+4,p.x),screen.maxX-width-4)
        let above = p.y-height-7 < screen.minY+4
        let y = above ? (line?.maxY ?? p.y)+7 : p.y-height-7
        let panel = NSPanel(contentRect:NSRect(x:x.rounded(),y:min(screen.maxY-height-4,y.rounded()),width:width,height:height),
                          styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        guard let host = panel.contentView else { return }
        panel.animationBehavior = .none
        panel.isOpaque = false; panel.backgroundColor = .clear
        host.wantsLayer = true
        if let options {
            GlassBadge.install(in:host,options:options,above:above)
        } else {
            host.layer?.cornerRadius = 8
            host.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.74).cgColor
        }
        let text = NSTextField(labelWithString:mode)
        text.font = font; text.alignment = .center
        text.textColor = brief ? .labelColor:.white
        let h = ceil(text.intrinsicContentSize.height)
        text.frame = NSRect(x:0,y:floor((height-h)/2),width:width,height:h)
        if brief { text.setAccessibilityLabel(mode == "中" ? "中文":"英文") }
        host.addSubview(text)
        panel.level = .popUpMenu; panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true; panel.orderFrontRegardless()
        self.panel = panel
        languageVisible = brief
        DispatchQueue.main.asyncAfter(deadline:.now()+(brief ? 0.44:mode.count > 2 ? 2:0.65)) {
            guard self.panel === panel else { return }
            func hide() {
                guard self.panel === panel else { return }
                panel.orderOut(nil)
                self.panel = nil
                languageVisible = false
            }
            guard brief, Motion.enabled else { hide(); return }
            NSAnimationContext.runAnimationGroup { group in
                group.duration = 0.11
                panel.animator().alphaValue = 0
            } completionHandler: { hide() }
        }
    }
}
