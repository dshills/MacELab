import SwiftUI
import AppKit
import AVFoundation
import UniformTypeIdentifiers

enum CanvasTool: Equatable {
    case select
    case wire
    case pan
    case place(kind: String)

    var isPlace: Bool {
        if case .place = self { return true }
        return false
    }
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case inspect = "Inspect"
    case simulate = "Simulate"
    case document = "Document"
    var id: String { rawValue }
}

enum InstrumentTab: String, CaseIterable, Identifiable {
    case scope = "Scope"
    case spectrum = "Spectrum"
    case logic = "Logic"
    case funcGen = "FuncGen"
    case sweep = "Sweep"
    case tolerances = "Tolerances"
    case tests = "Tests"
    var id: String { rawValue }
}

enum ActiveSheetModal: Identifiable, Equatable {
    case examples
    case projects
    case compareChange(partID: String)
    case schematicReplay(recordingID: String)
    case troubleshoot
    case manageSheets
    case findInProject
    case commandPalette(initialCommandID: String? = nil)
    case agentConnection
    case diagnosticReport
    case recordDialog
    case saveProject(isCopy: Bool)
    case helpAndShortcuts
    case smartBOM
    case labReport
    case partsBin(assigningToComponentID: String? = nil)
    case shopDrawing
    case enclosureStudio
    case designWizard
    case designWizardRetune

    var id: String {
        switch self {
        case .examples: return "examples"
        case .projects: return "projects"
        case .compareChange(let id): return "compare-\(id)"
        case .schematicReplay(let id): return "replay-\(id)"
        case .troubleshoot: return "troubleshoot"
        case .manageSheets: return "sheets"
        case .findInProject: return "find"
        case .commandPalette(let cmd): return "palette-\(cmd ?? "")"
        case .agentConnection: return "agent"
        case .diagnosticReport: return "report"
        case .recordDialog: return "record"
        case .saveProject(let copy): return "save-\(copy)"
        case .helpAndShortcuts: return "help"
        case .smartBOM: return "smartbom"
        case .labReport: return "labreport"
        case .partsBin(let cid): return "partsbin-\(cid ?? "all")"
        case .shopDrawing: return "shopdrawing"
        case .enclosureStudio: return "enclosurestudio"
        case .designWizard: return "designwizard"
        case .designWizardRetune: return "designwizard-retune"
        }
    }
}

struct WizardSessionContext: Equatable {
    let goal: CircuitWizardGoal
    let params: CircuitWizardParameters
    let blueprintTitle: String
    let nextStepTip: String
}

struct ToastNotification: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let isError: Bool
}

struct LearningStep: Identifiable, Equatable {
    let id = UUID()
    let heading: String
    let body: String
}

struct LearningActivity: Identifiable, Equatable {
    let id: String
    let exampleID: String
    let title: String
    let subtitle: String
    let icon: String
    let steps: [LearningStep]

    static let all: [LearningActivity] = [
        LearningActivity(
            id: "led",
            exampleID: "led",
            title: "Make a Light Change",
            subtitle: "Voltage, current, and resistance with an LED",
            icon: "lightbulb.led.fill",
            steps: [
                LearningStep(heading: "Meet the circuit", body: "This ready-made circuit has a supply, a resistor, and an LED (a small light). Voltage, measured in volts (V), pushes charge around the circuit. Current, measured in amperes (A), is the flow of charge."),
                LearningStep(heading: "Find the current", body: "Select the LED on the drawing. Read its current in the Inspector. A value in mA means milliamperes: 1 mA is one thousandth of an ampere. You do not need to calculate it."),
                LearningStep(heading: "Change one thing", body: "Select R1, the resistor. In Resistance, replace 1 kΩ with 2 kΩ and press Return or Apply. Resistance limits current; kΩ means thousands of ohms."),
                LearningStep(heading: "Compare and keep your work", body: "Select the LED again — its current is now lower! Choose Save Project (⌘S) to keep this circuit in your library.")
            ]
        ),
        LearningActivity(
            id: "rc",
            exampleID: "rc",
            title: "Watch a Capacitor Charge",
            subtitle: "Energy storage and smooth RC curves on the Scope",
            icon: "waveform.path.ecg",
            steps: [
                LearningStep(heading: "Meet the circuit", body: "R means resistor and C means capacitor. A capacitor stores electrical charge. This example lets you watch its voltage change smoothly over time in the Scope below."),
                LearningStep(heading: "Watch the trace", body: "Click Restart Simulation, then Resume if paused. The voltage rises smoothly rather than jumping immediately. Spacebar pauses and resumes live time."),
                LearningStep(heading: "Slow the change", body: "Select C1 and change Capacitance from 1 µF to 2 µF, then Apply. µF means microfarads. Restart to compare — the larger capacitor takes longer to charge."),
                LearningStep(heading: "Keep an experiment", body: "Click Record in the Scope bar to capture a full run. Once completed, scrub through exact samples or open Replay on Schematic to visualize the charge flow!")
            ]
        ),
        LearningActivity(
            id: "bridge",
            exampleID: "discrete-hbridge",
            title: "See Current Reverse",
            subtitle: "Four-MOSFET H-bridge driving a load in two directions",
            icon: "arrow.left.arrow.right.circle.fill",
            steps: [
                LearningStep(heading: "Meet the circuit", body: "An H-bridge uses four MOSFET switches to reverse the voltage across a load (RL) using just one power supply. You don't need to memorize every transistor to explore the result."),
                LearningStep(heading: "Watch the load", body: "Select RL. Its voltage and current are signed: a minus sign simply means current flows in the opposite direction to the reference arrow."),
                LearningStep(heading: "Capture both directions", body: "Click Record in the Scope, set Duration to 40 ms and Sample interval to 1 ms, then Start Recording. This captures both directions cleanly."),
                LearningStep(heading: "Compare the result", body: "Use the Scope playback scrubber to compare load voltage before and after 20 ms — watch the sign flip as the H-bridge reverses! Save your project to keep the recording.")
            ]
        )
    ]
}

@MainActor
final class WorkbenchStore: ObservableObject {
    let engineManager: EngineProcessManager
    private(set) var persistCookie: Bool
    private let ownsEngineLifecycle: Bool
    private(set) var client: ELabClient?
    private let sessionInstanceKey = UUID().uuidString.prefix(8)
    private var isDetached = false
    private var audioLoadTask: Task<Void, Never>?
    private var suppressNextSheetAutoFit = false

    // Connection & core backend state
    @Published var isConnected = false
    @Published var startupError: String?
    @Published var catalog: CatalogResponse?
    @Published var snapshot: WorkbenchSnapshot?
    @Published var scene: SceneModel?
    @Published var workspace: WorkspaceInfo = WorkspaceInfo()
    @Published var agent: AgentStatus = AgentStatus()
    @Published var projectsList: [ProjectEntry] = []
    @Published var historyList: [ProjectEntry] = []

    // UI state
    @Published var appearance: AppAppearance {
        didSet {
            guard !isApplyingExternalAppearance else { return }
            UserDefaults.standard.set(appearance.rawValue, forKey: "MacELab.appearance")
            if oldValue != appearance {
                NotificationCenter.default.post(name: .macELabAppearanceChanged, object: self, userInfo: ["appearance": appearance.rawValue])
            }
        }
    }
    private var isApplyingExternalAppearance = false
    @Published var activeTool: CanvasTool = .select
    @Published var placementRotation: Int = 0
    @Published var selectedIDs: Set<String> = []
    @Published var wireStartPin: String?
    @Published var inspectorTab: InspectorTab = .inspect
    @Published var instrumentTab: InstrumentTab = .scope
    @Published var showSidebar = true
    @Published var showInspector = true
    @Published var showInstruments = true
    @Published var isFocusMode = false
    private var instrumentsPreferredInSchematic = true
    private var preFocusPaneState: (sidebar: Bool, inspector: Bool, instruments: Bool)? = nil
    @Published var instrumentHeight: CGFloat = 270
    @Published var largeSchematicLabels = false
    @Published var highContrastSchematic = false
    @Published var showLiveTelemetryBadges: Bool {
        didSet { UserDefaults.standard.set(showLiveTelemetryBadges, forKey: "MacELab.showLiveTelemetryBadges") }
    }
    @Published var lastWizardSession: WizardSessionContext? = nil
    @Published var showWizardBanner: Bool = false
    private var isBuildingFromWizard: Bool = false

    @Published var canvasMode: WorkspaceCanvasMode = .schematic
    @Published var splitSecondaryMode: WorkspaceCanvasMode? = nil
    @Published var splitPaneRatio: CGFloat = 0.50
    @Published var breadboardLayout = BreadboardLayout() {
        didSet {
            breadboardLayoutRevision &+= 1
            cachedBreadboardIssues = nil
            cachedBreadboardBuildPlan = nil
            if oldValue.circuitSignature != breadboardLayout.circuitSignature {
                breadboardActiveStepIndex = 0
                breadboardCompletedStepIDs.removeAll()
                breadboardHighlightedNetID = nil
            }
        }
    }
    @Published var breadboardGuideMode = false
    @Published var breadboardActiveStepIndex = 0
    @Published var breadboardCompletedStepIDs: Set<String> = []
    @Published var breadboardHighlightedNetID: String? = nil
    @Published var breadboardMismatchNetID: String? = nil
    @Published var breadboardFocusTargetCol: Int? = nil
    @Published var breadboardFocusToken: Int = 0
    @Published var dmmEnabled = false
    @Published var showCircuitExplainer = false
    @Published var assignedRealParts: [String: String] = [:] // componentID -> RealPartSpec.id
    @Published var armedRealPart: RealPartSpec? = nil
    @Published var smdAssemblyMode = false
    @Published var smdAssemblyHighlightedIDs: Set<String> = []
    @Published var smdAssembledPartIDs: Set<String> = []
    @Published var dmmMode: DMMMode = .voltsDC
    @Published var dmmArmedProbe: DMMProbeColor = .red
    @Published var dmmRedProbe: DMMProbeTarget? = nil
    @Published var dmmBlackProbe: DMMProbeTarget? = nil
    // Persisted Function Generator mute state (survives Dock <-> Pop-Out transition)
    @Published var funcGenMutedChannelIDs: Set<String> = []
    @Published var funcGenPreMuteAmplitudes: [String: Double] = [:]
    private var breadboardLayoutRevision: UInt64 = 0
    private var cachedBreadboardIssues: (key: String, value: [BreadboardIssue])?
    private var cachedBreadboardBuildPlan: (key: String, value: BreadboardBuildPlan)?
    @Published var pcbLayout = PCBLayout() {
        didSet {
            pcbLayoutRevision &+= 1
            cachedPCBAnalysis = nil
        }
    }
    private(set) var pcbLayoutRevision: UInt64 = 0
    private var cachedPCBAnalysis: (key: String, value: PCBAnalysisSnapshot)?
    @Published var pcbLayoutStrategy: PCBLayoutStrategy = .balanced
    @Published var canUndoPCB = false
    @Published var canRedoPCB = false
    private var pcbUndoStack: [PCBLayout] = []
    private var pcbRedoStack: [PCBLayout] = []
    @Published var activeModal: ActiveSheetModal?
    @Published var toasts: [ToastNotification] = []
    @Published var isBusy = false
    @Published var isOptimizingPCB = false
    @Published var isViewingLocalIndustrialPCB = false
    @Published var isActiveTab = true {
        didSet {
            guard oldValue != isActiveTab else { return }
            if !isActiveTab {
                pollTask?.cancel()
                pollTask = nil
            } else if isConnected && !isDetached {
                startPollingLoop()
            }
        }
    }
    private var optimizingIndustrialSignature: String?
    private var forceAcceptNextBackendEnvelope = false

    // Learning guide state
    @Published var activeLesson: LearningActivity?
    @Published var activeLessonStep: Int = 0

    // Viewport signaling
    @Published var fitRequestCounter: Int = 0
    @Published var zoomRequestDelta: Double = 0
    @Published var focusTargetPoint: ELabPoint?

    // Cross-panel PCB / 3D Navigator & Inspector state
    @Published var highlightedNetID: String?
    @Published var focusedPCBPointMM: PCBPointMM?
    @Published var pcbFocusRequestCounter: Int = 0

    // Cross-panel hover linking (Canvas <-> Scope)
    @Published var hoveredScopeProbeID: String?
    @Published var hoveredCanvasObjectID: String?

    // Benchtop Oscilloscope Trigger & Differential Math (A − B) + Floating Function Generator
    @Published var scopeTrigger = ScopeTriggerConfig()
    @Published var scopeMath = ScopeMathConfig()
    @Published var funcGenOverlayEnabled: Bool = false

    // Native audio playback & rendered waveform visualization
    @Published var isPlayingAudio = false
    @Published var audioWaveformPeaks: [Float] = []
    @Published var audioPlayheadProgress: Double = 0
    private var audioPlayer: AVAudioPlayer?
    private var audioElectricalRevision: UInt64?
    private var loadedAudioID: String?
    private var cachedAudioWAV: Data?
    private var audioPlayheadTask: Task<Void, Never>?

    // Unsaved-changes confirmation state
    @Published var pendingDiscardPrompt: (title: String, message: String, action: () async -> Void)?

    // Internal sync tracking
    private var instanceID: String?
    private var sceneToken: String?
    private var lastGeneration: UInt64?
    private var lastSyncedLayoutStamp: (generation: UInt64, commandRev: UInt64)?
    private var lastPCBPhysicsRefreshTime: TimeInterval = 0
    private var cachedLightweightNetInfo: (key: String, value: PhysicalNetInfo)?
    private var cachedComponentsByID: (key: String, value: [String: ComponentModel])?
    private static let layoutSaveQueue = DispatchQueue(label: "com.dshills.macelab.layout-save", qos: .utility)
    private var consecutivePollFailures: Int = 0
    private var inFlightBootstrap: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var commandQueueTail: Task<Void, Never>?
    nonisolated(unsafe) private var appearanceObserver: NSObjectProtocol?
    private var busyCount: Int = 0

    deinit {
        if let obs = appearanceObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    init(
        engineManager: EngineProcessManager? = nil,
        persistCookie: Bool = true,
        ownsEngineLifecycle: Bool = true
    ) {
        self.engineManager = engineManager ?? EngineProcessManager()
        self.persistCookie = persistCookie
        self.ownsEngineLifecycle = ownsEngineLifecycle
        let saved = UserDefaults.standard.string(forKey: "MacELab.appearance")
        self.appearance = AppAppearance.fromSaved(saved)
        self.showLiveTelemetryBadges = UserDefaults.standard.bool(forKey: "MacELab.showLiveTelemetryBadges")
        self.appearanceObserver = NotificationCenter.default.addObserver(
            forName: .macELabAppearanceChanged,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?["appearance"] as? String else { return }
            let next = AppAppearance.fromSaved(raw)
            Task { @MainActor [weak self] in
                guard let self, self.appearance != next else { return }
                self.isApplyingExternalAppearance = true
                self.appearance = next
                self.isApplyingExternalAppearance = false
            }
        }
    }

    func applySyncedAppearance(_ next: AppAppearance) {
        guard appearance != next else { return }
        isApplyingExternalAppearance = true
        appearance = next
        isApplyingExternalAppearance = false
    }

    // MARK: - Lifecycle

    func bootstrap() async {
        guard !isDetached else { return }
        if let existing = inFlightBootstrap {
            await existing.value
            return
        }
        let task = Task { @MainActor in
            await self.performBootstrap()
        }
        inFlightBootstrap = task
        await task.value
        if inFlightBootstrap == task {
            inFlightBootstrap = nil
        }
    }

    private func performBootstrap() async {
        guard !isDetached else { return }
        startupError = nil
        var createdClient: ELabClient?
        do {
            let url = try await engineManager.start()
            guard !isDetached && !Task.isCancelled else { return }
            let apiClient = ELabClient(
                baseURL: url,
                dataDirectory: engineManager.dataDirectory,
                persistCookie: persistCookie
            )
            createdClient = apiClient
            if let oldClient = self.client {
                await oldClient.invalidate()
            }
            self.client = apiClient
            let cat = try await apiClient.fetchCatalog()
            guard !isDetached && !Task.isCancelled else {
                await apiClient.invalidate()
                self.client = nil
                return
            }
            self.catalog = cat
            if let initial = try await apiClient.fetchState() {
                guard !isDetached && !Task.isCancelled else {
                    await apiClient.invalidate()
                    self.client = nil
                    return
                }
                applyEnvelope(initial, forceFit: true)
            }
            guard !isDetached && !Task.isCancelled else {
                await apiClient.invalidate()
                self.client = nil
                return
            }
            self.consecutivePollFailures = 0
            self.isConnected = true
            startPollingLoop()
            await refreshProjects()
        } catch {
            if let createdClient, self.client === createdClient {
                await createdClient.invalidate()
                self.client = nil
            }
            guard !isDetached else { return }
            self.startupError = error.localizedDescription
            self.isConnected = false
        }
    }

    func promoteToPrimaryCookie() {
        persistCookie = true
        let dataDir = engineManager.dataDirectory
        if let client {
            Task { await client.enableCookiePersistence(dataDirectory: dataDir) }
        }
    }

    /// Detaches this window's polling & audio playback cleanly without stopping a shared engine.
    func detachWindow() {
        isDetached = true
        pendingDiscardPrompt = nil
        inFlightBootstrap?.cancel()
        inFlightBootstrap = nil
        pollTask?.cancel()
        pollTask = nil
        commandQueueTail?.cancel()
        commandQueueTail = nil
        audioLoadTask?.cancel()
        audioLoadTask = nil
        if let obs = appearanceObserver {
            NotificationCenter.default.removeObserver(obs)
            appearanceObserver = nil
        }
        stopAudioPlayback()
        if let client {
            self.client = nil
            Task { await client.invalidate() }
        }
    }

    func shutdown() {
        detachWindow()
        if ownsEngineLifecycle {
            engineManager.shutdownGracefully()
        }
    }

    private func startPollingLoop() {
        pollTask?.cancel()
        guard isActiveTab && !isDetached else {
            pollTask = nil
            return
        }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !self.isActiveTab { break }
                let delayNs = self.pollingIntervalNanoseconds()
                try? await Task.sleep(nanoseconds: delayNs)
                if Task.isCancelled || !self.isActiveTab { break }
                if !self.isBusy {
                    await self.pollOnce()
                }
            }
        }
    }

    private func pollingIntervalNanoseconds() -> UInt64 {
        guard let snap = snapshot else { return 300_000_000 }
        let hasActiveOp = (snap.operations ?? []).contains { $0.status == "running" || $0.status == "queued" }
        let hasActiveSweep = (snap.dcSweep?.operations ?? []).contains { $0.status == "running" || $0.status == "queued" }
        let hasActiveAudio = snap.audio?.status == "running" || snap.audio?.status == "queued"
        let hasActiveTolerance = snap.tolerance?.status == "running" || snap.tolerance?.status == "queued"
        let playingRecording = snap.recording?.playing == true
        let liveRunning = !snap.paused && snap.status == "running"
        let liveFFTActive = snap.spectrum?.live?.settings.enabled == true && snap.spectrum?.live?.settings.hold != true
        if liveRunning || playingRecording || hasActiveOp || hasActiveSweep || hasActiveAudio || hasActiveTolerance || liveFFTActive {
            return 65_000_000 // ~15 Hz smooth live updates
        }
        return 450_000_000
    }

    func pollOnce(force: Bool = false) async {
        guard !isDetached, let client else { return }
        if isViewingLocalIndustrialPCB && !force { return }
        do {
            let afterRev = force ? nil : snapshot?.revision
            let env = try await client.fetchState(
                after: afterRev,
                sceneToken: force ? nil : sceneToken,
                instanceID: force ? nil : instanceID,
                checkpoint: workspace.autosavedAt,
                storageError: workspace.error,
                agentEnabled: agent.enabled
            )
            guard !isDetached else { return }
            if isViewingLocalIndustrialPCB && !force { return }
            consecutivePollFailures = 0
            if let env {
                applyEnvelope(env, forceFit: false)
            }
        } catch {
            consecutivePollFailures += 1
            // Detect both owned child exits and dead external shared hosts after consecutive connection failures
            if !engineManager.isRunning || consecutivePollFailures >= 4 {
                if consecutivePollFailures >= 4 {
                    engineManager.invalidateUnreachableHost(url: engineManager.baseURL)
                }
                isConnected = false
                startupError = engineManager.lastError ?? error.localizedDescription
            }
        }
    }

    private func applyEnvelope(_ env: StateEnvelope, forceFit: Bool) {
        var nextState = env.state
        if let ws = env.workspace {
            if ws.recovered {
                nextState.document.dirty = true
            }
        }

        // Reject stale out-of-order poll responses so an in-flight poll can NEVER roll back
        // a newer command_revision or presentation revision!
        let bypassStaleCheck = forceAcceptNextBackendEnvelope
        forceAcceptNextBackendEnvelope = false
        let sameInstance = (instanceID == nil || env.instanceID == nil || env.instanceID == instanceID)
        if !bypassStaleCheck, sameInstance, let current = self.snapshot {
            if nextState.revision < current.revision {
                return
            }
            if nextState.document.generation == current.document.generation && nextState.commandRevision < current.commandRevision {
                return
            }
        }

        if let ws = env.workspace, ws != self.workspace {
            self.workspace = ws
        }
        if let ag = env.agent, ag != self.agent {
            self.agent = ag
        }
        if let inst = env.instanceID {
            self.instanceID = inst
        }
        if let tok = env.sceneToken {
            self.sceneToken = tok
        }

        // Invalidate audio if electrical state changed
        if let audioRev = audioElectricalRevision, let nextRev = nextState.electricalRevision, audioRev != nextRev {
            stopAudioPlayback()
            audioWaveformPeaks = []
            loadedAudioID = nil
            cachedAudioWAV = nil
        }

        // Automatically fetch waveform preview peaks once an audio render finishes (never autoplays!)
        if let audio = nextState.audio, audio.status == "completed", audio.sourceCurrent == true, let id = audio.id, id != loadedAudioID {
            loadedAudioID = id
            Task { [weak self] in
                await self?.loadRenderedAudioWaveform(id: id)
            }
        } else if nextState.audio == nil || nextState.audio?.sourceCurrent == false {
            if !audioWaveformPeaks.isEmpty {
                audioWaveformPeaks = []
                loadedAudioID = nil
                cachedAudioWAV = nil
            }
        }

        let generationChanged = lastGeneration != nil && lastGeneration != nextState.document.generation
        let sheetChanged = snapshot?.activeSheet != nextState.activeSheet
        lastGeneration = nextState.document.generation

        if let fullScene = env.scene {
            self.scene = fullScene
        } else if let live = env.sceneLive, var currentScene = self.scene {
            currentScene.markers = live.markers
            if let liveParts = live.parts, !liveParts.isEmpty {
                let byID = Dictionary(liveParts.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
                for idx in currentScene.parts.indices {
                    if let updated = byID[currentScene.parts[idx].id] {
                        currentScene.parts[idx].paths = updated.paths
                        currentScene.parts[idx].lit = updated.lit
                    }
                }
            }
            self.scene = currentScene
        }

        self.snapshot = nextState

        if generationChanged {
            dmmRedProbe = nil
            dmmBlackProbe = nil
            funcGenMutedChannelIDs.removeAll()
            funcGenPreMuteAmplitudes.removeAll()
            scopeTrigger.enabled = false
            scopeMath.enabled = false
            if !isBuildingFromWizard {
                showWizardBanner = false
            }
        }

        // Sync selection when backend changes selected ID
        if let backendSel = nextState.selected, !backendSel.isEmpty {
            if selectedIDs.count <= 1 && selectedIDs.first != backendSel {
                selectedIDs = [backendSel]
            }
        } else if generationChanged || sheetChanged {
            selectedIDs.removeAll()
        }

        // Close learning guide if user loaded a different example
        if let lesson = activeLesson, nextState.example?.info.id != lesson.exampleID {
            activeLesson = nil
        }

        if suppressNextSheetAutoFit && sheetChanged && !forceFit && !generationChanged {
            suppressNextSheetAutoFit = false
        } else if forceFit || bypassStaleCheck || generationChanged || sheetChanged {
            fitRequestCounter += 1
        }
        let stamp = (generation: nextState.document.generation, commandRev: nextState.commandRevision)
        if !isBuildingFromWizard && (generationChanged || lastSyncedLayoutStamp?.generation != stamp.generation || lastSyncedLayoutStamp?.commandRev != stamp.commandRev) {
            lastSyncedLayoutStamp = stamp
            syncPhysicalLayoutsIfNeeded(generationChanged: generationChanged)
        }
    }

    // MARK: - Guarded Command Dispatch

    var currentGuards: (revision: UInt64, generation: UInt64)? {
        guard let snap = snapshot else { return nil }
        return (snap.commandRevision, snap.document.generation)
    }

    @discardableResult
    func runCommand(_ name: String, params: [String: JSONValue] = [:], toastMessage: String? = nil, silentError: Bool = false) async -> CommandEnvelope? {
        // Strictly serialize commands so rapid clicks (e.g. palette -> bolt) always observe
        // the updated command_revision from the prior command before dispatching.
        let previous = commandQueueTail
        let ticket = Task<CommandEnvelope?, Never> { @MainActor in
            if let previous {
                await previous.value
            }
            return await self.executeCommandSerialized(name, params: params, toastMessage: toastMessage, silentError: silentError)
        }
        commandQueueTail = Task<Void, Never> { @MainActor in
            _ = await ticket.value
        }
        return await ticket.value
    }

    private func executeCommandSerialized(_ name: String, params: [String: JSONValue], toastMessage: String?, silentError: Bool) async -> CommandEnvelope? {
        guard !isDetached && !Task.isCancelled else { return nil }
        guard let client else {
            notify("Workbench is still connecting.", isError: true)
            return nil
        }

        busyCount += 1
        isBusy = true
        defer {
            busyCount = max(0, busyCount - 1)
            isBusy = busyCount > 0
        }

        if isViewingLocalIndustrialPCB {
            isViewingLocalIndustrialPCB = false
            optimizingIndustrialSignature = nil
            isOptimizingPCB = false
            forceAcceptNextBackendEnvelope = true
            await pollOnce(force: true)
        }
        let capability = catalog?.commands.first(where: { $0.id == name })
        let isMutation = capability?.mutation ?? true

        let observedGen = snapshot?.document.generation

        for attempt in 0..<2 {
            do {
                let env = try await client.sendCommand(
                    name,
                    params: params,
                    isMutation: isMutation,
                    expectedRevision: snapshot?.commandRevision,
                    expectedGeneration: snapshot?.document.generation
                )
                guard !isDetached && !Task.isCancelled else { return nil }
                if let scene = env.scene,
                   let nextSnap = env.snapshotResult ?? env.result.flatMap({
                       (try? JSONEncoder().encode($0)).flatMap { try? JSONDecoder().decode(WorkbenchSnapshot.self, from: $0) }
                   }) {
                    let synth = StateEnvelope(
                        state: nextSnap,
                        workspace: env.workspace ?? workspace,
                        agent: env.agent ?? agent,
                        instanceID: env.instanceID ?? instanceID,
                        sceneToken: env.sceneToken ?? sceneToken,
                        scene: scene,
                        sceneLive: nil
                    )
                    applyEnvelope(synth, forceFit: false)
                } else {
                    await pollOnce(force: true)
                }
                if let msg = toastMessage {
                    notify(msg, isError: false)
                }
                return env
            } catch let ELabClientError.commandError(code, _, _) where code == "conflict" && attempt == 0 {
                guard !isDetached && !Task.isCancelled else { return nil }
                // Refresh once and retry cleanly ONLY if the document generation is unchanged.
                await pollOnce(force: true)
                if let expectedGen = observedGen, snapshot?.document.generation == expectedGen {
                    continue
                }
                if !silentError && !isDetached {
                    notify("The circuit changed before this action could run. Please try again.", isError: true)
                }
                return nil
            } catch {
                guard !isDetached && !Task.isCancelled && !(error is CancellationError) else { return nil }
                if !silentError {
                    notify(error.localizedDescription, isError: true)
                }
                return nil
            }
        }
        return nil
    }

    // MARK: - Computed Helpers

    // MARK: - Memoized PCB Analysis Cache (eliminates redundant per-frame physics/DRC solves across 2D, 3D, Navigator & Inspector)

    struct PCBAnalysisSnapshot {
        let componentsByID: [String: ComponentModel]
        let netInfo: PhysicalNetInfo
        let ratsnest: [PCBRatsnestLine]
        let drcViolations: [PCBDrcViolation]
        let physicsReport: PCBPhysicsReport
    }

    var pcbAnalysis: PCBAnalysisSnapshot {
        let snap = snapshot
        let eRev = snap?.electricalRevision ?? 0
        let pausedFlag = (snap?.paused ?? true) ? 1 : 0
        let topoKey = "\(pcbLayoutRevision)|\(pcbLayout.circuitSignature)|\(snap?.document.generation ?? 0)|\(snap?.commandRevision ?? 0)|\(eRev)|\(snap?.components.count ?? 0)|\(snap?.wires.count ?? 0)|\(snap?.example?.info.id ?? "")|\(pausedFlag)"
        let now = ProcessInfo.processInfo.systemUptime
        if let cached = cachedPCBAnalysis, cached.key == topoKey {
            // While live simulation runs at ~15 Hz, throttle electrical-only thermal/EMI refreshes to ~3 Hz
            if pausedFlag == 1 || (now - lastPCBPhysicsRefreshTime) < 0.32 {
                return cached.value
            }
        }
        let compsByID = Dictionary((snap?.components ?? []).map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let netInfo = PhysicalNetlistHelper.buildNetInfo(from: snap)
        let ratsnest = PCBAutoLayoutEngine.computeRatsnest(layout: pcbLayout, snapshot: snap, precomputedNetInfo: netInfo)
        let drc = PCBDrcEngine.runDRC(layout: pcbLayout, snapshot: snap, precomputedNetInfo: netInfo, precomputedAirwires: ratsnest)
        let report = PCBPhysicsAnalyzer.analyze(layout: pcbLayout, snapshot: snap, precomputedNetInfo: netInfo, precomputedDRC: drc)
        let bundle = PCBAnalysisSnapshot(componentsByID: compsByID, netInfo: netInfo, ratsnest: ratsnest, drcViolations: drc, physicsReport: report)
        cachedPCBAnalysis = (topoKey, bundle)
        lastPCBPhysicsRefreshTime = ProcessInfo.processInfo.systemUptime
        return bundle
    }

    /// Lightweight cached component lookup table (avoids invoking full PCB DRC/physics in Breadboard or Schematic views).
    var componentsByID: [String: ComponentModel] {
        let snap = snapshot
        let key = "\(snap?.document.generation ?? 0)|\(snap?.commandRevision ?? 0)|\(snap?.components.count ?? 0)"
        if let cached = cachedComponentsByID, cached.key == key {
            return cached.value
        }
        let map = Dictionary((snap?.components ?? []).map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        cachedComponentsByID = (key, map)
        return map
    }

    var breadboardIssues: [BreadboardIssue] {
        let snap = snapshot
        let key = "\(breadboardLayoutRevision)|\(breadboardLayout.circuitSignature)|\(snap?.document.generation ?? 0)|\(snap?.commandRevision ?? 0)|\(snap?.components.count ?? 0)|\(snap?.wires.count ?? 0)"
        if let cached = cachedBreadboardIssues, cached.key == key {
            return cached.value
        }
        let issues = BreadboardWiringChecker.check(layout: breadboardLayout, snapshot: snap)
        cachedBreadboardIssues = (key, issues)
        return issues
    }

    /// Lightweight cached netlist info independent of full PCB DRC/physics (fast for Schematic Inspector).
    var netInfo: PhysicalNetInfo {
        let snap = snapshot
        let key = "\(snap?.document.generation ?? 0)|\(snap?.commandRevision ?? 0)|\(snap?.electricalRevision ?? 0)|\(snap?.components.count ?? 0)|\(snap?.wires.count ?? 0)"
        if let cached = cachedLightweightNetInfo, cached.key == key {
            return cached.value
        }
        let info = PhysicalNetlistHelper.buildNetInfo(from: snap)
        cachedLightweightNetInfo = (key, info)
        return info
    }

    var breadboardBuildPlan: BreadboardBuildPlan {
        let snap = snapshot
        let key = "\(breadboardLayoutRevision)|\(breadboardLayout.circuitSignature)|\(snap?.document.generation ?? 0)|\(snap?.commandRevision ?? 0)|\(snap?.components.count ?? 0)|\(snap?.wires.count ?? 0)"
        if let cached = cachedBreadboardBuildPlan, cached.key == key {
            return cached.value
        }
        let plan = BreadboardAutoBuilder.buildPlan(layout: breadboardLayout, snapshot: snap)
        cachedBreadboardBuildPlan = (key, plan)
        return plan
    }

    /// Full example catalog combining all ELab live-simulated examples and large-scale 6-layer industrial PCB references.
    var allExamples: [ExampleInfo] {
        (catalog?.examples ?? []) + IndustrialPCBExamples.industrialExamples
    }

    var totalExampleCount: Int {
        (catalog?.examples.count ?? 0) + IndustrialPCBExamples.industrialExamples.count
    }

    var activeScope: ScopeState? {
        if let rec = snapshot?.recording, rec.viewing {
            return rec.scope
        }
        return snapshot?.scope
    }

    var isViewingRecording: Bool {
        snapshot?.recording?.viewing == true
    }

    var documentTitle: String {
        if !workspace.name.isEmpty {
            return workspace.name
        }
        if let exampleTitle = snapshot?.example?.info.title, !exampleTitle.isEmpty {
            return exampleTitle
        }
        return "Untitled Circuit"
    }

    var isDirty: Bool {
        (snapshot?.document.dirty ?? false) || workspace.recovered
    }

    /// True when the active workspace is an empty, clean blank circuit (no components or wires).
    var isEmptyBlankCircuit: Bool {
        !isViewingLocalIndustrialPCB
            && !isDirty
            && (snapshot?.components.isEmpty ?? true)
            && (snapshot?.wires.isEmpty ?? true)
            && (workspace.projectID?.isEmpty ?? true)
    }

    var selectedComponent: ComponentModel? {
        guard let id = snapshot?.selected, !id.isEmpty else { return nil }
        return snapshot?.components.first(where: { $0.id == id })
    }

    var selectedScenePart: ScenePart? {
        guard let id = snapshot?.selected, !id.isEmpty else { return nil }
        return scene?.parts.first(where: { $0.id == id })
    }

    var selectedWire: WireModel? {
        guard let id = snapshot?.selected, !id.isEmpty else { return nil }
        return snapshot?.wires.first(where: { $0.id == id })
    }

    var sheetBreadcrumbs: [SheetModel] {
        guard let sheets = snapshot?.sheets, !sheets.isEmpty else {
            return [SheetModel(id: "", name: "Main", parent: nil, template: nil)]
        }
        let activeID = snapshot?.activeSheet ?? ""
        var chain: [SheetModel] = []
        var cursor = activeID
        var visited: Set<String> = []
        while !cursor.isEmpty, !visited.contains(cursor), let sheet = sheets.first(where: { $0.id == cursor }) {
            visited.insert(cursor)
            chain.append(sheet)
            cursor = sheet.parent ?? ""
        }
        chain.append(SheetModel(id: "", name: "Main", parent: nil, template: nil))
        return chain.reversed()
    }

    /// Resolves the hovered component ID from any panel (Schematic, Breadboard, PCB, or Scope trace hover).
    var effectiveHoveredComponentID: String? {
        if let probeComp = componentID(forProbeID: hoveredScopeProbeID), !probeComp.isEmpty {
            return probeComp
        }
        if let obj = hoveredCanvasObjectID, !obj.isEmpty {
            if snapshot?.components.contains(where: { $0.id == obj }) == true {
                return obj
            }
            if let wire = snapshot?.wires.first(where: { $0.id == obj }) {
                return String(wire.from.split(separator: ".").first ?? "")
            }
        }
        return nil
    }

    /// Reads live voltage and current telemetry for a PCB net from active simulation wires and net peaks.
    func liveNetTelemetry(netID: String, netInfo: PhysicalNetInfo) -> (voltageV: Double?, currentA: Double?) {
        var voltage: Double?
        var current: Double? = netInfo.netPeakCurrentA[netID]
        if let displayWires = snapshot?.display?.wires {
            for w in displayWires {
                let fromNet = w.from.flatMap { netInfo.terminalToNet[$0] }
                let toNet = w.to.flatMap { netInfo.terminalToNet[$0] }
                if fromNet == netID || toNet == netID {
                    if voltage == nil, let v = w.voltage, v.isFinite {
                        voltage = v
                    }
                    if let c = w.current, c.isFinite {
                        current = max(current ?? 0, abs(c))
                    }
                }
            }
        }
        if netID == netInfo.groundNetID && voltage == nil {
            voltage = 0.0
        }
        return (voltage, current)
    }

    /// Pins a component's voltage (and current, if available) directly to the Oscilloscope traces.
    func pinComponentToScope(_ componentID: String) {
        guard !componentID.isEmpty else { return }
        if isViewingLocalIndustrialPCB {
            notify("Live oscilloscope probing is available on live-simulated circuits.", isError: false)
            return
        }
        showInstruments = true
        instrumentTab = .scope
        let previous = commandQueueTail
        let task = Task<Void, Never> { @MainActor [weak self] in
            if let previous { await previous.value }
            guard let self, !self.isDetached else { return }
            let isRec = self.isViewingRecording
            let available = Set(((isRec ? self.snapshot?.recording?.scope.available : self.snapshot?.scope?.available) ?? []).map(\.id))
            var selected = (isRec ? self.snapshot?.recording?.scope.selected : self.snapshot?.scope?.selected) ?? []
            let candidates = ["v:\(componentID)", "i:\(componentID)", "i:\(componentID).collector", "i:\(componentID).drain"]
            var added: [String] = []
            for probe in candidates {
                guard available.contains(probe), !selected.contains(probe) else { continue }
                if selected.count >= 6 {
                    selected.removeFirst()
                }
                selected.append(probe)
                added.append(probe)
                if added.count >= 2 { break }
            }
            guard !added.isEmpty else {
                self.notify("\(componentID) is already pinned or has no scope probe")
                return
            }
            _ = await self.executeCommandSerialized(
                isRec ? "recording.probes.set" : "scope.probes.set",
                params: ["ids": .array(selected.map { .string($0) })],
                toastMessage: "Pinned \(componentID) to Oscilloscope",
                silentError: false
            )
        }
        commandQueueTail = task
    }

    // MARK: - Interactive Physical Hardware Controls (3D & Breadboard)

    static let interactiveHardwareKinds: Set<String> = [
        "switch", "spdt-switch", "button", "pushbutton", "bouncing-pushbutton", "potentiometer",
        "ldr", "photoresistor", "photodiode", "thermistor"
    ]

    var interactiveHardwareComponents: [ComponentModel] {
        (snapshot?.components ?? []).filter { Self.interactiveHardwareKinds.contains($0.kind) }
    }

    func toggleSwitch(_ id: String) {
        guard let comp = snapshot?.components.first(where: { $0.id == id }) else { return }
        let nextClosed = !(comp.switchClosed ?? false)
        if isViewingLocalIndustrialPCB {
            if let idx = snapshot?.components.firstIndex(where: { $0.id == id }) {
                snapshot?.components[idx].switchClosed = nextClosed
            }
            return
        }
        Task {
            await runCommand("switch.set", params: ["id": .string(id), "closed": .bool(nextClosed)])
        }
    }

    func pulseButton(_ id: String) {
        if isViewingLocalIndustrialPCB {
            notify("Pulsed \(id)")
            return
        }
        Task {
            await runCommand("button.click", params: ["id": .string(id)])
        }
    }

    func setPotentiometerWiper(_ id: String, position: Double) {
        let clamped = max(0.0, min(1.0, position))
        if isViewingLocalIndustrialPCB {
            if let idx = snapshot?.components.firstIndex(where: { $0.id == id }) {
                snapshot?.components[idx].wiperPosition = clamped
            }
            return
        }
        Task {
            await runCommand("potentiometer.wiper.set", params: [
                "id": .string(id),
                "position": .number(clamped)
            ], silentError: true)
        }
    }

    func setLightSensorLux(_ id: String, lux: Double) {
        if isViewingLocalIndustrialPCB { return }
        let kind = snapshot?.components.first(where: { $0.id == id })?.kind
        Task {
            if kind == "photodiode" {
                let clampedUW = max(0.0, min(1000.0, lux))
                await runCommand("photodiode.light.set", params: [
                    "id": .string(id),
                    "incident_light_uw": .number(clampedUW)
                ], silentError: true)
            } else {
                let clampedLux = max(0.0, min(10000.0, lux))
                await runCommand("sensor.light.set", params: [
                    "id": .string(id),
                    "illuminance_lux": .number(clampedLux)
                ], silentError: true)
            }
        }
    }

    func setThermistorTempC(_ id: String, tempC: Double) {
        let clamped = max(-40.0, min(125.0, tempC))
        if isViewingLocalIndustrialPCB { return }
        Task {
            await runCommand("sensor.temperature.set", params: [
                "id": .string(id),
                "temperature_c": .number(clamped)
            ], silentError: true)
        }
    }

    /// Returns live 7-segment lit flags (`[a, b, c, d, e, f, g]`) per `seven-segment` component ID.
    func sevenSegmentLitMap() -> [String: [Bool]] {
        var map: [String: [Bool]] = [:]
        for part in scene?.parts ?? [] where part.kind == "seven-segment" {
            if let lit = part.lit, !lit.isEmpty {
                map[part.id] = lit
            }
        }
        return map
    }

    /// Returns signed normalized motor speed (`-1.0...1.0`, positive = CW, negative = CCW) per `dc-motor` ID.
    func motorSpeedMap() -> [String: Double] {
        var speeds: [String: Double] = [:]
        let motors = (snapshot?.components ?? []).filter { $0.kind == "dc-motor" }
        guard !motors.isEmpty else { return speeds }

        for motor in motors {
            var signedV: Double?
            var signedI: Double?
            if let traces = snapshot?.scope?.traces {
                for tr in traces {
                    guard let last = tr.points.last?.value, last.isFinite else { continue }
                    if tr.probe.id == "v:\(motor.id)" { signedV = last }
                    if tr.probe.id == "i:\(motor.id)" { signedI = last }
                }
            }
            if signedV == nil || signedI == nil, let wires = snapshot?.display?.wires {
                for w in wires {
                    if w.from == "\(motor.id).positive" || w.to == "\(motor.id).positive" {
                        if signedI == nil, let c = w.current, c.isFinite { signedI = c }
                        if signedV == nil, let v = w.voltage, v.isFinite { signedV = v }
                    }
                }
            }
            if let i = signedI, abs(i) > 0.002 {
                let norm = max(-1.0, min(1.0, i / 0.25))
                speeds[motor.id] = norm
            } else if let v = signedV, abs(v) > 0.2 {
                let norm = max(-1.0, min(1.0, v / 9.0))
                speeds[motor.id] = norm
            } else {
                speeds[motor.id] = 0.0
            }
        }
        return speeds
    }

    /// Returns the component ID associated with a Scope probe ID (e.g. "v:C1" or "v:R1.1" -> "C1" / "R1").
    func componentID(forProbeID probeID: String?) -> String? {
        guard let probeID, !probeID.isEmpty else { return nil }
        let body: String
        if probeID.hasPrefix("v:") || probeID.hasPrefix("i:") {
            body = String(probeID.dropFirst(2))
        } else {
            body = probeID
        }
        return body.split(separator: ".").first.map(String.init)
    }

    /// Returns the trace accent color if a component or wire is currently hovered from the Scope.
    func hoveredScopeTraceIndex(forComponentID compID: String) -> Int? {
        guard let hoveredProbe = hoveredScopeProbeID,
              componentID(forProbeID: hoveredProbe) == compID,
              let traces = activeScope?.traces else { return nil }
        return traces.firstIndex(where: { $0.probe.id == hoveredProbe })
    }

    /// Returns whether a Scope trace corresponds to the currently hovered canvas object.
    func isTraceHighlightedByCanvasHover(_ probeID: String) -> Bool {
        guard let hoveredObj = hoveredCanvasObjectID, !hoveredObj.isEmpty else { return false }
        if componentID(forProbeID: probeID) == hoveredObj { return true }
        if let wire = snapshot?.wires.first(where: { $0.id == hoveredObj }) {
            let fromID = String(wire.from.split(separator: ".").first ?? "")
            let toID = String(wire.to.split(separator: ".").first ?? "")
            let probeComp = componentID(forProbeID: probeID)
            return probeComp == fromID || probeComp == toID
        }
        return false
    }

    /// Quick live reading summary (voltage / current) for a component from latest scope traces or wire display.
    func liveSummary(forPartID partID: String) -> (voltage: String?, current: String?) {
        var vStr: String?
        var iStr: String?
        if let traces = snapshot?.scope?.traces {
            for trace in traces {
                guard let last = trace.points.last?.value else { continue }
                if trace.probe.id == "v:\(partID)" {
                    vStr = EngineeringFormat.value(last, unit: "V")
                } else if trace.probe.id == "i:\(partID)" {
                    iStr = EngineeringFormat.value(last, unit: "A")
                }
            }
        }
        if vStr == nil || iStr == nil, let displayWires = snapshot?.display?.wires {
            for w in displayWires {
                let touches = (w.from?.hasPrefix("\(partID).") == true) || (w.to?.hasPrefix("\(partID).") == true)
                if touches {
                    if vStr == nil, let v = w.voltage {
                        vStr = EngineeringFormat.value(v, unit: "V")
                    }
                    if iStr == nil, let curr = w.current {
                        iStr = EngineeringFormat.value(curr, unit: "A")
                    }
                }
            }
        }
        return (vStr, iStr)
    }

    // MARK: - Convenience Actions

    func notify(_ message: String, isError: Bool = false) {
        let item = ToastNotification(message: message, isError: isError)
        toasts.append(item)
        let id = item.id
        let duration: UInt64 = isError ? 6_500_000_000 : 3_200_000_000
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: duration)
            await MainActor.run {
                self?.toasts.removeAll { $0.id == id }
            }
        }
    }

    func togglePlayPause() {
        guard let snap = snapshot else { return }
        if isViewingRecording, let rec = snap.recording {
            Task {
                if rec.playing {
                    await runCommand("recording.pause")
                } else {
                    await runCommand("recording.play", params: ["seconds_per_wall_second": .number(rec.speed)])
                }
            }
            return
        }
        guard !isViewingLocalIndustrialPCB else { return }
        Task {
            await runCommand(snap.paused ? "simulation.resume" : "simulation.pause")
        }
    }

    func stepSimulation() {
        guard !isViewingLocalIndustrialPCB else { return }
        if isViewingRecording {
            Task {
                await runCommand("recording.step", params: ["direction": .string("next")])
            }
            return
        }
        let stepS = max(1e-6, snapshot?.transientSettings?.stepSeconds ?? 0.001)
        Task {
            if snapshot?.paused == false {
                await runCommand("simulation.pause")
            }
            await runCommand("simulation.step", params: ["duration_s": .number(stepS)])
        }
    }

    func restartSimulation() {
        guard !isViewingLocalIndustrialPCB else { return }
        Task { await runCommand("simulation.restart") }
    }

    func toggleVoltageColor() {
        enqueueDisplayUpdate { prefs in
            var next = prefs
            next.voltageColor.toggle()
            return next
        }
    }

    func toggleCurrentFlow() {
        enqueueDisplayUpdate { prefs in
            var next = prefs
            let enable = !(prefs.currentCues && prefs.currentMotion)
            next.currentCues = enable
            next.currentMotion = enable
            return next
        }
    }

    func updateDisplayPreferences(voltageColor: Bool? = nil, currentCues: Bool? = nil, currentMotion: Bool? = nil) {
        enqueueDisplayUpdate { prefs in
            var next = prefs
            if let vc = voltageColor { next.voltageColor = vc }
            if let cc = currentCues {
                next.currentCues = cc
                if !cc { next.currentMotion = false }
            }
            if let cm = currentMotion {
                next.currentMotion = next.currentCues ? cm : false
            }
            return next
        }
    }

    private func enqueueDisplayUpdate(_ transform: @escaping (DisplayPreferences) -> DisplayPreferences) {
        let previous = commandQueueTail
        let ticket = Task<CommandEnvelope?, Never> { @MainActor in
            if let previous { await previous.value }
            let base = self.snapshot?.display?.preferences ?? DisplayPreferences(
                voltageColor: false, voltageRange: 5, currentCues: false, currentMotion: false, reducedMotion: false, direction: "conventional"
            )
            let next = transform(base)
            return await self.executeCommandSerialized("display.preferences.set", params: [
                "voltage_color": .bool(next.voltageColor),
                "voltage_range_v": .number(next.voltageRange),
                "current_cues": .bool(next.currentCues),
                "current_motion": .bool(next.currentMotion),
                "reduced_motion": .bool(next.reducedMotion),
                "direction": .string(next.direction)
            ], toastMessage: nil, silentError: false)
        }
        commandQueueTail = Task<Void, Never> { @MainActor in
            _ = await ticket.value
        }
    }

    func fitSampling() {
        Task { await runCommand("simulation.sampling.fit", toastMessage: "Sampling fitted to circuit waveforms") }
    }

    func undo() {
        guard !isViewingLocalIndustrialPCB else { undoPCB(); return }
        Task { await runCommand("edit.undo") }
    }

    func redo() {
        guard !isViewingLocalIndustrialPCB else { redoPCB(); return }
        Task { await runCommand("edit.redo") }
    }

    func selectObject(_ id: String) {
        if id.isEmpty {
            selectedIDs.removeAll()
        } else {
            selectedIDs = [id]
        }
        if isViewingLocalIndustrialPCB {
            snapshot?.selected = id.isEmpty ? nil : id
            return
        }
        Task {
            await runCommand("component.select", params: ["id": .string(id)], silentError: true)
        }
    }

    func rotateSelected() {
        guard !isViewingLocalIndustrialPCB else {
            if let id = snapshot?.selected, !id.isEmpty { rotatePCBPart(componentID: id) }
            return
        }
        if case .place = activeTool {
            placementRotation = (placementRotation + 90) % 360
            return
        }
        guard let id = snapshot?.selected, !id.isEmpty else { return }
        Task {
            await runCommand("component.rotate", params: ["id": .string(id)])
        }
    }

    func duplicateSelected() {
        guard !isViewingLocalIndustrialPCB else { return }
        let targets = selectedIDs.isEmpty ? (snapshot?.selected.map { [$0] } ?? []) : Array(selectedIDs)
        guard !targets.isEmpty else { return }
        Task {
            if targets.count == 1, let id = targets.first {
                await runCommand("component.duplicate", params: ["id": .string(id)])
            } else {
                for id in targets {
                    await runCommand("component.duplicate", params: ["id": .string(id)])
                }
            }
        }
    }

    func deleteSelected() {
        guard !isViewingLocalIndustrialPCB else { return }
        let targets = selectedIDs.isEmpty ? (snapshot?.selected.map { [$0] } ?? []) : Array(selectedIDs)
        guard !targets.isEmpty else { return }
        Task {
            for id in targets {
                await runCommand("object.delete", params: ["id": .string(id)])
            }
            selectedIDs.removeAll()
        }
    }

    func nudgeSelected(dx: Double, dy: Double) {
        guard let part = selectedScenePart else { return }
        let nextX = (part.position.x + dx).rounded()
        let nextY = (part.position.y + dy).rounded()
        Task {
            await runCommand("component.move", params: [
                "id": .string(part.id),
                "position": .object(["x": .number(nextX), "y": .number(nextY)])
            ])
        }
    }

    func moveParts(_ moves: [(id: String, to: ELabPoint)]) {
        guard !moves.isEmpty else { return }
        if moves.count > 1, let first = moves.first,
           let orig = scene?.parts.first(where: { $0.id == first.id })?.position {
            let dx = ((first.to.x - orig.x) / 10.0).rounded() * 10.0
            let dy = ((first.to.y - orig.y) / 10.0).rounded() * 10.0
            if dx != 0 || dy != 0 {
                let ids = moves.map(\.id)
                Task {
                    let res = await runCommand("selection.move", params: [
                        "ids": .array(ids.map { .string($0) }),
                        "offset": .object(["x": .number(dx), "y": .number(dy)])
                    ], silentError: true)
                    if res == nil {
                        for move in moves {
                            await runCommand("component.move", params: [
                                "id": .string(move.id),
                                "position": .object(["x": .number(move.to.x), "y": .number(move.to.y)])
                            ])
                        }
                    }
                }
                return
            }
        }
        Task {
            for move in moves {
                await runCommand("component.move", params: [
                    "id": .string(move.id),
                    "position": .object(["x": .number(move.to.x), "y": .number(move.to.y)])
                ])
            }
        }
    }

    func placePart(kind: String, at point: ELabPoint, ignoreArmedRealPart: Bool = false) {
        if kind.hasPrefix("realpart:") {
            let partID = String(kind.dropFirst("realpart:".count))
            if let rp = PartsBinStore.shared.part(id: partID) {
                Task { _ = await placeRealPart(rp, at: point) }
                return
            }
        }
        if !ignoreArmedRealPart, let armed = armedRealPart, armed.compatibleKinds.contains(kind) {
            Task { _ = await placeRealPart(armed, at: point) }
            return
        }
        let snappedX = (point.x / 10.0).rounded() * 10.0
        let snappedY = (point.y / 10.0).rounded() * 10.0
        let params: [String: JSONValue] = [
            "kind": .string(kind),
            "position": .object(["x": .number(snappedX), "y": .number(snappedY)])
        ]
        let turns = (placementRotation / 90) % 4
        Task {
            let placed = await runCommand("component.place", params: params)
            if placed != nil && turns > 0, let newID = snapshot?.selected, !newID.isEmpty {
                for _ in 0..<turns {
                    await runCommand("component.rotate", params: ["id": .string(newID)], silentError: true)
                }
            }
        }
    }

    /// Places a real SMD/THT part directly onto the schematic, sets its fixed value, assigns its MPN/footprint/pinout,
    /// and syncs its live ELab solver parameters in one atomic step.
    @discardableResult
    func placeRealPart(_ part: RealPartSpec, at point: ELabPoint) async -> String? {
        guard let kind = part.compatibleKinds.first else { return nil }
        let beforeIDs = Set(snapshot?.components.map(\.id) ?? [])
        let snappedX = (point.x / 10.0).rounded() * 10.0
        let snappedY = (point.y / 10.0).rounded() * 10.0
        let params: [String: JSONValue] = [
            "kind": .string(kind),
            "position": .object(["x": .number(snappedX), "y": .number(snappedY)])
        ]
        let turns = (placementRotation / 90) % 4
        let placed = await runCommand("component.place", params: params)
        guard placed != nil else { return nil }

        let newID: String? = {
            if let sel = snapshot?.selected, !sel.isEmpty, !beforeIDs.contains(sel) { return sel }
            return snapshot?.components.first(where: { !beforeIDs.contains($0.id) })?.id ?? snapshot?.selected
        }()
        guard let cid = newID, !cid.isEmpty else { return nil }

        if turns > 0 {
            for _ in 0..<turns {
                _ = await runCommand("component.rotate", params: ["id": .string(cid)], silentError: true)
            }
        }
        await assignRealPart(part, toComponentID: cid, syncSolver: true)
        return cid
    }

    /// Synthesizes a complete working schematic directly from a `CircuitDesignBlueprint`, configures sources/timing,
    /// connects all wires, optionally attaches matched real parts from My Parts Bin, pins Scope probes, and starts live simulation.
    @discardableResult
    func buildCircuitFromBlueprint(
        _ blueprint: CircuitDesignBlueprint,
        params: CircuitWizardParameters? = nil,
        assignRealParts: Bool = true,
        destination: WizardLaunchDestination = .schematicScope
    ) async -> Bool {
        guard isConnected else { return false }
        isBuildingFromWizard = true
        defer { isBuildingFromWizard = false }
        if isViewingLocalIndustrialPCB {
            isViewingLocalIndustrialPCB = false
            forceAcceptNextBackendEnvelope = true
        }
        canvasMode = .schematic
        activeTool = .select
        wireStartPin = nil
        armedRealPart = nil

        let cleared = await runCommand(
            "project.clear",
            params: ["discard_changes": .bool(true)],
            toastMessage: nil,
            silentError: false
        )
        guard cleared != nil else { return false }

        let posix = Locale(identifier: "en_US_POSIX")
        func fmtNum(_ v: Double, unit: String = "") -> String {
            let s = String(format: "%.6g", locale: posix, v)
            return unit.isEmpty ? s : "\(s) \(unit)"
        }

        // 1. Place all synthesized components letting ELab assign session-unique IDs (avoids `s.usedIDs` collisions after project.clear!)
        var idMap: [String: String] = [:]
        for part in blueprint.parts {
            let beforeIDs = Set(snapshot?.components.map(\.id) ?? [])
            var placeParams: [String: JSONValue] = [
                "kind": .string(part.kind),
                "position": .object([
                    "x": .number((part.position.x / 10.0).rounded() * 10.0),
                    "y": .number((part.position.y / 10.0).rounded() * 10.0)
                ])
            ]
            if let val = part.valueString, !val.isEmpty {
                placeParams["value"] = .string(val)
            }
            let res = await runCommand("component.place", params: placeParams, silentError: false)
            guard res != nil else { return false }

            let actualID: String? = {
                if let sel = snapshot?.selected, !sel.isEmpty, !beforeIDs.contains(sel) { return sel }
                return snapshot?.components.first(where: { !beforeIDs.contains($0.id) })?.id ?? snapshot?.selected
            }()
            guard let cid = actualID, !cid.isEmpty else { return false }
            idMap[part.id] = cid

            let turns = ((part.rotationDeg / 90) % 4 + 4) % 4
            if turns > 0 {
                for _ in 0..<turns {
                    _ = await runCommand("component.rotate", params: ["id": .string(cid)], silentError: true)
                }
            }
            if let closed = part.switchClosed {
                _ = await runCommand("switch.set", params: ["id": .string(cid), "closed": .bool(closed)], silentError: true)
            }
            if let wiper = part.wiperPosition {
                _ = await runCommand("potentiometer.wiper.set", params: [
                    "id": .string(cid),
                    "position": .number(min(1.0, max(0.0, wiper)))
                ], silentError: true)
            }
            if let lightUW = part.photodiodeLightUW {
                _ = await runCommand("photodiode.light.set", params: [
                    "id": .string(cid),
                    "incident_light_uw": .number(max(0.0, lightUW))
                ], silentError: true)
            }
        }

        func remapTerminal(_ ref: String) -> String {
            let parts = ref.split(separator: ".", maxSplits: 1).map(String.init)
            guard parts.count == 2, let mapped = idMap[parts[0]] else { return ref }
            return "\(mapped).\(parts[1])"
        }

        func remapProbe(_ probe: String) -> String {
            let comps = probe.split(separator: ":", maxSplits: 1).map(String.init)
            guard comps.count == 2 else { return probe }
            let prefix = comps[0]
            let body = comps[1]
            let sub = body.split(separator: ".", maxSplits: 1).map(String.init)
            guard let first = sub.first, let mapped = idMap[first] else { return probe }
            if sub.count == 2 {
                return "\(prefix):\(mapped).\(sub[1])"
            }
            return "\(prefix):\(mapped)"
        }

        // 2. Connect all wires using remapped actual IDs
        for wire in blueprint.wires {
            let res = await runCommand(
                "wire.connect",
                params: [
                    "from": .string(remapTerminal(wire.from)),
                    "to": .string(remapTerminal(wire.to))
                ],
                silentError: false
            )
            guard res != nil else { return false }
        }

        // 3. Configure transient step BEFORE setting pulse/sine waveforms so high-frequency pulses validate cleanly
        if let hint = blueprint.transientHint {
            let baseTS = snapshot?.transientSettings
            _ = await runCommand("simulation.transient.set", params: [
                "step_s": .number(hint.stepS),
                "high_s": .number(max(hint.stepS * 4.0, baseTS?.highSeconds ?? 0.05)),
                "low_s": .number(max(hint.stepS * 4.0, baseTS?.lowSeconds ?? 0.05)),
                "initial_voltage_v": .number(baseTS?.initialVoltage ?? 0.0),
                "seconds_per_wall_second": .number(hint.speedSecPerWallSec)
            ], silentError: true)
        }

        // 4. Configure live AC sine & pulse waveforms
        for part in blueprint.parts {
            guard let cid = idMap[part.id] else { continue }
            if let sine = part.sineConfig {
                _ = await runCommand("source.sine.set", params: [
                    "id": .string(cid),
                    "waveform": .object([
                        "amplitude_v": .string(fmtNum(sine.ampV, unit: "V")),
                        "offset_v": .string(fmtNum(sine.offsetV, unit: "V")),
                        "frequency_hz": .string(fmtNum(sine.freqHz, unit: "Hz")),
                        "phase_degrees": .string("0")
                    ])
                ], silentError: true)
            }
            if let pulse = part.pulseConfig {
                let dur = FunctionGeneratorEngine.pulseDurations(frequencyHz: pulse.freqHz, dutyPercent: pulse.dutyPct)
                let curStep = snapshot?.transientSettings?.stepSeconds ?? 0.001
                let minEdge = min(dur.highS, dur.lowS)
                if minEdge < curStep {
                    let step = max(1e-6, minEdge / 10.0)
                    _ = await runCommand("simulation.transient.set", params: [
                        "step_s": .number(step),
                        "high_s": .number(max(step, dur.highS)),
                        "low_s": .number(max(step, dur.lowS)),
                        "initial_voltage_v": .number(0.0),
                        "seconds_per_wall_second": .number(min(1.0, (dur.highS + dur.lowS) * 3.0))
                    ], silentError: true)
                }
                _ = await runCommand("simulation.pulse.timing.set", params: [
                    "id": .string(cid),
                    "frequency_hz": .string(fmtNum(pulse.freqHz, unit: "Hz")),
                    "duty_percent": .string(String(format: "%.1f", locale: posix, pulse.dutyPct))
                ], silentError: true)
            }
        }

        // 5. Attach matched real parts (never overwriting a passive whose synthesized E24 value differs >3% from catalog fixedValue!)
        if assignRealParts {
            for part in blueprint.parts {
                guard let cid = idMap[part.id], let rp = part.matchedRealPart else { continue }
                if let fixedV = rp.fixedValue, let synthV = part.numericValue, synthV > 0 {
                    if abs(fixedV - synthV) / synthV > 0.03 {
                        continue
                    }
                }
                await assignRealPart(rp, toComponentID: cid, syncSolver: true)
            }
        }

        // 6. Pin curated Scope probes & restart live simulation
        let availableProbes = Set((snapshot?.scope?.available ?? []).map(\.id))
        var chosenProbes = blueprint.recommendedProbes.map(remapProbe).filter { availableProbes.contains($0) }
        if chosenProbes.isEmpty {
            chosenProbes = Array((snapshot?.scope?.available ?? []).prefix(3).map(\.id))
        }
        if !chosenProbes.isEmpty {
            _ = await runCommand("scope.probes.set", params: ["ids": .array(chosenProbes.prefix(6).map { .string($0) })], silentError: true)
        }

        _ = await runCommand("component.select", params: ["id": .string("")], silentError: true)
        _ = await runCommand("simulation.restart", params: [:], silentError: true)
        if snapshot?.paused == true {
            _ = await runCommand("simulation.resume", params: [:], silentError: true)
        }

        lastWizardSession = WizardSessionContext(
            goal: blueprint.goal,
            params: params ?? CircuitWizardParameters(),
            blueprintTitle: blueprint.title,
            nextStepTip: blueprint.nextStepTip
        )
        showWizardBanner = true

        switch destination {
        case .schematicScope:
            setPrimaryCanvasMode(.schematic)
            showInstruments = true
            instrumentTab = .scope
            fitRequestCounter += 1
            notify("Built \(blueprint.title) — \(blueprint.nextStepTip)")
        case .breadboardBuild:
            setPrimaryCanvasMode(.breadboard)
            autoBuildBreadboard()
            breadboardGuideMode = true
            notify("Built \(blueprint.title) on Breadboard — follow the guided wiring steps!")
        case .pcbAutoLayout:
            setPrimaryCanvasMode(.pcb)
            autoOptimizePCB(strategy: .balanced)
            notify("Built & auto-routed PCB for \(blueprint.title)")
        }
        return true
    }

    func connectWire(from: String, to: String) {
        guard from != to else { return }
        wireStartPin = nil
        Task {
            await runCommand("wire.connect", params: [
                "from": .string(from),
                "to": .string(to)
            ])
        }
    }

    func toggleProbe(_ probeID: String) {
        guard !isViewingLocalIndustrialPCB else { return }
        let previous = commandQueueTail
        let ticket = Task<CommandEnvelope?, Never> { @MainActor [weak self] in
            if let previous { await previous.value }
            guard let self, !self.isDetached && !Task.isCancelled else { return nil }
            if self.isViewingRecording {
                var selected = self.snapshot?.recording?.scope.selected ?? []
                if let idx = selected.firstIndex(of: probeID) {
                    selected.remove(at: idx)
                } else {
                    selected.append(probeID)
                }
                return await self.executeCommandSerialized(
                    "recording.probes.set",
                    params: ["ids": .array(selected.map { .string($0) })],
                    toastMessage: nil,
                    silentError: false
                )
            } else {
                var selected = self.snapshot?.scope?.selected ?? []
                if let idx = selected.firstIndex(of: probeID) {
                    selected.remove(at: idx)
                } else {
                    selected.append(probeID)
                }
                return await self.executeCommandSerialized(
                    "scope.probes.set",
                    params: ["ids": .array(selected.map { .string($0) })],
                    toastMessage: nil,
                    silentError: false
                )
            }
        }
        commandQueueTail = Task<Void, Never> { @MainActor in
            _ = await ticket.value
        }
    }

    func jumpToTarget(_ reference: String) {
        guard let snap = snapshot else { return }
        let objID = String(reference.split(separator: ".").first ?? Substring(reference))
        var targetID = objID
        var targetSheet = ""

        if let comp = snap.components.first(where: { $0.id == objID }) {
            targetSheet = comp.sheet ?? ""
            if let owner = snap.components.first(where: { $0.block?.members?.contains(comp.id) == true && $0.block?.expanded != true }) {
                targetID = owner.id
            }
        } else if let wire = snap.wires.first(where: { $0.id == objID }) {
            let fromID = String(wire.from.split(separator: ".").first ?? "")
            if let comp = snap.components.first(where: { $0.id == fromID }) {
                targetSheet = comp.sheet ?? ""
            }
        }

        Task {
            if targetSheet != (snap.activeSheet ?? "") {
                suppressNextSheetAutoFit = true
                await runCommand("sheet.open", params: ["id": .string(targetSheet)])
            }
            selectObject(targetID)
            if let part = scene?.parts.first(where: { $0.id == targetID }) {
                if let pin = part.pins.first(where: { $0.ref == reference }) {
                    focusTargetPoint = ELabPoint(x: pin.x, y: pin.y)
                } else {
                    focusTargetPoint = part.position
                }
            } else if let wire = scene?.wires.first(where: { $0.id == targetID }), !wire.points.isEmpty {
                let mid = wire.points[wire.points.count / 2]
                if wire.points.count == 2 {
                    focusTargetPoint = ELabPoint(x: (wire.points[0].x + wire.points[1].x) * 0.5,
                                                 y: (wire.points[0].y + wire.points[1].y) * 0.5)
                } else {
                    focusTargetPoint = mid
                }
            }
        }
    }

    func runInlineTroubleshootTrial() async throws -> TroubleshootResponse {
        guard let client, let guards = currentGuards else {
            throw ELabClientError.serverError(status: 0, message: "Workbench is still connecting.")
        }
        let terminals = (snapshot?.components ?? []).flatMap { comp in
            comp.terminals.map { "\(comp.id).\($0)" }
        }
        let red = terminals.first ?? ""
        let black = terminals.count > 1 ? terminals[1] : red
        return try await client.troubleshoot(
            red: red,
            black: black,
            trial: true,
            revision: guards.revision,
            generation: guards.generation
        )
    }

    // MARK: - New Circuit / Examples / Projects / Files

    func guardedReplace(title: String, message: String, perform: @escaping () async -> Void) {
        if isDirty {
            pendingDiscardPrompt = (title, message, perform)
        } else {
            Task { await perform() }
        }
    }

    func newBlankCircuit() {
        guardedReplace(
            title: "Start a new blank circuit?",
            message: "Your current circuit has unsaved changes. A recovery copy is kept automatically, or you can save first."
        ) { [weak self] in
            await self?.runCommand("project.clear", params: ["discard_changes": .bool(true)], toastMessage: "New blank circuit ready")
        }
    }

    func loadExample(_ exampleID: String, title: String? = nil) {
        if IndustrialPCBExamples.isIndustrialExample(exampleID) {
            guardedReplace(
                title: "Open industrial PCB reference?",
                message: "Your current circuit has unsaved changes. It will remain archived in Recovery History before opening this 6-layer PCB reference."
            ) { [weak self] in
                await MainActor.run {
                    self?.loadIndustrialExampleNow(exampleID)
                }
            }
            return
        }
        guardedReplace(
            title: "Open example circuit?",
            message: "Your current circuit has unsaved changes. A recovery copy will be archived before loading this example."
        ) { [weak self] in
            // Let executeCommandSerialized perform atomic Industrial PCB exit + pollOnce(force: true)
            await self?.runCommand("example.load", params: ["id": .string(exampleID), "discard_changes": .bool(true)], toastMessage: title.map { "Loaded \($0)" })
        }
    }

    /// Loads one of the large-scale 6-layer industrial PCB reference systems (52, 84, or 121 parts)
    /// directly into Schematic, Breadboard, PCB, and 3D X-Ray views without hitting the live solver cap.
    func loadIndustrialExampleNow(_ exampleID: String, synchronousPCB: Bool = false) {
        guard let base = snapshot,
              let exInfo = IndustrialPCBExamples.info(for: exampleID),
              let nextSnap = IndustrialPCBExamples.buildSnapshot(id: exampleID, base: base),
              let nextScene = IndustrialPCBExamples.buildScene(id: exampleID, symbols: catalog?.symbols ?? [:]) else {
            notify("Industrial PCB reference “\(exampleID)” could not be constructed.", isError: true)
            return
        }

        stopAudioPlayback()
        isViewingLocalIndustrialPCB = true
        activeLesson = nil
        selectedIDs.removeAll()
        workspace = WorkspaceInfo(name: exInfo.title)
        scene = nextScene
        snapshot = nextSnap
        fitRequestCounter += 1

        let sig = PhysicalNetlistHelper.circuitSignature(for: nextSnap)
        let key = layoutStorageKey
        let dataDir = engineManager.dataDirectory
        let strategy = pcbLayoutStrategy

        // Fast path: already cached for current Engine version
        if let saved = PhysicalLayoutStorage.load(key: key, dataDirectory: dataDir),
           saved.breadboard.circuitSignature == sig,
           saved.pcb.circuitSignature == sig,
           (saved.pcb.isUserCustomized || saved.pcb.engineVersion >= PCBLayout.currentEngineVersion) {
            breadboardLayout = saved.breadboard
            pcbLayout = saved.pcb
            optimizingIndustrialSignature = nil
            isOptimizingPCB = false
            clearPCBUndoHistory()
            notify("Loaded \(exInfo.title) — 6-Layer PCB ready")
            return
        }

        // Build breadboard and fast initial PCB placement immediately so BOTH 2D PCB and 3D View
        // instantaneously show the real board outline and all 52/84/121 components while routing runs.
        breadboardLayout = BreadboardAutoBuilder.autoBuild(from: nextSnap)
        clearPCBUndoHistory()

        if synchronousPCB {
            pcbLayout = PCBAutoLayoutEngine.autoOptimize(from: nextSnap, existing: nil, strategy: strategy)
            optimizingIndustrialSignature = nil
            isOptimizingPCB = false
            savePhysicalLayouts()
            notify("Loaded \(exInfo.title) — 6-Layer PCB ready")
            return
        }

        // Populate immediate placed board so 2D & 3D views never show a stale/empty board
        // Do NOT increment busyCount here so switching to another live circuit isn't blocked from polling
        pcbLayout = PCBAutoLayoutEngine.autoPlace(from: nextSnap, existing: nil, strategy: strategy)
        optimizingIndustrialSignature = sig
        isOptimizingPCB = true
        notify("Loaded \(exInfo.title) — routing 6-Layer PCB in background…")

        // Use a dedicated Foundation.Thread with a 4 MB stack for large multi-layer portfolio optimization
        final class ThreadBox: @unchecked Sendable {
            let snap: WorkbenchSnapshot
            let strategy: PCBLayoutStrategy
            let sig: String
            let exampleID: String
            let title: String
            let key: String
            let dataDir: URL
            weak var store: WorkbenchStore?
            init(snap: WorkbenchSnapshot, strategy: PCBLayoutStrategy, sig: String, exampleID: String, title: String, key: String, dataDir: URL, store: WorkbenchStore) {
                self.snap = snap; self.strategy = strategy; self.sig = sig; self.exampleID = exampleID
                self.title = title; self.key = key; self.dataDir = dataDir; self.store = store
            }
        }
        let box = ThreadBox(snap: nextSnap, strategy: strategy, sig: sig, exampleID: exampleID, title: exInfo.title, key: key, dataDir: dataDir, store: self)
        let worker = Thread {
            let optimized = PCBAutoLayoutEngine.autoOptimize(from: box.snap, existing: nil, strategy: box.strategy)
            let report = PCBPhysicsAnalyzer.analyze(layout: optimized, snapshot: box.snap)
            Task { @MainActor in
                guard let store = box.store, !store.isDetached else { return }
                if store.optimizingIndustrialSignature == box.sig {
                    store.optimizingIndustrialSignature = nil
                    store.isOptimizingPCB = false
                }
                guard store.isViewingLocalIndustrialPCB, store.snapshot?.example?.info.id == box.exampleID else { return }
                store.pcbLayout = optimized
                store.savePhysicalLayouts()
                store.clearPCBUndoHistory()
                store.notify("\(box.title) PCB ready: \(report.overallScore)/100 (\(optimized.placements.count) parts, \(optimized.traces.count) traces)")
            }
        }
        worker.stackSize = 4 * 1024 * 1024
        worker.start()
    }

    func startLearningActivity(_ activity: LearningActivity) {
        activeModal = nil
        guardedReplace(
            title: "Start guided activity?",
            message: "Opening “\(activity.title)” will load its example circuit. Your current circuit will be archived in Recovery History."
        ) { [weak self] in
            guard let self else { return }
            let result = await self.runCommand("example.load", params: ["id": .string(activity.exampleID), "discard_changes": .bool(true)])
            if result != nil {
                self.activeLesson = activity
                self.activeLessonStep = 0
            }
        }
    }

    func refreshProjects() async {
        guard let client else { return }
        do {
            let reply = try await client.listProjects()
            self.projectsList = reply.projects
            self.historyList = reply.history
        } catch {
            // Non-fatal
        }
    }

    func saveCurrentProject() {
        if let id = workspace.projectID, !id.isEmpty, !workspace.name.isEmpty {
            Task { await performProjectSave(name: workspace.name, existingID: id) }
        } else {
            activeModal = .saveProject(isCopy: false)
        }
    }

    /// Serializes project/file/import/export operations onto `commandQueueTail` while bracketing `isBusy`,
    /// preventing races with live 15 Hz polls or concurrent commands and syncing out of Industrial PCB mode first.
    @discardableResult
    private func enqueueSerializedOperation<T>(
        exitIndustrialPCB: Bool = false,
        defaultValue: T,
        _ body: @escaping @MainActor (ELabClient) async -> T
    ) async -> T {
        let previous = commandQueueTail
        let ticket = Task<T, Never> { @MainActor [weak self] in
            if let previous { await previous.value }
            guard let self, !self.isDetached && !Task.isCancelled, let client = self.client else { return defaultValue }
            self.busyCount += 1
            self.isBusy = true
            defer {
                self.busyCount = max(0, self.busyCount - 1)
                self.isBusy = self.busyCount > 0
            }
            if exitIndustrialPCB && self.isViewingLocalIndustrialPCB {
                self.isViewingLocalIndustrialPCB = false
                self.optimizingIndustrialSignature = nil
                self.isOptimizingPCB = false
                self.forceAcceptNextBackendEnvelope = true
                await self.pollOnce(force: true)
            }
            guard !self.isDetached && !Task.isCancelled else { return defaultValue }
            return await body(client)
        }
        commandQueueTail = Task<Void, Never> { @MainActor in
            _ = await ticket.value
        }
        return await ticket.value
    }

    @discardableResult
    func performProjectSave(name: String, existingID: String?) async -> Bool {
        if isViewingLocalIndustrialPCB {
            notify("Industrial PCB references are read-only; export Gerbers, BOM, or Shop Drawings instead.", isError: false)
            return false
        }
        return await enqueueSerializedOperation(exitIndustrialPCB: false, defaultValue: false) { client in
            guard let guards = self.currentGuards else { return false }
            do {
                let env = try await client.projectAction(
                    action: "save",
                    id: existingID,
                    name: name,
                    revision: guards.revision,
                    generation: guards.generation
                )
                guard !self.isDetached else { return false }
                self.applyEnvelope(env, forceFit: false)
                self.savePhysicalLayouts()
                await self.refreshProjects()
                if let savedID = env.workspace?.projectID ?? existingID {
                    RecentCircuitsStore.shared.recordLibraryProject(id: savedID, name: name)
                }
                self.notify("Saved “\(name)”")
                return true
            } catch {
                if !self.isDetached && !(error is CancellationError) {
                    self.notify(error.localizedDescription, isError: true)
                }
                return false
            }
        }
    }

    func openSavedProject(_ entry: ProjectEntry, isRecovery: Bool = false) {
        guardedReplace(
            title: isRecovery ? "Recover circuit copy?" : "Open “\(entry.name)”?",
            message: "Your current circuit has unsaved changes. It will be archived in Recovery History before opening."
        ) { [weak self] in
            guard let self else { return }
            await self.enqueueSerializedOperation(exitIndustrialPCB: true, defaultValue: ()) { client in
                guard let guards = self.currentGuards else { return }
                do {
                    let env = try await client.projectAction(
                        action: isRecovery ? "recover" : "open",
                        id: entry.id,
                        discard: true,
                        checkpoint: entry.checkpoint ?? false,
                        sha256: entry.sha256,
                        revision: guards.revision,
                        generation: guards.generation
                    )
                    guard !self.isDetached else { return }
                    self.applyEnvelope(env, forceFit: true)
                    await self.refreshProjects()
                    self.activeModal = nil
                    if !isRecovery {
                        RecentCircuitsStore.shared.recordLibraryProject(id: entry.id, name: entry.name)
                    }
                    self.notify(isRecovery ? "Recovered copy of “\(entry.name)”" : "Opened “\(entry.name)”")
                } catch {
                    if !self.isDetached && !(error is CancellationError) {
                        self.notify(error.localizedDescription, isError: true)
                    }
                }
            }
        }
    }

    func setProjectTrashed(_ entry: ProjectEntry, trashed: Bool) async {
        await enqueueSerializedOperation(exitIndustrialPCB: false, defaultValue: ()) { client in
            guard let guards = self.currentGuards else { return }
            do {
                let env = try await client.projectAction(
                    action: trashed ? "trash" : "untrash",
                    id: entry.id,
                    revision: guards.revision,
                    generation: guards.generation
                )
                guard !self.isDetached else { return }
                if !self.isViewingLocalIndustrialPCB {
                    self.applyEnvelope(env, forceFit: false)
                }
                await self.refreshProjects()
                self.notify(trashed ? "Moved “\(entry.name)” to Trash" : "Restored “\(entry.name)”")
            } catch {
                if !self.isDetached && !(error is CancellationError) {
                    self.notify(error.localizedDescription, isError: true)
                }
            }
        }
    }

    // MARK: - Native macOS File Panels & Printing

    func openElabFilePanel() {
        let panel = NSOpenPanel()
        panel.title = "Open ELab Project"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var types: [UTType] = [.json]
        if let elabType = UTType(filenameExtension: "elab") {
            types.insert(elabType, at: 0)
        }
        panel.allowedContentTypes = types

        guard panel.runModal() == .OK, let url = panel.url else { return }
        openElabFile(at: url)
    }

    func openElabFile(at url: URL) {
        guardedReplace(
            title: "Open \(url.lastPathComponent)?",
            message: "Your current circuit has unsaved changes. A recovery copy will be archived before importing."
        ) { [weak self] in
            guard let self else { return }
            await self.enqueueSerializedOperation(exitIndustrialPCB: true, defaultValue: ()) { client in
                guard let guards = self.currentGuards else { return }
                do {
                    let data = try await Task.detached(priority: .userInitiated) {
                        try Data(contentsOf: url)
                    }.value
                    _ = try await client.uploadProject(
                        data: data,
                        name: url.lastPathComponent,
                        discard: true,
                        revision: guards.revision,
                        generation: guards.generation
                    )
                    guard !self.isDetached else { return }
                    await self.pollOnce(force: true)
                    self.fitRequestCounter += 1
                    RecentCircuitsStore.shared.recordFile(url: url)
                    self.notify("Opened \(url.lastPathComponent)")
                } catch {
                    if !self.isDetached && !(error is CancellationError) {
                        self.notify(error.localizedDescription, isError: true)
                    }
                }
            }
        }
    }

    func openRecentItem(_ item: RecentCircuitItem) {
        switch item.kind {
        case .file:
            if let path = item.filePath {
                let url = URL(fileURLWithPath: path)
                if FileManager.default.fileExists(atPath: url.path) {
                    openElabFile(at: url)
                } else {
                    notify("File “\(item.title)” could not be found.", isError: true)
                }
            }
        case .libraryProject:
            guard let id = item.projectID else { return }
            if let entry = projectsList.first(where: { $0.id == id }) {
                openSavedProject(entry)
            } else {
                // Create lightweight entry if projects list hasn't refreshed yet
                let fallback = ProjectEntry(
                    id: id,
                    name: item.title,
                    updatedAt: "",
                    sha256: "",
                    trashed: false,
                    retained: nil,
                    checkpoint: false
                )
                openSavedProject(fallback)
            }
        }
    }

    func exportArtifact(kind: String, defaultFilename: String, fileExtension: String, id: String? = nil) {
        if isViewingLocalIndustrialPCB {
            notify("Use PCB Export or Shop Drawing Studio to export Industrial PCB references.", isError: false)
            return
        }
        let panel = NSSavePanel()
        panel.title = "Export \(fileExtension.uppercased())"
        panel.nameFieldStringValue = defaultFilename
        if let utType = UTType(filenameExtension: fileExtension) {
            panel.allowedContentTypes = [utType]
        }

        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            await enqueueSerializedOperation(exitIndustrialPCB: false, defaultValue: ()) { client in
                guard let guards = self.currentGuards else { return }
                do {
                    let data = try await client.downloadArtifact(kind: kind, id: id, revision: guards.revision, generation: guards.generation)
                    try await Task.detached(priority: .userInitiated) {
                        try data.write(to: url, options: .atomic)
                    }.value
                    guard !self.isDetached else { return }
                    self.notify("Exported \(url.lastPathComponent)")
                } catch {
                    if !self.isDetached && !(error is CancellationError) {
                        self.notify(error.localizedDescription, isError: true)
                    }
                }
            }
        }
    }

    func shareArtifact(kind: String, defaultFilename: String, id: String? = nil) {
        if isViewingLocalIndustrialPCB {
            notify("Use Shop Drawing Studio or PCB Export to share Industrial PCB references.", isError: false)
            return
        }
        Task {
            await enqueueSerializedOperation(exitIndustrialPCB: false, defaultValue: ()) { client in
                guard let guards = self.currentGuards else { return }
                do {
                    let data = try await client.downloadArtifact(kind: kind, id: id, revision: guards.revision, generation: guards.generation)
                    guard !self.isDetached else { return }
                    let stagedURL = try NativeShareService.stageFile(data: data, suggestedFilename: defaultFilename)
                    if !NativeShareService.present(fileURL: stagedURL) {
                        self.notify("Staged \(stagedURL.lastPathComponent) for sharing")
                    }
                } catch {
                    if !self.isDetached && !(error is CancellationError) {
                        self.notify(error.localizedDescription, isError: true)
                    }
                }
            }
        }
    }

    func importResultFilePanel(kind: String) {
        if isViewingLocalIndustrialPCB {
            notify("Switch to a live simulated circuit before importing Sweep or Recording results.", isError: false)
            return
        }
        let panel = NSOpenPanel()
        panel.title = kind == "sweep" ? "Import Exported Sweep JSON" : "Import Exported Recording JSON"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            await enqueueSerializedOperation(exitIndustrialPCB: false, defaultValue: ()) { client in
                guard let guards = self.currentGuards else { return }
                do {
                    let data = try await Task.detached(priority: .userInitiated) {
                        try Data(contentsOf: url)
                    }.value
                    _ = try await client.importResult(kind: kind, data: data, revision: guards.revision, generation: guards.generation)
                    guard !self.isDetached else { return }
                    await self.pollOnce(force: true)
                    self.notify("Imported \(url.lastPathComponent)")
                } catch {
                    if !self.isDetached && !(error is CancellationError) {
                        self.notify(error.localizedDescription, isError: true)
                    }
                }
            }
        }
    }

    func printSchematic() {
        if isViewingLocalIndustrialPCB {
            activeModal = .shopDrawing
            return
        }
        Task {
            await commandQueueTail?.value
            guard let client, let guards = currentGuards else { return }
            do {
                let pdfData = try await client.downloadArtifact(kind: "pdf", revision: guards.revision, generation: guards.generation)
                if let pdfDoc = NSPDFImageRep(data: pdfData) {
                    let imageView = NSImageView(frame: NSRect(origin: .zero, size: pdfDoc.size))
                    let image = NSImage(size: pdfDoc.size)
                    image.addRepresentation(pdfDoc)
                    imageView.image = image
                    let printInfo = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
                    printInfo.orientation = pdfDoc.size.width > pdfDoc.size.height ? .landscape : .portrait
                    printInfo.horizontalPagination = .fit
                    printInfo.verticalPagination = .fit
                    let op = NSPrintOperation(view: imageView, printInfo: printInfo)
                    op.showsPrintPanel = true
                    op.showsProgressPanel = true
                    op.run()
                } else {
                    let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("MacELab-Print-\(UUID().uuidString.prefix(6)).pdf")
                    try pdfData.write(to: tmpURL)
                    NSWorkspace.shared.open(tmpURL)
                }
            } catch {
                notify(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - Native Audio Preview

    var sounderComponents: [ComponentModel] {
        let sounderKinds: Set<String> = ["speaker", "piezo", "active-buzzer"]
        return (snapshot?.components ?? []).filter { sounderKinds.contains($0.kind) }
    }

    func renderAudioPreview(componentID: String? = nil, durationS: Double = 0.08, gain: Double = 0.15) {
        let targetID: String? = {
            if let componentID, !componentID.isEmpty { return componentID }
            if let sel = selectedComponent, ["speaker", "piezo", "active-buzzer"].contains(sel.kind) { return sel.id }
            return sounderComponents.first?.id
        }()
        guard let targetID else {
            notify("Add or select a speaker, piezo, or buzzer before rendering audio.", isError: true)
            return
        }
        Task {
            await runCommand("audio.render", params: [
                "id": .string(targetID),
                "start_s": .number(0),
                "duration_s": .number(durationS),
                "gain": .number(gain)
            ], toastMessage: "Rendering audio from \(targetID)…")
        }
    }

    private func loadRenderedAudioWaveform(id: String) async {
        guard let client, let guards = currentGuards else { return }
        do {
            let wavData = try await client.downloadArtifact(kind: "audio-wav", id: id, revision: guards.revision, generation: guards.generation)
            await pollOnce(force: true)
            guard self.loadedAudioID == id else { return }
            self.cachedAudioWAV = wavData
            self.audioWaveformPeaks = Self.extractWAVPeaks(from: wavData, buckets: 72)
        } catch {
            // Non-fatal: playback will still try downloading directly
        }
    }

    nonisolated static func extractWAVPeaks(from data: Data, buckets: Int) -> [Float] {
        guard data.count > 44, data.prefix(4) == Data("RIFF".utf8) else { return [] }
        // Locate "data" chunk cleanly in RIFF WAV
        var offset = 12
        var dataStart = 44
        var dataSize = data.count - 44
        while offset + 8 <= data.count {
            let chunkID = data.subdata(in: offset..<(offset + 4))
            let size = data.subdata(in: (offset + 4)..<(offset + 8)).withUnsafeBytes {
                Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)))
            }
            if chunkID == Data("data".utf8) {
                dataStart = offset + 8
                dataSize = min(size, max(0, data.count - dataStart))
                break
            }
            let step = 8 + size + (size % 2)
            guard step > 0 else { break }
            offset += step
        }
        let sampleCount = max(0, min(dataSize, data.count - dataStart)) / 2
        guard sampleCount > 0, buckets > 0 else { return [] }
        var peaks = Array(repeating: Float(0), count: buckets)
        data.withUnsafeBytes { raw in
            for b in 0..<buckets {
                let start = b * sampleCount / buckets
                let end = max(start + 1, (b + 1) * sampleCount / buckets)
                var maxAbs: Int32 = 0
                for i in start..<min(end, sampleCount) {
                    let byteOffset = dataStart + i * 2
                    let rawSample = raw.loadUnaligned(fromByteOffset: byteOffset, as: Int16.self)
                    let v = abs(Int32(Int16(littleEndian: rawSample)))
                    if v > maxAbs { maxAbs = v }
                }
                peaks[b] = min(1.0, Float(maxAbs) / 32767.0)
            }
        }
        let peakMax = peaks.max() ?? 1.0
        if peakMax > 0.01 {
            return peaks.map { $0 / peakMax }
        }
        return peaks
    }

    func playAudioPreview() {
        audioLoadTask?.cancel()
        audioLoadTask = Task { [weak self] in
            guard let self, !self.isDetached, let client = self.client, let guards = self.currentGuards else { return }
            guard let audio = self.snapshot?.audio, audio.status == "completed", audio.sourceCurrent == true, let audioID = audio.id else {
                self.notify("Render a current audio preview first.", isError: true)
                return
            }
            do {
                let wavData: Data
                if self.loadedAudioID == audioID, let cached = self.cachedAudioWAV {
                    wavData = cached
                } else {
                    wavData = try await client.downloadArtifact(kind: "audio-wav", id: audioID, revision: guards.revision, generation: guards.generation)
                    guard !self.isDetached && !Task.isCancelled else { return }
                    self.cachedAudioWAV = wavData
                    self.loadedAudioID = audioID
                    self.audioWaveformPeaks = Self.extractWAVPeaks(from: wavData, buckets: 72)
                }
                guard !self.isDetached && !Task.isCancelled && self.isActiveTab else { return }
                let player = try AVAudioPlayer(data: wavData)
                player.prepareToPlay()
                self.audioPlayer = player
                self.audioElectricalRevision = self.snapshot?.electricalRevision
                self.audioPlayheadProgress = 0
                player.play()
                self.isPlayingAudio = true

                self.audioPlayheadTask?.cancel()
                self.audioPlayheadTask = Task { @MainActor [weak self] in
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 25_000_000)
                        guard let self, let p = self.audioPlayer else { break }
                        if p.isPlaying, p.duration > 0 {
                            self.audioPlayheadProgress = min(1, max(0, p.currentTime / p.duration))
                        } else {
                            self.isPlayingAudio = false
                            self.audioPlayheadProgress = 0
                            break
                        }
                    }
                }
            } catch {
                self.notify("Audio playback failed: \(error.localizedDescription)", isError: true)
            }
        }
    }

    func stopAudioPlayback() {
        audioLoadTask?.cancel()
        audioLoadTask = nil
        audioPlayheadTask?.cancel()
        audioPlayheadTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        isPlayingAudio = false
        audioPlayheadProgress = 0
    }

    // MARK: - Physical Layout Studio (Breadboard, 2-Layer PCB, 3D & Fab Export)

    private var layoutStorageKey: String {
        if let pid = workspace.projectID, !pid.isEmpty { return "proj_\(pid)" }
        if let exID = snapshot?.example?.info.id, !exID.isEmpty { return "ex_\(exID)" }
        return persistCookie ? "workspace_active" : "workspace_tab_\(sessionInstanceKey)"
    }

    func syncPhysicalLayoutsIfNeeded(generationChanged: Bool = false) {
        let sig = PhysicalNetlistHelper.circuitSignature(for: snapshot)
        guard !sig.isEmpty else { return }
        if optimizingIndustrialSignature == sig {
            return
        }
        if breadboardLayout.circuitSignature == sig
            && pcbLayout.circuitSignature == sig
            && (pcbLayout.isUserCustomized || pcbLayout.engineVersion >= PCBLayout.currentEngineVersion) {
            return
        }
        if let saved = PhysicalLayoutStorage.load(key: layoutStorageKey, dataDirectory: engineManager.dataDirectory),
           saved.breadboard.circuitSignature == sig,
           saved.pcb.circuitSignature == sig {
            breadboardLayout = saved.breadboard
            assignedRealParts = saved.realParts ?? [:]
            if saved.pcb.isUserCustomized || saved.pcb.engineVersion >= PCBLayout.currentEngineVersion {
                pcbLayout = saved.pcb
            } else {
                // Automatically upgrade stale v1 auto-generated PCB layouts to the current Pro layout engine
                pcbLayout = PCBAutoLayoutEngine.autoOptimize(from: snapshot, existing: saved.pcb, strategy: pcbLayoutStrategy)
                savePhysicalLayouts()
            }
            clearPCBUndoHistory()
            return
        }
        // Only clear real part assignments when switching documents; normal schematic edits preserve existing assignments!
        if generationChanged {
            assignedRealParts = [:]
        } else {
            let validIDs = Set((snapshot?.components ?? []).map(\.id))
            assignedRealParts = assignedRealParts.filter { validIDs.contains($0.key) }
        }
        breadboardLayout = BreadboardAutoBuilder.autoBuild(from: snapshot)
        pcbLayout = PCBAutoLayoutEngine.autoOptimize(from: snapshot, existing: pcbLayout.placements.isEmpty ? nil : pcbLayout, strategy: pcbLayoutStrategy)
        // Re-apply surviving realPartIDs onto rebuilt PCB placements
        if !assignedRealParts.isEmpty {
            let bin = PartsBinStore.shared
            for i in pcbLayout.placements.indices {
                let cid = pcbLayout.placements[i].componentID
                if let rpID = assignedRealParts[cid] {
                    pcbLayout.placements[i].realPartID = rpID
                    if let spec = bin.part(id: rpID) {
                        pcbLayout.placements[i].footprintStyle = spec.packageCode.mountingStyle
                    }
                }
            }
        }
        savePhysicalLayouts()
        clearPCBUndoHistory()
    }

    private func clearPCBUndoHistory() {
        pcbUndoStack.removeAll()
        pcbRedoStack.removeAll()
        canUndoPCB = false
        canRedoPCB = false
    }

    func pushPCBUndo() {
        pcbUndoStack.append(pcbLayout)
        if pcbUndoStack.count > 40 {
            pcbUndoStack.removeFirst(pcbUndoStack.count - 40)
        }
        pcbRedoStack.removeAll()
        canUndoPCB = !pcbUndoStack.isEmpty
        canRedoPCB = false
    }

    func undoPCB() {
        guard let prev = pcbUndoStack.popLast() else { return }
        pcbRedoStack.append(pcbLayout)
        pcbLayout = prev
        canUndoPCB = !pcbUndoStack.isEmpty
        canRedoPCB = !pcbRedoStack.isEmpty
        savePhysicalLayouts()
    }

    func redoPCB() {
        guard let next = pcbRedoStack.popLast() else { return }
        pcbUndoStack.append(pcbLayout)
        pcbLayout = next
        canUndoPCB = !pcbUndoStack.isEmpty
        canRedoPCB = !pcbRedoStack.isEmpty
        savePhysicalLayouts()
    }

    func mutatePCBLayout(_ transform: (inout PCBLayout) -> Void) {
        pushPCBUndo()
        transform(&pcbLayout)
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func savePhysicalLayouts() {
        let bundle = SavedPhysicalBundle(
            breadboard: breadboardLayout,
            pcb: pcbLayout,
            realParts: assignedRealParts.isEmpty ? nil : assignedRealParts
        )
        let key = layoutStorageKey
        let dir = engineManager.dataDirectory
        Self.layoutSaveQueue.async {
            PhysicalLayoutStorage.save(bundle: bundle, key: key, dataDirectory: dir)
        }
    }

    // MARK: - Real Parts Assignment & Live ELab Solver Sync

    func assignedRealPart(for componentID: String, binStore: PartsBinStore? = nil) -> RealPartSpec? {
        guard let partID = assignedRealParts[componentID] else { return nil }
        let store = binStore ?? PartsBinStore.shared
        return store.part(id: partID)
    }

    func assignRealPart(_ part: RealPartSpec, toComponentID cid: String, syncSolver: Bool = true, batch: Bool = false) async {
        assignedRealParts[cid] = part.id
        if !batch {
            savePhysicalLayouts()
        }

        // Apply live electrical & thermal parameters to the ELab Go engine
        if syncSolver, let comp = snapshot?.components.first(where: { $0.id == cid }) {
            let posix = Locale(identifier: "en_US_POSIX")
            // 1. Update component value if part has a fixed value within ELab's domain (formatted as POSIX plain SI number to avoid unsupported mΩ prefix)
            if let fixedVal = part.fixedValue, fixedVal.isFinite, fixedVal > 0,
               ["resistor", "capacitor", "inductor", "zener", "linear-regulator", "ldo-regulator"].contains(comp.kind) {
                let domain: ClosedRange<Double>? = {
                    switch comp.kind {
                    case "resistor": return 10.0...100_000.0
                    case "capacitor": return 1e-12...1.0
                    case "inductor": return 1e-6...100.0
                    case "zener": return 1.0...24.0
                    case "linear-regulator", "ldo-regulator": return 1.2...12.0
                    default: return nil
                    }
                }()
                if let range = domain {
                    let clampedVal = min(max(fixedVal, range.lowerBound), range.upperBound)
                    let currentVal = comp.value ?? 0
                    if currentVal <= 0 || abs(clampedVal - currentVal) / max(clampedVal, currentVal) > 0.01 {
                        let formatted = String(format: "%.6g", locale: posix, clampedVal)
                        _ = await runCommand("component.set", params: [
                            "id": .string(cid),
                            "value": .string(formatted)
                        ], silentError: true)
                    }
                }
            }

            // 2. Bipolar Ebers-Moll + Early + Miller capacitance profile (clamped to ELab solver bounds)
            if let b = part.simulation.bipolar, (comp.kind == "npn" || comp.kind == "pnp") {
                let va = b.earlyVoltageV <= 0 ? 0 : min(max(b.earlyVoltageV, 1.0), 1000.0)
                _ = await runCommand("transistor.profile.set", params: [
                    "id": .string(cid),
                    "enabled": .bool(true),
                    "parameters": .object([
                        "version": .string("elab.bipolar-profile.v1"),
                        "forward_beta": .number(min(max(b.forwardBeta, 1.0), 1000.0)),
                        "reverse_beta": .number(min(max(b.reverseBeta, 0.1), 100.0)),
                        "saturation_current_a": .number(min(max(b.saturationCurrentA, 1e-18), 1e-10)),
                        "early_voltage_v": .number(va),
                        "base_emitter_capacitance_f": .number(min(max(b.cbeF, 0.0), 1e-6)),
                        "base_collector_capacitance_f": .number(min(max(b.cbcF, 0.0), 1e-6))
                    ])
                ])
            }

            // 2b. MOSFET threshold / beta (Rds_on) / lambda profile
            if let m = part.simulation.mosfet, (comp.kind == "nmos" || comp.kind == "pmos") {
                _ = await runCommand("mosfet.profile.set", params: [
                    "id": .string(cid),
                    "enabled": .bool(true),
                    "parameters": .object([
                        "version": .string("elab.mosfet-profile.v1"),
                        "threshold_v": .number(min(max(m.thresholdV, 0.2), 10.0)),
                        "beta_a_per_v2": .number(min(max(m.betaAPerV2, 1e-4), 500.0)),
                        "lambda_per_v": .number(min(max(m.lambdaPerV, 0.0), 0.5))
                    ])
                ])
            }

            // 2b-ii. JFET IDSS / Vp cutoff / lambda profile (ELab jfet.configure)
            if let jf = part.simulation.jfet, (comp.kind == "njfet" || comp.kind == "pjfet") {
                let idss = min(max(jf.idssA, 1e-4), 1.0)
                let magVp = min(max(abs(jf.cutoffV), 0.5), 15.0)
                let signedVp = comp.kind == "njfet" ? -magVp : magVp
                let lam = min(max(jf.lambdaPerV, 0.0), 0.1)
                _ = await runCommand("jfet.configure", params: [
                    "id": .string(cid),
                    "idss_a": .number(idss),
                    "cutoff_v": .number(signedVp),
                    "lambda_per_v": .number(lam)
                ], silentError: true)
            }

            // 2c. Diode / Schottky / LED forward-drop profile (Is, n, Rs)
            if let d = part.simulation.diode, ["diode", "schottky", "zener", "led"].contains(comp.kind) {
                _ = await runCommand("diode.profile.set", params: [
                    "id": .string(cid),
                    "enabled": .bool(true),
                    "parameters": .object([
                        "version": .string("elab.diode-profile.v1"),
                        "saturation_current_a": .number(min(max(d.saturationCurrentA, 1e-30), 1e-2)),
                        "emission_coefficient": .number(min(max(d.emissionCoeff, 0.8), 5.0)),
                        "series_resistance_ohm": .number(min(max(d.seriesResistanceOhm, 1e-3), 1000.0))
                    ])
                ])
            }

            // 2d. Linear / LDO Regulator dropout, output resistance & current limit profile
            if let r = part.simulation.regulator, (comp.kind == "linear-regulator" || comp.kind == "ldo-regulator") {
                _ = await runCommand("regulator.profile.set", params: [
                    "id": .string(cid),
                    "enabled": .bool(true),
                    "parameters": .object([
                        "version": .string("elab.regulator-profile.v1"),
                        "dropout_v": .number(min(max(r.dropoutV, 0.02), 6.0)),
                        "output_resistance_ohm": .number(min(max(r.outputResistanceOhm, 1e-3), 50.0)),
                        "current_limit_a": .number(min(max(r.currentLimitA, 1e-3), 20.0))
                    ])
                ])
            }

            // 3. Op-amp dominant-pole GBW & slew rate (clamped to ELab solver bounds: 100 Hz..1 MHz, 100..10 MV/s)
            if let op = part.simulation.opamp, comp.kind == "opamp" {
                _ = await runCommand("opamp.dynamics.set", params: [
                    "id": .string(cid),
                    "enabled": .bool(true),
                    "parameters": .object([
                        "gain_bandwidth_hz": .number(min(max(op.gbwHz, 100.0), 1_000_000.0)),
                        "slew_v_per_s": .number(min(max(op.slewVPerS, 100.0), 10_000_000.0))
                    ])
                ])
            }

            // 4. Passive ESR / leakage / inductor winding DCR (clamped to ELab passive_losses.go bounds)
            if let p = part.simulation.passive, (comp.kind == "capacitor" || comp.kind == "inductor") {
                let isCap = comp.kind == "capacitor"
                let esr = (isCap && p.esrOhm > 0) ? min(max(p.esrOhm, 0.001), 1e5) : 0.0
                let leak = (isCap && p.leakageOhm > 0) ? min(max(p.leakageOhm, 1000.0), 1e12) : 0.0
                let wind = (!isCap && p.windingOhm > 0) ? min(max(p.windingOhm, 0.001), 1e5) : 0.0
                _ = await runCommand("passive.configure", params: [
                    "id": .string(cid),
                    "enabled": .bool(true),
                    "parameters": .object([
                        "version": .string("elab.passive-loss.v1"),
                        "esr_ohm": .number(esr),
                        "leakage_resistance_ohm": .number(leak),
                        "winding_resistance_ohm": .number(wind)
                    ])
                ], silentError: true)
            }

            // 5. Thermal model (clamped to ELab thermal.go bounds; alpha only on resistors)
            // Respect ELab's 8-capacitor network budget: each self_heating component adds 1 thermal pole capacitor.
            if let th = part.simulation.thermal, ["resistor", "diode", "npn", "pnp"].contains(comp.kind) {
                let allComps: [ComponentModel] = snapshot?.components ?? []
                let usedCapSlots: Int = allComps.reduce(0) { acc, c in
                    var n = acc
                    if c.kind == "capacitor" || c.kind == "battery" || c.kind == "piezo" || c.kind == "dc-motor" {
                        n += 1
                    }
                    if c.id != cid, c.thermal?["self_heating"]?.boolValue == true {
                        n += 1
                    }
                    if c.kind == "opamp" {
                        // Reserve 1 cap slot for opamp dynamics (configured now or later in batch assignment)
                        n += 1
                    }
                    if c.kind == "photodiode", (c.device?["photo"]?["capacitance_f"]?.doubleValue ?? 0) > 0 {
                        n += 1
                    }
                    if c.kind == "npn" || c.kind == "pnp" {
                        if (c.device?["bipolar"]?["cbe_f"]?.doubleValue ?? 0) > 0 { n += 1 }
                        if (c.device?["bipolar"]?["cbc_f"]?.doubleValue ?? 0) > 0 { n += 1 }
                    }
                    return n
                }
                let allowSelfHeating = (usedCapSlots + 1) <= 8
                let rth = min(max(th.rthJAKPerW, 0.1), 2000.0)
                let cth = min(max(th.cthJPerK, 0.001), 10.0)
                let alpha = comp.kind == "resistor" ? min(max(th.alphaPerK, -0.005), 0.005) : 0.0
                _ = await runCommand("thermal.configure", params: [
                    "id": .string(cid),
                    "enabled": .bool(true),
                    "parameters": .object([
                        "version": .string("elab.electrothermal.v1"),
                        "ambient_c": .number(25.0),
                        "self_heating": .bool(allowSelfHeating),
                        "thermal_resistance_k_per_w": .number(rth),
                        "thermal_capacitance_j_per_k": .number(cth),
                        "resistance_coefficient_per_k": .number(alpha)
                    ])
                ], silentError: true)
            }
        }

        // Update PCB footprint style & real part package if this component is already on the PCB
        if let idx = pcbLayout.placements.firstIndex(where: { $0.componentID == cid }) {
            pcbLayout.placements[idx].footprintStyle = part.packageCode.mountingStyle
            pcbLayout.placements[idx].realPartID = part.id
            if !batch {
                savePhysicalLayouts()
            }
        }

        if !batch {
            notify("Assigned \(part.mpn) (\(part.packageCode.rawValue)) to \(cid)")
        }
    }

    func clearRealPart(forComponentID cid: String) {
        assignedRealParts.removeValue(forKey: cid)
        if let idx = pcbLayout.placements.firstIndex(where: { $0.componentID == cid }) {
            pcbLayout.placements[idx].realPartID = nil
        }
        savePhysicalLayouts()
        if let comp = snapshot?.components.first(where: { $0.id == cid }), !isViewingLocalIndustrialPCB {
            Task { [weak self] in
                guard let self else { return }
                switch comp.kind {
                case "npn", "pnp":
                    _ = await self.runCommand("transistor.profile.set", params: ["id": .string(cid), "enabled": .bool(false)], silentError: true)
                case "nmos", "pmos":
                    _ = await self.runCommand("mosfet.profile.set", params: ["id": .string(cid), "enabled": .bool(false)], silentError: true)
                case "diode", "schottky", "zener", "led":
                    _ = await self.runCommand("diode.profile.set", params: ["id": .string(cid), "enabled": .bool(false)], silentError: true)
                case "linear-regulator", "ldo-regulator":
                    _ = await self.runCommand("regulator.profile.set", params: ["id": .string(cid), "enabled": .bool(false)], silentError: true)
                case "opamp":
                    _ = await self.runCommand("opamp.dynamics.set", params: ["id": .string(cid), "enabled": .bool(false)], silentError: true)
                case "capacitor", "inductor":
                    _ = await self.runCommand("passive.configure", params: ["id": .string(cid), "enabled": .bool(false)], silentError: true)
                default:
                    break
                }
                if ["resistor", "diode", "npn", "pnp"].contains(comp.kind) {
                    _ = await self.runCommand("thermal.configure", params: ["id": .string(cid), "enabled": .bool(false)], silentError: true)
                }
            }
        }
        notify("Reset \(cid) to generic part")
    }

    @discardableResult
    func autoAssignRealParts(preferSMD: Bool = true, syncSolver: Bool = true, binStore: PartsBinStore? = nil) async -> RealPartAutoAssignReport {
        let activeBin = binStore ?? PartsBinStore.shared
        let binQty = Dictionary(activeBin.binEntries.map { ($0.key, $0.value.quantityOnHand) }, uniquingKeysWith: { _, latest in latest })
        let report = RealPartAutoAssigner.autoAssign(
            snapshot: snapshot,
            netInfo: pcbAnalysis.netInfo,
            allParts: activeBin.allParts,
            binQuantities: binQty,
            preferSMD: preferSMD
        )
        for (cid, part) in report.assignments {
            assignedRealParts[cid] = part.id
            if let idx = pcbLayout.placements.firstIndex(where: { $0.componentID == cid }) {
                pcbLayout.placements[idx].footprintStyle = part.packageCode.mountingStyle
                pcbLayout.placements[idx].realPartID = part.id
            }
        }
        savePhysicalLayouts()

        // Push live solver parameters & fixed values for assigned parts (batched: single disk save & summary toast)
        if syncSolver {
            for (cid, part) in report.assignments where part.simulation.hasSolverParameters || part.fixedValue != nil {
                await assignRealPart(part, toComponentID: cid, syncSolver: true, batch: true)
            }
            savePhysicalLayouts()
        }
        notify(report.summaryText)
        return report
    }

    func autoBuildBreadboard() {
        breadboardLayout = BreadboardAutoBuilder.autoBuild(from: snapshot)
        breadboardActiveStepIndex = 0
        breadboardCompletedStepIDs.removeAll()
        savePhysicalLayouts()
        notify("Auto-built breadboard layout")
    }

    func setBreadboardSize(_ size: BreadboardSize) {
        breadboardLayout = BreadboardAutoBuilder.autoBuild(from: snapshot, preferredSize: size)
        savePhysicalLayouts()
    }

    func focusBreadboard(col: Int) {
        breadboardFocusTargetCol = max(1, min(breadboardLayout.size.columns, col))
        breadboardFocusToken &+= 1
    }

    func toggleBreadboardStepCompleted(_ stepID: String) {
        if breadboardCompletedStepIDs.contains(stepID) {
            breadboardCompletedStepIDs.remove(stepID)
        } else {
            breadboardCompletedStepIDs.insert(stepID)
        }
    }

    func advanceBreadboardStep(markingCurrentDone: Bool) {
        let steps = breadboardBuildPlan.steps
        guard !steps.isEmpty else { return }
        let idx = max(0, min(steps.count - 1, breadboardActiveStepIndex))
        if markingCurrentDone {
            breadboardCompletedStepIDs.insert(steps[idx].id)
        }
        let nextIdx = min(steps.count - 1, idx + 1)
        breadboardActiveStepIndex = nextIdx
        focusBreadboard(col: steps[nextIdx].focusCol)
    }

    func resetBreadboardBuildProgress() {
        breadboardActiveStepIndex = 0
        breadboardCompletedStepIDs.removeAll()
    }

    func exportBreadboardBuildBookletPDF() {
        syncPhysicalLayoutsIfNeeded()
        guard let pdfData = BreadboardBuildBookletExporter.generatePDF(
            title: documentTitle,
            layout: breadboardLayout,
            pcb: pcbLayout,
            snapshot: snapshot
        ) else {
            notify("Could not generate Build Booklet PDF", isError: true)
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "\(documentTitle)-Build-Booklet-1to1.pdf"
        panel.title = "Export 1:1 Benchtop Build Booklet (PDF)"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try pdfData.write(to: url, options: .atomic)
                notify("Exported 1:1 Build Booklet PDF")
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch {
                notify("PDF export failed: \(error.localizedDescription)", isError: true)
            }
        }
    }

    func placeDMMProbe(_ target: DMMProbeTarget) {
        if dmmArmedProbe == .red {
            dmmRedProbe = target
            if dmmBlackProbe == nil {
                dmmBlackProbe = .ground
            }
            dmmArmedProbe = .black
        } else {
            dmmBlackProbe = target
            dmmArmedProbe = .red
        }
    }

    func clearDMMProbes() {
        dmmRedProbe = nil
        dmmBlackProbe = nil
        dmmArmedProbe = .red
    }

    func moveBreadboardPart(componentID: String, toCol: Int, isLowerHalf: Bool) {
        guard let idx = breadboardLayout.placements.firstIndex(where: { $0.componentID == componentID }) else { return }
        breadboardLayout.placements[idx] = BreadboardAutoBuilder.movePlacement(
            breadboardLayout.placements[idx],
            toCol: toCol,
            isLowerHalf: isLowerHalf,
            maxCol: breadboardLayout.size.columns
        )
        savePhysicalLayouts()
    }

    func addBreadboardJumper(from: BreadboardHole, to: BreadboardHole, colorHex: String) {
        let nextNum = (breadboardLayout.jumpers.count + 1)
        breadboardLayout.jumpers.append(BreadboardJumper(id: "J\(nextNum)-\(UUID().uuidString.prefix(4))", from: from, to: to, colorHex: colorHex, netID: nil))
        savePhysicalLayouts()
    }

    func removeBreadboardJumper(id: String) {
        breadboardLayout.jumpers.removeAll { $0.id == id }
        savePhysicalLayouts()
    }

    /// Surgically resolves a single breadboard wiring issue (missing jumper or shorting wire)
    /// without resetting the user's custom breadboard placement.
    func applyBreadboardFix(_ issue: BreadboardIssue) {
        guard let fix = issue.fix else { return }
        switch fix {
        case .addJumper(let from, let to, let colorHex, let netID):
            let nextNum = breadboardLayout.jumpers.count + 1
            let jid = "JF\(nextNum)-\(UUID().uuidString.prefix(4))"
            breadboardLayout.jumpers.append(BreadboardJumper(id: jid, from: from, to: to, colorHex: colorHex, netID: netID))
            breadboardMismatchNetID = nil
            savePhysicalLayouts()
            focusBreadboard(col: (from.col + to.col) / 2)
            notify("Fixed \(netID): added jumper \(from.label) → \(to.label)")
        case .removeJumper(let id):
            breadboardLayout.jumpers.removeAll { $0.id == id }
            breadboardMismatchNetID = nil
            savePhysicalLayouts()
            notify("Removed shorting jumper \(id)")
        }
    }

    func autoPlacePCB() {
        pushPCBUndo()
        pcbLayout = PCBAutoLayoutEngine.autoPlace(from: snapshot, existing: pcbLayout, strategy: pcbLayoutStrategy)
        savePhysicalLayouts()
        notify("Physics-placed \(pcbLayout.placements.count) PCB footprints (\(pcbLayoutStrategy.rawValue))")
    }

    func autoRoutePCB() {
        pushPCBUndo()
        if pcbLayout.placements.isEmpty {
            pcbLayout = PCBAutoLayoutEngine.autoPlace(from: snapshot, existing: pcbLayout, strategy: pcbLayoutStrategy)
        }
        pcbLayout = PCBAutoLayoutEngine.autoRoute(layout: pcbLayout, snapshot: snapshot)
        savePhysicalLayouts()
        let remaining = pcbAnalysis.ratsnest.count
        notify("Auto-routed \(pcbLayout.traces.count) traces & \(pcbLayout.vias.count) vias (\(remaining) unrouted)")
    }

    func autoOptimizePCB(strategy: PCBLayoutStrategy? = nil) {
        if let strategy { pcbLayoutStrategy = strategy }
        pushPCBUndo()
        pcbLayout = PCBAutoLayoutEngine.autoOptimize(from: snapshot, existing: pcbLayout, strategy: pcbLayoutStrategy)
        savePhysicalLayouts()
        let analysis = pcbAnalysis
        let report = analysis.physicsReport
        let remaining = analysis.ratsnest.count
        notify("\(pcbLayoutStrategy.rawValue): Score \(report.overallScore)/100 (Thermal \(report.thermalScore) · EMI \(report.emiScore) · \(remaining) unrouted)")
    }

    func stitchPCBVias() {
        pushPCBUndo()
        pcbLayout = PCBStitchingEngine.addThermalAndGroundVias(layout: pcbLayout, snapshot: snapshot, strategy: pcbLayoutStrategy)
        savePhysicalLayouts()
        let thermal = pcbLayout.vias.filter { $0.purpose == .thermal }.count
        let stitch = pcbLayout.vias.filter { $0.purpose == .gndStitch }.count
        notify("Stitched \(thermal) thermal vias & \(stitch) EMI ground vias")
    }

    func movePCBPart(componentID: String, to point: PCBPointMM) {
        guard let idx = pcbLayout.placements.firstIndex(where: { $0.componentID == componentID }) else { return }
        pushPCBUndo()
        pcbLayout.placements[idx].xMM = point.x
        pcbLayout.placements[idx].yMM = point.y
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func rotatePCBPart(componentID: String) {
        guard let idx = pcbLayout.placements.firstIndex(where: { $0.componentID == componentID }) else { return }
        pushPCBUndo()
        pcbLayout.placements[idx].rotationDeg = (pcbLayout.placements[idx].rotationDeg + 90) % 360
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func setPCBPartRotation(componentID: String, rotationDeg: Int) {
        guard let idx = pcbLayout.placements.firstIndex(where: { $0.componentID == componentID }) else { return }
        let normalized = ((rotationDeg % 360) + 360) % 360
        guard pcbLayout.placements[idx].rotationDeg != normalized else { return }
        pushPCBUndo()
        pcbLayout.placements[idx].rotationDeg = normalized
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func setPCBPartSide(componentID: String, side: PCBBoardSide) {
        guard let idx = pcbLayout.placements.firstIndex(where: { $0.componentID == componentID }) else { return }
        guard pcbLayout.placements[idx].side != side else { return }
        pushPCBUndo()
        pcbLayout.placements[idx].side = side
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
        notify("Moved \(componentID) to \(side.rawValue) side")
    }

    var isSplitViewActive: Bool {
        splitSecondaryMode != nil
    }

    func isModeVisible(_ mode: WorkspaceCanvasMode) -> Bool {
        canvasMode == mode || splitSecondaryMode == mode
    }

    /// Switches the primary canvas mode while preventing identical duplicate split panes.
    func setPrimaryCanvasMode(_ mode: WorkspaceCanvasMode) {
        let wasSchematic = canvasMode == .schematic
        if mode == .pcb || mode == .pcb3D || mode == .breadboard {
            syncPhysicalLayoutsIfNeeded()
        }
        if let secondary = splitSecondaryMode, secondary == mode {
            splitSecondaryMode = canvasMode
        }
        canvasMode = mode

        // Auto-collapse Oscilloscope bay in physical views (Breadboard / PCB / 3D) to maximize canvas space
        if !isFocusMode {
            if wasSchematic && mode != .schematic {
                instrumentsPreferredInSchematic = showInstruments
                showInstruments = false
            } else if !wasSchematic && mode == .schematic {
                showInstruments = instrumentsPreferredInSchematic
            }
        }
    }

    func toggleFocusMode() {
        if isFocusMode {
            if let prev = preFocusPaneState {
                showSidebar = prev.sidebar
                showInspector = prev.inspector
                showInstruments = prev.instruments
            } else {
                showSidebar = true
                showInspector = true
                showInstruments = (canvasMode == .schematic)
            }
            preFocusPaneState = nil
            isFocusMode = false
        } else {
            preFocusPaneState = (showSidebar, showInspector, showInstruments)
            showSidebar = false
            showInspector = false
            showInstruments = false
            isFocusMode = true
        }
    }

    /// Opens or closes Side-by-Side Split View with an intelligent companion pane
    /// (Schematic ↔ PCB, 2D PCB ↔ Live 3D, Breadboard ↔ Schematic).
    func toggleSplitView() {
        if splitSecondaryMode != nil {
            splitSecondaryMode = nil
            return
        }
        syncPhysicalLayoutsIfNeeded()
        switch canvasMode {
        case .schematic:
            splitSecondaryMode = .pcb
        case .pcb:
            splitSecondaryMode = .pcb3D
        case .pcb3D:
            canvasMode = .pcb
            splitSecondaryMode = .pcb3D
        case .breadboard:
            splitSecondaryMode = .schematic
        }
    }

    func openSplitPreset(primary: WorkspaceCanvasMode, secondary: WorkspaceCanvasMode) {
        syncPhysicalLayoutsIfNeeded()
        canvasMode = primary
        splitSecondaryMode = (secondary == primary) ? nil : secondary
    }

    func setSplitSecondaryMode(_ mode: WorkspaceCanvasMode?) {
        guard let mode else {
            splitSecondaryMode = nil
            return
        }
        if mode == .pcb || mode == .pcb3D || mode == .breadboard {
            syncPhysicalLayoutsIfNeeded()
        }
        if mode == canvasMode {
            swapSplitPanes()
            return
        }
        splitSecondaryMode = mode
    }

    func swapSplitPanes() {
        guard let secondary = splitSecondaryMode else { return }
        let prevPrimary = canvasMode
        canvasMode = secondary
        splitSecondaryMode = prevPrimary
    }

    func focusPCB(at point: PCBPointMM) {
        focusedPCBPointMM = point
        pcbFocusRequestCounter += 1
    }

    func focusPCBPart(_ componentID: String) {
        selectObject(componentID)
        if let pl = pcbLayout.placements.first(where: { $0.componentID == componentID }) {
            focusPCB(at: PCBPointMM(x: pl.xMM, y: pl.yMM))
        }
    }

    func setPCBStackup(_ nextStack: PCBStackup) {
        guard pcbLayout.stackup != nextStack else { return }
        pushPCBUndo()
        pcbLayout.stackup = nextStack
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        if pcbLayout.placements.isEmpty {
            pcbLayout = PCBAutoLayoutEngine.autoPlace(from: snapshot, existing: pcbLayout, strategy: pcbLayoutStrategy)
        }
        pcbLayout = PCBAutoLayoutEngine.autoRoute(layout: pcbLayout, snapshot: snapshot)
        savePhysicalLayouts()
        let remaining = pcbAnalysis.ratsnest.count
        notify("Switched to \(nextStack.shortLabel) · \(pcbLayout.traces.count) traces, \(pcbLayout.vias.count) vias (\(remaining) unrouted)")
    }

    func setPCBAssemblyMode(_ nextMode: PCBAssemblyMode) {
        guard pcbLayout.assemblyMode != nextMode else { return }
        pushPCBUndo()
        pcbLayout.assemblyMode = nextMode
        pcbLayout.isUserCustomized = false
        pcbLayout = PCBAutoLayoutEngine.autoOptimize(from: snapshot, existing: pcbLayout, strategy: pcbLayoutStrategy)
        pcbLayout.isUserCustomized = false
        savePhysicalLayouts()
        let analysis = pcbAnalysis
        let report = analysis.physicsReport
        notify("\(nextMode.rawValue): Score \(report.overallScore)/100 (\(analysis.ratsnest.count) unrouted)")
    }

    func flipPCBSide(componentID: String) {
        guard let idx = pcbLayout.placements.firstIndex(where: { $0.componentID == componentID }) else { return }
        pushPCBUndo()
        let nextSide: PCBBoardSide = pcbLayout.placements[idx].side == .front ? .back : .front
        pcbLayout.placements[idx].side = nextSide
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
        notify("Flipped \(componentID) to \(nextSide.rawValue) side")
    }

    func updatePCBDesignRules(_ rules: PCBDesignRules) {
        pushPCBUndo()
        pcbLayout.designRules = rules
        if pcbLayout.defaultTraceWidthMM < rules.minTraceWidthMM {
            pcbLayout.defaultTraceWidthMM = rules.minTraceWidthMM
        }
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func setPCBFootprintStyle(componentID: String, style: FootprintStyle) {
        guard let idx = pcbLayout.placements.firstIndex(where: { $0.componentID == componentID }) else { return }
        pushPCBUndo()
        pcbLayout.placements[idx].footprintStyle = style
        // Clear any assigned real part whose mount technology conflicts with the requested footprint style
        if let rpID = assignedRealParts[componentID] ?? pcbLayout.placements[idx].realPartID,
           let rp = PartsBinStore.shared.part(id: rpID) {
            let conflictsWithRealPart = (style == .tht && rp.isSMD) || (style == .smd && !rp.isSMD)
            if conflictsWithRealPart {
                assignedRealParts.removeValue(forKey: componentID)
                pcbLayout.placements[idx].realPartID = nil
            }
        }
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func addPCBTrace(netID: String, layer: PCBLayer, points: [PCBPointMM], widthMM: Double? = nil) {
        guard points.count >= 2 else { return }
        pushPCBUndo()
        let id = "T\(pcbLayout.traces.count + 1)-\(UUID().uuidString.prefix(3))"
        let resolvedW = max(pcbLayout.designRules.minTraceWidthMM, widthMM ?? pcbLayout.defaultTraceWidthMM)
        pcbLayout.traces.append(PCBTrace(id: id, netID: netID, layer: layer, widthMM: resolvedW, points: points))
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func updatePCBTrace(id: String, layer: PCBLayer? = nil, widthMM: Double? = nil, points: [PCBPointMM]? = nil) {
        guard let idx = pcbLayout.traces.firstIndex(where: { $0.id == id }) else { return }
        pushPCBUndo()
        if let layer { pcbLayout.traces[idx].layer = layer }
        if let widthMM { pcbLayout.traces[idx].widthMM = max(pcbLayout.designRules.minTraceWidthMM, widthMM) }
        if let points, points.count >= 2 { pcbLayout.traces[idx].points = points }
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func removePCBTrace(id: String) {
        guard pcbLayout.traces.contains(where: { $0.id == id }) else { return }
        pushPCBUndo()
        pcbLayout.traces.removeAll { $0.id == id }
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func addPCBVia(netID: String, at point: PCBPointMM) {
        pushPCBUndo()
        let id = "V\(pcbLayout.vias.count + 1)-\(UUID().uuidString.prefix(3))"
        let drill = max(0.3, pcbLayout.designRules.minViaDrillMM)
        let outer = max(drill + 0.35, pcbLayout.designRules.minViaOuterMM)
        pcbLayout.vias.append(PCBVia(id: id, netID: netID, xMM: point.x, yMM: point.y, drillMM: drill, outerMM: outer))
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func movePCBVia(id: String, to point: PCBPointMM) {
        guard let idx = pcbLayout.vias.firstIndex(where: { $0.id == id }) else { return }
        pushPCBUndo()
        pcbLayout.vias[idx].xMM = point.x
        pcbLayout.vias[idx].yMM = point.y
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func removePCBVia(id: String) {
        guard pcbLayout.vias.contains(where: { $0.id == id }) else { return }
        pushPCBUndo()
        pcbLayout.vias.removeAll { $0.id == id }
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    // MARK: - Interactive PCB Hand-Finishing (Test Points, Custom Silkscreen Text & Board Cutouts)

    @discardableResult
    func addPCBTestPoint(
        netID: String,
        label: String? = nil,
        at point: PCBPointMM,
        side: PCBBoardSide = .front,
        style: PCBTestPointStyle = .smdPad
    ) -> PCBTestPoint {
        pushPCBUndo()
        let nextNum = (pcbLayout.testPoints.compactMap { tp -> Int? in
            tp.id.hasPrefix("TP") ? Int(tp.id.dropFirst(2)) : nil
        }.max() ?? pcbLayout.testPoints.count) + 1
        let tpID = "TP\(nextNum)"
        let resolvedLabel = (label?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? label!.trimmingCharacters(in: .whitespacesAndNewlines)
            : (netID == netInfo.groundNetID ? "\(tpID) GND" : "\(tpID) \(netID)")
        let tp = PCBTestPoint(id: tpID, label: resolvedLabel, netID: netID, xMM: point.x, yMM: point.y, side: side, style: style)
        pcbLayout.testPoints.append(tp)
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
        notify("Placed \(tp.label) (\(style.rawValue))")
        return tp
    }

    func updatePCBTestPoint(
        id: String,
        label: String? = nil,
        netID: String? = nil,
        point: PCBPointMM? = nil,
        side: PCBBoardSide? = nil,
        style: PCBTestPointStyle? = nil
    ) {
        guard let idx = pcbLayout.testPoints.firstIndex(where: { $0.id == id }) else { return }
        pushPCBUndo()
        if let label { pcbLayout.testPoints[idx].label = label }
        if let netID { pcbLayout.testPoints[idx].netID = netID }
        if let point {
            pcbLayout.testPoints[idx].xMM = point.x
            pcbLayout.testPoints[idx].yMM = point.y
        }
        if let side { pcbLayout.testPoints[idx].side = side }
        if let style {
            pcbLayout.testPoints[idx].style = style
            pcbLayout.testPoints[idx].padDiameterMM = style == .thtLoop ? 2.2 : 1.8
            pcbLayout.testPoints[idx].drillMM = style == .thtLoop ? 1.0 : 0.0
        }
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func removePCBTestPoint(id: String) {
        guard pcbLayout.testPoints.contains(where: { $0.id == id }) else { return }
        pushPCBUndo()
        pcbLayout.testPoints.removeAll { $0.id == id }
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    @discardableResult
    func addPCBSilkText(
        text: String,
        at point: PCBPointMM,
        side: PCBBoardSide = .front,
        fontSizeMM: Double = 1.6,
        rotationDeg: Int = 0
    ) -> PCBSilkText {
        pushPCBUndo()
        let id = "TXT-\(UUID().uuidString.prefix(5))"
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = PCBSilkText(
            id: id,
            text: clean.isEmpty ? documentTitle : clean,
            xMM: point.x,
            yMM: point.y,
            side: side,
            fontSizeMM: max(0.8, min(6.0, fontSizeMM)),
            rotationDeg: ((rotationDeg % 360) + 360) % 360
        )
        pcbLayout.silkTexts.append(item)
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
        notify("Added silkscreen text “\(item.text)”")
        return item
    }

    func updatePCBSilkText(
        id: String,
        text: String? = nil,
        point: PCBPointMM? = nil,
        side: PCBBoardSide? = nil,
        fontSizeMM: Double? = nil,
        rotationDeg: Int? = nil
    ) {
        guard let idx = pcbLayout.silkTexts.firstIndex(where: { $0.id == id }) else { return }
        pushPCBUndo()
        if let text { pcbLayout.silkTexts[idx].text = text }
        if let point {
            pcbLayout.silkTexts[idx].xMM = point.x
            pcbLayout.silkTexts[idx].yMM = point.y
        }
        if let side { pcbLayout.silkTexts[idx].side = side }
        if let fontSizeMM { pcbLayout.silkTexts[idx].fontSizeMM = max(0.8, min(6.0, fontSizeMM)) }
        if let rotationDeg { pcbLayout.silkTexts[idx].rotationDeg = ((rotationDeg % 360) + 360) % 360 }
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func removePCBSilkText(id: String) {
        guard pcbLayout.silkTexts.contains(where: { $0.id == id }) else { return }
        pushPCBUndo()
        pcbLayout.silkTexts.removeAll { $0.id == id }
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    @discardableResult
    func addPCBBoardCutout(
        label: String = "Slot",
        kind: PCBBoardCutoutKind = .slot,
        at point: PCBPointMM,
        widthMM: Double = 10.0,
        heightMM: Double = 4.0,
        cornerRadiusMM: Double = 1.0
    ) -> PCBBoardCutout {
        pushPCBUndo()
        let nextNum = pcbLayout.boardCutouts.count + 1
        let item = PCBBoardCutout(
            id: "CUT-\(UUID().uuidString.prefix(5))",
            label: label.isEmpty ? "Cutout \(nextNum)" : label,
            kind: kind,
            xMM: point.x,
            yMM: point.y,
            widthMM: max(1.5, min(pcbLayout.widthMM - 4.0, widthMM)),
            heightMM: max(1.5, min(pcbLayout.heightMM - 4.0, heightMM)),
            cornerRadiusMM: max(0.0, min(min(widthMM, heightMM) * 0.45, cornerRadiusMM))
        )
        pcbLayout.boardCutouts.append(item)
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
        notify("Added \(kind.rawValue) (\(String(format: "%.1f×%.1f mm", item.widthMM, item.heightMM)))")
        return item
    }

    func updatePCBBoardCutout(
        id: String,
        label: String? = nil,
        kind: PCBBoardCutoutKind? = nil,
        point: PCBPointMM? = nil,
        widthMM: Double? = nil,
        heightMM: Double? = nil,
        cornerRadiusMM: Double? = nil
    ) {
        guard let idx = pcbLayout.boardCutouts.firstIndex(where: { $0.id == id }) else { return }
        pushPCBUndo()
        if let label { pcbLayout.boardCutouts[idx].label = label }
        if let kind { pcbLayout.boardCutouts[idx].kind = kind }
        if let point {
            pcbLayout.boardCutouts[idx].xMM = point.x
            pcbLayout.boardCutouts[idx].yMM = point.y
        }
        if let widthMM { pcbLayout.boardCutouts[idx].widthMM = max(1.5, min(pcbLayout.widthMM - 2.0, widthMM)) }
        if let heightMM { pcbLayout.boardCutouts[idx].heightMM = max(1.5, min(pcbLayout.heightMM - 2.0, heightMM)) }
        if let cornerRadiusMM {
            let maxR = min(pcbLayout.boardCutouts[idx].widthMM, pcbLayout.boardCutouts[idx].heightMM) * 0.45
            pcbLayout.boardCutouts[idx].cornerRadiusMM = max(0.0, min(maxR, cornerRadiusMM))
        }
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func removePCBBoardCutout(id: String) {
        guard pcbLayout.boardCutouts.contains(where: { $0.id == id }) else { return }
        pushPCBUndo()
        pcbLayout.boardCutouts.removeAll { $0.id == id }
        pcbLayout.isUserCustomized = true
        pcbLayout.engineVersion = PCBLayout.currentEngineVersion
        savePhysicalLayouts()
    }

    func clearPCBTraces() {
        pushPCBUndo()
        pcbLayout.traces.removeAll()
        pcbLayout.vias.removeAll()
        savePhysicalLayouts()
        notify("Cleared all copper traces and vias")
    }

    func exportGerberZip() {
        let panel = NSSavePanel()
        panel.title = "Export Gerber + Excellon Drill Package"
        panel.nameFieldStringValue = "\(documentTitle)-Gerbers.zip"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let zipData = ManufacturingExporter.makeGerberZip(title: documentTitle, layout: pcbLayout, snapshot: snapshot)
        do {
            try zipData.write(to: url, options: .atomic)
            notify("Exported fab package \(url.lastPathComponent)")
        } catch {
            notify(error.localizedDescription, isError: true)
        }
    }

    func shareGerberZip() {
        let zipData = ManufacturingExporter.makeGerberZip(title: documentTitle, layout: pcbLayout, snapshot: snapshot)
        do {
            let staged = try NativeShareService.stageFile(data: zipData, suggestedFilename: "\(documentTitle)-Gerbers.zip")
            _ = NativeShareService.present(fileURL: staged)
        } catch {
            notify(error.localizedDescription, isError: true)
        }
    }

    func exportTrueScaleLayoutPDF() {
        let panel = NSSavePanel()
        panel.title = "Export 1:1 True-Scale Printable PCB Layout"
        panel.nameFieldStringValue = "\(documentTitle)-1to1-Layout.pdf"
        panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let pdfData = ManufacturingExporter.makeTrueScalePDF(title: documentTitle, layout: pcbLayout, snapshot: snapshot)
        do {
            try pdfData.write(to: url, options: .atomic)
            notify("Saved 1:1 printable PDF \(url.lastPathComponent)")
        } catch {
            notify(error.localizedDescription, isError: true)
        }
    }

    func exportKiCadPCB() {
        syncPhysicalLayoutsIfNeeded()
        let stem = CADMeshExporters.safeFileStem(documentTitle)
        let panel = NSSavePanel()
        panel.title = "Export KiCad PCB (.kicad_pcb)"
        panel.nameFieldStringValue = "\(stem).kicad_pcb"
        panel.allowedContentTypes = [UTType(filenameExtension: "kicad_pcb") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var realPartsMap: [String: RealPartSpec] = [:]
        for (cid, pid) in assignedRealParts {
            if let rp = PartsBinStore.shared.part(id: pid) { realPartsMap[cid] = rp }
        }
        let data = KiCadExporter.exportKiCadPCB(
            title: documentTitle,
            layout: pcbLayout,
            snapshot: snapshot,
            assignedRealParts: realPartsMap
        )
        do {
            try data.write(to: url, options: .atomic)
            notify("Exported KiCad PCB \(url.lastPathComponent)")
        } catch {
            notify(error.localizedDescription, isError: true)
        }
    }
}
