import Foundation
import Synchronization

/// Keeps diagnostic output separate from the runner's result buffers and live stream.
/// Only complete lines reach redaction, so a credential split by a pipe read cannot leak.
final class DiagnosticOutputCapture: Sendable {
    struct Summary: Sendable {
        let receivedBytes: Int
        let capturedBytes: Int
        let omittedBytes: Int
        let outputBytes: Int
        let truncation: String?
    }

    private static let unterminatedCredential = try? NSRegularExpression(
        pattern: #"(?i)\b(?:token|secret|passphrase|password|passwd|api[_-]?key|access[_-]?key|client[_-]?secret)[^\S\n]*[:=][^\S\n]*(?:"[^"\n]*|'[^'\n]*)(?:\n|$)"#
    )
    private static let partialCredential = try? NSRegularExpression(
        pattern: #"(?i:\bbearer[^\S\n]+\S*)|\b(?:gh[pousr]_|github_pat_|xox[baprsen]-|sk-|AKIA|eyJ)[A-Za-z0-9._~+/=-]*"#
    )

    private struct State: Sendable {
        let maxOutputBytes: Int
        let maxPendingBytes: Int
        var pending = Data()
        var insidePEM = false
        var receivedBytes = 0
        var capturedBytes = 0
        var outputBytes = 0
        var truncation: String?
        var finished = false

        mutating func consumePending(final: Bool, into output: inout String) {
            let line = String(decoding: pending, as: UTF8.self)
            let redacted = redact(line, final: final)
            let size = redacted.utf8.count
            guard size <= maxOutputBytes - outputBytes else {
                truncate(reason: "output_limit")
                return
            }
            capturedBytes += pending.count
            outputBytes += size
            pending.removeAll(keepingCapacity: true)
            output += redacted
        }

        private mutating func redact(_ line: String, final: Bool) -> String {
            let marker = line.hasSuffix("\n") ? "[secret]\n" : "[secret]"
            if insidePEM {
                if line.contains("-----END ") { insidePEM = false }
                return ""
            }
            if line.contains("-----BEGIN ") {
                insidePEM = !line.contains("-----END ")
                return marker
            }
            let range = NSRange(line.startIndex..., in: line)
            if DiagnosticOutputCapture.unterminatedCredential?.firstMatch(in: line, range: range) != nil { return marker }
            if final, DiagnosticOutputCapture.partialCredential?.firstMatch(in: line, range: range) != nil { return marker }
            return LogRedaction.redact(line)
        }

        mutating func truncate(reason: String) {
            truncation = reason
            pending.removeAll(keepingCapacity: false)
        }
    }

    private let state: Mutex<State>
    private let emit: @Sendable (String) -> Void

    init(maxOutputBytes: Int = 2 * 1024 * 1024, maxPendingBytes: Int = 64 * 1024,
         emit: @escaping @Sendable (String) -> Void) {
        self.state = Mutex(State(
            maxOutputBytes: max(0, maxOutputBytes),
            maxPendingBytes: max(0, maxPendingBytes)
        ))
        self.emit = emit
    }

    func append(_ data: Data) {
        let output = state.withLock { state -> String in
            guard !state.finished else { return "" }
            state.receivedBytes += data.count
            guard state.truncation == nil else { return "" }
            var output = ""
            for byte in data {
                guard state.pending.count < state.maxPendingBytes else {
                    // Stop the whole stream: a discarded long line could hide a PEM start.
                    state.truncate(reason: "pending_limit")
                    break
                }
                state.pending.append(byte)
                if byte == 10 {
                    state.consumePending(final: false, into: &output)
                    if state.truncation != nil { break }
                }
            }
            return output
        }
        if !output.isEmpty { emit(output) }
    }

    func finish() -> Summary {
        let (output, summary) = state.withLock { state -> (String, Summary) in
            var output = ""
            if !state.finished {
                state.finished = true
                if state.truncation == nil, !state.pending.isEmpty { state.consumePending(final: true, into: &output) }
            }
            let summary = Summary(
                receivedBytes: state.receivedBytes,
                capturedBytes: state.capturedBytes,
                omittedBytes: state.receivedBytes - state.capturedBytes,
                outputBytes: state.outputBytes,
                truncation: state.truncation
            )
            return (output, summary)
        }
        if !output.isEmpty { emit(output) }
        return summary
    }
}
