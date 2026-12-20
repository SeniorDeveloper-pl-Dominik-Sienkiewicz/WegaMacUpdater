import Foundation

public enum MicrosoftEdgeReleaseChannel: String, Codable, Sendable {
    case stable = "Stable"
    case beta = "Beta"
    case dev = "Dev"

    init?(bundleIdentifier: String?) {
        switch bundleIdentifier {
        case "com.microsoft.edgemac": self = .stable
        case "com.microsoft.edgemac.Beta": self = .beta
        case "com.microsoft.edgemac.Dev": self = .dev
        default: return nil
        }
    }

    var sourceLabel: String {
        self == .stable ? "Microsoft Edge" : "Microsoft Edge \(rawValue)"
    }

    fileprivate var caskToken: String {
        switch self {
        case .stable: "microsoft-edge"
        case .beta: "microsoft-edge@beta"
        case .dev: "microsoft-edge@dev"
        }
    }
}

/// The enterprise feed lists published packages, independently of client-specific updater rollout.
public struct MicrosoftEdgeUpdateChecker: VendorUpdateChecker {
    public let client: HTTPClient

    public init(client: HTTPClient = .shared) { self.client = client }

    static func allowsCask(_ token: String, for app: ApplicationInfo) -> Bool {
        guard let channel = MicrosoftEdgeReleaseChannel(bundleIdentifier: app.bundleIdentifier) else { return true }
        return token == channel.caskToken
    }

    public func plan(for app: ApplicationInfo) -> VendorCheckPlan? {
        guard let channel = MicrosoftEdgeReleaseChannel(bundleIdentifier: app.bundleIdentifier) else { return nil }
        return VendorCheckPlan(request: HTTPRequest(url: AppEndpoints.shared.edgeProductsURL, enableETag: true)) { data in
            guard let installed = app.version, Self.isValidVersion(installed),
                  let products = try? JSONDecoder().decode([Product].self, from: data),
                  let latest = products.filter({ $0.name == channel.rawValue }).flatMap(\.releases)
                      .compactMap(\.macOSVersion).max(by: { isUpgrade(installed: $0, latest: $1, scheme: .numericBuild) })
            else { return .decided(.failed) }
            return .candidate(VendorCandidate(latest: latest, installed: installed,
                                              source: .edge(channel: channel), scheme: .numericBuild))
        }
    }

    static func isValidVersion(_ version: String) -> Bool {
        let components = version.split(separator: ".", omittingEmptySubsequences: false)
        return components.count == 4 && components.allSatisfy {
            !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } && Int($0) != nil
        }
    }

    private struct Product: Decodable {
        let name: String
        let releases: [Release]

        enum CodingKeys: String, CodingKey {
            case name = "Product"
            case releases = "Releases"
        }
    }

    private struct Release: Decodable {
        let platform: String?
        let architecture: String?
        let version: String?
        let artifacts: [Artifact]?

        enum CodingKeys: String, CodingKey {
            case platform = "Platform"
            case architecture = "Architecture"
            case version = "ProductVersion"
            case artifacts = "Artifacts"
        }

        var macOSVersion: String? {
            guard platform?.lowercased() == "macos", architecture?.lowercased() == "universal",
                  let version, MicrosoftEdgeUpdateChecker.isValidVersion(version),
                  artifacts?.contains(where: \.isPackage) == true else { return nil }
            return version
        }
    }

    private struct Artifact: Decodable {
        let name: String?
        let location: String?

        enum CodingKeys: String, CodingKey {
            case name = "ArtifactName"
            case location = "Location"
        }

        var isPackage: Bool {
            guard name?.lowercased() == "pkg", let location,
                  let url = URLComponents(string: location), url.scheme?.lowercased() == "https",
                  let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return false }
            return url.path.lowercased().hasSuffix(".pkg")
        }
    }
}
