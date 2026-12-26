import Foundation

// MARK: - Core Geometry & Catalog

struct ELabPoint: Codable, Equatable, Hashable, Sendable {
    var x: Double
    var y: Double
}

struct CatalogResponse: Codable, Sendable {
    let parts: [PartSpec]
    let examples: [ExampleInfo]
    let categories: [ExampleCategory]
    let commands: [CapabilitySpec]
    let symbols: [String: [String]]
    let schemas: [String: JSONValue]?
    let modelDefaults: [String: JSONValue]?

    enum CodingKeys: String, CodingKey {
        case parts, examples, categories, commands, symbols, schemas
        case modelDefaults = "model_defaults"
    }
}

struct PartSpec: Codable, Identifiable, Equatable, Sendable {
    let kind: String
    let name: String
    let category: String?
    let summary: String?
    let unit: String?
    let defaultValue: JSONValue?
    let terminals: [String]?

    var id: String { kind }

    var formattedDefault: String? {
        guard let defaultValue else { return nil }
        if let s = defaultValue.stringValue, !s.isEmpty { return s }
        if let d = defaultValue.doubleValue, let unit {
            return EngineeringFormat.value(d, unit: unit)
        }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case kind, name, category, summary, unit, terminals
        case defaultValue = "default_value"
    }
}

struct ExampleCategory: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let count: Int?
}

struct ExampleInfo: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let category: String?
    let summary: String?
    let question: String?
    let expected: String?
    let tryNext: String?
    let limitation: String?

    enum CodingKeys: String, CodingKey {
        case id, title, category, summary, question, expected, limitation
        case tryNext = "try"
    }
}

struct CapabilitySpec: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let summary: String?
    let description: String?
    let mutation: Bool?
    let inputSchema: JSONValue?
    let paramsSchema: JSONValue?
    let params: JSONValue?

    enum CodingKeys: String, CodingKey {
        case id, summary, description, mutation, params
        case inputSchema = "input_schema"
        case paramsSchema = "params_schema"
    }
}

// MARK: - Presentation Envelope

struct StateEnvelope: Codable, Sendable {
    let state: WorkbenchSnapshot
    let workspace: WorkspaceInfo?
    let agent: AgentStatus?
    let instanceID: String?
    let sceneToken: String?
    let scene: SceneModel?
    let sceneLive: LiveSceneFrame?

    enum CodingKeys: String, CodingKey {
        case state, workspace, agent, scene
        case instanceID = "instance_id"
        case sceneToken = "scene_token"
        case sceneLive = "scene_live"
    }
}

struct CommandEnvelope: Codable, Sendable {
    let version: Int?
    let id: String?
    let duplicate: Bool?
    let revision: UInt64?
    let result: JSONValue?
    let snapshotResult: WorkbenchSnapshot?
    let error: CommandFailure?
    let help: DiagnosticHelp?
    let workspace: WorkspaceInfo?
    let agent: AgentStatus?
    let scene: SceneModel?
    let instanceID: String?
    let sceneToken: String?

    enum CodingKeys: String, CodingKey {
        case version, id, duplicate, revision, result, error, help, workspace, agent, scene
        case instanceID = "instance_id"
        case sceneToken = "scene_token"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version)
        id = try c.decodeIfPresent(String.self, forKey: .id)
        duplicate = try c.decodeIfPresent(Bool.self, forKey: .duplicate)
        revision = try c.decodeIfPresent(UInt64.self, forKey: .revision)
        error = try c.decodeIfPresent(CommandFailure.self, forKey: .error)
        help = try c.decodeIfPresent(DiagnosticHelp.self, forKey: .help)
        workspace = try c.decodeIfPresent(WorkspaceInfo.self, forKey: .workspace)
        agent = try c.decodeIfPresent(AgentStatus.self, forKey: .agent)
        scene = try c.decodeIfPresent(SceneModel.self, forKey: .scene)
        instanceID = try c.decodeIfPresent(String.self, forKey: .instanceID)
        sceneToken = try c.decodeIfPresent(String.self, forKey: .sceneToken)
        // When the backend attaches a SceneModel, `result` is a WorkbenchSnapshot: decode directly off-MainActor
        // instead of double-decoding via JSONValue -> Data -> WorkbenchSnapshot on @MainActor!
        if scene != nil, let snap = try? c.decodeIfPresent(WorkbenchSnapshot.self, forKey: .result) {
            snapshotResult = snap
            result = nil
        } else {
            snapshotResult = nil
            result = try c.decodeIfPresent(JSONValue.self, forKey: .result)
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(version, forKey: .version)
        try c.encodeIfPresent(id, forKey: .id)
        try c.encodeIfPresent(duplicate, forKey: .duplicate)
        try c.encodeIfPresent(revision, forKey: .revision)
        if let snapshotResult {
            try c.encode(snapshotResult, forKey: .result)
        } else {
            try c.encodeIfPresent(result, forKey: .result)
        }
        try c.encodeIfPresent(error, forKey: .error)
        try c.encodeIfPresent(help, forKey: .help)
        try c.encodeIfPresent(workspace, forKey: .workspace)
        try c.encodeIfPresent(agent, forKey: .agent)
        try c.encodeIfPresent(scene, forKey: .scene)
        try c.encodeIfPresent(instanceID, forKey: .instanceID)
        try c.encodeIfPresent(sceneToken, forKey: .sceneToken)
    }
}

struct CommandFailure: Codable, Equatable, Sendable {
    let code: String?
    let message: String
}

struct WorkspaceInfo: Codable, Equatable, Sendable {
    var name: String = ""
    var savedSHA: String?
    var projectID: String?
    var recovered: Bool = false
    var savedAt: String?
    var autosavedAt: String?
    var error: String?

    init(name: String = "", savedSHA: String? = nil, projectID: String? = nil, recovered: Bool = false, savedAt: String? = nil, autosavedAt: String? = nil, error: String? = nil) {
        self.name = name
        self.savedSHA = savedSHA
        self.projectID = projectID
        self.recovered = recovered
        self.savedAt = savedAt
        self.autosavedAt = autosavedAt
        self.error = error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        self.savedSHA = try? c.decodeIfPresent(String.self, forKey: .savedSHA)
        self.projectID = try? c.decodeIfPresent(String.self, forKey: .projectID)
        self.recovered = (try? c.decodeIfPresent(Bool.self, forKey: .recovered)) ?? false
        self.savedAt = try? c.decodeIfPresent(String.self, forKey: .savedAt)
        self.autosavedAt = try? c.decodeIfPresent(String.self, forKey: .autosavedAt)
        self.error = try? c.decodeIfPresent(String.self, forKey: .error)
    }

    enum CodingKeys: String, CodingKey {
        case name, recovered, error
        case savedSHA = "saved_sha256"
        case projectID = "project_id"
        case savedAt = "saved_at"
        case autosavedAt = "autosaved_at"
    }
}

struct AgentStatus: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var lastCommand: String?
    var configuration: JSONValue?

    enum CodingKeys: String, CodingKey {
        case enabled, configuration
        case lastCommand = "last_command"
    }
}

// MARK: - Scene Geometry

struct SceneModel: Codable, Equatable, Sendable {
    var ports: [ScenePort]?
    var parts: [ScenePart]
    var wires: [SceneWire]
    var bounds: [Double]
    var markers: [CurrentMarker]?
}

struct ScenePart: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let kind: String
    let name: String
    let terminals: [String]
    let position: ELabPoint
    let value: Double?
    let unit: String?
    let model: String?
    let rotation: Int
    let label: String?
    let sheet: String?
    var switchClosed: Bool?
    var wiperPosition: Double?
    var temperatureC: Double?
    var illuminanceLux: Double?
    let block: CircuitBlock?
    var labels: [SceneLabel]?
    var segments: [String]?
    var lit: [Bool]?
    var paths: [String]
    var pins: [ScenePin]
    var bounds: [Double]
    var valueText: String?
    var dynamic: Bool?

    enum CodingKeys: String, CodingKey {
        case id, kind, name, terminals, position, value, unit, model, rotation, label, sheet, block, labels, segments, lit, paths, pins, bounds, dynamic
        case switchClosed = "switch_closed"
        case wiperPosition = "wiper_position"
        case temperatureC = "temperature_c"
        case illuminanceLux = "illuminance_lux"
        case valueText = "value_text"
    }
}

struct SceneLabel: Codable, Equatable, Sendable {
    let x: Double
    let y: Double
    let text: String
}

struct ScenePin: Codable, Identifiable, Equatable, Sendable {
    let ref: String
    let name: String
    let x: Double
    let y: Double

    var id: String { ref }
}

struct SceneWire: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let from: String
    let to: String
    let connected: Bool
    let port: String?
    let points: [ELabPoint]
}

struct ScenePort: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let target: String
    let terminal: String
    let x: Double
    let y: Double
    let side: Double
    let active: Bool
}

struct CurrentMarker: Codable, Equatable, Sendable {
    let wireID: String?
    let kind: String?
    let at: ELabPoint?
    let x: Double?
    let y: Double?
    let angle: Double?
    let dx: Double?
    let dy: Double?
    let magnitude: Double?

    var point: ELabPoint {
        if let at { return at }
        return ELabPoint(x: x ?? 0, y: y ?? 0)
    }

    enum CodingKeys: String, CodingKey {
        case kind, at, x, y, angle, dx, dy, magnitude
        case wireID = "wire_id"
    }
}

struct LiveSceneFrame: Codable, Equatable, Sendable {
    let markers: [CurrentMarker]?
    let parts: [LiveScenePart]?
}

struct LiveScenePart: Codable, Equatable, Sendable {
    let id: String
    let paths: [String]
    let lit: [Bool]?
}

// MARK: - Snapshot & Core Domain

struct WorkbenchSnapshot: Codable, Sendable {
    var experimentChecks: [ExperimentCheck]?
    var sheets: [SheetModel]?
    var activeSheet: String?
    var scopeView: String?
    var blockClipboardAvailable: Bool?
    var tolerance: ToleranceState?
    var spectrum: SpectrumState?
    var audio: AudioPreview?
    var pulseTimings: [PulseTiming]?
    var verificationInputModes: [String]?
    var liveInputModes: [String]?
    var dcSweep: SweepState?
    var example: ExampleContext?
    var diagnosticPresentation: DiagnosticPresentation?
    var display: CircuitDisplay?
    var measurementInspection: MeasurementInspection?
    var pinnedReadings: [PinnedReading]?
    var limits: CircuitLimits?
    var simulatedComponents: Int?
    var undoEntry: HistoryTip?
    var redoEntry: HistoryTip?
    var actuationRevision: UInt64?
    var sourceSampling: [SourceSamplingAdvice]?
    var sourceWarnings: [DiagnosticItem]?
    var lcSampling: LCSamplingAdvice?
    var recording: RecordingView?
    var verificationSettings: VerificationSettings?
    var operations: [OperationSummary]?
    var selectedOperation: String?
    var lastOperation: String?
    var undoName: String?
    var redoName: String?
    var scope: ScopeState?
    var scopeVisible: Bool?
    var mixed: MixedResult?
    var transient: TransientResult?
    var transientSettings: TransientSettings?
    var document: DocumentState
    var commandRevision: UInt64
    var revision: UInt64
    var electricalRevision: UInt64?
    var components: [ComponentModel]
    var wires: [WireModel]
    var nets: [NetModel]?
    var selected: String?
    var status: String
    var analysis: String?
    var paused: Bool
    var runID: UInt64?
    var result: DCLEDResult?
    var diagnostics: [DiagnosticItem]?
    var canUndo: Bool
    var canRedo: Bool
    var lastActor: String?
    var partCategories: [PartCategory]?
    var model: JSONValue?

    enum CodingKeys: String, CodingKey {
        case sheets, tolerance, spectrum, example, display, limits, recording, operations, scope, mixed, transient, document, revision, components, wires, nets, selected, status, analysis, paused, result, diagnostics, model
        case experimentChecks = "experiment_checks"
        case activeSheet = "active_sheet"
        case scopeView = "scope_view"
        case blockClipboardAvailable = "block_clipboard_available"
        case audio = "audio_preview"
        case pulseTimings = "pulse_timings"
        case verificationInputModes = "verification_input_modes"
        case liveInputModes = "live_input_modes"
        case dcSweep = "dc_sweep"
        case diagnosticPresentation = "diagnostic_presentation"
        case measurementInspection = "measurement_inspection"
        case pinnedReadings = "pinned_readings"
        case simulatedComponents = "simulated_component_count"
        case undoEntry = "undo_entry"
        case redoEntry = "redo_entry"
        case actuationRevision = "actuation_revision"
        case sourceSampling = "source_sampling"
        case sourceWarnings = "source_warnings"
        case lcSampling = "lc_sampling"
        case verificationSettings = "verification_settings"
        case selectedOperation = "selected_operation"
        case lastOperation = "last_operation"
        case undoName = "undo_name"
        case redoName = "redo_name"
        case scopeVisible = "scope_visible"
        case transientSettings = "transient_settings"
        case commandRevision = "command_revision"
        case electricalRevision = "electrical_revision"
        case runID = "run_id"
        case canUndo = "can_undo"
        case canRedo = "can_redo"
        case lastActor = "last_actor"
        case partCategories = "part_categories"
    }
}

struct PartCategory: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
}

struct DocumentState: Codable, Equatable, Sendable {
    var dirty: Bool
    var generation: UInt64
    var formatVersion: Int?
    var recordingCount: Int?
    var path: String?
    var recoveredFrom: String?

    enum CodingKeys: String, CodingKey {
        case dirty, generation, path
        case formatVersion = "format_version"
        case recordingCount = "recording_count"
        case recoveredFrom = "recovered_from"
    }
}

struct SheetModel: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let parent: String?
    let template: String?
}

struct ComponentModel: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let kind: String
    let name: String
    let terminals: [String]
    let position: ELabPoint
    let value: Double?
    let unit: String?
    let model: String?
    let rotation: Int
    let label: String?
    let sheet: String?
    var switchClosed: Bool?
    var wiperPosition: Double?
    var temperatureC: Double?
    var illuminanceLux: Double?
    let initialVoltage: Double?
    let initialCurrent: Double?
    let sine: SineWaveform?
    let pulse: PulseWaveform?
    let block: CircuitBlock?
    let thermal: JSONValue?
    let device: JSONValue?
    let power: JSONValue?

    enum CodingKeys: String, CodingKey {
        case id, kind, name, terminals, position, value, unit, model, rotation, label, sheet, sine, pulse, block, thermal, power
        case switchClosed = "switch_closed"
        case wiperPosition = "wiper_position"
        case temperatureC = "temperature_c"
        case illuminanceLux = "illuminance_lux"
        case initialVoltage = "initial_voltage_v"
        case initialCurrent = "initial_current_a"
        case device = "device_parameters"
    }
}

struct SineWaveform: Codable, Equatable, Sendable {
    var offsetV: Double?
    var amplitudeV: Double?
    var frequencyHz: Double?
    var phaseDeg: Double?

    enum CodingKeys: String, CodingKey {
        case offsetV = "offset_v"
        case amplitudeV = "amplitude_v"
        case frequencyHz = "frequency_hz"
        case phaseDeg = "phase_degrees"
    }
}

struct PulseWaveform: Codable, Equatable, Sendable {
    var lowV: Double?
    var highV: Double?
    var highS: Double?
    var lowS: Double?
    var riseS: Double?
    var fallS: Double?

    enum CodingKeys: String, CodingKey {
        case lowV = "low_v"
        case highV = "high_v"
        case highS = "high_s"
        case lowS = "low_s"
        case riseS = "rise_s"
        case fallS = "fall_s"
    }
}

struct CircuitBlock: Codable, Equatable, Sendable {
    var name: String?
    var members: [String]?
    var expanded: Bool?
    var parameters: [JSONValue]?
}

struct WireModel: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let from: String
    let to: String
    let connected: Bool
    let port: String?
}

struct NetModel: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let terminals: [String]?
    let labels: [String]?
}

struct HistoryTip: Codable, Equatable, Sendable {
    let label: String?
    let actor: String?
}

struct CircuitLimits: Codable, Equatable, Sendable {
    let maxComponents: Int?
    let maxNodes: Int?
    let maxWires: Int?
    let maxSheets: Int?

    enum CodingKeys: String, CodingKey {
        case maxComponents = "simulated_components"
        case maxNodes = "electrical_nodes_including_ground"
        case maxWires = "wires"
        case maxSheets = "max_child_sheets"
    }
}

struct ExampleContext: Codable, Equatable, Sendable {
    let info: ExampleInfo
    let modified: Bool?
    let notes: String?
    let whatIf: String?
    let expected: String?

    enum CodingKeys: String, CodingKey {
        case info, modified, notes, expected
        case whatIf = "what_if"
    }
}

struct DiagnosticItem: Codable, Equatable, Sendable {
    let code: String
    let message: String
    let objectID: String?

    enum CodingKeys: String, CodingKey {
        case code, message
        case objectID = "object_id"
    }
}

struct DiagnosticPresentation: Codable, Equatable, Sendable {
    let detailsVisible: Bool?
    let items: [DiagnosticHelp]

    enum CodingKeys: String, CodingKey {
        case items
        case detailsVisible = "details_visible"
    }
}

struct DiagnosticHelp: Codable, Identifiable, Equatable, Sendable {
    let source: String?
    let code: String
    let severity: String
    let summary: String
    let action: String
    let details: String
    let objects: [String]?
    let terminals: [String]?
    let wires: [String]?

    var id: String { "\(code)-\(summary)" }

    enum CodingKeys: String, CodingKey {
        case source, code, severity, summary, action, details
        case objects = "object_ids"
        case terminals = "terminal_refs"
        case wires = "wire_ids"
    }
}

struct SourceSamplingAdvice: Codable, Equatable, Sendable {
    let id: String?
    let sourceKind: String?
    let targetStepS: Double?
    let recommendedStepS: Double?
    let minimumStepS: Double?
    let unresolved: Bool?
    let canFit: Bool?

    var summaryText: String {
        if let rec = recommendedStepS {
            return "\(id ?? "Source") recommends sample interval ≤ \(EngineeringFormat.time(rec))."
        }
        return "Source waveform needs a finer sample interval."
    }

    enum CodingKeys: String, CodingKey {
        case id, unresolved
        case sourceKind = "source_kind"
        case targetStepS = "target_step_s"
        case recommendedStepS = "recommended_step_s"
        case minimumStepS = "minimum_step_s"
        case canFit = "can_fit"
    }
}

struct LCSamplingAdvice: Codable, Equatable, Sendable {
    let inductorID: String?
    let capacitorID: String?
    let referencePeriodS: Double?
    let recommendedStepS: Double?
    let note: String?
    let canFit: Bool?

    enum CodingKeys: String, CodingKey {
        case note
        case inductorID = "inductor_id"
        case capacitorID = "capacitor_id"
        case referencePeriodS = "reference_period_s"
        case recommendedStepS = "recommended_step_s"
        case canFit = "can_fit"
    }
}

// MARK: - Measurements, Display, Live Simulation

struct DisplayPreferences: Codable, Equatable, Sendable {
    var voltageColor: Bool
    var voltageRange: Double
    var currentCues: Bool
    var currentMotion: Bool
    var reducedMotion: Bool
    var direction: String

    enum CodingKeys: String, CodingKey {
        case direction
        case voltageColor = "voltage_color"
        case voltageRange = "voltage_range_v"
        case currentCues = "current_cues"
        case currentMotion = "current_motion"
        case reducedMotion = "reduced_motion"
    }
}

struct WireDisplay: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let from: String?
    let to: String?
    let voltage: Double?
    let current: Double?
    let state: String?
    let reason: String?
    let color: String?

    enum CodingKeys: String, CodingKey {
        case id, from, to, state, reason, color
        case voltage = "voltage_v"
        case current = "current_a"
    }
}

struct CircuitDisplay: Codable, Equatable, Sendable {
    let preferences: DisplayPreferences
    let time: Double?
    let animate: Bool?
    let wires: [WireDisplay]?

    enum CodingKeys: String, CodingKey {
        case preferences, animate, wires
        case time = "time_s"
    }
}

struct ProbeSpec: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let label: String
    let unit: String
    let positive: String?
    let reference: String?
}

struct MeasurementReading: Codable, Identifiable, Equatable, Sendable {
    let probe: ProbeSpec
    let value: Double?
    let time: Double?
    let state: String?
    let reason: String?
    let display: String?
    let referenceDisplay: String?

    var id: String { probe.id }

    enum CodingKeys: String, CodingKey {
        case probe, value, state, reason, display
        case time = "time_s"
        case referenceDisplay = "reference_display"
    }
}

struct MeasurementTarget: Codable, Equatable, Sendable {
    let kind: String?
    let id: String?
    let anchor: String?
}

struct MeasurementInspection: Codable, Equatable, Sendable {
    let target: MeasurementTarget?
    let resultKind: String?
    let available: Bool?
    let reason: String?
    let readings: [MeasurementReading]?

    enum CodingKeys: String, CodingKey {
        case target, available, reason, readings
        case resultKind = "result_kind"
    }
}

struct PinSpec: Codable, Equatable, Sendable {
    let id: String
    let position: ELabPoint
}

struct PinnedReading: Codable, Identifiable, Equatable, Sendable {
    let definition: PinSpec
    let probe: ProbeSpec
    let value: Double?
    let time: Double?
    let state: String?
    let reason: String?
    let display: String?
    let referenceDisplay: String?

    var id: String { definition.id }

    enum CodingKeys: String, CodingKey {
        case definition, probe, value, state, reason, display
        case time = "time_s"
        case referenceDisplay = "reference_display"
    }
}

struct DCLEDResult: Codable, Equatable, Sendable {
    let currentA: Double?
    let ledID: String?
    let stale: Bool?

    enum CodingKeys: String, CodingKey {
        case stale
        case currentA = "current_a"
        case ledID = "led_id"
    }
}

struct MixedResult: Codable, Equatable, Sendable {
    let timeS: Double?
    let stale: Bool?
    let leds: [LEDState]?

    enum CodingKeys: String, CodingKey {
        case stale, leds
        case timeS = "time_s"
    }
}

struct LEDState: Codable, Equatable, Sendable {
    let id: String
    let currentA: Double?
    let voltageV: Double?
    let powerW: Double?
    let brightness: Double?

    var effectiveBrightness: Double {
        if let b = brightness, b.isFinite { return max(0, min(1, b)) }
        if let i = currentA, i.isFinite, i > 0 {
            return max(0, min(1, i / 0.015))
        }
        return 0
    }

    enum CodingKeys: String, CodingKey {
        case id, brightness
        case currentA = "current_a"
        case voltageV = "voltage_v"
        case powerW = "power_w"
    }
}

struct TransientSample: Codable, Equatable, Sendable {
    let timeS: Double?

    enum CodingKeys: String, CodingKey {
        case timeS = "time_s"
    }
}

struct TransientResult: Codable, Equatable, Sendable {
    let rawTimeS: Double?
    let sample: TransientSample?
    let stale: Bool?
    let inputMode: String?
    let pendingInputMode: String?
    let sourceID: String?

    var timeS: Double? { rawTimeS ?? sample?.timeS }

    enum CodingKeys: String, CodingKey {
        case sample, stale
        case rawTimeS = "time_s"
        case inputMode = "input_mode"
        case pendingInputMode = "pending_input_mode"
        case sourceID = "source_id"
    }
}

struct TransientSettings: Codable, Equatable, Sendable {
    var stepSeconds: Double?
    var highSeconds: Double?
    var lowSeconds: Double?
    var initialVoltage: Double?
    var secondsPerWallSecond: Double?

    enum CodingKeys: String, CodingKey {
        case stepSeconds = "step_s"
        case highSeconds = "high_s"
        case lowSeconds = "low_s"
        case initialVoltage = "initial_voltage_v"
        case secondsPerWallSecond = "seconds_per_wall_second"
    }
}

struct PulseTiming: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let frequencyText: String?
    let dutyText: String?
    let frequencyHz: Double?
    let dutyPercent: Double?
    let rawHighS: Double?
    let rawLowS: Double?
    let periodS: Double?

    var highS: Double? {
        if let rawHighS { return rawHighS }
        guard let p = periodS ?? frequencyHz.flatMap({ $0 > 0 ? 1.0 / $0 : nil }),
              let d = dutyPercent else { return nil }
        return p * (d / 100.0)
    }

    var lowS: Double? {
        if let rawLowS { return rawLowS }
        guard let p = periodS ?? frequencyHz.flatMap({ $0 > 0 ? 1.0 / $0 : nil }),
              let d = dutyPercent else { return nil }
        return p * (1.0 - d / 100.0)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case frequencyText = "frequency_text"
        case dutyText = "duty_text"
        case frequencyHz = "frequency_hz"
        case dutyPercent = "duty_percent"
        case rawHighS = "high_s"
        case rawLowS = "low_s"
        case periodS = "period_s"
    }
}

// MARK: - Scope & Recordings

struct ScopeWindow: Codable, Equatable, Sendable {
    var startS: Double?
    var endS: Double?
    var mode: String?
    var auto: Bool?

    var isAuto: Bool {
        if let mode { return mode == "live" }
        return auto ?? true
    }

    enum CodingKeys: String, CodingKey {
        case mode, auto
        case startS = "start_s"
        case endS = "end_s"
    }
}

struct ScopePoint: Codable, Equatable, Sendable {
    let timeS: Double
    let value: Double

    enum CodingKeys: String, CodingKey {
        case value
        case timeS = "time_s"
    }
}

struct ScopeTrace: Codable, Identifiable, Equatable, Sendable {
    let probe: ProbeSpec
    let points: [ScopePoint]

    var id: String { probe.id }
}

struct ScopeCursor: Codable, Equatable, Sendable {
    let requestedS: Double?
    let timeS: Double?
    let valid: Bool
    let reason: String?

    enum CodingKeys: String, CodingKey {
        case valid, reason
        case requestedS = "requested_s"
        case timeS = "time_s"
    }
}

struct CursorReading: Codable, Identifiable, Equatable, Sendable {
    let probeID: String
    let a: Double
    let b: Double
    let delta: Double

    var id: String { probeID }

    enum CodingKeys: String, CodingKey {
        case a, b, delta
        case probeID = "probe_id"
    }
}

struct ScopeStatistics: Codable, Identifiable, Equatable, Sendable {
    let probeID: String?
    let probe: ProbeSpec?
    let count: Int?
    let min: Double?
    let max: Double?
    let mean: Double?
    let rms: Double?
    let acRMS: Double?
    let peakToPeak: Double?

    var id: String { probeID ?? probe?.id ?? "stat-\(count ?? 0)-\(min ?? 0)-\(max ?? 0)-\(mean ?? 0)" }

    var effectivePeakToPeak: Double? {
        if let pp = peakToPeak, pp.isFinite { return pp }
        if let lo = min, let hi = max, lo.isFinite, hi.isFinite { return Swift.max(0.0, hi - lo) }
        return nil
    }

    var effectiveACRMS: Double? {
        if let ac = acRMS, ac.isFinite { return ac }
        if let r = rms, let m = mean, r.isFinite, m.isFinite {
            return sqrt(Swift.max(0.0, r * r - m * m))
        }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case probe, count, min, max
        case probeID = "probe_id"
        case mean = "sample_mean"
        case rms = "sample_rms"
        case acRMS = "ac_rms"
        case peakToPeak = "peak_to_peak"
    }
}

struct ScopeState: Codable, Equatable, Sendable {
    let window: ScopeWindow?
    let windowValid: Bool?
    let windowReason: String?
    let statistics: [ScopeStatistics]?
    let available: [ProbeSpec]?
    let selected: [String]?
    let traces: [ScopeTrace]?
    let stale: Bool?
    let activeCursor: String?
    let a: ScopeCursor?
    let b: ScopeCursor?
    let deltaSeconds: Double?
    let frequency: Double?
    let readings: [CursorReading]?

    enum CodingKeys: String, CodingKey {
        case window, statistics, available, selected, traces, stale, a, b, readings
        case windowValid = "window_valid"
        case windowReason = "window_reason"
        case activeCursor = "active_cursor"
        case deltaSeconds = "delta_s"
        case frequency = "interval_hz"
    }
}

struct VerificationSettings: Codable, Equatable, Sendable {
    var durationS: Double?
    var stepS: Double?
    var inputMode: String?
    var initialCapacitorVoltage: Double?

    enum CodingKeys: String, CodingKey {
        case durationS = "duration_s"
        case stepS = "sample_step_s"
        case inputMode = "input_mode"
        case initialCapacitorVoltage = "initial_voltage_v"
    }
}

struct OperationSummary: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let kind: String?
    let status: String
    let label: String?
    let durationS: Double?
    let sampleCount: Int?
    let completed: Int?
    let total: Int?
    let progress: Double?
    let kept: Bool?
    let imported: Bool?
    let error: CommandFailure?

    enum CodingKeys: String, CodingKey {
        case id, kind, status, label, progress, imported, error
        case durationS = "requested_duration_s"
        case sampleCount = "sample_count"
        case completed = "completed_steps"
        case total = "total_steps"
        case kept = "kept_in_project"
    }
}

struct VerificationReading: Codable, Identifiable, Equatable, Sendable {
    let probe: ProbeSpec
    let value: Double
    let minimum: Double?
    let maximum: Double?

    var id: String { probe.id }

    enum CodingKeys: String, CodingKey {
        case probe, value
        case minimum = "min"
        case maximum = "max"
    }
}

struct RecordingOverlay: Codable, Equatable, Sendable {
    let id: String
    let originID: String?
    let duration: Double?
    let scope: ScopeState

    enum CodingKeys: String, CodingKey {
        case id, scope
        case originID = "origin_id"
        case duration = "duration_s"
    }
}

struct RecordingStatisticsModel: Codable, Equatable, Sendable {
    let probe: ProbeSpec
    let sampleCount: Int?
    let duration: Double?
    let minimum: Double
    let maximum: Double
    let peakToPeak: Double
    let mean: Double
    let rms: Double
    let acRMS: Double

    enum CodingKeys: String, CodingKey {
        case probe, minimum, maximum
        case sampleCount = "sample_count"
        case duration = "duration_s"
        case peakToPeak = "peak_to_peak"
        case mean = "time_mean"
        case rms = "time_rms"
        case acRMS = "ac_rms"
    }
}

struct StepResponseSettingsModel: Codable, Equatable, Sendable {
    let startS: Double?
    let endS: Double?
    let initialValue: Double?
    let finalValue: Double?
    let toleranceFraction: Double?

    enum CodingKeys: String, CodingKey {
        case startS = "start_s"
        case endS = "end_s"
        case initialValue = "initial_value"
        case finalValue = "final_value"
        case toleranceFraction = "tolerance_fraction"
    }
}

struct StepResponseModel: Codable, Equatable, Sendable {
    let settings: StepResponseSettingsModel?
    let probe: ProbeSpec
    let overshootPercent: Double
    let peakTimeS: Double
    let peakValue: Double
    let settlingDelayS: Double?
    let observedHoldS: Double?
    let settlingReason: String?

    enum CodingKeys: String, CodingKey {
        case settings, probe
        case overshootPercent = "overshoot_percent"
        case peakTimeS = "peak_time_s"
        case peakValue = "peak_value"
        case settlingDelayS = "settling_delay_s"
        case observedHoldS = "observed_hold_s"
        case settlingReason = "settling_reason"
    }
}

struct TimingSampleModel: Codable, Equatable, Sendable {
    let index: Int
    let timeS: Double
    let value: Double

    enum CodingKeys: String, CodingKey {
        case index, value
        case timeS = "time_s"
    }
}

struct TimingCrossingModel: Codable, Identifiable, Equatable, Sendable {
    let direction: String?
    let before: TimingSampleModel?
    let after: TimingSampleModel?

    var id: String { "\(direction ?? "")-\(before?.index ?? 0)-\(after?.index ?? 0)" }
}

struct TimingDurationModel: Codable, Equatable, Sendable {
    let minimumS: Double?
    let maximumS: Double?

    var midpointS: Double? {
        guard let a = minimumS, let b = maximumS else { return minimumS ?? maximumS }
        return (a + b) / 2.0
    }

    enum CodingKeys: String, CodingKey {
        case minimumS = "minimum_s"
        case maximumS = "maximum_s"
    }
}

struct TimingFractionModel: Codable, Equatable, Sendable {
    let minimum: Double?
    let maximum: Double?

    var midpointPercent: Double? {
        guard let a = minimum, let b = maximum else { return nil }
        return ((a + b) / 2.0) * 100.0
    }
}

struct TimingSpacingModel: Codable, Equatable, Sendable {
    let minimumS: Double?
    let maximumS: Double?

    enum CodingKeys: String, CodingKey {
        case minimumS = "minimum_s"
        case maximumS = "maximum_s"
    }
}

struct TimingCycleModel: Codable, Equatable, Sendable {
    let high: TimingDurationModel?
    let low: TimingDurationModel?
    let period: TimingDurationModel?
    let duty: TimingFractionModel?
    let reason: String?

    enum CodingKeys: String, CodingKey {
        case high, low, period, reason
        case duty = "high_fraction"
    }
}

struct RecordingTimingModel: Codable, Equatable, Sendable {
    let probe: ProbeSpec
    let levelSI: Double
    let totalCrossings: Int
    let crossings: [TimingCrossingModel]?
    let firstCycle: TimingCycleModel?
    let highPulse: TimingSpacingModel?
    let lowPulse: TimingSpacingModel?

    enum CodingKeys: String, CodingKey {
        case probe, crossings
        case levelSI = "level_si"
        case totalCrossings = "total_crossings"
        case firstCycle = "first_cycle"
        case highPulse = "first_high_pulse"
        case lowPulse = "first_low_pulse"
    }
}

struct RecordingView: Codable, Equatable, Sendable {
    let id: String
    let originID: String?
    let imported: Bool?
    let viewing: Bool
    let playing: Bool
    let speed: Double
    let index: Int
    let time: Double
    let duration: Double
    let step: Double
    let total: Int
    let lastSampleTime: Double?
    let scope: ScopeState
    let readings: [VerificationReading]?
    let statistics: RecordingStatisticsModel?
    let timing: RecordingTimingModel?
    let stepResponse: StepResponseModel?
    let comparison: JSONValue?
    let referenceOverlay: RecordingOverlay?

    enum CodingKeys: String, CodingKey {
        case id, imported, viewing, playing, scope, readings, timing, comparison
        case originID = "origin_id"
        case speed = "seconds_per_wall_second"
        case index = "sample_index"
        case time = "time_s"
        case duration = "duration_s"
        case step = "sample_step_s"
        case total = "sample_count"
        case lastSampleTime = "last_sample_time_s"
        case statistics = "interval_statistics"
        case stepResponse = "step_response"
        case referenceOverlay = "reference_overlay"
    }
}

// MARK: - Spectrum (FFT), Sweeps, Tolerances, Audio

struct SpectrumBin: Codable, Equatable, Sendable {
    let frequencyHz: Double
    let peak: Double
    let db: Double

    enum CodingKeys: String, CodingKey {
        case peak
        case frequencyHz = "frequency_hz"
        case db = "db_reference_1_unit"
    }
}

struct SpectrumHarmonic: Codable, Identifiable, Equatable, Sendable {
    let order: Int
    let frequencyHz: Double
    let peak: Double

    var id: Int { order }

    enum CodingKeys: String, CodingKey {
        case order, peak
        case frequencyHz = "frequency_hz"
    }
}

struct SpectrumParams: Codable, Equatable, Sendable {
    let id: String?
    let probeID: String?
    let startS: Double?
    let endS: Double?
    let fundamentalHz: Double?
    let samples: Int?
    let harmonics: Int?
    let window: String?

    enum CodingKeys: String, CodingKey {
        case id, samples, harmonics, window
        case probeID = "probe_id"
        case startS = "start_s"
        case endS = "end_s"
        case fundamentalHz = "fundamental_hz"
    }
}

struct LiveSpectrumParams: Codable, Equatable, Sendable {
    let enabled: Bool
    let hold: Bool?
    let probeID: String?
    let window: String?
    let samples: Int?
    let fundamentalHz: Double?
    let harmonics: Int?

    enum CodingKeys: String, CodingKey {
        case enabled, hold, window, samples, harmonics
        case probeID = "probe_id"
        case fundamentalHz = "fundamental_hz"
    }
}

struct SpectrumReading: Codable, Equatable, Sendable {
    let index: Int
    let frequencyHz: Double
    let peak: Double
    let db: Double
    let dbFloored: Bool?

    enum CodingKeys: String, CodingKey {
        case index, peak
        case frequencyHz = "frequency_hz"
        case db = "db_reference_1_unit"
        case dbFloored = "db_floored"
    }
}

struct SpectrumPeak: Codable, Identifiable, Equatable, Sendable {
    let rank: Int
    let reading: SpectrumReading

    var id: Int { rank }
}

struct SpectrumCursor: Codable, Equatable, Sendable {
    let requestedHz: Double?
    let valid: Bool
    let reason: String?
    let reading: SpectrumReading?

    enum CodingKeys: String, CodingKey {
        case valid, reason, reading
        case requestedHz = "requested_hz"
    }
}

struct SpectrumMeasurements: Codable, Equatable, Sendable {
    let source: String?
    let resultID: String?
    let unit: String?
    let visible: Bool?
    let activeCursor: String?
    let peaks: [SpectrumPeak]?
    let a: SpectrumCursor?
    let b: SpectrumCursor?
    let deltaHz: Double?
    let deltaPeak: Double?
    let deltaDB: Double?

    enum CodingKeys: String, CodingKey {
        case source, unit, visible, peaks, a, b
        case resultID = "result_id"
        case activeCursor = "active_cursor"
        case deltaHz = "delta_hz"
        case deltaPeak = "delta_peak"
        case deltaDB = "delta_db"
    }
}

struct LiveSpectrumState: Codable, Equatable, Sendable {
    let measurements: SpectrumMeasurements?
    let settings: LiveSpectrumParams
    let status: String
    let reason: String?
    let runID: UInt64?
    let startS: Double?
    let endS: Double?
    let result: SpectrumResult?

    enum CodingKeys: String, CodingKey {
        case measurements, settings, status, reason, result
        case runID = "run_id"
        case startS = "start_s"
        case endS = "end_s"
    }
}

struct SpectrumResult: Codable, Equatable, Sendable {
    let id: String?
    let settings: SpectrumParams?
    let probe: ProbeSpec?
    let nyquistHz: Double?
    let resolutionHz: Double?
    let mean: Double?
    let bins: [SpectrumBin]?
    let harmonics: [SpectrumHarmonic]?
    let thdPercent: Double?
    let thdReason: String?
    let assumptions: [String]?

    enum CodingKeys: String, CodingKey {
        case id, settings, probe, mean, bins, harmonics, assumptions
        case nyquistHz = "nyquist_hz"
        case resolutionHz = "resolution_hz"
        case thdPercent = "thd_percent"
        case thdReason = "thd_unavailable_reason"
    }
}

struct SpectrumState: Codable, Equatable, Sendable {
    let available: [ProbeSpec]?
    let settings: SpectrumParams?
    let result: SpectrumResult?
    let live: LiveSpectrumState?
    let measurements: SpectrumMeasurements?
}

struct SweepTarget: Codable, Identifiable, Equatable, Sendable {
    let componentID: String
    let parameter: String?
    let label: String
    let unit: String?
    let minimum: Double?
    let maximum: Double?

    var id: String { "\(componentID):\(parameter ?? "")" }

    enum CodingKeys: String, CodingKey {
        case parameter, label, unit, minimum, maximum
        case componentID = "component_id"
    }
}

struct SweepSummary: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let kind: String?
    let status: String
    let completedPoints: Int?
    let totalPoints: Int?
    let kept: Bool?
    let error: CommandFailure?

    enum CodingKeys: String, CodingKey {
        case id, kind, status, error
        case completedPoints = "completed_points"
        case totalPoints = "total_points"
        case kept = "kept_in_project"
    }
}

struct ACBandModel: Codable, Identifiable, Equatable, Sendable {
    let probeID: String
    let peakFrequencyHz: Double
    let peakDB: Double
    let halfPowerHz: [Double]?

    var id: String { probeID }

    enum CodingKeys: String, CodingKey {
        case probeID = "probe_id"
        case peakFrequencyHz = "sampled_peak_hz"
        case peakDB = "sampled_peak_db"
        case halfPowerHz = "half_power_estimates_hz"
    }
}

struct LoopCrossingModel: Codable, Identifiable, Equatable, Sendable {
    let frequencyHz: Double
    let margin: Double

    var id: String { "\(frequencyHz)-\(margin)" }

    enum CodingKeys: String, CodingKey {
        case margin
        case frequencyHz = "frequency_hz"
    }
}

struct LoopMarginsModel: Codable, Equatable, Sendable {
    let method: String?
    let injectionComponent: String?
    let unityCrossingsPhaseMarginDeg: [LoopCrossingModel]?
    let phaseCrossingsGainMarginDB: [LoopCrossingModel]?
    let unityReason: String?
    let phaseReason: String?

    enum CodingKeys: String, CodingKey {
        case method
        case injectionComponent = "injection_component"
        case unityCrossingsPhaseMarginDeg = "unity_crossings_phase_margin_deg"
        case phaseCrossingsGainMarginDB = "phase_crossings_gain_margin_db"
        case unityReason = "unity_reason"
        case phaseReason = "phase_reason"
    }
}

struct SweepPointRow: Codable, Equatable, Sendable {
    let input: Double
    let values: [Double]
}

struct SweepResultModel: Codable, Equatable, Sendable {
    let target: SweepTarget
    let probes: [ProbeSpec]
    let points: [SweepPointRow]
    let startSI: Double?
    let stopSI: Double?
    let spacing: String?
    let acBands: [ACBandModel]?
    let loopMargins: LoopMarginsModel?

    enum CodingKeys: String, CodingKey {
        case target, probes, points, spacing
        case startSI = "start_si"
        case stopSI = "stop_si"
        case acBands = "ac_bands"
        case loopMargins = "loop_margins"
    }
}

struct SweepState: Codable, Equatable, Sendable {
    let settings: JSONValue?
    let targets: [SweepTarget]?
    let available: [ProbeSpec]?
    let operations: [SweepSummary]?
    let selected: String?
    let visible: Bool?
    let traceID: String?
    let cursor: Int?
    let result: SweepResultModel?

    enum CodingKeys: String, CodingKey {
        case settings, targets, operations, visible, result
        case available = "available_probes"
        case selected = "selected_operation"
        case traceID = "trace_id"
        case cursor = "cursor_index"
    }
}

struct ToleranceSettingsModel: Codable, Equatable, Sendable {
    let mode: String?
    let sourceID: String?
    let probeID: String?
    let frequencyHz: Double?
    let trials: Int?
    let seed: UInt64?
    let resistanceFraction: Double?
    let capacitanceFraction: Double?
    let betaFraction: Double?

    enum CodingKeys: String, CodingKey {
        case mode, trials, seed
        case sourceID = "source_id"
        case probeID = "probe_id"
        case frequencyHz = "frequency_hz"
        case resistanceFraction = "resistance_fraction"
        case capacitanceFraction = "capacitance_fraction"
        case betaFraction = "beta_fraction"
    }
}

struct ToleranceTrialModel: Codable, Identifiable, Equatable, Sendable {
    let index: Int
    let value: Double?
    let failure: String?

    var id: Int { index }
}

struct ToleranceStatisticsModel: Codable, Equatable, Sendable {
    let successful: Int
    let failed: Int
    let minimum: Double
    let maximum: Double
    let mean: Double
    let standardDeviation: Double

    enum CodingKeys: String, CodingKey {
        case successful, failed, minimum, maximum, mean
        case standardDeviation = "population_standard_deviation"
    }
}

struct ToleranceResultModel: Codable, Equatable, Sendable {
    let id: String?
    let probe: ProbeSpec
    let settings: ToleranceSettingsModel?
    let trials: [ToleranceTrialModel]
    let statistics: ToleranceStatisticsModel
    let assumptions: [String]?
}

struct ToleranceState: Codable, Equatable, Sendable {
    let id: String?
    let status: String?
    let completed: Int?
    let sourceCurrent: Bool?
    let settings: ToleranceSettingsModel?
    let result: ToleranceResultModel?
    let failure: String?

    enum CodingKeys: String, CodingKey {
        case id, status, completed, settings, result, failure
        case sourceCurrent = "source_current"
    }
}

struct AudioPreview: Codable, Equatable, Sendable {
    let id: String?
    let componentID: String?
    let status: String?
    let playing: Bool?
    let sourceCurrent: Bool?
    let startS: Double?
    let durationS: Double?
    let sampleRateHz: Int?
    let gain: Double?
    let bytes: Int?
    let error: CommandFailure?

    enum CodingKeys: String, CodingKey {
        case id, status, playing, gain, bytes, error
        case componentID = "component_id"
        case sourceCurrent = "source_current"
        case startS = "start_s"
        case durationS = "duration_s"
        case sampleRateHz = "sample_rate_hz"
    }
}

// MARK: - Projects, Experiments, Troubleshoot, Replay, Support

struct ProjectEntry: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let updatedAt: String
    let sha256: String
    let trashed: Bool?
    let retained: Bool?
    let checkpoint: Bool?

    enum CodingKeys: String, CodingKey {
        case id, name, sha256, trashed, retained, checkpoint
        case updatedAt = "updated_at"
    }
}

struct ProjectsResponse: Codable, Sendable {
    let projects: [ProjectEntry]
    let history: [ProjectEntry]
    let workspace: WorkspaceInfo?
}

struct ExperimentCheck: Codable, Identifiable, Equatable, Sendable {
    var name: String
    var probe: String
    var unit: String
    var rule: String
    var level: String
    var duration: String

    var id: String { "\(name)|\(probe)|\(rule)|\(duration)" }

    enum CodingKeys: String, CodingKey {
        case name, probe, unit, rule, level, duration
    }
}

struct VerificationRow: Codable, Equatable, Sendable {
    let index: Int?
    let timeS: Double
    let values: [Double]

    enum CodingKeys: String, CodingKey {
        case index, values
        case timeS = "time_s"
    }
}

struct ExperimentCapture: Codable, Sendable {
    let probe: ProbeSpec
    let rows: [VerificationRow]
}

struct ExperimentCheckEvidence: Codable, Sendable {
    let pass: Bool
    let level: Double
    let before: VerificationRow?
    let after: VerificationRow?
    let minimum: VerificationRow
    let maximum: VerificationRow
}

struct ExperimentCheckResponse: Codable, Sendable {
    let capture: ExperimentCapture
    let evidence: ExperimentCheckEvidence
}

struct CompareChangeResponse: Codable, Sendable {
    let probe: ProbeSpec
    let before: [VerificationRow]
    let after: [VerificationRow]
    let original: String
    let trial: String
}

struct TroubleshootingHint: Codable, Identifiable, Equatable, Sendable {
    let code: String
    let text: String
    let trial: String?

    var id: String { "\(code)-\(text)" }
}

struct TroubleshootTrialResult: Codable, Equatable, Sendable {
    let title: String
    let reading: String
}

struct TroubleshootResponse: Codable, Sendable {
    let hints: [TroubleshootingHint]
    let voltage: Double?
    let reason: String?
    let suggestion: String?
    let trial: TroubleshootTrialResult?
    let trialError: String?

    enum CodingKeys: String, CodingKey {
        case hints, voltage, reason, suggestion, trial
        case trialError = "trial_error"
    }
}

struct ReplaySheet: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let scene: SceneModel
}

struct ReplayCapture: Codable, Sendable {
    let id: String
    let probes: [ProbeSpec]
    let rows: [VerificationRow]
    let sheets: [ReplaySheet]
}

struct ApplicationInfo: Codable, Sendable {
    let name: String?
    let version: String?
    let build: String?
    let sourceCommit: String?
    let goVersion: String?
    let os: String?
    let architecture: String?

    enum CodingKeys: String, CodingKey {
        case name, version, build, os, architecture
        case sourceCommit = "source_commit"
        case goVersion = "go_version"
    }
}

struct SupportReport: Codable, Sendable {
    let schema: Int?
    let createdAt: String?
    let application: ApplicationInfo?
    let engine: JSONValue?
    let limits: CircuitLimits?

    enum CodingKeys: String, CodingKey {
        case schema, application, engine, limits
        case createdAt = "created_at"
    }
}
