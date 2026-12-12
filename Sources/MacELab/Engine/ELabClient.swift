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
    private let cookieFileURL: URL?
    private var workspaceCookieValue: String?
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    init(baseURL: URL, dataDirectory: URL, persistCookie: Bool = true) {
        self.baseURL = baseURL
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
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

    // MARK: - Core HTTP plumbing

    private func makeRequest(path: String, query: [URLQueryItem] = [], method: String = "GET", contentType: String? = nil, body: Data? = nil) throws -> URLRequest {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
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
        for (k, v) in response.allHeaderFields {
            if let key = k as? String, key.lowercased() == "set-cookie", let value = v as? String {
                if let range = value.range(of: "elab-workspace=") {
                    let rest = value[range.upperBound...]
                    let token = String(rest.prefix { $0 != ";" }).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !token.isEmpty && token != workspaceCookieValue {
                        workspaceCookieValue = token
                        if let cookieFileURL {
                            try? token.write(to: cookieFileURL, atomically: true, encoding: .utf8)
                        }
                    }
                }
            }
        }
    }

    private func performRaw(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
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

    // MARK: - Catalog & State

    func fetchCatalog() async throws -> CatalogResponse {
        let req = try makeRequest(path: "api/catalog")
        let (data, _) = try await performRaw(req)
        return try decoder.decode(CatalogResponse.self, from: data)
    }

    func fetchState(after revision: UInt64? = nil, sceneToken: String? = nil, instanceID: String? = nil, checkpoint: String? = nil, storageError: String? = nil, agentEnabled: Bool? = nil) async throws -> StateEnvelope? {
        var items: [URLQueryItem] = []
        if let revision { items.append(.init(name: "after", value: String(revision))) }
        if let sceneToken { items.append(.init(name: "scene_token", value: sceneToken)) }
        if let instanceID { items.append(.init(name: "instance", value: instanceID)) }
        if let checkpoint { items.append(.init(name: "checkpoint", value: checkpoint)) }
        if let storageError { items.append(.init(name: "storage_error", value: storageError)) }
        if let agentEnabled { items.append(.init(name: "agent_enabled", value: agentEnabled ? "true" : "false")) }

        let req = try makeRequest(path: "api/state", query: items)
        let (data, http) = try await performRaw(req)
        if http.statusCode == 304 {
            return nil
        }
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
            if let rev = expectedRevision {
                payload["expected_command_revision"] = .number(Double(rev))
            }
            if let gen = expectedGeneration {
                payload["expected_document_generation"] = .number(Double(gen))
            }
        }
        let body = try encoder.encode(payload)
        let req = try makeRequest(
            path: "api/command",
            query: [.init(name: "presentation", value: "true")],
            method: "POST",
            contentType: "application/json",
            body: body
        )
        let (data, _) = try await performRaw(req)
        let envelope = try decoder.decode(CommandEnvelope.self, from: data)
        if let err = envelope.error {
            throw ELabClientError.commandError(code: err.code, message: err.message, help: envelope.help)
        }
        return envelope
    }

    // MARK: - Projects & Files

    func listProjects() async throws -> ProjectsResponse {
        let req = try makeRequest(path: "api/projects")
        let (data, _) = try await performRaw(req)
        return try decoder.decode(ProjectsResponse.self, from: data)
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

        let body = try encoder.encode(bodyObj)
        let req = try makeRequest(
            path: "api/projects",
            query: [
                .init(name: "revision", value: String(revision)),
                .init(name: "generation", value: String(generation))
            ],
            method: "POST",
            contentType: "application/json",
            body: body
        )
        let (data, _) = try await performRaw(req)
        return try decoder.decode(StateEnvelope.self, from: data)
    }

    func uploadProject(data: Data, name: String, discard: Bool, revision: UInt64, generation: UInt64) async throws -> CommandEnvelope {
        let req = try makeRequest(
            path: "api/upload",
            query: [
                .init(name: "revision", value: String(revision)),
                .init(name: "generation", value: String(generation)),
                .init(name: "name", value: name),
                .init(name: "discard", value: discard ? "true" : "false")
            ],
            method: "POST",
            contentType: "application/octet-stream",
            body: data
        )
        let (reply, _) = try await performRaw(req)
        let env = try decoder.decode(CommandEnvelope.self, from: reply)
        if let err = env.error {
            throw ELabClientError.commandError(code: err.code, message: err.message, help: env.help)
        }
        return env
    }

    func downloadArtifact(kind: String, id: String? = nil, revision: UInt64, generation: UInt64) async throws -> Data {
        var query = [
            URLQueryItem(name: "kind", value: kind),
            URLQueryItem(name: "revision", value: String(revision)),
            URLQueryItem(name: "generation", value: String(generation))
        ]
        if let id, !id.isEmpty {
            query.append(.init(name: "id", value: id))
        }
        let req = try makeRequest(path: "api/download", query: query, method: "POST")
        let (data, _) = try await performRaw(req)
        return data
    }

    func importResult(kind: String, data: Data, revision: UInt64, generation: UInt64) async throws -> CommandEnvelope {
        let req = try makeRequest(
            path: "api/import-result",
            query: [
                .init(name: "kind", value: kind),
                .init(name: "revision", value: String(revision)),
                .init(name: "generation", value: String(generation))
            ],
            method: "POST",
            contentType: "application/json",
            body: data
        )
        let (reply, _) = try await performRaw(req)
        let env = try decoder.decode(CommandEnvelope.self, from: reply)
        if let err = env.error {
            throw ELabClientError.commandError(code: err.code, message: err.message, help: env.help)
        }
        return env
    }

    // MARK: - Library Backup & Restore

    func downloadLibraryBackup(revision: UInt64, generation: UInt64) async throws -> Data {
        let req = try makeRequest(
            path: "api/library/backup",
            query: [
                .init(name: "revision", value: String(revision)),
                .init(name: "generation", value: String(generation))
            ],
            method: "POST"
        )
        let (data, _) = try await performRaw(req)
        return data
    }

    func restoreLibraryBackup(zipData: Data, preview: Bool, revision: UInt64, generation: UInt64) async throws -> JSONValue {
        let req = try makeRequest(
            path: "api/library/restore",
            query: [
                .init(name: "preview", value: preview ? "true" : "false"),
                .init(name: "revision", value: String(revision)),
                .init(name: "generation", value: String(generation))
            ],
            method: "POST",
            contentType: "application/zip",
            body: zipData
        )
        let (data, _) = try await performRaw(req)
        return try decoder.decode(JSONValue.self, from: data)
    }

    // MARK: - Experiments, Compare, Troubleshoot, Replay

    func compareChange(part: String, value: String, probe: String, durationS: Double, revision: UInt64, generation: UInt64) async throws -> CompareChangeResponse {
        let body = try encoder.encode([
            "part": JSONValue.string(part),
            "value": .string(value),
            "probe": .string(probe),
            "duration_s": .number(durationS)
        ])
        let req = try makeRequest(
            path: "api/compare-change",
            query: [
                .init(name: "revision", value: String(revision)),
                .init(name: "generation", value: String(generation))
            ],
            method: "POST",
            contentType: "application/json",
            body: body
        )
        let (data, _) = try await performRaw(req)
        return try decoder.decode(CompareChangeResponse.self, from: data)
    }

    func runExperimentCheck(_ check: ExperimentCheck, revision: UInt64, generation: UInt64) async throws -> ExperimentCheckResponse {
        let body = try encoder.encode(check)
        let req = try makeRequest(
            path: "api/experiment-check",
            query: [
                .init(name: "revision", value: String(revision)),
                .init(name: "generation", value: String(generation))
            ],
            method: "POST",
            contentType: "application/json",
            body: body
        )
        let (data, _) = try await performRaw(req)
        return try decoder.decode(ExperimentCheckResponse.self, from: data)
    }

    func troubleshoot(red: String = "", black: String = "", trial: Bool = false, revision: UInt64, generation: UInt64) async throws -> TroubleshootResponse {
        let body = try encoder.encode([
            "red": JSONValue.string(red),
            "black": .string(black),
            "trial": .bool(trial)
        ])
        let req = try makeRequest(
            path: "api/troubleshoot",
            query: [
                .init(name: "revision", value: String(revision)),
                .init(name: "generation", value: String(generation))
            ],
            method: "POST",
            contentType: "application/json",
            body: body
        )
        let (data, _) = try await performRaw(req)
        return try decoder.decode(TroubleshootResponse.self, from: data)
    }

    func loadSchematicReplay(id: String, revision: UInt64, generation: UInt64) async throws -> ReplayCapture {
        let req = try makeRequest(
            path: "api/schematic-replay",
            query: [
                .init(name: "id", value: id),
                .init(name: "revision", value: String(revision)),
                .init(name: "generation", value: String(generation))
            ]
        )
        let (data, _) = try await performRaw(req)
        return try decoder.decode(ReplayCapture.self, from: data)
    }

    func shareOfflineReplay(id: String, index: Int, sheet: Int, probe: Int, note: String, includeProject: Bool, revision: UInt64, generation: UInt64) async throws -> Data {
        let payload: [String: JSONValue] = [
            "position": .object([
                "index": .int(index),
                "sheet": .int(sheet),
                "probe": .int(probe)
            ]),
            "note": .string(note),
            "include_project": .bool(includeProject)
        ]
        let body = try encoder.encode(payload)
        let req = try makeRequest(
            path: "api/schematic-replay/share",
            query: [
                .init(name: "id", value: id),
                .init(name: "revision", value: String(revision)),
                .init(name: "generation", value: String(generation))
            ],
            method: "POST",
            contentType: "application/json",
            body: body
        )
        let (data, _) = try await performRaw(req)
        return data
    }

    // MARK: - Agent & Support

    func fetchAgentStatus() async throws -> AgentStatus {
        let req = try makeRequest(path: "api/agent")
        let (data, _) = try await performRaw(req)
        return try decoder.decode(AgentStatus.self, from: data)
    }

    func setAgentEnabled(_ enabled: Bool) async throws -> AgentStatus {
        let body = try encoder.encode(["enabled": enabled])
        let req = try makeRequest(path: "api/agent", method: "POST", contentType: "application/json", body: body)
        let (data, _) = try await performRaw(req)
        return try decoder.decode(AgentStatus.self, from: data)
    }

    func fetchAbout() async throws -> ApplicationInfo {
        let req = try makeRequest(path: "api/about")
        let (data, _) = try await performRaw(req)
        return try decoder.decode(ApplicationInfo.self, from: data)
    }

    func fetchDiagnosticReport() async throws -> SupportReport {
        let req = try makeRequest(path: "api/diagnostic-report")
        let (data, _) = try await performRaw(req)
        return try decoder.decode(SupportReport.self, from: data)
    }
}
