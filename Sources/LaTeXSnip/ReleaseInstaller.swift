import CommonCrypto
import Foundation

/// Downloads a release zip, proves it is a signed LaTeXSnip of the expected
/// version, and swaps it into place.
///
/// The swap cannot happen while this process is running from the bundle it is
/// replacing, so the last step is a detached `/bin/sh` that waits for this pid
/// to exit, moves the staged bundle over the old one and reopens it. Nothing is
/// executed from a git checkout: a downloaded app has none.
public struct ReleaseInstaller {

    public struct Failure: Error {
        public let message: String
        public init(_ message: String) { self.message = message }
    }

    /// Only a build signed by this team is installed, so a tampered or foreign
    /// zip cannot replace the app.
    public static let pinnedTeamIdentifier = "XFC9GKL27H"
    public static let bundleIdentifier = "dev.suhohan.LaTeXSnip"

    private let fileManager: FileManager
    private let workRoot: URL?

    public init(fileManager: FileManager = .default, workRoot: URL? = nil) {
        self.fileManager = fileManager
        self.workRoot = workRoot
    }

    /// A verified app waiting to be installed, plus the scratch directory that
    /// holds it (removed after the swap).
    public struct Staged {
        public let app: URL
        public let scratch: URL
    }

    /// Downloads and unpacks into a scratch directory, then verifies.
    /// The caller owns the returned directory and should install or delete it.
    public func stage(assetURL: URL, expectedVersion: String,
                      expectedSHA256: String = "",
                      checksumURL: URL? = nil) -> Result<Staged, Failure> {
        let scratch = (workRoot ?? fileManager.temporaryDirectory)
            .appendingPathComponent("latexsnip-release-\(UUID().uuidString.prefix(8))")
        do {
            try fileManager.createDirectory(at: scratch, withIntermediateDirectories: true)
        } catch {
            return .failure(Failure("임시 폴더를 만들지 못했습니다: \(error.localizedDescription)"))
        }

        guard let data = download(assetURL) else {
            try? fileManager.removeItem(at: scratch)
            return .failure(Failure("내려받지 못했습니다: " + assetURL.absoluteString))
        }
        // GitHub reports a sha256 per asset. It also lags a few minutes behind a
        // release that was replaced in place, which is the case this project uses
        // while it is still 0.1.0: never install bytes the release does not
        // describe.
        // 체크섬: 릴리스가 API digest 를 주면 그것을, 없으면 함께 배포한
        // `…zip.sha256` 파일을 쓴다(둘 다 없으면 서명 검증만 남는다).
        var wanted = expectedSHA256
        if wanted.isEmpty, let checksumURL {
            guard let raw = download(checksumURL),
                  let text = String(data: raw, encoding: .utf8) else {
                try? fileManager.removeItem(at: scratch)
                return .failure(Failure("릴리스 체크섬 파일을 내려받지 못했습니다 — 잠시 후 다시 시도합니다"))
            }
            wanted = ReleaseInstaller.parseChecksumFile(text)
            guard !wanted.isEmpty else {
                try? fileManager.removeItem(at: scratch)
                return .failure(Failure("릴리스 체크섬 파일을 읽지 못했습니다: " + checksumURL.absoluteString))
            }
        }
        if !wanted.isEmpty {
            let actual = ReleaseInstaller.sha256(of: data)
            guard actual == wanted.lowercased() else {
                try? fileManager.removeItem(at: scratch)
                return .failure(Failure("내려받은 파일이 릴리스 체크섬과 다릅니다 (배포 캐시가 아직 갱신되지 않았습니다) — 잠시 후 다시 시도합니다"))
            }
        }
        let zip = scratch.appendingPathComponent("release.zip")
        do {
            try data.write(to: zip)
        } catch {
            try? fileManager.removeItem(at: scratch)
            return .failure(Failure("내려받은 파일을 쓰지 못했습니다: \(error.localizedDescription)"))
        }

        let unpacked = scratch.appendingPathComponent("unpacked")
        let unzip = runTool("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path])
        if unzip.status != 0 {
            try? fileManager.removeItem(at: scratch)
            return .failure(Failure("압축을 풀지 못했습니다: " + String(unzip.output.suffix(200))))
        }

        let app = unpacked.appendingPathComponent("LaTeXSnip.app")
        guard fileManager.fileExists(atPath: app.path) else {
            try? fileManager.removeItem(at: scratch)
            return .failure(Failure("압축 안에 LaTeXSnip.app 이 없습니다"))
        }

        if let failure = verify(app: app, expectedVersion: expectedVersion) {
            try? fileManager.removeItem(at: scratch)
            return .failure(failure)
        }
        return .success(Staged(app: app, scratch: scratch))
    }

    /// Checks the staged bundle the way a user would expect: right app, right
    /// version, valid signature from the pinned team.
    public func verify(app: URL, expectedVersion: String) -> Failure? {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard let info = NSDictionary(contentsOf: plist) as? [String: Any] else {
            return Failure("Info.plist 을 읽지 못했습니다")
        }
        guard (info["CFBundleIdentifier"] as? String) == ReleaseInstaller.bundleIdentifier else {
            return Failure("다른 앱입니다 (bundle id " + ((info["CFBundleIdentifier"] as? String) ?? "?") + ")")
        }
        let version = (info["CFBundleShortVersionString"] as? String) ?? ""
        guard !expectedVersion.isEmpty, version == expectedVersion else {
            return Failure("버전이 다릅니다 (기대 " + expectedVersion + ", 실제 " + version + ")")
        }

        let signature = runTool("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        guard signature.status == 0 else {
            return Failure("서명 검증 실패: " + String(signature.output.suffix(200)))
        }
        let details = runTool("/usr/bin/codesign", ["-dv", "--verbose=4", app.path])
        let text = details.output
        guard text.contains("TeamIdentifier=" + ReleaseInstaller.pinnedTeamIdentifier) else {
            return Failure("서명 팀이 다릅니다 (기대 " + ReleaseInstaller.pinnedTeamIdentifier + ")")
        }
        return nil
    }

    /// Moves the staged app over the destination and reopens it.
    /// `relaunch: false` leaves the copy in place without starting it (tests,
    /// or an install into a scratch directory).
    @discardableResult
    public func install(staged: Staged, to destination: URL, relaunch: Bool) -> Bool {
        let script = fileManager.temporaryDirectory
            .appendingPathComponent("latexsnip-swap-\(UUID().uuidString.prefix(8)).sh")
        let pid = ProcessInfo.processInfo.processIdentifier
        var lines = ["#!/bin/sh"]
        if relaunch {
            lines.append("while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done")
        }
        lines.append("/bin/rm -rf '\(destination.path).old'")
        if fileManager.fileExists(atPath: destination.path) {
            lines.append("/bin/mv '\(destination.path)' '\(destination.path).old'")
        }
        lines.append("/usr/bin/ditto '\(staged.app.path)' '\(destination.path)'")
        lines.append("/usr/bin/xattr -dr com.apple.quarantine '\(destination.path)' 2>/dev/null")
        lines.append("/bin/rm -rf '\(destination.path).old'")
        lines.append("/bin/rm -rf '\(staged.scratch.path)'")
        if relaunch {
            lines.append("/usr/bin/open '\(destination.path)'")
        }
        // The script removes itself last: nothing may be left in the temp dir.
        lines.append("/bin/rm -f " + "$0")  // $0 = this script
        let body = lines.joined(separator: "\n") + "\n"
        do {
            try body.write(to: script, atomically: true, encoding: .utf8)
            try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        } catch {
            Log.shared.write("update: cannot write swap script: \(error.localizedDescription)")
            return false
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            Log.shared.write("update: cannot run swap script: \(error.localizedDescription)")
            return false
        }
        if !relaunch {
            // Nothing to wait for: the script does the copy and exits at once.
            process.waitUntilExit()
            try? fileManager.removeItem(at: script)
            return process.terminationStatus == 0
        }
        Log.shared.write("update: swap script \(script.path) will replace \(destination.path) after pid \(pid) exits")
        return true
    }

    /// Lowercase hex sha256 of the downloaded bytes.
    /// `sha256sum` 출력 형식(`<hex>  <파일>`)과 hex 한 줄을 모두 받는다.
    public static func parseChecksumFile(_ text: String) -> String {
        for line in text.split(separator: "\n") {
            let head = line.split(separator: " ").first.map(String.init) ?? ""
            let hex = head.trimmingCharacters(in: .whitespaces).lowercased()
            if hex.count == 64, hex.allSatisfy({ $0.isHexDigit }) { return hex }
        }
        return ""
    }

    public static func sha256(of data: Data) -> String {
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { buffer in
            _ = CC_SHA256(buffer.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func download(_ url: URL) -> Data? {
        // A file:// asset is how the update path is tested without the network.
        if url.isFileURL { return try? Data(contentsOf: url) }
        var request = URLRequest(url: url)
        request.setValue("LaTeXSnip", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 120
        var data: Data?
        var result = Data()
        let semaphore = DispatchSemaphore(value: 0)
        let session = URLSession(configuration: .ephemeral)
        session.dataTask(with: request) { body, response, _ in
            defer { semaphore.signal() }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200, let body { result = body }
        }.resume()
        semaphore.wait()
        data = result.isEmpty ? nil : result
        return data
    }

    private func runTool(_ path: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return (-1, "실행 실패: \(error.localizedDescription)")
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
}
