import Foundation

/// A version as releases write it: `v0.1.2`, `0.1.2`, `1.0`, `1.0.0-beta.1`.
///
/// Only the numeric components decide "newer"; a suffix (`-beta`, `-rc1`) makes
/// a version *older* than the same numbers without one, so a pre-release never
/// replaces a real release.
public struct ReleaseVersion: Equatable, Comparable, CustomStringConvertible {

    public let raw: String
    public let components: [Int]
    /// Empty for a final release; "beta.2", "rc1" … for a pre-release.
    public let prerelease: String

    public var isPrerelease: Bool { !prerelease.isEmpty }

    public init?(_ text: String) {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        if body.hasPrefix("v") || body.hasPrefix("V") { body.removeFirst() }
        guard !body.isEmpty else { return nil }
        // Drop build metadata (+sha) and split off the pre-release suffix.
        if let plus = body.firstIndex(of: "+") { body = String(body[body.startIndex..<plus]) }
        var suffix = ""
        if let dash = body.firstIndex(of: "-") {
            suffix = String(body[body.index(after: dash)...])
            body = String(body[body.startIndex..<dash])
        }
        let parts = body.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard let value = Int(part), value >= 0 else { return nil }
            numbers.append(value)
        }
        raw = text
        components = numbers
        prerelease = suffix.lowercased()
    }

    public var description: String { raw }

    /// Trailing zeroes do not matter: 1.0 == 1.0.0.
    private func padded(_ count: Int) -> [Int] {
        if components.count >= count { return Array(components.prefix(count)) }
        return components + Array(repeating: 0, count: count - components.count)
    }

    public static func < (lhs: ReleaseVersion, rhs: ReleaseVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        let left = lhs.padded(count)
        let right = rhs.padded(count)
        for index in 0..<count where left[index] != right[index] {
            return left[index] < right[index]
        }
        if lhs.isPrerelease != rhs.isPrerelease { return lhs.isPrerelease }
        // 1.0.0-beta < 1.0.0-rc1: same numbers, so the suffix decides.
        return lhs.prerelease < rhs.prerelease
    }

    /// Semantic equality: v1.0 == 1.0.0, but a pre-release never equals its
    /// final release.
    public static func == (lhs: ReleaseVersion, rhs: ReleaseVersion) -> Bool {
        guard lhs.prerelease == rhs.prerelease else { return false }
        let count = max(lhs.components.count, rhs.components.count)
        return lhs.padded(count) == rhs.padded(count)
    }
}

/// One downloadable file of a release.
public struct ReleaseAsset: Equatable {
    public var name: String
    public var url: String
    public var size: Int
    /// "sha256:<hex>" as GitHub reports it. Empty when the server omits it.
    public var digest: String

    public init(name: String, url: String, size: Int = 0, digest: String = "") {
        self.name = name
        self.url = url
        self.size = size
        self.digest = digest
    }

    public var sha256: String {
        guard digest.lowercased().hasPrefix("sha256:") else { return "" }
        return String(digest.dropFirst("sha256:".count)).lowercased()
    }
}

/// What the release feed says about the newest release.
public struct ReleaseInfo: Equatable {
    public var tag: String
    public var title: String
    public var pageURL: String
    public var publishedAt: Date?
    public var assets: [ReleaseAsset]

    public init(tag: String, title: String = "", pageURL: String = "",
                publishedAt: Date? = nil, assets: [ReleaseAsset] = []) {
        self.tag = tag
        self.title = title
        self.pageURL = pageURL
        self.publishedAt = publishedAt
        self.assets = assets
    }

    public var version: ReleaseVersion? { ReleaseVersion(tag) }

    /// The zip the app installs from. Releases publish `LaTeXSnip-<version>.zip`;
    /// anything else (a .sha256, a source tarball) is ignored.
    public var installerAsset: ReleaseAsset? {
        let zips = assets.filter { $0.name.lowercased().hasSuffix(".zip") }
        if let versioned = zips.first(where: {
            $0.name.lowercased().hasPrefix("latexsnip-") && $0.name.lowercased().contains(tagVersionText)
        }) {
            return versioned
        }
        if let named = zips.first(where: { $0.name.lowercased().hasPrefix("latexsnip-") }) {
            return named
        }
        return zips.first
    }

    private var tagVersionText: String {
        var body = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        if let dash = body.firstIndex(of: "-") { body = String(body[body.startIndex..<dash]) }
        return body.lowercased()
    }
}

public enum ReleaseFeedError: Error, Equatable {
    case notFound
    case http(Int)
    case transport(String)
    case malformed(String)

    public var message: String {
        switch self {
        case .notFound:
            return "릴리스가 없거나 저장소가 비공개입니다"
        case .http(let code) where code == 403 || code == 429:
            // GitHub's anonymous API allows 60 requests an hour per address;
            // a burst of checks (or a shared address) hits the wall.
            return "릴리스 서버가 잠시 막았습니다 (HTTP \(code), 익명 API 한도) — 곧 다시 시도합니다"
        case .http(let code):
            return "릴리스 서버 응답 \(code)"
        case .transport(let text):
            return "네트워크 오류: " + text
        case .malformed(let text):
            return "릴리스 정보를 읽지 못했습니다: " + text
        }
    }
}

/// Reads release metadata without any credentials: the app never stores a
/// GitHub token, so the check has to work for a public repository.
public struct ReleaseFeed {

    public static let defaultURL = "https://api.github.com/repos/suho-han/latex-snip/releases/latest"

    /// Used by tests and by `--release-feed`; a plain file path or http(s) URL.
    public let url: String
    private let session: URLSession

    public init(url: String = ReleaseFeed.defaultURL, timeout: TimeInterval = 20) {
        self.url = url
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 2
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    /// GitHub wants a User-Agent; it also tolerates ?per_page on the collection.
    static func request(for url: String) -> URLRequest? {
        guard let parsed = URL(string: url) else { return nil }
        var request = URLRequest(url: parsed)
        request.setValue("LaTeXSnip", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        return request
    }

    /// Synchronous on purpose: the caller runs on a utility queue and the menu
    /// bar app has nothing else to do while a 20 s check is in flight.
    public func fetch() -> Result<ReleaseInfo, ReleaseFeedError> {
        if url.hasPrefix("/") || url.hasPrefix("file://") {
            return ReleaseFeed.loadFile(url)
        }
        guard let request = ReleaseFeed.request(for: url) else {
            return .failure(.malformed("주소가 올바르지 않습니다: " + url))
        }
        var result: Result<Data, ReleaseFeedError> = .failure(.transport("응답 없음"))
        let semaphore = DispatchSemaphore(value: 0)
        let task = session.dataTask(with: request) { data, response, error in
            defer { semaphore.signal() }
            if let error {
                result = .failure(.transport(error.localizedDescription))
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404 { result = .failure(.notFound); return }
            guard status == 200 else { result = .failure(.http(status)); return }
            guard let data else { result = .failure(.malformed("빈 응답")); return }
            result = .success(data)
        }
        task.resume()
        semaphore.wait()
        return result.flatMap { ReleaseFeed.parse($0) }
    }

    static func loadFile(_ path: String) -> Result<ReleaseInfo, ReleaseFeedError> {
        var file = path
        if file.hasPrefix("file://") { file = String(file.dropFirst("file://".count)) }
        guard let data = FileManager.default.contents(atPath: file) else {
            return .failure(.notFound)
        }
        return parse(data)
    }

    /// GitHub's "latest release" object, or a bare object with just a tag.
    public static func parse(_ data: Data) -> Result<ReleaseInfo, ReleaseFeedError> {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(.malformed("JSON 이 아닙니다"))
        }
        guard let tag = (object["tag_name"] as? String) ?? (object["tag"] as? String) else {
            return .failure(.malformed("tag_name 이 없습니다"))
        }
        var info = ReleaseInfo(tag: tag)
        info.title = (object["name"] as? String) ?? tag
        info.pageURL = (object["html_url"] as? String) ?? ""
        info.publishedAt = (object["published_at"] as? String).flatMap(ReleaseFeed.dateFormatter.date(from:))
        for raw in (object["assets"] as? [[String: Any]]) ?? [] {
            guard let name = raw["name"] as? String else { continue }
            let url = (raw["browser_download_url"] as? String) ?? (raw["url"] as? String) ?? ""
            let size = (raw["size"] as? Int) ?? 0
            let digest = (raw["digest"] as? String) ?? ""
            info.assets.append(ReleaseAsset(name: name, url: url, size: size, digest: digest))
        }
        return .success(info)
    }

    static let dateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}
