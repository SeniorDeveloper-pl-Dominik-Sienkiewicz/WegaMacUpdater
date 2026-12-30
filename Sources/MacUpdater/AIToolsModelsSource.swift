import Foundation
import MacUpdaterCore

/// The local Ollama server and its models. It only reads: nothing is downloaded or started.
struct AIToolsModelsSource: AIToolsSourceProviding {
    let source = AIToolsSource.models
    private let settings: @Sendable () async -> OllamaSettings
    private let transport: any HTTPTransport
    private let packages: @Sendable () -> [OllamaPackage]
    private let probe: @Sendable (URL) -> Int64?

    init(
        settings: @escaping @Sendable () async -> OllamaSettings = { await .live() },
        transport: any HTTPTransport = OllamaModelTransport(),
        packages: @escaping @Sendable () -> [OllamaPackage] = {
            OllamaPackage.installed(brewPrefix: BinaryLocator().locateBrewPrefix())
        },
        probe: @escaping @Sendable (URL) -> Int64? = { DiskResourceProbe.availableBytes(at: $0) }
    ) {
        self.settings = settings
        self.transport = transport
        self.packages = packages
        self.probe = probe
    }

    func read() async -> AIToolsSourceReading {
        let settings = await settings()
        let lister = OllamaModelLister(address: settings.address, transport: transport)
        let listing = try? await lister.list()
        var space = OllamaModelsSpace.folderUnknown
        var program = AIToolsOllamaProgram(packages: packages())
        if case .listed(let models, _) = listing {
            space = .measured(for: models, among: settings.modelsFolders, probe: probe)
            program.answer = .answers(version: try? await lister.version())
        }
        let (foundSpace, foundProgram) = (space, program)
        return AIToolsSourceReading {
            AIToolsModelsText.page(listing, space: foundSpace, program: foundProgram)
        }
    }
}

/// Ollama itself: the server that answered and the copies Homebrew installed. Which of the copies
/// the server runs from is not known.
struct AIToolsOllamaProgram: Equatable, Sendable {
    enum Answer: Equatable, Sendable {
        case silent
        case answers(version: String?)
    }

    var answer = Answer.silent
    var packages: [OllamaPackage] = []
}
