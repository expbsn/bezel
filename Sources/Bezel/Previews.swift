import AppKit
import SwiftUI
import BezelCore

/// `Bezel --render-previews <folder>` writes PNGs of the widget for the README.
enum PreviewRenderer {
    @MainActor static func run(into folder: String) {
        let url = URL(fileURLWithPath: folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let states: [(String, String, String, PopupModel.Phase, String)] = [
            ("question", "la casa", "the house\nPlural: las casas", .question, ""),
            ("wrong", "la casa", "the house\nPlural: las casas", .checked(.wrong), "the car"),
            ("revealed", "eventually", "schließlich, irgendwann\nnot \"possibly\"", .revealed, ""),
        ]
        for (name, prompt, answer, phase, input) in states {
            let model = PopupModel()
            model.prompt = prompt
            model.answer = answer
            model.deckTitle = "Spanish"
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
