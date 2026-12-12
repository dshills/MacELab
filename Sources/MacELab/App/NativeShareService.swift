import AppKit
import Foundation

/// Native macOS NSSharingServicePicker presenter for sharing schematic PNGs, PDFs,
/// `.elab` circuits, and Offline HTML Replays via AirDrop, Mail, Messages, Preview, etc.
@MainActor
enum NativeShareService {
    /// Stages raw bytes to a clean temporary file URL ready for NSSharingServicePicker.
    static func stageFile(data: Data, suggestedFilename: String) throws -> URL {
        let safeName = suggestedFilename
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let filename = safeName.isEmpty ? "MacELab-Export" : safeName

        let shareRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacELab-Share-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: shareRoot, withIntermediateDirectories: true)
        let fileURL = shareRoot.appendingPathComponent(filename)
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }

    /// Presents the native macOS Share Sheet anchored near the top-right of the key window (or a specific anchor view).
    @discardableResult
    static func present(fileURL: URL, anchorView: NSView? = nil) -> Bool {
        guard let targetView = anchorView ?? NSApp.keyWindow?.contentView ?? NSApp.mainWindow?.contentView else {
            return false
        }
        let picker = NSSharingServicePicker(items: [fileURL])
        let rect: NSRect
        if anchorView != nil {
            rect = targetView.bounds
        } else {
            // Anchor cleanly near the Share button in the top-right Studio header bar
            let x = max(24, targetView.bounds.maxX - 180)
            let y = max(24, targetView.bounds.maxY - 46)
            rect = NSRect(x: x, y: y, width: 28, height: 24)
        }
        picker.show(relativeTo: rect, of: targetView, preferredEdge: .minY)
        return true
    }
}
