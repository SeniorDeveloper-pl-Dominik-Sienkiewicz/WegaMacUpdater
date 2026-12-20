import Foundation

/// Public stable desktop releases, as published by Brave per platform and architecture.
public struct BraveUpdateChecker: VendorUpdateChecker {
    public let client: HTTPClient
    private let architecture: @Sendable (URL) -> MacVendorArchitecture?

    public init(client: HTTPClient = .shared,
                architecture: @escaping @Sendable (URL) -> MacVendorArchitecture? = MacVendorArchitecture.installed) {
        self.client = client
        self.architecture = architecture
    }

    public func plan(for app: ApplicationInfo) -> VendorCheckPlan? {
        guard app.bundleIdentifier == "com.brave.Browser", let installed = app.version,
              let release = BraveReleaseVersion.components(installed),
              let platform = architecture(app.path)?.bravePlatform,
              let url = AppEndpoints.shared.braveVersionsURL(platform: platform) else { return nil }
        return VendorCheckPlan(request: HTTPRequest(url: url, enableETag: true)) { data in
            guard let latest = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  BraveReleaseVersion.components(latest, publicRelease: true) != nil else { return .decided(.failed) }
            return .candidate(VendorCandidate(latest: latest, installed: installed, recordedInstalled: release.map(String.init).joined(separator: "."),
                                              source: .brave, scheme: .braveRelease))
        }
    }
}

/// The bundle can prefix the Brave release version with the Chromium major. The
/// public release endpoint publishes just the three-component Brave version.
enum BraveReleaseVersion {
    static func components(_ value: String, publicRelease: Bool = false) -> [Int]? {
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        let numbers = fields.compactMap { Int($0) }
        guard numbers.count == fields.count else { return nil }
        let release: [Int]
        if numbers.count == 4, !publicRelease, numbers[0] > 1 { release = Array(numbers.dropFirst()) }
        else if numbers.count == 3 { release = numbers }
        else { return nil }
        // Brave's supported public stable series is currently 1.x.y. Reject a truncated
        // four-component bundle string that could otherwise be read as a newer release.
        guard release.first == 1 else { return nil }
        return release
    }
}
