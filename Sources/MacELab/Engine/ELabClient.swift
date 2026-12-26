import Foundation

enum ELabClientError: LocalizedError {
    case invalidResponse
    case serverError(status: Int, message: String)
    case commandError(code: String?, message: String, help: DiagnosticHelp?)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "The ELab simulation engine returned an unexpected response."
        case .serverError(_, let message):
            return message
        case .commandError(_, let message, _):
            return message
        }
    }
}

actor ELabClient {
    let baseURL: URL
    private let session: URLSession
    private var isInvalidated = false
    private var cookieFileURL: URL?
    private var workspaceCookieValue: String?
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    init(baseURL: URL, dataDirectory: URL, persistCookie: Bool = true) {
        self.baseURL = baseURL
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        self.session = URLSession(configuration: config)
        self.cookieFileURL = persistCookie ? dataDirectory.appendingPathComponent("workspace-cookie.txt") : nil
        self.decoder = JSONDecoder()
        self.encoder = JSONEncoder()

        if let cookieFileURL,
           let saved = try? String(contentsOf: cookieFileURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !saved.isEmpty {
            self.workspaceCookieValue = saved
        }
    }

    func currentWorkspaceToken() -> String? {
        workspaceCookieValue
    }

    /// Promotes this client to persist its workspace token (e.g. when primary Tab 0 is closed).
    func enableCookiePersistence(dataDirectory: URL) {
        let url = dataDirectory.appendingPathComponent("workspace-cookie.txt")
        self.cookieFileURL = url
        if let token = workspaceCookieValue, !token.isEmpty {
            try? token.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func invalidate() {
        isInvalidated = true
        session.invalidateAndCancel()
    }

    // MARK: - Core HTTP plumbing

    private func makeRequest(path: String, query: [URLQueryItem] = [], method: String = "GET", contentType: String? = nil, body: Data? = nil) throws -> URLRequest {
        guard var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw ELabClientError.invalidResponse
        }
        if !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else {
            throw ELabClientError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let origin = baseURL.scheme.flatMap({ s in baseURL.host.map { h in baseURL.port.map { "\(s)://\(h):\($0)" } ?? "\(s)://\(h)" } }) {
            request.setValue(origin, forHTTPHeaderField: "Origin")
        }
        if let cookie = workspaceCookieValue {
            request.setValue("elab-workspace=\(cookie)", forHTTPHeaderField: "Cookie")
        }
        if let contentType {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        request.httpBody = body
        return request
    }

    private func captureCookie(from response: HTTPURLResponse) {
        var stringHeaders: [String: String] = [:]
        for (k, v) in response.allHeaderFields {
            if let key = k as? String, let val = v as? String {
                stringHeaders[key] = val
            }
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: stringHeaders, for: response.url ?? baseURL)
        if let wsCookie = cookies.first(where: { $0.name == "elab-workspace" }) {
            let token = wsCookie.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !token.isEmpty && token != workspaceCookieValue {
                workspaceCookieValue = token
                if let cookieFileURL {
                    try? token.write(to: cookieFileURL, atomically: true, encoding: .utf8)
                }
            }
        }
    }

    private func performRaw(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard !isInvalidated else { throw CancellationError() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ELabClientError.invalidResponse
        }
        captureCookie(from: http)
        if http.statusCode == 304 {
            return (data, http)
        }
        if !(200...299).contains(http.statusCode) {
            if let errObj = try? decoder.decode([String: String].self, from: data), let msg = errObj["error"] {
                throw ELabClientError.serverError(status: http.statusCode, message: msg)
            }
            if let cmdEnv = try? decoder.decode(CommandEnvelope.self, from: data), let err = cmdEnv.error {
                throw ELabClientError.commandError(code: err.code, message: err.message, help: cmdEnv.help)
            }
            let text = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw ELabClientError.serverError(status: http.statusCode, message: text)
        }
        return (data, http)
    }

    private func revGenQuery(revision: UInt64, generation: UInt64, extra: [URLQueryItem] = []) -> [URLQueryItem] {
        extra + [
            URLQueryItem(name: "revision", value: String(revision)),
            URLQueryItem(name: "generation", value: String(generation))
        ]
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, path: String, query: [URLQueryItem] = [], method: String = "GET", contentType: String? = nil, body: Data? = nil) async throws -> T {
        let req = try makeRequest(path: path, query: query, method: method, contentType: contentType, body: body)
        let (data, _) = try await performRaw(req)
        return try decoder.decode(T.self, from: data)
    }

    private func sendCommandEnvelope(path: String, query: [URLQueryItem], contentType: String, body: Data) async throws -> CommandEnvelope {
        let env = try await decodeJSON(CommandEnvelope.self, path: path, query: query, method: "POST", contentType: contentType, body: body)
        if let err = env.error {
            throw ELabClientError.commandError(code: err.code, message: err.message, help: env.help)
        }
        return env
    }

    // MARK: - Catalog & State

    func fetchCatalog() async throws -> CatalogResponse {
        try await decodeJSON(CatalogResponse.self, path: "api/catalog")
    }

    func fetchState(after revision: UInt64? = nil, sceneToken: String? = nil, instanceID: String? = nil, checkpoint: String? = nil, storageError: String? = nil, agentEnabled: Bool? = nil) async throws -> StateEnvelope? {
        var items: [URLQueryItem] = []
        if let revision { items.append(.init(name: "after", value: String(revision))) }
        if let sceneToken { items.append(.init(name: "scene_token", value: sceneToken)) }
        if let instanceID { items.append(.init(name: "instance", value: instanceID)) }
        if let checkpoint { items.append(.init(name: "checkpoint", value: checkpoint)) }
        if let storageError { items.append(.init(name: "storage_error", value: storageError)) }
        if let agentEnabled { items.append(.init(name: "agent_enabled", value: agentEnabled ? "true" : "false")) }

        var req = try makeRequest(path: "api/state", query: items)
        req.timeoutInterval = 5
        let (data, http) = try await performRaw(req)
        if http.statusCode == 304 { return nil }
        return try decoder.decode(StateEnvelope.self, from: data)
    }

    // MARK: - Commands

    func sendCommand(
        _ name: String,
        params: [String: JSONValue] = [:],
        isMutation: Bool = true,
        expectedRevision: UInt64?,
        expectedGeneration: UInt64?
    ) async throws -> CommandEnvelope {
        var payload: [String: JSONValue] = [
            "version": .int(1),
            "id": .string(UUID().uuidString),
            "command": .string(name),
            "params": .object(params)
        ]
        if isMutation {
            payload["key"] = .string(UUID().uuidString)
            if let rev = expectedRevision { payload["expected_command_revision"] = .number(Double(rev)) }
            if let gen = expectedGeneration { payload["expected_document_generation"] = .number(Double(gen)) }
        }
        return try await sendCommandEnvelope(
            path: "api/command",
            query: [.init(name: "presentation", value: "true")],
            contentType: "application/json",
            body: try encoder.encode(payload)
        )
    }

    // MARK: - Projects & Files

    func listProjects() async throws -> ProjectsResponse {
        try await decodeJSON(ProjectsResponse.self, path: "api/projects")
    }

    func projectAction(
        action: String,
        id: String? = nil,
        name: String? = nil,
        discard: Bool = false,
        checkpoint: Bool = false,
        sha256: String? = nil,
        revision: UInt64,
        generation: UInt64
    ) async throws -> StateEnvelope {
        var bodyObj: [String: JSONValue] = ["action": .string(action)]
        if let id, !id.isEmpty { bodyObj["id"] = .string(id) }
        if let name, !name.isEmpty { bodyObj["name"] = .string(name) }
        if discard { bodyObj["discard_changes"] = .bool(true) }
        if checkpoint { bodyObj["checkpoint"] = .bool(true) }
        if let sha256, !sha256.isEmpty { bodyObj["sha256"] = .string(sha256) }
        return try await decodeJSON(
            StateEnvelope.self, path: "api/projects",
            query: revGenQuery(revision: revision, generation: generation),
            method: "POST", contentType: "application/json", body: try encoder.encode(bodyObj)
        )
    }

    func uploadProject(data: Data, name: String, discard: Bool, revision: UInt64, generation: UInt64) async throws -> CommandEnvelope {
        try await sendCommandEnvelope(
            path: "api/upload",
            query: revGenQuery(revision: revision, generation: generation, extra: [
                .init(name: "name", value: name),
                .init(name: "discard", value: discard ? "true" : "false")
            ]),
            contentType: "application/octet-stream",
            body: data
        )
    }

    func downloadArtifact(kind: String, id: String? = nil, revision: UInt64, generation: UInt64) async throws -> Data {
        var extra = [URLQueryItem(name: "kind", value: kind)]
        if let id, !id.isEmpty { extra.append(.init(name: "id", value: id)) }
        let req = try makeRequest(path: "api/download", query: revGenQuery(revision: revision, generation: generation, extra: extra), method: "POST")
        return try await performRaw(req).0
    }

    func importResult(kind: String, data: Data, revision: UInt64, generation: UInt64) async throws -> CommandEnvelope {
        try await sendCommandEnvelope(
            path: "api/import-result",
            query: revGenQuery(revision: revision, generation: generation, extra: [.init(name: "kind", value: kind)]),
            contentType: "application/json",
            body: data
        )
    }

    // MARK: - Library Backup & Restore

    func downloadLibraryBackup(revision: UInt64, generation: UInt64) async throws -> Data {
        let req = try makeRequest(path: "api/library/backup", query: revGenQuery(revision: revision, generation: generation), method: "POST")
        return try await performRaw(req).0
    }

    func restoreLibraryBackup(zipData: Data, preview: Bool, revision: UInt64, generation: UInt64) async throws -> JSONValue {
        try await decodeJSON(
            JSONValue.self, path: "api/library/restore",
            query: revGenQuery(revision: revision, generation: generation, extra: [.init(name: "preview", value: preview ? "true" : "false")]),
            method: "POST", contentType: "application/zip", body: zipData
        )
    }

    // MARK: - Experiments, Compare, Troubleshoot, Replay

    func compareChange(part: String, value: String, probe: String, durationS: Double, revision: UInt64, generation: UInt64) async throws -> CompareChangeResponse {
        let body = try encoder.encode(["part": JSONValue.string(part), "value": .string(value), "probe": .string(probe), "duration_s": .number(durationS)])
        return try await decodeJSON(CompareChangeResponse.self, path: "api/compare-change", query: revGenQuery(revision: revision, generation: generation), method: "POST", contentType: "application/json", body: body)
    }

    func runExperimentCheck(_ check: ExperimentCheck, revision: UInt64, generation: UInt64) async throws -> ExperimentCheckResponse {
        try await decodeJSON(ExperimentCheckResponse.self, path: "api/experiment-check", query: revGenQuery(revision: revision, generation: generation), method: "POST", contentType: "application/json", body: try encoder.encode(check))
    }

    func troubleshoot(red: String = "", black: String = "", trial: Bool = false, revision: UInt64, generation: UInt64) async throws -> TroubleshootResponse {
        let body = try encoder.encode(["red": JSONValue.string(red), "black": .string(black), "trial": .bool(trial)])
        return try await decodeJSON(TroubleshootResponse.self, path: "api/troubleshoot", query: revGenQuery(revision: revision, generation: generation), method: "POST", contentType: "application/json", body: body)
    }

    func loadSchematicReplay(id: String, revision: UInt64, generation: UInt64) async throws -> ReplayCapture {
        try await decodeJSON(ReplayCapture.self, path: "api/schematic-replay", query: revGenQuery(revision: revision, generation: generation, extra: [.init(name: "id", value: id)]))
    }

    func shareOfflineReplay(id: String, index: Int, sheet: Int, probe: Int, note: String, includeProject: Bool, revision: UInt64, generation: UInt64) async throws -> Data {
        let payload: [String: JSONValue] = [
            "position": .object(["index": .int(index), "sheet": .int(sheet), "probe": .int(probe)]),
            "note": .string(note),
            "include_project": .bool(includeProject)
        ]
        let req = try makeRequest(
            path: "api/schematic-replay/share",
            query: revGenQuery(revision: revision, generation: generation, extra: [.init(name: "id", value: id)]),
            method: "POST", contentType: "application/json", body: try encoder.encode(payload)
        )
        return try await performRaw(req).0
    }

    // MARK: - Agent & Support

    func fetchAgentStatus() async throws -> AgentStatus {
        try await decodeJSON(AgentStatus.self, path: "api/agent")
    }

    func setAgentEnabled(_ enabled: Bool) async throws -> AgentStatus {
        try await decodeJSON(AgentStatus.self, path: "api/agent", method: "POST", contentType: "application/json", body: try encoder.encode(["enabled": enabled]))
    }

    func fetchAbout() async throws -> ApplicationInfo {
        try await decodeJSON(ApplicationInfo.self, path: "api/about")
    }

    func fetchDiagnosticReport() async throws -> SupportReport {
        try await decodeJSON(SupportReport.self, path: "api/diagnostic-report")
    }
}
