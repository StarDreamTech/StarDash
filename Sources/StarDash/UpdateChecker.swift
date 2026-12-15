import Foundation

enum UpdateChecker {
    static let daily: TimeInterval = 24 * 60 * 60
    static let retry: TimeInterval = 60 * 60
    private static let api = URL(string: "https://api.github.com/repos/StarDreamTech/StarDash/releases/latest")!
    private static let page = URL(string: "https://github.com/StarDreamTech/StarDash/releases/latest")!

    typealias Fetch = (URLRequest) async throws -> (Data, URLResponse)

    static func latest(fetch: Fetch = { try await URLSession.shared.data(for: $0) }) async throws -> PublishedRelease? {
        var request = URLRequest(url: api, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("StarDash/\(AppLifecycle.version)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await fetch(request)
            guard let http = response as? HTTPURLResponse else { throw dashError("更新服务没有返回有效响应。") }
            if http.statusCode == 404 { return nil }
            guard http.statusCode == 200 else { throw dashError("更新检查失败（HTTP \(http.statusCode)）。") }
            return try JSONDecoder().decode(PublishedRelease.self, from: data)
        } catch {
            try Task.checkCancellation()
            // The public latest-release redirect is independent of the API rate limit.
            var fallback = URLRequest(url: page, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            fallback.httpMethod = "HEAD"
            let (_, response) = try await fetch(fallback)
            let prefix = "/StarDreamTech/StarDash/releases/tag/"
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let url = http.url, url.scheme == "https", url.host == "github.com",
                  url.path.hasPrefix(prefix) else { throw error }
            let tag = String(url.path.dropFirst(prefix.count))
            guard ReleaseVersion(tag) != nil else { throw dashError("无法识别 GitHub 发布版本。") }
            return PublishedRelease(tag_name: tag, draft: false, prerelease: false)
        }
    }
}
