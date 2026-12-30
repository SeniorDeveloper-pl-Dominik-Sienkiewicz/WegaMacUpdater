import Foundation
import MacUpdaterCore

/// The models of the local Ollama server. It only lists them: nothing is downloaded or started.
struct AIToolsModelsSource: AIToolsSourceProviding {
    let source = AIToolsSource.models
    private let lister: OllamaModelLister
    private let modelsFolder: URL?
    private let probe: @Sendable (URL) -> Int64?

    init(
        lister: OllamaModelLister = OllamaModelLister(),
        modelsFolder: URL? = OllamaTransferCost.modelsFolder(
            home: FileManager.default.homeDirectoryForCurrentUser,
            environment: ProcessInfo.processInfo.environment
        ),
        probe: @escaping @Sendable (URL) -> Int64? = { DiskResourceProbe.availableBytes(at: $0) }
    ) {
        self.lister = lister
        self.modelsFolder = modelsFolder
        self.probe = probe
    }

    func read() async -> AIToolsSourceReading {
        let listing = try? await lister.list()
        let freeBytes = OllamaTransferCost.availableBytes(modelsFolder: modelsFolder, probe: probe)
        return AIToolsSourceReading { AIToolsModelsText.page(listing, freeBytes: freeBytes) }
    }
}
