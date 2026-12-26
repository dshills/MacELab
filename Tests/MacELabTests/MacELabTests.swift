import XCTest
import PDFKit
@testable import MacELab

final class MacELabTests: XCTestCase {
    func testSVGPathParserHandlesResistorAndArcs() {
        let resistor = SVGPathParser.parse("M-55 0H-34L-28 -10L-17 10L-6 -10L6 10L17 -10L28 10L34 0H55")
        let rBounds = resistor.boundingRect
        XCTAssertEqual(rBounds.minX, -55, accuracy: 0.5)
        XCTAssertEqual(rBounds.maxX, 55, accuracy: 0.5)
        XCTAssertEqual(rBounds.minY, -10, accuracy: 0.5)
        XCTAssertEqual(rBounds.maxY, 10, accuracy: 0.5)

        let sourceCircle = SVGPathParser.parse("M0 -34V-22M0 22V34M-22 0A22 22 0 1 0 22 0A22 22 0 1 0 -22 0")
        let sBounds = sourceCircle.boundingRect
        XCTAssertEqual(sBounds.minY, -34, accuracy: 1.0)
        XCTAssertEqual(sBounds.maxY, 34, accuracy: 1.0)
        XCTAssertEqual(sBounds.minX, -22, accuracy: 1.0)
        XCTAssertEqual(sBounds.maxX, 22, accuracy: 1.0)
    }

    func testEngineeringFormatting() {
        XCTAssertEqual(EngineeringFormat.value(1000, unit: "Ω"), "1 kΩ")
        XCTAssertEqual(EngineeringFormat.value(0.0025, unit: "A"), "2.5 mA")
        XCTAssertEqual(EngineeringFormat.value(1e-6, unit: "F"), "1 µF")
        XCTAssertEqual(EngineeringFormat.time(0.02), "20 ms")
        XCTAssertEqual(EngineeringFormat.value(nil, unit: "V"), "—")
    }

    func testJSONValueRoundTrip() throws {
        let payload: JSONValue = .object([
            "id": .string("R1"),
            "value": .number(1000.5),
            "count": .int(42),
            "closed": .bool(true),
            "pins": .array([.string("1"), .string("2")])
        ])
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
        XCTAssertEqual(decoded, payload)
    }

    @MainActor
    func testLiveEngineCatalogStateAndCommands() async throws {
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine not built yet at \(enginePath)")
        }

        let tempDataDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDataDir) }

        setenv("MACELAB_DATA_DIR", tempDataDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let manager = EngineProcessManager()
        let baseURL = try await manager.start()
        defer { manager.shutdownGracefully() }

        let client = ELabClient(baseURL: baseURL, dataDirectory: tempDataDir)

        // 1. Decode full catalog (61 parts, 89 examples, 200+ commands)
        let catalog = try await client.fetchCatalog()
        XCTAssertGreaterThanOrEqual(catalog.parts.count, 60)
        XCTAssertGreaterThanOrEqual(catalog.examples.count, 85)
        XCTAssertGreaterThanOrEqual(catalog.commands.count, 150)
        XCTAssertFalse(catalog.symbols.isEmpty)

        // 2. Decode initial state & scene
        guard let initial = try await client.fetchState() else {
            return XCTFail("Expected initial state envelope")
        }
        XCTAssertNotNil(initial.scene)
        XCTAssertFalse(initial.state.components.isEmpty)
        XCTAssertFalse(initial.scene?.parts.isEmpty ?? true)

        // 3. Load an example (H-bridge) & verify full decode
        let loadReply = try await client.sendCommand(
            "example.load",
            params: ["id": .string("discrete-hbridge"), "discard_changes": .bool(true)],
            isMutation: true,
            expectedRevision: initial.state.commandRevision,
            expectedGeneration: initial.state.document.generation
        )
        XCTAssertNil(loadReply.error)

        // 4. Fetch updated state & verify full H-bridge scene + Troubleshoot + Compare + Export + Support
        guard let updated = try await client.fetchState() else {
            return XCTFail("Expected updated state")
        }
        XCTAssertEqual(updated.state.example?.info.id, "discrete-hbridge")
        XCTAssertNotNil(updated.scene)
        XCTAssertGreaterThan(updated.scene?.parts.count ?? 0, 5)

        let troubleshoot = try await client.troubleshoot(
            revision: updated.state.commandRevision,
            generation: updated.state.document.generation
        )
        XCTAssertNotNil(troubleshoot.hints)

        let svg = try await client.downloadArtifact(
            kind: "svg",
            revision: updated.state.commandRevision,
            generation: updated.state.document.generation
        )
        XCTAssertTrue(String(decoding: svg, as: UTF8.self).contains("<svg"))

        let report = try await client.fetchDiagnosticReport()
        XCTAssertEqual(report.schema, 1)

        // 5. Verify Projects list & Save (refreshing revision after export command)
        guard let beforeSave = try await client.fetchState() else {
            return XCTFail("Expected refreshed state before save")
        }
        let projects = try await client.listProjects()
        XCTAssertEqual(projects.projects.count, 0)
        let saved = try await client.projectAction(
            action: "save",
            name: "Test H-Bridge",
            revision: beforeSave.state.commandRevision,
            generation: beforeSave.state.document.generation
        )
        XCTAssertEqual(saved.workspace?.name, "Test H-Bridge")

        let projectsAfter = try await client.listProjects()
        XCTAssertEqual(projectsAfter.projects.count, 1)
    }

    @MainActor
    func testLiveAndRecordedSpectrumFFT() async throws {
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine not built yet at \(enginePath)")
        }

        let tempDataDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-fft-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDataDir) }

        setenv("MACELAB_DATA_DIR", tempDataDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let manager = EngineProcessManager()
        let baseURL = try await manager.start()
        defer { manager.shutdownGracefully() }

        let client = ELabClient(baseURL: baseURL, dataDirectory: tempDataDir)
        guard let initial = try await client.fetchState() else {
            return XCTFail("Expected initial state")
        }

        // Load RC circuit (has a clean transient waveform and scope probe v:C1)
        _ = try await client.sendCommand(
            "example.load",
            params: ["id": .string("rc"), "discard_changes": .bool(true)],
            isMutation: true,
            expectedRevision: initial.state.commandRevision,
            expectedGeneration: initial.state.document.generation
        )

        // 1. Test Recorded FFT: capture a 20 ms recording, wait for completion, then run spectrum.analyze
        guard let state1 = try await client.fetchState() else { return XCTFail("Missing state1") }
        _ = try await client.sendCommand(
            "simulation.verify",
            params: [
                "duration_s": .string("20 ms"),
                "sample_step_s": .string("200 us"),
                "probe_ids": .array([.string("v:C1")])
            ],
            isMutation: true,
            expectedRevision: state1.state.commandRevision,
            expectedGeneration: state1.state.document.generation
        )

        var completedID = ""
        for _ in 0..<40 {
            try await Task.sleep(nanoseconds: 50_000_000)
            if let s = try await client.fetchState(),
               let op = s.state.operations?.first(where: { $0.status == "completed" }) {
                completedID = op.id
                break
            }
        }
        XCTAssertFalse(completedID.isEmpty, "Recording should complete")

        guard let state2 = try await client.fetchState() else { return XCTFail("Missing state2") }
        let analyzeReply = try await client.sendCommand(
            "spectrum.analyze",
            params: [
                "id": .string(completedID),
                "probe_id": .string("v:C1"),
                "window": .string("hann"),
                "samples": .int(0),
                "harmonics": .int(5),
                "start_s": .string("0"),
                "end_s": .string("0"),
                "fundamental_hz": .string("0")
            ],
            isMutation: true,
            expectedRevision: state2.state.commandRevision,
            expectedGeneration: state2.state.document.generation
        )
        XCTAssertNil(analyzeReply.error)

        guard let state3 = try await client.fetchState() else { return XCTFail("Missing state3") }
        let recBins = state3.state.spectrum?.result?.bins ?? []
        XCTAssertGreaterThan(recBins.count, 8, "Recorded FFT should produce spectrum bins")
        XCTAssertNotNil(state3.state.spectrum?.measurements)

        // 2. Test Live FFT: enable live FFT and resume simulation to collect frames
        _ = try await client.sendCommand(
            "simulation.resume",
            params: [:],
            isMutation: true,
            expectedRevision: state3.state.commandRevision,
            expectedGeneration: state3.state.document.generation
        )
        guard let state4 = try await client.fetchState() else { return XCTFail("Missing state4") }
        let probe = state4.state.scope?.selected?.first ?? "v:C1"
        let liveReply = try await client.sendCommand(
            "spectrum.live.set",
            params: [
                "enabled": .bool(true),
                "hold": .bool(false),
                "probe_id": .string(probe),
                "window": .string("hann"),
                "samples": .int(0),
                "harmonics": .int(5),
                "fundamental_hz": .string("0")
            ],
            isMutation: true,
            expectedRevision: state4.state.commandRevision,
            expectedGeneration: state4.state.document.generation
        )
        XCTAssertNil(liveReply.error)

        var liveBinsCount = 0
        for _ in 0..<25 {
            try await Task.sleep(nanoseconds: 120_000_000)
            if let s = try await client.fetchState(),
               let bins = s.state.spectrum?.live?.result?.bins, !bins.isEmpty {
                liveBinsCount = bins.count
                break
            }
        }
        XCTAssertGreaterThan(liveBinsCount, 8, "Live FFT should populate spectrum.live.result.bins")
    }

    @MainActor
    func testComprehensiveFeatureParitySuite() async throws {
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine not built yet at \(enginePath)")
        }

        let tempDataDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-full-parity-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDataDir) }

        setenv("MACELAB_DATA_DIR", tempDataDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let manager = EngineProcessManager()
        let baseURL = try await manager.start()
        defer { manager.shutdownGracefully() }

        let client = ELabClient(baseURL: baseURL, dataDirectory: tempDataDir)

        func freshState() async throws -> StateEnvelope {
            guard let s = try await client.fetchState() else {
                throw NSError(domain: "Test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing state"])
            }
            return s
        }

        func cmd(_ name: String, _ params: [String: JSONValue] = [:]) async throws -> CommandEnvelope {
            let s = try await freshState()
            let res = try await client.sendCommand(
                name,
                params: params,
                isMutation: true,
                expectedRevision: s.state.commandRevision,
                expectedGeneration: s.state.document.generation
            )
            XCTAssertNil(res.error, "Command \(name) failed: \(res.error?.message ?? "")")
            return res
        }

        // A. Schematic Editing: place, rotate, move, set value, duplicate, pin reading, display prefs, undo/redo, delete
        _ = try await cmd("example.load", ["id": .string("led"), "discard_changes": .bool(true)])
        _ = try await cmd("component.place", ["kind": .string("resistor"), "position": .object(["x": .number(320), "y": .number(120)])])
        let afterPlace = try await freshState()
        let placedID = try XCTUnwrap(afterPlace.state.selected)
        _ = try await cmd("component.rotate", ["id": .string(placedID)])
        _ = try await cmd("component.move", ["id": .string(placedID), "position": .object(["x": .number(360), "y": .number(120)])])
        _ = try await cmd("component.set", ["id": .string(placedID), "value": .string("4.7 kΩ")])
        _ = try await cmd("component.duplicate", ["id": .string(placedID)])
        _ = try await cmd("object.delete", ["id": .string(placedID)])
        _ = try await cmd("edit.undo")
        _ = try await cmd("edit.redo")

        // Pinned reading add/move/remove + display cues
        _ = try await cmd("measurement.pin.add", ["id": .string("v:D1"), "position": .object(["x": .number(250), "y": .number(-60)])])
        _ = try await cmd("measurement.pin.move", ["id": .string("v:D1"), "position": .object(["x": .number(280), "y": .number(-60)])])
        _ = try await cmd("measurement.pin.remove", ["id": .string("v:D1")])
        _ = try await cmd("display.preferences.set", [
            "voltage_color": .bool(true),
            "voltage_range_v": .number(5),
            "current_cues": .bool(true),
            "current_motion": .bool(true),
            "reduced_motion": .bool(false),
            "direction": .string("conventional")
        ])

        // Wire junction insert
        _ = try await cmd("example.load", ["id": .string("led"), "discard_changes": .bool(true)])
        let ledState = try await freshState()
        if let firstWire = ledState.state.wires.first {
            _ = try await cmd("wire.junction.insert", ["wire_ids": .array([.string(firstWire.id)])])
        }

        // B. DC Sweep + Cursor + Export CSV
        _ = try await cmd("example.load", ["id": .string("led"), "discard_changes": .bool(true)])
        let beforeSweep = try await freshState()
        let target = try XCTUnwrap(beforeSweep.state.dcSweep?.targets?.first)
        _ = try await cmd("sweep.start", ["settings": .object([
            "component_id": .string(target.componentID),
            "parameter": .string(target.parameter ?? "voltage"),
            "start": .string("0 V"),
            "stop": .string("5 V"),
            "spacing": .string("linear"),
            "points": .int(11)
        ])])
        var sweepDone = false
        for _ in 0..<30 {
            try await Task.sleep(nanoseconds: 50_000_000)
            let s = try await freshState()
            if let res = s.state.dcSweep?.result, res.points.count == 11 {
                sweepDone = true
                if let opID = s.state.dcSweep?.selected {
                    _ = try await cmd("sweep.cursor.set", ["operation_id": .string(opID), "index": .int(5)])
                    _ = try await cmd("sweep.keep.set", ["id": .string(opID), "keep": .bool(true)])
                }
                let sAfter = try await freshState()
                let csv = try await client.downloadArtifact(kind: "sweep-csv", revision: sAfter.state.commandRevision, generation: sAfter.state.document.generation)
                XCTAssertFalse(csv.isEmpty)
                break
            }
        }
        XCTAssertTrue(sweepDone, "DC sweep should complete and decode cleanly")

        // C. Transient Controls, Startup, Compare a Change, Experiment Check, Virtual Voltmeter
        _ = try await cmd("example.load", ["id": .string("rc"), "discard_changes": .bool(true)])
        _ = try await cmd("capacitor.initial.set", ["id": .string("C1"), "value": .string("0 V")])
        let rcState = try await freshState()
        let ts = rcState.state.transientSettings
        _ = try await cmd("simulation.transient.set", [
            "step_s": .string("500 us"),
            "high_s": .number(ts?.highSeconds ?? 0.05),
            "low_s": .number(ts?.lowSeconds ?? 0.05),
            "initial_voltage_v": .number(0),
            "seconds_per_wall_second": .number(0.02)
        ])
        _ = try await cmd("simulation.restart")
        _ = try await cmd("simulation.pause")
        _ = try await cmd("simulation.step", ["duration_s": .string("2 ms")])
        _ = try await cmd("simulation.input.set", ["mode": .string("discharge")])
        _ = try await cmd("simulation.input.set", ["mode": .string("auto")])

        let rcFresh = try await freshState()
        let cmp = try await client.compareChange(
            part: "C1", value: "2 uF", probe: "v:C1", durationS: 0.02,
            revision: rcFresh.state.commandRevision, generation: rcFresh.state.document.generation
        )
        XCTAssertFalse(cmp.before.isEmpty)
        XCTAssertFalse(cmp.after.isEmpty)

        let expCheck = ExperimentCheck(name: "C1 rises", probe: "v:C1", unit: "V", rule: "rises", level: "3 V", duration: "20 ms")
        let checkRes = try await client.runExperimentCheck(expCheck, revision: rcFresh.state.commandRevision, generation: rcFresh.state.document.generation)
        XCTAssertTrue(checkRes.evidence.pass)
        let checkData = try JSONEncoder().encode([expCheck])
        let checkArr = try JSONDecoder().decode([JSONValue].self, from: checkData)
        _ = try await cmd("experiment.checks.set", ["checks": .array(checkArr)])

        let rcAfterCheck = try await freshState()
        let meter = try await client.troubleshoot(red: "V1.positive", black: "V1.negative", trial: false, revision: rcAfterCheck.state.commandRevision, generation: rcAfterCheck.state.document.generation)
        XCTAssertNotNil(meter.voltage)

        // D. Recorded Scope Viewer, Stepping, Seeking, Cursor Clear, Schematic Replay & Offline HTML Share
        _ = try await cmd("simulation.verify", [
            "duration_s": .string("10 ms"),
            "sample_step_s": .string("500 us"),
            "probe_ids": .array([.string("v:C1")])
        ])
        var recID = ""
        for _ in 0..<30 {
            try await Task.sleep(nanoseconds: 50_000_000)
            let s = try await freshState()
            if let op = s.state.operations?.first(where: { $0.status == "completed" }) {
                recID = op.id
                break
            }
        }
        XCTAssertFalse(recID.isEmpty)
        _ = try await cmd("operation.select", ["id": .string(recID)])
        _ = try await cmd("recording.view.set", ["mode": .string("recorded")])
        _ = try await cmd("recording.step", ["direction": .string("next")])
        _ = try await cmd("recording.seek", ["index": .int(4)])
        _ = try await cmd("recording.cursor.set", ["cursor": .string("a"), "time_s": .number(0.002)])
        _ = try await cmd("recording.cursor.clear", ["cursor": .string("a")])
        _ = try await cmd("recording.view.set", ["mode": .string("live")])

        let replayState = try await freshState()
        let replay = try await client.loadSchematicReplay(id: recID, revision: replayState.state.commandRevision, generation: replayState.state.document.generation)
        XCTAssertFalse(replay.rows.isEmpty)
        let html = try await client.shareOfflineReplay(id: recID, index: 0, sheet: 0, probe: 0, note: "Test note", includeProject: true, revision: replayState.state.commandRevision, generation: replayState.state.document.generation)
        XCTAssertTrue(String(decoding: html, as: UTF8.self).contains("<!DOCTYPE html") || String(decoding: html, as: UTF8.self).contains("<html"))

        // E. Multi-Sheet Hierarchy: create, rename, move component, open, delete
        _ = try await cmd("sheet.create", ["id": .string("FilterSheet"), "name": .string("Filter"), "parent": .string("")])
        _ = try await cmd("sheet.rename", ["id": .string("FilterSheet"), "name": .string("RC Filter")])
        _ = try await cmd("sheet.open", ["id": .string("")])
        _ = try await cmd("sheet.move", ["ids": .array([.string("C1")]), "sheet": .string("FilterSheet")])
        let sheetState = try await freshState()
        XCTAssertEqual(sheetState.state.sheets?.first?.name, "RC Filter")
        _ = try await cmd("sheet.move", ["ids": .array([.string("C1")]), "sheet": .string("")])
        _ = try await cmd("sheet.open", ["id": .string("")])
        _ = try await cmd("sheet.delete", ["id": .string("FilterSheet")])

        // F. Audio Render & WAV Export
        _ = try await cmd("example.load", ["id": .string("555-tone"), "discard_changes": .bool(true)])
        let toneState = try await freshState()
        let buzzer = try XCTUnwrap(toneState.state.components.first(where: { ["speaker", "piezo", "active-buzzer"].contains($0.kind) }))
        _ = try await cmd("audio.render", ["id": .string(buzzer.id), "start_s": .number(0), "duration_s": .number(0.03), "gain": .number(0.15)])
        var audioID = ""
        for _ in 0..<60 {
            try await Task.sleep(nanoseconds: 100_000_000)
            let s = try await freshState()
            if s.state.audio?.status == "completed", s.state.audio?.sourceCurrent == true, let id = s.state.audio?.id {
                audioID = id
                break
            }
        }
        XCTAssertFalse(audioID.isEmpty, "Audio preview render should complete")
        let audioFresh = try await freshState()
        let wav = try await client.downloadArtifact(kind: "audio-wav", id: audioID, revision: audioFresh.state.commandRevision, generation: audioFresh.state.document.generation)
        XCTAssertTrue(wav.prefix(4) == Data("RIFF".utf8), "Downloaded audio should be valid RIFF WAV")

        // G. Exports (PDF, PNG, .elab), Library Backup, MCP Agent toggle
        let expState = try await freshState()
        let pdf = try await client.downloadArtifact(kind: "pdf", revision: expState.state.commandRevision, generation: expState.state.document.generation)
        XCTAssertTrue(pdf.prefix(4) == Data("%PDF".utf8))
        let expState2 = try await freshState()
        let png = try await client.downloadArtifact(kind: "png", revision: expState2.state.commandRevision, generation: expState2.state.document.generation)
        XCTAssertEqual(Array(png.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
        let expState3 = try await freshState()
        let backupZip = try await client.downloadLibraryBackup(revision: expState3.state.commandRevision, generation: expState3.state.document.generation)
        XCTAssertEqual(Array(backupZip.prefix(2)), [0x50, 0x4B]) // ZIP PK header

        let enabledAgent = try await client.setAgentEnabled(true)
        XCTAssertTrue(enabledAgent.enabled)
        XCTAssertNotNil(enabledAgent.configuration)
        let disabledAgent = try await client.setAgentEnabled(false)
        XCTAssertFalse(disabledAgent.enabled)
    }

    @MainActor
    func testDecodeAll89ExamplesAndRestoredWorkspace() async throws {
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine not built yet")
        }

        // Part 1: If /tmp/macelab-repro exists, verify the real restored workspace decodes cleanly!
        let reproDir = URL(fileURLWithPath: "/tmp/macelab-repro", isDirectory: true)
        if FileManager.default.fileExists(atPath: reproDir.path) {
            setenv("MACELAB_DATA_DIR", reproDir.path, 1)
            setenv("MACELAB_ENGINE_BIN", enginePath, 1)
            let mgr = EngineProcessManager()
            let url = try await mgr.start()
            defer { mgr.shutdownGracefully() }
            let client = ELabClient(baseURL: url, dataDirectory: reproDir)
            _ = try await client.fetchCatalog()
            let env = try await client.fetchState()
            XCTAssertNotNil(env, "Restored workspace state should decode cleanly")
            XCTAssertFalse(env?.scene?.parts.isEmpty ?? true)
        }

        // Part 2: Load and decode ALL 89 examples with voltage colors & current markers enabled!
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-all89-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        setenv("MACELAB_DATA_DIR", tempDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let mgr = EngineProcessManager()
        let url = try await mgr.start()
        defer { mgr.shutdownGracefully() }
        let client = ELabClient(baseURL: url, dataDirectory: tempDir)

        let catalog = try await client.fetchCatalog()
        XCTAssertGreaterThanOrEqual(catalog.examples.count, 89)

        for ex in catalog.examples {
            guard let cur = try await client.fetchState() else {
                return XCTFail("Missing state before loading \(ex.id)")
            }
            let reply = try await client.sendCommand(
                "example.load",
                params: ["id": .string(ex.id), "discard_changes": .bool(true)],
                isMutation: true,
                expectedRevision: cur.state.commandRevision,
                expectedGeneration: cur.state.document.generation
            )
            XCTAssertNil(reply.error, "Failed loading example \(ex.id): \(reply.error?.message ?? "")")

            // Enable voltage color & current markers on every 5th example to stress CurrentMarker decoding too
            if ex.id == "discrete-hbridge" || ex.id == "led" || ex.id == "rc" || ex.id == "amplifier-speaker" || ex.id == "dual-hbridge" {
                if let s = try await client.fetchState() {
                    _ = try await client.sendCommand(
                        "display.preferences.set",
                        params: [
                            "voltage_color": .bool(true),
                            "voltage_range_v": .number(5),
                            "current_cues": .bool(true),
                            "current_motion": .bool(true),
                            "reduced_motion": .bool(false),
                            "direction": .string("conventional")
                        ],
                        isMutation: true,
                        expectedRevision: s.state.commandRevision,
                        expectedGeneration: s.state.document.generation
                    )
                }
            }

            let loaded = try await client.fetchState()
            XCTAssertNotNil(loaded, "State decode failed for example \(ex.id)")
            XCTAssertNotNil(loaded?.scene, "Scene missing for example \(ex.id)")
            XCTAssertFalse(loaded?.scene?.parts.isEmpty ?? true, "Empty parts for example \(ex.id)")
        }
    }

    @MainActor
    func testWorkbenchStoreUIWorkflowsAndRapidClicks() async throws {
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine not built yet")
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-store-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        setenv("MACELAB_DATA_DIR", tempDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore()
        await store.bootstrap()
        defer { store.shutdown() }

        XCTAssertTrue(store.isConnected, "WorkbenchStore should connect cleanly: \(store.startupError ?? "")")
        XCTAssertNotNil(store.snapshot)
        XCTAssertNotNil(store.scene)

        // Rapid simultaneous UI clicks (palette + bolt + play) must NEVER produce a revision conflict!
        store.toggleVoltageColor()
        store.toggleCurrentFlow()
        store.togglePlayPause()

        // Wait for serialized queue to drain via a sentinel read
        _ = await store.runCommand("simulation.pause")
        let errorToasts = store.toasts.filter(\.isError)
        XCTAssertTrue(errorToasts.isEmpty, "Rapid clicks should produce zero error toasts, got: \(errorToasts.map(\.message))")
        XCTAssertEqual(store.snapshot?.display?.preferences.voltageColor, true)
        XCTAssertEqual(store.snapshot?.display?.preferences.currentCues, true)
        XCTAssertEqual(store.snapshot?.display?.preferences.currentMotion, true)

        // Test pre-rotated placement + stepSimulation while running + project save & trash
        store.placementRotation = 90
        store.placePart(kind: "resistor", at: ELabPoint(x: 260, y: 140))
        _ = await store.runCommand("simulation.resume")
        store.stepSimulation()
        // Wait for step command queue to finish
        _ = await store.runCommand("simulation.pause")
        let postErrors = store.toasts.filter(\.isError)
        XCTAssertTrue(postErrors.isEmpty, "Store workflow errors: \(postErrors.map(\.message))")

        // Verify persistence across simulated restart (re-bootstrapping a second WorkbenchStore on same data dir!)
        await store.performProjectSave(name: "Smoke Saved", existingID: nil)
        store.shutdown()

        let store2 = WorkbenchStore()
        await store2.bootstrap()
        defer { store2.shutdown() }
        XCTAssertTrue(store2.isConnected, "Restarted WorkbenchStore with current_cues=true must connect cleanly: \(store2.startupError ?? "")")
        XCTAssertEqual(store2.snapshot?.display?.preferences.currentCues, true)
        XCTAssertEqual(store2.projectsList.count, 1)
    }

    @MainActor
    func testProInstrumentBayBodeToleranceRecordingAnalysisAndWAV() async throws {
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine not built yet")
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-pro-inst-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        setenv("MACELAB_DATA_DIR", tempDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let mgr = EngineProcessManager()
        let url = try await mgr.start()
        defer { mgr.shutdownGracefully() }
        let client = ELabClient(baseURL: url, dataDirectory: tempDir)

        func fresh() async throws -> StateEnvelope {
            guard let s = try await client.fetchState() else { throw NSError(domain: "T", code: 1) }
            return s
        }
        func cmd(_ name: String, _ params: [String: JSONValue] = [:]) async throws {
            let s = try await fresh()
            let r = try await client.sendCommand(name, params: params, isMutation: true, expectedRevision: s.state.commandRevision, expectedGeneration: s.state.document.generation)
            XCTAssertNil(r.error, "\(name) failed: \(r.error?.message ?? "")")
        }

        // 1. AC Bode Sweep (Gain dB + Phase ° + -3 dB acBands)
        try await cmd("example.load", ["id": .string("opamp-bandwidth"), "discard_changes": .bool(true)])
        let sAC = try await fresh()
        let acTarget = try XCTUnwrap(sAC.state.dcSweep?.targets?.first(where: { $0.parameter == "frequency" }))
        try await cmd("sweep.start", ["settings": .object([
            "component_id": .string(acTarget.componentID),
            "parameter": .string("frequency"),
            "start": .string("10 Hz"),
            "stop": .string("100 kHz"),
            "spacing": .string("logarithmic"),
            "points": .int(31)
        ])])
        var gotBode = false
        for _ in 0..<40 {
            try await Task.sleep(nanoseconds: 60_000_000)
            let s = try await fresh()
            if let res = s.state.dcSweep?.result, res.points.count == 31 {
                XCTAssertTrue(res.probes.contains(where: { $0.unit == "dB" }))
                XCTAssertTrue(res.probes.contains(where: { $0.unit == "°" }))
                gotBode = true
                break
            }
        }
        XCTAssertTrue(gotBode, "AC Bode sweep should produce Gain (dB) and Phase (°) probes")

        // 2. Monte Carlo Tolerances (DC mode, 8 trials -> ToleranceResultModel)
        try await cmd("example.load", ["id": .string("led"), "discard_changes": .bool(true)])
        try await cmd("tolerance.run", [
            "mode": .string("dc"),
            "probe_id": .string("v:D1"),
            "trials": .int(8),
            "seed": .int(1),
            "resistance_fraction": .number(0.05),
            "capacitance_fraction": .number(0.1),
            "beta_fraction": .number(0.2)
        ])
        var gotTol = false
        for _ in 0..<40 {
            try await Task.sleep(nanoseconds: 60_000_000)
            let s = try await fresh()
            if let res = s.state.tolerance?.result, res.statistics.successful >= 8 {
                XCTAssertGreaterThanOrEqual(res.statistics.maximum, res.statistics.minimum)
                gotTol = true
                break
            }
        }
        XCTAssertTrue(gotTol, "Monte Carlo tolerance run should decode ToleranceResultModel cleanly")

        // 3. Recording Analysis (Stats, Step Response, Timing, Reference Overlay)
        try await cmd("example.load", ["id": .string("rc"), "discard_changes": .bool(true)])
        var opIDs: [String] = []
        for _ in 0..<2 {
            try await cmd("simulation.verify", [
                "duration_s": .string("20 ms"),
                "sample_step_s": .string("500 us"),
                "probe_ids": .array([.string("v:C1")])
            ])
            for _ in 0..<30 {
                try await Task.sleep(nanoseconds: 50_000_000)
                let s = try await fresh()
                let completed = (s.state.operations ?? []).filter { $0.status == "completed" }.map(\.id)
                if completed.count > opIDs.count {
                    opIDs = completed
                    break
                }
            }
        }
        XCTAssertGreaterThanOrEqual(opIDs.count, 2)
        try await cmd("operation.select", ["id": .string(opIDs[0])])
        try await cmd("recording.view.set", ["mode": .string("recorded")])
        try await cmd("recording.statistics.set", ["id": .string(opIDs[0]), "probe_id": .string("v:C1"), "start_s": .string("0"), "end_s": .string("0.02")])
        try await cmd("recording.step-response.set", ["id": .string(opIDs[0]), "probe_id": .string("v:C1"), "start_s": .string("0"), "end_s": .string("0.02"), "initial_value": .number(0), "final_value": .number(5), "tolerance_fraction": .number(0.02), "minimum_hold_s": .number(0.001)])
        try await cmd("recording.timing.set", ["id": .string(opIDs[0]), "probe_id": .string("v:C1"), "level": .string("2.5"), "direction": .string("rising"), "start_s": .string("0"), "end_s": .string("0.02"), "limit": .int(10)])
        try await cmd("recording.compare.set", ["id": .string(opIDs[0]), "reference_id": .string(opIDs[1]), "time_s": .number(0.005), "show_overlay": .bool(true), "show_statistics": .bool(true)])

        let recState = try await fresh()
        XCTAssertNotNil(recState.state.recording?.statistics)
        XCTAssertNotNil(recState.state.recording?.stepResponse)
        XCTAssertNotNil(recState.state.recording?.timing)
        XCTAssertNotNil(recState.state.recording?.referenceOverlay)

        // 4. WAV Peak Waveform Extractor
        try await cmd("example.load", ["id": .string("555-tone"), "discard_changes": .bool(true)])
        let sTone = try await fresh()
        let bz = try XCTUnwrap(sTone.state.components.first(where: { ["speaker", "piezo", "active-buzzer"].contains($0.kind) }))
        try await cmd("audio.render", ["id": .string(bz.id), "start_s": .number(0), "duration_s": .number(0.03), "gain": .number(0.15)])
        var wavData: Data?
        for _ in 0..<50 {
            try await Task.sleep(nanoseconds: 80_000_000)
            let s = try await fresh()
            if s.state.audio?.status == "completed", let id = s.state.audio?.id {
                wavData = try await client.downloadArtifact(kind: "audio-wav", id: id, revision: s.state.commandRevision, generation: s.state.document.generation)
                break
            }
        }
        let peaks = WorkbenchStore.extractWAVPeaks(from: try XCTUnwrap(wavData), buckets: 64)
        XCTAssertEqual(peaks.count, 64)
        XCTAssertGreaterThan(peaks.max() ?? 0, 0.1)
    }

    /// Upgrade #3 verification: Retina vector thumbnails for all 89 examples + Inline Diagnostic Banner safe trial-on-copy & fitSampling.
    @MainActor
    func testUpgrade3VisualExamplesAndInlineDiagnostics() async throws {
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-upgrade3-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore()
        await store.bootstrap()
        defer { store.shutdown() }

        XCTAssertTrue(store.isConnected, "WorkbenchStore should connect cleanly: \(store.startupError ?? "")")
        let catalog = try XCTUnwrap(store.catalog)

        // 1. Verify Visual Examples Gallery thumbnails cover all examples with valid geometry and vector symbols
        let thumbs = ExampleThumbnailStore.shared.allThumbnails()
        XCTAssertGreaterThanOrEqual(thumbs.count, catalog.examples.count, "Every example should have a pre-generated vector thumbnail")
        for ex in catalog.examples {
            let thumb = try XCTUnwrap(thumbs[ex.id], "Missing thumbnail for example \(ex.id)")
            XCTAssertEqual(thumb.b.count, 4, "Thumbnail bounds must have 4 coordinates for \(ex.id)")
            XCTAssertGreaterThan(thumb.b[2], thumb.b[0], "Bounds width must be positive for \(ex.id)")
            XCTAssertGreaterThan(thumb.b[3], thumb.b[1], "Bounds height must be positive for \(ex.id)")
            XCTAssertFalse(thumb.parts.isEmpty, "Thumbnail must contain parts for \(ex.id)")
            for part in thumb.parts where part.k != "junction" && part.k != "net-label" && part.k != "circuit-block" {
                XCTAssertNotNil(catalog.symbols[part.k], "Unknown symbol kind \(part.k) in thumbnail \(ex.id)")
            }
        }

        // 2. Verify Inline Diagnostic Banner flow: load LED example, delete ground -> diagnostic appears -> Try Fix on Copy works safely
        _ = await store.runCommand("example.load", params: ["id": .string("led"), "discard_changes": .bool(true)])
        let groundComp = try XCTUnwrap(store.snapshot?.components.first(where: { $0.kind == "ground" }))
        _ = await store.runCommand("object.delete", params: ["id": .string(groundComp.id)])

        let diags = store.snapshot?.diagnosticPresentation?.items ?? []
        XCTAssertFalse(diags.isEmpty, "Deleting ground should trigger an inline diagnostic item")
        let compCountBeforeTrial = store.snapshot?.components.count ?? 0

        let trialResp = try await store.runInlineTroubleshootTrial()
        XCTAssertEqual(trialResp.hints.first?.code, "missing-ground", "Troubleshoot should identify missing-ground")
        XCTAssertNotNil(trialResp.trial, "Try Fix on Copy should produce a safe trial copy reading for missing-ground")
        XCTAssertEqual(store.snapshot?.components.count, compCountBeforeTrial, "Try Fix on Copy must not mutate the open drawing")

        // 3. Verify simulation.sampling.fit executes cleanly without errors
        _ = await store.runCommand("example.load", params: ["id": .string("rc"), "discard_changes": .bool(true)])
        let fitEnv = await store.runCommand("simulation.sampling.fit")
        XCTAssertNotNil(fitEnv, "simulation.sampling.fit should succeed cleanly")
    }

    /// Upgrade #4 verification: True Multi-Window independent workspaces sharing one engine + Native Share staging + WindowSessionRegistry.
    @MainActor
    func testUpgrade4MultiWindowIsolationAndShareStaging() async throws {
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-multiwin-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        // 1. Verify primary slot claim & handoff
        let registry = WindowSessionRegistry.shared
        let id1 = UUID()
        let id2 = UUID()
        let id3 = UUID()
        XCTAssertTrue(registry.claimSlot(for: id1))
        XCTAssertFalse(registry.claimSlot(for: id2))
        registry.release(windowID: id1)
        XCTAssertTrue(registry.claimSlot(for: id3))
        registry.release(windowID: id2)
        registry.release(windowID: id3)

        // 2. Boot two independent windows concurrently against ONE shared EngineProcessManager
        let sharedEngine = EngineProcessManager()
        defer { sharedEngine.shutdownGracefully() }

        let win1 = WorkbenchStore(engineManager: sharedEngine, persistCookie: true, ownsEngineLifecycle: false)
        let win2 = WorkbenchStore(engineManager: sharedEngine, persistCookie: false, ownsEngineLifecycle: false)
        defer {
            win1.detachWindow()
            win2.detachWindow()
        }

        async let b1: Void = win1.bootstrap()
        async let b2: Void = win2.bootstrap()
        _ = await (b1, b2)

        XCTAssertTrue(win1.isConnected, "Window 1 should connect: \(win1.startupError ?? "")")
        XCTAssertTrue(win2.isConnected, "Window 2 should connect: \(win2.startupError ?? "")")
        let url1 = await win1.client?.baseURL
        let url2 = await win2.client?.baseURL
        XCTAssertEqual(url1, url2, "Both windows must share the same single local engine URL")

        let tok1 = await win1.client?.currentWorkspaceToken()
        let tok2 = await win2.client?.currentWorkspaceToken()
        XCTAssertNotNil(tok1)
        XCTAssertNotNil(tok2)
        XCTAssertNotEqual(tok1, tok2, "Secondary window must receive an independent elab-workspace session token")

        // 3. Load different circuits side-by-side and verify complete state isolation
        _ = await win1.runCommand("example.load", params: ["id": .string("led"), "discard_changes": .bool(true)])
        _ = await win2.runCommand("example.load", params: ["id": .string("ac-opamp"), "discard_changes": .bool(true)])
        await win1.pollOnce(force: true)
        await win2.pollOnce(force: true)

        XCTAssertEqual(win1.snapshot?.example?.info.id, "led")
        XCTAssertEqual(win2.snapshot?.example?.info.id, "ac-opamp")

        // Closing Window 2 must NOT disturb Window 1 or the shared engine
        win2.detachWindow()
        let win1StillAlive = await win1.runCommand("simulation.pause")
        XCTAssertNotNil(win1StillAlive)
        XCTAssertTrue(sharedEngine.isRunning)

        // 4. Verify Native Share Sheet file staging with PNG artifact & filename sanitization
        let client1 = try XCTUnwrap(win1.client)
        let guards1 = try XCTUnwrap(win1.currentGuards)
        let pngData = try await client1.downloadArtifact(kind: "png", revision: guards1.revision, generation: guards1.generation)
        let stagedURL = try NativeShareService.stageFile(data: pngData, suggestedFilename: "My:Circuit/Test.png")
        defer { try? FileManager.default.removeItem(at: stagedURL.deletingLastPathComponent()) }
        XCTAssertEqual(stagedURL.lastPathComponent, "My-Circuit-Test.png")
        let readBack = try Data(contentsOf: stagedURL)
        XCTAssertEqual(readBack, pngData)
    }

    /// Canvas Pro Tools (#1) & Open Recent (#4): Alignment guides, inline slider math, telemetry badges, and recent circuits store.
    @MainActor
    func testCanvasProToolsAlignmentSliderTelemetryAndRecents() async throws {
        // 1. Magnetic alignment guides (center + pin alignment)
        let partA = ScenePart(
            id: "R1", kind: "resistor", name: "Resistor", terminals: ["1", "2"],
            position: ELabPoint(x: 0, y: 0), value: 1000, unit: "Ω", model: nil, rotation: 0,
            label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil, illuminanceLux: nil,
            block: nil, paths: [],
            pins: [ScenePin(ref: "R1.1", name: "1", x: -55, y: 0), ScenePin(ref: "R1.2", name: "2", x: 55, y: 0)],
            bounds: [-55, -16, 55, 16], valueText: "1 kΩ"
        )
        let partB = ScenePart(
            id: "R2", kind: "resistor", name: "Resistor", terminals: ["1", "2"],
            position: ELabPoint(x: 200, y: 120), value: 1000, unit: "Ω", model: nil, rotation: 0,
            label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil, illuminanceLux: nil,
            block: nil, paths: [],
            pins: [ScenePin(ref: "R2.1", name: "1", x: 145, y: 120), ScenePin(ref: "R2.2", name: "2", x: 255, y: 120)],
            bounds: [145, 104, 255, 136], valueText: "1 kΩ"
        )
        // Drag R2 near y = 4 (within threshold 8 of R1's y = 0) -> should snap cleanly to dy = -120 and emit horizontal guide
        let snapResult = CanvasAlignmentEngine.snap(
            draggedIDs: ["R2"],
            rawDelta: CGSize(width: 2, height: -116),
            originalPositions: ["R2": partB.position],
            allParts: [partA, partB]
        )
        XCTAssertEqual(snapResult.delta.height, -120, accuracy: 0.001)
        XCTAssertTrue(snapResult.guides.contains(where: { $0.axis == .horizontal && abs($0.coord) < 0.001 }))

        // 2. Inline logarithmic slider math
        XCTAssertEqual(InlineValueSliderMath.value(forNormalized: 0, base: 1000), 1000, accuracy: 1e-6)
        XCTAssertEqual(InlineValueSliderMath.value(forNormalized: -1, base: 1000), 100, accuracy: 1e-6)
        XCTAssertEqual(InlineValueSliderMath.value(forNormalized: 1, base: 1000), 10_000, accuracy: 1e-6)
        XCTAssertEqual(InlineValueSliderMath.normalized(forValue: 10_000, base: 1000), 1.0, accuracy: 1e-6)
        XCTAssertTrue(InlineValueSliderMath.commandString(value: 2200, unit: "Ω").contains("2.2"))

        // 3. RecentCircuitsStore persistence, deduplication & clear
        let suiteName = "MacELabTests.Recents.\(UUID().uuidString)"
        let testDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { testDefaults.removePersistentDomain(forName: suiteName) }
        let recents = RecentCircuitsStore(defaults: testDefaults, key: "recent-test")
        recents.recordLibraryProject(id: "p1", name: "Audio Amp")
        recents.recordLibraryProject(id: "p2", name: "Buck Converter")
        recents.recordLibraryProject(id: "p1", name: "Audio Amp") // deduplicates & promotes to top
        XCTAssertEqual(recents.items.count, 2)
        XCTAssertEqual(recents.items.first?.projectID, "p1")
        let reloaded = RecentCircuitsStore(defaults: testDefaults, key: "recent-test")
        XCTAssertEqual(reloaded.items.count, 2)
        recents.clear()
        XCTAssertTrue(recents.items.isEmpty)

        // 4. Live Telemetry Badges against live LED and RC circuits
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else { return }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-telemetry-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore()
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        _ = await store.runCommand("example.load", params: ["id": .string("led"), "discard_changes": .bool(true)])
        let ledPart = try XCTUnwrap(store.scene?.parts.first(where: { $0.kind == "led" }))
        let ledBadge = PartTelemetryBadge.resolve(for: ledPart, snapshot: store.snapshot)
        XCTAssertNotNil(ledBadge, "LED should resolve a live telemetry badge")
        XCTAssertTrue(ledBadge?.text.contains("A") == true)

        _ = await store.runCommand("example.load", params: ["id": .string("rc"), "discard_changes": .bool(true)])
        let capPart = try XCTUnwrap(store.scene?.parts.first(where: { $0.kind == "capacitor" }))
        let capBadge = PartTelemetryBadge.resolve(for: capPart, snapshot: store.snapshot)
        XCTAssertNotNil(capBadge, "Capacitor should resolve a live voltage/charge badge")
        XCTAssertTrue(capBadge?.text.contains("V") == true)
    }

    /// Full Physical Layout Studio verification (Phases 1, 2 & 3):
    /// Resistor color bands, all 61 footprints, Breadboard Auto-Build & Wiring Check,
    /// 2-Layer PCB Auto-Place/Auto-Route/Ratsnest/DRC, Smart BOM, Gerber+Excellon ZIP, 1:1 PDF, and persistence.
    @MainActor
    func testPhysicalLayoutStudioBreadboardPCBGerbersBOMAndDRC() async throws {
        // 1. IEC 60062 Resistor Color Bands
        XCTAssertEqual(ResistorColorBands.description(forOhms: 1000), "Brown–Black–Red–Gold")
        XCTAssertEqual(ResistorColorBands.description(forOhms: 2200), "Red–Red–Red–Gold")
        XCTAssertEqual(ResistorColorBands.description(forOhms: 10_000), "Brown–Black–Orange–Gold")
        XCTAssertEqual(ResistorColorBands.description(forOhms: 470), "Yellow–Violet–Brown–Gold")

        // 2. IPC-2221 ampacity scaling
        let wLow = PCBAutoLayoutEngine.ipc2221RecommendedWidthMM(currentA: 0.1)
        let wHigh = PCBAutoLayoutEngine.ipc2221RecommendedWidthMM(currentA: 2.5)
        XCTAssertGreaterThan(wHigh, wLow)
        XCTAssertGreaterThanOrEqual(wLow, 0.25)

        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-layout-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore()
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)
        let catalog = try XCTUnwrap(store.catalog)

        // 3. Verify Footprint Library maps all 61 component kinds cleanly in both THT & SMD
        for part in catalog.parts where PhysicalFootprintLibrary.isPhysicalPart(kind: part.kind) {
            let tht = PhysicalFootprintLibrary.footprint(kind: part.kind, terminals: part.terminals ?? ["1", "2"], style: .tht)
            let smd = PhysicalFootprintLibrary.footprint(kind: part.kind, terminals: part.terminals ?? ["1", "2"], style: .smd)
            XCTAssertFalse(tht.pads.isEmpty, "THT footprint for \(part.kind) must have pads")
            XCTAssertFalse(smd.pads.isEmpty, "SMD footprint for \(part.kind) must have pads")
        }

        // 4. Breadboard Auto-Build & Continuity Verification across LED, RC, 555 Flasher, and Full Hi-Fi Class-AB
        for exID in ["led", "rc", "555-flasher", "full-class-ab"] {
            _ = await store.runCommand("example.load", params: ["id": .string(exID), "discard_changes": .bool(true)])
            let bb = BreadboardAutoBuilder.autoBuild(from: store.snapshot)
            XCTAssertFalse(bb.placements.isEmpty, "Breadboard should place parts for \(exID)")
            let issues = BreadboardWiringChecker.check(layout: bb, snapshot: store.snapshot)
            XCTAssertTrue(issues.isEmpty, "Auto-built breadboard for \(exID) should pass wiring check cleanly, got: \(issues.map(\.title))")
        }

        // Removing a jumper on LED breadboard must be caught by BreadboardWiringChecker
        _ = await store.runCommand("example.load", params: ["id": .string("led"), "discard_changes": .bool(true)])
        var brokenBB = BreadboardAutoBuilder.autoBuild(from: store.snapshot)
        XCTAssertFalse(brokenBB.jumpers.isEmpty)
        brokenBB.jumpers.removeFirst()
        let brokenIssues = BreadboardWiringChecker.check(layout: brokenBB, snapshot: store.snapshot)
        XCTAssertFalse(brokenIssues.isEmpty, "Removing a required breadboard jumper must trigger a wiring check issue")

        // 5. 2-Layer PCB Auto-Place, Ratsnest, Auto-Route & DRC
        let placedPCB = PCBAutoLayoutEngine.autoPlace(from: store.snapshot)
        XCTAssertGreaterThanOrEqual(placedPCB.placements.count, 3)
        let unroutedBefore = PCBAutoLayoutEngine.computeRatsnest(layout: placedPCB, snapshot: store.snapshot)
        XCTAssertFalse(unroutedBefore.isEmpty, "Unrouted PCB should show ratsnest airwires")

        let routedPCB = PCBAutoLayoutEngine.autoRoute(layout: placedPCB, snapshot: store.snapshot)
        XCTAssertFalse(routedPCB.traces.isEmpty, "Auto-router should create copper traces")
        let unroutedAfter = PCBAutoLayoutEngine.computeRatsnest(layout: routedPCB, snapshot: store.snapshot)
        XCTAssertTrue(unroutedAfter.isEmpty, "Auto-routed LED PCB should have 0 remaining airwires")

        // Moving a part outside the board edge must trigger DRC 'board-edge' error
        var badEdgePCB = routedPCB
        badEdgePCB.placements[0].xMM = 0.5
        let edgeViolations = PCBDrcEngine.runDRC(layout: badEdgePCB, snapshot: store.snapshot)
        XCTAssertTrue(edgeViolations.contains(where: { $0.code == "board-edge" }))

        // 6. Smart BOM CSV & Markdown
        let bomRows = SmartBOMGenerator.rows(from: store.snapshot, pcb: routedPCB)
        XCTAssertFalse(bomRows.isEmpty)
        let csv = SmartBOMGenerator.csv(rows: bomRows)
        XCTAssertTrue(csv.contains("Brown–Black–Red–Gold"))
        let md = SmartBOMGenerator.markdown(title: "LED Circuit", rows: bomRows)
        XCTAssertTrue(md.contains("# Bill of Materials"))

        // 7. Gerber RS-274X + Excellon Drill + Pick-and-Place CPL + DesignReview + Pure-Swift ZIP + 1:1 True-Scale PDF
        let gerberBundle = ManufacturingExporter.generateGerbers(title: "LED", layout: routedPCB, snapshot: store.snapshot)
        XCTAssertEqual(gerberBundle.files.count, 12)
        let fCuText = String(decoding: try XCTUnwrap(gerberBundle.files.first(where: { $0.name == "F_Cu.gbr" })?.data), as: UTF8.self)
        XCTAssertTrue(fCuText.contains("%FSLAX46Y46*%"))
        XCTAssertTrue(fCuText.contains("M02*"))
        let drlText = String(decoding: try XCTUnwrap(gerberBundle.files.first(where: { $0.name == "drill.drl" })?.data), as: UTF8.self)
        XCTAssertTrue(drlText.contains("M48"))
        XCTAssertTrue(drlText.contains("M30"))

        let zipData = ManufacturingExporter.makeGerberZip(title: "LED", layout: routedPCB, snapshot: store.snapshot)
        XCTAssertEqual(Array(zipData.prefix(4)), [0x50, 0x4B, 0x03, 0x04], "Gerber export must be a valid PKZIP archive")

        let pdfData = ManufacturingExporter.makeTrueScalePDF(title: "LED", layout: routedPCB, snapshot: store.snapshot)
        XCTAssertTrue(pdfData.prefix(4) == Data("%PDF".utf8), "1:1 Printable Layout must be a valid PDF")

        // 8. Sidecar Layout Persistence round-trip
        let bundle = SavedPhysicalBundle(breadboard: store.breadboardLayout, pcb: routedPCB)
        PhysicalLayoutStorage.save(bundle: bundle, key: "test_led", dataDirectory: tmpDir)
        let loaded = PhysicalLayoutStorage.load(key: "test_led", dataDirectory: tmpDir)
        XCTAssertEqual(loaded?.pcb.traces.count, routedPCB.traces.count)
    }

    /// Professional-Grade PCB CAD Verification:
    /// True 45° miter geometry & clash detection, 2-layer obstacle-aware A* auto-router,
    /// Front/Back side flip & pad mirroring, per-side courtyard DRC, PCB undo/redo,
    /// Design Rules enforcement, GND copper pour Gerbers (G36*/G37*), B_SilkS.gbr, and PickAndPlace.csv.
    @MainActor
    func testProPCBAStarRouter45MiterFlipSideRulesAndCPL() async throws {
        // 1. True 45° Miter elbow geometry
        let a = PCBPointMM(x: 10, y: 10)
        let b = PCBPointMM(x: 20, y: 14)
        let segH = PCB45Miter.segments(from: a, to: b, horizontalFirst: true)
        XCTAssertEqual(segH.count, 3)
        XCTAssertEqual(segH[1].x, 16, accuracy: 0.001)
        XCTAssertEqual(segH[1].y, 10, accuracy: 0.001)
        // Diagonal leg must be exact 45° (|dx| == |dy|)
        XCTAssertEqual(abs(segH[2].x - segH[1].x), abs(segH[2].y - segH[1].y), accuracy: 0.001)

        let segD = PCB45Miter.segments(from: a, to: b, horizontalFirst: false)
        XCTAssertEqual(segD.count, 3)
        XCTAssertEqual(segD[1].x, 14, accuracy: 0.001)
        XCTAssertEqual(segD[1].y, 14, accuracy: 0.001)

        // 2. Live clearance clash detector
        var clashLayout = PCBLayout()
        clashLayout.designRules = .standardFab
        clashLayout.traces = [
            PCBTrace(id: "T1", netID: "NET_A", layer: .frontCopper, widthMM: 0.35, points: [
                PCBPointMM(x: 15, y: 5), PCBPointMM(x: 15, y: 25)
            ])
        ]
        // Crossing different-net trace on same layer -> clash
        XCTAssertTrue(PCB45Miter.hasClearanceConflict(
            points: [PCBPointMM(x: 10, y: 15), PCBPointMM(x: 20, y: 15)],
            layer: .frontCopper, widthMM: 0.35, netID: "NET_B", layout: clashLayout, snapshot: nil
        ))
        // Different layer (B.Cu) -> no clash
        XCTAssertFalse(PCB45Miter.hasClearanceConflict(
            points: [PCBPointMM(x: 10, y: 15), PCBPointMM(x: 20, y: 15)],
            layer: .backCopper, widthMM: 0.35, netID: "NET_B", layout: clashLayout, snapshot: nil
        ))
        // Same net -> no clash
        XCTAssertFalse(PCB45Miter.hasClearanceConflict(
            points: [PCBPointMM(x: 10, y: 15), PCBPointMM(x: 20, y: 15)],
            layer: .frontCopper, widthMM: 0.35, netID: "NET_A", layout: clashLayout, snapshot: nil
        ))

        // 3. Front vs Back pad mirroring math
        let testPad = FootprintPad(terminalName: "1", pinNumber: 1, xMM: 5.0, yMM: 1.0, drillMM: 0.8, padWidthMM: 1.7, padHeightMM: 1.7, isSquare: false, isSMD: false)
        let frontPl = PCBPlacement(componentID: "R1", xMM: 20, yMM: 20, rotationDeg: 0, footprintStyle: .tht, side: .front)
        let backPl = PCBPlacement(componentID: "R1", xMM: 20, yMM: 20, rotationDeg: 0, footprintStyle: .tht, side: .back)
        XCTAssertEqual(PhysicalNetlistHelper.padWorldPosition(pad: testPad, placement: frontPl).x, 25.0, accuracy: 0.001)
        XCTAssertEqual(PhysicalNetlistHelper.padWorldPosition(pad: testPad, placement: backPl).x, 15.0, accuracy: 0.001)

        // 4. Live engine checks: A* obstacle-avoidance routing, per-side courtyard DRC, undo/redo, Design Rules, Gerbers & CPL
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-pro-pcb-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore()
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        // Auto-route both RC and 555-flasher with 2-layer obstacle-aware A* router
        for exID in ["rc", "555-flasher"] {
            _ = await store.runCommand("example.load", params: ["id": .string(exID), "discard_changes": .bool(true)])
            store.autoPlacePCB()
            store.autoRoutePCB()
            let remaining = PCBAutoLayoutEngine.computeRatsnest(layout: store.pcbLayout, snapshot: store.snapshot)
            XCTAssertTrue(remaining.isEmpty, "A* router should leave 0 unrouted airwires on \(exID), got \(remaining.count)")
            let drc = PCBDrcEngine.runDRC(layout: store.pcbLayout, snapshot: store.snapshot)
            let copperErrors = drc.filter { $0.code == "copper-clearance" || $0.code == "pad-clearance" }
            XCTAssertTrue(copperErrors.isEmpty, "A* router should avoid copper/pad clearance clashes on \(exID), got: \(copperErrors.map(\.title))")
        }

        // PCB Undo / Redo & Front/Back Side Flip + Per-Side Courtyard DRC
        let firstID = try XCTUnwrap(store.pcbLayout.placements.first?.componentID)
        let secondID = try XCTUnwrap(store.pcbLayout.placements.dropFirst().first?.componentID)
        let origPos = PCBPointMM(x: store.pcbLayout.placements[0].xMM, y: store.pcbLayout.placements[0].yMM)

        // Move second part on top of first part (same side -> overlap DRC)
        store.movePCBPart(componentID: secondID, to: origPos)
        XCTAssertTrue(store.canUndoPCB)
        let overlapSameSide = PCBDrcEngine.runDRC(layout: store.pcbLayout, snapshot: store.snapshot)
        XCTAssertTrue(overlapSameSide.contains(where: { $0.code == "courtyard-overlap" }), "Overlapping parts on Front side must trigger courtyard-overlap DRC")

        // Flip second part to Back side -> same XY on opposite sides is now allowed!
        store.flipPCBSide(componentID: secondID)
        XCTAssertEqual(store.pcbLayout.placements.first(where: { $0.componentID == secondID })?.side, .back)
        let overlapOppositeSides = PCBDrcEngine.runDRC(layout: store.pcbLayout, snapshot: store.snapshot)
        XCTAssertFalse(
            overlapOppositeSides.contains(where: { $0.code == "courtyard-overlap" && $0.title.contains(firstID) && $0.title.contains(secondID) }),
            "Components on opposite sides (Front vs Back) must not trigger same-side courtyard overlap"
        )

        // Undo flip -> back to front; Redo flip -> back to back
        store.undoPCB()
        XCTAssertEqual(store.pcbLayout.placements.first(where: { $0.componentID == secondID })?.side, .front)
        XCTAssertTrue(store.canRedoPCB)
        store.redoPCB()
        XCTAssertEqual(store.pcbLayout.placements.first(where: { $0.componentID == secondID })?.side, .back)

        // Design Rules enforcement: adding a trace narrower than Beginner Safe (0.25 mm) must trigger min-trace-width error
        store.updatePCBDesignRules(.beginnerSafe)
        store.pcbLayout.traces.append(PCBTrace(id: "T_THIN", netID: "TEST", layer: .frontCopper, widthMM: 0.12, points: [PCBPointMM(x: 20, y: 20), PCBPointMM(x: 25, y: 20)]))
        let ruleDrc = PCBDrcEngine.runDRC(layout: store.pcbLayout, snapshot: store.snapshot)
        XCTAssertTrue(ruleDrc.contains(where: { $0.code == "min-trace-width" }), "Trace narrower than designRules.minTraceWidthMM must trigger min-trace-width DRC")

        // Manufacturing package checks: B_Cu G36*/G37* copper pour, B_SilkS.gbr, PickAndPlace.csv & DesignReview.md
        let bundle = ManufacturingExporter.generateGerbers(title: "ProPCB", layout: store.pcbLayout, snapshot: store.snapshot)
        XCTAssertEqual(bundle.files.count, 12)
        let bCu = String(decoding: try XCTUnwrap(bundle.files.first(where: { $0.name == "B_Cu.gbr" })?.data), as: UTF8.self)
        XCTAssertTrue(bCu.contains("G36*") && bCu.contains("G37*"), "B_Cu.gbr must emit RS-274X copper pour region G36*..G37* when groundPourEnabled is true")
        let bSilk = String(decoding: try XCTUnwrap(bundle.files.first(where: { $0.name == "B_SilkS.gbr" })?.data), as: UTF8.self)
        XCTAssertTrue(bSilk.contains("M02*"), "B_SilkS.gbr must be emitted as valid Gerber")
        let cpl = String(decoding: try XCTUnwrap(bundle.files.first(where: { $0.name == "PickAndPlace.csv" })?.data), as: UTF8.self)
        XCTAssertTrue(cpl.contains("Designator,Val,Package,Mid X,Mid Y,Rotation,Layer"))
        XCTAssertTrue(cpl.contains(",top"), "PickAndPlace.csv should include top-side placements")
        XCTAssertTrue(cpl.contains(",bottom"), "PickAndPlace.csv should include bottom-side placements after flip")
    }

    /// World-Class Automated Physics-Driven PCB Layout Verification:
    /// Domain classification, 2D thermal diffusion & thermal via cooling, EMI 3W/ground-plane/loop detectors,
    /// simulated-annealing auto-placement, EMI/ground-plane-aware 2-layer A* routing with rip-up & reroute,
    /// thermal & perimeter GND stitching vias across LED, RC, 555 Flasher, AC Op-Amp, H-Bridge, and 39-part Full Class-AB Amp!
    @MainActor
    func testAutomatedPhysicsPCBLayoutEMIThermalAndClassAB() async throws {
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-physics-pcb-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore()
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        // 1. Run 1-click Auto-Optimize across diverse real-world circuits
        let benchmarkCircuits = ["led", "rc", "555-flasher", "ac-opamp", "discrete-hbridge", "full-class-ab"]
        for exID in benchmarkCircuits {
            _ = await store.runCommand("example.load", params: ["id": .string(exID), "discard_changes": .bool(true)])
            store.autoOptimizePCB()

            let drc = PCBDrcEngine.runDRC(layout: store.pcbLayout, snapshot: store.snapshot)
            let layoutErrors = drc.filter {
                $0.code == "board-edge" || $0.code == "mounting-keepout" || $0.code == "courtyard-overlap"
            }
            XCTAssertTrue(layoutErrors.isEmpty, "\(exID) physics auto-placement must have 0 edge/mount/overlap DRC errors, got: \(layoutErrors.map(\.title))")

            let unrouted = PCBAutoLayoutEngine.computeRatsnest(layout: store.pcbLayout, snapshot: store.snapshot)
            XCTAssertTrue(unrouted.isEmpty, "\(exID) auto-optimized PCB must have 0 unrouted airwires, got \(unrouted.count)")

            let copperErrs = drc.filter { $0.code == "copper-clearance" || $0.code == "pad-clearance" }
            XCTAssertTrue(copperErrs.isEmpty, "\(exID) EMI A* router must have 0 copper/pad clearance errors, got: \(copperErrs.map(\.title))")

            let report = PCBPhysicsAnalyzer.analyze(layout: store.pcbLayout, snapshot: store.snapshot)
            XCTAssertGreaterThanOrEqual(report.overallScore, 75, "\(exID) auto-optimized board should score ≥ 75/100, got \(report.overallScore)")
            XCTAssertGreaterThan(report.gndStitchViaCount, 0, "\(exID) should place perimeter EMI GND stitching vias")
        }

        // 2. Verify Full Hi-Fi Class-AB Power Amplifier thermal, matched pairs, islands, strategies & manufacturing checks
        // (full-class-ab is already loaded from the last loop iteration)
        let abReport = PCBPhysicsAnalyzer.analyze(layout: store.pcbLayout, snapshot: store.snapshot)
        XCTAssertGreaterThanOrEqual(store.pcbLayout.placements.count, 30, "Full Class-AB amplifier should place ≥ 30 physical footprints")
        XCTAssertGreaterThan(abReport.thermalViaCount, 0, "Full Class-AB power stage should receive automated thermal via arrays")
        XCTAssertFalse(abReport.matchedPairs.isEmpty, "Full Class-AB amplifier should detect matched differential pair / current mirror")
        XCTAssertFalse(abReport.thermalIslands.isEmpty, "Full Class-AB power stage should generate copper thermal heatsink islands")
        XCTAssertGreaterThan(abReport.maxBoardTempC, 30.0, "Thermal diffusion solver should compute elevated temperature above 25 °C ambient on Class-AB amp")
        XCTAssertGreaterThan(abReport.thermalGrid.maxTempC, abReport.thermalGrid.minTempC, "2D thermal grid should show spatial temperature gradient across board")

        // Verify strategy presets differ meaningfully (Compact smaller than Max Thermal; Ultra-Low EMI denser GND fence)
        let compactBoard = PCBAutoLayoutEngine.autoOptimize(from: store.snapshot, strategy: .compact)
        let thermalBoard = PCBAutoLayoutEngine.autoOptimize(from: store.snapshot, strategy: .maxThermal)
        let emiBoard = PCBAutoLayoutEngine.autoOptimize(from: store.snapshot, strategy: .ultraLowEMI)
        XCTAssertLessThanOrEqual(compactBoard.widthMM * compactBoard.heightMM, thermalBoard.widthMM * thermalBoard.heightMM)
        let emiFence = emiBoard.vias.filter { $0.purpose == .gndStitch }.count
        let compactFence = compactBoard.vias.filter { $0.purpose == .gndStitch }.count
        XCTAssertGreaterThanOrEqual(emiFence, compactFence)

        // Verify thermal vias measurably cool hot components compared to removing them
        var noThermalViaLayout = store.pcbLayout
        noThermalViaLayout.vias.removeAll { $0.purpose == .thermal }
        let hotterReport = PCBPhysicsAnalyzer.analyze(layout: noThermalViaLayout, snapshot: store.snapshot)
        XCTAssertGreaterThanOrEqual(hotterReport.maxBoardTempC, abReport.maxBoardTempC, "Removing thermal vias should increase or maintain peak temperature")

        // 3. Verify EMI & Ground-Return Detectors catch intentionally bad engineering practices
        var badGndLayout = store.pcbLayout
        badGndLayout.groundPourEnabled = false
        let noPourReport = PCBPhysicsAnalyzer.analyze(layout: badGndLayout, snapshot: store.snapshot)
        XCTAssertTrue(noPourReport.findings.contains(where: { $0.code == "gnd-plane-disabled" }))
        XCTAssertLessThan(noPourReport.groundIntegrityScore, abReport.groundIntegrityScore)

        // Long B.Cu trace slotting 2-layer ground plane -> must trigger gnd-plane-slot
        var slottedLayout = store.pcbLayout
        slottedLayout.stackup = .twoLayer
        slottedLayout.traces.append(PCBTrace(
            id: "T_SLOT", netID: "SIG_TEST", layer: .backCopper, widthMM: 0.35,
            points: [PCBPointMM(x: 10, y: 20), PCBPointMM(x: 60, y: 20)]
        ))
        let slotReport = PCBPhysicsAnalyzer.analyze(layout: slottedLayout, snapshot: store.snapshot)
        XCTAssertTrue(slotReport.findings.contains(where: { $0.code == "gnd-plane-slot" }))

        // 4. Verify 14-file 4-Layer Gerber + Drill + CPL + DesignReview.md ZIP builds cleanly for the 39-part Full Class-AB Amp!
        let abBundle = ManufacturingExporter.generateGerbers(title: "FullClassAB", layout: store.pcbLayout, snapshot: store.snapshot)
        XCTAssertEqual(abBundle.files.count, store.pcbLayout.stackup == .fourLayer ? 14 : 12)
        let reviewText = String(decoding: try XCTUnwrap(abBundle.files.first(where: { $0.name == "DesignReview.md" })?.data), as: UTF8.self)
        XCTAssertTrue(reviewText.contains("# PCB Engineering Design Review"))
        XCTAssertTrue(reviewText.contains("## Matched Analog Pairs"))
        XCTAssertTrue(reviewText.contains("## Thermal Hotspots"))
        let abZip = ManufacturingExporter.makeGerberZip(title: "FullClassAB", layout: store.pcbLayout, snapshot: store.snapshot)
        XCTAssertEqual(Array(abZip.prefix(4)), [0x50, 0x4B, 0x03, 0x04])
        XCTAssertGreaterThan(abZip.count, 4000)
    }

    /// Upgrade #3 (Oscilloscope Triggering, A − B Differential Math & One-Click Lab Report PDF) verification.
    @MainActor
    func testScopeEdgeTriggerMathAndLabReportPDF() async throws {
        // 1. Sub-sample rising/falling edge trigger & frequency measurement on a 1 kHz sine wave
        let sampleCount = 400
        let dt = 0.00001 // 10 us -> 4 ms total (4 full 1 kHz cycles)
        let probeA = ProbeSpec(id: "v:OUT", label: "OUT", unit: "V", positive: "R1.1", reference: nil)
        let probeB = ProbeSpec(id: "v:REF", label: "REF", unit: "V", positive: "R2.1", reference: nil)
        var ptsA: [ScopePoint] = []
        var ptsB: [ScopePoint] = []
        for i in 0..<sampleCount {
            let t = Double(i) * dt
            ptsA.append(ScopePoint(timeS: t, value: 5.0 * sin(2.0 * .pi * 1000.0 * t)))
            ptsB.append(ScopePoint(timeS: t, value: 2.0 * sin(2.0 * .pi * 1000.0 * t)))
        }
        let traceA = ScopeTrace(probe: probeA, points: ptsA)
        let traceB = ScopeTrace(probe: probeB, points: ptsB)

        // Rising trigger at +2.5 V
        let trigCfg = ScopeTriggerConfig(enabled: true, sourceProbeID: "v:OUT", slope: .rising, level: 2.5, hasUserSetLevel: true, preTriggerFraction: 0.25)
        let mathCfg = ScopeMathConfig(enabled: true, probeAID: "v:OUT", probeBID: "v:REF")
        let frame = ScopeTriggerEngine.process(traces: [traceA, traceB], trigger: trigCfg, math: mathCfg)

        XCTAssertTrue(frame.isRelativeTime)
        if case .triggered(_, let hz) = frame.status {
            XCTAssertNotNil(hz)
            XCTAssertEqual(hz ?? 0, 1000.0, accuracy: 5.0, "Trigger frequency counter must lock onto 1 kHz sine wave")
        } else {
            XCTFail("Expected .triggered status on 1 kHz sine wave, got \(frame.status)")
        }

        // Verify crossing near t = 0 sits cleanly near level +2.5 V
        let nearZero = frame.traces[0].points.min(by: { abs($0.timeS) < abs($1.timeS) })
        XCTAssertEqual(nearZero?.value ?? 0, 2.5, accuracy: 0.35)

        // Verify falling slope triggers cleanly too
        var fallCfg = trigCfg; fallCfg.slope = .falling
        let fallFrame = ScopeTriggerEngine.process(traces: [traceA, traceB], trigger: fallCfg, math: ScopeMathConfig())
        if case .triggered(_, let hz) = fallFrame.status {
            XCTAssertEqual(hz ?? 0, 1000.0, accuracy: 5.0)
        } else {
            XCTFail("Expected falling-edge trigger lock")
        }

        // Verify out-of-range trigger level falls back cleanly to .autoFreeRun without dropping traces
        var highCfg = trigCfg; highCfg.level = 12.0
        let freeFrame = ScopeTriggerEngine.process(traces: [traceA, traceB], trigger: highCfg, math: ScopeMathConfig())
        XCTAssertEqual(freeFrame.status, .autoFreeRun)
        XCTAssertFalse(freeFrame.isRelativeTime)

        // 2. Verify Differential Math (A − B = 3 sin(ωt) -> Vpp = 6.0 V, RMS ≈ 2.12 V)
        let mathTrace = try XCTUnwrap(frame.mathTrace)
        XCTAssertFalse(mathTrace.points.isEmpty)
        let stats = try XCTUnwrap(frame.mathStats)
        XCTAssertEqual(stats.vpp, 6.0, accuracy: 0.15)
        XCTAssertEqual(stats.rms, 3.0 / sqrt(2.0), accuracy: 0.15)

        // 3. Verify One-Click Lab Report PDF generation against live ELab circuit
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else { return }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-labreport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore()
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        _ = await store.runCommand("example.load", params: ["id": .string("555-flasher"), "discard_changes": .bool(true)])
        store.autoOptimizePCB()

        let client = try XCTUnwrap(store.client)
        let guards = try XCTUnwrap(store.currentGuards)
        let schematicPNG = try await client.downloadArtifact(kind: "png", revision: guards.revision, generation: guards.generation)

        let opts = LabReportOptions(
            title: "555 Timer Oscillator Lab",
            author: "Engineering Bench",
            notes: "Verified stable oscillation with rising-edge trigger and clean 2-layer PCB layout.",
            includeSchematic: true,
            includeScopePlot: true,
            includeSweepOrSpectrum: true,
            includeMeasurementsTable: true,
            includePCBSummary: true
        )
        let pdfData = LabReportExporter.makePDF(
            options: opts,
            snapshot: store.snapshot,
            activeScope: store.activeScope,
            trigger: trigCfg,
            math: mathCfg,
            pcbLayout: store.pcbLayout,
            schematicPNGData: schematicPNG
        )
        XCTAssertTrue(pdfData.prefix(4) == Data("%PDF".utf8), "Lab Report export must be a valid PDF")
        XCTAssertGreaterThan(pdfData.count, 5000, "Lab Report PDF with schematic, plots, table & PCB summary should have rich content")
    }

    /// Primary Master-Designer Benchmark: 12-Transistor, 39-Part Full Hi-Fi Class-AB Power Amplifier PCB Layout.
    /// Verifies Douglas Self / Bob Cordell audio power amplifier PCB rules:
    ///   - Zero DRC errors (0 edge, 0 mount, 0 overlap, 0 unrouted, 0 copper/pad clearance)
    ///   - Unidirectional Left → Right signal flow (VIN → Q1/Q2 → Q5 → Q10 → Q11/Q12 → Q6/Q7 → RL)
    ///   - Split-rail vertical discipline (+VCC upper NPN half, -VEE lower PNP half, complementary symmetry)
    ///   - Douglas Self Blameless Power Entry (VP/VN on output right side, Star Ground on power return)
    ///   - Matched differential pair (Q1/Q2) & current mirror (Q3/Q4) adjacency
    ///   - V_BE multiplier (Q10) thermal coupling to output stage (Q6/Q7)
    ///   - Ultra-short high-Z nodes (Miller C1 near Q5, FEEDBACK divider RF/RG near Q1)
    @MainActor
    func testClassABAmplifierMasterDesignerPCBQuality() async throws {
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-classab-master-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore()
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        _ = await store.runCommand("example.load", params: ["id": .string("full-class-ab"), "discard_changes": .bool(true)])
        store.autoOptimizePCB(strategy: .balanced)

        let layout = store.pcbLayout
        let netInfo = PhysicalNetlistHelper.buildNetInfo(from: store.snapshot)
        let topo = PCBSignalFlowAnalyzer.analyze(snapshot: store.snapshot, netInfo: netInfo)
        let report = PCBPhysicsAnalyzer.analyze(layout: layout, snapshot: store.snapshot)
        let drc = PCBDrcEngine.runDRC(layout: layout, snapshot: store.snapshot)
        let plByID = Dictionary(uniqueKeysWithValues: layout.placements.map { ($0.componentID, $0) })

        let totalCopperMM = layout.traces.reduce(0.0) { $0 + $1.lengthMM }
        let signalVias = layout.vias.filter { $0.purpose == .signal }.count
        let avgVerts = Double(layout.traces.map(\.points.count).reduce(0, +)) / Double(max(1, layout.traces.count))
        print(String(
            format: "[CLASS-AB BENCHMARK] %.0fx%.0f mm | Score %d/100 (T:%d EMI:%d GND:%d Flow:%d DRC:%d) | %d traces (avg %.1f verts, %.0f mm Cu) | Vias: %d sig, %d therm, %d gnd | Peak %.0f°C | Findings: %@",
            layout.widthMM, layout.heightMM, report.overallScore,
            report.thermalScore, report.emiScore, report.groundIntegrityScore, report.signalFlowScore, report.manufacturabilityScore,
            layout.traces.count, avgVerts, totalCopperMM,
            signalVias, report.thermalViaCount, report.gndStitchViaCount, report.maxBoardTempC,
            report.findings.map(\.title).joined(separator: " | ")
        ))

        // 1. Topology Engine must discover all core Class-AB analog motifs purely from the netlist
        XCTAssertEqual(topo.archetype, .audioPowerAmp, "Class-AB must be classified as .audioPowerAmp")
        XCTAssertTrue(topo.isSplitRail, "Class-AB must be detected as split-rail (+VCC / -VEE)")
        XCTAssertTrue(topo.isAudioPowerAmp, "Class-AB must be detected as an audio power amplifier")
        XCTAssertTrue(topo.thermalTrackerIDs.contains("Q10"), "Q10 V_BE multiplier must be detected automatically as thermal tracker")
        XCTAssertTrue(topo.powerOutputDeviceIDs.contains("Q6") && topo.powerOutputDeviceIDs.contains("Q7"), "Q6 & Q7 must be detected as complementary output power stage")
        XCTAssertTrue(topo.complementaryPairs.contains(where: { $0.upperID == "Q6" && $0.lowerID == "Q7" }))
        XCTAssertTrue(topo.complementaryPairs.contains(where: { $0.upperID == "Q11" && $0.lowerID == "Q12" }))
        XCTAssertTrue(topo.horizontalMatchedPairs.contains(where: { ($0.firstID == "Q1" && $0.secondID == "Q2") || ($0.firstID == "Q2" && $0.secondID == "Q1") }))
        XCTAssertTrue(topo.horizontalMatchedPairs.contains(where: { ($0.firstID == "Q3" && $0.secondID == "Q4") || ($0.firstID == "Q4" && $0.secondID == "Q3") }))

        // 2. Zero hard DRC errors & 100% routed
        let hardErrors = drc.filter { $0.severity == "error" }
        XCTAssertTrue(hardErrors.isEmpty, "Class-AB PCB must have ZERO hard DRC errors, got: \(hardErrors.map(\.title))")
        let unrouted = PCBAutoLayoutEngine.computeRatsnest(layout: layout, snapshot: store.snapshot)
        XCTAssertTrue(unrouted.isEmpty, "Class-AB PCB must have 0 unrouted airwires")

        // 3. Unidirectional Left → Right Signal Flow (VIN < Diff Pair < VAS < Output Stage < Load)
        let vin = try XCTUnwrap(plByID["VIN"])
        let q1 = try XCTUnwrap(plByID["Q1"])
        let q2 = try XCTUnwrap(plByID["Q2"])
        let q3 = try XCTUnwrap(plByID["Q3"])
        let q4 = try XCTUnwrap(plByID["Q4"])
        let q5 = try XCTUnwrap(plByID["Q5"])
        let c1 = try XCTUnwrap(plByID["C1"])
        let q10 = try XCTUnwrap(plByID["Q10"])
        let q11 = try XCTUnwrap(plByID["Q11"])
        let q12 = try XCTUnwrap(plByID["Q12"])
        let q6 = try XCTUnwrap(plByID["Q6"])
        let q7 = try XCTUnwrap(plByID["Q7"])
        let rl = try XCTUnwrap(plByID["RL"])
        let vp = try XCTUnwrap(plByID["VP"])
        let vn = try XCTUnwrap(plByID["VN"])
        let midY = layout.heightMM * 0.5

        XCTAssertLessThan(vin.xMM, layout.widthMM * 0.25, "Input VIN must sit on the left input edge")
        XCTAssertLessThan((q1.xMM + q2.xMM) * 0.5, q5.xMM, "Input diff pair Q1/Q2 must precede VAS Q5 left-to-right")
        XCTAssertLessThan(q5.xMM, (q6.xMM + q7.xMM) * 0.5, "VAS Q5 must precede output stage Q6/Q7 left-to-right")
        XCTAssertGreaterThan(rl.xMM, layout.widthMM * 0.72, "Speaker load RL must sit on the right output edge")

        // 4. Douglas Self Blameless Power Supply Rule: VP & VN enter at the RIGHT/OUTPUT side + split-rail top/bottom!
        XCTAssertGreaterThan(vp.xMM, layout.widthMM * 0.65, "Positive rail supply VP must enter on the output half (Douglas Self rule)")
        XCTAssertGreaterThan(vn.xMM, layout.widthMM * 0.65, "Negative rail supply VN must enter on the output half (Douglas Self rule)")
        XCTAssertLessThan(vp.yMM, midY, "Positive supply VP belongs in upper +VCC half")
        XCTAssertGreaterThan(vn.yMM, midY, "Negative supply VN belongs in lower -VEE half")

        // 5. Split-Rail Complementary Push-Pull Vertical Symmetry
        XCTAssertLessThan(q6.yMM, midY, "Upper NPN output Q6 belongs in upper +VCC half")
        XCTAssertGreaterThan(q7.yMM, midY, "Lower PNP output Q7 belongs in lower -VEE half")
        XCTAssertLessThan(q11.yMM, midY, "Upper NPN driver Q11 belongs in upper +VCC half")
        XCTAssertGreaterThan(q12.yMM, midY, "Lower PNP driver Q12 belongs in lower -VEE half")
        XCTAssertLessThanOrEqual(abs(q6.xMM - q7.xMM), 14.0, "Complementary output Q6/Q7 should align vertically")
        XCTAssertLessThanOrEqual(abs(q11.xMM - q12.xMM), 14.0, "Complementary drivers Q11/Q12 should align vertically")

        // 6. Matched Analog Pair Proximity & V_BE Multiplier Thermal Coupling & High-Z Miller Proximity
        XCTAssertLessThanOrEqual(hypot(q1.xMM - q2.xMM, q1.yMM - q2.yMM), 20.0, "Differential pair Q1/Q2 must stay tightly paired")
        XCTAssertLessThanOrEqual(hypot(q3.xMM - q4.xMM, q3.yMM - q4.yMM), 20.0, "Current mirror Q3/Q4 must stay tightly paired")
        let q10ToOut = min(hypot(q10.xMM - q6.xMM, q10.yMM - q6.yMM), hypot(q10.xMM - q7.xMM, q10.yMM - q7.yMM))
        XCTAssertLessThanOrEqual(q10ToOut, 30.0, "V_BE multiplier Q10 must couple thermally near output stage Q6/Q7 (got \(q10ToOut) mm)")
        XCTAssertLessThanOrEqual(hypot(c1.xMM - q5.xMM, c1.yMM - q5.yMM), 22.0, "Miller cap C1 must stay tight beside VAS Q5")

        // 7. Star Ground Hub on power side & high Engineering Score
        let star = try XCTUnwrap(report.starGroundHubMM)
        XCTAssertGreaterThan(star.x, layout.widthMM * 0.60, "Star Ground hub must anchor at the power/output return side")
        XCTAssertEqual(report.signalFlowScore, 100, "Class-AB signal flow & audio topology score should be 100/100")
        XCTAssertGreaterThanOrEqual(report.overallScore, 82, "Class-AB master PCB should score ≥ 82/100, got \(report.overallScore)")

        // 8. Verify stale v1 cached layout on disk auto-upgrades to v2 on sync, while user-customized layout is preserved!
        var staleV1 = store.pcbLayout
        staleV1.widthMM = 138.0
        staleV1.heightMM = 146.0
        staleV1.engineVersion = 1
        staleV1.isUserCustomized = false
        PhysicalLayoutStorage.save(bundle: SavedPhysicalBundle(breadboard: store.breadboardLayout, pcb: staleV1), key: "ex_full-class-ab", dataDirectory: tmpDir)
        store.pcbLayout = staleV1
        store.syncPhysicalLayoutsIfNeeded()
        XCTAssertEqual(store.pcbLayout.engineVersion, PCBLayout.currentEngineVersion, "Stale v1 auto-generated PCB must auto-upgrade to v2")
        XCTAssertLessThan(store.pcbLayout.heightMM, 120.0, "Upgraded Class-AB board should replace old 138x146 naive grid")
    }

    /// Multi-Domain Professional PCB Layout Benchmark across ALL 6 Industry Design Archetypes:
    ///   1. Switching SMPS / Buck (`buck`, `flyback`)
    ///   2. H-Bridge / Motor & Inductive Drive (`discrete-hbridge`, `relay-flasher`)
    ///   3. Galvanic Isolation & Linear PSU (`transformer-supply`, `opto-switch`, `regulator-supply`)
    ///   4. Precision Analog / Photodiode TIA (`photodiode-tia`, `ac-opamp`)
    ///   5. Digital / Mixed-Signal & Counters (`display-counter`, `binary-counter`, `comparator-counter`)
    ///   (6. Audio Power Amp is verified at 100/100 in `testClassABAmplifierMasterDesignerPCBQuality`)
    @MainActor
    func testAllSixProfessionalPCBArchetypes() async throws {
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-archetypes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore()
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        struct CaseSpec {
            let exampleID: String
            let expectedArchetype: PCBDesignArchetype
            let expectIsolationMoat: Bool
            let minScore: Int
        }

        let cases: [CaseSpec] = [
            // 1. Switching SMPS
            CaseSpec(exampleID: "buck", expectedArchetype: .switchingSMPS, expectIsolationMoat: false, minScore: 85),
            CaseSpec(exampleID: "flyback", expectedArchetype: .switchingSMPS, expectIsolationMoat: false, minScore: 85),
            // 2. H-Bridge & Inductive Motor/Relay Drive
            CaseSpec(exampleID: "discrete-hbridge", expectedArchetype: .motorHBridge, expectIsolationMoat: false, minScore: 85),
            CaseSpec(exampleID: "relay-flasher", expectedArchetype: .motorHBridge, expectIsolationMoat: false, minScore: 85),
            // 3. Galvanic Isolation & Linear PSU
            CaseSpec(exampleID: "transformer-supply", expectedArchetype: .isolatedPower, expectIsolationMoat: true, minScore: 85),
            CaseSpec(exampleID: "opto-switch", expectedArchetype: .isolatedPower, expectIsolationMoat: true, minScore: 85),
            CaseSpec(exampleID: "regulator-supply", expectedArchetype: .isolatedPower, expectIsolationMoat: false, minScore: 85),
            // 4. Precision Analog / Photodiode TIA
            CaseSpec(exampleID: "photodiode-tia", expectedArchetype: .precisionAnalog, expectIsolationMoat: false, minScore: 85),
            CaseSpec(exampleID: "ac-opamp", expectedArchetype: .precisionAnalog, expectIsolationMoat: false, minScore: 85),
            // 5. Digital / Mixed-Signal & Counters
            CaseSpec(exampleID: "display-counter", expectedArchetype: .digitalMixedSignal, expectIsolationMoat: false, minScore: 82),
            CaseSpec(exampleID: "binary-counter", expectedArchetype: .digitalMixedSignal, expectIsolationMoat: false, minScore: 82),
            CaseSpec(exampleID: "comparator-counter", expectedArchetype: .digitalMixedSignal, expectIsolationMoat: false, minScore: 82)
        ]

        for c in cases {
            _ = await store.runCommand("example.load", params: ["id": .string(c.exampleID), "discard_changes": .bool(true)])
            store.autoOptimizePCB(strategy: .balanced)

            let layout = store.pcbLayout
            let netInfo = PhysicalNetlistHelper.buildNetInfo(from: store.snapshot)
            let topo = PCBSignalFlowAnalyzer.analyze(snapshot: store.snapshot, netInfo: netInfo)
            let report = PCBPhysicsAnalyzer.analyze(layout: layout, snapshot: store.snapshot)
            let drc = PCBDrcEngine.runDRC(layout: layout, snapshot: store.snapshot)
            let unrouted = PCBAutoLayoutEngine.computeRatsnest(layout: layout, snapshot: store.snapshot)
            let hardErrors = drc.filter { $0.severity == "error" }
            let plByID = Dictionary(uniqueKeysWithValues: layout.placements.map { ($0.componentID, $0) })

            let sigVias = layout.vias.filter { $0.purpose == .signal }.count
            let totalCuMM = layout.traces.reduce(0.0) { $0 + $1.lengthMM }
            print(String(
                format: "[ARCHETYPE %-18s] %-16s | %.0fx%.0f mm | Score %3d/100 (T:%d EMI:%d GND:%d Flow:%d DRC:%d) | %2d traces (%.0f mm Cu) | %d sig vias | Findings: %@",
                (c.exampleID as NSString).utf8String!,
                (topo.archetype.shortLabel as NSString).utf8String!,
                layout.widthMM, layout.heightMM,
                report.overallScore, report.thermalScore, report.emiScore, report.groundIntegrityScore, report.signalFlowScore, report.manufacturabilityScore,
                layout.traces.count, totalCuMM, sigVias,
                report.findings.map(\.code).joined(separator: ",")
            ))

            XCTAssertEqual(topo.archetype, c.expectedArchetype, "\(c.exampleID) should be classified as \(c.expectedArchetype.rawValue), got \(topo.archetype.rawValue)")
            XCTAssertTrue(hardErrors.isEmpty, "\(c.exampleID) must have 0 hard DRC errors, got: \(hardErrors.map(\.title))")
            XCTAssertTrue(unrouted.isEmpty, "\(c.exampleID) must have 0 unrouted airwires")
            XCTAssertGreaterThanOrEqual(report.overallScore, c.minScore, "\(c.exampleID) Engineering Score should be ≥ \(c.minScore), got \(report.overallScore)")

            // Archetype-specific structural verification
            if c.expectIsolationMoat {
                XCTAssertTrue(topo.hasIsolationBarrier, "\(c.exampleID) must detect galvanic isolation barrier")
                let midX = try XCTUnwrap(report.isolationBarrierXMM, "\(c.exampleID) must report isolationBarrierXMM")
                XCTAssertFalse(report.findings.contains(where: { $0.code == "isolation-creepage-breach" }), "\(c.exampleID) must have 0 galvanic creepage breaches")
                for pid in topo.primarySideIDs {
                    if let pl = plByID[pid] {
                        XCTAssertLessThan(pl.xMM, midX - 2.5, "\(c.exampleID) primary part \(pid) must stay strictly left of isolation moat")
                    }
                }
                for sid in topo.secondarySideIDs {
                    if let pl = plByID[sid] {
                        XCTAssertGreaterThan(pl.xMM, midX + 2.5, "\(c.exampleID) secondary part \(sid) must stay strictly right of isolation moat")
                    }
                }
                // Verify no stitching/thermal via sits inside the isolation moat
                for via in layout.vias where via.purpose != .signal {
                    XCTAssertGreaterThanOrEqual(abs(via.xMM - midX), 4.8, "\(c.exampleID) stitching via \(via.id) must stay outside isolation moat")
                }
            }

            if c.exampleID == "buck" {
                XCTAssertNotNil(topo.switchNodeNetID, "Buck converter must automatically detect its high-dV/dt switch node")
                XCTAssertFalse(topo.magneticInductorIDs.isEmpty, "Buck converter must detect switching inductor flux keepout")
                XCTAssertFalse(report.findings.contains(where: { $0.code == "smps-sw-node-long" }), "Buck switch node must stay compact")
            }

            if c.exampleID == "discrete-hbridge" {
                XCTAssertEqual(topo.complementaryPairs.count, 2, "Discrete H-Bridge must automatically detect both Left & Right half-bridge legs")
                XCTAssertFalse(report.findings.contains(where: { $0.code == "hbridge-asymmetry" }), "H-Bridge legs must be vertically aligned")
            }

            if c.exampleID == "photodiode-tia" {
                XCTAssertFalse(topo.highZCriticalNets.isEmpty, "Photodiode TIA must detect high-Z inverting summing junction")
                XCTAssertFalse(report.findings.contains(where: { $0.code == "highz-trace-length" }), "Photodiode TIA inverting summing node must stay ultra-short")
            }

            if c.exampleID == "binary-counter" && topo.alignedLEDBankIDs.count >= 2 {
                let ys = topo.alignedLEDBankIDs.compactMap { plByID[$0]?.yMM }
                if let minY = ys.min(), let maxY = ys.max() {
                    XCTAssertLessThanOrEqual(maxY - minY, 6.0, "Binary counter front-panel LED bit bank should align cleanly in a horizontal row")
                }
            }
        }
    }

    /// Stress-Test Benchmark for the 5 Complex Multi-Stage Pro Examples (21–31 physical parts each):
    ///   1. `isolated-dual-psu`     (.isolatedPower      — 24 parts, Primary|Moat|Secondary, dual cascaded regulators)
    ///   2. `pro-buck-smps`         (.switchingSMPS      — 21 parts, SW snubber + dual-stage Pi LC filter + feedback divider)
    ///   3. `pro-hbridge-motor`     (.motorHBridge       — 25 parts, 4-MOSFET symmetric H + 4 Schottky flybacks + DC motor)
    ///   4. `pro-tia-sensor`        (.precisionAnalog    — 23 parts, ±5 V 3-stage photodiode TIA + active LPF + comparator)
    ///   5. `pro-digital-telemetry` (.digitalMixedSignal — 31 parts, 555 clock + decade counter + 4-LED bank + BCD + 7-seg)
    @MainActor
    func testFiveComplexPCBStressExamples() async throws {
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-stress5-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore()
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        let stressCases: [(id: String, archetype: PCBDesignArchetype, expectMoat: Bool, minScore: Int)] = [
            ("isolated-dual-psu", .isolatedPower, true, 85),
            ("pro-buck-smps", .switchingSMPS, false, 85),
            ("pro-hbridge-motor", .motorHBridge, false, 85),
            ("pro-tia-sensor", .precisionAnalog, false, 85),
            ("pro-digital-telemetry", .digitalMixedSignal, false, 85)
        ]

        for c in stressCases {
            _ = await store.runCommand("example.load", params: ["id": .string(c.id), "discard_changes": .bool(true)])
            store.autoOptimizePCB(strategy: .balanced)

            let layout = store.pcbLayout
            let netInfo = PhysicalNetlistHelper.buildNetInfo(from: store.snapshot)
            let topo = PCBSignalFlowAnalyzer.analyze(snapshot: store.snapshot, netInfo: netInfo)
            let report = PCBPhysicsAnalyzer.analyze(layout: layout, snapshot: store.snapshot)
            let drc = PCBDrcEngine.runDRC(layout: layout, snapshot: store.snapshot)
            let unrouted = PCBAutoLayoutEngine.computeRatsnest(layout: layout, snapshot: store.snapshot)
            let hardErrors = drc.filter { $0.severity == "error" }
            let plByID = Dictionary(uniqueKeysWithValues: layout.placements.map { ($0.componentID, $0) })

            let sigVias = layout.vias.filter { $0.purpose == .signal }.count
            let totalCuMM = layout.traces.reduce(0.0) { $0 + $1.lengthMM }
            let avgVerts = Double(layout.traces.map(\.points.count).reduce(0, +)) / Double(max(1, layout.traces.count))
            print(String(
                format: "[STRESS-5 %-21s] %-16s | %2d parts | %.0fx%.0f mm | Score %3d/100 (T:%d EMI:%d GND:%d Flow:%d DRC:%d) | %2d traces (avg %.1f v, %.0f mm Cu) | %2d sig vias | Findings: %@",
                (c.id as NSString).utf8String!,
                (topo.archetype.shortLabel as NSString).utf8String!,
                layout.placements.count,
                layout.widthMM, layout.heightMM,
                report.overallScore, report.thermalScore, report.emiScore, report.groundIntegrityScore, report.signalFlowScore, report.manufacturabilityScore,
                layout.traces.count, avgVerts, totalCuMM, sigVias,
                report.findings.map(\.code).joined(separator: ",")
            ))

            XCTAssertEqual(topo.archetype, c.archetype, "\(c.id) should be detected as \(c.archetype.rawValue), got \(topo.archetype.rawValue)")
            XCTAssertGreaterThanOrEqual(layout.placements.count, 20, "\(c.id) should be a complex 20+ part PCB")
            XCTAssertTrue(hardErrors.isEmpty, "\(c.id) must have 0 hard DRC errors, got: \(hardErrors.map(\.title))")
            XCTAssertTrue(unrouted.isEmpty, "\(c.id) must have 0 unrouted airwires")
            XCTAssertGreaterThanOrEqual(report.overallScore, c.minScore, "\(c.id) Engineering Score should be ≥ \(c.minScore), got \(report.overallScore)")

            if c.expectMoat {
                let midX = try XCTUnwrap(report.isolationBarrierXMM)
                XCTAssertFalse(report.findings.contains(where: { $0.code == "isolation-creepage-breach" }))
                for pid in topo.primarySideIDs {
                    if let pl = plByID[pid] { XCTAssertLessThan(pl.xMM, midX - 2.5, "\(c.id) primary \(pid) crossed moat") }
                }
                for sid in topo.secondarySideIDs {
                    if let pl = plByID[sid] { XCTAssertGreaterThan(pl.xMM, midX + 2.5, "\(c.id) secondary \(sid) crossed moat") }
                }
            }
            if c.id == "pro-buck-smps" {
                XCTAssertNotNil(topo.switchNodeNetID)
                XCTAssertGreaterThanOrEqual(topo.magneticInductorIDs.count, 2, "Pi-filter buck must detect both L1 & L2 magnetic inductors")
            }
            if c.id == "pro-hbridge-motor" {
                XCTAssertEqual(topo.complementaryPairs.count, 2, "4-MOSFET motor drive must detect both half-bridge legs")
            }
            if c.id == "pro-tia-sensor" {
                XCTAssertGreaterThanOrEqual(topo.highZCriticalNets.count, 2, "3-stage TIA must detect high-Z summing nodes for both U1 & U2")
            }
            if c.id == "pro-digital-telemetry" {
                XCTAssertEqual(topo.alignedLEDBankIDs.count, 4, "Digital telemetry must detect 4-bit LED bank D0..D3")
                let ys = topo.alignedLEDBankIDs.compactMap { plByID[$0]?.yMM }
                if let minY = ys.min(), let maxY = ys.max() {
                    XCTAssertLessThanOrEqual(maxY - minY, 6.0, "Digital telemetry front-panel 4-LED bank must align horizontally")
                }
            }
        }
    }

    /// Complex Electronics Scalability Benchmark:
    ///   - Verifies automatic 4-Layer Stackup engagement (`F.Cu / In1.Cu GND / In2.Cu PWR / B.Cu`) on complex boards
    ///   - Verifies 14-file 4-Layer Gerber export (`In1_Cu.gbr`, `In2_Cu.gbr`)
    ///   - Verifies 2-Layer <-> 4-Layer stackup toggle routes cleanly with 0 hard DRC errors on both
    ///   - Stress-tests a 52-part multi-stage mixed-signal system (dual regulators + 2 op-amps + 555 + counter + decoder + 7-seg + 8-LED bar)
    @MainActor
    func testComplexElectronics4LayerSteinerAnd52PartScale() async throws {
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-4layer52-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore()
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        // 1. Verify automatic 4-Layer Stackup + In2.Cu power routing + 14-file Gerber ZIP on 31-part `pro-digital-telemetry`
        _ = await store.runCommand("example.load", params: ["id": .string("pro-digital-telemetry"), "discard_changes": .bool(true)])
        store.autoOptimizePCB(strategy: .balanced)
        XCTAssertEqual(store.pcbLayout.stackup, .fourLayer, "Complex 31-part board must auto-engage 4-Layer stackup")
        let innerPwrTraces = store.pcbLayout.traces.filter { $0.layer == .innerPower }
        XCTAssertFalse(innerPwrTraces.isEmpty, "4-Layer stackup must route power distribution on In2.Cu")
        let bundle4L = ManufacturingExporter.generateGerbers(title: "Telemetry4L", layout: store.pcbLayout, snapshot: store.snapshot)
        let names4L = Set(bundle4L.files.map(\.name))
        XCTAssertTrue(names4L.contains("In1_Cu.gbr"), "4-Layer Gerber bundle must include In1_Cu.gbr")
        XCTAssertTrue(names4L.contains("In2_Cu.gbr"), "4-Layer Gerber bundle must include In2_Cu.gbr")
        XCTAssertEqual(bundle4L.files.count, 14, "4-Layer Gerber package should contain 14 files")

        // 2. Verify switching back to 2-Layer routes cleanly with 0 hard DRC errors too!
        store.mutatePCBLayout { $0.stackup = .twoLayer }
        store.autoRoutePCB()
        let drc2L = PCBDrcEngine.runDRC(layout: store.pcbLayout, snapshot: store.snapshot).filter { $0.severity == "error" }
        XCTAssertTrue(drc2L.isEmpty, "2-Layer manual override on pro-digital-telemetry must still have 0 hard DRC errors, got: \(drc2L.map(\.title))")
        let bundle2L = ManufacturingExporter.generateGerbers(title: "Telemetry2L", layout: store.pcbLayout, snapshot: store.snapshot)
        XCTAssertEqual(bundle2L.files.count, 12, "2-Layer Gerber package should contain 12 files")

        // 3. Synthetic 52-Part Multi-Stage Mixed-Signal Board Scale Benchmark (reuses shared IndustrialPCBExamples builder)
        let baseSnap = try XCTUnwrap(store.snapshot)
        let syntheticSnap = try XCTUnwrap(IndustrialPCBExamples.buildSnapshot(id: "scale-52-controller", base: baseSnap))

        let pcb52 = PCBAutoLayoutEngine.autoOptimize(from: syntheticSnap, existing: nil, strategy: .balanced)
        let drc52 = PCBDrcEngine.runDRC(layout: pcb52, snapshot: syntheticSnap)
        let hardErr52 = drc52.filter { $0.severity == "error" }
        let unrouted52 = PCBAutoLayoutEngine.computeRatsnest(layout: pcb52, snapshot: syntheticSnap)
        let rep52 = PCBPhysicsAnalyzer.analyze(layout: pcb52, snapshot: syntheticSnap)
        let sigVias52 = pcb52.vias.filter { $0.purpose == .signal }.count
        let cu52 = pcb52.traces.reduce(0.0) { $0 + $1.lengthMM }
        print(String(
            format: "[SCALE-52 BENCHMARK] %@ | %d parts (%d back SMD) | %.0fx%.0f mm | Score %d/100 (T:%d EMI:%d GND:%d Flow:%d DRC:%d) | %d traces (%.0f mm Cu) | %d sig vias | Inner traces: %d | Findings: %@",
            pcb52.stackup.shortLabel, pcb52.placements.count, pcb52.placements.filter { $0.side == .back }.count,
            pcb52.widthMM, pcb52.heightMM,
            rep52.overallScore, rep52.thermalScore, rep52.emiScore, rep52.groundIntegrityScore, rep52.signalFlowScore, rep52.manufacturabilityScore,
            pcb52.traces.count, cu52, sigVias52, pcb52.traces.filter { !$0.layer.isOuter }.count,
            rep52.findings.map(\.code).joined(separator: ",")
        ))

        XCTAssertGreaterThanOrEqual(pcb52.placements.count, 50, "Synthetic stress circuit must have ≥ 50 physical parts")
        XCTAssertEqual(pcb52.stackup, .sixLayer, "52-part complex system must automatically engage 6-Layer Industrial stackup")
        let bundle6L = ManufacturingExporter.generateGerbers(title: "Scale52_6L", layout: pcb52, snapshot: syntheticSnap)
        let names6L = Set(bundle6L.files.map(\.name))
        XCTAssertEqual(bundle6L.files.count, 16, "6-Layer Gerber package must contain 16 files")
        XCTAssertTrue(names6L.contains("In3_Cu.gbr") && names6L.contains("In4_Cu.gbr"), "6-Layer Gerbers must include In3_Cu.gbr and In4_Cu.gbr")
        let netInfo52 = PhysicalNetlistHelper.buildNetInfo(from: syntheticSnap)
        let topo52 = PCBSignalFlowAnalyzer.analyze(snapshot: syntheticSnap, netInfo: netInfo52)
        XCTAssertGreaterThanOrEqual(topo52.busGroups.count, 2, "Must automatically detect both 4-bit BCD bus (U6->U7) and 7-segment resistor bus (U7->RS1..7->DS1)")
        XCTAssertTrue(hardErr52.isEmpty, "52-part mixed-signal PCB must have 0 hard DRC errors, got: \(hardErr52.map(\.title))")
        XCTAssertTrue(unrouted52.isEmpty, "52-part mixed-signal PCB must have 0 unrouted airwires")
        XCTAssertGreaterThanOrEqual(rep52.overallScore, 88, "52-part 6-Layer PCB should score ≥ 88/100, got \(rep52.overallScore)")

        // 4. Ultimate Industrial Scale Proof: 85-Part Multi-Subsystem Mixed-Signal Controller
        let snap85 = try XCTUnwrap(IndustrialPCBExamples.buildSnapshot(id: "scale-85-industrial", base: baseSnap))

        let pcb85 = PCBAutoLayoutEngine.autoOptimize(from: snap85, existing: nil, strategy: .balanced)
        let drc85 = PCBDrcEngine.runDRC(layout: pcb85, snapshot: snap85)
        let hardErr85 = drc85.filter { $0.severity == "error" }
        let unrouted85 = PCBAutoLayoutEngine.computeRatsnest(layout: pcb85, snapshot: snap85)
        let rep85 = PCBPhysicsAnalyzer.analyze(layout: pcb85, snapshot: snap85)
        let sigVias85 = pcb85.vias.filter { $0.purpose == .signal }.count
        let cu85 = pcb85.traces.reduce(0.0) { $0 + $1.lengthMM }
        let back85 = pcb85.placements.filter { $0.side == .back }.count
        print(String(
            format: "[SCALE-85 INDUSTRIAL] %@ | %d parts (%d back SMD) | %.0fx%.0f mm | Score %d/100 (T:%d EMI:%d GND:%d Flow:%d DRC:%d) | %d traces (%.0f mm Cu) | %d sig vias | Inner traces: %d | Findings: %@",
            pcb85.stackup.shortLabel, pcb85.placements.count, back85,
            pcb85.widthMM, pcb85.heightMM,
            rep85.overallScore, rep85.thermalScore, rep85.emiScore, rep85.groundIntegrityScore, rep85.signalFlowScore, rep85.manufacturabilityScore,
            pcb85.traces.count, cu85, sigVias85, pcb85.traces.filter { !$0.layer.isOuter }.count,
            rep85.findings.map(\.code).joined(separator: ",")
        ))

        XCTAssertGreaterThanOrEqual(pcb85.placements.count, 80, "Industrial scale circuit must have ≥ 80 physical parts")
        XCTAssertEqual(pcb85.stackup, .sixLayer, "80+ part industrial system must auto-engage 6-Layer stackup")
        XCTAssertTrue(hardErr85.isEmpty, "85-part 6-Layer PCB must have 0 hard DRC errors, got: \(hardErr85.map(\.title))")
        XCTAssertTrue(unrouted85.isEmpty, "85-part 6-Layer PCB must have 0 unrouted airwires")
        XCTAssertGreaterThanOrEqual(rep85.overallScore, 85, "85-part 6-Layer industrial PCB should score ≥ 85/100, got \(rep85.overallScore)")

        // 5. Engine v6 Ultimate Proof: 120-Part Mixed-SMD 6-Layer Industrial System + Full SMD Library + Rooms + Fanout Vias + PI/Z0!
        //    Verify full SMD package catalog first
        XCTAssertEqual(PhysicalFootprintLibrary.footprint(kind: "linear-regulator", terminals: ["in", "gnd", "out"], style: .smd).id, "TO-252_DPAK")
        XCTAssertEqual(PhysicalFootprintLibrary.footprint(kind: "schottky", terminals: ["anode", "cathode"], style: .smd).id, "D_SMA_DO214AC")
        XCTAssertEqual(PhysicalFootprintLibrary.footprint(kind: "inductor", terminals: ["1", "2"], style: .smd).id, "L_SMD_6x6")
        XCTAssertEqual(PhysicalFootprintLibrary.footprint(kind: "led", terminals: ["anode", "cathode"], style: .smd).id, "LED_0805")
        XCTAssertEqual(PhysicalFootprintLibrary.footprint(kind: "bcd-decoder", terminals: ["b0", "b1", "b2", "b3", "a", "b", "c", "d", "e", "f", "g", "vcc", "gnd", "lt", "bi", "le"], style: .smd).id, "SOIC-16")

        // 120-Part Mixed-SMD 6-Layer Industrial System
        let snap120 = try XCTUnwrap(IndustrialPCBExamples.buildSnapshot(id: "scale-120-mixed-smd", base: baseSnap))

        let pcb120 = PCBAutoLayoutEngine.autoOptimize(from: snap120, existing: nil, strategy: .balanced)
        let drc120 = PCBDrcEngine.runDRC(layout: pcb120, snapshot: snap120)
        let hardErr120 = drc120.filter { $0.severity == "error" }
        let unrouted120 = PCBAutoLayoutEngine.computeRatsnest(layout: pcb120, snapshot: snap120)
        let rep120 = PCBPhysicsAnalyzer.analyze(layout: pcb120, snapshot: snap120)
        let smdCount120 = pcb120.placements.filter { $0.footprintStyle == .smd }.count
        let back120 = pcb120.placements.filter { $0.side == .back }.count
        let sigVias120 = pcb120.vias.filter { $0.purpose == .signal }.count
        let cu120 = pcb120.traces.reduce(0.0) { $0 + $1.lengthMM }
        print(String(
            format: "[SCALE-120 MIXED-SMD] %@ | %d parts (%d SMD, %d back, %d rooms) | %.0fx%.0f mm | Score %d/100 (T:%d EMI:%d GND:%d Flow:%d DRC:%d) | %d traces (%.0f mm Cu) | Vias: %d sig, %d fanout | Z0=%.0fΩ | Findings: %@",
            pcb120.stackup.shortLabel, pcb120.placements.count, smdCount120, back120, pcb120.rooms.count,
            pcb120.widthMM, pcb120.heightMM,
            rep120.overallScore, rep120.thermalScore, rep120.emiScore, rep120.groundIntegrityScore, rep120.signalFlowScore, rep120.manufacturabilityScore,
            pcb120.traces.count, cu120, sigVias120, rep120.fanoutViaCount, rep120.impedanceSummary.outerMicrostripZ0Ohm,
            rep120.findings.map(\.code).joined(separator: ",")
        ))

        XCTAssertGreaterThanOrEqual(pcb120.placements.count, 115, "Ultra-dense benchmark must have ≥ 115 physical parts")
        XCTAssertEqual(pcb120.stackup, .sixLayer, "120-part industrial system must auto-engage 6-Layer stackup")
        XCTAssertGreaterThanOrEqual(smdCount120, 60, "90+ part ultra-dense board must auto-engage Mixed SMD+THT packages")
        XCTAssertGreaterThanOrEqual(pcb120.rooms.count, 3, "Multi-subsystem 120-part board must detect ≥ 3 functional Rooms")
        XCTAssertGreaterThan(rep120.fanoutViaCount, 0, "6-Layer Mixed-SMD board must automatically drop SMD GND fanout vias")
        XCTAssertTrue(pcb120.placements.allSatisfy { $0.silkscreenOffsetMM != nil }, "Every part must receive a de-clashed silkscreen coordinate")
        XCTAssertFalse(rep120.powerIntegrityMetrics.isEmpty, "Power Integrity IR-drop analysis must evaluate active power rails")
        XCTAssertGreaterThan(rep120.impedanceSummary.outerMicrostripZ0Ohm, 25.0)
        XCTAssertNotNil(rep120.impedanceSummary.innerStriplineZ0Ohm, "6-Layer stackup must report inner stripline Z0 impedance")
        let review120 = PCBPhysicsAnalyzer.designReviewMarkdown(title: "Scale120", layout: pcb120, snapshot: snap120)
        XCTAssertTrue(review120.contains("Power Integrity") && review120.contains("Stackup Impedance") && review120.contains("Functional Subsystem Rooms"))
        XCTAssertTrue(review120.contains("DFM Manufacturing Audit") && review120.contains("Portfolio Optimizer"))
        XCTAssertFalse(pcb120.powerZones.isEmpty, "6-Layer multi-rail industrial PCB must generate split inner power zones on In4.Cu")
        XCTAssertGreaterThanOrEqual(pcb52.optimizationSummary?.candidatesEvaluated ?? 0, 2, "52-part board must run multi-core parallel portfolio optimization")
        XCTAssertGreaterThanOrEqual(rep120.dfmReport.minAnnularRingMM, 0.13, "Minimum annular ring must meet IPC-2221 Class 2 (≥ 0.13 mm)")
        XCTAssertGreaterThanOrEqual(rep120.dfmReport.dfmYieldScore, 80, "DFM yield score must be ≥ 80/100, got \(rep120.dfmReport.dfmYieldScore)")
        XCTAssertGreaterThan(rep120.dfmReport.estimated5BoardCostUSD, 20.0)
        XCTAssertTrue(hardErr120.isEmpty, "120-part 6-Layer Mixed-SMD PCB must have 0 hard DRC errors, got: \(hardErr120.map(\.title))")
        XCTAssertTrue(unrouted120.isEmpty, "120-part 6-Layer Mixed-SMD PCB must have 0 unrouted airwires")
        XCTAssertGreaterThanOrEqual(rep120.overallScore, 85, "120-part 6-Layer Mixed-SMD industrial PCB should score ≥ 85/100, got \(rep120.overallScore)")
    }

    /// Verifies that Example Explorer exposes ALL 98 examples (95 live-simulated ELab + 3 6-layer industrial PCBs),
    /// every example has a valid Retina vector thumbnail and authoritative category, and loading a 6-layer
    /// industrial PCB reference works cleanly without background polling overwriting it.
    @MainActor
    func testExampleExplorerCompleteCatalogAndIndustrialLoading() async throws {
        let enginePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/MacELab.app/Contents/Resources/elab-engine").path
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-examples-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore(persistCookie: false)
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        let elabExamples = store.catalog?.examples ?? []
        let allExamples = store.allExamples
        XCTAssertEqual(elabExamples.count, 95, "ELab backend should expose all 95 live-simulated examples")
        XCTAssertEqual(IndustrialPCBExamples.industrialExamples.count, 3, "Should expose all 3 large-scale 6-layer industrial PCB references")
        XCTAssertEqual(allExamples.count, 98, "Example Explorer should expose all 98 examples combined")
        XCTAssertEqual(store.totalExampleCount, 98)

        let allIDs = Set(allExamples.map(\.id))
        XCTAssertEqual(allIDs.count, 98, "All 98 example IDs must be unique")

        // Every Pro & Industrial PCB showcase example must exist in Example Explorer
        for proID in IndustrialPCBExamples.proPCBShowcaseIDs {
            XCTAssertTrue(allIDs.contains(proID), "Pro & Industrial PCB showcase example '\(proID)' missing from Example Explorer")
        }

        // Every starter example must exist in Example Explorer
        for starterID in IndustrialPCBExamples.starterIDs {
            XCTAssertTrue(allIDs.contains(starterID), "Starter example '\(starterID)' missing from Example Explorer")
        }

        // Every single one of the 98 examples must have a valid Retina vector thumbnail and authoritative category
        let thumbnails = ExampleThumbnailStore.shared.allThumbnails()
        let validCategories: Set<String> = [
            "basics", "transistors", "timers", "logic", "sensors",
            "power", "motors", "sound", "analysis", IndustrialPCBExamples.industrialCategoryID
        ]
        for ex in allExamples {
            let cat = IndustrialPCBExamples.authoritativeCategory(for: ex)
            XCTAssertTrue(validCategories.contains(cat), "Example '\(ex.id)' mapped to invalid category '\(cat)'")
            guard let thumb = thumbnails[ex.id] else {
                XCTFail("Missing Retina vector thumbnail for example '\(ex.id)'")
                continue
            }
            XCTAssertEqual(thumb.b.count, 4, "Thumbnail bounds for '\(ex.id)' must have 4 coordinates")
            XCTAssertFalse(thumb.parts.isEmpty, "Thumbnail for '\(ex.id)' must contain schematic parts")
        }

        // Load a 6-layer industrial PCB reference synchronously and verify Schematic + 6L PCB + poll immunity
        store.loadIndustrialExampleNow("scale-52-controller", synchronousPCB: true)
        XCTAssertTrue(store.isViewingLocalIndustrialPCB)
        XCTAssertEqual(store.snapshot?.example?.info.id, "scale-52-controller")
        XCTAssertEqual(store.pcbLayout.stackup, .sixLayer)
        XCTAssertGreaterThanOrEqual(store.pcbLayout.placements.count, 50)
        XCTAssertGreaterThanOrEqual(store.scene?.parts.count ?? 0, 50)

        // Background poll must NOT overwrite the local industrial PCB snapshot
        await store.pollOnce()
        XCTAssertTrue(store.isViewingLocalIndustrialPCB)
        XCTAssertEqual(store.snapshot?.example?.info.id, "scale-52-controller")

        // Local component selection must work without hitting the backend or exiting industrial mode
        store.selectObject("U1")
        XCTAssertEqual(store.snapshot?.selected, "U1")
        XCTAssertTrue(store.isViewingLocalIndustrialPCB)

        // Switching back to a standard live-simulated ELab example cleanly restores normal backend mode
        let env = await store.runCommand("example.load", params: ["id": .string("led"), "discard_changes": .bool(true)])
        XCTAssertNotNil(env)
        XCTAssertFalse(store.isViewingLocalIndustrialPCB)
        XCTAssertEqual(store.snapshot?.example?.info.id, "led")
    }

    /// Verifies that 3D PCB View is ALWAYS auto-generated live from any existing PCB layout:
    /// - Async industrial PCB load immediately populates matching placements so 3D never renders blank
    /// - Every 2D PCB edit (part move, trace vertex change, via add, stackup change, power zone)
    ///   produces a distinct `PCB3DGeometryDiff.signature` so SceneKit auto-rebuilds in place.
    @MainActor
    func test3DViewAutoGeneratedFromAnyPCBLayout() async throws {
        let enginePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/MacELab.app/Contents/Resources/elab-engine").path
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-3d-autogen-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore(persistCookie: false)
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        // Load a standard live circuit and verify PCB + 3D diff signature auto-generate
        _ = await store.runCommand("example.load", params: ["id": .string("full-class-ab"), "discard_changes": .bool(true)])
        store.syncPhysicalLayoutsIfNeeded()
        XCTAssertFalse(store.pcbLayout.placements.isEmpty, "Any circuit with parts must have an auto-generated PCB ready for 3D view")
        let comps = store.snapshot?.components ?? []
        let sig0 = PCB3DGeometryDiff.signature(layout: store.pcbLayout, components: comps, xRayMode: false)

        // 1. Moving a component on the 2D PCB must trigger 3D regeneration
        let firstPart = try XCTUnwrap(store.pcbLayout.placements.first)
        store.movePCBPart(componentID: firstPart.componentID, to: PCBPointMM(x: firstPart.xMM + 2.5, y: firstPart.yMM))
        let sigAfterMove = PCB3DGeometryDiff.signature(layout: store.pcbLayout, components: comps, xRayMode: false)
        XCTAssertNotEqual(sig0, sigAfterMove, "Moving a PCB part must trigger 3D auto-regeneration")

        // 2. Editing a trace vertex (same trace count & ID!) must trigger 3D regeneration
        store.addPCBTrace(netID: "N1", layer: .frontCopper, points: [PCBPointMM(x: 10, y: 10), PCBPointMM(x: 20, y: 10)])
        let sigAfterTrace = PCB3DGeometryDiff.signature(layout: store.pcbLayout, components: comps, xRayMode: false)
        XCTAssertNotEqual(sigAfterMove, sigAfterTrace, "Adding a trace must trigger 3D auto-regeneration")
        if let lastIdx = store.pcbLayout.traces.indices.last {
            store.pcbLayout.traces[lastIdx].points[1] = PCBPointMM(x: 25, y: 12)
        }
        let sigAfterTraceEdit = PCB3DGeometryDiff.signature(layout: store.pcbLayout, components: comps, xRayMode: false)
        XCTAssertNotEqual(sigAfterTrace, sigAfterTraceEdit, "Moving a trace vertex must trigger 3D auto-regeneration")

        // 3. Adding a via or switching X-Ray / stackup must trigger 3D regeneration
        store.addPCBVia(netID: "GND", at: PCBPointMM(x: 15, y: 15))
        let sigAfterVia = PCB3DGeometryDiff.signature(layout: store.pcbLayout, components: comps, xRayMode: false)
        XCTAssertNotEqual(sigAfterTraceEdit, sigAfterVia, "Adding a via must trigger 3D auto-regeneration")
        let sigXRay = PCB3DGeometryDiff.signature(layout: store.pcbLayout, components: comps, xRayMode: true)
        XCTAssertNotEqual(sigAfterVia, sigXRay, "Toggling X-Ray mode must trigger 3D inner-layer regeneration")

        // 4. Async load of an industrial 6-layer PCB must IMMEDIATELY populate matching placements for 3D (never blank/stale!)
        store.loadIndustrialExampleNow("scale-85-industrial", synchronousPCB: false)
        let indIDs = Set((store.snapshot?.components ?? []).map(\.id))
        let placedIDs = Set(store.pcbLayout.placements.map(\.componentID))
        XCTAssertGreaterThanOrEqual(placedIDs.count, 80, "Industrial PCB must immediately populate ≥ 80 placements for 3D view")
        XCTAssertTrue(placedIDs.isSubset(of: indIDs), "Every 3D PCB placement must match the newly loaded circuit's components")
    }

    /// Verifies multi-tab workspace isolation: multiple schematics open simultaneously in one window
    /// maintain independent backend sessions, canvas modes, background polling throttling, and clean closing.
    @MainActor
    func testMultiTabIndependentSchemasSwitchingAndClosing() async throws {
        let enginePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/MacELab.app/Contents/Resources/elab-engine").path
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-tabs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let engine = EngineProcessManager()
        defer { engine.shutdownGracefully() }

        let mgr = WorkbenchTabManager(engineManager: engine, persistPrimaryCookie: false)
        defer { mgr.detachAllTabs() }
        await mgr.bootstrapInitialTabIfNeeded()
        XCTAssertEqual(mgr.tabs.count, 1)
        XCTAssertTrue(mgr.activeStore.isConnected)

        let tab1 = mgr.tabs[0]
        _ = await tab1.store.runCommand("example.load", params: ["id": .string("led"), "discard_changes": .bool(true)])
        tab1.store.canvasMode = .schematic
        XCTAssertEqual(tab1.store.snapshot?.example?.info.id, "led")

        // Open a 2nd tab via default openExampleInTab (non-empty active tab must open a NEW tab!)
        let tab2 = mgr.openExampleInTab(id: "rc", title: "RC charging")
        // Wait for tab2 bootstrap + example load
        for _ in 0..<40 {
            if tab2.store.snapshot?.example?.info.id == "rc" { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        tab2.store.canvasMode = .pcb
        XCTAssertEqual(mgr.tabs.count, 2)
        XCTAssertEqual(mgr.activeTabID, tab2.id)
        XCTAssertTrue(tab2.store.isActiveTab)
        XCTAssertFalse(tab1.store.isActiveTab, "Background tab must throttle polling when inactive")
        XCTAssertEqual(tab2.store.snapshot?.example?.info.id, "rc")
        XCTAssertEqual(tab1.store.snapshot?.example?.info.id, "led", "Opening tab 2 must not alter tab 1")

        // Opening an example while a clean blank tab is active reuses that blank tab cleanly
        let blankTab = mgr.openNewTab(blank: true)
        for _ in 0..<40 {
            if blankTab.store.isConnected && blankTab.store.isEmptyBlankCircuit { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertEqual(mgr.tabs.count, 3)
        let reusedTab = mgr.openExampleInTab(id: "npn", title: "NPN")
        XCTAssertEqual(reusedTab.id, blankTab.id, "Clean blank tab should be reused rather than leaving an empty orphan tab")
        XCTAssertEqual(mgr.tabs.count, 3)
        mgr.closeTab(blankTab.id, force: true)
        mgr.selectTab(tab2.id)

        let tok1 = await tab1.store.client?.currentWorkspaceToken()
        let tok2 = await tab2.store.client?.currentWorkspaceToken()
        XCTAssertNotNil(tok1)
        XCTAssertNotNil(tok2)
        XCTAssertNotEqual(tok1, tok2, "Each tab must have an isolated ELab workspace session cookie")

        // Switch tabs via Next / Previous and verify each tab retains its own circuit and canvas mode
        mgr.selectPreviousTab()
        XCTAssertEqual(mgr.activeTabID, tab1.id)
        XCTAssertTrue(tab1.store.isActiveTab)
        XCTAssertFalse(tab2.store.isActiveTab)
        XCTAssertEqual(mgr.activeStore.canvasMode, .schematic)

        mgr.selectNextTab()
        XCTAssertEqual(mgr.activeTabID, tab2.id)
        XCTAssertEqual(mgr.activeStore.canvasMode, .pcb)

        // Close tab 2 cleanly and verify tab 1 becomes active again
        mgr.closeTab(tab2.id, force: true)
        XCTAssertEqual(mgr.tabs.count, 1)
        XCTAssertEqual(mgr.activeTabID, tab1.id)
        XCTAssertTrue(tab1.store.isActiveTab)
        XCTAssertEqual(mgr.activeStore.snapshot?.example?.info.id, "led")
    }

    func testLightAndDarkStudioThemesCatalogAndResolution() {
        XCTAssertEqual(AppAppearance.lightThemes.count, 3, "Should provide 3 shared Light Studio themes (Light, Alabaster, Parchment)")
        XCTAssertEqual(AppAppearance.darkThemes.count, 9, "Should provide 9 shared Dark Studio themes (Dark, Graphite, Midnight, Titanium, Carbon, Blueprint, Nord, Copper, High Contrast)")
        XCTAssertEqual(AppAppearance.allCases.count, 13, "System + 3 Light + 9 Dark = 13 shared MacCad/MacPoly/MacELab appearance choices")

        for theme in AppAppearance.lightThemes {
            XCTAssertTrue(theme.isLightTheme)
            XCTAssertEqual(theme.preferredColorScheme, .light)
            let p = StudioPalette.resolve(theme, systemScheme: .dark)
            XCTAssertFalse(p.isDark, "\(theme.label) must resolve to a light palette even when macOS is dark")
            XCTAssertEqual(p.traceColors.count, 6)
        }

        for theme in AppAppearance.darkThemes {
            XCTAssertTrue(theme.isDarkTheme)
            XCTAssertEqual(theme.preferredColorScheme, .dark)
            let p = StudioPalette.resolve(theme, systemScheme: .light)
            XCTAssertTrue(p.isDark, "\(theme.label) must resolve to a dark palette even when macOS is light")
            XCTAssertEqual(p.traceColors.count, 6)
        }

        XCTAssertNil(AppAppearance.system.preferredColorScheme)
        XCTAssertFalse(StudioPalette.resolve(.system, systemScheme: .light).isDark)
        XCTAssertTrue(StudioPalette.resolve(.system, systemScheme: .dark).isDark)

        // Legacy theme preference migration
        XCTAssertEqual(AppAppearance.fromSaved("apollo"), .dark)
        XCTAssertEqual(AppAppearance.fromSaved("draftingPaper"), .parchment)
        XCTAssertEqual(AppAppearance.fromSaved("blueprintDay"), .alabaster)
        XCTAssertEqual(AppAppearance.fromSaved("phosphor"), .carbon)
        XCTAssertEqual(AppAppearance.fromSaved(nil), .dark)
    }

    @MainActor
    func testModeAwarePCBInspectorAndBreadboardGuideActions() async throws {
        let enginePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/MacELab.app/Contents/Resources/elab-engine").path
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-panels-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore(persistCookie: false)
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        _ = await store.runCommand("example.load", params: ["id": .string("led"), "discard_changes": .bool(true)])
        store.syncPhysicalLayoutsIfNeeded()

        let firstPart = try XCTUnwrap(store.pcbLayout.placements.first)
        let prevFocusCount = store.pcbFocusRequestCounter
        store.focusPCBPart(firstPart.componentID)
        XCTAssertEqual(store.pcbFocusRequestCounter, prevFocusCount + 1)
        XCTAssertEqual(store.focusedPCBPointMM, PCBPointMM(x: firstPart.xMM, y: firstPart.yMM))

        store.setPCBPartRotation(componentID: firstPart.componentID, rotationDeg: 180)
        XCTAssertEqual(store.pcbLayout.placements.first(where: { $0.componentID == firstPart.componentID })?.rotationDeg, 180)

        store.setPCBPartSide(componentID: firstPart.componentID, side: .back)
        XCTAssertEqual(store.pcbLayout.placements.first(where: { $0.componentID == firstPart.componentID })?.side, .back)

        store.highlightedNetID = "GND"
        XCTAssertEqual(store.highlightedNetID, "GND")

        // Verify plain-language breadboard pinout hints exist for core learner parts
        XCTAssertNotNil(BreadboardGuideSidebarView.pinoutTip(for: "led"))
        XCTAssertNotNil(BreadboardGuideSidebarView.pinoutTip(for: "npn"))
        XCTAssertNotNil(BreadboardGuideSidebarView.pinoutTip(for: "timer555"))
        XCTAssertNotNil(BreadboardGuideSidebarView.pinoutTip(for: "linear-regulator"))

        // Verify Side-by-Side Split View pairing, anti-duplicate swap, presets, and visibility checks
        store.setPrimaryCanvasMode(.schematic)
        XCTAssertFalse(store.isSplitViewActive)
        store.toggleSplitView()
        XCTAssertTrue(store.isSplitViewActive)
        XCTAssertEqual(store.canvasMode, .schematic)
        XCTAssertEqual(store.splitSecondaryMode, .pcb)
        XCTAssertTrue(store.isModeVisible(.schematic))
        XCTAssertTrue(store.isModeVisible(.pcb))
        XCTAssertFalse(store.isModeVisible(.pcb3D))

        // Selecting the secondary mode as primary swaps cleanly (never shows two identical panes)
        store.setPrimaryCanvasMode(.pcb)
        XCTAssertEqual(store.canvasMode, .pcb)
        XCTAssertEqual(store.splitSecondaryMode, .schematic)

        // Open 2D PCB + Live 3D preset and swap
        store.openSplitPreset(primary: .pcb, secondary: .pcb3D)
        XCTAssertEqual(store.canvasMode, .pcb)
        XCTAssertEqual(store.splitSecondaryMode, .pcb3D)
        store.swapSplitPanes()
        XCTAssertEqual(store.canvasMode, .pcb3D)
        XCTAssertEqual(store.splitSecondaryMode, .pcb)

        // Closing split view returns cleanly to single pane
        store.toggleSplitView()
        XCTAssertFalse(store.isSplitViewActive)
        XCTAssertNil(store.splitSecondaryMode)

        // Verify cross-probing & live net telemetry helpers (#3)
        store.hoveredCanvasObjectID = "R1"
        XCTAssertEqual(store.effectiveHoveredComponentID, "R1")
        store.hoveredScopeProbeID = "v:D1"
        XCTAssertEqual(store.effectiveHoveredComponentID, "D1", "Scope trace hover takes priority for cross-probing")
        store.hoveredScopeProbeID = nil
        store.hoveredCanvasObjectID = nil
        XCTAssertNil(store.effectiveHoveredComponentID)

        let netInfo = PhysicalNetlistHelper.buildNetInfo(from: store.snapshot)
        if let gnd = netInfo.groundNetID {
            let gndTel = store.liveNetTelemetry(netID: gnd, netInfo: netInfo)
            XCTAssertEqual(gndTel.voltageV ?? 99, 0.0, accuracy: 0.01, "Ground net live telemetry should report 0 V")
        }

        // Verify interactive 3D & Breadboard hardware controls (#4): switches, 7-segment display, motor speed map
        _ = await store.runCommand("example.load", params: ["id": .string("display-counter"), "discard_changes": .bool(true)])
        XCTAssertFalse(store.sevenSegmentLitMap().isEmpty, "Display counter should expose live 7-segment lit state for 3D & Breadboard")

        _ = await store.runCommand("example.load", params: ["id": .string("night-light"), "discard_changes": .bool(true)])
        XCTAssertFalse(store.interactiveHardwareComponents.isEmpty, "Night-light circuit should expose interactive hardware controls (LDR / pot)")

        _ = await store.runCommand("example.load", params: ["id": .string("hbridge-motor"), "discard_changes": .bool(true)])
        XCTAssertFalse(store.motorSpeedMap().isEmpty, "H-Bridge motor circuit should expose live motor speed map for 3D spinning rotor")
    }

    @MainActor
    func testBreadboard3DCameraSharedStripsAndBuildPlan() async throws {
        // 1. Verify exact 3D perspective camera projection <-> ray-plane unprojection across Zoom, Pan, Tilt (0°..55°), and Yaw (-35°..+35°)
        let configs: [(zoom: CGFloat, pan: CGSize, tilt: Double, yaw: Double)] = [
            (1.0, .zero, 0, 0),
            (1.5, CGSize(width: 4, height: -2), 28, 0),
            (2.8, CGSize(width: -8, height: 3), 48, 22),
            (0.75, CGSize(width: 6, height: 1), 52, -30)
        ]
        for cfg in configs {
            let geom = BreadboardCameraGeometry(
                canvasSize: CGSize(width: 1200, height: 700),
                columns: 63,
                zoom: cfg.zoom,
                panPitch: cfg.pan,
                tiltDeg: cfg.tilt,
                yawDeg: cfg.yaw
            )
            let sampleHoles = [
                BreadboardHole(zone: .topPlus, col: 4, row: 0),
                BreadboardHole(zone: .upperStrip, col: 18, row: 2),
                BreadboardHole(zone: .lowerStrip, col: 35, row: 4),
                BreadboardHole(zone: .bottomMinus, col: 58, row: 0)
            ]
            for hole in sampleHoles {
                let screenPt = geom.projectHole(hole, z: 0)
                let back = try XCTUnwrap(geom.unprojectToBoard(screenPt), "Unprojection must succeed for \(hole.label)")
                XCTAssertEqual(Double(back.x), Double(geom.boardX(forCol: hole.col)), accuracy: 1e-4)
                XCTAssertEqual(Double(back.y), hole.pitchY, accuracy: 1e-4)
                XCTAssertEqual(geom.hitTestHole(at: screenPt), hole, "Hit test must resolve exact hole \(hole.label) under zoom=\(cfg.zoom), tilt=\(cfg.tilt), yaw=\(cfg.yaw)")
            }
        }

        // 2. Verify shared-strip auto-build, zero hole collisions, zero wiring errors, and complete Build Plan across diverse circuits
        let enginePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/MacELab.app/Contents/Resources/elab-engine").path
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-bb3d-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore(persistCookie: false)
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        for exID in ["led", "rc", "npn", "555-flasher", "display-counter", "full-class-ab"] {
            _ = await store.runCommand("example.load", params: ["id": .string(exID), "discard_changes": .bool(true)])
            let bb = BreadboardAutoBuilder.autoBuild(from: store.snapshot)
            let issues = BreadboardWiringChecker.check(layout: bb, snapshot: store.snapshot)
            XCTAssertTrue(issues.isEmpty, "Upgraded BreadboardAutoBuilder for \(exID) must have 0 wiring issues, got: \(issues.map(\.title))")

            // Zero hole collisions across all component pins and jumper endpoints!
            var seenHoles: Set<BreadboardHole> = []
            for pl in bb.placements {
                for h in pl.pinHoles.values {
                    XCTAssertTrue(seenHoles.insert(h).inserted, "\(exID): component pin hole \(h.label) collided with another pin!")
                }
            }
            for j in bb.jumpers {
                XCTAssertTrue(seenHoles.insert(j.from).inserted, "\(exID): jumper \(j.id) start hole \(j.from.label) collided!")
                XCTAssertTrue(seenHoles.insert(j.to).inserted, "\(exID): jumper \(j.id) end hole \(j.to.label) collided!")
                XCTAssertGreaterThanOrEqual(j.lengthHoles, 1)
                XCTAssertGreaterThan(j.lengthMM, 0)
            }

            // Build plan must cover every placed part & jumper and produce a wire kit summary
            let plan = BreadboardAutoBuilder.buildPlan(layout: bb, snapshot: store.snapshot)
            XCTAssertEqual(plan.steps.count, bb.placements.count + bb.jumpers.count, "\(exID): build plan must include every part and jumper")
            XCTAssertFalse(plan.steps.isEmpty)
            if !bb.jumpers.isEmpty {
                XCTAssertFalse(plan.wireKit.isEmpty, "\(exID): wire kit should summarize required jumper lengths & colors")
            }
            if exID == "led" || exID == "555-flasher" || exID == "full-class-ab" {
                XCTAssertGreaterThan(plan.sharedStripConnectionsSaved, 0, "\(exID): shared-strip chaining should eliminate redundant jumpers")
            }
        }

        // 3. Verify step-by-step progress & focus state on WorkbenchStore
        store.breadboardGuideMode = true
        store.breadboardActiveStepIndex = 0
        let firstStepID = try XCTUnwrap(store.breadboardBuildPlan.steps.first?.id)
        store.advanceBreadboardStep(markingCurrentDone: true)
        XCTAssertTrue(store.breadboardCompletedStepIDs.contains(firstStepID))
        XCTAssertEqual(store.breadboardActiveStepIndex, min(1, store.breadboardBuildPlan.steps.count - 1))
        XCTAssertNotNil(store.breadboardFocusTargetCol)
    }

    @MainActor
    func testDualProbeBenchMultimeterAcrossSchematicBreadboardAndPCB() async throws {
        let enginePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/MacELab.app/Contents/Resources/elab-engine").path
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-dmm-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore(persistCookie: false)
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        _ = await store.runCommand("example.load", params: ["id": .string("led"), "discard_changes": .bool(true)])
        store.syncPhysicalLayoutsIfNeeded()

        let netInfo = store.pcbAnalysis.netInfo
        let supplyNet = try XCTUnwrap(netInfo.supplyNetID)
        let gndNet = try XCTUnwrap(netInfo.groundNetID)

        // 1. V DC measurement between supply rail & ground reference
        let redSupply = DMMProbeTarget(
            source: .schematicPin(ref: "V1.positive", worldX: 0, worldY: 0),
            label: "V1.positive",
            netID: supplyNet,
            terminalRef: "V1.positive",
            breadboardStripID: nil
        )
        let vdc = BenchMultimeterEngine.measure(
            mode: .voltsDC, red: redSupply, black: .ground,
            snapshot: store.snapshot, breadboard: store.breadboardLayout, netInfo: netInfo
        )
        XCTAssertNotNil(vdc.deltaVoltageV)
        XCTAssertGreaterThan(vdc.deltaVoltageV ?? 0, 1.0, "Supply to GND should read positive DC supply voltage")
        XCTAssertFalse(vdc.isContinuous)

        // 2. Breadboard continuity check on two holes in the same 5-hole strip
        let holeA = BreadboardHole(zone: .upperStrip, col: 6, row: 0)
        let holeB = BreadboardHole(zone: .upperStrip, col: 6, row: 4)
        let holeOther = BreadboardHole(zone: .lowerStrip, col: 6, row: 0)
        let pA = DMMProbeTarget(source: .breadboardHole(hole: holeA, terminalRef: nil), label: holeA.label, netID: nil, terminalRef: nil, breadboardStripID: holeA.stripID)
        let pB = DMMProbeTarget(source: .breadboardHole(hole: holeB, terminalRef: nil), label: holeB.label, netID: nil, terminalRef: nil, breadboardStripID: holeB.stripID)
        let pOther = DMMProbeTarget(source: .breadboardHole(hole: holeOther, terminalRef: nil), label: holeOther.label, netID: nil, terminalRef: nil, breadboardStripID: holeOther.stripID)

        let contSame = BenchMultimeterEngine.measure(
            mode: .continuity, red: pA, black: pB,
            snapshot: store.snapshot, breadboard: store.breadboardLayout, netInfo: netInfo
        )
        XCTAssertTrue(contSame.isContinuous, "Same 5-hole breadboard strip must register continuity")
        XCTAssertTrue(contSame.primaryDisplay.contains("SHORT"))

        let contAcrossTrench = BenchMultimeterEngine.measure(
            mode: .continuity, red: pA, black: pOther,
            snapshot: store.snapshot, breadboard: store.breadboardLayout, netInfo: netInfo
        )
        XCTAssertFalse(contAcrossTrench.isContinuous, "Opposite sides of DIP trench must be OPEN")
        XCTAssertTrue(contAcrossTrench.primaryDisplay.contains("OPEN"))

        // 3. Probe arming alternation & clear on WorkbenchStore
        store.clearDMMProbes()
        XCTAssertEqual(store.dmmArmedProbe, .red)
        store.placeDMMProbe(redSupply)
        XCTAssertEqual(store.dmmRedProbe, redSupply)
        XCTAssertEqual(store.dmmBlackProbe, .ground)
        XCTAssertEqual(store.dmmArmedProbe, .black)
        let blkGnd = DMMProbeTarget(source: .pcbPad(componentID: "D1", terminal: "D1.cathode", ptMM: PCBPointMM(x: 10, y: 10)), label: "D1.cathode", netID: gndNet, terminalRef: "D1.cathode", breadboardStripID: nil)
        store.placeDMMProbe(blkGnd)
        XCTAssertEqual(store.dmmBlackProbe, blkGnd)
        XCTAssertEqual(store.dmmArmedProbe, .red)
    }

    @MainActor
    func testPrintable1to1BreadboardBuildBookletPDF() async throws {
        // Verify exact 1:1 physical scale constants (2.54 mm = 7.200 pt)
        XCTAssertEqual(BreadboardBuildBookletExporter.ptPerPitch, 7.2, accuracy: 1e-6)
        XCTAssertEqual(BreadboardBuildBookletExporter.ptPerMM * 25.4, 72.0, accuracy: 1e-6)

        let enginePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/MacELab.app/Contents/Resources/elab-engine").path
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-booklet-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore(persistCookie: false)
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        _ = await store.runCommand("example.load", params: ["id": .string("555-flasher"), "discard_changes": .bool(true)])
        store.syncPhysicalLayoutsIfNeeded()

        let pdfData = try XCTUnwrap(BreadboardBuildBookletExporter.generatePDF(
            title: "555 Flasher",
            layout: store.breadboardLayout,
            pcb: store.pcbLayout,
            snapshot: store.snapshot
        ))
        XCTAssertGreaterThan(pdfData.count, 4000, "Build booklet PDF should contain rich multi-page vector content")
        XCTAssertTrue(String(decoding: pdfData.prefix(5), as: UTF8.self) == "%PDF-", "Output must be a valid PDF header")

        // Verify PDF parses with CoreGraphics CGPDFDocument and has >= 2 pages (1:1 blueprint + checklist/BOM)
        let provider = try XCTUnwrap(CGDataProvider(data: pdfData as CFData))
        let pdfDoc = try XCTUnwrap(CGPDFDocument(provider))
        XCTAssertGreaterThanOrEqual(pdfDoc.numberOfPages, 2, "Build booklet must include Page 1 (1:1 board + wire ruler) and Page 2+ (resistor cheat sheet, checklist & BOM)")
    }

    func testComponentSafetyAdvisorAndElectronicsCalculators() {
        // 1. LED Resistor + E24 rounding: (5 V - 2 V) / 15 mA = 200 Ω exact -> 200 Ω E24
        let led = ElectronicsCalculatorEngine.ledResistor(supplyV: 5.0, forwardV: 2.0, currentMA: 15.0)
        XCTAssertEqual(led.exactOhms, 200.0, accuracy: 0.1)
        XCTAssertEqual(led.e24Ohms, 200.0, accuracy: 0.1)
        XCTAssertEqual(led.actualCurrentMA, 15.0, accuracy: 0.1)
        XCTAssertLessThan(led.powerW, 0.25)

        // (9 V - 1.9 V) / 20 mA = 355 Ω -> rounds up cleanly to E24 360 Ω
        let led9V = ElectronicsCalculatorEngine.ledResistor(supplyV: 9.0, forwardV: 1.9, currentMA: 20.0)
        XCTAssertEqual(led9V.e24Ohms, 360.0, accuracy: 0.1)

        // 2. Voltage Divider: 10 V across 10k / 10k -> 5.0 V
        let div = ElectronicsCalculatorEngine.voltageDivider(vin: 10.0, r1: 10_000, r2: 10_000)
        XCTAssertEqual(div.vout, 5.0, accuracy: 1e-6)
        XCTAssertEqual(div.currentA, 0.0005, accuracy: 1e-7)

        // 3. RC Low-Pass Filter: 1 kΩ + 1 µF -> fc ≈ 159.15 Hz, τ = 1 ms
        let rc = ElectronicsCalculatorEngine.rcFilter(rOhms: 1000, cFarads: 1e-6)
        XCTAssertEqual(rc.cutoffHz, 159.155, accuracy: 0.1)
        XCTAssertEqual(rc.tauS, 0.001, accuracy: 1e-7)

        // 4. 555 Astable Timer & Op-Amp Gain
        let t555 = ElectronicsCalculatorEngine.timer555Astable(raOhms: 10_000, rbOhms: 47_000, cFarads: 10e-6)
        XCTAssertGreaterThan(t555.freqHz, 1.0)
        XCTAssertGreaterThan(t555.dutyPct, 50.0)

        let inv = ElectronicsCalculatorEngine.opAmpGain(rfOhms: 10_000, rinOhms: 1_000, inverting: true)
        XCTAssertEqual(inv.gain, -10.0, accuracy: 1e-6)
        XCTAssertEqual(inv.gainDB, 20.0, accuracy: 0.05)

        // 5. Safety Advisor detects 1/4 W resistor overload
        let hotResistor = ComponentModel(
            id: "R1", kind: "resistor", name: "Resistor", terminals: ["1", "2"],
            position: ELabPoint(x: 0, y: 0), value: 100, unit: "Ω", model: nil, rotation: 0, label: nil, sheet: nil,
            switchClosed: nil, wiperPosition: nil, temperatureC: nil, illuminanceLux: nil,
            initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil, block: nil, thermal: nil, device: nil, power: nil
        )
        let hotNetInfo = PhysicalNetInfo(
            terminalToNet: [:], netToTerminals: [:], groundNetID: nil, supplyNetID: nil,
            netPeakCurrentA: [:], componentPowerW: ["R1": 0.48]
        )
        let report = ComponentSafetyAdvisor.evaluate(component: hotResistor, snapshot: nil, netInfo: hotNetInfo)
        XCTAssertEqual(report.worstSeverity, "overload", "0.48 W resistor must trigger 1/4 W overload warning")
        XCTAssertTrue(report.advice.contains("1/2 W"), "Overload advice should recommend upgrading wattage")
    }

    @MainActor
    func testBreadboardSurgicalWireAutoFixAndMismatchSync() async throws {
        let enginePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/MacELab.app/Contents/Resources/elab-engine").path
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-bbfix-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore(persistCookie: false)
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        _ = await store.runCommand("example.load", params: ["id": .string("555-flasher"), "discard_changes": .bool(true)])
        store.autoBuildBreadboard()
        XCTAssertTrue(store.breadboardIssues.isEmpty, "Auto-built 555-flasher should start with 0 issues")

        let originalPlacements = store.breadboardLayout.placements

        // 1. Delete one jumper -> verifier detects missing jumper with a 1-click surgical fix & netID
        XCTAssertFalse(store.breadboardLayout.jumpers.isEmpty)
        store.breadboardLayout.jumpers.removeLast()
        let missingIssues = store.breadboardIssues
        XCTAssertFalse(missingIssues.isEmpty, "Removing a jumper must produce a wiring issue")
        let fixable = try XCTUnwrap(missingIssues.first(where: { $0.fix != nil }), "Missing jumper issue must provide a 1-click surgical fix")
        XCTAssertNotNil(fixable.netID, "Missing jumper issue should tag its schematic netID for Split View highlighting")

        // Apply surgical fix -> must restore 0 issues WITHOUT resetting custom part placements!
        store.applyBreadboardFix(fixable)
        XCTAssertTrue(store.breadboardIssues.isEmpty, "Surgical wire fix must resolve the missing connection cleanly")
        XCTAssertEqual(store.breadboardLayout.placements, originalPlacements, "Surgical fix must preserve all user part placements")

        // 2. Deliberately inject a shorting jumper between two different nets -> verifier offers removeJumper fix
        let netInfo = store.pcbAnalysis.netInfo
        let supplyPl = store.breadboardLayout.placements.first(where: { pl in
            pl.pinHoles.contains(where: { netInfo.terminalToNet["\(pl.componentID).\($0.key)"] == netInfo.supplyNetID })
        })
        let gndPl = store.breadboardLayout.placements.first(where: { pl in
            pl.pinHoles.contains(where: { netInfo.terminalToNet["\(pl.componentID).\($0.key)"] == netInfo.groundNetID })
        })
        if let sHole = supplyPl?.pinHoles.first(where: { netInfo.terminalToNet["\(supplyPl!.componentID).\($0.key)"] == netInfo.supplyNetID })?.value,
           let gHole = gndPl?.pinHoles.first(where: { netInfo.terminalToNet["\(gndPl!.componentID).\($0.key)"] == netInfo.groundNetID })?.value {
            store.addBreadboardJumper(from: sHole, to: gHole, colorHex: "#EF4444")
            let shortIssues = store.breadboardIssues
            let shortIssue = try XCTUnwrap(shortIssues.first(where: { $0.severity == "error" && $0.fix != nil }), "Short circuit must expose a removeJumper fix")
            store.applyBreadboardFix(shortIssue)
            XCTAssertTrue(store.breadboardIssues.isEmpty, "Removing the shorting jumper must clear the short cleanly")
        }
    }

    @MainActor
    func testCircuitExplainerStagesAndWhatIfExperiments() async throws {
        let enginePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/MacELab.app/Contents/Resources/elab-engine").path
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-explainer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore(persistCookie: false)
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        // 1. Simple LED circuit -> Power, Resistive, Output stages + resistor What-If experiments
        _ = await store.runCommand("example.load", params: ["id": .string("led"), "discard_changes": .bool(true)])
        let ledReport = CircuitExplainerEngine.analyze(snapshot: store.snapshot)
        XCTAssertGreaterThanOrEqual(ledReport.stages.count, 3, "LED circuit should decompose into power, resistor, and LED stages")
        XCTAssertFalse(ledReport.experiments.isEmpty, "LED circuit should produce guided What-If experiments")
        let allLedStageParts = Set(ledReport.stages.flatMap(\.componentIDs))
        XCTAssertEqual(allLedStageParts, Set(store.snapshot?.components.map(\.id) ?? []), "Every component must appear in a stage")

        // 2. RC Charging circuit -> executes a real live before/after What-If comparison against the Go engine
        _ = await store.runCommand("example.load", params: ["id": .string("rc"), "discard_changes": .bool(true)])
        let rcReport = CircuitExplainerEngine.analyze(snapshot: store.snapshot)
        XCTAssertGreaterThanOrEqual(rcReport.stages.count, 2, "RC circuit should decompose cleanly into stages")
        let rcExp = try XCTUnwrap(rcReport.experiments.first(where: { !$0.probeID.isEmpty }), "RC circuit must offer a probe-backed What-If experiment")

        let client = try XCTUnwrap(store.client)
        let guards = try XCTUnwrap(store.currentGuards)
        let cmp = try await client.compareChange(
            part: rcExp.partID,
            value: rcExp.proposedValueText,
            probe: rcExp.probeID,
            durationS: rcExp.durationS,
            revision: guards.revision,
            generation: guards.generation
        )
        XCTAssertFalse(cmp.before.isEmpty, "Live What-If comparison must return baseline waveform points")
        XCTAssertFalse(cmp.after.isEmpty, "Live What-If comparison must return trial waveform points")
        let summary = CircuitExplainerEngine.summarizeComparison(cmp)
        XCTAssertFalse(summary.plainSummary.isEmpty, "Comparison summary must generate a plain-language takeaway")

        // 3. 555 Flasher & Full Class-AB Amplifier -> audio amp gets dedicated 5-stage hi-fi breakdown
        _ = await store.runCommand("example.load", params: ["id": .string("555-flasher"), "discard_changes": .bool(true)])
        let timerReport = CircuitExplainerEngine.analyze(snapshot: store.snapshot)
        XCTAssertTrue(timerReport.stages.contains(where: { $0.title.contains("555") }), "555 circuit should get tailored 555 stage explanation")

        _ = await store.runCommand("example.load", params: ["id": .string("full-class-ab"), "discard_changes": .bool(true)])
        let ampReport = CircuitExplainerEngine.analyze(snapshot: store.snapshot)
        XCTAssertEqual(ampReport.archetype, .audioPowerAmp, "Class-AB amplifier should be classified as Audio Power Amp")
        XCTAssertGreaterThanOrEqual(ampReport.stages.count, 4, "Class-AB amp should break into split power, preamp, VAS/bias, output, and load stages")
        let nonElectricalKinds: Set<String> = ["junction", "net-label", "circuit-block"]
        let expectedElectricalIDs = Set((store.snapshot?.components ?? []).filter { !nonElectricalKinds.contains($0.kind) }.map(\.id))
        XCTAssertEqual(Set(ampReport.stages.flatMap(\.componentIDs)), expectedElectricalIDs, "All Class-AB electrical parts must be accounted for across stages (excluding non-electrical junctions/net-labels)")
    }

    @MainActor
    func testRealPartCatalogAndMyPartsBinPersistence() async throws {
        // 1. Offline SMD-first curated catalog coverage
        let catalog = CuratedRealPartLibrary.allBundledParts
        XCTAssertGreaterThanOrEqual(catalog.count, 110, "Offline curated catalog should contain 110+ real SMD & THT parts")
        XCTAssertGreaterThanOrEqual(catalog.filter(\.isSMD).count, 100, "SMD-first catalog should provide 100+ SMD parts")
        XCTAssertNotNil(catalog.first(where: { $0.mpn == "MMBT3904" && $0.packageCode == .sot23 && $0.simulation.bipolar != nil }))
        XCTAssertNotNil(catalog.first(where: { $0.mpn == "TL072IDR" && $0.packageCode == .soic8 && $0.simulation.opamp != nil }))
        XCTAssertNotNil(catalog.first(where: { $0.mpn == "MJD31CT4G" && $0.packageCode == .dpak }))
        XCTAssertNotNil(catalog.first(where: { $0.mpn == "AMS1117-3.3" && $0.packageCode == .sot223 }))

        // 2. Verify pinout truth difference: 2N3904 (E-B-C) vs BC547B (C-B-E) vs MMBT3904 SOT-23 (B-E-C)
        let q3904 = try XCTUnwrap(catalog.first(where: { $0.mpn == "2N3904" }))
        let q547 = try XCTUnwrap(catalog.first(where: { $0.mpn == "BC547B" }))
        let qMMBT = try XCTUnwrap(catalog.first(where: { $0.mpn == "MMBT3904" }))
        XCTAssertEqual(q3904.pinout.map(\.terminalName), ["emitter", "base", "collector"])
        XCTAssertEqual(q547.pinout.map(\.terminalName), ["collector", "base", "emitter"])
        XCTAssertEqual(qMMBT.pinout.map(\.terminalName), ["base", "emitter", "collector"])

        // 3. My Parts Bin starter-kit stocking & disk persistence across reloads
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-partsbin-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let bin1 = PartsBinStore(dataDirectory: tmpDir)
        XCTAssertEqual(bin1.totalBinPartTypes, 0)
        let r0805Kit = try XCTUnwrap(CuratedRealPartLibrary.starterKits.first(where: { $0.id == "kit-0805-resistors" }))
        bin1.applyStarterKit(r0805Kit)
        XCTAssertEqual(bin1.totalBinPartTypes, r0805Kit.partIDs.count)
        bin1.setBinEntry(partID: "smd-bjt-mmbt3904", quantity: 42, location: "SMD Tray A1", notes: "Main reel")

        // Reload fresh store from disk -> verify persistence
        let bin2 = PartsBinStore(dataDirectory: tmpDir)
        XCTAssertEqual(bin2.quantityInBin(partID: "smd-bjt-mmbt3904"), 42)
        XCTAssertEqual(bin2.entry(for: "smd-bjt-mmbt3904")?.locationLabel, "SMD Tray A1")
        XCTAssertEqual(bin2.totalBinPartTypes, r0805Kit.partIDs.count + 1)

        // 4. Live fit evaluation catches 0805 overload vs 2512 safe fit
        let hotR = ComponentModel(
            id: "R1", kind: "resistor", name: "Resistor", terminals: ["a", "b"],
            position: ELabPoint(x: 0, y: 0), value: 10, unit: "Ω", model: nil, rotation: 0,
            label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil,
            illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil,
            block: nil, thermal: nil, device: nil, power: nil
        )
        let hotNet = PhysicalNetInfo(
            terminalToNet: [:], netToTerminals: [:], groundNetID: nil, supplyNetID: nil,
            netPeakCurrentA: [:], componentPowerW: ["R1": 0.45]
        )
        let r0805_10 = try XCTUnwrap(bin2.part(id: "smd-r-0805-10r"))
        let r2512_10 = try XCTUnwrap(bin2.part(id: "smd-r-2512-10r"))
        XCTAssertEqual(RealPartFitEvaluator.evaluate(part: r0805_10, for: hotR, snapshot: nil, netInfo: hotNet).severity, .overload)
        XCTAssertEqual(RealPartFitEvaluator.evaluate(part: r2512_10, for: hotR, snapshot: nil, netInfo: hotNet).severity, .excellent)
    }

    @MainActor
    func testRealPartAssignmentLiveSolverSyncAndDatasheetSafety() async throws {
        let enginePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/MacELab.app/Contents/Resources/elab-engine").path
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-rpsync-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore(persistCookie: false)
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        // 1. Load NPN switch example and assign real SMD MMBT3904 -> pushes real bipolar Ebers-Moll & thermal params to Go engine!
        _ = await store.runCommand("example.load", params: ["id": .string("npn"), "discard_changes": .bool(true)])
        let qComp = try XCTUnwrap(store.snapshot?.components.first(where: { $0.kind == "npn" }))
        let mmbt3904 = try XCTUnwrap(CuratedRealPartLibrary.partByID["smd-bjt-mmbt3904"])
        await store.assignRealPart(mmbt3904, toComponentID: qComp.id)

        XCTAssertEqual(store.assignedRealParts[qComp.id], mmbt3904.id)
        let updatedQ = try XCTUnwrap(store.snapshot?.components.first(where: { $0.id == qComp.id }))
        XCTAssertEqual(updatedQ.device?["bipolar"]?["forward_beta"]?.doubleValue, 200.0, "ELab Go engine should receive MMBT3904 forward_beta = 200")
        XCTAssertEqual(updatedQ.device?["bipolar"]?["early_voltage_v"]?.doubleValue, 74.0, "ELab Go engine should receive MMBT3904 early_voltage_v = 74")

        // Verify Safety Advisor switches to MMBT3904 SOT-23 datasheet limits & B-E-C pinout
        let safetyReport = ComponentSafetyAdvisor.evaluate(
            component: updatedQ,
            snapshot: store.snapshot,
            netInfo: store.pcbAnalysis.netInfo,
            realPart: mmbt3904
        )
        XCTAssertEqual(safetyReport.packageTitle, "MMBT3904 · SOT-23")
        XCTAssertEqual(safetyReport.pinoutRows.first?.role, "B (base)")
        XCTAssertTrue(safetyReport.metrics.contains(where: { $0.limitText == "350 mW" }))

        // 2. Load AC Op-Amp example and assign real SMD LM358DR -> pushes 1 MHz GBW & 0.3 V/us slew rate, then TL072IDR (clamped to solver max 1 MHz / 10 V/us)!
        _ = await store.runCommand("example.load", params: ["id": .string("ac-opamp"), "discard_changes": .bool(true)])
        let opComp = try XCTUnwrap(store.snapshot?.components.first(where: { $0.kind == "opamp" }))
        let lm358 = try XCTUnwrap(CuratedRealPartLibrary.partByID["smd-ic-lm358dr"])
        await store.assignRealPart(lm358, toComponentID: opComp.id)

        let updatedLM = try XCTUnwrap(store.snapshot?.components.first(where: { $0.id == opComp.id }))
        XCTAssertEqual(updatedLM.device?["opamp_dynamics"]?["gain_bandwidth_hz"]?.doubleValue, 1_000_000.0)
        XCTAssertEqual(updatedLM.device?["opamp_dynamics"]?["slew_v_per_s"]?.doubleValue, 300_000.0)

        let tl072 = try XCTUnwrap(CuratedRealPartLibrary.partByID["smd-ic-tl072idr"])
        await store.assignRealPart(tl072, toComponentID: opComp.id)
        let updatedTL = try XCTUnwrap(store.snapshot?.components.first(where: { $0.id == opComp.id }))
        XCTAssertEqual(updatedTL.device?["opamp_dynamics"]?["gain_bandwidth_hz"]?.doubleValue, 1_000_000.0)
        XCTAssertEqual(updatedTL.device?["opamp_dynamics"]?["slew_v_per_s"]?.doubleValue, 10_000_000.0)
    }

    @MainActor
    func testBinAwareAutoAssignRealSMDPartsAndFootprintResolution() async throws {
        let enginePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/MacELab.app/Contents/Resources/elab-engine").path
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-autoassign-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore(persistCookie: false)
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        // Stock an isolated My Parts Bin with SMD 0805 Resistors + SMD Semiconductors + Power Pack
        let bin = PartsBinStore(dataDirectory: tmpDir)
        for kitID in ["kit-0805-resistors", "kit-0805-caps", "kit-smd-semis", "kit-smd-power-audio"] {
            if let kit = CuratedRealPartLibrary.starterKits.first(where: { $0.id == kitID }) {
                bin.applyStarterKit(kit)
            }
        }

        // Load full 41-part Class-AB Power Amplifier and run 1-click Bin-Aware SMD Auto-Assign!
        _ = await store.runCommand("example.load", params: ["id": .string("full-class-ab"), "discard_changes": .bool(true)])
        let report = await store.autoAssignRealParts(preferSMD: true, syncSolver: false, binStore: bin)

        XCTAssertGreaterThanOrEqual(report.assignedCount, 30, "Class-AB amp should auto-assign 30+ real SMD parts")
        XCTAssertGreaterThan(report.fromBinCount, 25, "Auto-Assign should prefer parts already stocked in My Parts Bin")
        XCTAssertTrue(report.assignments.values.allSatisfy(\.isSMD), "SMD-first Auto-Assign should pick SMD parts across the board")

        // Verify PCB placements now resolve exact real SMD footprints (0805/1206/2512/SOT-23/DPAK)
        let assignedPlacements = store.pcbLayout.placements.filter { $0.realPartID != nil }
        XCTAssertGreaterThanOrEqual(assignedPlacements.count, 30)
        for pl in assignedPlacements {
            if let comp = store.snapshot?.components.first(where: { $0.id == pl.componentID }) {
                let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
                XCTAssertEqual(fp.style, .smd, "\(comp.id) should resolve to an SMD footprint")
            }
        }

        // Verify distinct SMD packages actually produce distinct IPC pad geometries (0805 vs 2512 vs SOT-223 vs DPAK)
        let rComp = try XCTUnwrap(store.snapshot?.components.first(where: { $0.kind == "resistor" }))
        let fp0805 = PhysicalFootprintLibrary.footprint(for: rComp, realPart: try XCTUnwrap(CuratedRealPartLibrary.partByID["smd-r-0805-1k"]))
        let fp2512 = PhysicalFootprintLibrary.footprint(for: rComp, realPart: try XCTUnwrap(CuratedRealPartLibrary.partByID["smd-r-2512-1k"]))
        XCTAssertLessThan(fp0805.bodyWidthMM, fp2512.bodyWidthMM, "2512 1W SMD resistor must be physically larger than 0805")
    }

    @MainActor
    func testSmartBOMBinShortageJLCPCBCPLAndSpiceModelImport() async throws {
        // 1. SPICE .model multiline card parser (with f/p/n/u/k/meg suffixes) -> RealPartSpec + Bin persistence
        let spiceCard = """
        * Vendor ON Semi BC847C card
        .model BC847C NPN(IS=1.822f BF=480 VAF=80 BR=4.2
        + CJE=11.5p CJC=3.8p TF=0.4n)
        """
        let parsed = try XCTUnwrap(SpiceModelParser.parse(spiceCard))
        XCTAssertEqual(parsed.modelName, "BC847C")
        XCTAssertEqual(parsed.spiceType, "NPN")
        XCTAssertEqual(parsed.params["BF"] ?? 0, 480, accuracy: 0.01)
        XCTAssertEqual(parsed.params["IS"] ?? 0, 1.822e-15, accuracy: 1e-18)
        XCTAssertEqual(parsed.params["CJE"] ?? 0, 11.5e-12, accuracy: 1e-15)

        let customSpec = parsed.toRealPartSpec(manufacturer: "Nexperia", packageCode: .sot23, lcscCode: "C2149")
        XCTAssertEqual(customSpec.simulation.bipolar?.forwardBeta, 480)
        XCTAssertEqual(customSpec.source, .custom)

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-spicebom-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let bin1 = PartsBinStore(dataDirectory: tmpDir)
        bin1.addCustomPart(customSpec, addToBinQty: 30, location: "Custom SMD Reel")
        let bin2 = PartsBinStore(dataDirectory: tmpDir)
        XCTAssertNotNil(bin2.part(id: customSpec.id), "Imported SPICE custom part must persist across restarts")
        XCTAssertEqual(bin2.quantityInBin(partID: customSpec.id), 30)

        // 2. Smart BOM with Real Parts, Bin Stock vs Shortage, Need-to-Order CSV & JLCPCB BOM + CPL CSV
        let r1 = ComponentModel(
            id: "R1", kind: "resistor", name: "Resistor", terminals: ["a", "b"],
            position: ELabPoint(x: 0, y: 0), value: 1000, unit: "Ω", model: nil, rotation: 0,
            label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil,
            illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil,
            block: nil, thermal: nil, device: nil, power: nil
        )
        let q1 = ComponentModel(
            id: "Q1", kind: "npn", name: "NPN", terminals: ["base", "collector", "emitter"],
            position: ELabPoint(x: 100, y: 0), value: nil, unit: nil, model: nil, rotation: 0,
            label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil,
            illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil,
            block: nil, thermal: nil, device: nil, power: nil
        )
        let snap = WorkbenchSnapshot(
            document: DocumentState(dirty: false, generation: 1),
            commandRevision: 1, revision: 1,
            components: [r1, q1], wires: [], status: "ready", paused: false, canUndo: false, canRedo: false
        )
        var pcb = PCBLayout()
        pcb.widthMM = 60; pcb.heightMM = 40
        pcb.placements = [
            PCBPlacement(componentID: "R1", xMM: 15, yMM: 12, rotationDeg: 90, footprintStyle: .smd, side: .front, realPartID: "smd-r-0805-1k"),
            PCBPlacement(componentID: "Q1", xMM: 32, yMM: 22, rotationDeg: 0, footprintStyle: .smd, side: .back, realPartID: customSpec.id)
        ]

        // Q1 is in bin (30 pcs); R1 is NOT in bin (0 pcs) -> Order List should include R1 and omit Q1!
        let bomRows = SmartBOMGenerator.rows(
            from: snap,
            pcb: pcb,
            assignedRealParts: ["R1": "smd-r-0805-1k", "Q1": customSpec.id],
            allParts: bin2.allParts,
            binEntries: bin2.binEntries
        )
        let rRow = try XCTUnwrap(bomRows.first(where: { $0.designators.contains("R1") }))
        let qRow = try XCTUnwrap(bomRows.first(where: { $0.designators.contains("Q1") }))
        XCTAssertEqual(rRow.mpn, "RC0805FR-071KL")
        XCTAssertEqual(rRow.lcscCode, "C17513")
        XCTAssertEqual(rRow.shortageCount, 1)
        XCTAssertEqual(qRow.mpn, "BC847C")
        XCTAssertEqual(qRow.shortageCount, 0)

        let orderCSV = SmartBOMGenerator.needToOrderCSV(rows: bomRows)
        XCTAssertTrue(orderCSV.contains("RC0805FR-071KL"), "Order CSV must include parts missing from My Bin")
        XCTAssertFalse(orderCSV.contains("BC847C"), "Order CSV must omit parts already stocked in My Bin")

        let jlcBOM = SmartBOMGenerator.jlcpcbBOMCSV(rows: bomRows)
        XCTAssertTrue(jlcBOM.hasPrefix("Comment,Designator,Footprint,LCSC Part #"))
        XCTAssertTrue(jlcBOM.contains("C17513"))

        let jlcCPL = SmartBOMGenerator.jlcpcbCPLCSV(pcb: pcb, snapshot: snap)
        XCTAssertTrue(jlcCPL.hasPrefix("Designator,Mid X,Mid Y,Layer,Rotation"))
        XCTAssertTrue(jlcCPL.contains("R1,15.000mm,28.000mm,Top,270"))
        XCTAssertTrue(jlcCPL.contains("Q1,32.000mm,18.000mm,Bottom,0"))
    }

    @MainActor
    func testSMDAssemblyTopMarkingsPlanAndInteractiveHTMLExport() throws {
        // 1. Authentic EIA 3/4-digit SMD resistor markings & JEDEC semiconductor laser codes
        XCTAssertEqual(SMDTopMarkingDecoder.resistorEIA3Digit(ohms: 10_000), "103")
        XCTAssertEqual(SMDTopMarkingDecoder.resistorEIA4Digit(ohms: 10_000), "1002")
        XCTAssertEqual(SMDTopMarkingDecoder.resistorEIA3Digit(ohms: 4_700), "472")
        XCTAssertEqual(SMDTopMarkingDecoder.resistorEIA3Digit(ohms: 0.47), "R47")
        XCTAssertEqual(SMDTopMarkingDecoder.inductorCode(henries: 10e-6), "100")

        let q1 = ComponentModel(
            id: "Q1", kind: "npn", name: "NPN", terminals: ["base", "collector", "emitter"],
            position: ELabPoint(x: 0, y: 0), value: nil, unit: nil, model: nil, rotation: 0,
            label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil,
            illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil,
            block: nil, thermal: nil, device: nil, power: nil
        )
        let r1 = ComponentModel(
            id: "R1", kind: "resistor", name: "Resistor", terminals: ["a", "b"],
            position: ELabPoint(x: 40, y: 0), value: 10_000, unit: "Ω", model: nil, rotation: 0,
            label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil,
            illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil,
            block: nil, thermal: nil, device: nil, power: nil
        )
        let r2 = ComponentModel(
            id: "R2", kind: "resistor", name: "Resistor", terminals: ["a", "b"],
            position: ELabPoint(x: 80, y: 0), value: 10_000, unit: "Ω", model: nil, rotation: 0,
            label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil,
            illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil,
            block: nil, thermal: nil, device: nil, power: nil
        )
        let mmbt = try XCTUnwrap(CuratedRealPartLibrary.partByID["smd-bjt-mmbt3904"])
        XCTAssertEqual(SMDTopMarkingDecoder.topMarking(for: q1, realPart: mmbt, packageCode: .sot23), "1AM")

        // 2. SMD Assembly Plan groups identical parts in smallest-to-tallest soldering order (0805 resistors before SOT-23)
        let snap = WorkbenchSnapshot(
            document: DocumentState(dirty: false, generation: 1),
            commandRevision: 1, revision: 1,
            components: [q1, r1, r2], wires: [], status: "ready", paused: false, canUndo: false, canRedo: false
        )
        var pcb = PCBLayout()
        pcb.widthMM = 50; pcb.heightMM = 35
        pcb.placements = [
            PCBPlacement(componentID: "Q1", xMM: 25, yMM: 18, rotationDeg: 0, footprintStyle: .smd, side: .front, realPartID: "smd-bjt-mmbt3904"),
            PCBPlacement(componentID: "R1", xMM: 12, yMM: 12, rotationDeg: 0, footprintStyle: .smd, side: .front, realPartID: "smd-r-0805-10k"),
            PCBPlacement(componentID: "R2", xMM: 18, yMM: 12, rotationDeg: 0, footprintStyle: .smd, side: .front, realPartID: "smd-r-0805-10k")
        ]
        let plan = SMDAssemblyPlanBuilder.build(
            snapshot: snap, pcb: pcb,
            assignedRealParts: ["Q1": "smd-bjt-mmbt3904", "R1": "smd-r-0805-10k", "R2": "smd-r-0805-10k"],
            side: .front
        )
        XCTAssertEqual(plan.groups.count, 2)
        XCTAssertEqual(plan.groups[0].componentIDs, ["R1", "R2"], "0805 resistors should come before SOT-23 transistors in soldering order")
        XCTAssertTrue(plan.groups[0].topMarking.contains("103"))
        XCTAssertEqual(plan.groups[1].topMarking, "1AM")

        // 3. Standalone Interactive HTML iBOM export contains SVG board, markings, designators & localStorage state
        let html = SMDAssemblyHTMLExporter.generateHTML(
            title: "TestBoard", pcb: pcb, snapshot: snap,
            assignedRealParts: ["Q1": "smd-bjt-mmbt3904", "R1": "smd-r-0805-10k", "R2": "smd-r-0805-10k"]
        )
        XCTAssertTrue(html.contains("<svg id=\"board\""))
        XCTAssertTrue(html.contains("1AM"))
        XCTAssertTrue(html.contains("data-id=\"R1\""))
        XCTAssertTrue(html.contains("localStorage"))
    }

    @MainActor
    func testDirectRealPartPlacementFromMyBinPalette() async throws {
        let enginePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/MacELab.app/Contents/Resources/elab-engine").path
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-directplace-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore(persistCookie: false)
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        _ = await store.runCommand("circuit.clear", params: ["discard_changes": .bool(true)])

        // Place real SMD 0805 4.7 kΩ resistor directly from palette -> places resistor, sets 4.7 kΩ, assigns MPN
        let r4k7 = try XCTUnwrap(CuratedRealPartLibrary.partByID["smd-r-0805-4k7"])
        let placedRID = await store.placeRealPart(r4k7, at: ELabPoint(x: 100, y: 100))
        let rID = try XCTUnwrap(placedRID)
        XCTAssertEqual(store.assignedRealParts[rID], r4k7.id)
        let rComp = try XCTUnwrap(store.snapshot?.components.first(where: { $0.id == rID }))
        XCTAssertEqual(rComp.value ?? 0, 4700, accuracy: 1.0, "Directly placed 4.7 kΩ SMD resistor must set 4700 Ω on the schematic")

        // Place real SMD MMBT3904 directly -> places NPN, assigns SOT-23 MPN, pushes live β=200 to ELab Go engine
        let mmbt = try XCTUnwrap(CuratedRealPartLibrary.partByID["smd-bjt-mmbt3904"])
        let placedQID = await store.placeRealPart(mmbt, at: ELabPoint(x: 240, y: 100))
        let qID = try XCTUnwrap(placedQID)
        XCTAssertEqual(store.assignedRealParts[qID], mmbt.id)
        let qComp = try XCTUnwrap(store.snapshot?.components.first(where: { $0.id == qID }))
        XCTAssertEqual(qComp.device?["bipolar"]?["forward_beta"]?.doubleValue, 200.0)
    }

    @MainActor
    func testRealMOSFETDiodeLEDAndRegulatorPhysicsSyncEndToEnd() async throws {
        let enginePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/MacELab.app/Contents/Resources/elab-engine").path
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-phys3-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore(persistCookie: false)
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        // 1. LED example: swap Red LED (Vf~2.0V) -> Blue SMD LED (Vf~3.1V) and confirm live forward drop rises cleanly!
        _ = await store.runCommand("example.load", params: ["id": .string("led"), "discard_changes": .bool(true)])
        let ledComp = try XCTUnwrap(store.snapshot?.components.first(where: { $0.kind == "led" }))
        let blueLED = try XCTUnwrap(CuratedRealPartLibrary.partByID["smd-led-0805-blue"])
        await store.assignRealPart(blueLED, toComponentID: ledComp.id)
        let updatedLED = try XCTUnwrap(store.snapshot?.components.first(where: { $0.id == ledComp.id }))
        XCTAssertEqual(updatedLED.device?["diode"]?["emission_coefficient"]?.doubleValue, 2.15)

        // 2. Regulator example: assign AMS1117-3.3 -> pushes 1.1V dropout, 1.0A limit, and 3.3V output!
        _ = await store.runCommand("example.load", params: ["id": .string("regulator-supply"), "discard_changes": .bool(true)])
        if let regComp = store.snapshot?.components.first(where: { $0.kind == "linear-regulator" || $0.kind == "ldo-regulator" }) {
            let ams = try XCTUnwrap(CuratedRealPartLibrary.partByID["smd-reg-ams1117-3v3"])
            await store.assignRealPart(ams, toComponentID: regComp.id)
            let updatedReg = try XCTUnwrap(store.snapshot?.components.first(where: { $0.id == regComp.id }))
            XCTAssertEqual(updatedReg.device?["regulator"]?["dropout_v"]?.doubleValue, 1.1)
            XCTAssertEqual(updatedReg.device?["regulator"]?["current_limit_a"]?.doubleValue, 1.0)
        }

        // 3. MOSFET: place AO3400A directly and verify threshold_v=1.0 & beta=11.0 synced to ELab Go engine!
        let ao3400 = try XCTUnwrap(CuratedRealPartLibrary.partByID["smd-mos-ao3400a"])
        let placedMID = await store.placeRealPart(ao3400, at: ELabPoint(x: 200, y: 200))
        let mID = try XCTUnwrap(placedMID)
        let updatedM = try XCTUnwrap(store.snapshot?.components.first(where: { $0.id == mID }))
        XCTAssertEqual(updatedM.device?["mosfet"]?["threshold_v"]?.doubleValue, 1.0)
        XCTAssertEqual(updatedM.device?["mosfet"]?["beta_a_per_v2"]?.doubleValue, 11.0)
    }

    @MainActor
    func testOrderCSVAutoStockBuildBoardDeductionUndoAndLowStock() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-ordercsv-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let bin = PartsBinStore(dataDirectory: tmpDir)

        // 1. Import a realistic LCSC order CSV (matching existing MMBT3904 + 0805 10k + creating 1 brand-new custom SMD part!)
        let lcscCSV = """
        LCSC Part Number,Manufacture Part Number,Manufacturer,Package,Order Qty.,Description
        C20526,MMBT3904,ON Semiconductor,SOT-23,10,"40V 200mA NPN Transistor"
        C17414,RC0805FR-0710KL,Yageo,0805,4,"10k 1% 0805 Resistor"
        C999123,SI2301CDS-T1-GE3,Vishay,SOT-23,20,"20V 2.3A P-Channel MOSFET"
        """
        let summary = OrderCSVImporter.importOrderCSV(lcscCSV, into: bin, defaultLocation: "LCSC Order #42")
        XCTAssertEqual(summary.matchedExistingCount, 2)
        XCTAssertEqual(summary.createdCustomCount, 1)
        XCTAssertEqual(summary.totalUnitsAdded, 34)
        XCTAssertEqual(bin.quantityInBin(partID: "smd-bjt-mmbt3904"), 10)
        XCTAssertEqual(bin.quantityInBin(partID: "smd-r-0805-10k"), 4)
        XCTAssertTrue(bin.isLowStock(partID: "smd-r-0805-10k"), "4 pcs should trigger low-stock alert (<= 5)")
        XCTAssertFalse(bin.isLowStock(partID: "smd-bjt-mmbt3904"), "10 pcs should not be low stock")

        // 2. Round-trip Bin CSV backup export
        let backupCSV = bin.exportBinCSV()
        XCTAssertTrue(backupCSV.contains("MMBT3904"))
        XCTAssertTrue(backupCSV.contains("SI2301CDS-T1-GE3"))

        // 3. Build 1 Board deduction + 1-click Undo restoration
        let rows = [
            SmartBOMRow(id: "r1", quantity: 3, designators: ["R1", "R2", "R3"], partName: "Resistor", valueDisplay: "10 kΩ", footprintName: "0805", notes: "", peakPowerW: nil, recommendedRating: "", realPartID: "smd-r-0805-10k"),
            SmartBOMRow(id: "q1", quantity: 2, designators: ["Q1", "Q2"], partName: "NPN", valueDisplay: "MMBT3904", footprintName: "SOT-23", notes: "", peakPowerW: nil, recommendedRating: "", realPartID: "smd-bjt-mmbt3904")
        ]
        let ded = bin.consumePartsForBuild(rows: rows, boardCount: 1, projectTitle: "AmpRevA")
        XCTAssertEqual(ded.totalUnitsDeducted, 5)
        XCTAssertEqual(bin.quantityInBin(partID: "smd-r-0805-10k"), 1)
        XCTAssertEqual(bin.quantityInBin(partID: "smd-bjt-mmbt3904"), 8)

        XCTAssertTrue(bin.undoLastBuildDeduction())
        XCTAssertEqual(bin.quantityInBin(partID: "smd-r-0805-10k"), 4)
        XCTAssertEqual(bin.quantityInBin(partID: "smd-bjt-mmbt3904"), 10)
    }

    @MainActor
    func testDatasheetThermalDeratingDRCAndOneClickPackageStepUp() throws {
        // 1. Hot 0603 resistor (0.1W, RthJA 310 C/W) dissipating 0.35W + 16V 0603 cap on a 15V rail
        let r1 = ComponentModel(
            id: "R1", kind: "resistor", name: "Resistor", terminals: ["a", "b"],
            position: ELabPoint(x: 0, y: 0), value: 100, unit: "Ω", model: nil, rotation: 0,
            label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil,
            illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil,
            block: nil, thermal: nil, device: nil, power: nil
        )
        let c1 = ComponentModel(
            id: "C1", kind: "capacitor", name: "Capacitor", terminals: ["a", "b"],
            position: ELabPoint(x: 60, y: 0), value: 10e-6, unit: "F", model: nil, rotation: 0,
            label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil,
            illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil,
            block: nil, thermal: nil, device: nil, power: nil
        )
        let wireDisplay = [
            WireDisplay(id: "w1", from: "C1.a", to: "R1.a", voltage: 15.0, current: 0.06, state: nil, reason: nil, color: nil),
            WireDisplay(id: "w2", from: "C1.b", to: "R1.b", voltage: 0.0, current: 0.06, state: nil, reason: nil, color: nil)
        ]
        let disp = CircuitDisplay(
            preferences: DisplayPreferences(voltageColor: true, voltageRange: 15, currentCues: true, currentMotion: false, reducedMotion: false, direction: "conventional"),
            time: 0, animate: false, wires: wireDisplay
        )
        let snap = WorkbenchSnapshot(
            display: disp,
            document: DocumentState(dirty: false, generation: 1),
            commandRevision: 1, revision: 1,
            components: [r1, c1], wires: [], status: "ready", paused: false, canUndo: false, canRedo: false
        )
        let netInfo = PhysicalNetInfo(
            terminalToNet: ["R1.a": "VCC", "R1.b": "GND", "C1.a": "VCC", "C1.b": "GND"],
            netToTerminals: ["VCC": ["R1.a", "C1.a"], "GND": ["R1.b", "C1.b"]],
            groundNetID: "GND", supplyNetID: "VCC",
            netPeakCurrentA: ["VCC": 0.06],
            componentPowerW: ["R1": 0.35, "C1": 0.001]
        )
        var pcb = PCBLayout()
        pcb.widthMM = 60; pcb.heightMM = 40
        pcb.groundPourEnabled = false
        pcb.placements = [
            PCBPlacement(componentID: "R1", xMM: 20, yMM: 20, rotationDeg: 0, footprintStyle: .smd, side: .front, realPartID: "smd-r-0603-100r"),
            PCBPlacement(componentID: "C1", xMM: 40, yMM: 20, rotationDeg: 0, footprintStyle: .smd, side: .front, realPartID: "smd-c-0603-10u")
        ]

        let report = PCBPhysicsAnalyzer.analyze(layout: pcb, snapshot: snap, precomputedNetInfo: netInfo)
        // Verify R1 uses exact RC0603 RthJA (310 C/W) -> Tj >= 25 + 0.35 * 310 = 133.5 C!
        let rEst = try XCTUnwrap(report.thermalEstimates["R1"])
        XCTAssertEqual(rEst.thetaJA, 310.0, accuracy: 1.0, "Thermal analyzer must use exact RC0603 datasheet RthJA = 310 C/W")
        XCTAssertGreaterThan(rEst.estimatedTempC, 130.0)

        // Verify both overload finding & 70% capacitor voltage derating finding include 1-click Step-Up upgrades!
        let pFinding = try XCTUnwrap(report.findings.first(where: { $0.code == "realpart-power-overload" && $0.componentID == "R1" }))
        let pUpgradeID = try XCTUnwrap(pFinding.suggestedUpgradePartID, "Overloaded 0603 resistor must suggest a 1-click step-up package")
        let pUpgrade = try XCTUnwrap(CuratedRealPartLibrary.partByID[pUpgradeID])
        XCTAssertEqual(pUpgrade.packageCode, .r2512, "0.35 W load on 100 Ω resistor must step up to 1 W 2512 SMD package")

        let cFinding = try XCTUnwrap(report.findings.first(where: { $0.code == "realpart-cap-derating" && $0.componentID == "C1" }))
        let cUpgradeID = try XCTUnwrap(cFinding.suggestedUpgradePartID, "16V cap at 15V must suggest a higher-voltage capacitor upgrade")
        let cUpgrade = try XCTUnwrap(CuratedRealPartLibrary.partByID[cUpgradeID])
        XCTAssertGreaterThanOrEqual(cUpgrade.ratings.maxVoltageV ?? 0, 25.0)
    }

    @MainActor
    func testPCBShopDrawingFabricationAssemblySchematicPDFSVGDXF() async throws {
        let store = WorkbenchStore()
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        // Load full Class-AB Power Amplifier, optimize PCB & auto-assign real SMD parts
        await store.runCommand("example.load", params: ["id": .string("full-class-ab")])
        store.syncPhysicalLayoutsIfNeeded()
        store.autoOptimizePCB()
        _ = await store.autoAssignRealParts(preferSMD: true, syncSolver: false)

        var assignedMap: [String: RealPartSpec] = [:]
        for (cid, pid) in store.assignedRealParts {
            if let rp = PartsBinStore.shared.part(id: pid) {
                assignedMap[cid] = rp
            }
        }

        var opts = PCBDrawingOptions()
        opts.paper = .a3
        opts.scale = .automatic
        opts.showCenterMarks = true
        opts.showMountingDimensions = true
        opts.showTopMarkings = true
        opts.showDetailView = true
        opts.detailMagnification = 3
        opts.titleBlock.partNumber = "AMP-CLASSAB-01"
        opts.titleBlock.revision = "B"
        opts.titleBlock.customNotes = "Impedance controlled 50 ohm single-ended."

        // 1. Render complete 3-sheet PDF drawing set (Fabrication + Assembly + Schematic)
        let result = PCBShopDrawingEngine.render(
            options: opts,
            sheets: PCBDrawingSheetKind.allCases,
            documentTitle: "Full Hi-Fi Class-AB Power Amplifier",
            layout: store.pcbLayout,
            snapshot: store.snapshot,
            scene: store.scene,
            physics: store.pcbAnalysis.physicsReport,
            assignedRealParts: assignedMap
        )

        XCTAssertTrue(result.warnings.isEmpty, "Automatic A3 shop drawing should fit cleanly without warnings")
        XCTAssertEqual(result.vectorPages.count, 3, "Full shop drawing set must contain Fabrication, Assembly & Schematic sheets")
        XCTAssertGreaterThan(result.pdfData.count, 5_000)

        let pdfDoc = try XCTUnwrap(PDFDocument(data: result.pdfData), "Generated bytes must parse as a valid PDFDocument")
        XCTAssertEqual(pdfDoc.pageCount, 3)

        // 2. Verify Drill Table contains M3 NPTH mounting holes + PTH vias/leads
        XCTAssertTrue(result.drillTable.contains(where: { !$0.plated && abs($0.diameterMM - 3.20) < 0.05 && $0.count == 4 }))
        XCTAssertTrue(result.drillTable.contains(where: { $0.plated && $0.count > 0 }))

        // 3. Verify Assembly BOM contains grouped real SMD parts with LCSC codes
        XCTAssertGreaterThan(result.bomRows.count, 5)
        XCTAssertTrue(result.bomRows.contains(where: { $0.lcscCode.hasPrefix("C") }))

        // 4. Verify Detail A enlargement generated .detail vector primitives on Fabrication sheet
        let fabPage = result.vectorPages[0]
        XCTAssertTrue(fabPage.items.contains(where: { $0.layer == .detail }))
        XCTAssertTrue(fabPage.items.contains(where: { $0.layer == .dimensions }))

        // 5. Verify Editable Vector SVG output (physical mm dimensions + named layer groups + Title Block)
        let svgData = PCBShopDrawingEngine.encodeSVG(page: fabPage)
        let svgText = try XCTUnwrap(String(data: svgData, encoding: .utf8))
        XCTAssertTrue(svgText.contains("<svg"))
        XCTAssertTrue(svgText.contains("width=\"420.00mm\""))
        XCTAssertTrue(svgText.contains("<g id=\"OUTLINE\">"))
        XCTAssertTrue(svgText.contains("<g id=\"DRILL\">"))
        XCTAssertTrue(svgText.contains("<g id=\"DIMENSIONS\">"))
        XCTAssertTrue(svgText.contains("AMP-CLASSAB-01"))

        // 6. Verify Named-Layer CAD DXF output (millimeter header, layers, LINE/CIRCLE/TEXT, EOF)
        let dxfData = PCBShopDrawingEngine.encodeDXF(page: fabPage)
        let dxfText = try XCTUnwrap(String(data: dxfData, encoding: .utf8))
        XCTAssertTrue(dxfText.contains("$INSUNITS"))
        XCTAssertTrue(dxfText.contains("OUTLINE"))
        XCTAssertTrue(dxfText.contains("DIMENSIONS"))
        XCTAssertTrue(dxfText.contains("CIRCLE"))
        XCTAssertTrue(dxfText.contains("AMP-CLASSAB-01"))
        XCTAssertTrue(dxfText.hasSuffix("EOF"))

        // 7. Verify synchronous Retina rasterizer produces visible, non-blank pixels on ALL 3 sheets!
        let dumpDir = ProcessInfo.processInfo.environment["MACELAB_DUMP_DRAWINGS_DIR"]
        for pageIdx in 0..<3 {
            let img = try XCTUnwrap(PCBShopDrawingEngine.renderPreviewImage(pdfData: result.pdfData, pageIndex: pageIdx, targetScale: 1.5))
            var rect = CGRect(origin: .zero, size: img.size)
            let cgImg = try XCTUnwrap(img.cgImage(forProposedRect: &rect, context: nil, hints: nil))
            XCTAssertGreaterThan(cgImg.width, 800)
            XCTAssertGreaterThan(cgImg.height, 500)

            // Verify sheet is NOT blank white: sample raw RGBA pixels and require significant ink coverage
            let dataProvider = try XCTUnwrap(cgImg.dataProvider)
            let rawData = try XCTUnwrap(dataProvider.data) as Data
            var nonWhitePixels = 0
            let strideBytes = max(4, (rawData.count / 40_000) * 4)
            var offset = 0
            while offset + 3 < rawData.count {
                let r = rawData[offset], g = rawData[offset + 1], b = rawData[offset + 2]
                if r < 245 || g < 245 || b < 245 { nonWhitePixels += 1 }
                offset += strideBytes
            }
            XCTAssertGreaterThan(nonWhitePixels, 200, "Sheet \(pageIdx + 1) must contain visible drawn ink (not blank)")

            if let dumpDir, !dumpDir.isEmpty {
                let rep = NSBitmapImageRep(cgImage: cgImg)
                if let png = rep.representation(using: .png, properties: [:]) {
                    let outURL = URL(fileURLWithPath: dumpDir).appendingPathComponent("sheet-\(pageIdx + 1).png")
                    try png.write(to: outURL)
                }
            }
        }
    }

    @MainActor
    func testLiveFunctionGeneratorAndDigitalLogicAnalyzerBench() async throws {
        // 1. Pure Function Generator math: log frequency mapping, pulse durations, preview samples
        for hz in [1.0, 60.0, 440.0, 1000.0, 10_000.0, 50_000.0] {
            let norm = FunctionGeneratorEngine.frequencyToNormalized(hz)
            let back = FunctionGeneratorEngine.normalizedToFrequency(norm)
            XCTAssertEqual(back, hz, accuracy: hz * 0.002, "Log frequency slider must round-trip accurately")
        }
        let dur = FunctionGeneratorEngine.pulseDurations(frequencyHz: 1000.0, dutyPercent: 25.0)
        XCTAssertEqual(dur.highS, 250e-6, accuracy: 1e-9)
        XCTAssertEqual(dur.lowS, 750e-6, accuracy: 1e-9)

        let sineCh = FunctionGeneratorChannel(
            id: "V1", name: "Sine", componentKind: "sine-source", sourceKind: .sine,
            frequencyHz: 1000, amplitudeV: 5.0, offsetV: 1.0, phaseDeg: 0, dutyPercent: 50, lowV: 0, riseS: 0, fallS: 0
        )
        let activeSamples = FunctionGeneratorEngine.previewSamples(for: sineCh, muted: false)
        let mutedSamples = FunctionGeneratorEngine.previewSamples(for: sineCh, muted: true)
        XCTAssertEqual(activeSamples.count, 96)
        XCTAssertGreaterThan((activeSamples.map(\.v).max() ?? 0) - (activeSamples.map(\.v).min() ?? 0), 9.0)
        XCTAssertEqual(mutedSamples.map(\.v).max() ?? -99, 1.0, accuracy: 1e-6, "Muted sine should sit flat at DC offset")

        // 2. Pure Logic Analyzer digitization: 1 kHz 25% duty 5V square wave with Schmitt hysteresis
        var sqPts: [ScopePoint] = []
        let totalT = 0.005 // 5 cycles at 1 kHz
        let nSamples = 500
        for i in 0...nSamples {
            let t = totalT * Double(i) / Double(nSamples)
            let phase = (t * 1000.0).truncatingRemainder(dividingBy: 1.0)
            let v = phase < 0.25 ? 4.9 : 0.1
            sqPts.append(ScopePoint(timeS: t, value: v))
        }
        let sqTrace = ScopeTrace(probe: ProbeSpec(id: "v:CLK", label: "CLK", unit: "V", positive: "CLK.out", reference: "GND"), points: sqPts)
        let dig = LogicAnalyzerEngine.digitize(trace: sqTrace, family: .cmos5V)
        XCTAssertEqual(try XCTUnwrap(dig.frequencyHz), 1000.0, accuracy: 25.0)
        XCTAssertEqual(try XCTUnwrap(dig.dutyCyclePercent), 25.0, accuracy: 2.5)
        XCTAssertGreaterThanOrEqual(dig.edges.count, 8)
        XCTAssertEqual(dig.glitchCount, 0)

        // 3. Parallel 4-bit binary counter bus decode (0x0 -> 0xF) + CSV export
        var bitChannels: [LogicChannelResult] = []
        for bit in 0..<4 {
            var pts: [ScopePoint] = []
            for step in 0..<16 {
                let t0 = Double(step) * 0.001
                let t1 = t0 + 0.00095
                let isHi = ((step >> bit) & 1) == 1
                pts.append(ScopePoint(timeS: t0, value: isHi ? 5.0 : 0.0))
                pts.append(ScopePoint(timeS: t1, value: isHi ? 5.0 : 0.0))
            }
            let tr = ScopeTrace(probe: ProbeSpec(id: "v:Q\(bit)", label: "Q\(bit)", unit: "V", positive: "U1.Q\(bit)", reference: "GND"), points: pts)
            bitChannels.append(LogicAnalyzerEngine.digitize(trace: tr, family: .cmos5V))
        }
        let bus = LogicAnalyzerEngine.decodeParallelBus(channels: bitChannels, lsbFirst: true)
        let decodedValues = bus.map(\.value)
        XCTAssertEqual(decodedValues, Array(0..<16), "4-bit counter bus must decode cleanly from 0x0 through 0xF")
        XCTAssertEqual(bus.last?.formatted(radix: .hex), "0xF")
        XCTAssertEqual(bus.last?.formatted(radix: .bin), "1111")

        let csv = LogicAnalyzerEngine.exportCSV(channels: bitChannels, bus: bus)
        XCTAssertTrue(csv.hasPrefix("time_s,Q0,Q1,Q2,Q3,bus_hex,bus_dec"))
        XCTAssertTrue(csv.contains("0xF,15"))

        // 4. Live Engine Integration: discover channels on ac-opamp + auto-pick digital probes on binary-counter
        let store = WorkbenchStore()
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        await store.runCommand("example.load", params: ["id": .string("ac-opamp")])
        let acChannels = FunctionGeneratorEngine.discoverChannels(snapshot: store.snapshot)
        XCTAssertTrue(acChannels.contains(where: { $0.sourceKind == .sine }), "ac-opamp must expose a live Sine Function Generator channel")

        await store.runCommand("example.load", params: ["id": .string("binary-counter")])
        let recommended = LogicAnalyzerEngine.recommendedDigitalProbeIDs(snapshot: store.snapshot)
        XCTAssertGreaterThanOrEqual(recommended.count, 3, "binary-counter should auto-recommend digital output probes")
    }

    @MainActor
    func testCustomRealPartCreatorAndDatasheetSpecExtractor() throws {
        // 1. LCSC MOSFET snippet extraction
        let mosText = """
        Mfr. Part #: AO3400A
        Manufacturer: Alpha & Omega
        LCSC Part: C20917
        Package: SOT-23
        Description: 30V 5.8A N-Channel MOSFET, Vgs(th)=1.05V, Rds(on)=28mOhm @ 4.5V, Pd=1.4W, RthJA=90°C/W
        """
        let mosDraft = DatasheetSpecExtractor.extract(from: mosText)
        XCTAssertEqual(mosDraft.mpn, "AO3400A")
        XCTAssertEqual(mosDraft.manufacturer, "Alpha & Omega")
        XCTAssertEqual(mosDraft.lcscCode, "C20917")
        XCTAssertEqual(mosDraft.category, .mosfetJfet)
        XCTAssertEqual(mosDraft.elabKind, "nmos")
        XCTAssertEqual(mosDraft.packageCode, .sot23)
        XCTAssertEqual(try XCTUnwrap(mosDraft.maxVoltageV), 30.0, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(mosDraft.maxCurrentA), 5.8, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(mosDraft.maxPowerW), 1.4, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(mosDraft.mosfetVth), 1.05, accuracy: 0.01)
        XCTAssertGreaterThan(try XCTUnwrap(mosDraft.mosfetBeta), 5.0)
        XCTAssertEqual(try XCTUnwrap(mosDraft.rthJA), 90.0, accuracy: 0.1)
        XCTAssertEqual(mosDraft.pinout.count, 3)
        XCTAssertEqual(mosDraft.pinout.map(\.terminalName), ["gate", "source", "drain"])

        // 2. DigiKey Op-Amp snippet extraction
        let opText = """
        Manufacturer Part Number: OPA2134UA
        Manufacturer: Texas Instruments
        Package: SOIC-8
        Description: Dual Audio Operational Amplifier, GBW 8 MHz, Slew Rate 20 V/us, 36V, RthJA 125 C/W
        """
        let opDraft = DatasheetSpecExtractor.extract(from: opText)
        XCTAssertEqual(opDraft.mpn, "OPA2134UA")
        XCTAssertEqual(opDraft.manufacturer, "Texas Instruments")
        XCTAssertEqual(opDraft.category, .opampAnalog)
        XCTAssertEqual(opDraft.elabKind, "opamp")
        XCTAssertEqual(opDraft.packageCode, .soic8)
        XCTAssertEqual(try XCTUnwrap(opDraft.opampGBWHz), 8_000_000, accuracy: 1000)
        XCTAssertEqual(try XCTUnwrap(opDraft.opampSlewVPerUS), 20.0, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(opDraft.rthJA), 125.0, accuracy: 0.1)

        // 3. Yageo 0805 Resistor one-liner extraction
        let resText = "RC0805FR-074K7L Yageo C17673 0805 4.7kOhm ±1% 1/8W 150V Thick Film Chip Resistor"
        let resDraft = DatasheetSpecExtractor.extract(from: resText)
        XCTAssertEqual(resDraft.mpn, "RC0805FR-074K7L")
        XCTAssertEqual(resDraft.manufacturer, "Yageo")
        XCTAssertEqual(resDraft.lcscCode, "C17673")
        XCTAssertEqual(resDraft.category, .resistor)
        XCTAssertEqual(resDraft.packageCode, .r0805)
        XCTAssertEqual(try XCTUnwrap(resDraft.tolerancePct), 1.0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(resDraft.maxPowerW), 0.125, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(resDraft.maxVoltageV), 150.0, accuracy: 0.1)

        // 4. Full SI engineering value parser (pF, nF, µH, RKM, V)
        XCTAssertEqual(try XCTUnwrap(CustomPartCreatorSheet.parseEngineeringValueWithUnits("100 pF")), 100e-12, accuracy: 1e-15)
        XCTAssertEqual(try XCTUnwrap(CustomPartCreatorSheet.parseEngineeringValueWithUnits("22 nF")), 22e-9, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(CustomPartCreatorSheet.parseEngineeringValueWithUnits("10 µH")), 10e-6, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(CustomPartCreatorSheet.parseEngineeringValueWithUnits("4K7")), 4700.0, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(CustomPartCreatorSheet.parseEngineeringValueWithUnits("4.7 kΩ")), 4700.0, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(CustomPartCreatorSheet.parseEngineeringValueWithUnits("3.3 V")), 3.3, accuracy: 1e-6)

        // 5. Upgraded SPICE .model -> ELab live solver presets for NMOS & Diode
        let nmosCard = ".model IRLZ44N NMOS(VTO=1.6 KP=18.5 LAMBDA=0.015)"
        let parsedNMOS = try XCTUnwrap(SpiceModelParser.parse(nmosCard))
        let nmosSpec = parsedNMOS.toRealPartSpec(manufacturer: "Infineon", packageCode: .to220)
        XCTAssertEqual(nmosSpec.compatibleKinds, ["nmos"])
        let mPreset = try XCTUnwrap(nmosSpec.simulation.mosfet)
        XCTAssertEqual(mPreset.thresholdV, 1.6, accuracy: 0.01)
        XCTAssertEqual(mPreset.betaAPerV2, 18.5, accuracy: 0.01)
        XCTAssertEqual(mPreset.lambdaPerV, 0.015, accuracy: 0.001)

        let diodeCard = ".model SS14 D(IS=2.5u N=1.08 RS=0.14 BV=40)"
        let parsedDiode = try XCTUnwrap(SpiceModelParser.parse(diodeCard))
        let diodeSpec = parsedDiode.toRealPartSpec(manufacturer: "Vishay", packageCode: .sod123)
        let dPreset = try XCTUnwrap(diodeSpec.simulation.diode)
        XCTAssertEqual(dPreset.saturationCurrentA, 2.5e-6, accuracy: 1e-9)
        XCTAssertEqual(dPreset.emissionCoeff, 1.08, accuracy: 0.01)
        XCTAssertEqual(dPreset.seriesResistanceOhm, 0.14, accuracy: 0.01)

        // 6. Second-pass edge cases: milliohm vs megaohm, word-boundary manufacturers, LDO & Zener, compatibleKinds, multi-model SPICE & JSON backup
        let shuntDraft = DatasheetSpecExtractor.extract(from: "WSL2512R0500FEA Vishay 2512 50mOhm 1W ±1% Current Sense Resistor")
        XCTAssertEqual(shuntDraft.category, .resistor)
        XCTAssertEqual(shuntDraft.packageCode, .r2512)
        XCTAssertEqual(try XCTUnwrap(CustomPartCreatorSheet.parseEngineeringValueWithUnits(shuntDraft.fixedValueText)), 0.05, accuracy: 1e-4, "50mOhm must parse as 0.05 Ω, not 50 MΩ")

        let megDraft = DatasheetSpecExtractor.extract(from: "RC0603FR-0710ML Yageo 0603 10MOhm ±1% Resistor")
        XCTAssertEqual(try XCTUnwrap(CustomPartCreatorSheet.parseEngineeringValueWithUnits(megDraft.fixedValueText)), 10_000_000, accuracy: 1000)

        let noFalseMfg = DatasheetSpecExtractor.extract(from: "Anti-surge params 100R 0805 resistor")
        XCTAssertEqual(noFalseMfg.manufacturer, "Custom", "Substrings like 'Anti-' or 'params' must not falsely match TI or AMS")

        let ldoDraft = DatasheetSpecExtractor.extract(from: "Mfr. Part #: AMS1117-3.3\nManufacturer: AMS\nLCSC: C6186\nPackage: SOT-223\n3.3V 1A LDO Voltage Regulator, Vin Max 15V, Dropout 1.1V")
        XCTAssertEqual(ldoDraft.category, .regulator)
        XCTAssertEqual(ldoDraft.elabKind, "ldo-regulator")
        XCTAssertEqual(DatasheetSpecExtractor.compatibleKinds(forElabKind: ldoDraft.elabKind, category: ldoDraft.category), ["ldo-regulator", "linear-regulator"])
        XCTAssertEqual(ldoDraft.fixedValueText, "3.3 V")
        XCTAssertEqual(try XCTUnwrap(ldoDraft.regDropoutV), 1.1, accuracy: 0.01)
        XCTAssertEqual(ldoDraft.packageCode, .sot223)

        let zenerDraft = DatasheetSpecExtractor.extract(from: "BZX84C5V1 5.1V Zener Diode SOT-23 300mW")
        XCTAssertEqual(zenerDraft.elabKind, "zener")
        XCTAssertEqual(zenerDraft.fixedValueText, "5.1 V")
        XCTAssertEqual(DatasheetSpecExtractor.compatibleKinds(forElabKind: "timer555", category: .logicTimer), ["timer555"])

        // Multi-model SPICE .lib + Schottky detection + TO-220 MOSFET tab pinout
        let multiSpice = """
        * Vendor dual library
        .model BC847C NPN(BF=480 VAF=80)
        .model SS14 D(IS=2.5u N=1.08 RS=0.14 BV=40)
        """
        let allParsed = SpiceModelParser.parseAll(multiSpice)
        XCTAssertEqual(allParsed.count, 2)
        XCTAssertEqual(allParsed[1].compatibleKinds, ["schottky", "diode"])
        XCTAssertEqual(nmosSpec.pinout.map(\.terminalName), ["gate", "drain", "source"], "TO-220 MOSFET must map pin 2 to Drain (Tab)")

        // 7. PartsBinStore custom part create / edit / JSON export-import / persist-reload / delete round-trip
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-custom-parts-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let bin = PartsBinStore(dataDirectory: tmpDir)
        bin.addCustomPart(nmosSpec, addToBinQty: 15, location: "Power MOSFET Tray")
        XCTAssertEqual(bin.customParts.count, 1)
        XCTAssertEqual(bin.quantityInBin(partID: nmosSpec.id), 15)

        // Edit in place (same ID, updated manufacturer & qty)
        let editedSpec = parsedNMOS.toRealPartSpec(manufacturer: "International Rectifier", packageCode: .dpak, lcscCode: "C99999")
        bin.addCustomPart(editedSpec, addToBinQty: 30, location: "DPAK Reel")
        XCTAssertEqual(bin.customParts.count, 1, "Editing an existing custom part ID must replace rather than duplicate")

        // Export & Import JSON backup into a second clean store
        let exportedJSON = try bin.exportCustomPartsJSON()
        let tmpDir2 = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-custom-import-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir2, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir2) }
        let bin2 = PartsBinStore(dataDirectory: tmpDir2)
        let importedCount = try bin2.importCustomPartsJSON(exportedJSON)
        XCTAssertEqual(importedCount, 1)
        XCTAssertEqual(bin2.part(id: editedSpec.id)?.lcscCode, "C99999")

        // Verify JSON persistence across fresh PartsBinStore instance
        let reloaded = PartsBinStore(dataDirectory: tmpDir)
        let loaded = try XCTUnwrap(reloaded.part(id: editedSpec.id))
        XCTAssertEqual(loaded.manufacturer, "International Rectifier")
        XCTAssertEqual(loaded.lcscCode, "C99999")
        XCTAssertEqual(reloaded.quantityInBin(partID: editedSpec.id), 30)

        // Delete custom part
        reloaded.deleteCustomPart(id: editedSpec.id)
        XCTAssertNil(reloaded.part(id: editedSpec.id))
        XCTAssertEqual(reloaded.quantityInBin(partID: editedSpec.id), 0)
    }

    @MainActor
    func testCodeReviewSweepRegressions() throws {
        // 1. Every bundled LCSC part number must be unique (no copy-paste duplicates)
        var seenLCSC: [String: String] = [:]
        for part in CuratedRealPartLibrary.allBundledParts {
            if let lcsc = part.lcscCode?.uppercased(), !lcsc.isEmpty {
                XCTAssertNil(seenLCSC[lcsc], "Duplicate LCSC code \(lcsc) on \(part.id) and \(seenLCSC[lcsc] ?? "")")
                seenLCSC[lcsc] = part.id
            }
        }

        // 2. SOIC-8 real-part footprint must preserve all 8 physical pads in exact DIP/SOIC pin slots
        let lm358 = try XCTUnwrap(CuratedRealPartLibrary.allBundledParts.first(where: { $0.packageCode == .soic8 && $0.compatibleKinds.contains("opamp") }))
        let opAmpComp = ComponentModel(
            id: "U1", kind: "powered-op-amp", name: "Op-Amp",
            terminals: ["noninverting", "inverting", "out", "vplus", "vminus"],
            position: ELabPoint(x: 0, y: 0), value: nil, unit: nil, model: nil, rotation: 0,
            label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil,
            illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil,
            block: nil, thermal: nil, device: nil, power: nil
        )
        let pl = PCBPlacement(componentID: "U1", xMM: 30, yMM: 30, rotationDeg: 0, footprintStyle: .smd, side: .front, realPartID: lm358.id)
        let fp = PhysicalFootprintLibrary.footprint(for: opAmpComp, placement: pl)
        XCTAssertEqual(fp.pads.count, 8, "SOIC-8 real part footprint must always have 8 physical pads")
        XCTAssertEqual(fp.pads[0].terminalName, "out", "Pin 1 of LM358 SOIC-8 must be out")
        XCTAssertEqual(fp.pads[1].terminalName, "inverting", "Pin 2 of LM358 SOIC-8 must be inverting")
        XCTAssertEqual(fp.pads[2].terminalName, "noninverting", "Pin 3 of LM358 SOIC-8 must be noninverting")
        XCTAssertEqual(fp.pads[3].terminalName, "vminus", "Pin 4 of LM358 SOIC-8 must be vminus")
        XCTAssertEqual(fp.pads[7].terminalName, "vplus", "Pin 8 of LM358 SOIC-8 must be vplus")

        // 3. SVGPathParser must terminate on malformed tokens and support smooth quadratic T/t
        let malformed = SVGPathParser.parse("M 0 0 L 10 abc Z")
        XCTAssertFalse(malformed.isEmpty)
        let smoothQ = SVGPathParser.parse("M 0 0 Q 10 20 20 0 T 40 0")
        XCTAssertGreaterThan(smoothQ.boundingRect.width, 35.0, "Smooth quadratic T command must draw second curve to x=40")

        // 4. JSONValue.intValue must never crash on NaN / Inf / out-of-range doubles
        XCTAssertNil(JSONValue.number(.nan).intValue)
        XCTAssertNil(JSONValue.number(.infinity).intValue)
        XCTAssertNil(JSONValue.number(1e30).intValue)
        XCTAssertEqual(JSONValue.number(42.0).intValue, 42)

        // 5. SPICE parser must handle comma-separated params and trailing units (pF, ns, V)
        let spice = try XCTUnwrap(SpiceModelParser.parse(".model Q1 NPN(IS=14.34f,BF=255.9,CJE=11.5pF,BV=40V)"))
        XCTAssertEqual(spice.params["IS"] ?? 0, 14.34e-15, accuracy: 1e-18)
        XCTAssertEqual(spice.params["BF"] ?? 0, 255.9, accuracy: 1e-3)
        XCTAssertEqual(spice.params["CJE"] ?? 0, 11.5e-12, accuracy: 1e-15)
        XCTAssertEqual(spice.params["BV"] ?? 0, 40.0, accuracy: 1e-3)

        // 6. SMD marking decoders handle rounding carry and non-finite inputs cleanly
        XCTAssertEqual(SMDTopMarkingDecoder.resistorEIA3Digit(ohms: 99.6), "101")
        XCTAssertEqual(SMDTopMarkingDecoder.resistorEIA3Digit(ohms: 0.996), "1R0")
        XCTAssertEqual(SMDTopMarkingDecoder.inductorCode(henries: .nan), "—")
        XCTAssertEqual(SMDTopMarkingDecoder.inductorCode(henries: 47e-9), "47N")

        // 7. LED resistor calculator must report 0 Ω (not bogus 10 Ω) when supply <= Vf
        let badLED = ElectronicsCalculatorEngine.ledResistor(supplyV: 2.0, forwardV: 3.1, currentMA: 15.0)
        XCTAssertEqual(badLED.e24Ohms, 0)
        XCTAssertEqual(badLED.exactOhms, 0)

        // 8. Gerber GND pour emits %LPC*% clear-polarity anti-pads, and DXF emits LAYER count + clips Detail A
        var layout = PCBLayout()
        layout.widthMM = 60
        layout.heightMM = 45
        layout.groundPourEnabled = true
        layout.placements = [pl]
        layout.traces = [PCBTrace(id: "t1", netID: "SIG", layer: .frontCopper, widthMM: 0.35, points: [PCBPointMM(x: 10, y: 10), PCBPointMM(x: 50, y: 35)])]
        layout.vias = [PCBVia(id: "v1", netID: "SIG", xMM: 25, yMM: 25, drillMM: 0.4, outerMM: 0.9)]
        let gerberBundle = ManufacturingExporter.generateGerbers(title: "SweepTest", layout: layout, snapshot: nil)
        let backGerberData = try XCTUnwrap(gerberBundle.files.first(where: { $0.name.hasSuffix("B_Cu.gbr") })?.data)
        let backGerber = String(decoding: backGerberData, as: UTF8.self)
        XCTAssertTrue(backGerber.contains("%LPC*%"), "2-layer solid GND pour on B_Cu must carve %LPC*% clear-polarity anti-pads around non-GND copper")

        var opts = PCBDrawingOptions()
        opts.showDetailView = true
        let drawing = PCBShopDrawingEngine.render(
            options: opts,
            sheets: [.fabrication],
            documentTitle: "SweepTest",
            layout: layout,
            snapshot: nil,
            scene: nil,
            physics: PCBPhysicsReport.empty,
            assignedRealParts: [:]
        )
        let fabPage = try XCTUnwrap(drawing.vectorPages.first)
        let dxfString = String(decoding: PCBShopDrawingEngine.encodeDXF(page: fabPage), as: UTF8.self)
        XCTAssertTrue(dxfString.contains("TABLE\n2\nLAYER\n70\n\(PCBDrawingVectorPage.Layer.allCases.count)"), "DXF LAYER table must include group 70 count")
    }

    @MainActor
    func testCodeReviewSweepPass2Regressions() throws {
        // 1. CapabilitySpec must decode ELab's "input_schema" field
        let capJSON = #"{"id":"component.set","name":"component.set","description":"Set value","input_schema":{"type":"object","properties":{"id":{"type":"string"}}}}"#.data(using: .utf8)!
        let cap = try JSONDecoder().decode(CapabilitySpec.self, from: capJSON)
        XCTAssertNotNil(cap.inputSchema, "CapabilitySpec must decode input_schema")

        // 2. EngineeringFormat must always emit ASCII '.' decimal point (POSIX locale)
        let formatted = EngineeringFormat.value(4700.0, unit: "Ω", digits: 3)
        XCTAssertTrue(formatted.contains("4.7"), "EngineeringFormat must use POSIX decimal dot, got: \(formatted)")
        XCTAssertFalse(formatted.contains(","), "EngineeringFormat must never emit locale decimal comma")

        // 3. DIP-8 real part generates 8-pad THT DIP-8 with accurate pinout, and TSSOP-8 uses 0.65 mm JEDEC pitch
        let dipLM358 = try XCTUnwrap(CuratedRealPartLibrary.allBundledParts.first(where: { $0.id == "tht-ic-lm358n" }))
        let opAmpComp = ComponentModel(
            id: "U1", kind: "opamp", name: "Op-Amp",
            terminals: ["noninverting", "inverting", "out", "vplus", "vminus"],
            position: ELabPoint(x: 0, y: 0), value: nil, unit: nil, model: nil, rotation: 0,
            label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil,
            illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil,
            block: nil, thermal: nil, device: nil, power: nil
        )
        let dipFP = PhysicalFootprintLibrary.footprint(for: opAmpComp, realPart: dipLM358)
        XCTAssertEqual(dipFP.style, .tht)
        XCTAssertEqual(dipFP.pads.count, 8)
        XCTAssertEqual(dipFP.pads[0].terminalName, "out")
        XCTAssertEqual(dipFP.pads[7].terminalName, "vplus")

        let tssopPart = RealPartSpec(
            id: "test-tssop8", mpn: "OPA2376DGK", manufacturer: "TI", category: .opampAnalog,
            compatibleKinds: ["opamp"], summary: "TSSOP-8 op-amp", packageCode: .tssop8,
            fixedValue: nil, fixedUnit: nil, pinout: dipLM358.pinout, ratings: RealPartRatings(),
            simulation: .none, lcscCode: nil, typicalUnitPriceUSD: 1.0, tags: [], source: .custom, catalogRevision: 1
        )
        let tssopFP = PhysicalFootprintLibrary.footprint(for: opAmpComp, realPart: tssopPart)
        XCTAssertEqual(tssopFP.pads.count, 8)
        XCTAssertEqual(abs(tssopFP.pads[1].xMM - tssopFP.pads[0].xMM), 0.65, accuracy: 0.01, "TSSOP-8 pitch must be 0.65 mm")

        // 4. SPICE parser: inline ';'/'$' comments across '+' continuations, NJF->RealJFETPreset, Zener detection, atto 'a'
        let spiceText = """
        .model J201 NJF(VTO=-0.8 BETA=1.5m $ JFET threshold & transconductance
        ; comment-only line inside continuation
        + LAMBDA=0.005 IS=100a)
        .model BZX84C5V1 D(IS=1.5n N=1.5 BV=5.1 IBV=5m RS=10)
        """
        let parsedAll = SpiceModelParser.parseAll(spiceText)
        XCTAssertEqual(parsedAll.count, 2)
        let jfetSpec = parsedAll[0].toRealPartSpec()
        XCTAssertEqual(parsedAll[0].elabKind, "njfet")
        XCTAssertNotNil(jfetSpec.simulation.jfet, "NJF SPICE model must populate RealJFETPreset")
        XCTAssertNil(jfetSpec.simulation.mosfet)
        XCTAssertEqual(parsedAll[0].params["IS"] ?? 0, 100e-18, accuracy: 1e-19)
        XCTAssertEqual(parsedAll[1].elabKind, "zener")
        let zenerSpec = parsedAll[1].toRealPartSpec()
        XCTAssertEqual(zenerSpec.fixedValue ?? 0, 5.1, accuracy: 0.01)

        // 5. OrderCSVImporter: UTF-8 BOM stripping & unquoted inch marks (0.1")
        let csvWithBOM = "\u{FEFF}MPN,Description,Qty\nHDR-1X4,Pin Header 0.1\" pitch,25\n"
        let rows = OrderCSVImporter.parseCSVRows(csvWithBOM)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0][0], "MPN")
        XCTAssertEqual(rows[1][1], "Pin Header 0.1\" pitch")
        XCTAssertEqual(rows[1][2], "25")

        // 6. SMD 4-digit EIA resistor & sub-1µH inductor marking codes
        XCTAssertEqual(SMDTopMarkingDecoder.resistorEIA4Digit(ohms: 4.75), "4R75")
        XCTAssertEqual(SMDTopMarkingDecoder.resistorEIA4Digit(ohms: 0.22), "R220")
        XCTAssertEqual(SMDTopMarkingDecoder.inductorCode(henries: 470e-9), "R47")

        // 7. ScopeTriggerEngine locks on picoamp-scale signals without 1e-9 hysteresis floor lockout
        let picoPoints = (0..<100).map { i -> ScopePoint in
            let t = Double(i) * 1e-4
            return ScopePoint(timeS: t, value: 500e-12 * sin(2 * .pi * 1000 * t))
        }
        let crossings = ScopeTriggerEngine.findCrossings(points: picoPoints, level: 0.0, slope: .rising)
        XCTAssertFalse(crossings.isEmpty, "Trigger must lock onto 500 pA waveform without 1e-9 hysteresis lockout")

        // 8. BreadboardAutoBuilder.movePlacement preserves pin span at board edges & keeps DIP straddling trench
        let dipPlacement = BreadboardPlacement(
            componentID: "U1",
            pinHoles: [
                "p1": BreadboardHole(zone: .lowerStrip, col: 10, row: 0),
                "p2": BreadboardHole(zone: .lowerStrip, col: 13, row: 0),
                "p3": BreadboardHole(zone: .upperStrip, col: 10, row: 4),
                "p4": BreadboardHole(zone: .upperStrip, col: 13, row: 4)
            ],
            anchorCol: 10,
            isLowerHalf: false,
            rotatedVertical: false
        )
        let movedEdge = BreadboardAutoBuilder.movePlacement(dipPlacement, toCol: 29, isLowerHalf: true, maxCol: 30)
        let movedCols = Set(movedEdge.pinHoles.values.map(\.col))
        XCTAssertEqual((movedCols.max() ?? 0) - (movedCols.min() ?? 0), 3, "Pin span must remain 3 columns when dragged past maxCol")
        XCTAssertTrue(movedEdge.pinHoles.values.contains(where: { $0.zone == .upperStrip }))
        XCTAssertTrue(movedEdge.pinHoles.values.contains(where: { $0.zone == .lowerStrip }), "Trench-straddling DIP must remain across both halves")

        // 9. ManufacturingExporter: Back CPL rotation sign, inner-layer THT pads on 4L, no dark zBlock on In2.Cu
        var pcb = PCBLayout()
        pcb.stackup = .fourLayer
        pcb.widthMM = 60
        pcb.heightMM = 45
        pcb.groundPourEnabled = true
        pcb.placements = [
            PCBPlacement(componentID: "R1", xMM: 20, yMM: 20, rotationDeg: 90, footprintStyle: .tht, side: .front),
            PCBPlacement(componentID: "R2", xMM: 40, yMM: 20, rotationDeg: 90, footprintStyle: .smd, side: .back)
        ]
        pcb.powerZones = [PCBPowerZone(id: "Z1", netID: "VCC", label: "+5V", layer: .innerPower, xMM: 5, yMM: 5, widthMM: 40, heightMM: 30)]
        let snapJSON = """
        {
          "document": {"dirty": false, "generation": 1},
          "revision": 1, "command_revision": 1, "electrical_revision": 1, "run_id": 1,
          "components": [
            {"id": "R1", "kind": "resistor", "name": "R1", "terminals": ["1", "2"], "position": {"x": 0, "y": 0}, "rotation": 0, "value": 1000, "unit": "Ω"},
            {"id": "R2", "kind": "resistor", "name": "R2", "terminals": ["1", "2"], "position": {"x": 100, "y": 0}, "rotation": 0, "value": 1000, "unit": "Ω"}
          ],
          "wires": [],
          "status": "ok",
          "analysis": "dc",
          "paused": false,
          "can_undo": false,
          "can_redo": false
        }
        """.data(using: .utf8)!
        let snap = try JSONDecoder().decode(WorkbenchSnapshot.self, from: snapJSON)
        let bundle = ManufacturingExporter.generateGerbers(title: "Pass2Board", layout: pcb, snapshot: snap)
        let cplData = try XCTUnwrap(bundle.files.first(where: { $0.name == "PickAndPlace.csv" })?.data)
        let cplText = String(decoding: cplData, as: UTF8.self)
        XCTAssertTrue(cplText.contains("\"R1\"") && cplText.contains(",270,top"), "Front +90° CW must export as 270° CCW top")
        XCTAssertTrue(cplText.contains("\"R2\"") && cplText.contains(",90,bottom"), "Back +90° CW must mirror to 90° CCW bottom")
        let jlcCPL = SmartBOMGenerator.jlcpcbCPLCSV(pcb: pcb, snapshot: snap)
        XCTAssertTrue(jlcCPL.contains("R1,") && jlcCPL.contains(",Top,270"), "JLCPCB Top +90° CW must export as 270°")
        XCTAssertTrue(jlcCPL.contains("R2,") && jlcCPL.contains(",Bottom,90"), "JLCPCB Bottom +90° CW must mirror to 90°")
        let in2Data = try XCTUnwrap(bundle.files.first(where: { $0.name.hasSuffix("In2_Cu.gbr") })?.data)
        let in2Text = String(decoding: in2Data, as: UTF8.self)
        XCTAssertTrue(in2Text.contains("D03*"), "4L In2_Cu must flash THT inner-layer pads")
        XCTAssertFalse(in2Text.contains("D01*"), "4L In2_Cu must not draw dark-polarity copper outlines for powerZones")

        // 10. CustomPartCreatorSheet.parseEngineeringValueWithUnits RKM & validation
        XCTAssertEqual(CustomPartCreatorSheet.parseEngineeringValueWithUnits("0.47R") ?? 0, 0.47, accuracy: 1e-6)
        XCTAssertEqual(CustomPartCreatorSheet.parseEngineeringValueWithUnits("4u7") ?? 0, 4.7e-6, accuracy: 1e-12)
        XCTAssertEqual(CustomPartCreatorSheet.parseEngineeringValueWithUnits("4n7") ?? 0, 4.7e-9, accuracy: 1e-15)
        XCTAssertEqual(CustomPartCreatorSheet.parseEngineeringValueWithUnits("2p2") ?? 0, 2.2e-12, accuracy: 1e-18)
        XCTAssertNil(CustomPartCreatorSheet.parseEngineeringValueWithUnits("0"))
        XCTAssertNil(CustomPartCreatorSheet.parseEngineeringValueWithUnits("-100"))
    }

    @MainActor
    func testDesignFromGoalWizardsSynthesizeAndSimulateAll25Goals() async throws {
        // 1. Offline synthesis math, bin preference, missingBinParts & safety diagnostics
        XCTAssertEqual(CircuitWizardGoal.allCases.count, 25, "Must provide all 25 real-world circuit wizards")

        var badLEDParams = CircuitWizardParameters()
        badLEDParams.ledSupplyV = 2.0
        badLEDParams.ledForwardV = 3.1
        badLEDParams.ledColorName = "Blue/W"
        let badLEDBP = CircuitDesignWizardEngine.synthesize(goal: .ledDriver, params: badLEDParams)
        XCTAssertTrue(badLEDBP.hasBlockingError, "LED supply below Vf must surface a blocking error")

        var binParams = CircuitWizardParameters()
        binParams.ledSupplyV = 5.0
        binParams.ledForwardV = 2.0
        binParams.ledCurrentMA = 14.0 // exact ~214 Ω -> 220 Ω in bin!
        let r220 = try XCTUnwrap(CuratedRealPartLibrary.allBundledParts.first(where: { $0.id == "smd-r-0805-220r" }))
        let ledBP = CircuitDesignWizardEngine.synthesize(
            goal: .ledDriver,
            params: binParams,
            allParts: CuratedRealPartLibrary.allBundledParts,
            binQuantities: [r220.id: 50]
        )
        let r1Part = try XCTUnwrap(ledBP.parts.first(where: { $0.id == "R1" }))
        XCTAssertEqual(r1Part.numericValue ?? 0, 220.0, accuracy: 0.1)
        XCTAssertEqual(r1Part.matchedRealPart?.id, r220.id, "LED wizard must match stocked 220 Ω resistor from My Parts Bin")
        XCTAssertEqual(r1Part.matchedInBinQty, 50)
        XCTAssertFalse(ledBP.missingBinParts.contains(where: { $0.id == r220.id }), "Stocked part must not appear in missingBinParts")

        var clipOpParams = CircuitWizardParameters()
        clipOpParams.opTargetGain = 20.0
        clipOpParams.opInputAmplitudeV = 1.0
        clipOpParams.opSupplyRailV = 5.0
        let clipBP = CircuitDesignWizardEngine.synthesize(goal: .opampGain, params: clipOpParams)
        XCTAssertTrue(clipBP.diagnostics.contains(where: { $0.severity == .warning }), "Op-amp exceeding rail headroom must emit clipping warning")

        // 2. Weighted, Typo-Tolerant Natural-Language Goal Matcher + Honest No-Match Verification
        let pNPNAmpTypo = try XCTUnwrap(CircuitDesignWizardEngine.parseNaturalLanguageGoal("Simple NPN amplier"))
        XCTAssertEqual(pNPNAmpTypo.goal, .npnAmplifier, "\"Simple NPN amplier\" (with typo) must match NPN Common-Emitter Amp, NOT NPN Switch")

        let pNPNAmpFull = try XCTUnwrap(CircuitDesignWizardEngine.parseNaturalLanguageGoal("NPN transistor amplifier 10x from 12V"))
        XCTAssertEqual(pNPNAmpFull.goal, .npnAmplifier)
        XCTAssertEqual(pNPNAmpFull.params.npnAmpTargetGain, 10.0, accuracy: 0.1)
        XCTAssertEqual(pNPNAmpFull.params.npnAmpSupplyV, 12.0, accuracy: 0.1)

        // Ambiguous prompt should surface BOTH Op-Amp Preamp and NPN Common-Emitter Amp
        if case .matched(let primaryAmp, let altAmps) = CircuitDesignWizardEngine.matchNaturalLanguageGoal("simple amplifier") {
            let allGoals = [primaryAmp.goal] + altAmps.map(\.goal)
            XCTAssertTrue(allGoals.contains(.opampGain) && allGoals.contains(.npnAmplifier), "\"simple amplifier\" must surface both Op-Amp and NPN Amp choices")
        } else {
            XCTFail("\"simple amplifier\" must match")
        }

        let pNPNSwitch = try XCTUnwrap(CircuitDesignWizardEngine.parseNaturalLanguageGoal("NPN switch 50mA"))
        XCTAssertEqual(pNPNSwitch.goal, .bjtSwitch)
        XCTAssertEqual(pNPNSwitch.params.bjtLoadMA, 50.0, accuracy: 1.0)

        let pBlink = try XCTUnwrap(CircuitDesignWizardEngine.parseNaturalLanguageGoal("blink red LED at 2 Hz from 9V"))
        XCTAssertEqual(pBlink.goal, .timer555Blinker)
        XCTAssertEqual(pBlink.params.timerSupplyV, 9.0, accuracy: 0.1)
        XCTAssertEqual(pBlink.params.timerFrequencyHz, 2.0, accuracy: 0.01)

        let pBlinkTypo = try XCTUnwrap(CircuitDesignWizardEngine.parseNaturalLanguageGoal("555 bliker 4 Hz"))
        XCTAssertEqual(pBlinkTypo.goal, .timer555Blinker)

        let pReg = try XCTUnwrap(CircuitDesignWizardEngine.parseNaturalLanguageGoal("step 12V down to 3.3V at 200mA"))
        XCTAssertEqual(pReg.goal, .linearRegulator)
        XCTAssertEqual(pReg.params.regInputV, 12.0, accuracy: 0.1)
        XCTAssertEqual(pReg.params.regOutputV, 3.3, accuracy: 0.1)
        XCTAssertEqual(pReg.params.regLoadMA, 200.0, accuracy: 1.0)

        let pHPF = try XCTUnwrap(CircuitDesignWizardEngine.parseNaturalLanguageGoal("1 kHz high-pass fliter"))
        XCTAssertEqual(pHPF.goal, .rcFilter)
        XCTAssertTrue(pHPF.params.rcIsHighPass)
        XCTAssertEqual(pHPF.params.rcCutoffHz, 1000.0, accuracy: 1.0)

        let pOp = try XCTUnwrap(CircuitDesignWizardEngine.parseNaturalLanguageGoal("amplify 10x inverting"))
        XCTAssertEqual(pOp.goal, .opampGain)
        XCTAssertTrue(pOp.params.opInverting)
        XCTAssertEqual(pOp.params.opTargetGain, 10.0, accuracy: 0.1)

        let pDark = try XCTUnwrap(CircuitDesignWizardEngine.parseNaturalLanguageGoal("automatic dusk night light"))
        XCTAssertEqual(pDark.goal, .darkSensorLight)

        let pTemp = try XCTUnwrap(CircuitDesignWizardEngine.parseNaturalLanguageGoal("overheat alarm at 55°C"))
        XCTAssertEqual(pTemp.goal, .comparatorAlert)
        XCTAssertEqual(pTemp.params.alertTripTempC, 55.0, accuracy: 0.5)

        let pZener = try XCTUnwrap(CircuitDesignWizardEngine.parseNaturalLanguageGoal("5.1V zener clamp from 9V"))
        XCTAssertEqual(pZener.goal, .zenerClamp)
        XCTAssertEqual(pZener.params.zenerInputV, 9.0, accuracy: 0.1)
        XCTAssertEqual(pZener.params.zenerVoltageV, 5.1, accuracy: 0.1)

        let pFade = try XCTUnwrap(CircuitDesignWizardEngine.parseNaturalLanguageGoal("soft fade breathing LED"))
        XCTAssertEqual(pFade.goal, .rcSoftFade)

        // New 12 wizard NLP matches!
        XCTAssertEqual(CircuitDesignWizardEngine.parseNaturalLanguageGoal("buck converter 12V to 5V 200mA")?.goal, .buckConverter)
        XCTAssertEqual(CircuitDesignWizardEngine.parseNaturalLanguageGoal("full-wave bridge rectifier 9V")?.goal, .bridgeRectifier)
        XCTAssertEqual(CircuitDesignWizardEngine.parseNaturalLanguageGoal("constant current 30mA LED driver")?.goal, .currentSource)
        XCTAssertEqual(CircuitDesignWizardEngine.parseNaturalLanguageGoal("reverse polarity protection for 9V")?.goal, .reversePolarity)
        XCTAssertEqual(CircuitDesignWizardEngine.parseNaturalLanguageGoal("bidirectional h-bridge motor 12V")?.goal, .hBridgeMotor)
        XCTAssertEqual(CircuitDesignWizardEngine.parseNaturalLanguageGoal("power-on 500ms RC delay")?.goal, .rcDelayTimer)
        XCTAssertEqual(CircuitDesignWizardEngine.parseNaturalLanguageGoal("5V relay driver switching 12V")?.goal, .relayDriver)
        XCTAssertEqual(CircuitDesignWizardEngine.parseNaturalLanguageGoal("photodiode light transimpedance amp")?.goal, .photodiodeTIA)
        XCTAssertEqual(CircuitDesignWizardEngine.parseNaturalLanguageGoal("1 kHz RLC band-pass filter")?.goal, .rlcBandpass)
        XCTAssertEqual(CircuitDesignWizardEngine.parseNaturalLanguageGoal("NPN emitter follower buffer")?.goal, .emitterFollower)
        XCTAssertEqual(CircuitDesignWizardEngine.parseNaturalLanguageGoal("unity-gain opamp voltage follower")?.goal, .opampBuffer)
        XCTAssertEqual(CircuitDesignWizardEngine.parseNaturalLanguageGoal("2-channel audio summing mixer")?.goal, .opampSumming)

        // Unsupported / out-of-scope prompts must explicitly return .noMatch (never force a misleading wizard!)
        if case .noMatch(_, let closest, let exampleHint) = CircuitDesignWizardEngine.matchNaturalLanguageGoal("boost converter 5V to 12V") {
            XCTAssertNotNil(exampleHint, "Boost/Flyback converter noMatch should point to Example Explorer")
            XCTAssertTrue(closest.contains(.buckConverter))
        } else {
            XCTFail("Step-up boost converter must report .noMatch instead of forcing a step-down buck")
        }

        if case .noMatch(_, let closest, let exampleHint) = CircuitDesignWizardEngine.matchNaturalLanguageGoal("Class AB audio amplifier") {
            XCTAssertNotNil(exampleHint)
            XCTAssertTrue(closest.contains(.npnAmplifier))
        } else {
            XCTFail("Class-AB amplifier must report .noMatch with closest wizards + example hint")
        }

        if case .noMatch = CircuitDesignWizardEngine.matchNaturalLanguageGoal("FM radio transmitter") {
            // Expected
        } else {
            XCTFail("FM radio transmitter must return .noMatch")
        }

        if case .noMatch = CircuitDesignWizardEngine.matchNaturalLanguageGoal("make me a grilled cheese sandwich") {
            // Expected
        } else {
            XCTFail("Unrelated prompt must return .noMatch")
        }

        // 3. Live ELab Engine end-to-end build & simulation check across ALL 25 goals!
        let enginePath = "/Users/dshills/Development/projects/MacELab/build/elab-engine"
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            throw XCTSkip("elab-engine binary not built yet")
        }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-wizard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        let store = WorkbenchStore()
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected)

        let defaultParams = CircuitWizardParameters()
        for goal in CircuitWizardGoal.allCases {
            let bp = CircuitDesignWizardEngine.synthesize(goal: goal, params: defaultParams)
            XCTAssertFalse(bp.hasBlockingError, "Default params for \(goal.rawValue) must have no blocking errors")
            XCTAssertFalse(bp.predictedPlot.traces.isEmpty, "\(goal.rawValue) must produce live predicted response curves")
            XCTAssertTrue(bp.predictedPlot.traces.allSatisfy { $0.points.count >= 2 }, "\(goal.rawValue) plot traces must have >= 2 points")

            let dest: WizardLaunchDestination = (goal == .ledDriver) ? .breadboardBuild : (goal == .zenerClamp ? .pcbAutoLayout : .schematicScope)
            let ok = await store.buildCircuitFromBlueprint(bp, params: defaultParams, assignRealParts: true, destination: dest)
            XCTAssertTrue(ok, "buildCircuitFromBlueprint must succeed cleanly for \(goal.rawValue)")

            let snap = try XCTUnwrap(store.snapshot)
            XCTAssertEqual(snap.components.count, bp.parts.count, "\(goal.rawValue) must place all \(bp.parts.count) parts")
            XCTAssertEqual(snap.wires.count, bp.wires.count, "\(goal.rawValue) must connect all \(bp.wires.count) wires")

            let diags = snap.diagnostics ?? []
            XCTAssertNotEqual(snap.status, "error", "\(goal.rawValue) must not fail simulation, diagnostics: \(diags.map(\.message))")
            XCTAssertTrue(diags.isEmpty, "\(goal.rawValue) must compile cleanly with 0 diagnostics, got: \(diags.map(\.message))")
            XCTAssertFalse((snap.scope?.selected ?? []).isEmpty, "\(goal.rawValue) must auto-pin Scope probes")
            XCTAssertFalse(store.assignedRealParts.isEmpty, "\(goal.rawValue) must attach matched real parts")
            XCTAssertEqual(store.lastWizardSession?.goal, goal, "\(goal.rawValue) must record lastWizardSession for Re-Tune")
            XCTAssertTrue(store.showWizardBanner, "\(goal.rawValue) must display the post-build Re-Tune banner")

            if dest == .breadboardBuild {
                XCTAssertEqual(store.canvasMode, .breadboard)
                XCTAssertFalse(store.breadboardLayout.placements.isEmpty, "Breadboard launch must auto-place parts")
            } else if dest == .pcbAutoLayout {
                XCTAssertEqual(store.canvasMode, .pcb)
                XCTAssertFalse(store.pcbLayout.placements.isEmpty, "PCB launch must auto-place parts")
            }

            // Verify potentiometer wiper position applied for sensor wizards
            if goal == .darkSensorLight || goal == .comparatorAlert {
                let pot = try XCTUnwrap(snap.components.first(where: { $0.kind == "potentiometer" }))
                let expectedWiper = try XCTUnwrap(bp.parts.first(where: { $0.kind == "potentiometer" })?.wiperPosition)
                XCTAssertEqual(pot.wiperPosition ?? -1, expectedWiper, accuracy: 0.02, "\(goal.rawValue) must pre-dial potentiometer wiper")
            }
        }
    }

    @MainActor
    func testDeepAuditBugAndOptimizationRegressions() {
        // 1. Differential Scope Math (A - A) must NOT inject full-scale spikes on duplicate-timestamp step edges
        let stepPts: [ScopePoint] = [
            ScopePoint(timeS: 0.0, value: 0.0),
            ScopePoint(timeS: 0.001, value: 0.0),
            ScopePoint(timeS: 0.001, value: 5.0),
            ScopePoint(timeS: 0.002, value: 5.0),
            ScopePoint(timeS: 0.002, value: 0.0),
            ScopePoint(timeS: 0.003, value: 0.0)
        ]
        let probeA = ProbeSpec(id: "v:A", label: "A", unit: "V", positive: "A.1", reference: "GND")
        let probeB = ProbeSpec(id: "v:B", label: "B", unit: "V", positive: "B.1", reference: "GND")
        let traceA = ScopeTrace(probe: probeA, points: stepPts)
        let traceB = ScopeTrace(probe: probeB, points: stepPts)
        let mathCfg = ScopeMathConfig(enabled: true, probeAID: "v:A", probeBID: "v:B")
        let diff = ScopeTriggerEngine.computeDifferentialTrace(traces: [traceA, traceB], config: mathCfg)
        XCTAssertNotNil(diff)
        XCTAssertEqual(diff?.stats.vpp ?? -1, 0.0, accuracy: 1e-9, "Identical step traces must subtract to 0 Vpp with no edge glitch spikes")

        // 2. Logic Analyzer parallel bus decoder must preserve narrow high-frequency clocks inside long windows & stay synced with CSV
        var clkPts: [ScopePoint] = []
        var bit1Pts: [ScopePoint] = []
        let tEnd = 1.0
        for i in 0..<40 {
            let t0 = Double(i) * 0.00025 // 2 kHz clock (250 µs half-period = 0.025% of 1s window)
            let vClk = (i % 2 == 0) ? 5.0 : 0.0
            let vB1 = ((i / 2) % 2 == 0) ? 5.0 : 0.0
            clkPts.append(ScopePoint(timeS: t0, value: vClk))
            bit1Pts.append(ScopePoint(timeS: t0, value: vB1))
        }
        clkPts.append(ScopePoint(timeS: tEnd, value: 0.0))
        bit1Pts.append(ScopePoint(timeS: tEnd, value: 0.0))
        let ch0 = LogicAnalyzerEngine.digitize(trace: ScopeTrace(probe: probeA, points: clkPts), family: .cmos5V)
        let ch1 = LogicAnalyzerEngine.digitize(trace: ScopeTrace(probe: probeB, points: bit1Pts), family: .cmos5V)
        let bus = LogicAnalyzerEngine.decodeParallelBus(channels: [ch0, ch1], lsbFirst: true)
        XCTAssertGreaterThanOrEqual(bus.count, 30, "Parallel bus decoder must not drop 250 µs transitions inside a 1 s capture window")
        let csv = LogicAnalyzerEngine.exportCSV(channels: [ch0, ch1], bus: bus)
        XCTAssertTrue(csv.contains("bus_hex,bus_dec"))

        // 3. NLP Wizard Matcher: "H-bridge" must route to .hBridgeMotor (not .bridgeRectifier),
        //    and "reverse voltage protection" must route to .reversePolarity (not .hBridgeMotor)
        if case .matched(let m, _) = CircuitDesignWizardEngine.matchNaturalLanguageGoal("H-bridge") {
            XCTAssertEqual(m.goal, .hBridgeMotor, "\"H-bridge\" must match H-Bridge Motor Driver, not AC-to-DC Rectifier")
        } else {
            XCTFail("\"H-bridge\" must match .hBridgeMotor")
        }
        if case .matched(let m, _) = CircuitDesignWizardEngine.matchNaturalLanguageGoal("reverse voltage protection") {
            XCTAssertEqual(m.goal, .reversePolarity, "\"reverse voltage protection\" must match Reverse-Polarity Guard")
        } else {
            XCTFail("\"reverse voltage protection\" must match .reversePolarity")
        }

        // 4. Buck Converter step-up diagnostic must fire when user requests Vout >= Vin - 1.0
        var badBuck = CircuitWizardParameters()
        badBuck.buckInputV = 5.0
        badBuck.buckOutputV = 7.5
        let badBuckBP = CircuitDesignWizardEngine.synthesize(goal: .buckConverter, params: badBuck)
        XCTAssertTrue(badBuckBP.hasBlockingError, "Requesting Vout=7.5V from Vin=5V on a Buck converter must emit an error diagnostic")

        // 5. JEDEC default pinouts: SOT-23 JFET = 1:drain/2:source/3:gate, DO-41 diode = 1:anode/2:cathode
        let jfetPins = DatasheetSpecExtractor.defaultPinout(for: "njfet", package: .sot23)
        XCTAssertEqual(jfetPins.map(\.terminalName), ["drain", "source", "gate"])
        let do41Pins = DatasheetSpecExtractor.defaultPinout(for: "diode", package: .do41)
        XCTAssertEqual(do41Pins.map(\.terminalName), ["anode", "cathode"])

        // 6. OrderCSVImporter must not let "LCSC Part Number" steal MPN when Mfr.Part column exists
        let tmpBin = FileManager.default.temporaryDirectory.appendingPathComponent("macelab-csv-audit-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpBin) }
        let testBin = PartsBinStore(dataDirectory: tmpBin)
        let lcscCSV = "LCSC Part Number,Mfr.Part,Quantity,Package\nC25804,RC0805FR-0710KL,100,0805\n"
        let summary = OrderCSVImporter.importOrderCSV(lcscCSV, into: testBin)
        XCTAssertEqual(summary.totalUnitsAdded, 100)
        XCTAssertTrue(summary.matchedExistingCount + summary.createdCustomCount == 1)
        if let addedCustom = testBin.customParts.first {
            XCTAssertEqual(addedCustom.mpn, "RC0805FR-0710KL")
            XCTAssertEqual(addedCustom.lcscCode, "C25804")
        }

        // 7. SVGPathParser must reject non-finite overflow numbers cleanly
        let overflowPath = SVGPathParser.parse("M 1e400 0 L 10 10")
        XCTAssertTrue(overflowPath.boundingRect.width.isFinite && overflowPath.boundingRect.height.isFinite)

        // 8. Pass 2: NLP matcher allows "op-amp voltage adder" -> .opampSumming (not blocked by digital adder topic)
        if case .matched(let m, _) = CircuitDesignWizardEngine.matchNaturalLanguageGoal("op-amp voltage adder") {
            XCTAssertEqual(m.goal, .opampSumming, "\"op-amp voltage adder\" must route to Op-Amp Audio Mixer / Summing")
        } else {
            XCTFail("\"op-amp voltage adder\" must match .opampSumming")
        }

        // 9. Pass 2: ReversePolarity accounts for RFUSE (10 Ohm) series drop in output voltage
        var revP = CircuitWizardParameters()
        revP.protSupplyV = 5.0
        revP.protLoadMA = 200.0
        revP.protUseSchottky = true
        let revBP = CircuitDesignWizardEngine.synthesize(goal: .reversePolarity, params: revP)
        if let rlPart = revBP.parts.first(where: { $0.id == "RL" }), let rl = rlPart.numericValue {
            let expectedVOut = (5.0 - 0.32) * rl / (rl + 10.0)
            XCTAssertTrue(revBP.predictedPlot.traces.contains { tr in
                tr.points.contains { $0.y <= expectedVOut + 0.35 }
            }, "Reverse polarity predicted plot must reflect RFUSE series voltage drop")
        }

        // 10. Pass 2: WizardPredictedTrace Equatable must compare actual (x, y) coordinates, not just count
        let wt1 = WizardPredictedTrace(label: "V", style: .primary, points: [(0, 1), (1, 2)])
        let wt2 = WizardPredictedTrace(label: "V", style: .primary, points: [(0, 1), (1, 5)])
        XCTAssertNotEqual(wt1, wt2)

        // 11. Pass 2: SpiceModelImporter disambiguates custom IDs by model type while staying deterministic for in-place edits
        let spiceModels = SpiceModelParser.parseAll("""
        .MODEL QPAIR NPN(BF=200 IS=1e-14 VAF=100)
        .MODEL QPAIR PNP(BF=180 IS=1e-14 VAF=90)
        """)
        XCTAssertEqual(spiceModels.count, 2)
        if spiceModels.count == 2 {
            let npnSpec = spiceModels[0].toRealPartSpec(packageCode: .sot23)
            let npnEdited = spiceModels[0].toRealPartSpec(packageCode: .to92)
            let pnpSpec = spiceModels[1].toRealPartSpec(packageCode: .sot23)
            XCTAssertEqual(npnSpec.id, npnEdited.id, "Editing same SPICE model must keep deterministic ID")
            XCTAssertNotEqual(npnSpec.id, pnpSpec.id, "Distinct SPICE device types sharing a model name must not collide")
        }
    }

    // MARK: - 3D Enclosure, Mechanical CAD (STL/OBJ/STEP) & KiCad 7+ Export

    func test3DEnclosureManifoldCADAndKiCadExport() throws {
        func makeComp(_ id: String, _ kind: String, _ name: String, value: Double? = nil, unit: String? = nil, terminals: [String]) -> ComponentModel {
            ComponentModel(
                id: id, kind: kind, name: name, terminals: terminals,
                position: ELabPoint(x: 0, y: 0), value: value, unit: unit, model: nil, rotation: 0,
                label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil,
                illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil,
                block: nil, thermal: nil, device: nil, power: nil
            )
        }
        // Build a rich representative PCB with controls (LED, button, pot, switch), power part (TO-220), and 4-layer traces/vias
        let components: [ComponentModel] = [
            makeComp("V1", "dc-source", "VIN", value: 12, unit: "V", terminals: ["positive", "negative"]),
            makeComp("GND1", "ground", "GND", terminals: ["terminal"]),
            makeComp("SW1", "switch", "PWR_SW", terminals: ["a", "b"]),
            makeComp("BTN1", "pushbutton", "RESET", terminals: ["a", "b"]),
            makeComp("RV1", "potentiometer", "GAIN", value: 10000, unit: "Ω", terminals: ["a", "wiper", "b"]),
            makeComp("LED1", "led", "STATUS", terminals: ["anode", "cathode"]),
            makeComp("R1", "resistor", "R1", value: 1000, unit: "Ω", terminals: ["a", "b"]),
            makeComp("Q1", "nmos", "Q_PWR", terminals: ["gate", "drain", "source"])
        ]
        let wires: [WireModel] = [
            WireModel(id: "w1", from: "V1.negative", to: "GND1.terminal", connected: true, port: nil),
            WireModel(id: "w2", from: "V1.positive", to: "SW1.a", connected: true, port: nil),
            WireModel(id: "w3", from: "SW1.b", to: "R1.a", connected: true, port: nil),
            WireModel(id: "w4", from: "R1.b", to: "LED1.anode", connected: true, port: nil),
            WireModel(id: "w5", from: "LED1.cathode", to: "GND1.terminal", connected: true, port: nil),
            WireModel(id: "w6", from: "SW1.b", to: "RV1.a", connected: true, port: nil),
            WireModel(id: "w7", from: "RV1.b", to: "GND1.terminal", connected: true, port: nil),
            WireModel(id: "w8", from: "RV1.wiper", to: "Q1.gate", connected: true, port: nil),
            WireModel(id: "w9", from: "Q1.source", to: "GND1.terminal", connected: true, port: nil),
            WireModel(id: "w10", from: "BTN1.a", to: "Q1.drain", connected: true, port: nil),
            WireModel(id: "w11", from: "BTN1.b", to: "SW1.b", connected: true, port: nil)
        ]

        var layout = PCBLayout()
        layout.widthMM = 90.0
        layout.heightMM = 60.0
        layout.cornerRadiusMM = 3.0
        layout.stackup = .fourLayer
        layout.mountingHoles = true
        layout.groundPourEnabled = true
        layout.placements = [
            PCBPlacement(componentID: "V1", xMM: 16, yMM: 18, rotationDeg: 0, footprintStyle: .tht),
            PCBPlacement(componentID: "SW1", xMM: 32, yMM: 18, rotationDeg: 0, footprintStyle: .tht),
            PCBPlacement(componentID: "BTN1", xMM: 48, yMM: 18, rotationDeg: 0, footprintStyle: .tht),
            PCBPlacement(componentID: "RV1", xMM: 68, yMM: 20, rotationDeg: 0, footprintStyle: .tht),
            PCBPlacement(componentID: "LED1", xMM: 32, yMM: 42, rotationDeg: 0, footprintStyle: .tht),
            PCBPlacement(componentID: "R1", xMM: 48, yMM: 42, rotationDeg: 0, footprintStyle: .smd, realPartID: "smd-r-0805-1k"),
            PCBPlacement(componentID: "Q1", xMM: 68, yMM: 42, rotationDeg: 90, footprintStyle: .tht)
        ]
        layout.traces = [
            PCBTrace(id: "tr1", netID: "N1", layer: .frontCopper, widthMM: 0.45, points: [
                PCBPointMM(x: 16, y: 18), PCBPointMM(x: 32, y: 18)
            ]),
            PCBTrace(id: "tr2", netID: "N2", layer: .backCopper, widthMM: 0.35, points: [
                PCBPointMM(x: 32, y: 18), PCBPointMM(x: 48, y: 42)
            ])
        ]
        layout.vias = [
            PCBVia(id: "v1", netID: "N2", xMM: 40, yMM: 30, drillMM: 0.35, outerMM: 0.75, purpose: .signal),
            PCBVia(id: "v2", netID: "GND", xMM: 68, yMM: 48, drillMM: 0.35, outerMM: 0.75, purpose: .thermal)
        ]

        // 1. Test all 3 enclosure styles + mounting ears + cutouts + side ports + embossed labels & watertightness
        for style in PCBEnclosureStyle.allCases {
            var opt = PCBEnclosureOptions()
            opt.style = style
            opt.includeAutoCutouts = true
            opt.includeVentSlots = true
            opt.includeSidePorts = true
            opt.includeEmbossedLabels = true
            opt.includeTitleLabel = (style == .snapFit)
            opt.includeMountingEars = (style == .screwMount)
            opt.heatSetInserts = (style == .screwMount)
            opt.customSidePorts = [
                EnclosureSidePort(
                    id: "custom-usbc",
                    wall: .south,
                    preset: .usbC,
                    componentID: nil,
                    label: "USB-C Data",
                    offsetAlongWallMM: 10.0,
                    elevationAbovePCBMM: 0.5,
                    widthMM: 9.6,
                    heightMM: 4.2,
                    isCustom: true
                )
            ]

            let asm = PCBEnclosureEngine.generate(layout: layout, components: components, physics: nil, options: opt, boardTitle: "TEST AMP")
            XCTAssertTrue(asm.report.isWatertight, "Style \(style.rawValue) must produce 100% watertight manifold meshes")
            XCTAssertEqual(asm.baseMesh.checkWatertightManifold().openEdgeCount, 0)
            XCTAssertEqual(asm.standoffsMesh.checkWatertightManifold().openEdgeCount, 0)
            XCTAssertEqual(asm.report.mountingHoleCount, 4)
            XCTAssertGreaterThanOrEqual(asm.report.sidePortCount, 2, "Should auto-detect West DC port for V1 + custom South USB-C port")
            XCTAssertGreaterThan(asm.report.estimatedPLAGrams, 5.0)
            XCTAssertGreaterThan(asm.report.outerWidthMM, layout.widthMM)
            XCTAssertGreaterThan(asm.report.outerDepthMM, layout.heightMM)

            if style.hasLid {
                let lid = try XCTUnwrap(asm.lidMesh)
                let lidManifold = lid.checkWatertightManifold()
                XCTAssertTrue(lidManifold.isWatertight, "Lid with punched cutouts must be watertight (open edges: \(lidManifold.openEdgeCount))")
                XCTAssertEqual(lidManifold.nonFiniteCount, 0)
                // Must detect LED, button, switch, pot cutouts + thermal vent slots above TO-220 Q1
                XCTAssertGreaterThanOrEqual(asm.report.cutoutCount, 4, "Should auto-detect LED, button, switch & pot cutouts")
                XCTAssertGreaterThanOrEqual(asm.report.ventSlotCount, 1, "Should auto-detect thermal vents above TO-220 Q1")
                // Verify 3D embossed lid labels are generated & watertight manifold
                XCTAssertGreaterThanOrEqual(asm.report.embossedLabelCount, 3, "Should generate embossed 3D lid labels beside controls")
                let labelManifold = asm.labelsMesh.checkWatertightManifold()
                XCTAssertTrue(labelManifold.isWatertight, "Embossed 3D labels must be watertight (open edges: \(labelManifold.openEdgeCount))")
                XCTAssertEqual(labelManifold.nonFiniteCount, 0)
                // Verify plated print-bed mesh places flipped lid cleanly at Z=0 with no overlap
                let plated = asm.platedPrintableMesh
                let platedBB = plated.boundingBox
                XCTAssertEqual(platedBB.min.z, 0, accuracy: 0.05)
                XCTAssertTrue(plated.checkWatertightManifold().isWatertight)
            } else {
                XCTAssertNil(asm.lidMesh)
                XCTAssertTrue(asm.labelsMesh.isEmpty)
            }
        }

        // 1b. Verify per-cutout overrides (disable, resize, nudge, custom label text) & side-port volume subtraction
        var noPortsOpt = PCBEnclosureOptions()
        noPortsOpt.includeSidePorts = false
        let solidWallAsm = PCBEnclosureEngine.generate(layout: layout, components: components, physics: nil, options: noPortsOpt)
        var overrideOpt = PCBEnclosureOptions()
        overrideOpt.includeSidePorts = true
        overrideOpt.includeEmbossedLabels = true
        overrideOpt.includeTitleLabel = true
        overrideOpt.cutoutOverrides["cut-LED1"] = EnclosureCutoutOverride(enabled: true, widthMM: 6.4, depthMM: 6.4, offsetXMM: 1.0, offsetYMM: -1.0, customLabelText: "PWR")
        overrideOpt.cutoutOverrides["cut-BTN1"] = EnclosureCutoutOverride(enabled: false)
        overrideOpt.customSidePorts = [
            EnclosureSidePort(id: "custom-usbc", wall: .south, preset: .usbC, componentID: nil, label: "USB-C", offsetAlongWallMM: 10.0, elevationAbovePCBMM: 0.5, widthMM: 9.6, heightMM: 4.2, isCustom: true)
        ]
        let customizedAsm = PCBEnclosureEngine.generate(layout: layout, components: components, physics: nil, options: overrideOpt, boardTitle: "TEST AMP")
        XCTAssertTrue(customizedAsm.report.isWatertight)
        XCTAssertLessThan(customizedAsm.baseMesh.volumeMM3, solidWallAsm.baseMesh.volumeMM3 - 80.0, "Punched side ports must subtract real solid wall volume")
        XCTAssertNil(customizedAsm.cutouts.first(where: { $0.id == "cut-BTN1" }), "Disabled cutout must be omitted from active lid cutouts")
        let resizedLED = try XCTUnwrap(customizedAsm.cutouts.first(where: { $0.id == "cut-LED1" }))
        XCTAssertEqual(resizedLED.widthMM, 6.4, accuracy: 0.01)
        XCTAssertEqual(resizedLED.centerXMM, -12.0, accuracy: 0.05)
        XCTAssertTrue(customizedAsm.lidLabels.contains(where: { $0.text == "PWR" }), "Custom embossed label override must apply")

        // 2. Verify Binary STL exact format (84 header + 50 bytes/triangle)
        var demoOpt = PCBEnclosureOptions()
        demoOpt.includeSidePorts = true
        demoOpt.includeEmbossedLabels = true
        demoOpt.includeTitleLabel = true
        demoOpt.customSidePorts = [
            EnclosureSidePort(id: "custom-usbc", wall: .south, preset: .usbC, componentID: nil, label: "USB-C", offsetAlongWallMM: 10.0, elevationAbovePCBMM: 0.5, widthMM: 9.6, heightMM: 4.2, isCustom: true)
        ]
        let snapFit = PCBEnclosureEngine.generate(layout: layout, components: components, physics: nil, options: demoOpt, boardTitle: "TEST AMP")
        let platedSTL = CADMeshExporters.exportBinarySTL(meshes: [snapFit.platedPrintableMesh])
        let expectedTris = snapFit.platedPrintableMesh.triangleCount
        XCTAssertEqual(platedSTL.count, 84 + expectedTris * 50, "Binary STL byte size must equal 84 + 50 * triangles")
        let parsedTriCount = platedSTL.subdata(in: 80..<84).withUnsafeBytes { $0.load(as: UInt32.self).littleEndian }
        XCTAssertEqual(Int(parsedTriCount), expectedTris)

        // 3. Verify Wavefront OBJ + MTL named objects & material links
        let cadMeshes = [snapFit.baseMesh, snapFit.standoffsMesh, snapFit.lidMesh!, snapFit.labelsMesh, snapFit.pcbSubstrateMesh, snapFit.pcbComponentsMesh]
        let objRes = CADMeshExporters.exportOBJ(meshes: cadMeshes, mtlFilename: "TestBoard.mtl")
        let objText = try XCTUnwrap(String(data: objRes.objData, encoding: .utf8))
        let mtlText = try XCTUnwrap(String(data: objRes.mtlData, encoding: .utf8))
        XCTAssertTrue(objText.contains("mtllib TestBoard.mtl"))
        XCTAssertTrue(objText.contains("o Enclosure_Base_Shell"))
        XCTAssertTrue(objText.contains("o Enclosure_Lid"))
        XCTAssertTrue(objText.contains("o Enclosure_Labels"))
        XCTAssertTrue(objText.contains("o PCB_Substrate"))
        XCTAssertTrue(mtlText.contains("newmtl Enclosure_Matte"))
        XCTAssertTrue(mtlText.contains("newmtl Label_Accent"))
        XCTAssertTrue(mtlText.contains("newmtl PCB_Mask"))

        // 4. Verify ISO-10303-21 STEP AP214 structure + exact 90x60mm board & off-center LED cutout coordinates
        let stepData = CADMeshExporters.exportSTEP(meshes: cadMeshes, productName: "TestAmp")
        let stepText = try XCTUnwrap(String(data: stepData, encoding: .utf8))
        XCTAssertTrue(stepText.hasPrefix("ISO-10303-21;"))
        XCTAssertTrue(stepText.contains("SI_UNIT(.MILLI.,.METRE.)"))
        XCTAssertTrue(stepText.contains("CLOSED_SHELL('Enclosure_Base_Shell'"))
        XCTAssertTrue(stepText.contains("CLOSED_SHELL('Enclosure_Lid'"))
        XCTAssertTrue(stepText.contains("CLOSED_SHELL('Enclosure_Labels'"))
        XCTAssertTrue(stepText.contains("CLOSED_SHELL('PCB_Substrate'"))
        XCTAssertTrue(stepText.contains("NEXT_ASSEMBLY_USAGE_OCCURRENCE("))
        XCTAssertTrue(stepText.contains("FACETED_BREP("))
        XCTAssertTrue(stepText.hasSuffix("END-ISO-10303-21;\n"))
        // Verify exact 90 x 60 mm PCB_Substrate bounds & off-center LED1 cutout (x=32,y=42 -> CAD X=-13.0, Y=-12.0 mm)
        let pcbBB = snapFit.pcbSubstrateMesh.boundingBox
        XCTAssertEqual(Double(pcbBB.max.x - pcbBB.min.x), 90.0, accuracy: 0.05)
        XCTAssertEqual(Double(pcbBB.max.y - pcbBB.min.y), 60.0, accuracy: 0.05)
        XCTAssertEqual(Double(pcbBB.max.z - pcbBB.min.z), 1.6, accuracy: 0.05)
        let ledCutout = try XCTUnwrap(snapFit.cutouts.first(where: { $0.componentID == "LED1" }))
        XCTAssertEqual(ledCutout.centerXMM, -13.0, accuracy: 0.05)
        XCTAssertEqual(ledCutout.centerYMM, -12.0, accuracy: 0.05)

        // 5. Verify Native KiCad 7+ (.kicad_pcb, format 20221018) S-expression validity & strict KiCad 7.0.11 token compliance
        let snap = WorkbenchSnapshot(
            document: DocumentState(dirty: false, generation: 1),
            commandRevision: 1, revision: 1,
            components: components, wires: wires, status: "ready", paused: false, canUndo: false, canRedo: false
        )
        let kicadData = KiCadExporter.exportKiCadPCB(title: "Test Amp", layout: layout, snapshot: snap)
        let kicadText = try XCTUnwrap(String(data: kicadData, encoding: .utf8))
        XCTAssertTrue(kicadText.hasPrefix("(kicad_pcb (version 20221018)"))
        XCTAssertFalse(kicadText.contains("(generator_version"), "KiCad 7.0.11 parser rejects (generator_version)")
        XCTAssertFalse(kicadText.contains("(legacy_teardrops"), "KiCad 7.0.11 parser rejects (legacy_teardrops)")
        XCTAssertFalse(kicadText.contains("(uuid "), "KiCad 7.0.11 parser uses (tstamp), not (uuid)")
        XCTAssertFalse(kicadText.contains("(hide yes)"), "KiCad 7.0.11 parser uses bare hide, not (hide yes)")
        XCTAssertTrue(kicadText.contains("\"In1.Cu\" power \"GND\""))
        XCTAssertTrue(kicadText.contains("(layer \"Edge.Cuts\")"))
        XCTAssertTrue(kicadText.contains("MountingHole:MountingHole_3.2mm_M3"))
        XCTAssertTrue(kicadText.contains("(fp_text reference \"Q_PWR\""))
        XCTAssertTrue(kicadText.contains("(property \"MPN\" "))
        XCTAssertTrue(kicadText.contains("(tstamp \""))
        XCTAssertTrue(kicadText.contains("(segment "))
        XCTAssertTrue(kicadText.contains("(via "))
        XCTAssertTrue(kicadText.contains("(zone"))

        // Strict balanced S-expression parenthesis check (ignoring quoted strings)
        var depth = 0
        var inQuotes = false
        var escaped = false
        for ch in kicadText {
            if inQuotes {
                if escaped { escaped = false }
                else if ch == "\\" { escaped = true }
                else if ch == "\"" { inQuotes = false }
            } else {
                if ch == "\"" { inQuotes = true }
                else if ch == "(" { depth += 1 }
                else if ch == ")" {
                    depth -= 1
                    XCTAssertGreaterThanOrEqual(depth, 0, "Unbalanced closing paren in .kicad_pcb")
                }
            }
        }
        XCTAssertFalse(inQuotes, "Unterminated string literal in .kicad_pcb")
        XCTAssertEqual(depth, 0, "Unbalanced S-expression parentheses in .kicad_pcb")

        // 6. Verify Complete Mechanical + KiCad Bundle ZIP archive
        let zipData = CADMeshExporters.makeCompleteMechanicalAndKiCadZip(title: "Test Amp", layout: layout, snapshot: snap, assembly: snapFit)
        XCTAssertGreaterThan(zipData.count, 5000)
        XCTAssertEqual(zipData[0], 0x50) // 'P'
        XCTAssertEqual(zipData[1], 0x4B) // 'K'
        let zipASCII = String(decoding: zipData, as: UTF8.self)
        XCTAssertTrue(zipASCII.contains("Test_Amp_Enclosure_Base.stl"))
        XCTAssertTrue(zipASCII.contains("Test_Amp_Enclosure_Lid.stl"))
        XCTAssertTrue(zipASCII.contains("Test_Amp_Enclosure_Plated.stl"))
        XCTAssertTrue(zipASCII.contains("Test_Amp_Enclosure_Labels.stl"))
        XCTAssertTrue(zipASCII.contains("Test_Amp_Enclosure_Lid_Labeled.stl"))
        XCTAssertTrue(zipASCII.contains("Test_Amp_Assembly.step"))
        XCTAssertTrue(zipASCII.contains("Test_Amp_Assembly.obj"))
        XCTAssertTrue(zipASCII.contains("Test_Amp.kicad_pcb"))
        XCTAssertTrue(zipASCII.contains("README-Mechanical.txt"))

        // Optional fixture dump for live KiCad CLI & MacCad verification when MACELAB_DUMP_DEMO_DIR is set
        if let dumpDir = ProcessInfo.processInfo.environment["MACELAB_DUMP_DEMO_DIR"], !dumpDir.isEmpty {
            let dirURL = URL(fileURLWithPath: dumpDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try kicadData.write(to: dirURL.appendingPathComponent("Fixture_90x60.kicad_pcb"), options: .atomic)
            try stepData.write(to: dirURL.appendingPathComponent("Fixture_90x60_Assembly.step"), options: .atomic)
            try platedSTL.write(to: dirURL.appendingPathComponent("Fixture_90x60_Plated.stl"), options: .atomic)
            try objRes.objData.write(to: dirURL.appendingPathComponent("Fixture_90x60_Assembly.obj"), options: .atomic)
            try objRes.mtlData.write(to: dirURL.appendingPathComponent("TestBoard.mtl"), options: .atomic)
        }
    }

    @MainActor
    func testPass3DeepAuditRegressions() throws {
        // 1. EngineeringFormat rounding boundary, G/T prefixes & sub-atto residual clamp
        XCTAssertEqual(EngineeringFormat.value(0.9999, unit: "V", digits: 3), "1 V")
        XCTAssertEqual(EngineeringFormat.value(999.9, unit: "Ω", digits: 3), "1 kΩ")
        XCTAssertEqual(EngineeringFormat.value(1e-22, unit: "A", digits: 3), "0 A")
        XCTAssertEqual(EngineeringFormat.value(1.5e9, unit: "Hz", digits: 3), "1.5 GHz")
        XCTAssertEqual(EngineeringFormat.value(2.4e12, unit: "Hz", digits: 3), "2.4 THz")

        // 2. JSONValue non-finite safety & .int / .number cross-equality
        XCTAssertEqual(JSONValue.int(5), JSONValue.number(5.0))
        XCTAssertEqual(JSONValue.int(5).hashValue, JSONValue.number(5.0).hashValue)
        let badObj: JSONValue = .object(["ok": .int(1), "nan": .number(.nan), "inf": .number(.infinity)])
        let encoded = try JSONEncoder().encode(badObj)
        let encodedText = try XCTUnwrap(String(data: encoded, encoding: .utf8))
        XCTAssertTrue(encodedText.contains("\"ok\":1") || encodedText.contains("\"ok\" : 1"))
        XCTAssertTrue(encodedText.contains("null"))

        // 3. PCBEnclosureEngine: mid-range chamfer (1.5mm) wall/lip integrity, screwMount clearance & NaN guard
        var pcb = PCBLayout()
        pcb.widthMM = 70
        pcb.heightMM = 50
        pcb.mountingHoles = true
        pcb.placements = [
            PCBPlacement(componentID: "R1", xMM: 20, yMM: 25, rotationDeg: 0, footprintStyle: .smd, side: .front),
            PCBPlacement(componentID: "LED1", xMM: 50, yMM: 25, rotationDeg: 0, footprintStyle: .tht, side: .front)
        ]
        let comps: [ComponentModel] = [
            ComponentModel(id: "R1", kind: "resistor", name: "Resistor", terminals: ["1", "2"], position: ELabPoint(x: 0, y: 0), value: 1000, unit: "Ω", model: nil, rotation: 0, label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil, illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil, block: nil, thermal: nil, device: nil, power: nil),
            ComponentModel(id: "LED1", kind: "led", name: "LED", terminals: ["anode", "cathode"], position: ELabPoint(x: 40, y: 0), value: nil, unit: nil, model: nil, rotation: 0, label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil, illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil, block: nil, thermal: nil, device: nil, power: nil)
        ]

        var chamferOpts = PCBEnclosureOptions()
        chamferOpts.style = .snapFit
        chamferOpts.wallThicknessMM = 2.0
        chamferOpts.cornerChamferMM = 1.5 // Previously triggered 8-vs-4 polygon mismatch and deleted walls!
        let chamferAsm = PCBEnclosureEngine.generate(layout: pcb, components: comps, physics: nil, options: chamferOpts, boardTitle: "ChamferTest")
        XCTAssertTrue(chamferAsm.baseMesh.checkWatertightManifold().isWatertight, "Mid-range chamfer base must remain watertight")
        XCTAssertTrue(chamferAsm.lidMesh?.checkWatertightManifold().isWatertight == true, "Mid-range chamfer snap-fit lid must remain watertight")
        XCTAssertGreaterThan(chamferAsm.baseMesh.triangleCount, 80, "Base walls must not be dropped at chamfer 1.5mm")

        var screwOpts = PCBEnclosureOptions()
        screwOpts.style = .screwMount
        screwOpts.cornerChamferMM = 2.0
        let screwAsm = PCBEnclosureEngine.generate(layout: pcb, components: comps, physics: nil, options: screwOpts, boardTitle: "ScrewTest")
        XCTAssertTrue(screwAsm.baseMesh.checkWatertightManifold().isWatertight, "Screw-mount base must remain watertight")
        XCTAssertTrue(screwAsm.lidMesh?.checkWatertightManifold().isWatertight == true, "Screw-mount lid must remain watertight")
        XCTAssertGreaterThanOrEqual(screwAsm.report.innerWidthMM, pcb.widthMM + 11.0, "Screw-mount cavity must clear corner screw bosses outside PCB corners")

        var nanOpts = PCBEnclosureOptions()
        nanOpts.wallThicknessMM = .nan
        nanOpts.cornerChamferMM = .infinity
        let nanAsm = PCBEnclosureEngine.generate(layout: pcb, components: comps, physics: nil, options: nanOpts, boardTitle: "NaNTest")
        XCTAssertTrue(nanAsm.baseMesh.checkWatertightManifold().isWatertight)

        // 4. KiCadExporter: custom bin MPN lookup + back-side (justify mirror) + stackup inner layer clamp
        var kicadLayout = pcb
        kicadLayout.stackup = .twoLayer
        kicadLayout.placements[0].side = .back
        kicadLayout.traces = [PCBTrace(id: "T1", netID: "N1", layer: .innerGround, widthMM: 0.3, points: [PCBPointMM(x: 10, y: 10), PCBPointMM(x: 20, y: 10)])]
        let customSpec = RealPartSpec(
            id: "custom-r1-test", mpn: "RC0805FR-071KL", manufacturer: "Yageo", category: .resistor,
            compatibleKinds: ["resistor"], summary: "1k 0805", packageCode: .r0805, fixedValue: 1000, fixedUnit: "Ω",
            pinout: [], ratings: RealPartRatings(maxVoltageV: 150, maxPowerW: 0.125), simulation: .none,
            lcscCode: "C17513", typicalUnitPriceUSD: 0.01, tags: [], source: .custom, catalogRevision: 1
        )
        let kicadSnap = WorkbenchSnapshot(
            document: DocumentState(dirty: false, generation: 1), commandRevision: 1, revision: 1,
            components: comps, wires: [], status: "ready", paused: false, canUndo: false, canRedo: false
        )
        let kicadText = try XCTUnwrap(String(data: KiCadExporter.exportKiCadPCB(title: "Audit", layout: kicadLayout, snapshot: kicadSnap, assignedRealParts: ["R1": customSpec]), encoding: .utf8))
        XCTAssertTrue(kicadText.contains("RC0805FR-071KL"), "Custom bin MPN must be emitted")
        XCTAssertTrue(kicadText.contains("C17513"), "Custom bin LCSC code must be emitted")
        XCTAssertTrue(kicadText.contains("(justify mirror)"), "Back-side footprint silkscreen must be mirrored")
        XCTAssertFalse(kicadText.contains("\"In1.Cu\""), "2-layer board must clamp inner trace layers to F.Cu/B.Cu")

        // 5. ScopeTriggerMath: hysteresis near lo still arms & differential interpolation
        let nearLoPts = [
            ScopePoint(timeS: 0.0, value: 0.0),
            ScopePoint(timeS: 0.001, value: 0.05),
            ScopePoint(timeS: 0.002, value: 5.0),
            ScopePoint(timeS: 0.003, value: 0.0),
            ScopePoint(timeS: 0.004, value: 5.0)
        ]
        let nearLoCrossings = ScopeTriggerEngine.findCrossings(points: nearLoPts, level: 0.02, slope: .rising)
        XCTAssertEqual(nearLoCrossings.count, 2, "Trigger level very close to waveform minimum must still arm & fire")

        // 6. DatasheetSpecExtractor & OrderCSVImporter regressions
        let logicMosfetDraft = DatasheetSpecExtractor.extract(from: "SI2302DS Logic-Level N-Channel MOSFET 20V 2.5A RDS(on) 45mOhm SOT-23")
        XCTAssertEqual(logicMosfetDraft.category, .mosfetJfet)
        XCTAssertEqual(logicMosfetDraft.elabKind, "nmos")

        let bjt5551Draft = DatasheetSpecExtractor.extract(from: "MMBT5551 NPN 160V 600mA High Voltage Transistor SOT-23")
        XCTAssertEqual(bjt5551Draft.category, .bjt)
        XCTAssertEqual(bjt5551Draft.elabKind, "npn")

        let tmpBinDir = FileManager.default.temporaryDirectory.appendingPathComponent("macelab-pass3-bin-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpBinDir) }
        let testBin = PartsBinStore(dataDirectory: tmpBinDir)
        let vendorCSV = """
        Mfr. Part Number,Quantity Available,Order Quantity,Category,Package,Description
        SI2302-AUDIT-TEST,50000,15,MOSFET / JFET,SOT-23,N-Channel MOSFET
        Total,,,
        """
        let imp = OrderCSVImporter.importOrderCSV(vendorCSV, into: testBin)
        XCTAssertEqual(imp.totalUnitsAdded, 15, "Must read Order Quantity (15), NOT Quantity Available (50000), and skip blank footer row")
        let importedPart = try XCTUnwrap(testBin.allParts.first(where: { $0.mpn == "SI2302-AUDIT-TEST" }))
        XCTAssertEqual(importedPart.category, .mosfetJfet)

        // 7. ComponentSafetyAdvisor: regulating Zener diode at nominal Vz is safe, NOT false overload
        let zenerComp = ComponentModel(id: "DZ1", kind: "zener", name: "Zener", terminals: ["anode", "cathode"], position: ELabPoint(x: 0, y: 0), value: 5.1, unit: "V", model: nil, rotation: 0, label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil, illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil, block: nil, thermal: nil, device: nil, power: nil)
        let zenerRP = RealPartSpec(
            id: "test-zener-5v1", mpn: "BZT52C5V1", manufacturer: "Diodes", category: .diode,
            compatibleKinds: ["zener"], summary: "5.1V 500mW Zener", packageCode: .sod123, fixedValue: 5.1, fixedUnit: "V",
            pinout: [], ratings: RealPartRatings(maxVoltageV: 5.1, maxCurrentA: 0.08, maxPowerW: 0.5), simulation: .none,
            lcscCode: nil, typicalUnitPriceUSD: 0.02, tags: [], source: .custom, catalogRevision: 1
        )
        let zenerSnap = WorkbenchSnapshot(
            measurementInspection: MeasurementInspection(
                target: nil,
                resultKind: "dc",
                available: true,
                reason: nil,
                readings: [
                    MeasurementReading(probe: ProbeSpec(id: "v:DZ1", label: "V(DZ1)", unit: "V", positive: "DZ1.cathode", reference: "DZ1.anode"), value: 5.1, time: nil, state: "ready", reason: nil, display: nil, referenceDisplay: nil),
                    MeasurementReading(probe: ProbeSpec(id: "i:DZ1", label: "I(DZ1)", unit: "A", positive: "DZ1.cathode", reference: "DZ1.anode"), value: 0.01, time: nil, state: "ready", reason: nil, display: nil, referenceDisplay: nil)
                ]
            ),
            document: DocumentState(dirty: false, generation: 1),
            commandRevision: 1, revision: 1,
            components: [zenerComp], wires: [], status: "ready", paused: false, canUndo: false, canRedo: false
        )
        let zenerReport = ComponentSafetyAdvisor.evaluate(component: zenerComp, snapshot: zenerSnap, netInfo: PhysicalNetlistHelper.buildNetInfo(from: zenerSnap), realPart: zenerRP)
        XCTAssertEqual(zenerReport.worstSeverity, "safe", "Regulating Zener at nominal Vz & 51 mW must be safe, not overload")

        // 8. SMDTopMarkingDecoder sub-5mOhm & NativeShareService filename clamping
        XCTAssertEqual(SMDTopMarkingDecoder.resistorEIA3Digit(ohms: 0.002), "R01")
        let longExtName = String(repeating: "a", count: 240) + "." + String(repeating: "x", count: 80)
        let stagedURL = try NativeShareService.stageFile(data: Data("ok".utf8), suggestedFilename: longExtName)
        defer { try? FileManager.default.removeItem(at: stagedURL.deletingLastPathComponent()) }
        XCTAssertLessThanOrEqual(stagedURL.lastPathComponent.utf8.count, 200)
        XCTAssertFalse(stagedURL.lastPathComponent.hasPrefix("."))
    }

    @MainActor
    func testInteractivePCBHandFinishingToolsAndExports() throws {
        // 1. Codable round-trip + backward compatibility when new arrays are omitted from older saved JSON
        var pcb = PCBLayout()
        pcb.widthMM = 80
        pcb.heightMM = 55
        pcb.stackup = .twoLayer
        pcb.mountingHoles = true
        pcb.groundPourEnabled = true

        let r1 = ComponentModel(
            id: "R1", kind: "resistor", name: "Resistor", terminals: ["a", "b"],
            position: ELabPoint(x: 0, y: 0), value: 1000, unit: "Ω", model: nil, rotation: 0,
            label: nil, sheet: nil, switchClosed: nil, wiperPosition: nil, temperatureC: nil,
            illuminanceLux: nil, initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil,
            block: nil, thermal: nil, device: nil, power: nil
        )
        let snap = WorkbenchSnapshot(
            document: DocumentState(dirty: false, generation: 1),
            commandRevision: 1, revision: 1,
            components: [r1],
            wires: [],
            nets: [NetModel(id: "VCC", terminals: ["R1.a"], labels: nil), NetModel(id: "GND", terminals: ["R1.b"], labels: nil)],
            status: "ready", paused: false, canUndo: false, canRedo: false
        )
        pcb.placements = [
            PCBPlacement(componentID: "R1", xMM: 20, yMM: 20, rotationDeg: 0, footprintStyle: .smd, side: .front, realPartID: "smd-r-0805-1k")
        ]
        pcb.traces = [
            PCBTrace(id: "TR1", netID: "VCC", layer: .frontCopper, widthMM: 0.4, points: [
                PCBPointMM(x: 20.95, y: 20),
                PCBPointMM(x: 35, y: 20),
                PCBPointMM(x: 42, y: 27)
            ])
        ]
        pcb.vias = [PCBVia(id: "V1", netID: "VCC", xMM: 42, yMM: 27, drillMM: 0.3, outerMM: 0.65)]
        pcb.testPoints = [
            PCBTestPoint(id: "TP1", label: "TP1 VCC", netID: "VCC", xMM: 52, yMM: 14, side: .front, style: .smdPad),
            PCBTestPoint(id: "TP2", label: "GND", netID: "GND", xMM: 66, yMM: 14, side: .front, style: .thtLoop)
        ]
        pcb.silkTexts = [
            PCBSilkText(id: "TXT1", text: "MACELAB REV 1.0", xMM: 40, yMM: 6, side: .front, fontSizeMM: 1.8, rotationDeg: 0),
            PCBSilkText(id: "TXT2", text: "BACK NOTE", xMM: 40, yMM: 49, side: .back, fontSizeMM: 1.4, rotationDeg: 90)
        ]
        pcb.boardCutouts = [
            PCBBoardCutout(id: "CUT1", label: "Cable Slot", kind: .slot, xMM: 40, yMM: 38, widthMM: 12, heightMM: 4, cornerRadiusMM: 1.0)
        ]

        let encoded = try JSONEncoder().encode(pcb)
        let decoded = try JSONDecoder().decode(PCBLayout.self, from: encoded)
        XCTAssertEqual(decoded.testPoints, pcb.testPoints)
        XCTAssertEqual(decoded.silkTexts, pcb.silkTexts)
        XCTAssertEqual(decoded.boardCutouts, pcb.boardCutouts)

        let legacyJSON = Data("{\"widthMM\":70,\"heightMM\":50}".utf8)
        let legacyDecoded = try JSONDecoder().decode(PCBLayout.self, from: legacyJSON)
        XCTAssertTrue(legacyDecoded.testPoints.isEmpty)
        XCTAssertTrue(legacyDecoded.silkTexts.isEmpty)
        XCTAssertTrue(legacyDecoded.boardCutouts.isEmpty)

        // 2. WorkbenchStore hand-finishing mutations + trace reshaping + Undo/Redo
        let store = WorkbenchStore(persistCookie: false)
        store.pcbLayout = pcb
        let rev0 = store.pcbLayoutRevision
        store.updatePCBTrace(id: "TR1", layer: .backCopper, widthMM: 0.6, points: [
            PCBPointMM(x: 20.95, y: 20),
            PCBPointMM(x: 36, y: 20),
            PCBPointMM(x: 42, y: 27)
        ])
        XCTAssertGreaterThan(store.pcbLayoutRevision, rev0)
        XCTAssertEqual(store.pcbLayout.traces.first?.layer, .backCopper)
        XCTAssertEqual(store.pcbLayout.traces.first?.widthMM ?? 0, 0.6, accuracy: 0.001)
        store.movePCBVia(id: "V1", to: PCBPointMM(x: 44, y: 27))
        XCTAssertEqual(store.pcbLayout.vias.first?.xMM ?? 0, 44, accuracy: 0.001)

        let addedTP = store.addPCBTestPoint(netID: "VCC", label: "TP3", at: PCBPointMM(x: 56, y: 22), side: .front, style: .thtLoop)
        XCTAssertEqual(store.pcbLayout.testPoints.count, 3)
        store.updatePCBTestPoint(id: addedTP.id, label: "TP3_V", style: .smdPad)
        XCTAssertEqual(store.pcbLayout.testPoints.last?.drillMM, 0.0)
        store.removePCBTestPoint(id: addedTP.id)
        XCTAssertEqual(store.pcbLayout.testPoints.count, 2)

        let addedTxt = store.addPCBSilkText(text: "TEST", at: PCBPointMM(x: 30, y: 10), side: .front, fontSizeMM: 2.0, rotationDeg: 90)
        XCTAssertEqual(store.pcbLayout.silkTexts.count, 3)
        store.updatePCBSilkText(id: addedTxt.id, text: "UPDATED", side: .back, rotationDeg: 180)
        XCTAssertEqual(store.pcbLayout.silkTexts.last?.side, .back)
        store.removePCBSilkText(id: addedTxt.id)
        XCTAssertEqual(store.pcbLayout.silkTexts.count, 2)

        let addedCut = store.addPCBBoardCutout(label: "Notch", kind: .edgeNotch, at: PCBPointMM(x: 25, y: 40), widthMM: 8, heightMM: 3, cornerRadiusMM: 0.5)
        XCTAssertEqual(store.pcbLayout.boardCutouts.count, 2)
        store.updatePCBBoardCutout(id: addedCut.id, widthMM: 10, heightMM: 4)
        XCTAssertEqual(store.pcbLayout.boardCutouts.last?.widthMM ?? 0, 10, accuracy: 0.001)
        store.removePCBBoardCutout(id: addedCut.id)
        XCTAssertEqual(store.pcbLayout.boardCutouts.count, 1)

        XCTAssertTrue(store.canUndoPCB)
        store.undoPCB()
        XCTAssertEqual(store.pcbLayout.boardCutouts.count, 2, "Undo must restore deleted cutout")
        store.redoPCB()
        XCTAssertEqual(store.pcbLayout.boardCutouts.count, 1, "Redo must re-apply cutout deletion")

        // 3. DRC catches cutout collision and clears once moved away
        let cleanDRC = PCBDrcEngine.runDRC(layout: pcb, snapshot: snap)
        XCTAssertFalse(cleanDRC.contains(where: { $0.code == "cutout-collision" }), "Clean layout must have no cutout collisions")

        var collidingPCB = pcb
        collidingPCB.boardCutouts[0].xMM = 35
        collidingPCB.boardCutouts[0].yMM = 20 // directly on top of trace TR1
        let badDRC = PCBDrcEngine.runDRC(layout: collidingPCB, snapshot: snap)
        XCTAssertTrue(badDRC.contains(where: { $0.code == "cutout-collision" && $0.severity == "error" }), "DRC must flag trace crossing a milled board cutout")

        // 4. Gerber + Excellon drill output includes cutouts, THT test point drill, and silkscreen text strokes
        let gerbers = ManufacturingExporter.generateGerbers(title: "HandFinish", layout: pcb, snapshot: snap)
        func gerberText(_ name: String) throws -> String {
            let entry = try XCTUnwrap(gerbers.files.first(where: { $0.name == name }))
            return try XCTUnwrap(String(data: entry.data, encoding: .utf8))
        }
        let edgeFile = try gerberText("Edge_Cuts.gbr")
        let drlFile = try gerberText("drill.drl")
        let fSilkFile = try gerberText("F_SilkS.gbr")
        let bSilkFile = try gerberText("B_SilkS.gbr")
        XCTAssertTrue(edgeFile.contains("Board cutout Cable Slot"), "Edge_Cuts.gbr must include custom board cutout path")
        XCTAssertTrue(drlFile.contains("C1.000"), "Excellon drill must include 1.0 mm THT test point loop drill")
        XCTAssertTrue(fSilkFile.contains("Silkscreen text MACELAB REV 1.0"), "Front silkscreen Gerber must include front text strokes")
        XCTAssertTrue(bSilkFile.contains("Silkscreen text BACK NOTE"), "Back silkscreen Gerber must include mirrored back text strokes")

        // 5. KiCad 7+ export includes balanced S-expressions, TestPoint footprints, gr_text (front & mirrored back), and cutout Edge.Cuts
        let kicadData = KiCadExporter.exportKiCadPCB(title: "HandFinish", layout: pcb, snapshot: snap)
        let kicadText = try XCTUnwrap(String(data: kicadData, encoding: .utf8))
        XCTAssertTrue(kicadText.contains("(version 20221018)"))
        XCTAssertTrue(kicadText.contains("TestPoint:TestPoint_Pad_D1.8mm"))
        XCTAssertTrue(kicadText.contains("TestPoint:TestPoint_THTPad_D2.2mm_Drill1.0mm"))
        XCTAssertTrue(kicadText.contains("(gr_text \"MACELAB REV 1.0\""))
        XCTAssertTrue(kicadText.contains("(gr_text \"BACK NOTE\""))
        XCTAssertTrue(kicadText.contains("(justify mirror)"))
        XCTAssertFalse(kicadText.contains("(uuid "), "KiCad 7.0.11 compatibility requires tstamp, never uuid")
        let openParens = kicadText.filter { $0 == "(" }.count
        let closeParens = kicadText.filter { $0 == ")" }.count
        XCTAssertEqual(openParens, closeParens, "KiCad S-expression parentheses must be balanced")

        // 5b. Live KiCad CLI parser & DRC verification when KiCad is installed locally
        let kicadCLI = "/Applications/KiCad/KiCad.app/Contents/MacOS/kicad-cli"
        if FileManager.default.isExecutableFile(atPath: kicadCLI) {
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("macelab-handfinish-kicad-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }
            let pcbURL = tmpDir.appendingPathComponent("handfinish.kicad_pcb")
            let drcURL = tmpDir.appendingPathComponent("drc.json")
            try kicadData.write(to: pcbURL)
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: kicadCLI)
            proc.arguments = ["pcb", "drc", "--format", "json", "--output", drcURL.path, pcbURL.path]
            try proc.run()
            proc.waitUntilExit()
            XCTAssertEqual(proc.terminationStatus, 0, "KiCad CLI must parse hand-finished .kicad_pcb (test points, gr_text, cutouts) with exit code 0")
            let drcJSON = try String(contentsOf: drcURL, encoding: .utf8)
            XCTAssertFalse(drcJSON.contains("malformed_outline"), "Board outline + interior cutout must form valid closed Edge.Cuts loops in KiCad")
        }

        // 6. 3D geometry diff signature reacts to test points, silkscreen text, and cutouts
        let sig1 = PCB3DGeometryDiff.signature(layout: pcb, components: snap.components, xRayMode: false)
        var pcb2 = pcb
        pcb2.silkTexts[0].text = "REV 2.0"
        let sig2 = PCB3DGeometryDiff.signature(layout: pcb2, components: snap.components, xRayMode: false)
        XCTAssertNotEqual(sig1, sig2, "3D geometry diff signature must detect silkscreen/testpoint/cutout edits")

        // 7. Shop Drawing Studio includes THT test-point drill entry + renders cleanly
        let drillTable = PCBShopDrawingEngine.buildDrillTable(layout: pcb, snapshot: snap)
        XCTAssertTrue(drillTable.contains(where: { $0.role == "Test Point" && abs($0.diameterMM - 1.0) < 0.05 }))
        let report = PCBPhysicsAnalyzer.analyze(layout: pcb, snapshot: snap)
        let drawing = PCBShopDrawingEngine.render(
            options: PCBDrawingOptions(),
            sheets: [.fabrication, .assembly],
            documentTitle: "HandFinish",
            layout: pcb,
            snapshot: snap,
            physics: report,
            assignedRealParts: [:]
        )
        XCTAssertGreaterThan(drawing.pdfData.count, 4000)
        XCTAssertEqual(drawing.vectorPages.count, 2)
    }
}
