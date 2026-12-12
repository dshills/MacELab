import XCTest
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

        // 7. Gerber RS-274X + Excellon Drill + Pure-Swift ZIP + 1:1 True-Scale PDF
        let gerberBundle = ManufacturingExporter.generateGerbers(title: "LED", layout: routedPCB, snapshot: store.snapshot)
        XCTAssertEqual(gerberBundle.files.count, 9)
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
}
