import Foundation

public struct HomebrewInstallerAsset: Equatable, Sendable {
    public let version: String
    public let name: String
    public let downloadURL: URL
    public let releaseURL: URL

    public init(version: String, name: String, downloadURL: URL, releaseURL: URL) {
        self.version = version
        self.name = name
        self.downloadURL = downloadURL
        self.releaseURL = releaseURL
    }
}

/// Resolves Homebrew's official signed `.pkg` installer from GitHub Releases and pins
/// the Developer ID Installer Team IDs used by Homebrew's release maintainers.
public enum HomebrewInstallerRelease {
    public static let allowedTeamIDs: Set<String> = ["927JGANW46", "6248TWFRH6"]

    static func selectPackageAsset(from release: GitHubRelease) -> HomebrewInstallerAsset? {
        guard !release.draft, !release.prerelease else { return nil }
        guard let htmlURL = release.htmlURL,
              let releaseURL = URL(string: htmlURL),
              releaseURL.scheme?.lowercased() == "https",
              releaseURL.host?.lowercased() == "github.com" else {
            return nil
        }

        let version = normalizeGitTag(release.tagName)
        guard !version.isEmpty else { return nil }

        for asset in release.assets ?? [] {
            guard asset.name.hasPrefix("Homebrew-"),
                  asset.name.lowercased().hasSuffix(".pkg"),
                  let downloadURL = URL(string: asset.browserDownloadURL),
                  downloadURL.scheme?.lowercased() == "https",
                  downloadURL.host?.lowercased() == "github.com",
                  downloadURL.path.hasPrefix("/Homebrew/brew/releases/download/") else {
                continue
            }
            return HomebrewInstallerAsset(
                version: version,
                name: asset.name,
                downloadURL: downloadURL,
                releaseURL: releaseURL
            )
        }
        return nil
    }

    public static func fetchLatest(
        client: HTTPClient = .shared,
        repo: String = AppEndpoints.homebrewGitHubRepository
    ) async -> HomebrewInstallerAsset? {
        guard let url = AppEndpoints.shared.githubLatestReleaseURL(repo: repo) else {
            return nil
        }
        guard let response = try? await client.get(
            url,
            headers: GitHubAuth.headers(),
            enableETag: true
        ), response.statusCode == 200,
              let release = try? JSONDecoder().decode(GitHubRelease.self, from: response.data) else {
            return nil
        }
        return selectPackageAsset(from: release)
    }
}
