import AppKit
import Carbon.HIToolbox
import BezelCore

// MARK: - Localisation (English / German)

enum Lang {
    static let german = Locale.preferredLanguages.first?.hasPrefix("de") ?? false
}

/// `tr("English", "Deutsch")`
func tr(_ en: String, _ de: String) -> String { Lang.german ? de : en }

// MARK: - Settings

struct HotkeyPreset {
    /// Written out, e.g. "ctrl + shift + space": easier to read than ⌃⇧ symbols.
    let label: String
    let keyCode: UInt32
    let modifiers: UInt32

    // Not ctrl + space / ctrl + option + space: macOS uses those to switch the keyboard language.
    static let all: [HotkeyPreset] = [
        HotkeyPreset(label: tr("ctrl + shift + space", "ctrl + shift + Leertaste"),
                     keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | shiftKey)),
        HotkeyPreset(label: tr("ctrl + option + cmd + space", "ctrl + option + cmd + Leertaste"),
                     keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey | cmdKey)),
        HotkeyPreset(label: "ctrl + option + B", keyCode: UInt32(kVK_ANSI_B), modifiers: UInt32(controlKey | optionKey)),
        HotkeyPreset(label: "ctrl + shift + B", keyCode: UInt32(kVK_ANSI_B), modifiers: UInt32(controlKey | shiftKey)),
    ]
}

final class Settings {
    private let d = UserDefaults.standard

    var mode: StudyMode {
        get { StudyMode(rawValue: d.string(forKey: "mode") ?? "") ?? .quiz }
        set { d.set(newValue.rawValue, forKey: "mode") }
    }

    var direction: Direction {
        get { Direction(rawValue: d.string(forKey: "direction") ?? "") ?? .frontToBack }
        set { d.set(newValue.rawValue, forKey: "direction") }
    }

    /// Minutes between two cards.
    var interval: Int {
        get { let v = d.integer(forKey: "interval"); return v > 0 ? v : 10 }
        set { d.set(newValue, forKey: "interval") }
    }

    var repeatWrongSoon: Bool {
        get { d.object(forKey: "repeatWrongSoon") as? Bool ?? true }
        set { d.set(newValue, forKey: "repeatWrongSoon") }
    }

    var hotkeyIndex: Int {
        get { min(max(d.integer(forKey: "hotkey"), 0), HotkeyPreset.all.count - 1) }
        set { d.set(newValue, forKey: "hotkey") }
    }
    var hotkey: HotkeyPreset { HotkeyPreset.all[hotkeyIndex] }

    var disabledDecks: Set<String> {
        get { Set(d.stringArray(forKey: "disabledDecks") ?? []) }
        set { d.set(Array(newValue).sorted(), forKey: "disabledDecks") }
    }

    var pausedUntil: Date? {
        get {
            guard let date = d.object(forKey: "pausedUntil") as? Date, date > Date() else { return nil }
            return date
        }
        set { d.set(newValue, forKey: "pausedUntil") }
    }

    var hasLaunchedBefore: Bool {
        get { d.bool(forKey: "hasLaunchedBefore") }
        set { d.set(newValue, forKey: "hasLaunchedBefore") }
    }

    static let supportFolder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Bezel", isDirectory: true)
    }()

    var decksFolder: URL {
        get {
            if let path = d.string(forKey: "decksFolder"), !path.isEmpty {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
            return Self.supportFolder.appendingPathComponent("Decks", isDirectory: true)
        }
        set { d.set(newValue.path, forKey: "decksFolder") }
    }

    var progressURL: URL { Self.supportFolder.appendingPathComponent("progress.json") }
    var habbitOverlayURL: URL { Self.supportFolder.appendingPathComponent("habbit-pending.json") }

    enum Source: String { case habbit, folder }

    /// Where cards come from. Without a choice: Habbit when it is there, else the decks folder.
    var source: Source? {
        get { Source(rawValue: d.string(forKey: "source") ?? "") }
        set { d.set(newValue?.rawValue, forKey: "source") }
    }

    /// Habbit's shared folder in iCloud Drive. `defaults write io.github.expbsn.bezel habbitFolder <path>` overrides it (tests).
    var habbitFolder: URL {
        if let path = d.string(forKey: "habbitFolder"), !path.isEmpty { return URL(fileURLWithPath: path, isDirectory: true) }
        return HabbitSync.macContainerDocuments.appendingPathComponent(HabbitSync.folderName, isDirectory: true)
    }
}

// MARK: - Decks folder

final class DeckLibrary {
    private(set) var decks: [Deck] = []
    let settings: Settings

    init(settings: Settings) { self.settings = settings }

    static let extensions: Set<String> = ["md", "markdown", "txt"]

    @discardableResult
    func reload() -> [Deck] {
        let folder = settings.decksFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var found: [Deck] = []
        let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsPackageDescendants])
        while let url = enumerator?.nextObject() as? URL {
            guard Self.extensions.contains(url.pathExtension.lowercased()),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let relative = url.path.replacingOccurrences(of: folder.path + "/", with: "")
            found += DeckParser.parse(text, fileName: relative)
        }
        decks = found.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return decks
    }

    var enabledDecks: [Deck] {
        let off = settings.disabledDecks
        return decks.filter { !off.contains($0.id) }
    }

    /// Copies Markdown files into the decks folder. Returns the number of files copied.
    @discardableResult
    func importFiles(_ urls: [URL]) -> Int {
        let folder = settings.decksFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var count = 0
        for url in urls where Self.extensions.contains(url.pathExtension.lowercased()) {
            if url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL { continue }
            let target = folder.appendingPathComponent(url.lastPathComponent)
            try? FileManager.default.removeItem(at: target)
            if (try? FileManager.default.copyItem(at: url, to: target)) != nil { count += 1 }
        }
        reload()
        return count
    }

    func installSampleDeckIfEmpty() {
        reload()
        guard decks.isEmpty else { return }
        let url = settings.decksFolder.appendingPathComponent(tr("Example.md", "Beispiel.md"))
        try? SampleDeck.text.write(to: url, atomically: true, encoding: .utf8)
        reload()
    }
}

enum SampleDeck {
    static var text: String {
        Lang.german ? """
        # Beispiel: Spanisch

        Lege eigene Decks als .md-Dateien in diesen Ordner.
        Jede Datei kann mehrere Decks enthalten (eine "# Überschrift" pro Deck).

        ## el perro
        der Hund

        ## la casa
        das Haus
        Plural: las casas

        ## ¿Qué hora es?
        Wie spät ist es?

        hola :: hallo
        gracias :: danke
        el gato :: die Katze
        la manzana :: der Apfel
        el agua :: das Wasser
        buenos días :: guten Morgen
        hasta luego :: bis später
        """ : """
        # Example: Spanish

        Put your own decks as .md files into this folder.
        A file may hold several decks (one "# Heading" per deck).

        ## el perro
        the dog

        ## la casa
        the house
        Plural: las casas

        ## ¿Qué hora es?
        What time is it?

        hola :: hello
        gracias :: thank you
        el gato :: the cat
        la manzana :: the apple
        el agua :: the water
        buenos días :: good morning
        hasta luego :: see you later
        """
    }
}

// MARK: - Global hotkey (Carbon: needs no accessibility permission)

final class HotKey {
    static let shared = HotKey()
    var action: (() -> Void)?
    /// False if another app already owns this shortcut.
    private(set) var isRegistered = false
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    func register(_ preset: HotkeyPreset) {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
        if handlerRef == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { HotKey.shared.action?() }
                return noErr
            }, 1, &spec, nil, &handlerRef)
        }
        let id = EventHotKeyID(signature: OSType(0x425A_4C31), id: 1) // "BZL1"
        let status = RegisterEventHotKey(preset.keyCode, preset.modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr { NSLog("Bezel: could not register hotkey \(preset.label) (\(status))") }
        isRegistered = status == noErr
    }
}

// MARK: - Mark

/// Bezel's mark: a line that dips into a notch, with a card inside. Same shape as the app icon
/// (scripts/make-icon.swift), drawn in a 100 × 100 box with y pointing down.
enum BezelMark {
    static func path() -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 6, y: 40))
        p.line(to: NSPoint(x: 20, y: 40))
        p.curve(to: NSPoint(x: 34, y: 58), controlPoint1: NSPoint(x: 28, y: 40), controlPoint2: NSPoint(x: 26, y: 58))
        p.line(to: NSPoint(x: 66, y: 58))
        p.curve(to: NSPoint(x: 80, y: 40), controlPoint1: NSPoint(x: 74, y: 58), controlPoint2: NSPoint(x: 72, y: 40))
        p.line(to: NSPoint(x: 94, y: 40))
        p.move(to: NSPoint(x: 41, y: 46.5))
        p.line(to: NSPoint(x: 59, y: 46.5))
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        return p
    }

    /// A template image for the menu bar: the mark only, as wide as a menu bar icon.
    static let menuBarImage: NSImage = {
        let size = NSSize(width: 24, height: 16)
        let image = NSImage(size: size, flipped: true) { _ in
            let p = path()
            // The mark spans x 6…94 and y 40…58: fit it to the width, centered vertically
            let scale = 22.0 / 88
            var t = AffineTransform()
            t.translate(x: 1 - 6 * scale, y: size.height / 2 - 49 * scale)
            t.scale(scale)
            p.transform(using: t)
            p.lineWidth = 1.7
            NSColor.black.setStroke()
            p.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Bezel"
        return image
    }()
}
