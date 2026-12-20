import AppKit
import ServiceManagement
import UniformTypeIdentifiers
import BezelCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings()
    private lazy var library = DeckLibrary(settings: settings)
    private lazy var store = ProgressStore(url: settings.progressURL)
    private lazy var habbit = HabbitLibrary(folder: settings.habbitFolder, overlayURL: settings.habbitOverlayURL)
    private let deviceName = Host.current().localizedName ?? "Mac"
    private let popup = PopupController()
    private var statusItem: NSStatusItem!
    private var timer: Timer?

    private var nextShow = Date().addingTimeInterval(90)
    private var lastKey: String?
    private var screenLocked = false

    // MARK: Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--render-previews"), i + 1 < args.count {
            PreviewRenderer.run(into: args[i + 1])
            exit(0)
        }
        if let i = args.firstIndex(of: "--render-hero"), i + 1 < args.count {
            HeroRenderer.run(into: args[i + 1])
            exit(0)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateIcon()

        library.installSampleDeckIfEmpty()

        if !Self.isInstalled {
            // Dev builds (e.g. build/Bezel.app) never start at login.
            if launchesAtLogin { setLaunchAtLogin(false) }
        } else if !settings.hasLaunchedBefore {
            settings.hasLaunchedBefore = true
            setLaunchAtLogin(true)
        }

        HotKey.shared.action = { [weak self] in self?.hotkeyPressed() }
        HotKey.shared.register(settings.hotkey)

        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.screenLocked = true }
        dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.screenLocked = false
            self?.postpone(atLeast: 60)
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.postpone(atLeast: 60)
        }

        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.tick() }

        if CommandLine.arguments.contains("--show-now") {
            let args = CommandLine.arguments
            // For screenshots: `--show-now --demo-card <front> <back>` shows that card and records nothing
            if let i = args.firstIndex(of: "--demo-card"), i + 2 < args.count {
                let title = args.firstIndex(of: "--demo-deck").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "Demo"
                let card = Card(deckID: "demo", deckTitle: title, front: args[i + 1], back: args[i + 2])
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self.popup.present(StudyItem(card: card, promptSide: .front), mode: .quiz,
                                       hotkeyLabel: HotkeyPreset.all[0].label) { _, _ in }
                }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showCard(force: true) }
            }
            if let i = args.firstIndex(of: "--demo-type"), i + 1 < args.count {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.popup.debugType(args[i + 1]) }
            }
            if let i = args.firstIndex(of: "--demo-compose"), i + 1 < args.count {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.popup.debugCompose(args[i + 1]) }
            }
            if let i = args.firstIndex(of: "--demo-answer"), i + 1 < args.count {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.popup.debugAnswer(args[i + 1]) }
            }
        }
    }

    /// "Open with Bezel" / dropping .md files on the app imports them.
    func application(_ application: NSApplication, open urls: [URL]) {
        let n = library.importFiles(urls)
        if n > 0 {
            popup.presentMessage(tr("Imported", "Importiert"),
                                 tr("\(n) file(s) added to your decks.", "\(n) Datei(en) zu deinen Decks hinzugefügt."),
                                 hotkeyLabel: settings.hotkey.label)
        }
    }

    // MARK: Scheduling

    private func tick() {
        if popup.isVisible { popup.bringBack(); return }
        guard !screenLocked, settings.pausedUntil == nil else { return }
        updateIcon()
        guard Date() >= nextShow else { return }
        // Wait until you are back at the computer.
        guard Self.idleSeconds() < 90 else { return }
        showCard(force: false)
    }

    private func scheduleNext(afterWrong: Bool = false) {
        var seconds = Double(settings.interval * 60) * Double.random(in: 0.8...1.2)
        if afterWrong && settings.repeatWrongSoon {
            seconds = min(seconds, Learner.intervals[0] + Double.random(in: 20...80))
        }
        nextShow = Date().addingTimeInterval(seconds)
    }

    private func postpone(atLeast seconds: TimeInterval) {
        nextShow = max(nextShow, Date().addingTimeInterval(seconds))
    }

    private static func idleSeconds() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    private func hotkeyPressed() {
        if popup.isVisible { popup.hotkeyPressed() } else { showCard(force: true) }
    }

    /// True when cards come from Habbit (and Habbit's cards are there).
    private var usingHabbit: Bool {
        let found = habbit.reload()
        switch settings.source {
        case .habbit?: return found
        case .folder?: return false
        case nil: return found
        }
    }

    private var enabledHabbitDecks: [Deck] {
        let off = settings.disabledDecks
        return habbit.decks.filter { !off.contains($0.id) }
    }

    private func showCard(force: Bool) {
        guard !popup.isVisible else { popup.bringBack(); return }
        if usingHabbit { showHabbitCard(force: force); return }
        library.reload()
        let mode = settings.mode
        let items = Learner.items(from: library.enabledDecks, direction: settings.direction)
        guard let item = Learner.next(from: items, store: store, mode: mode, avoiding: lastKey) else {
            if force {
                popup.presentMessage(tr("No cards yet", "Noch keine Karten"),
                                     tr("Import a Markdown deck from the menu bar.", "Importiere ein Markdown-Deck über die Menüleiste."),
                                     hotkeyLabel: settings.hotkey.label)
            }
            scheduleNext()
            return
        }
        lastKey = item.key
        popup.present(item, mode: mode, hotkeyLabel: settings.hotkey.label) { [weak self] outcome, seconds in
            guard let self else { return }
            if outcome != .later { self.store.bumpStats(on: Date()) { $0.seconds += seconds } }
            switch outcome {
            case .correct: Learner.record(item, correct: true, store: self.store)
            case .wrong: Learner.record(item, correct: false, store: self.store)
            case .shown: Learner.recordShown(item, store: self.store)
            case .later: break
            }
            self.scheduleNext(afterWrong: outcome == .wrong)
            self.updateIcon()
        }
    }

    /// A card from Habbit: Habbit decides what is due, and every answer goes back to Habbit with the time it took.
    private func showHabbitCard(force: Bool) {
        let mode = settings.mode
        let decks = enabledHabbitDecks
        // Nothing due: practise the least known cards instead of showing nothing.
        guard let item = habbit.next(from: decks, direction: settings.direction, avoiding: lastKey)
                ?? habbit.weakest(from: decks, direction: settings.direction, avoiding: lastKey) else {
            if force {
                popup.presentMessage(tr("No cards yet", "Noch keine Karten"), tr("Add cards in Habbit.", "Lege in Habbit Karten an."),
                                     hotkeyLabel: settings.hotkey.label)
            }
            scheduleNext()
            return
        }
        lastKey = item.card.id
        popup.present(item, mode: mode, hotkeyLabel: settings.hotkey.label) { [weak self] outcome, seconds in
            guard let self else { return }
            let recall: Recall?
            switch outcome {
            // Practice answers count like any other: practice only picks cards with short intervals,
            // and a card answered in the last hours is not picked again (HabbitLibrary.practicePause).
            case .correct: recall = .good
            case .wrong: recall = .again
            case .shown: recall = nil
            case .later:
                self.scheduleNext()
                return
            }
            do {
                try self.habbit.record(item, recall: recall, seconds: seconds, device: self.deviceName)
            } catch {
                NSLog("Bezel: could not write answer for Habbit: \(error)")
            }
            self.store.bumpStats(on: Date()) { stats in
                stats.seconds += seconds
                switch outcome {
                case .correct: stats.correct += 1
                case .wrong: stats.wrong += 1
                default: stats.shown += 1
                }
            }
            self.store.save()
            self.scheduleNext(afterWrong: outcome == .wrong)
            self.updateIcon()
        }
    }

    // MARK: Menu

    private func updateIcon() {
        let paused = settings.pausedUntil != nil
        statusItem.button?.image = BezelMark.menuBarImage
        // Paused: the mark fades like a disabled control
        statusItem.button?.appearsDisabled = paused
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        library.reload()
        let fromHabbit = usingHabbit
        menu.removeAllItems()

        let today = store.stats(on: Date())
        let minutes = today.seconds / 60
        menu.addItem(disabled(settings.mode == .quiz
            ? tr("Today: \(today.correct) ✓  \(today.wrong) ✗  ·  \(minutes) min", "Heute: \(today.correct) ✓  \(today.wrong) ✗  ·  \(minutes) Min")
            : tr("Today: \(today.shown) cards  ·  \(minutes) min", "Heute: \(today.shown) Karten  ·  \(minutes) Min")))
        if fromHabbit {
            menu.addItem(disabled(tr("Connected to Habbit: minutes count for your city", "Mit Habbit verbunden: Minuten zählen für deine Stadt")))
        }
        if let until = settings.pausedUntil {
            menu.addItem(disabled(tr("Paused until \(Self.time(until))", "Pausiert bis \(Self.time(until))")))
        } else {
            let minutes = max(0, Int(nextShow.timeIntervalSinceNow / 60))
            menu.addItem(disabled(minutes == 0 ? tr("Next card: now", "Nächste Karte: gleich")
                                               : tr("Next card in \(minutes) min", "Nächste Karte in \(minutes) Min")))
            if fromHabbit, !enabledHabbitDecks.isEmpty, habbit.next(from: enabledHabbitDecks, direction: settings.direction) == nil {
                menu.addItem(disabled(tr("Nothing due: practising your weakest cards", "Nichts fällig: Bezel übt deine schwächsten Karten")))
            }
        }
        menu.addItem(.separator())

        menu.addItem(item(tr("Show a card now", "Jetzt eine Karte zeigen")) { [weak self] in
            self?.showCard(force: true)
        })

        let pause = NSMenu()
        if settings.pausedUntil != nil {
            pause.addItem(item(tr("Resume", "Fortsetzen")) { [weak self] in self?.setPause(nil) })
            pause.addItem(.separator())
        }
        for (label, minutes) in [(tr("30 minutes", "30 Minuten"), 30), (tr("1 hour", "1 Stunde"), 60), (tr("3 hours", "3 Stunden"), 180)] {
            pause.addItem(item(label) { [weak self] in self?.setPause(Date().addingTimeInterval(Double(minutes * 60))) })
        }
        pause.addItem(item(tr("Until tomorrow", "Bis morgen")) { [weak self] in
            let tomorrow = Calendar.current.startOfDay(for: Date().addingTimeInterval(86400)).addingTimeInterval(8 * 3600)
            self?.setPause(tomorrow)
        })
        menu.addItem(submenu(settings.pausedUntil != nil ? tr("Paused", "Pausiert") : tr("Pause", "Pausieren"), pause))
        menu.addItem(.separator())

        // Decks
        let decks = NSMenu()
        let off = settings.disabledDecks
        let habbitFound = habbit.cardsFileExists
        let fromHabbitItem = item(tr("Cards from Habbit", "Karten aus Habbit")) { [weak self] in self?.settings.source = .habbit }
        fromHabbitItem.state = fromHabbit ? .on : .off
        if !habbitFound {
            fromHabbitItem.isEnabled = false
            fromHabbitItem.action = nil
            fromHabbitItem.toolTip = tr("Open Habbit on your iPhone with iCloud Drive turned on.", "Öffne Habbit auf dem iPhone mit eingeschaltetem iCloud Drive.")
        }
        decks.addItem(fromHabbitItem)
        let fromFolderItem = item(tr("Cards from My Folder", "Karten aus eigenem Ordner")) { [weak self] in self?.settings.source = .folder }
        fromFolderItem.state = fromHabbit ? .off : .on
        decks.addItem(fromFolderItem)
        decks.addItem(.separator())

        let shownDecks = fromHabbit ? habbit.decks : library.decks
        if shownDecks.isEmpty {
            decks.addItem(disabled(tr("No decks found", "Keine Decks gefunden")))
        }
        for deck in shownDecks {
            let detail = fromHabbit
                ? tr("\(habbit.dueCount(in: deck)) due", "\(habbit.dueCount(in: deck)) fällig")
                : "\(Learner.learnedCount(of: deck, store: store))/\(deck.cards.count)"
            let entry = item("\(deck.title)   \(detail)") { [weak self] in
                guard let self else { return }
                var set = self.settings.disabledDecks
                if set.contains(deck.id) { set.remove(deck.id) } else { set.insert(deck.id) }
                self.settings.disabledDecks = set
            }
            entry.state = off.contains(deck.id) ? .off : .on
            entry.toolTip = deck.fileName
            decks.addItem(entry)
        }
        if !fromHabbit {
            decks.addItem(.separator())
            decks.addItem(item(tr("Import Deck…", "Deck importieren…")) { [weak self] in self?.importDecks() })
        decks.addItem(item(tr("Open Decks Folder", "Deck-Ordner öffnen")) { [weak self] in
            guard let self else { return }
            NSWorkspace.shared.open(self.settings.decksFolder)
        })
        decks.addItem(item(tr("Use Another Folder…", "Anderen Ordner wählen…")) { [weak self] in self?.chooseFolder() })
        }
        menu.addItem(submenu(tr("Decks", "Decks"), decks))

        // Mode
        let modes = NSMenu()
        for (mode, label) in [(StudyMode.quiz, tr("Quiz me", "Abfragen")), (.show, tr("Just show cards", "Nur anzeigen"))] {
            let e = item(label) { [weak self] in self?.settings.mode = mode }
            e.state = settings.mode == mode ? .on : .off
            modes.addItem(e)
        }
        menu.addItem(submenu(tr("Mode", "Modus"), modes))

        // Direction
        let directions = NSMenu()
        for (dir, label) in [(Direction.frontToBack, tr("Show front → answer back", "Vorderseite zeigen → Rückseite")),
                             (.backToFront, tr("Show back → answer front", "Rückseite zeigen → Vorderseite")),
                             (.mixed, tr("Mixed", "Gemischt"))] {
            let e = item(label) { [weak self] in self?.settings.direction = dir }
            e.state = settings.direction == dir ? .on : .off
            directions.addItem(e)
        }
        menu.addItem(submenu(tr("Side", "Seite"), directions))

        // Interval
        let intervals = NSMenu()
        for minutes in [2, 5, 10, 15, 20, 30, 45, 60] {
            let e = item(tr("Every \(minutes) min", "Alle \(minutes) Min")) { [weak self] in
                self?.settings.interval = minutes
                self?.scheduleNext()
            }
            e.state = settings.interval == minutes ? .on : .off
            intervals.addItem(e)
        }
        menu.addItem(submenu(tr("Frequency", "Häufigkeit"), intervals))

        // Hotkey
        let hotkeys = NSMenu()
        for (index, preset) in HotkeyPreset.all.enumerated() {
            let e = item(preset.label) { [weak self] in
                self?.settings.hotkeyIndex = index
                HotKey.shared.register(preset)
            }
            e.state = settings.hotkeyIndex == index ? .on : .off
            hotkeys.addItem(e)
        }
        if !HotKey.shared.isRegistered {
            hotkeys.addItem(.separator())
            hotkeys.addItem(disabled(tr("⚠︎ Taken by another app, pick another", "⚠︎ Von anderer App belegt, bitte anderes wählen")))
        }
        menu.addItem(submenu(tr("Shortcut", "Tastenkürzel") + ": " + settings.hotkey.label, hotkeys))

        let repeatItem = item(tr("Repeat Missed Cards Soon", "Falsche Karten bald wiederholen")) { [weak self] in
            guard let self else { return }
            self.settings.repeatWrongSoon.toggle()
        }
        repeatItem.state = settings.repeatWrongSoon ? .on : .off
        menu.addItem(repeatItem)

        let login = item(tr("Open at Login", "Bei Anmeldung starten")) { [weak self] in
            guard let self else { return }
            self.setLaunchAtLogin(!self.launchesAtLogin)
        }
        login.state = launchesAtLogin ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())
        menu.addItem(item(tr("Reset Progress…", "Fortschritt zurücksetzen…")) { [weak self] in self?.confirmReset() })
        menu.addItem(item(tr("Help & Deck Format", "Hilfe & Deck-Format")) {
            NSWorkspace.shared.open(URL(string: "https://github.com/expbsn/bezel#deck-format")!)
        })
        let quit = NSMenuItem(title: tr("Quit Bezel", "Bezel beenden"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    // MARK: Actions

    private func setPause(_ until: Date?) {
        settings.pausedUntil = until
        if until == nil { nextShow = Date().addingTimeInterval(60) } else { nextShow = until! }
        updateIcon()
    }

    private func importDecks() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = tr("Import Markdown Decks", "Markdown-Decks importieren")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = DeckLibrary.extensions.compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK else { return }
        library.importFiles(panel.urls)
    }

    private func chooseFolder() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = tr("Choose a Folder with Markdown Decks", "Ordner mit Markdown-Decks wählen")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = settings.decksFolder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        settings.decksFolder = url
        library.reload()
    }

    private func confirmReset() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = tr("Reset all learning progress?", "Gesamten Lernfortschritt zurücksetzen?")
        alert.informativeText = tr("Your decks stay. This cannot be undone.", "Deine Decks bleiben erhalten. Das lässt sich nicht rückgängig machen.")
        alert.addButton(withTitle: tr("Reset", "Zurücksetzen"))
        alert.addButton(withTitle: tr("Cancel", "Abbrechen"))
        if alert.runModal() == .alertFirstButtonReturn { store.reset() }
    }

    private var launchesAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    /// True when running from /Applications or ~/Applications.
    private static var isInstalled: Bool {
        let path = Bundle.main.bundleURL.deletingLastPathComponent().standardizedFileURL.path
        return path == "/Applications" || path == NSHomeDirectory() + "/Applications"
    }

    private func setLaunchAtLogin(_ on: Bool) {
        guard Bundle.main.bundleIdentifier != nil else { return } // not running as .app
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Bezel: login item: \(error)")
        }
    }

    // MARK: Menu helpers

    private func item(_ title: String, _ action: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(ClosureTarget.run), keyEquivalent: "")
        let target = ClosureTarget(action)
        item.target = target
        item.representedObject = target // keep alive
        return item
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = Calendar.current.isDateInToday(date) ? .none : .short
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return f.string(from: date)
    }
}

final class ClosureTarget: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func run() { action() }
}
