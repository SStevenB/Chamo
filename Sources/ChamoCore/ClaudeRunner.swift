import Foundation

public enum ClaudeError: LocalizedError {
    case notFound, notLoggedIn, timedOut, cancelled
    case failed(String)
    public var errorDescription: String? {
        switch self {
        case .notFound: return "Claude Code CLI not found. Install it or check ~/.local/bin/claude."
        case .notLoggedIn: return "Claude CLI is not logged in. In Terminal run: claude, then /login"
        case .timedOut: return "Claude took too long. Try again."
        case .cancelled: return "Cancelled"
        case .failed(let s): return "Claude error: \(s)"
        }
    }
}

/// One `claude -p` process in streaming-JSON mode. It is started ahead of time so the CLI's
/// ~0.8 s of startup (loading, reading your login) is already done when a question arrives.
/// Each session handles ONE question (plus follow-ups about it), so questions never share a conversation.
let debugClaude = ProcessInfo.processInfo.environment["CHAMO_DEBUG"] != nil
func dlog(_ s: @autoclosure () -> String) {
    if debugClaude { FileHandle.standardError.write("[\(String(format: "%.3f", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 100)))] \(s())\n".data(using: .utf8)!) }
}

final class ClaudeSession {
    let key: String
    let createdAt = Date()
    private let process = Process()
    private let inPipe = Pipe(), outPipe = Pipe(), errPipe = Pipe()
    private let q = DispatchQueue(label: "chamo.claude.session")
    private var buffer = Data()
    private var errData = Data()
    private var waiter: CheckedContinuation<String, Error>?
    private var turn = 0          // messages sent so far
    private var done = false

    init(key: String, executable: String, arguments: [String], environment: [String: String], cwd: URL) throws {
        self.key = key
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = cwd
        process.standardInput = inPipe
        process.standardOutput = outPipe
        process.standardError = errPipe
        outPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            self?.q.async { self?.consume(d) }
        }
        errPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            self?.q.async { self?.errData.append(d) }
        }
        process.terminationHandler = { [weak self] _ in
            self?.q.async { self?.exited() }
        }
        try process.run()
        dlog("spawned")
    }

    var isReady: Bool { q.sync { turn == 0 && !done && process.isRunning } }

    func ask(_ message: String, jpegs: [Data], timeout: TimeInterval) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            q.async {
                guard self.waiter == nil, !self.done, self.process.isRunning else {
                    cont.resume(throwing: ClaudeError.failed("session not running")); return
                }
                self.turn += 1
                let turn = self.turn
                dlog("ask: session age \(String(format: "%.2f", Date().timeIntervalSince(self.createdAt)))s")
                self.waiter = cont
                let event: [String: Any] = ["type": "user", "message": ["role": "user", "content": Self.content(message, jpegs)]]
                var line = (try? JSONSerialization.data(withJSONObject: event)) ?? Data()
                line.append(0x0A)
                do { try self.inPipe.fileHandleForWriting.write(contentsOf: line) } catch {
                    self.finish(.failure(ClaudeError.failed("could not send question"))); return
                }
                self.q.asyncAfter(deadline: .now() + timeout) {
                    if self.waiter != nil, self.turn == turn { self.finish(.failure(ClaudeError.timedOut)) }
                }
            }
        }
    }

    private static func content(_ message: String, _ jpegs: [Data]) -> [[String: Any]] {
        func text(_ s: String) -> [String: Any] { ["type": "text", "text": s] }
        var out: [[String: Any]] = []
        for (i, jpeg) in jpegs.enumerated() {
            if jpegs.count > 1 { out.append(text("Picture \(i + 1):")) }
            out.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]])
        }
        return out + [text(message)]
    }

    func terminate() {
        q.async {
            if self.waiter != nil { self.finish(.failure(ClaudeError.cancelled)) } else { self.shutdown() }
        }
    }

    // MARK: private (on q)

    private func consume(_ d: Data) {
        guard !d.isEmpty else { return }
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            handleLine(line)
        }
    }

    private func handleLine(_ line: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
        dlog("event \(obj["type"] ?? "?")/\(obj["subtype"] ?? "") api_ms=\(obj["duration_api_ms"] ?? "-")")
        guard obj["type"] as? String == "result" else { return }
        if let u = obj["usage"] as? [String: Any] {
            let n = { (k: String) in u[k] as? Int ?? 0 }
            ClaudeRunner.lastUsage = .init(input: n("input_tokens") + n("cache_read_input_tokens") + n("cache_creation_input_tokens"),
                                           output: n("output_tokens"), apiCost: obj["total_cost_usd"] as? Double ?? 0)
        }
        let text = (obj["result"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.localizedCaseInsensitiveContains("not logged in") || text.contains("/login") {
            finish(.failure(ClaudeError.notLoggedIn))
        } else if obj["is_error"] as? Bool == true || text.isEmpty {
            finish(.failure(ClaudeError.failed(text.isEmpty ? (obj["subtype"] as? String ?? "empty reply") : text)))
        } else {
            finish(.success(text))
        }
    }

    private func exited() {
        if !buffer.isEmpty { handleLine(buffer); buffer.removeAll() }
        done = true
        guard waiter != nil else { return }
        let err = String(data: errData, encoding: .utf8) ?? ""
        if err.localizedCaseInsensitiveContains("not logged in") || err.contains("/login") {
            finish(.failure(ClaudeError.notLoggedIn))
        } else if process.terminationReason == .uncaughtSignal {
            finish(.failure(ClaudeError.cancelled))
        } else {
            let first = err.split(separator: "\n").first.map(String.init) ?? "exit \(process.terminationStatus)"
            finish(.failure(ClaudeError.failed(first)))
        }
    }

    private func finish(_ r: Result<String, Error>) {
        if let w = waiter {
            waiter = nil
            w.resume(with: r)
        }
        if case .success = r { return }   // stays open for a follow-up; terminate() ends it
        shutdown()
    }

    private func shutdown() {
        done = true
        try? inPipe.fileHandleForWriting.close()   // stdin EOF makes the CLI exit on its own
        let p = process
        q.asyncAfter(deadline: .now() + 2) { if p.isRunning { p.terminate() } }
    }
}

/// Runs Claude Code headless with every tool, MCP server, skill and setting source turned off.
/// Uses the CLI's own login (your Claude plan), never an API key.
public final class ClaudeRunner {
    public static let models: [(id: String, name: String)] = [("sonnet", "Sonnet (recommended)"), ("haiku", "Haiku (lightest on usage)")]
    public static let defaultModel = "sonnet"

    /// Spares older than this are replaced, so no process sits idle for hours.
    public var maxSpareAge: TimeInterval = 15 * 60
    /// Two, so asking again right after an answer doesn't wait for a new process to start.
    public var spareCount = 2

    private let q = DispatchQueue(label: "chamo.claude.runner")
    private var spares: [ClaudeSession] = []      // oldest first
    private var warmKey: String?                  // the model + prompt that spares are kept for
    private var current: ClaudeSession?           // the question on screen, open for follow-ups
    private var claudePath: String?

    public init() {}

    /// Lets Claude reason before answering: slower, better on hard questions. Set before the first prewarm.
    public static var thinking = false

    /// What the last answer used, as reported by Claude Code. The dollar figure is what the API would have
    /// charged; on a plan it isn't billed, but it shows how models compare.
    public struct Usage { public var input = 0, output = 0; public var apiCost = 0.0 }
    public internal(set) static var lastUsage = Usage()

    public static func locateClaude() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude",
                          "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        if let p = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) { return p }
        // GUI apps don't get your shell PATH; ask a login shell once.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", "command -v claude"]
        let out = Pipe(); p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        let s = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return FileManager.default.isExecutableFile(atPath: s) ? s : nil
    }

    /// The exact argument list. The question goes in on stdin as one streaming-JSON user message.
    public static func arguments(model: String, system: String) -> [String] {
        ["-p",
         "--model", model,
         "--tools", "",                 // no built-in tools at all: no Bash, file, or web access
         "--strict-mcp-config",         // no MCP servers (none are passed in)
         "--setting-sources", "",       // ignore user/project settings, hooks, permissions
         "--disable-slash-commands",    // no skills
         "--no-session-persistence",
         "--input-format", "stream-json",   // lets the process start before the question exists
         "--output-format", "stream-json",
         "--verbose",                   // required by the CLI for stream-json output with -p
         "--system-prompt", system]
    }

    /// Clean environment: no ANTHROPIC_API_KEY or other overrides, so the CLI uses your plan login.
    static func environment(claude: String) -> [String: String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "HOME": home,
            "USER": NSUserName(),
            "LOGNAME": NSUserName(),
            "PATH": "\((claude as NSString).deletingLastPathComponent):/usr/bin:/bin:/usr/sbin:/sbin",
            "LANG": "en_US.UTF-8",
            "TMPDIR": NSTemporaryDirectory(),
        ].merging(thinking ? [:] : ["MAX_THINKING_TOKENS": "0"]) { $1 }   // off: answer straight away
    }

    private static func key(_ model: String, _ system: String) -> String { model + "\u{0}" + system }

    /// Keeps `spareCount` processes ready for this model + system prompt, and drops spares for any other.
    public func prewarm(system: String, model: String) {
        q.async {
            self.warmKey = Self.key(model, system)
            self.refill(system: system, model: model)
        }
    }

    public func shutdown() {
        q.sync {
            warmKey = nil
            spares.forEach { $0.terminate() }
            spares.removeAll()
            current?.terminate(); current = nil
        }
    }

    public func cancel() {
        q.sync { current?.terminate(); current = nil }
    }

    /// Starts a new question in a fresh process and ends the previous one.
    public func start(system: String, message: String, jpegs: [Data] = [], model: String,
                      timeout: TimeInterval = 45) async throws -> String {
        let k = Self.key(model, system)
        let session: ClaudeSession = try q.sync {
            current?.terminate(); current = nil
            var s: ClaudeSession?
            while s == nil, let i = spares.firstIndex(where: { $0.key == k }) {
                let c = spares.remove(at: i)
                if c.isReady { s = c } else { c.terminate() }
            }
            let use = try s ?? spawn(system: system, model: model)
            current = use
            return use
        }
        defer {
            // Top up after the answer, so starting a process doesn't compete with this request.
            q.async { if self.warmKey == k { self.refill(system: system, model: model) } }
        }
        return try await session.ask(message, jpegs: jpegs, timeout: timeout)
    }

    /// Another message about the current question.
    public func followUp(_ message: String, timeout: TimeInterval = 45) async throws -> String {
        guard let session = q.sync(execute: { current }) else { throw ClaudeError.cancelled }
        return try await session.ask(message, jpegs: [], timeout: timeout)
    }

    // MARK: private (on q)

    private func refill(system: String, model: String) {
        let k = Self.key(model, system)
        spares.removeAll { s in
            if s.key == k && s.isReady { return false }
            s.terminate(); return true
        }
        while spares.count < spareCount {
            guard let s = try? spawn(system: system, model: model) else { return }
            spares.append(s)
            q.asyncAfter(deadline: .now() + maxSpareAge) { [weak s] in
                guard let s, let i = self.spares.firstIndex(where: { $0 === s }) else { return }
                self.spares.remove(at: i).terminate()
                self.refill(system: system, model: model)
            }
        }
    }

    private func spawn(system: String, model: String) throws -> ClaudeSession {
        if claudePath == nil { claudePath = Self.locateClaude() }
        guard let claude = claudePath else { throw ClaudeError.notFound }
        let fm = FileManager.default
        let cwd = fm.temporaryDirectory.appendingPathComponent("ChamoEmpty", isDirectory: true)
        try? fm.createDirectory(at: cwd, withIntermediateDirectories: true)   // empty: no CLAUDE.md to load
        do {
            return try ClaudeSession(key: Self.key(model, system), executable: claude,
                                     arguments: Self.arguments(model: model, system: system),
                                     environment: Self.environment(claude: claude), cwd: cwd)
        } catch {
            throw ClaudeError.failed(error.localizedDescription)
        }
    }
}
