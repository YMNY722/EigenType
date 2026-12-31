import Cocoa
import QuartzCore

/// The transparent window reserves space once. Core Animation moves the actual
/// rounded panel inside that space without asking the host app to redraw.
final class CandidatePanel: NSPanel {
    static let shared = CandidatePanel()
    private let canvas = CandidateView(frame:.zero)
    private weak var owner: EigenTypeInputController?
    private var above = false
    private var layoutID = 0
    private var lastFold = Motion.instant
    private var target = CGRect.zero
    private let margin:CGFloat = 19

    private init() {
        super.init(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isFloatingPanel = true
        hidesOnDeactivate = false
        isOpaque = false
        hasShadow = false
        backgroundColor = .clear
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.transient]
        level = .popUpMenu
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = canvas
        canvas.onPick = { [weak self] index in self?.owner?.clicked(index) }
        canvas.onExpand = { [weak self] in self?.owner?.toggleGrid() }
        canvas.onStep = { [weak self] step in self?.owner?.navigate(step) }
        canvas.onPage = { [weak self] step in self?.owner?.turn(step) }
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func dismiss(_ requester: EigenTypeInputController) {
        if owner === requester {
            layoutID += 1
            orderOut(nil)
            owner = nil
            Motion.transaction { canvas.clear() }
        }
    }
    func select(_ index:Int, for requester: EigenTypeInputController) -> Bool {
        guard owner === requester, isVisible else { return false }
        return canvas.select(index)
    }
    private func local(_ screenRect:CGRect) -> CGRect {
        CGRect(x:screenRect.minX-frame.minX,y:frame.maxY-screenRect.maxY,
               width:screenRect.width,height:screenRect.height)
    }
    private func global(_ rect:CGRect) -> CGRect {
        CGRect(x:frame.minX+rect.minX,y:frame.maxY-rect.maxY,width:rect.width,height:rect.height)
    }
    private func fit(_ rect:CGRect) {
        let outer = rect.insetBy(dx:-margin,dy:-margin)
        if frame != outer { setFrame(outer,display:false) }
    }
    func show(controller: EigenTypeInputController, caret: NSRect, spelling: String, choices: [Choice],
              page: Int, active: Int, more: Bool, privacy: Bool, expanded: Bool) {
        let fresh = owner !== controller || !isVisible
        let style = ranker.options.panelStyle
        let fold = !fresh && expanded != canvas.expanded && spelling == canvas.spelling
        let typing = !fresh && !expanded && !canvas.expanded && style == canvas.style
            && page == canvas.page && spelling != canvas.spelling
        let pageChange = !fresh && !fold && canvas.spelling == spelling && canvas.page != page
        let pageDirection = page > canvas.page ? 1 : -1
        let old = fresh ? .zero : global(canvas.visualFrame)
        let previousTarget = target
        canvas.style = style
        canvas.glassProfile = ranker.options.glassProfile
        canvas.glassFinish = ranker.options.glassFinish
        canvas.glassTransparency = ranker.options.glassTransparency
        let located = caret != .zero
        let screen = located ? (NSScreen.screens.first { $0.frame.contains(NSPoint(x:caret.origin.x,y:caret.midY)) } ?? NSScreen.main) : NSScreen.main
        let safe = (screen?.visibleFrame ?? NSRect(x:0,y:0,width:1440,height:880)).insetBy(dx:5,dy:5)
        let size = canvas.prepare(spelling:spelling,values:choices,page:page,active:active,more:more,
            privacy:privacy,expanded:expanded,width:safe.width,minWidth:pageChange ? previousTarget.width:0)
        // Choose the side before the first keystroke can open a five-row list.
        // A panel near the Dock grows upward, without jumping over the caret.
        let roomBelow = caret.minY - safe.minY - 5
        let roomAbove = safe.maxY - caret.maxY - 5
        if fresh || !fold && !pageChange {
            let needed = choices.first?.origin == .continuation ? size.height : CandidateView.fullHeight
            above = roomBelow < needed && roomAbove > roomBelow
        }
        if !above && roomBelow < size.height && roomAbove > roomBelow { above = true }
        if above && roomAbove < size.height && roomBelow > roomAbove { above = false }
        // A client with no text geometry still gets a usable, stationary
        // candidate list. Never take a position from the pointer.
        let y = located ? (above ? caret.maxY+5 : caret.minY-5-size.height) : safe.minY+32
        let x = located ? min(max(caret.minX-7,safe.minX),safe.maxX-size.width) : safe.midX-size.width/2
        target = CGRect(origin:CGPoint(x:x.rounded(),y:min(max(y,safe.minY),safe.maxY-size.height).rounded()),size:size)
        owner = controller
        layoutID += 1
        let key = layoutID
        let motion = fold ? lastFold.fold(style,open:expanded,from:old.height,to:size.height,glass:canvas.glassProfile)
                          : typing ? Motion.typing(style,from:old,to:target,glass:canvas.glassProfile) : .instant
        lastFold = motion
        Motion.transaction {
            // Keep the old pixels on screen until the reveal or retreat has ended.
            let animated = motion.seconds > 0
            fit(animated ? previousTarget.union(target).union(old).integral : target)
            let end = local(target)
            // Register before adding any animations. Otherwise AppKit can shrink
            // the backing window in the very first frame of the closing spring.
            if animated {
                CATransaction.setCompletionBlock { [weak self] in
                    DispatchQueue.main.async {
                        guard let self, self.layoutID == key else { return }
                        Motion.transaction {
                            self.fit(self.target)
                            self.canvas.settle(in:self.local(self.target))
                        }
                    }
                }
            }
            canvas.render(in:end,from:animated ? local(old):end,motion:motion,
                          scale:screen?.backingScaleFactor ?? 2)
            if fresh { canvas.appear(above:above) }
            if pageChange { Motion.turn(canvas.grid,style:style,direction:pageDirection) }
        }
        if fresh { orderFrontRegardless() }
    }
}
