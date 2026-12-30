import Foundation
import Synchronization
import WegaTestSupport
@testable import MacUpdaterCore

/// A temporary home with `docs-tool` 1.0.0 as uv 0.14.0 leaves it, one other tool and one other command.
struct UVToolMac {
    static let tool = "home/.local/share/uv/tools/docs-tool"
    static let bin = "home/.local/bin"
    static let packages = "\(tool)/lib/python3.12/site-packages"
    static let receipt = "\(tool)/uv-receipt.toml"
    static let item = AIToolsItem.uvTool(name: "docs-tool")

    let files: ClaudeProfileFixture

    init() throws {
        files = try ClaudeProfileFixture("uv-tool")
        try executable("python/bin/python3.12")
        try executable("uv")
        try files.write("", to: "system/.keep")
        try install("docs-tool", version: "1.0.0", command: "docs-server")
        try addPackage("helper-lib", version: "0.3", to: "docs-tool")
        try install("other-tool", version: "2.0", command: "other")
        try files.write("#!/bin/sh\n", to: "\(Self.bin)/own-script")
    }

    func remove() { files.tearDown() }

    func url(_ path: String) -> URL { files.home.appending(path: path, directoryHint: .notDirectory) }

    func executable(_ path: String) throws {
        try files.write("#!/bin/sh\n", to: path)
        try files.setPermissions(0o755, at: path)
    }

    func install(_ name: String, version: String, command: String) throws {
        let folder = "home/.local/share/uv/tools/\(name)"
        try files.write("implementation = CPython\nuv = 0.14.0\nversion_info = 3.12.4\n", to: "\(folder)/pyvenv.cfg")
        try files.link("\(folder)/bin/python", to: url("python/bin/python3.12"))
        try executable("\(folder)/bin/\(command)")
        try files.link("\(Self.bin)/\(command)", to: url("\(folder)/bin/\(command)"))
        try files.write(receipt(name, commands: [command]), to: "\(folder)/uv-receipt.toml")
        try addPackage(name, version: version, to: name, needs: name == "docs-tool" ? ["helper-lib>=0.1"] : [], command: command)
    }

    func receipt(_ name: String = "docs-tool", requirements: String? = nil, commands: [String] = ["docs-server"], rest: String = "") -> String {
        let entries = commands.map { "    { name = \"\($0)\", install-path = \"\(url("\(Self.bin)/\($0)").path)\", from = \"\(name)\" },\n" }
        return """
        [tool]
        requirements = \(requirements ?? "[{ name = \"\(name)\" }]")
        entrypoints = [
        \(entries.joined())]
        \(rest)
        """
    }

    func addPackage(_ name: String, version: String, to tool: String, needs: [String] = [], command: String? = nil) throws {
        let place = "home/.local/share/uv/tools/\(tool)/lib/python3.12/site-packages"
        let module = name.replacingOccurrences(of: "-", with: "_")
        let record = "\(module)-\(version).dist-info"
        try files.write("", to: "\(place)/\(module)/__init__.py")
        let headers = ["Metadata-Version: 2.1", "Name: \(name)", "Version: \(version)"] + needs.map { "Requires-Dist: \($0)" }
        try files.write(headers.joined(separator: "\n") + "\n\nVersion: 9\n", to: "\(place)/\(record)/METADATA")
        let rows = ["\(module)/__init__.py,sha256=x,0", "\(module)/__pycache__/gone.pyc,,", "\(record)/METADATA,sha256=x,1", "\(record)/RECORD,,"]
            + (command.map { ["../../../bin/\($0),sha256=x,1"] } ?? [])
        try files.write(rows.joined(separator: "\n") + "\n", to: "\(place)/\(record)/RECORD")
    }

    /// What a completed upgrade leaves.
    func upgrade(to version: String = "1.1.0", needs: [String] = ["helper-lib"]) throws {
        try files.remove("\(Self.packages)/docs_tool-1.0.0.dist-info")
        try addPackage("docs-tool", version: version, to: "docs-tool", needs: needs, command: "docs-server")
    }

    func provider(
        _ runner: UVToolRunner = UVToolRunner(), _ registry: UVToolIndex = UVToolIndex(), environment: [String: String] = [:],
        hasUV: Bool = true
    ) -> UVToolChangeProvider {
        UVToolChangeProvider(.init(
            runner: runner, home: url("home"), environment: environment, system: url("system"),
            uvCandidates: [url(hasUV ? "uv" : "no-uv")], transport: registry, architecture: { _ in .arm64 }, macOS: 26
        ))
    }
}

/// Answers `uv --version`; every other command runs `onUpgrade` and ends as it says.
final class UVToolRunner: ProcessRunning {
    private let version: String
    private let onUpgrade: @Sendable () throws -> ProcessResult
    private let recorded = Mutex<[ProcessRequest]>([])

    init(
        version: String = "uv 0.14.0 (Homebrew 2026-12-01)\n",
        onUpgrade: @escaping @Sendable () throws -> ProcessResult = { ProcessResult(exitCode: 0, stdout: "", stderr: "") }
    ) {
        self.version = version
        self.onUpgrade = onUpgrade
    }

    var requests: [ProcessRequest] { recorded.withLock { $0 } }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        recorded.withLock { $0.append(request) }
        if request.arguments == ["--version"] { return ProcessResult(exitCode: 0, stdout: version, stderr: "") }
        return try onUpgrade()
    }

    func events(for request: ProcessRequest) -> AsyncThrowingStream<ProcessOutputEvent, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

/// Stands for PyPI.
final class UVToolIndex: HTTPTransport {
    struct File {
        var name = "docs_tool-1.1.0-py3-none-any.whl"
        var python: String? = ">=3.9"
        var yanked = false
    }

    private let answer: @Sendable () throws -> (body: String, status: Int)
    private let recorded = Mutex<[URLRequest]>([])

    init(answer: @escaping @Sendable () throws -> (body: String, status: Int)) {
        self.answer = answer
    }

    convenience init(name: String = "Docs_Tool", _ releases: [String: [File]] = ["1.0.0": [File()], "1.1.0": [File()]]) {
        let listed = releases.map { version, files in
            let rows = files.map { file in
                "{\"filename\":\"\(file.name)\",\"requires_python\":\(file.python.map { "\"\($0)\"" } ?? "null"),\"yanked\":\(file.yanked)}"
            }
            return "\"\(version)\":[\(rows.joined(separator: ","))]"
        }
        let body = "{\"info\":{\"name\":\"\(name)\"},\"releases\":{\(listed.joined(separator: ","))}}"
        self.init { (body, 200) }
    }

    var requests: [URLRequest] { recorded.withLock { $0 } }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        recorded.withLock { $0.append(request) }
        let (body, status) = try answer()
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
        else { throw URLError(.badURL) }
        return (Data(body.utf8), response)
    }
}
