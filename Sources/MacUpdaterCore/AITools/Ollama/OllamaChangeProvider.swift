import CryptoKit
import Foundation

/// Downloads one model of the local Ollama server again. The server replaces the old one, so there is
/// no way back. Wega starts no server, and loads and deletes no model.
///
/// A plan is bound to the server it was made for: once Ollama is set to another one, nothing is
/// downloaded and nothing is proven.
public struct OllamaChangeProvider: AIToolsChangeProviding {
    public typealias Conditions = @Sendable (_ models: [OllamaModel], _ folders: [URL]) async -> OllamaChangeConditions

    private let settings: @Sendable () async -> OllamaSettings
    private let transport: any HTTPTransport
    private let registry: OllamaRegistry
    private let pull: OllamaPull
    private let conditions: Conditions

    public init(
        settings: @escaping @Sendable () async -> OllamaSettings = { await .live() },
        transport: any HTTPTransport = OllamaModelTransport(),
        registry: OllamaRegistry = OllamaRegistry(), pull: OllamaPull = OllamaPull(),
        conditions: @escaping Conditions = { await .live(models: $0, folders: $1) }
    ) {
        self.settings = settings
        self.transport = transport
        self.registry = registry
        self.pull = pull
        self.conditions = conditions
    }

    public func finding(for target: AIToolsChangeTarget) async throws -> AIToolsChangeFinding {
        guard case .update(.model(let name)) = target else { return .blocked(.notSupported) }
        let settings = await settings()
        let models: [OllamaModel]
        let model: OllamaModel
        switch try await lister(at: settings.address).list() {
        case .listed(let listed, let unreadable):
            guard let match = listed.first(where: { $0.name == name }) else {
                return .blocked(unreadable > 0 ? .unreadable : .itemMissing)
            }
            (models, model) = (listed, match)
        case .notRunning: return .blocked(.serverNotRunning)
        case .failed: return .blocked(.unreadable)
        }
        switch model.kind {
        case .cloudReference: return .blocked(.cloudModel)
        case .ownVariant: return .blocked(.ownVariant)
        case .local: break
        }
        guard let installed = Self.state(of: model), case .thisMac(let server) = settings.address else {
            return .blocked(.unreadable)
        }

        let manifest: OllamaRegistry.Manifest?
        switch try await registry.manifest(of: name) {
        case .holds(let current): manifest = current
        case .gone: return .blocked(.sourceGone)
        case .unknown: manifest = nil
        }
        let candidate = manifest.map { AIToolsChangeState(revision: $0.digest) }
        guard candidate != installed else { return .nothingToUpdate }

        let layers = manifest?.layers ?? []
        let consents: Set<AIToolsChangeConsent>
        switch verdict(on: model, layers: layers, given: await conditions(models, settings.modelsFolders)) {
        case .postponed(let reasons): return .blocked(.postponed(reasons))
        case .needsUnknownTransferConsent: consents = [.unknownTransferSize]
        case .allowed: consents = []
        }
        return .ready(AIToolsChangePlan(
            target: target, item: .model(name: name), method: .ollama, installed: installed, candidate: candidate,
            consents: consents,
            evidence: [OllamaChangeEvidence.server(server)]
                + OllamaChangeEvidence.tags(models, besides: name) + OllamaChangeEvidence.layers(layers)
        ))
    }

    public func perform(
        _ plan: AIToolsChangePlan, operation: UUID, progress: @escaping @Sendable (AIToolsTransferProgress) -> Void
    ) async -> AIToolsChangeCommandEnd {
        guard plan.method == .ollama, case .update(.model(let name)) = plan.target,
              let server = await server(of: plan) else { return .couldNotStart }
        return await pull.run(
            model: name, at: server, expected: OllamaChangeEvidence.layers(in: plan.evidence), progress: progress
        )
    }

    public func state(after plan: AIToolsChangePlan) async throws -> AIToolsChangeState? {
        guard case .model(let name) = plan.item, let server = await server(of: plan),
              case .listed(let models, _) = try await lister(at: .thisMac(server)).list() else { return nil }
        let others = Set(OllamaChangeEvidence.tags(models, besides: name))
        guard OllamaChangeEvidence.tags(in: plan.evidence).allSatisfy(others.contains) else { return nil }
        return models.first { $0.name == name }.flatMap(Self.state)
    }

    /// Asks the server Ollama is set to now: without a plan, which one it was then is not known.
    public func state(of item: AIToolsItem) async throws -> AIToolsChangeState? {
        guard case .model(let name) = item,
              case .listed(let models, _) = try await lister(at: await settings().address).list() else { return nil }
        return models.first { $0.name == name }.flatMap(Self.state)
    }

    private func lister(at address: OllamaAddress) -> OllamaModelLister {
        OllamaModelLister(address: address, transport: transport)
    }

    /// `nil` once Ollama is set to another server than the one `plan` was made for.
    private func server(of plan: AIToolsChangePlan) async -> URL? {
        guard case .thisMac(let server) = await settings().address,
              plan.evidence.contains(OllamaChangeEvidence.server(server)) else { return nil }
        return server
    }

    private func verdict(
        on model: OllamaModel, layers: [OllamaTransferCost.Layer], given now: OllamaChangeConditions
    ) -> OllamaTransferCost.Verdict {
        OllamaTransferCost(modelBytes: model.sizeInBytes, layers: layers, configuration: now.configuration).verdict(
            availableBytes: now.availableBytes, network: now.network, power: now.power, consentsToUnknownTransfer: false
        )
    }

    /// `nil` without a whole digest, which alone can prove a change.
    private static func state(of model: OllamaModel) -> AIToolsChangeState? {
        guard let digest = model.digest?.replacing("sha256:", with: "", maxReplacements: 1), digest.count == 64 else { return nil }
        let state = AIToolsChangeState(revision: digest)
        return state.revision == nil ? nil : state
    }
}

/// The texts a plan carries as evidence: a mark of the server, the digests of the other tags, which must stay, and the
/// layers of the manifest, which the progress is measured against.
private enum OllamaChangeEvidence {
    private static let serverMark = "server "
    /// Made anew at every launch: the few addresses of this Mac could be guessed from a plain digest.
    private static let serverKey = SymmetricKey(size: .bits256)
    private static let tagMark = "tag "
    private static let layerMark = "layer "

    static func server(_ address: URL) -> String {
        let code = HMAC<SHA256>.authenticationCode(for: Data(address.absoluteString.utf8), using: serverKey)
        return serverMark + Data(code).base64EncodedString()
    }

    /// Sorted, because the server lists the models by their last change.
    static func tags(_ models: [OllamaModel], besides name: String) -> [String] {
        models.filter { $0.name != name }.map { "\(tagMark)\($0.digest ?? "-") \($0.name)" }.sorted()
    }

    static func tags(in evidence: [String]) -> [String] {
        evidence.filter { $0.hasPrefix(tagMark) }
    }

    static func layers(_ layers: [OllamaTransferCost.Layer]) -> [String] {
        layers.map { "\(layerMark)\($0.bytes.map(String.init) ?? "-") \($0.digest)" }
    }

    static func layers(in evidence: [String]) -> [OllamaTransferCost.Layer] {
        evidence.filter { $0.hasPrefix(layerMark) }.compactMap { text in
            let parts = text.split(separator: " ", maxSplits: 2)
            return parts.count == 3 ? .init(digest: String(parts[2]), bytes: Int64(parts[1])) : nil
        }
    }
}
