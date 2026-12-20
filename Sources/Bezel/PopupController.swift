import AppKit
import SwiftUI
import BezelCore

/// Borderless panel that can take keyboard input without activating Bezel,
/// so the app you are working in stays in front.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // Allow the panel to sit on top of the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class PopupController {
    enum Outcome { case correct, wrong, later, shown }

    private let panel: NotchPanel
    private let model = PopupModel()
    private let hosting: FirstMouseHostingView<PopupView>
    private var completion: ((Outcome, Int) -> Void)?
    private var shownAt = Date()
    /// First moment the card had the keyboard: when you started answering.
    private var engagedAt: Date?
    private var autoClose: DispatchWorkItem?
    private var keyMonitor: Any?
    private(set) var isVisible = false
    private var mode: StudyMode = .quiz

    init() {
        panel = NotchPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 100),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        // "Hide Others" (⌥⌘H) in another app hides Bezel too: the card must stay, it counts as open until answered.
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = false

        hosting = FirstMouseHostingView(rootView: PopupView(model: model))
        panel.contentView = hosting

        model.onAction = { [weak self] in self?.handle($0) }

        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: panel, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.model.isKey = true
            if self.engagedAt == nil { self.engagedAt = Date() }
            if self.model.phase == .question { self.model.focusRequest += 1 }
        }
        // Marked text from an input method changes the field editor without reaching `input`.
        NotificationCenter.default.addObserver(forName: NSText.didChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let editor = note.object as? NSTextView, editor.window === self.panel else { return }
            let composing = editor.hasMarkedText()
            if self.model.composing != composing { self.model.composing = composing }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            self?.model.isKey = false
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible, self.panel.isKeyWindow else { return event }
            return self.handleKey(event) ? nil : event
        }
    }

    // MARK: Showing

    func present(_ item: StudyItem, mode: StudyMode, hotkeyLabel: String, completion: @escaping (Outcome, Int) -> Void) {
        self.mode = mode
        model.prompt = item.prompt
        model.answer = item.answer
        model.deckTitle = item.card.deckTitle
        model.phase = mode == .quiz ? .question : .display
        show(hotkeyLabel: hotkeyLabel, completion: completion)
    }

    func presentMessage(_ title: String, _ text: String, hotkeyLabel: String) {
        model.prompt = title
        model.answer = text
        model.deckTitle = ""
        model.phase = .message
        show(hotkeyLabel: hotkeyLabel) { _, _ in }
    }

    private func show(hotkeyLabel: String, completion: @escaping (Outcome, Int) -> Void) {
        autoClose?.cancel()
        self.completion = completion
        shownAt = Date()
        engagedAt = nil
        model.hotkeyLabel = hotkeyLabel
        model.input = ""
        model.composing = false
        model.expanded = false
        model.isKey = false

        let screen = Self.targetScreen()
        if let notch = Self.notchSize(of: screen) {
            model.collapsedSize = notch
            model.topInset = notch.height + 10
        } else {
            model.collapsedSize = CGSize(width: 180, height: 0)
            model.topInset = 16
        }

        layout(on: screen)
        isVisible = true
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { self.model.expanded = true }
        }
    }

    /// A card counts as open until it is answered. If something still took it off the screen, put it back.
    func bringBack() {
        guard isVisible, !panel.isVisible else { return }
        layout(on: Self.targetScreen())
        panel.orderFrontRegardless()
    }

    /// Sizes the panel to the content and pins it to the top centre of the screen.
    private func layout(on screen: NSScreen? = nil) {
        let screen = screen ?? panel.screen ?? Self.targetScreen()
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let frame = NSRect(x: (screen.frame.midX - size.width / 2).rounded(),
                           y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
    }

    private func setPhase(_ phase: PopupModel.Phase) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { model.phase = phase }
        DispatchQueue.main.async { self.layout() }
    }

    /// Hotkey pressed while a card is visible.
    func hotkeyPressed() {
        guard isVisible else { return }
        if !panel.isKeyWindow, model.phase == .question {
            focus()
        } else {
            primaryAction()
        }
    }

    /// For screenshots during development: `--show-now --demo-answer "text"`.
    func debugAnswer(_ text: String) {
        model.input = text
        handle(.submit)
    }

    /// For screenshots: the answer field focused and holding `text`, nothing checked.
    func debugType(_ text: String) {
        focus()
        model.input = text
    }

    /// For checking input methods: `text` as still-composing (marked) text, the way a Japanese IME holds it.
    func debugCompose(_ text: String) {
        focus()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            (self.panel.firstResponder as? NSTextView)?.setMarkedText(
                text, selectedRange: NSRange(location: text.utf16.count, length: 0),
                replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    private func focus() {
        panel.makeKeyAndOrderFront(nil)
        model.focusRequest += 1
    }

    // MARK: Input

    private func primaryAction() {
        switch model.phase {
        case .question: handle(.submit)
        case .revealed: handle(.knewIt)
        case .checked(.wrong): handle(.continueAfterWrong)
        case .checked: finish(.correct)
        case .display: finish(.shown)
        case .message: finish(.later)
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        // While an input method is composing (Japanese, Chinese, …), return and esc belong to it:
        // the first return turns つく into 着く, it must not check an answer that is still empty.
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        let cmd = event.modifierFlags.contains(.command)
        switch Int(event.keyCode) {
        case 36, 76: // return, enter
            if cmd, model.phase == .checked(.wrong) { handle(.overrideCorrect) } else { primaryAction() }
            return true
        case 53: // esc
            switch model.phase {
            case .question, .revealed, .message: handle(.later)
            case .checked(.wrong): handle(.continueAfterWrong)
            case .checked: finish(.correct)
            case .display: finish(.shown)
            }
            return true
        case 18, 123: // "1", left arrow
            if model.phase == .revealed { handle(.again); return true }
        case 19, 124: // "2", right arrow
            if model.phase == .revealed { handle(.knewIt); return true }
        default: break
        }
        return false
    }

    private func handle(_ action: PopupModel.Action) {
        switch action {
        case .focus:
            if !panel.isKeyWindow { focus() }
        case .submit:
            let typed = model.input.trimmingCharacters(in: .whitespacesAndNewlines)
            if typed.isEmpty {
                setPhase(.revealed)
            } else {
                let verdict = AnswerChecker.check(typed, against: model.answer)
                setPhase(.checked(verdict))
                if verdict != .wrong { scheduleAutoClose(after: verdict == .correct ? 1.3 : 2.8) }
            }
        case .knewIt, .overrideCorrect:
            finish(.correct)
        case .again, .continueAfterWrong:
            finish(.wrong)
        case .later:
            finish(.later)
        case .close:
            finish(.shown)
        }
    }

    private func scheduleAutoClose(after seconds: TimeInterval) {
        autoClose?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.finish(.correct) }
        autoClose = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func finish(_ outcome: Outcome) {
        guard isVisible else { return }
        autoClose?.cancel()
        isVisible = false
        let done = completion
        completion = nil
        // Time spent on the card: from when you started answering (or, if you never had to, from when it
        // appeared), capped so that a card left standing does not count as learning.
        let cap: TimeInterval = model.phase == .display ? 30 : 90
        let seconds = Int(min(max(Date().timeIntervalSince(engagedAt ?? shownAt), 0), cap).rounded())
        withAnimation(.easeIn(duration: 0.22)) { model.expanded = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [weak self] in
            guard let self, !self.isVisible else { return }
            self.panel.orderOut(nil)
        }
        done?(outcome, seconds)
    }

    // MARK: Screen geometry

    /// The screen the mouse is on, so the card appears where you are working.
    static func targetScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    static func notchSize(of screen: NSScreen) -> CGSize? {
        guard screen.safeAreaInsets.top > 0,
              let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return nil }
        return CGSize(width: screen.frame.width - left.width - right.width, height: screen.safeAreaInsets.top)
    }
}
