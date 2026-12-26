import Foundation
import AppKit

struct EngineLaunchInfo: Codable, Sendable {
    let version: Int
    let kind: String
    let url: String
    let root: String
    let instance: String
    let token: String
    let owned: Bool
}

@MainActor
final class EngineProcessManager: ObservableObject {
    static let shared = EngineProcessManager()

    @Published private(set) var isRunning = false
    @Published private(set) var baseURL: URL?
    @Published private(set) var statusMessage = "Starting ELab engine…"
    @Published private(set) var lastError: String?

    let dataDirectory: URL
    private var childProcess: Process?
    private var launchInfo: EngineLaunchInfo?
    private var tempDir: URL?
    private var logHandle: FileHandle?
    private var isShuttingDown = false
    private var inFlightStart: Task<URL, Error>?

    private static let localhostStopSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.connectionProxyDictionary = [:]
        cfg.httpShouldSetCookies = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg, delegate: NoRedirectDelegate.shared, delegateQueue: nil)
    }()

    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        static let shared = NoRedirectDelegate()
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    init() {
        let fm = FileManager.default
        if let override = ProcessInfo.processInfo.environment["MACELAB_DATA_DIR"], !override.isEmpty {
            dataDirectory = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            dataDirectory = appSupport.appendingPathComponent("MacELab", isDirectory: true)
        }
    }

    func start() async throws -> URL {
        guard !isShuttingDown else { throw CancellationError() }
        if let url = baseURL, isRunning, (launchInfo?.owned == false || childProcess?.isRunning == true) {
            return url
        }
        if let existing = inFlightStart {
            return try await existing.value
        }

        let task = Task<URL, Error> { @MainActor in
            defer { self.inFlightStart = nil }
            return try await self.launchEngineProcess()
        }
        inFlightStart = task
        return try await task.value
    }

    /// Clears cached connection info when an unowned external shared ELab host dies,
    /// allowing a subsequent retry/bootstrap to spawn a fresh local engine.
    func invalidateUnreachableHost(url: URL?) {
        guard let currentURL = baseURL else { return }
        if let url, url != currentURL { return }
        if launchInfo?.owned == false || childProcess?.isRunning != true {
            childProcess = nil
            launchInfo = nil
            baseURL = nil
            isRunning = false
            statusMessage = "Engine unreachable"
        }
    }

    private func launchEngineProcess() async throws -> URL {
        guard !isShuttingDown else { throw CancellationError() }
        lastError = nil
        statusMessage = "Locating ELab simulation engine…"
        let binaryURL = try resolveEngineBinary()

        let fm = FileManager.default
        try fm.createDirectory(at: dataDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let logsDir = dataDirectory.appendingPathComponent("Logs", isDirectory: true)
        try fm.createDirectory(at: logsDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])

        func cleanupFailedStartup(_ proc: Process? = nil) {
            if let proc, proc.isRunning {
                proc.terminate()
            }
            if let proc, childProcess === proc {
                childProcess = nil
            }
            try? logHandle?.close()
            logHandle = nil
            if let dir = self.tempDir {
                try? FileManager.default.removeItem(at: dir)
                self.tempDir = nil
            }
        }

        let logURL = logsDir.appendingPathComponent("engine-\(UUID().uuidString.prefix(8)).log")
        fm.createFile(atPath: logURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
        logHandle = try FileHandle(forWritingTo: logURL)

        let temp = fm.temporaryDirectory.appendingPathComponent("macelab-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: temp, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch {
            cleanupFailedStartup()
            throw error
        }
        tempDir = temp
        let startupFile = temp.appendingPathComponent("launch.json")

        if isShuttingDown || Task.isCancelled {
            cleanupFailedStartup()
            throw CancellationError()
        }

        statusMessage = "Starting local simulation engine…"
        let process = Process()
        process.executableURL = binaryURL
        process.arguments = [
            "--addr", "127.0.0.1:8788",
            "--auto-port",
            "--data-dir", dataDirectory.path,
            "--startup-file", startupFile.path
        ]
        process.standardOutput = logHandle
        process.standardError = logHandle
        process.terminationHandler = { [weak self] proc in
            Task { @MainActor [weak self] in
                guard let self, !self.isShuttingDown, self.childProcess === proc else { return }
                // Shared external host ("owned": false) intentionally exits 0 immediately after writing launch.json,
                // which may fire before the startup loop finishes reading launch.json.
                if proc.terminationStatus == 0 && (self.launchInfo?.owned == false || self.inFlightStart != nil) {
                    self.childProcess = nil
                    return
                }
                self.childProcess = nil
                self.launchInfo = nil
                self.isRunning = false
                self.baseURL = nil
                try? self.logHandle?.close()
                self.logHandle = nil
                if let dir = self.tempDir {
                    try? FileManager.default.removeItem(at: dir)
                    self.tempDir = nil
                }
                self.lastError = "Simulation engine exited unexpectedly (status \(proc.terminationStatus))."
                self.statusMessage = "Engine stopped"
            }
        }

        do {
            try process.run()
        } catch {
            cleanupFailedStartup()
            throw error
        }
        // Child has inherited the stdout/stderr file descriptor; close parent copy immediately.
        try? logHandle?.close()
        logHandle = nil
        childProcess = process

        func readLaunchInfo() -> (EngineLaunchInfo, URL)? {
            guard let data = try? Data(contentsOf: startupFile),
                  !data.isEmpty,
                  let info = try? JSONDecoder().decode(EngineLaunchInfo.self, from: data),
                  let url = URL(string: info.url) else { return nil }
            return (info, url)
        }

        func cleanupStartupTempDir() {
            if let dir = self.tempDir {
                try? FileManager.default.removeItem(at: dir)
                self.tempDir = nil
            }
        }

        // Wait up to 12 seconds for startup JSON file
        let deadline = Date().addingTimeInterval(12)
        do {
            while Date() < deadline {
                if isShuttingDown || Task.isCancelled {
                    cleanupFailedStartup(process)
                    throw CancellationError()
                }
                if let (info, url) = readLaunchInfo() {
                    if info.owned && !process.isRunning {
                        // Owned child exited immediately after writing launch.json — fall through to failure diagnostics.
                    } else {
                        self.launchInfo = info
                        if !info.owned {
                            self.childProcess = nil
                        }
                        self.baseURL = url
                        self.isRunning = true
                        self.statusMessage = "Engine ready"
                        cleanupStartupTempDir()
                        return url
                    }
                }
                if !process.isRunning {
                    // Check startupFile one final time ONLY for an unowned shared host that exited 0 right after writing launch.json
                    if process.terminationStatus == 0, let (info, url) = readLaunchInfo(), !info.owned {
                        self.launchInfo = info
                        self.childProcess = nil
                        self.baseURL = url
                        self.isRunning = true
                        self.statusMessage = "Engine ready"
                        cleanupStartupTempDir()
                        return url
                    }
                    let reason = (try? String(contentsOf: logURL, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines).suffix(400) ?? ""
                    let exitDetail = process.terminationReason == .uncaughtSignal
                        ? "killed by signal \(process.terminationStatus)"
                        : "exit status \(process.terminationStatus)"
                    let suffix = reason.isEmpty ? "(\(exitDetail))" : "(\(exitDetail)): \(reason)"
                    cleanupFailedStartup(process)
                    throw NSError(domain: "MacELab.Engine", code: 1, userInfo: [
                        NSLocalizedDescriptionKey: "Simulation engine exited during startup \(suffix)"
                    ])
                }
                try await Task.sleep(nanoseconds: 60_000_000)
            }
        } catch {
            cleanupFailedStartup(process)
            throw error
        }

        cleanupFailedStartup(process)
        throw NSError(domain: "MacELab.Engine", code: 2, userInfo: [
            NSLocalizedDescriptionKey: "Timed out waiting for ELab engine to start."
        ])
    }

    func shutdownGracefully() {
        guard !isShuttingDown else { return }
        isShuttingDown = true
        inFlightStart?.cancel()
        inFlightStart = nil

        final class AtomicBoolBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            func set(_ v: Bool) { lock.lock(); value = v; lock.unlock() }
            func get() -> Bool { lock.lock(); defer { lock.unlock() }; return value }
        }
        let stopAccepted = AtomicBoolBox()
        // Only send /api/host/stop if MacELab actually owns this engine host!
        if let info = launchInfo, info.owned, let url = URL(string: info.url)?.appendingPathComponent("api/host/stop") {
            let semaphore = DispatchSemaphore(value: 0)
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue(info.token, forHTTPHeaderField: "X-ELab-Host-Token")
            request.setValue(info.instance, forHTTPHeaderField: "X-ELab-Host-Instance")
            request.timeoutInterval = 3.0
            Self.localhostStopSession.dataTask(with: request) { _, response, _ in
                if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                    stopAccepted.set(true)
                }
                semaphore.signal()
            }.resume()
            _ = semaphore.wait(timeout: .now() + 3.2)
        }

        if let proc = childProcess, proc.isRunning {
            if stopAccepted.get() {
                // Give checkpoint-and-stop up to 1.5s to exit cleanly before sending SIGTERM
                let cleanDeadline = Date().addingTimeInterval(1.5)
                while proc.isRunning && Date() < cleanDeadline {
                    Thread.sleep(forTimeInterval: 0.05)
                }
            }
            if proc.isRunning {
                proc.terminate()
                let waitDeadline = Date().addingTimeInterval(2.0)
                while proc.isRunning && Date() < waitDeadline {
                    Thread.sleep(forTimeInterval: 0.05)
                }
                if proc.isRunning {
                    kill(proc.processIdentifier, SIGKILL)
                }
            }
        }
        childProcess = nil
        launchInfo = nil
        isRunning = false
        baseURL = nil
        try? logHandle?.close()
        logHandle = nil
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
            self.tempDir = nil
        }
    }

    private func resolveEngineBinary() throws -> URL {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let envPath = ProcessInfo.processInfo.environment["MACELAB_ENGINE_BIN"], !envPath.isEmpty {
            candidates.append(URL(fileURLWithPath: envPath))
        }
        if let bundled = Bundle.main.url(forResource: "elab-engine", withExtension: nil) {
            candidates.append(bundled)
        }
        let bundleResources = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/elab-engine")
        candidates.append(bundleResources)

        // Development paths relative to current directory or sibling ELab repo
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        candidates.append(cwd.appendingPathComponent("build/elab-engine"))
        candidates.append(cwd.appendingPathComponent("../ELab/build/elab"))
        candidates.append(URL(fileURLWithPath: "/Users/dshills/Development/projects/MacELab/build/elab-engine"))
        candidates.append(URL(fileURLWithPath: "/Users/dshills/Development/projects/ELab/build/elab"))

        for url in candidates {
            let resolved = url.standardizedFileURL
            if fm.isExecutableFile(atPath: resolved.path) {
                return resolved
            }
        }

        throw NSError(domain: "MacELab.Engine", code: 3, userInfo: [
            NSLocalizedDescriptionKey: "Could not find the ELab simulation engine binary (elab-engine). Run scripts/build-app.sh to build and bundle it."
        ])
    }
}
