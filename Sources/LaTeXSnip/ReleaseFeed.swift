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
    /// Where the answer came from: the JSON API (`releases/latest`) or the
    /// release Atom feed, which GitHub serves without the API's rate limit.
    public enum Source: String { case api, atom }

    public var tag: String
    public var title: String
    public var pageURL: String
    public var publishedAt: Date?
    public var assets: [ReleaseAsset]
    /// The release notes as the release published them (`body` in the API
    /// object, the Atom entry's content as plain text). The app only displays
    /// them: nothing here is ever written back.
    public var notes: String = ""
    /// The repository the release belongs to, when the feed says so.
    public var repositoryURL: String = ""
    public var source: Source = Source.api

    public init(tag: String, title: String = "", pageURL: String = "",
                publishedAt: Date? = nil, assets: [ReleaseAsset] = [],
                notes: String = "", repositoryURL: String = "") {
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

    /// The published `…zip.sha256` file, when the release has one. It keeps
    /// checksum verification working when the API's own `digest` is missing
    /// (the Atom feed reports no assets at all).
    public var checksumAsset: ReleaseAsset? {
        assets.first { $0.name.lowercased().hasSuffix(".zip.sha256") }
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

    /// Where the 「GitHub 저장소」 button goes when the feed cannot say which
    /// repository it came from (a file path, a bare JSON fixture).
    public static let defaultRepositoryURL = "https://github.com/suho-han/latex-snip"

    /// Used by tests and by `--release-feed`; a plain file path or http(s) URL.
    public let url: String
    /// Where to ask when `url` cannot answer (GitHub's Atom feed). Derived from
    /// an api.github.com URL; overridable so the fallback is testable offline.
    public let atomURL: String?
    private let session: URLSession

    public init(url: String = ReleaseFeed.defaultURL, atomURL: String? = nil, timeout: TimeInterval = 20) {
        self.url = url
        self.atomURL = atomURL ?? ReleaseFeed.atomURL(for: url)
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
        // The feed can be the Atom document itself (tests, --release-feed).
        if url.lowercased().hasSuffix(".atom") {
            if url.hasPrefix("/") || url.hasPrefix("file://") {
                return ReleaseFeed.loadAtomFile(url)
            }
            return rawFetch(url).flatMap { data in
                ReleaseFeed.parseAtom(data, repositoryURL: ReleaseFeed.repositoryURL(forAtom: url))
            }
        }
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

    /// GET a URL as bytes (no JSON/Atom assumption). Same semaphore shape as
    /// `fetch()` so the caller stays synchronous.
    func rawFetch(_ address: String) -> Result<Data, ReleaseFeedError> {
        guard let request = ReleaseFeed.request(for: address) else {
            return .failure(.malformed("주소가 올바르지 않습니다: " + address))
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
        return result
    }

    static func repositoryURL(forAtom url: String) -> String {
        guard let range = url.range(of: "/releases.atom") else { return "" }
        return String(url[url.startIndex..<range.lowerBound])
    }

    /// `https://github.com/<owner>/<repo>/releases/tag/v0.1.0` → the repository
    /// page, so the settings window can link to it.
    static func repositoryURL(forPage page: String) -> String {
        guard let range = page.range(of: "/releases/tag/") else { return "" }
        let base = String(page[page.startIndex..<range.lowerBound])
        return base.hasSuffix("/") ? String(base.dropLast()) : base
    }

    static func repositoryURL(forAPI url: String) -> String {
        guard let range = url.range(of: "://api.github.com/repos/") else { return "" }
        let slug = url[range.upperBound...].replacingOccurrences(of: "/releases/latest", with: "")
        return "https://github.com/" + slug
    }

    static func loadFile(_ path: String) -> Result<ReleaseInfo, ReleaseFeedError> {
        var file = path
        if file.hasPrefix("file://") { file = String(file.dropFirst("file://".count)) }
        guard let data = FileManager.default.contents(atPath: file) else {
            return .failure(.notFound)
        }
        return parse(data)
    }

    static func loadAtomFile(_ path: String) -> Result<ReleaseInfo, ReleaseFeedError> {
        var file = path
        if file.hasPrefix("file://") { file = String(file.dropFirst("file://".count)) }
        guard let data = FileManager.default.contents(atPath: file) else { return .failure(.notFound) }
        return parseAtom(data, repositoryURL: ReleaseFeed.repositoryURL(forAtom: file))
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
        info.notes = ((object["body"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        info.repositoryURL = ReleaseFeed.repositoryURL(forPage: info.pageURL)
        for raw in (object["assets"] as? [[String: Any]]) ?? [] {
            guard let name = raw["name"] as? String else { continue }
            let url = (raw["browser_download_url"] as? String) ?? (raw["url"] as? String) ?? ""
            let size = (raw["size"] as? Int) ?? 0
            let digest = (raw["digest"] as? String) ?? ""
            info.assets.append(ReleaseAsset(name: name, url: url, size: size, digest: digest))
        }
        return .success(info)
    }

    /// `https://api.github.com/repos/<owner>/<repo>/releases/latest`
    /// → `https://github.com/<owner>/<repo>/releases.atom`.
    /// GitHub serves the Atom feed from its web front end, so it is not part of
    /// the 60-requests-per-hour anonymous API budget.
    public static func atomURL(for url: String) -> String? {
        guard url.hasSuffix("/releases/latest"),
              let range = url.range(of: "://api.github.com/repos/") else { return nil }
        let slug = url[range.upperBound...].dropLast("/releases/latest".count)
        guard !slug.isEmpty, slug.filter({ $0 == "/" }).count == 1 else { return nil }
        return "https://github.com/" + slug + "/releases.atom"
    }

    /// The newest `<entry>` of a release Atom feed: tag from its link, publish
    /// time from `<updated>`. Asset URLs are rebuilt from the repository and
    /// the tag, because the feed does not list files.
    public static func parseAtom(_ data: Data, repositoryURL: String) -> Result<ReleaseInfo, ReleaseFeedError> {
        guard let text = String(data: data, encoding: .utf8), text.contains("<feed") else {
            return .failure(.malformed("Atom 피드가 아닙니다"))
        }
        guard let entry = ReleaseFeed.firstElement("entry", in: text) else {
            return .failure(.notFound)
        }
        // 엔트리의 링크는 self-closing 이라(<link rel="alternate" …/>) 속성에서
        // 태그를 직접 뽑는다: https://github.com/<owner>/<repo>/releases/tag/v0.1.0
        guard let marker = entry.range(of: "/releases/tag/") else {
            return .failure(.malformed("릴리스 태그 링크가 없습니다"))
        }
        let rest = entry[marker.upperBound...]
        let tagEnd = rest.firstIndex { $0 == "\"" || $0 == "<" } ?? rest.endIndex
        let tag = String(rest[..<tagEnd])
        guard !tag.isEmpty else { return .failure(.malformed("릴리스 태그가 비었습니다")) }
        let pagePath = "/releases/tag/" + tag
        var info = ReleaseInfo(tag: tag)
        info.source = .atom
        info.title = ReleaseFeed.plainText(ReleaseFeed.firstElement("title", in: entry) ?? tag)
        let repoBase = repositoryURL.hasSuffix("/") ? String(repositoryURL.dropLast()) : repositoryURL
        info.pageURL = repoBase + pagePath
        info.repositoryURL = repoBase
        info.publishedAt = ReleaseFeed.firstElement("updated", in: entry)
            .flatMap { ReleaseFeed.dateFormatter.date(from: ReleaseFeed.plainText($0)) }
        // Atom 은 본문을 escape 된 HTML 로 준다 — 화면에는 plain text 로 보여 준다.
        if let content = ReleaseFeed.firstElement("content", in: entry) {
            info.notes = ReleaseFeed.textFromHTML(content)
        }

        // 파일 목록이 없으니 자산 경로는 규칙으로 만든다: releases/download/<tag>/LaTeXSnip-<버전>.zip
        var body = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        if let dash = body.firstIndex(of: "-") { body = String(body[body.startIndex..<dash]) }
        let base = repositoryURL.hasSuffix("/") ? String(repositoryURL.dropLast()) : repositoryURL
        let download = base + "/releases/download/" + tag + "/LaTeXSnip-" + body + ".zip"
        if let url = URL(string: download) {
            info.assets = [ReleaseAsset(name: "LaTeXSnip-" + body + ".zip", url: url.absoluteString)]
        }
        return .success(info)
    }

    /// Inner text of the first `<name …>` element (attributes are skipped).
    static func firstElement(_ name: String, in text: String) -> String? {
        guard let open = text.range(of: "<" + name),
              let tagEnd = text.range(of: ">", range: open.upperBound..<text.endIndex),
              let close = text.range(of: "</" + name + ">", range: tagEnd.upperBound..<text.endIndex) else { return nil }
        return String(text[tagEnd.upperBound..<close.lowerBound])
    }

    static func plainText(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The Atom entry's `<content>` is HTML, escaped once more by XML. Decode,
    /// drop the tags and decode whatever the tags were wrapping (`&amp;` inside
    /// a code span, for instance).
    static func textFromHTML(_ html: String) -> String {
        let decoded = plainText(html)
        var plain = ""
        var insideTag = false
        for character in decoded {
            if character == "<" { insideTag = true; continue }
            if character == ">" { insideTag = false; continue }
            if !insideTag { plain.append(character) }
        }
        // 태그가 줄을 나눠 주던 자리는 빈 줄이 되지 않도록 정리한다.
        let lines = plain.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return plainText(lines.joined(separator: "\n"))
    }

    static let dateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}
