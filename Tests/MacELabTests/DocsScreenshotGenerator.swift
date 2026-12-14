import AppKit
import SceneKit
import SwiftUI
import XCTest
@testable import MacELab

final class DocsScreenshotGenerator: XCTestCase {

    @MainActor
    func testGenerateDocsScreenshotsIfRequested() async throws {
        guard ProcessInfo.processInfo.environment["MACELAB_RENDER_DOCS_SCREENSHOTS"] == "1" else {
            throw XCTSkip("Set MACELAB_RENDER_DOCS_SCREENSHOTS=1 to render documentation screenshots.")
        }

        // Ensure NSApplication is initialized for AppKit/SwiftUI offscreen rendering
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let outDir = repoRoot.appendingPathComponent("docs/images", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let enginePath = repoRoot.appendingPathComponent("build/MacELab.app/Contents/Resources/elab-engine").path
        guard FileManager.default.isExecutableFile(atPath: enginePath) else {
            XCTFail("Missing elab-engine at \(enginePath)")
            return
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macelab-docshots-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        setenv("MACELAB_DATA_DIR", tmpDir.path, 1)
        setenv("MACELAB_ENGINE_BIN", enginePath, 1)

        // Stock common SMD starter kits in PartsBinStore? Avoid mutating user's real ~/Library PartsBin —
        // PartsBinStore.shared already loads cleanly; we won't mutate it.

        let store = WorkbenchStore(persistCookie: false)
        store.appearance = .apollo
        await store.bootstrap()
        defer { store.shutdown() }
        XCTAssertTrue(store.isConnected, "WorkbenchStore must connect to elab-engine")

        // Helper to render any SwiftUI view into a crisp offscreen NSWindow and save PNG
        func renderView<V: View>(_ view: V, size: CGSize, to filename: String, waitSeconds: Double = 0.9) async throws {
            let window = NSWindow(
                contentRect: NSRect(origin: NSPoint(x: -12000, y: -12000), size: size),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.appearance = NSAppearance(named: .darkAqua)
            window.isReleasedWhenClosed = false

            let root = view
                .frame(width: size.width, height: size.height)
                .preferredColorScheme(.dark)
            let hosting = NSHostingView(rootView: root)
            hosting.frame = NSRect(origin: .zero, size: size)
            window.contentView = hosting
            window.orderBack(nil)

            // Pump MainRunLoop so SwiftUI layouts, Canvas strokes, and SceneKit frames settle
            let steps = max(4, Int(waitSeconds * 10))
            for _ in 0..<steps {
                hosting.layoutSubtreeIfNeeded()
                try await Task.sleep(nanoseconds: 100_000_000)
            }

            let bounds = hosting.bounds
            let scale: CGFloat = 2.0
            let pxW = Int(bounds.width * scale)
            let pxH = Int(bounds.height * scale)

            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pxW,
                pixelsHigh: pxH,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) else {
                XCTFail("Failed to allocate bitmap rep for \(filename)")
                return
            }
            rep.size = bounds.size
            hosting.cacheDisplay(in: bounds, to: rep)

            // Composite any live Metal SCNView subviews cleanly via SCNView.snapshot()
            let scnViews = Self.findSCNViews(in: hosting)
            if !scnViews.isEmpty {
                NSGraphicsContext.saveGraphicsState()
                if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
                    NSGraphicsContext.current = ctx
                    for sv in scnViews {
                        let snap = sv.snapshot()
                        var targetRect = sv.convert(sv.bounds, to: hosting)
                        if hosting.isFlipped {
                            targetRect.origin.y = bounds.height - targetRect.maxY
                        }
                        snap.draw(in: targetRect, from: .zero, operation: .sourceOver, fraction: 1.0)
                    }
                }
                NSGraphicsContext.restoreGraphicsState()
            }

            guard let pngData = rep.representation(using: .png, properties: [:]) else {
                XCTFail("Failed to encode PNG for \(filename)")
                return
            }
            let outURL = outDir.appendingPathComponent(filename)
            try pngData.write(to: outURL)
            window.close()
            print("[DOCS-SHOT] Saved \(filename) (\(pngData.count / 1024) KB, \(pxW)x\(pxH))")
        }

        // 1. Load Full Hi-Fi Class-AB Power Amplifier & let live scope capture waveforms
        _ = await store.runCommand("example.load", params: ["id": .string("full-class-ab"), "discard_changes": .bool(true)])
        // Wait briefly for live simulation waveforms to stream into the Oscilloscope
        try await Task.sleep(nanoseconds: 1_800_000_000)
        store.setPrimaryCanvasMode(.schematic)
        store.showSidebar = true
        store.showInspector = true
        store.showInstruments = true
        store.instrumentTab = .scope
        store.fitRequestCounter += 1

        try await renderView(
            MainWorkbenchView(store: store, tabManager: nil),
            size: CGSize(width: 1440, height: 900),
            to: "schematic-studio.png",
            waitSeconds: 1.2
        )

        // 2. Physics-Guided PCB Auto-Layout (Class-AB 100/100 score!)
        _ = await store.runCommand("component.select", params: ["id": .string("")], silentError: true)
        store.selectedIDs.removeAll()
        store.setPrimaryCanvasMode(.pcb)
        store.autoOptimizePCB(strategy: .balanced)
        store.toasts.removeAll()
        store.showSidebar = true
        store.showInspector = true
        store.showInstruments = false

        try await renderView(
            MainWorkbenchView(store: store, tabManager: nil),
            size: CGSize(width: 1440, height: 900),
            to: "pcb-layout-studio.png",
            waitSeconds: 1.2
        )

        // 3. Interactive 3D Populated Board View (SceneKit)
        store.setPrimaryCanvasMode(.pcb3D)
        store.toasts.removeAll()
        store.showSidebar = false
        store.showInspector = true
        store.showInstruments = false

        try await renderView(
            MainWorkbenchView(store: store, tabManager: nil),
            size: CGSize(width: 1440, height: 900),
            to: "pcb-3d-view.png",
            waitSeconds: 1.8
        )

        // 4. Shop Drawing Studio (ASME Y14.5 Dimensioned Engineering Drawing)
        try await renderView(
            PCBShopDrawingSheet(store: store),
            size: CGSize(width: 1280, height: 840),
            to: "shop-drawing-studio.png",
            waitSeconds: 1.2
        )

        // 5. Design From Goal Wizard (25 Wizards + Live Predicted Waveform Plot)
        var ampParams = CircuitWizardParameters()
        ampParams.npnAmpSupplyV = 9.0
        ampParams.npnAmpTargetGain = 6.0
        ampParams.npnAmpInputPeakV = 0.20
        try await renderView(
            CircuitDesignWizardSheet(
                store: store,
                tabManager: nil,
                initialGoal: .npnAmplifier,
                initialParams: ampParams,
                isRetune: false
            ),
            size: CGSize(width: 980, height: 700),
            to: "design-from-goal-wizard.png",
            waitSeconds: 0.9
        )

        // 6. Interactive Breadboard Studio (555 Blinker — super clean, full-vibrancy real breadboard!)
        _ = await store.runCommand("example.load", params: ["id": .string("555-flasher"), "discard_changes": .bool(true)])
        try await Task.sleep(nanoseconds: 1_000_000_000)
        store.setPrimaryCanvasMode(.breadboard)
        store.autoBuildBreadboard()
        store.breadboardGuideMode = false
        store.toasts.removeAll()
        store.showSidebar = true
        store.showInspector = true
        store.showInstruments = false

        try await renderView(
            MainWorkbenchView(store: store, tabManager: nil),
            size: CGSize(width: 1440, height: 900),
            to: "breadboard-studio.png",
            waitSeconds: 1.2
        )
    }

    private static func findSCNViews(in view: NSView) -> [SCNView] {
        var found: [SCNView] = []
        if let sv = view as? SCNView {
            found.append(sv)
        }
        for sub in view.subviews {
            found.append(contentsOf: findSCNViews(in: sub))
        }
        return found
    }
}
