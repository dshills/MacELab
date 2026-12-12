import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Smart Bill of Materials (BOM) & Manufacturing Export sheet.
/// Groups physical parts, shows resistor IEC color bands, recommends wattage ratings
/// from live ELab simulation power dissipation, and exports CSV, Markdown, Gerber ZIP, and 1:1 PDF.
struct SmartBOMSheet: View {
    @ObservedObject var store: WorkbenchStore
    @Environment(\.dismiss) private var dismiss

    private var rows: [SmartBOMRow] {
        SmartBOMGenerator.rows(from: store.snapshot, pcb: store.pcbLayout)
    }

    private var totalParts: Int {
        rows.reduce(0) { $0 + $1.quantity }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Smart Bill of Materials & Manufacturing")
                        .font(.system(size: 16, weight: .bold))
                    Text("\(totalParts) physical part\(totalParts == 1 ? "" : "s") across \(rows.count) line item\(rows.count == 1 ? "" : "s") · Ratings verified against live simulation")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            // Summary cards
            HStack(spacing: 10) {
                summaryChip(title: "Board Size", value: "\(Int(store.pcbLayout.widthMM)) × \(Int(store.pcbLayout.heightMM)) mm")
                summaryChip(title: "Copper Layers", value: "2-Layer (F.Cu / B.Cu)")
                summaryChip(title: "Traces & Vias", value: "\(store.pcbLayout.traces.count) traces · \(store.pcbLayout.vias.count) vias")
                summaryChip(title: "Solder Mask", value: store.pcbLayout.solderMask.rawValue)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            // BOM Table
            List {
                Section {
                    ForEach(rows) { row in
                        HStack(alignment: .top, spacing: 12) {
                            Text("\(row.quantity)×")
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 34, alignment: .trailing)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text(row.partName)
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(row.valueDisplay)
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                                    Text(row.designators.joined(separator: ", "))
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                HStack(spacing: 10) {
                                    Text(row.footprintName)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                    Text("·")
                                        .foregroundStyle(.tertiary)
                                    Text(row.recommendedRating)
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                        .foregroundStyle((row.peakPowerW ?? 0) > 0.25 ? .orange : .secondary)
                                }
                                if !row.notes.isEmpty {
                                    Text(row.notes)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .listStyle(.inset)

            Divider()

            // Export Actions Footer
            HStack(spacing: 8) {
                Button {
                    saveTextFile(
                        content: SmartBOMGenerator.csv(rows: rows),
                        defaultName: "\(store.documentTitle)-BOM.csv",
                        ext: "csv"
                    )
                } label: {
                    Label("Export CSV…", systemImage: "tablecells")
                }
                .buttonStyle(.bordered)

                Button {
                    saveTextFile(
                        content: SmartBOMGenerator.markdown(title: store.documentTitle, rows: rows),
                        defaultName: "\(store.documentTitle)-BOM.md",
                        ext: "md"
                    )
                } label: {
                    Label("Export Markdown…", systemImage: "doc.plaintext")
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    store.exportTrueScaleLayoutPDF()
                } label: {
                    Label("1:1 Print PDF…", systemImage: "printer")
                }
                .buttonStyle(.bordered)

                Button {
                    store.shareGerberZip()
                } label: {
                    Label("Share Fab ZIP…", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)

                Button {
                    store.exportGerberZip()
                } label: {
                    Label("Export Gerber + Drill (.zip)…", systemImage: "shippingbox.fill")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(14)
        }
        .frame(width: 780, height: 540)
    }

    private func summaryChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
    }

    private func saveTextFile(content: String, defaultName: String, ext: String) {
        let panel = NSSavePanel()
        panel.title = "Save \(ext.uppercased())"
        panel.nameFieldStringValue = defaultName
        if let ut = UTType(filenameExtension: ext) {
            panel.allowedContentTypes = [ut]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(content.utf8).write(to: url, options: .atomic)
            store.notify("Saved \(url.lastPathComponent)")
        } catch {
            store.notify(error.localizedDescription, isError: true)
        }
    }
}
