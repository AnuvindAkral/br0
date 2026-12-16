import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum AssistantProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case apple, ollama, gemini, openRouter, compatible

    var id: String { rawValue }
    var label: String {
        switch self {
        case .apple: "Apple Intelligence"
        case .ollama: "Ollama"
        case .gemini: "Gemini API"
        case .openRouter: "OpenRouter"
        case .compatible: "OpenAI-compatible"
        }
    }
    var defaultBaseURL: String {
        switch self {
        case .apple: ""
        case .ollama: "http://127.0.0.1:11434"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
        case .openRouter: "https://openrouter.ai/api/v1"
        case .compatible: "http://127.0.0.1:1234/v1"
        }
    }
    var defaultModel: String {
        switch self {
        case .apple: "On-device"
        case .ollama: "llama3.2"
        case .gemini, .openRouter, .compatible: ""
        }
    }

    var fixedBaseURL: String? {
        switch self {
        case .gemini, .openRouter: defaultBaseURL
        case .apple, .ollama, .compatible: nil
        }
    }

    var supportsLocalProcessing: Bool { self == .apple || self == .ollama || self == .compatible }
}

struct AssistantConfiguration: Codable, Sendable {
    var provider: AssistantProvider
    var baseURL: String
    var model: String

    init(provider: AssistantProvider = .apple, baseURL: String? = nil, model: String? = nil) {
        self.provider = provider
        self.baseURL = baseURL ?? provider.defaultBaseURL
        self.model = model ?? provider.defaultModel
    }

    func endpointURL() throws -> URL {
        let value = (provider.fixedBaseURL ?? baseURL).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: value),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let hostname = parts.host, !hostname.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.port.map({ (1...65535).contains($0) }) ?? true,
              let url = parts.url else { throw AssistantClientError.invalidEndpoint }
        let host = hostname.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard scheme == "https" || ["localhost", "127.0.0.1", "::1"].contains(host) else {
            throw AssistantClientError.insecureEndpoint
        }
        return url
    }

    var usesLocalEndpoint: Bool {
        (try? validateLocalProcessing()) != nil
    }

    /// br0 can address only an on-device model or a literal loopback server on this Mac.
    /// This does not attest how a separately installed server handles a request after receiving it.
    func validateLocalProcessing() throws {
        guard provider.supportsLocalProcessing else { throw AssistantClientError.localOnly }
        if provider == .apple { return }
        let selectedModel = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !selectedModel.hasSuffix(":cloud"), !selectedModel.hasSuffix("-cloud") else {
            throw AssistantClientError.localOnly
        }
        guard let parts = URLComponents(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = parts.host?.lowercased(),
              ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host),
              parts.percentEncodedHost?.contains("%") != true else { throw AssistantClientError.localOnly }
        _ = try endpointURL()
    }
}

struct AssistantMessage: Identifiable, Codable, Sendable {
    let id: UUID
    var role: String
    var content: String
    let createdAt: Date

    init(id: UUID = UUID(), role: String, content: String, createdAt: Date = Date()) {
        self.id = id
        self.role = role
        self.content = content
        self.createdAt = createdAt
    }
}

enum AssistantClientError: LocalizedError, Equatable, Sendable {
    case invalidEndpoint, insecureEndpoint, localOnly, missingModel, noMessages, invalidRole, invalidAPIKey, missingOpenRouterKey
    case unavailableOnDeviceModel, requestFailed(Int), httpStatus(Int), invalidResponse, emptyReply

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint: "Enter an HTTP or HTTPS provider base URL without credentials, query, or fragment."
        case .insecureEndpoint: "Remote providers require HTTPS. HTTP is allowed only for localhost, 127.0.0.1, or ::1."
        case .localOnly: "Choose Apple Intelligence or a local model at localhost, 127.0.0.1 or ::1. For one external request, use Ask another AI in Talk."
        case .missingModel: "Choose a model available from this provider."
        case .noMessages: "Write a message before asking br0."
        case .invalidRole: "The conversation contains an unsupported message role."
        case .invalidAPIKey: "The provider key contains an invalid line break."
        case .missingOpenRouterKey: "Save an OpenRouter API key in Settings."
        case .unavailableOnDeviceModel: "Apple's on-device model is unavailable. Choose another provider explicitly in Settings."
        case .requestFailed(let code): "Couldn’t reach the selected provider (network code \(code))."
        case .httpStatus(let status): "The selected provider returned HTTP \(status). Check its address, model, and key."
        case .invalidResponse: "The provider returned an unsupported response."
        case .emptyReply: "The provider returned an empty reply."
        }
    }
}

struct AssistantClient: Sendable {
    let session: URLSession

    init(session: URLSession? = nil) {
        if let session { self.session = session }
        else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.connectionProxyDictionary = [:]
            configuration.urlCache = nil
            configuration.httpCookieStorage = nil
            configuration.urlCredentialStorage = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: configuration)
        }
    }

    func reply(messages: [AssistantMessage], configuration: AssistantConfiguration, apiKey: String) async throws -> String {
        try Task.checkCancellation()
        try configuration.validateLocalProcessing()
        guard !messages.isEmpty, messages.contains(where: { !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw AssistantClientError.noMessages
        }
        guard messages.allSatisfy({ ["system", "user", "assistant"].contains($0.role) }) else {
            throw AssistantClientError.invalidRole
        }
        let turns = messages.map { WireMessage(role: $0.role, content: $0.content) }
        if configuration.provider == .apple { return try await appleReply(messages) }
        let model = configuration.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { throw AssistantClientError.missingModel }
        let base = try configuration.endpointURL()
        let route = configuration.provider == .ollama ? "api/chat" : "chat/completions"
        var request = URLRequest(url: base.appendingPathComponent(route), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.contains("\r"), !key.contains("\n") else { throw AssistantClientError.invalidAPIKey }
        if configuration.provider == .openRouter && key.isEmpty { throw AssistantClientError.missingOpenRouterKey }
        if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONEncoder().encode(ChatRequest(
            model: model, messages: [WireMessage(role: "system", content: AssistantPrompt.instructions)] + turns, stream: false
        ))
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: RejectAssistantRedirects())
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            if error.code == .cancelled || Task.isCancelled { throw CancellationError() }
            throw AssistantClientError.requestFailed(error.errorCode)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw AssistantClientError.requestFailed(-1)
        }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw AssistantClientError.invalidResponse }
        guard (200...299).contains(http.statusCode) else { throw AssistantClientError.httpStatus(http.statusCode) }
        guard data.count <= 2 * 1024 * 1024 else { throw AssistantClientError.invalidResponse }
        let text: String
        do {
            if configuration.provider == .ollama {
                text = try JSONDecoder().decode(OllamaResponse.self, from: data).message.content
            } else {
                guard let first = try JSONDecoder().decode(CompatibleResponse.self, from: data).choices.first else {
                    throw AssistantClientError.invalidResponse
                }
                text = first.message.content
            }
        } catch { throw AssistantClientError.invalidResponse }
        let answer = OutputStyle.generated(text, preserving: messages.map(\.content).joined(separator: "\n"))
        guard !answer.isEmpty else { throw AssistantClientError.emptyReply }
        return answer
    }

    private func appleReply(_ messages: [AssistantMessage]) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let model = SystemLanguageModel.default
            guard model.isAvailable else { throw AssistantClientError.unavailableOnDeviceModel }
            let languageSession = LanguageModelSession(
                model: model,
                instructions: AssistantPrompt.instructions + "\nWrite the reply itself in natural language. Use Markdown if helpful."
            )
            do {
                let result = try await languageSession.respond(to: AssistantPrompt.appleRequest(messages))
                try Task.checkCancellation()
                let answer = OutputStyle.generated(result.content, preserving: messages.map(\.content).joined(separator: "\n"))
                guard !answer.isEmpty else { throw AssistantClientError.emptyReply }
                return answer
            } catch is CancellationError { throw CancellationError() }
            catch let error as AssistantClientError { throw error }
            catch {
                if Task.isCancelled { throw CancellationError() }
                throw AssistantClientError.invalidResponse
            }
        }
        #endif
        throw AssistantClientError.unavailableOnDeviceModel
    }

    private struct WireMessage: Codable { let role: String; let content: String }
    private struct ChatRequest: Encodable { let model: String; let messages: [WireMessage]; let stream: Bool }
    private struct OllamaResponse: Decodable { let message: WireMessage }
    private struct CompatibleResponse: Decodable {
        struct Choice: Decodable { let message: WireMessage }
        let choices: [Choice]
    }
}

final class RejectAssistantRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
