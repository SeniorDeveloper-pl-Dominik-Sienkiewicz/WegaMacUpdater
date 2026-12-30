import Foundation

/// One model the local Ollama server lists. It carries no update state: whether its name
/// points to newer content is only asked when the user wants it, so a model never counts as an update.
public struct OllamaModel: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Kept on this Mac; whether it came from the library or was made here is not established.
        case local
        /// Made on this Mac from `base`.
        case ownVariant(base: String)
        /// Runs elsewhere; only a small stub is stored here.
        case cloudReference
    }

    public let name: String
    /// `nil` when the server does not say.
    public let sizeInBytes: Int64?
    /// Identifies the listed content; it has no order.
    public let digest: String?
    public let kind: Kind
    /// When the server's own file for this name was written; `nil` when it does not say.
    public let manifestTime: OllamaFileTime?

    public init(
        name: String, sizeInBytes: Int64?, digest: String?, kind: Kind, manifestTime: OllamaFileTime? = nil
    ) {
        self.name = name
        self.sizeInBytes = sizeInBytes
        self.digest = digest
        self.kind = kind
        self.manifestTime = manifestTime
    }

    /// A download by the name of the user's own variant could replace it with another model.
    public var canBeDownloadedAgain: Bool {
        switch kind {
        case .ownVariant, .cloudReference: false
        default: true
        }
    }
}
