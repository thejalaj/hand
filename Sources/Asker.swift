import AppKit
import CoreGraphics

/// Takes the picture, sends it with the question, and brings back the answer.
/// Claude is asked in the background if Claude Code is installed. Otherwise it works in the chat's web page
/// the way a person would, using the account that is already signed in there.
@MainActor
final class Asker {
    enum Failure: Error { case because(String) }

    /// Called just before the picture is taken, so Hand's own windows are not in it.
    var hideWindows: () -> Void = {}
    var progress: (String) -> Void = { _ in }
    /// The answer, whenever it is ready.
    var onAnswer: (Ask, String) -> Void = { _, _ in }
    /// Asking went well, but no answer could be read.
    var onNoAnswer: (String) -> Void = { _ in }
    /// Using the screen: nothing else may type or click.
    private(set) var isBusy = false
    /// The question is sent. Everything else can go on.
    private(set) var isWaitingForAnswer = false

    private var work: Task<Void, Never>?
    private let settings = UserDefaults.standard

    func start(_ ask: Ask, in browser: NSRunningApplication?, _ done: @escaping @MainActor (Executor.Outcome) -> Void) {
        cancel()
        isBusy = true
        work = Task { @MainActor [weak self] in
            guard let self else { return }
            var isSent = false
            let sent = { [weak self] in
                isSent = true
                self?.isBusy = false
                self?.isWaitingForAnswer = true
                done(.done("Asked \(ask.assistant.name). Waiting for the answer"))
            }
            do {
                let answer: String
                if ask.assistant == .claude, let program = ClaudeCode.find() {
                    answer = try await self.askInBackground(ask, program, sent)
                } else {
                    answer = try await self.askInBrowser(ask, browser, sent)
                }
                try Task.checkCancellation()
                self.isWaitingForAnswer = false
                self.onAnswer(ask, answer)
            } catch {
                // Cancelled work belongs to the past: a newer question may be running.
                if Task.isCancelled { if !isSent { done(.failed("Stopped asking")) }; return }
                self.isBusy = false
                self.isWaitingForAnswer = false
                var reason = "Something went wrong"
                if case Failure.because(let text) = error { reason = text }
                if isSent { self.onNoAnswer(reason) } else { done(.failed(reason)) }
            }
        }
    }

    func cancel() {
        work?.cancel()
        work = nil
        isBusy = false
        isWaitingForAnswer = false
    }

    // MARK: In the background

    private func askInBackground(_ ask: Ask, _ program: URL, _ sent: () -> Void) async throws -> String {
        let folder = ClaudeCode.folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var file: URL?
        defer { if let file { try? FileManager.default.removeItem(at: file) } }
        if ask.picture != .none {
            let data = try await takePicture(ask.picture)
            let place = folder.appendingPathComponent("screen-\(UUID().uuidString).png")
            guard (try? data.write(to: place)) != nil else { throw Failure.because("Couldn't save the picture") }
            file = place
        }
        let session = ask.isNew ? nil : settings.string(forKey: "claudeSession")
        sent()
        let output = await Asker.run(program.path, ClaudeCode.arguments(question: ask.question, picture: file?.path, session: session), in: folder)
        guard let reply = ClaudeCode.parse(output) else {
            throw Failure.because("Claude Code didn't answer. Run “claude” in Terminal once to sign in")
        }
        if reply.isError { throw Failure.because("Claude Code: " + reply.text.prefix(120)) }
        if let session = reply.session { settings.set(session, forKey: "claudeSession") }
        return reply.text
    }

    // MARK: In the browser

    private func askInBrowser(_ ask: Ask, _ running: NSRunningApplication?, _ sent: () -> Void) async throws -> String {
        let before = NSWorkspace.shared.frontmostApplication
        let app = try await send(ask, running)
        sent()
        // Hand the screen back. The answer is read from the page behind.
        if let before, before.processIdentifier != app.processIdentifier { before.activate(options: []) }

        var last = "", same = 0, away = 0, isSaved = false
        while away < 45 {
            try await pause(2)
            guard let url = await ScreenReader.page(in: app), ask.assistant.owns(url) else { away += 1; continue }
            if !isSaved, ask.assistant.isChat(url) {
                settings.set(url.absoluteString, forKey: "lastChat." + ask.assistant.rawValue)
                isSaved = true
            }
            away += 1 // also ends the wait when nothing changes any more
            guard let page = await ScreenReader.pageText(in: app), let answer = Ask.answer(in: page.text, to: ask.question) else { continue }
            if answer != last { last = answer; same = 0; away = 0; continue }
            same += 1
            if same >= 2, !page.isWriting { return answer }
        }
        if !last.isEmpty { return last }
        throw Failure.because("Couldn't read the answer. It is in the \(ask.assistant.name) tab")
    }

    private func pause(_ seconds: Double) async throws { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

    // MARK: Steps

    private func send(_ ask: Ask, _ running: NSRunningApplication?) async throws -> NSRunningApplication {
        let picture = ask.picture == .none ? nil : try await takePicture(ask.picture)
        progress("Opening \(ask.assistant.name)")
        let app = try await openChat(ask, running)
        try await waitForBox(ask.assistant, app)

        // The clipboard is borrowed for the picture and given back afterwards.
        let board = NSPasteboard.general
        let saved = board.savedItems()
        defer { if picture != nil { board.restore(saved) } }
        if let picture {
            board.clearContents()
            board.setData(picture, forType: .png)
            try await check(ask.assistant, app)
            Input.press(KeyCombo(key: "v", mods: .command))
            progress("Adding the picture")
            try await pause(2.5)
        }
        try await check(ask.assistant, app)
        Input.type(ask.question)
        try await pause(0.6)

        // The page ignores Return while the picture is still uploading, so repeat until the box is empty.
        var isSent = false
        for _ in 0..<10 where !isSent {
            try await check(ask.assistant, app)
            Input.press(KeyCombo(key: "return"))
            try await pause(1.5)
            let left = await ScreenReader.chatBoxText(in: app) ?? ""
            isSent = !NameMatcher.squash(left).contains(NameMatcher.squash(String(ask.question.prefix(40))))
        }
        guard isSent else { throw Failure.because("Your question is in \(ask.assistant.name). Press Return to send it") }
        return app
    }

    private func takePicture(_ kind: Ask.Picture) async throws -> Data {
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            throw Failure.because("Allow Hand in Privacy & Security > Screen Recording, then quit and reopen Hand")
        }
        hideWindows()
        try await pause(0.35)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("hand-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) } // never left on disk
        var arguments = ["-x", "-t", "png"]
        if kind == .selection {
            arguments.append("-i")
            progress("Drag over the area to send")
        } else {
            var area = (NSScreen.main ?? NSScreen.screens.first)?.topLeftFrame ?? .zero
            if kind == .window, let front = NSWorkspace.shared.frontmostApplication,
               let window = ScreenReader.windowFrame(of: front.processIdentifier) { area = window }
            guard area.width > 1, area.height > 1 else { throw Failure.because("Couldn't take the picture") }
            arguments.append("-R\(Int(area.minX)),\(Int(area.minY)),\(Int(area.width)),\(Int(area.height))")
        }
        arguments.append(file.path)
        _ = await Asker.run("/usr/sbin/screencapture", arguments, in: file.deletingLastPathComponent())
        try Task.checkCancellation()
        guard let data = try? Data(contentsOf: file), !data.isEmpty else {
            throw Failure.because(kind == .selection ? "Nothing selected" : "Couldn't take the picture")
        }
        return data
    }

    /// Runs a program and returns what it printed. Cancelling the task ends the program.
    nonisolated private static func run(_ path: String, _ arguments: [String], in folder: URL) async -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        return await withTaskCancellationHandler {
            await withCheckedContinuation { finished in
                do { try process.run() } catch { finished.resume(returning: Data()); return }
                DispatchQueue.global(qos: .utility).async {
                    // Read before waiting, or a long answer would fill the pipe and block the program.
                    let data = output.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    finished.resume(returning: data)
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }

    /// Brings the right chat to the front and returns the browser.
    private func openChat(_ ask: Ask, _ running: NSRunningApplication?) async throws -> NSRunningApplication {
        let assistant = ask.assistant
        var address = assistant.newChat
        if !ask.isNew {
            // Already looking at one of its chats?
            if let running, let url = await ScreenReader.page(in: running), assistant.isChat(url) {
                running.activate(options: [])
                return running
            }
            if let last = settings.string(forKey: "lastChat." + assistant.rawValue), let url = URL(string: last), assistant.isChat(url) {
                address = last
            } else {
                progress("No earlier chat yet, starting a new one")
            }
        }
        guard let url = URL(string: address) else { throw Failure.because("Couldn't open \(assistant.name)") }
        guard let place = running?.bundleURL ?? NSWorkspace.shared.urlForApplication(toOpen: url) else { throw Failure.because("No browser found") }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let pid: pid_t? = await withCheckedContinuation { done in
            NSWorkspace.shared.open([url], withApplicationAt: place, configuration: configuration) { app, _ in done.resume(returning: app?.processIdentifier) }
        }
        guard let pid, let app = NSRunningApplication(processIdentifier: pid), ScreenReader.isBrowser(app.bundleIdentifier ?? "") else {
            throw Failure.because("Hand can't use this browser for \(assistant.name)")
        }
        return app
    }

    /// Waits for the page and puts the cursor in its message box.
    private func waitForBox(_ assistant: Ask.Assistant, _ app: NSRunningApplication) async throws {
        ScreenReader.prepare(app)
        for _ in 0..<24 {
            try await pause(0.6)
            guard let url = await ScreenReader.page(in: app), assistant.owns(url) else { continue }
            if await ScreenReader.focusChatBox(in: app) {
                try await pause(0.4)
                return
            }
        }
        throw Failure.because("\(assistant.name) didn't open. Are you signed in there in your browser?")
    }

    /// Nothing may be pasted or typed unless the chat is still in front.
    private func check(_ assistant: Ask.Assistant, _ app: NSRunningApplication) async throws {
        try Task.checkCancellation()
        let isFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
        guard isFront, let url = await ScreenReader.page(in: app), assistant.owns(url) else {
            throw Failure.because("Stopped, because \(assistant.name) is no longer in front")
        }
        try Task.checkCancellation()
    }
}
