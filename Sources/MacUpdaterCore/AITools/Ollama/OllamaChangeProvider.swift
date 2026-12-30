import Foundation

/// Downloads one model of the local Ollama server again. The server replaces the old one, so there is
/// no way back. Wega starts no server, and loads and deletes no model.
public struct OllamaChangeProvider: AIToolsChangeProviding {
    private let lister: OllamaModelLister
    private let registry: OllamaRegistry
    private let pull: OllamaPull
    private let conditions: @Sendable () async -> OllamaChangeConditions

    public init(
        lister: OllamaModelLister = OllamaModelLister(), registry: OllamaRegistry = OllamaRegistry(),
        pull: OllamaPull = OllamaPull(),
        conditions: @escaping @Sendable () async -> OllamaChangeConditions = { await .live() }
    ) {
        self.lister = lister
        self.registry = registry
        self.pull = pull
        self.conditions = conditions
    }

    public func finding(for target: AIToolsChangeTarget) async throws -> AIToolsChangeFinding {
        guard case .update(.model(let name)) = target else { return .blocked(.notSupported) }
        let models: [OllamaModel]
        let model: OllamaModel
        switch try await lister.list() {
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
        guard let installed = Self.state(of: model) else { return .blocked(.unreadable) }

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
        switch await verdict(on: model, layers: layers) {
        case .postponed(let reasons): return .blocked(.postponed(reasons))
        case .needsUnknownTransferConsent: consents = [.unknownTransferSize]
        case .allowed: consents = []
        }
        return .ready(AIToolsChangePlan(
            target: target, item: .model(name: name), method: .ollama, installed: installed, candidate: candidate,
            consents: consents,
            evidence: OllamaChangeEvidence.tags(models, besides: name) + OllamaChangeEvidence.layers(layers)
        ))
    }

    public func perform(
        _ plan: AIToolsChangePlan, operation: UUID, progress: @escaping @Sendable (AIToolsTransferProgress) -> Void
    ) async -> AIToolsChangeCommandEnd {
        guard plan.method == .ollama, case .update(.model(let name)) = plan.target else { return .couldNotStart }
        return await pull.run(
            model: name, expected: OllamaChangeEvidence.layers(in: plan.evidence), progress: progress
        )
    }

    public func state(after plan: AIToolsChangePlan) async throws -> AIToolsChangeState? {
        guard case .model(let name) = plan.item, case .listed(let models, _) = try await lister.list() else { return nil }
        let others = Set(OllamaChangeEvidence.tags(models, besides: name))
        guard OllamaChangeEvidence.tags(in: plan.evidence).allSatisfy(others.contains) else { return nil }
        return models.first { $0.name == name }.flatMap(Self.state)
    }

    public func state(of item: AIToolsItem) async throws -> AIToolsChangeState? {
        guard case .model(let name) = item, case .listed(let models, _) = try await lister.list() else { return nil }
        return models.first { $0.name == name }.flatMap(Self.state)
    }

    private func verdict(on model: OllamaModel, layers: [OllamaTransferCost.Layer]) async -> OllamaTransferCost.Verdict {
        let now = await conditions()
        return OllamaTransferCost(modelBytes: model.sizeInBytes, layers: layers, configuration: now.configuration).verdict(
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

/// The texts a plan carries as evidence: the digests of the other tags, which must stay, and the
/// layers of the manifest, which the progress is measured against.
private enum OllamaChangeEvidence {
    private static let tagMark = "tag "
    private static let layerMark = "layer "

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
