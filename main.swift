import AppKit
import SwiftUI

@MainActor
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let queue = DispatchQueue(label: "local.tinyasr.zoom.audio", qos: .userInitiated)
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var toggleItem: NSMenuItem!
    private var sources: [NSMenuItem] = []
    private var micItem: NSMenuItem!
    private var translateItem: NSMenuItem!
    private var choices: [NSMenuItem] = []
    private var capture: Capture?
    private var transcript: Transcript?
    private var starting = false
    private var stopping = false
    private var failure: String?
    private var quitting = false
    private let preview = Preview()
    private let history = History()
    private lazy var historyWindow: NSWindow = {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 870, height: 560),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "Skryba · Historia transkrypcji"
        w.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: HistoryView(model: history,
            refresh: { [weak self] in self?.refreshHistory() },
            rename: { [weak self] item in self?.rename(item) },
            trash: { [weak self] item in self?.trash(item) }))
        host.sizingOptions = []
        w.contentView = host
        w.contentMinSize = NSSize(width: 640, height: 340)
        w.center()
        w.setFrameAutosaveName("SkrybaHistory")
        return w
    }()
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 730, height: 560),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            try Transcript.migrate(from: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("skryba", isDirectory: true),
                                   to: Transcript.directory)
        } catch {
            warn("Nie udało się przenieść historii do \(Transcript.displayPath). \(error.localizedDescription)")
        }
        window.title = "Skryba"
        window.isReleasedWhenClosed = false
        window.center()
        let host = NSHostingView(rootView: TranscriptView(model: preview,
            history: { [weak self] in self?.showHistory() },
            setMic: { [weak self] in self?.setMic($0) },
            toggle: { [weak self] in self?.toggle() }, folder: { [weak self] in
                if let saved = self?.preview.saved { NSWorkspace.shared.activateFileViewerSelecting([saved]) }
                else { self?.folder() }
            }, saveTranslation: { [weak self] in self?.saveTranslation() }))
        host.sizingOptions = []
        window.contentView = host
        window.contentMinSize = NSSize(width: 550, height: 340)
        window.setContentSize(NSSize(width: 730, height: 560))
        window.setFrameAutosaveName("TinyASRPreview")
        menu.delegate = self
        item.menu = menu
        menu.autoenablesItems = false
        func add(_ name: String, _ action: Selector) -> NSMenuItem {
            let entry = menu.addItem(withTitle: name, action: action, keyEquivalent: "")
            entry.target = self
            return entry
        }
        toggleItem = add("Start", #selector(toggle))
        _ = add("Pokaż transkrypcję", #selector(show))
        _ = add("Historia transkrypcji", #selector(showHistory))
        _ = add("Otwórz folder z zapisami", #selector(folder))
        menu.addItem(.separator())
        for source in Source.allCases {
            let entry = add(source.rawValue, #selector(selectSource(_:)))
            entry.representedObject = source
            sources.append(entry)
        }
        menu.addItem(.separator())
        micItem = add("Dołącz mój mikrofon", #selector(toggleMic))
        translateItem = add("Tłumacz na żywo", #selector(toggleTranslation))
        menu.addItem(.separator())
        for (code, title) in Preview.languages {
            let entry = add(title, #selector(selectLanguage(_:)))
            entry.representedObject = code
            choices.append(entry)
        }
        menu.addItem(.separator())
        _ = add("O Skrybie", #selector(showAbout))
        _ = add("Zakończ Skryba", #selector(quit))
        update()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    private lazy var aboutPanel: NSPanel = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let content = VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 88, height: 88).accessibilityHidden(true)
            Text("Skryba").font(.title.bold())
            Text("Wersja \(version)").foregroundStyle(.secondary)
            Link(destination: URL(string: "https://github.com/letsgodevops/skryba")!) {
                Label("Skryba na GitHubie", systemImage: "arrow.up.right.square")
            }.padding(.top, 8)
        }.padding(28).frame(width: 300)
        let panel = NSPanel(contentViewController: NSHostingController(rootView: content))
        panel.title = "O Skrybie"
        panel.styleMask = [.titled, .closable]
        panel.isReleasedWhenClosed = false
        panel.center()
        return panel
    }()

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        aboutPanel.makeKeyAndOrderFront(nil)
    }

    @objc private func selectSource(_ sender: NSMenuItem) {
        guard let selected = sender.representedObject as? Source else { return }
        preview.source = selected
    }

    @objc private func toggleTranslation() {
        preview.translating.toggle()
        if preview.translating { show() }
    }

    @objc private func toggleMic() {
        setMic(!preview.mic)
    }

    private func setMic(_ enabled: Bool) {
        guard preview.canChangeMic, enabled != preview.mic else { return }
        guard let input = capture else {
            preview.mic = enabled
            return
        }
        preview.changingMic = true
        menuNeedsUpdate(menu)
        Task {
            do {
                try await input.setMicrophone(enabled)
                guard capture === input, !stopping else { return }
                preview.mic = enabled
            } catch {
                guard capture === input, !stopping else { return }
                preview.mic = false
                warn(error.localizedDescription)
            }
            preview.changingMic = false
            menuNeedsUpdate(menu)
        }
    }

    private func update() {
        let busy = starting || stopping
        let live = capture != nil
        preview.busy = starting ? "Uruchamianie…" : stopping ? "Zapisywanie…" : nil
        if let button = item.button {
            let symbol = busy ? "ear.badge.waveform" : live ? "ear.fill" : "ear"
            let label = "Skryba · " + (preview.busy ?? (live ? "Transkrypcja trwa" : "Gotowy"))
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            button.imagePosition = .imageOnly
            button.contentTintColor = live ? .systemRed : busy ? .systemOrange : nil
            button.toolTip = label
            button.setAccessibilityLabel(label)
        }
        toggleItem.title = starting ? "Uruchamianie…" : stopping ? "Zapisywanie…" : live ? "■  Stop" : "▶  Start"
        toggleItem.isEnabled = !busy
        menuNeedsUpdate(menu)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        translateItem.state = preview.translating ? .on : .off
        translateItem.title = "Tłumacz na żywo · " + preview.target.uppercased()
        micItem.isEnabled = preview.canChangeMic
        micItem.state = preview.mic ? .on : .off
        for opt in sources {
            opt.isEnabled = preview.canConfigure
            opt.state = opt.representedObject as? Source == preview.source ? .on : .off
        }
        for opt in choices {
            opt.isEnabled = preview.canConfigure
            opt.state = opt.representedObject as? String == preview.language ? .on : .off
        }
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        if let code = sender.representedObject as? String { preview.language = code }
    }

    @objc private func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func refreshHistory() {
        history.reload(excluding: transcript?.url)
    }

    @objc private func showHistory() {
        refreshHistory()
        NSApp.activate(ignoringOtherApps: true)
        historyWindow.makeKeyAndOrderFront(nil)
    }

    private func nameField(_ alert: NSAlert, value: String = "") -> NSTextField {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 26))
        field.stringValue = value
        field.placeholderString = "Nazwa transkrypcji (opcjonalna)"
        field.setAccessibilityLabel("Nazwa transkrypcji")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        return field
    }

    private func trash(_ item: ArchiveItem) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Przenieść „\(item.title)” do Kosza?"
        alert.informativeText = "Plik zniknie z historii i folderu Skryba. Możesz go przywrócić z Kosza w Finderze."
        alert.addButton(withTitle: "Anuluj")
        alert.addButton(withTitle: "Przenieś do Kosza").hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        guard item.url.standardizedFileURL != transcript?.url.standardizedFileURL else {
            warn("Najpierw zakończ bieżącą transkrypcję.")
            return
        }
        do {
            try item.moveToTrash()
            if preview.saved?.standardizedFileURL == item.url.standardizedFileURL {
                preview.saved = nil
                preview.clearEntries()
                preview.result = nil
                update()
            }
        } catch { warn(error.localizedDescription) }
        refreshHistory()
    }

    private func saveTranslation() {
        guard let saved = preview.saved, preview.canConfigure, preview.jobs.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Zapisz kopię z tłumaczeniami"
        alert.addButton(withTitle: "Zapisz")
        alert.addButton(withTitle: "Anuluj")
        let field = nameField(alert, value: saved.deletingPathExtension().lastPathComponent + " – tłumaczenie")
        while alert.runModal() == .alertFirstButtonReturn {
            do {
                let url = try ArchiveItem.path(field.stringValue, in: Transcript.directory)
                try Transcript.saveCopy(preview.bilingualMarkdown, to: url)
                history.reload(excluding: transcript?.url, select: url)
                preview.notice = "Zapisano w historii: \(url.lastPathComponent)"
                return
            } catch { warn(error.localizedDescription) }
        }
    }

    private func rename(_ item: ArchiveItem) {
        let alert = NSAlert()
        alert.messageText = "Zmień nazwę transkrypcji"
        alert.informativeText = "Zmieni się także nazwa pliku w \(Transcript.displayPath)."
        alert.addButton(withTitle: "Zapisz")
        alert.addButton(withTitle: "Anuluj")
        let field = nameField(alert, value: item.title)
        field.placeholderString = "Nazwa transkrypcji"
        while alert.runModal() == .alertFirstButtonReturn {
            do {
                let url = try item.rename(field.stringValue)
                if preview.saved?.standardizedFileURL == item.url.standardizedFileURL { preview.saved = url }
                if history.checked.remove(item.id) != nil { history.checked.insert(url) }
                history.reload(excluding: transcript?.url, select: url)
                return
            } catch { warn(error.localizedDescription) }
        }
    }

    @objc private func folder() {
        do {
            try FileManager.default.createDirectory(at: Transcript.directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if !NSWorkspace.shared.open(Transcript.directory) { warn("Nie można otworzyć \(Transcript.displayPath).") }
        } catch { warn(error.localizedDescription) }
    }

    private func warn(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Skryba"
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func toggle() {
        guard !starting && !stopping else { return }
        if capture != nil { stop(); return }
        let alert = NSAlert()
        alert.messageText = "Rozpocząć transkrypcję? · \(preview.source.rawValue)"
        let mic = preview.mic ? "Mikrofon Maca będzie aktywny nawet po wyciszeniu w aplikacji rozmowy. Użyj słuchawek, aby uniknąć echa." : "Mikrofon wyłączony."
        alert.informativeText = """
        \(preview.source.scope)
        \(mic)

        Uzyskaj zgodę uczestników.

        Tekst zapiszę w \(Transcript.displayPath). Zamknięcie podglądu nie zatrzymuje transkrypcji. Wybierz Stop w menu Skryba.
        """
        alert.addButton(withTitle: "Start")
        alert.addButton(withTitle: "Anuluj")
        NSApp.activate(ignoringOtherApps: true)
        let field = nameField(alert)
        var name = ""
        while true {
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { break }
            do {
                let url = try ArchiveItem.path(name, in: Transcript.directory)
                if FileManager.default.fileExists(atPath: url.path) { throw ArchiveError.duplicate }
                break
            } catch { warn(error.localizedDescription) }
        }
        starting = true
        failure = nil
        update()
        Task { await start(name: name) }
    }

    private func start(name: String) async {
        do {
            let resources = Bundle.main.resourceURL!
            let mode = preview.language
            let selected = preview.source
            let session = try await withCheckedThrowingContinuation { (reply: CheckedContinuation<Transcript, Error>) in
                queue.async { reply.resume(with: Result { try Transcript(resources: resources, language: mode, source: selected, name: name) }) }
            }
            transcript = session
            preview.atBottom = true
            preview.copied = false
            preview.clearEntries()
            preview.saved = nil
            preview.result = nil
            preview.heard.removeAll()
            update()
            session.display = { [weak self] time, speaker, line in
                DispatchQueue.main.async {
                    self?.preview.append(.init(time: time, speaker: speaker, text: line.text), language: line.language)
                }
            }
            let fail: (String) -> Void = { [weak self] message in
                DispatchQueue.main.async {
                    guard let self, self.failure == nil else { return }
                    self.failure = message
                    if !self.starting { self.stop() }
                }
            }
            // Report the first non-silent buffer for each source, without polling the UI.
            var detected = Set<Bool>()
            let input = Capture(queue: queue, audio: { [weak self] mic, samples in
                if !detected.contains(mic), samples.contains(where: { abs($0) > 0.006 }) {
                    detected.insert(mic)
                    DispatchQueue.main.async {
                        guard let self, self.transcript === session else { return }
                        self.preview.heard.insert(mic)
                    }
                }
                do { try session.push(mic, samples) }
                catch { fail(error.localizedDescription) }
            }, onMute: { [weak self] in
                detected.remove(true)
                DispatchQueue.main.async {
                    guard let self, self.transcript === session else { return }
                    self.preview.heard.remove(true)
                }
                try session.finishMicrophone()
            }, failure: fail)
            capture = input
            try await input.start(source: selected, includeMic: preview.mic)
            preview.started = Date()
            show()
        } catch { failure = error.localizedDescription }
        starting = false
        update()
        if failure != nil || quitting { stop() }
    }

    private func stop() {
        guard !stopping else { return }
        stopping = true
        update()
        Task {
            let confirmation = await capture?.stop()
            if let session = transcript {
                do {
                    try await withCheckedThrowingContinuation { (reply: CheckedContinuation<Void, Error>) in
                        queue.async { reply.resume(with: Result { try session.finish() }) }
                    }
                } catch { failure = [failure, "Zapis niepełny. \(error.localizedDescription)"].compactMap { $0 }.joined(separator: "\n") }
                if failure == nil && !preview.entries.isEmpty { preview.saved = session.url }
                preview.result = failure != nil ? "Przerwano" : preview.saved == nil ? "Brak tekstu" : "Zapisano"
            }
            preview.started = nil
            if let confirmation {
                preview.busy = "Zatrzymywanie…"
                do { for try await _ in confirmation {} }
                catch { failure = [failure, error.localizedDescription].compactMap { $0 }.joined(separator: "\n") }
            }
            preview.changingMic = false
            capture = nil
            transcript = nil
            if historyWindow.isVisible { refreshHistory() }
            stopping = false
            update()
            if let failure { warn(failure) }
            if quitting { NSApp.reply(toApplicationShouldTerminate: true) }
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard starting || stopping || capture != nil else { return .terminateNow }
        quitting = true
        if !starting { stop() }
        return .terminateLater
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = App()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
