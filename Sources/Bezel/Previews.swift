import AppKit
import SwiftUI
import BezelCore

/// `Bezel --render-previews <folder>` writes PNGs of the widget for the README.
enum PreviewRenderer {
    @MainActor static func run(into folder: String) {
        let url = URL(fileURLWithPath: folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let states: [(String, String, String, PopupModel.Phase, String)] = [
            ("question", "今週", "this week\nこんしゅう", .question, ""),
            ("wrong", "今週", "this week\nこんしゅう", .checked(.wrong), "next week"),
            ("revealed", "eventually", "schließlich, irgendwann\nnot \"possibly\"", .revealed, ""),
        ]
        for (name, prompt, answer, phase, input) in states {
            let model = PopupModel()
            model.prompt = prompt
            model.answer = answer
            model.deckTitle = "日本語"
            model.phase = phase
            model.input = input
            model.expanded = true
            model.isPreview = true
            model.topInset = 22
            let view = PopupView(model: model).fixedSize().padding(.horizontal, 40).padding(.bottom, 40)
                .background(Color(white: 0.93))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: url.appendingPathComponent("\(name).png"))
        }
    }
}

/// `Bezel --render-hero <folder>` writes the frames of the README animation and `frames.txt`
/// (file name and duration in ms per line); `scripts/make-hero.sh` turns them into `docs/hero.webp`.
enum HeroRenderer {
    struct Shot {
        var reveal: CGFloat
        var phase: PopupModel.Phase = .question
        var input = ""
        var focused = false
        var caret = true
        var ms: Int
    }

    struct Scene: View {
        let model: PopupModel
        static let size = CGSize(width: 880, height: 420)

        var body: some View {
            ZStack(alignment: .top) {
                Wallpaper()
                WorkWindow().padding(.top, 118)
                PopupView(model: model).frame(width: 620, height: 360, alignment: .top)
            }
            .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    /// A calm, colourful desktop.
    struct Wallpaper: View {
        var body: some View {
            ZStack {
                LinearGradient(colors: [Color(red: 0.16, green: 0.17, blue: 0.42), Color(red: 0.36, green: 0.25, blue: 0.55)],
                               startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Color(red: 1.0, green: 0.55, blue: 0.52).opacity(0.9), .clear],
                               center: UnitPoint(x: 0.08, y: 1.05), startRadius: 0, endRadius: 520)
                RadialGradient(colors: [Color(red: 1.0, green: 0.78, blue: 0.45).opacity(0.75), .clear],
                               center: UnitPoint(x: 0.95, y: 1.1), startRadius: 0, endRadius: 460)
                RadialGradient(colors: [Color(red: 0.35, green: 0.65, blue: 1.0).opacity(0.55), .clear],
                               center: UnitPoint(x: 0.92, y: 0.0), startRadius: 0, endRadius: 420)
            }
        }
    }

    /// Something you are working on while the card drops in.
    struct WorkWindow: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) {
                    ForEach(0..<3) { _ in Circle().fill(Color.black.opacity(0.12)).frame(width: 11, height: 11) }
                }
                .padding(.horizontal, 14)
                .frame(height: 34)
                VStack(alignment: .leading, spacing: 11) {
                    bar(0.42, height: 13, opacity: 0.3).padding(.bottom, 6)
                    ForEach(Array([0.96, 0.9, 0.97, 0.62].enumerated()), id: \.offset) { bar($0.element) }
                    Spacer().frame(height: 6)
                    ForEach(Array([0.93, 0.99, 0.88, 0.95, 0.4].enumerated()), id: \.offset) { bar($0.element) }
                }
                .padding(.horizontal, 44)
                .padding(.top, 22)
                Spacer(minLength: 0)
            }
            .frame(width: 640, height: 420, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(white: 0.985))
                .shadow(color: .black.opacity(0.25), radius: 30, y: 12))
        }

        private func bar(_ width: CGFloat, height: CGFloat = 8, opacity: Double = 0.12) -> some View {
            RoundedRectangle(cornerRadius: height / 2).fill(Color.black.opacity(opacity))
                .frame(width: 552 * width, height: height)
        }
    }

    static func shots(typing text: String, result: AnswerChecker.Verdict) -> [Shot] {
        var shots = [Shot(reveal: 0, ms: 700)]
        let open = 14
        for i in 1...open {
            let t = CGFloat(i) / CGFloat(open)
            // ease out with a small overshoot, like the spring in the app
            let c: CGFloat = 1.3
            let v = 1 + (c + 1) * pow(t - 1, 3) + c * pow(t - 1, 2)
            shots.append(Shot(reveal: v, ms: 30))
        }
        shots.append(Shot(reveal: 1, ms: 1300))
        shots.append(Shot(reveal: 1, focused: true, ms: 450))
        shots.append(Shot(reveal: 1, focused: true, caret: false, ms: 350))
        var typed = ""
        for (i, ch) in text.enumerated() {
            typed.append(ch)
            shots.append(Shot(reveal: 1, input: typed, focused: true, ms: ch == " " ? 170 : [110, 140, 95, 160, 120][i % 5]))
        }
        shots.append(Shot(reveal: 1, input: typed, focused: true, caret: false, ms: 300))
        shots.append(Shot(reveal: 1, input: typed, focused: true, ms: 350))
        shots.append(Shot(reveal: 1, phase: .checked(result), input: typed, focused: true, ms: result == .wrong ? 2600 : 2000))
        let close = 10
        for i in 1...close {
            let t = CGFloat(i) / CGFloat(close)
            shots.append(Shot(reveal: 1 - t * t * t, phase: .checked(result), input: typed, focused: true, ms: 30))
        }
        shots.append(Shot(reveal: 0, ms: 500))
        return shots
    }

    @MainActor static func run(into folder: String) {
        let url = URL(fileURLWithPath: folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let cards: [(String, String, String, AnswerChecker.Verdict)] = [
            ("今週", "this week\nこんしゅう", "this week", .correct),
            ("猫", "cat\nねこ", "dog", .wrong),
        ]
        var list = ""
        var n = 0
        for (prompt, answer, typing, verdict) in cards {
            for shot in shots(typing: typing, result: verdict) {
                let model = PopupModel()
                model.prompt = prompt
                model.answer = answer
                model.deckTitle = "日本語"
                model.phase = shot.phase
                model.input = shot.input
                model.isKey = shot.focused
                model.previewCaret = shot.caret
                model.isPreview = true
                model.previewReveal = shot.reveal
                model.collapsedSize = CGSize(width: 190, height: 32)
                model.topInset = 42
                let renderer = ImageRenderer(content: Scene(model: model))
                renderer.scale = 2
                guard let cg = renderer.cgImage,
                      let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { continue }
                let name = String(format: "%03d.png", n)
                try? png.write(to: url.appendingPathComponent(name))
                list += "\(name) \(shot.ms)\n"
                n += 1
            }
        }
        try? list.write(to: url.appendingPathComponent("frames.txt"), atomically: true, encoding: .utf8)
    }
}
