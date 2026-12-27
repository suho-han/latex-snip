import Foundation

/// Signing in to Codex from the settings window. The CLI owns the login: the app
/// opens `codex login` in Terminal, which finishes in the browser, and then only
/// asks `codex login status`. No token passes through this app.
struct CodexLogin {

    enum State: Equatable {
        case missing            // no executable at the configured path
        case loggedOut
        case subscription       // signed in with a ChatGPT account
        case other              // signed in some other way, such as an API key
        case failed(String)
    }

    static let installGuide = URL(string: "https://developers.openai.com/codex/cli")!

    let path: String
    /// Opens the script in Terminal; a test looks at the script instead.
    var open: (URL) throws -> Void = CodexLogin.openInTerminal

    /// The app may be started from Finder, whose PATH does not reach a `codex`
    /// that needs `node`.
    static func environment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let searchPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        if let existing = environment["PATH"], !existing.isEmpty {
            environment["PATH"] = searchPath + ":" + existing
        } else {
            environment["PATH"] = searchPath
        }
        return environment
    }

    // MARK: - Status

    /// Blocks for as long as the CLI takes; call it off the main thread.
    func state(timeout: TimeInterval = 10) -> State {
        guard FileManager.default.isExecutableFile(atPath: path) else { return .missing }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["login", "status"]
        process.environment = Self.environment()
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return .failed(error.localizedDescription) }
        let expired = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: expired)
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        expired.cancel()
        guard process.terminationReason == .exit else { return .failed("응답 없음") }
        return Self.parse(output: output, exitCode: process.terminationStatus)
    }

    static func parse(output: String, exitCode: Int32) -> State {
        if output.contains("Not logged in") { return .loggedOut }
        guard exitCode == 0 else {
            let line = output.split(separator: "\n").last.map(String.init) ?? "종료 코드 \(exitCode)"
            return .failed(String(line.prefix(120)))
        }
        return output.contains("ChatGPT") ? .subscription : .other
    }

    // MARK: - Login

    /// Runs `codex login` in a Terminal window. A `.command` document needs no
    /// automation permission, unlike telling Terminal what to do.
    func start() throws {
        let script = FileManager.default.temporaryDirectory
            .appendingPathComponent("latexsnip-codex-login-\(UUID().uuidString).command")
        try Data(self.script().utf8).write(to: script)
        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
            try open(script)
        } catch {
            try? FileManager.default.removeItem(at: script)
            throw error
        }
    }

    /// Terminal starts it from a login shell, which may point CODEX_HOME at some
    /// other account, so the folder recognition will read is named here.
    func script(environment: [String: String] = CodexLogin.environment()) -> String {
        let home = environment["CODEX_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory() + "/.codex"
        return """
        #!/bin/sh
        /bin/rm -f -- "$0"
        export CODEX_HOME=\(Self.quoted(home))
        export PATH=\(Self.quoted(environment["PATH"] ?? "/usr/bin:/bin"))
        /bin/mkdir -p -m 700 -- "$CODEX_HOME"
        \(Self.quoted(path)) login && echo && echo 'LaTeXSnip: 로그인되었습니다. 이 창은 닫아도 됩니다.'

        """
    }

    static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func openInTerminal(_ script: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-b", "com.apple.Terminal", script.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw RecognizerError.failed("터미널을 열지 못했습니다. 터미널에서 codex login 을 직접 실행하세요.")
        }
    }
}
