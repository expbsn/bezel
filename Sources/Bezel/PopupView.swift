import SwiftUI
import BezelCore

/// Black shape hanging from the top edge of the screen, with small inward curves
/// at the top corners so it blends into the notch / menu bar.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let t = min(topRadius, w / 4, h)
        let b = max(0, min(bottomRadius, (w - 2 * t) / 2, h - t))
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY + t), control: CGPoint(x: rect.minX + t, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + t, y: rect.minY + h - b))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t + b, y: rect.minY + h), control: CGPoint(x: rect.minX + t, y: rect.minY + h))
        p.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.minY + h))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - t, y: rect.minY + h - b), control: CGPoint(x: rect.maxX - t, y: rect.minY + h))
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - t, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

final class PopupModel: ObservableObject {
    enum Phase: Equatable {
        /// Quiz: waiting for an answer.
        case question
        /// Quiz: answer revealed without typing, user grades themselves.
        case revealed
        /// Quiz: typed answer was checked.
        case checked(AnswerChecker.Verdict)
        /// Show mode: both sides visible.
        case display
        /// A plain message (e.g. no decks yet).
        case message
    }

    enum Action {
        case submit, knewIt, again, continueAfterWrong, overrideCorrect, later, close, focus
    }

    @Published var prompt = ""
    @Published var answer = ""
    @Published var deckTitle = ""
    @Published var phase: Phase = .question
    @Published var input = ""
    /// An input method (Japanese, Chinese, …) is still composing: `input` stays empty until it commits.
    @Published var composing = false
    @Published var expanded = false
    @Published var isKey = false
    @Published var focusRequest = 0

    var hotkeyLabel = "ctrl + shift + space"
    /// README images: ImageRenderer cannot draw text fields.
    var isPreview = false
    /// README animation: how far the card is out of the notch (0…1), drawn without SwiftUI animation.
    var previewReveal: CGFloat?
    var previewCaret = true
    var collapsedSize = CGSize(width: 200, height: 0)
    var topInset: CGFloat = 14
    var onAction: (Action) -> Void = { _ in }

    static let width: CGFloat = 440
    static let ear: CGFloat = 10
}

struct PopupView: View {
    @ObservedObject var model: PopupModel
    @FocusState private var fieldFocused: Bool

    private let ear = PopupModel.ear

    /// 0 = inside the notch, 1 = fully out.
    private var reveal: CGFloat { model.previewReveal ?? (model.expanded ? 1 : 0) }

    var body: some View {
        let r = reveal
        return content
            .padding(.top, model.topInset)
            .padding(.bottom, 18)
            .padding(.horizontal, 28 + ear)
            .frame(width: PopupModel.width + 2 * ear)
            .opacity(model.previewReveal == nil ? r : min(1, max(0, (r - 0.45) / 0.55)))
            .scaleEffect(0.85 + 0.15 * r, anchor: .top)
            .background(alignment: .top) {
                GeometryReader { geo in
                    NotchShape(topRadius: ear, bottomRadius: 10 + 14 * r)
                        .fill(Color.black)
                        .frame(width: model.collapsedSize.width + 2 * ear + (geo.size.width - model.collapsedSize.width - 2 * ear) * r,
                               height: model.collapsedSize.height + (geo.size.height - model.collapsedSize.height) * r)
                        .frame(maxWidth: .infinity, alignment: .top)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
            .onTapGesture { model.onAction(.focus) }
            .onReceive(model.$focusRequest.dropFirst()) { _ in
                DispatchQueue.main.async { fieldFocused = true }
            }
    }

    @ViewBuilder private var content: some View {
        VStack(spacing: 10) {
            if !model.deckTitle.isEmpty {
                Text(model.deckTitle)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white.opacity(0.28))
                    .lineLimit(1)
            }

            Text(markdown(model.prompt))
                .font(.system(size: model.prompt.count > 60 ? 20 : 26, weight: .semibold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            below
                .padding(.top, 2)

            hint
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var below: some View {
        switch model.phase {
        case .question:
            ZStack {
                if model.input.isEmpty && !model.composing {
                    Text(tr("Answer", "Antwort"))
                        .foregroundColor(.white.opacity(0.25))
                        .allowsHitTesting(false)
                }
                if model.isPreview, model.isKey {
                    // A drawn stand-in for the focused field: typed text and the caret.
                    HStack(spacing: 1) {
                        Text(model.input).foregroundColor(.white.opacity(0.85))
                        Rectangle().fill(Color.accentColor).frame(width: 2, height: 20)
                            .opacity(model.previewCaret ? 1 : 0)
                    }
                }
                if !model.isPreview {
                    TextField("", text: $model.input)
                        .textFieldStyle(.plain)
                        .foregroundColor(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .focused($fieldFocused)
                }
            }
            .font(.system(size: 17))

        case .revealed, .display:
            answerText(opacity: 0.6)
            if model.phase == .revealed {
                HStack(spacing: 24) {
                    smallButton(tr("Again (1)", "Nochmal (1)")) { model.onAction(.again) }
                    smallButton(tr("Knew it (enter)", "Gewusst (enter)")) { model.onAction(.knewIt) }
                }
                .padding(.top, 4)
            }

        case .checked(let verdict):
            if verdict == .wrong {
                Text(model.input)
                    .font(.system(size: 15))
                    .strikethrough()
                    .foregroundColor(.white.opacity(0.3))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                answerText(opacity: 0.7)
                HStack(spacing: 24) {
                    smallButton(tr("Continue (enter)", "Weiter (enter)")) { model.onAction(.continueAfterWrong) }
                    smallButton(tr("I was right (cmd + enter)", "War doch richtig (cmd + enter)")) { model.onAction(.overrideCorrect) }
                }
                .padding(.top, 4)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("✓").font(.system(size: 17, weight: .semibold)).foregroundColor(.white.opacity(0.85))
                    answerText(opacity: 0.6)
                }
            }

        case .message:
            answerText(opacity: 0.6)
        }
    }

    @ViewBuilder private var hint: some View {
        let text: String = {
            switch model.phase {
            case .question:
                return model.isKey
                    ? tr("enter: check · empty + enter: show answer · esc: later", "enter: prüfen · leer + enter: Lösung zeigen · esc: später")
                    : tr("\(model.hotkeyLabel) or click to answer", "\(model.hotkeyLabel) oder klicken zum Antworten")
            case .display, .message:
                return model.isKey ? tr("enter: done", "enter: fertig") : tr("\(model.hotkeyLabel): done", "\(model.hotkeyLabel): fertig")
            case .revealed, .checked(.wrong):
                return model.isKey ? "" : tr("\(model.hotkeyLabel): continue", "\(model.hotkeyLabel): weiter")
            case .checked:
                return model.phase == .checked(.almost) ? tr("almost – mind the spelling", "fast – achte auf die Schreibweise") : ""
            }
        }()
        if !text.isEmpty {
            Text(text)
                .font(.system(size: 10.5))
                .foregroundColor(.white.opacity(0.25))
        }
    }

    private func answerText(opacity: Double) -> some View {
        Text(markdown(model.answer))
            .font(.system(size: 17))
            .foregroundColor(.white.opacity(opacity))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.45))
        }
        .buttonStyle(.plain)
    }

    private func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
}
