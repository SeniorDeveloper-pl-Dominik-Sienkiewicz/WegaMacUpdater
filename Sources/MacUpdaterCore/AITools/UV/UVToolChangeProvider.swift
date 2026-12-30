import Foundation

/// Updates one program that `uv tool` installed by its bare name from PyPI. An upgrade cannot be taken
/// back, and whether the program is running cannot be told.
public struct UVToolChangeProvider: AIToolsChangeProviding {
    public struct Dependencies: Sendable {
        let runner: any ProcessRunning
        let home: URL
        let system: URL
        let environment: [String: String]
        let uvCandidates: [URL]
        let transport: any HTTPTransport
        let architecture: @Sendable (URL) -> MacVendorArchitecture?
        let macOS: Int

        /// `environment` is Wega's own and only tells where uv's settings may lie; no command gets it.
        /// Without `uvCandidates` and `transport` the known places of uv and PyPI itself are used.
        public init(
            runner: any ProcessRunning, home: URL, environment: [String: String],
            system: URL = SystemPaths.fileSystemRoot, uvCandidates: [URL]? = nil, transport: (any HTTPTransport)? = nil,
            architecture: @escaping @Sendable (URL) -> MacVendorArchitecture? = { MacVendorArchitecture.installed(at: $0) },
            macOS: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        ) {
            self.runner = runner
            self.home = home
            self.system = system
            self.environment = environment
            self.uvCandidates = uvCandidates ?? UVToolChangeProvider.uvCandidates(home: home)
            self.transport = transport ?? UVToolRegistryTransport()
            self.architecture = architecture
            self.macOS = macOS
        }
    }

    /// The releases of uv whose `tool upgrade` was tried in an isolated home: what it changes, what it
    /// saves in the receipt and what an interruption leaves. Add one only after the same trial with it.
    private static let checkedReleases: Set<String> = ["0.14.0"]
    private static let versionTimeLimit: TimeInterval = 20
    /// uv ends a stalled download by itself after about two minutes, and stopping it while it replaces
    /// files breaks the tool, so this limit only keeps a hung command from staying for ever.
    private static let upgradeTimeLimit: TimeInterval = 30 * 60

    private let dependencies: Dependencies
    private let reader: UVToolReader
    private let registry: UVToolRegistry

    public init(_ dependencies: Dependencies) {
        self.dependencies = dependencies
        reader = UVToolReader(
            home: dependencies.home, system: dependencies.system, environment: dependencies.environment,
            architecture: dependencies.architecture, macOS: dependencies.macOS
        )
        registry = UVToolRegistry(transport: dependencies.transport)
    }

    /// uv's own installer and cargo put it below `home`; Homebrew beside `brew`.
    public static func uvCandidates(home: URL) -> [URL] {
        [".local/bin/uv", ".cargo/bin/uv"].map { home.appending(path: $0, directoryHint: .notDirectory) }
            + SystemPaths.brewCandidates.map { $0.deletingLastPathComponent().appending(path: "uv", directoryHint: .notDirectory) }
    }

    // MARK: - Before the change

    public func finding(for target: AIToolsChangeTarget) async throws -> AIToolsChangeFinding {
        guard case .update(let item) = target, let name = Self.name(of: item) else { return .blocked(.notSupported) }
        do {
            let install = try reader.install(of: name)
            let evidence = Evidence(install, try reader.surroundings(of: name, install))
            guard !reader.hasConfiguration else { return .blocked(.notSupported) }
            guard let uv = locateUV() else { return .blocked(.toolMissing) }
            guard try await isChecked(uv) else { return .blocked(.toolVersionUnchecked) }

            guard let newest = try await registry.newest(of: name) else { return .blocked(.notSupported) }
            guard install.version < newest.version else { return .nothingToUpdate }
            let installed = AIToolsChangeState(version: install.version.text)
            let candidate = AIToolsChangeState(version: newest.version.text)
            guard newest.hasWheel(for: install.interpreter), installed.version != nil, candidate.version != nil else {
                return .blocked(.notSupported)
            }
            return .ready(AIToolsChangePlan(
                target: target, item: item, method: .uv, installed: installed, candidate: candidate,
                consents: [.uncheckedContent], evidence: evidence.lines
            ))
        } catch let block as AIToolsChangeBlock {
            return .blocked(block)
        }
    }

    private func locateUV() -> URL? {
        dependencies.uvCandidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private func isChecked(_ uv: URL) async throws -> Bool {
        let request = request(uv, ["--version"], [:], timeLimit: Self.versionTimeLimit)
        let result: ProcessResult
        do {
            result = try await run(request)
        } catch {
            if Self.isCancellation(error) { throw CancellationError() }
            Self.logFailure("version could not be read", error)
            return false
        }
        guard result.exitCode == 0,
              let release = result.stdout.prefixMatch(of: /uv ([0-9]+\.[0-9]+\.[0-9]+)(?=\s|$)/)?.output.1 else { return false }
        return Self.checkedReleases.contains(String(release))
    }

    // MARK: - The change

    public func perform(
        _ plan: AIToolsChangePlan, operation: UUID, progress: @escaping @Sendable (AIToolsTransferProgress) -> Void
    ) async -> AIToolsChangeCommandEnd {
        guard case .update(plan.item) = plan.target, let name = Self.name(of: plan.item), let uv = locateUV(),
              let install = try? reader.install(of: name), let surroundings = try? reader.surroundings(of: name, install),
              Evidence(install, surroundings).lines == plan.evidence
        else { return .couldNotStart }
        guard !Task.isCancelled else { return .stopped }

        let places = [
            "UV_TOOL_DIR": reader.tools.path, "UV_TOOL_BIN_DIR": install.receipt.bin,
            "UV_PYTHON_DOWNLOADS": "never", "UV_NO_MODIFY_PATH": "1",
        ]
        do {
            let result = try await run(request(uv, ["tool", "upgrade", name.text], places, timeLimit: Self.upgradeTimeLimit))
            if Task.isCancelled { return .stopped }
            return result.exitCode == 0 ? .done : .failed
        } catch {
            if Self.isCancellation(error) { return .stopped }
            if error is ProcessRunnerError { return .tooLong }
            Self.logFailure("command could not be started", error, operation: operation)
            return .couldNotStart
        }
    }

    /// Any other variable or option that uv knows could be written into the tool's receipt for good.
    private func request(_ uv: URL, _ arguments: [String], _ places: [String: String], timeLimit: TimeInterval) -> ProcessRequest {
        let base = ["HOME": dependencies.home.path, "PATH": "/usr/bin:/bin", "UV_NO_CONFIG": "1"]
        var request = ProcessRequest(
            executableURL: uv, arguments: arguments, environment: base.merging(places) { $1 },
            inheritParentEnvironment: false, timeout: timeLimit, idleTimeout: timeLimit
        )
        request.standardInput = .nullDevice
        request.outputLogging = .suppressed
        request.outputDrainLimit = 2
        return request
    }

    /// A diagnostics trace would record the arguments and the paths.
    private func run(_ request: ProcessRequest) async throws -> ProcessResult {
        try await UpdateDiagnostics.$current.withValue(nil) { try await dependencies.runner.run(request) }
    }

    // MARK: - After the change

    public func state(after plan: AIToolsChangePlan) async throws -> AIToolsChangeState? {
        guard let name = Self.name(of: plan.item), let install = try? reader.install(of: name),
              let surroundings = try? reader.surroundings(of: name, install) else { return nil }
        let before = Evidence(lines: plan.evidence)
        guard surroundings.otherTools == before.otherTools,
              before.otherCommands.isDisjoint(with: install.receipt.commands),
              before.packageNames.isDisjoint(with: install.absentConditionalNeeds) else { return nil }
        let state = AIToolsChangeState(version: install.version.text)
        // The tool's own version alone would report changed packages as no change.
        guard state != plan.installed || install.packages == before.packages else { return nil }
        return state
    }

    public func state(of item: AIToolsItem) async throws -> AIToolsChangeState? {
        guard let name = Self.name(of: item), let install = try? reader.install(of: name) else { return nil }
        return AIToolsChangeState(version: install.version.text)
    }

    // MARK: - Private

    /// The reading a plan was made from, as the lines the plan keeps.
    private struct Evidence {
        private static let tool = "tool\t"
        private static let command = "command\t"
        private static let package = "package\t"

        let lines: [String]

        init(lines: [String]) {
            self.lines = lines
        }

        init(_ install: UVToolInstall, _ surroundings: UVToolSurroundings) {
            lines = ["receipt\t" + install.receiptHash] + install.packages.map { Self.package + $0 }
                + surroundings.otherTools.map { Self.tool + $0 } + surroundings.otherCommands.sorted().map { Self.command + $0 }
        }

        var otherTools: [String] { values(Self.tool) }
        var packages: [String] { values(Self.package) }
        var packageNames: Set<String> { Set(packages.map { String($0.prefix { $0 != "\t" }) }) }
        var otherCommands: Set<String> { Set(values(Self.command)) }

        private func values(_ kind: String) -> [String] {
            lines.filter { $0.hasPrefix(kind) }.map { String($0.dropFirst(kind.count)) }
        }
    }

    private static func name(of item: AIToolsItem) -> UVToolName? {
        guard case .uvTool(let name) = item else { return nil }
        return UVToolName(name)
    }

    private static func isCancellation(_ error: any Error) -> Bool {
        Task.isCancelled || error is CancellationError || error as? ProcessRunnerError == .cancelled
    }

    /// The kind of error is its domain and code; its text can hold a path.
    private static func logFailure(_ what: String, _ error: any Error, operation: UUID? = nil) {
        let nsError = error as NSError
        WegaLog.log(.warning, .process, "uv tool update: \(what): \(nsError.domain), code \(nsError.code)", operationID: operation)
    }
}
