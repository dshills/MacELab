import AppKit
import Foundation

/// Native macOS NSSharingServicePicker presenter for sharing schematic PNGs, PDFs,
/// `.elab` circuits, and Offline HTML Replays via AirDrop, Mail, Messages, Preview, etc.
@MainActor
enum NativeShareService {
    /// Stages raw bytes to a clean temporary file URL ready for NSSharingServicePicker.
    static func stageFile(data: Data, suggestedFilename: String) throws -> URL {
        let fm = FileManager.default
        // Prune stale MacELab-Share-* staging folders older than 24h
        if let entries = try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles) {
            let cutoff = Date().addingTimeInterval(-86_400)
            for dir in entries where dir.lastPathComponent.hasPrefix("MacELab-Share-") {
                if let mtime = (try? dir.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, mtime < cutoff {
                    try? fm.removeItem(at: dir)
                }
            }
        }

        var safeName = suggestedFilename
            .unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F }
            .map(String.init).joined()
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while safeName.hasPrefix(".") { safeName.removeFirst() }
        if safeName.isEmpty || safeName == "." || safeName == ".." {
            safeName = "MacELab-Export"
        }
        // Truncate to <= 200 UTF-8 bytes while preserving a bounded extension and preventing dotfiles
        if safeName.utf8.count > 200 {
            var ext = (safeName as NSString).pathExtension
            var base = (safeName as NSString).deletingPathExtension
            while ext.utf8.count > 16 && !ext.isEmpty { ext.removeLast() }
            if base.isEmpty { base = "MacELab-Export" }
            let extReserve = ext.isEmpty ? 0 : ext.utf8.count + 1
            let budget = max(16, 200 - extReserve)
            while base.utf8.count > budget && !base.isEmpty { base.removeLast() }
            while base.hasPrefix(".") { base.removeFirst() }
            if base.isEmpty { base = "MacELab-Export" }
            safeName = ext.isEmpty ? base : "\(base).\(ext)"
        }

        let shareRoot = fm.temporaryDirectory
            .appendingPathComponent("MacELab-Share-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: shareRoot, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fileURL = shareRoot.appendingPathComponent(safeName)
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }

    /// Presents the native macOS Share Sheet anchored near the top-right of the key window (or a specific anchor view).
    @discardableResult
    static func present(fileURL: URL, anchorView: NSView? = nil) -> Bool {
        guard let targetView = anchorView ?? NSApp.keyWindow?.contentView ?? NSApp.mainWindow?.contentView,
              targetView.window != nil else {
            return false
        }
        let picker = NSSharingServicePicker(items: [fileURL])
        let rect: NSRect
        if anchorView != nil {
            rect = targetView.bounds
        } else {
            // Anchor cleanly near the Share button in the top-right Studio header bar (handles flipped & unflipped views)
            let x = max(24, targetView.bounds.maxX - 180)
            let y = targetView.isFlipped ? min(46, targetView.bounds.maxY) : max(24, targetView.bounds.maxY - 46)
            rect = NSRect(x: x, y: y, width: 28, height: 24)
        }
        picker.show(relativeTo: rect, of: targetView, preferredEdge: .minY)
        return true
    }
}
