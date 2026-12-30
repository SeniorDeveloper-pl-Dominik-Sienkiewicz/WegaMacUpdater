/// What asking the local Ollama server for its models gave.
public enum OllamaModelListing: Equatable, Sendable {
    /// `unreadable` counts rows left out because they name no model.
    case listed([OllamaModel], unreadable: Int)
    /// Nothing accepts connections at the address. Wega does not start the server.
    case notRunning
    case failed(OllamaModelListFailure)
}

public enum OllamaModelListFailure: Equatable, Sendable {
    case addressNotLocal
    /// Where Ollama is set to answer could not be read.
    case addressUnknown
    case redirected
    case timedOut
    case answerTooLarge
    case unexpectedStatus(Int)
    case unreadableAnswer
    case connectionFailed
}
