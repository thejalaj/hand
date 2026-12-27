import AppKit

/// Updates Hand from the folder it was built in. If that folder is a git clone, it gets the newest version from GitHub first.
@MainActor
final class Updater {
    enum Result: Sendable {
        case current, ready(note: String?), failed(String)
    }

    private(set) var isBusy = false
    private var folder: URL? { (Bundle.main.object(forInfoDictionaryKey: "HandSource") as? String).map { URL(fileURLWithPath: $0) } }
    private var build: String? { Bundle.main.object(forInfoDictionaryKey: "HandBuild") as? String }
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    func check(_ done: @escaping @MainActor (Result) -> Void) {
        guard !isBusy else { return }
        guard let folder, let build else { done(.failed("This copy doesn't know where its code is. Run build.sh once more")); return }
        isBusy = true
        Task { @MainActor [weak self] in
            let result = await Updater.look(in: folder, current: build)
            self?.isBusy = false
            done(result)
        }
    }

    nonisolated private static func look(in folder: URL, current: String) async -> Result {
        let script = folder.appendingPathComponent("build.sh")
        guard FileManager.default.isReadableFile(atPath: script.path) else {
            return .failed("Can't read \(folder.path). If it was moved, run build.sh from its new place")
        }
        var note: String?
        if FileManager.default.fileExists(atPath: folder.appendingPathComponent(".git").path) {
            let pull = await run("/usr/bin/git", ["pull", "--ff-only"], in: folder)
            if pull.status != 0 { note = "Couldn't get the latest version from GitHub, so this uses what is in your folder." }
        }
        let print = await run("/bin/bash", ["build.sh", "--fingerprint"], in: folder)
        let found = print.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard print.status == 0, !found.isEmpty else { return .failed("Couldn't check the folder") }
        if found != current { return .ready(note: note) }
        return note == nil ? .current : .failed("Couldn't reach GitHub. Your folder has nothing newer")
    }

    /// Builds the new version. The script closes this copy and opens the new one, so `failed` is called only if that didn't happen.
    func install(_ failed: @escaping @MainActor (String) -> Void) {
        guard !isBusy, let folder else { return }
        isBusy = true
        Task { @MainActor [weak self] in
            let result = await Updater.run("/bin/bash", ["build.sh"], in: folder)
            self?.isBusy = false
            let errors = result.output.split(separator: "\n").filter { $0.contains("error") }.prefix(5).joined(separator: "\n")
            failed(errors.isEmpty ? String(result.output.suffix(600)) : errors)
        }
    }

    /// Output goes to a file, not a pipe: the script must be able to go on after it has closed Hand.
    nonisolated private static func run(_ path: String, _ arguments: [String], in folder: URL) async -> (status: Int32, output: String) {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("hand-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: log) }
        guard let file = try? FileHandle(forWritingTo: log) else { return (1, "") }
        let status: Int32 = await withCheckedContinuation { finished in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            process.currentDirectoryURL = folder
            // Never wait for a password nobody can type.
            process.environment = ProcessInfo.processInfo.environment.merging(["GIT_TERMINAL_PROMPT": "0"]) { _, new in new }
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = file
            process.standardError = file
            process.terminationHandler = { finished.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                finished.resume(returning: 1)
            }
        }
        try? file.close()
        return (status, (try? String(contentsOf: log, encoding: .utf8)) ?? "")
    }
}
