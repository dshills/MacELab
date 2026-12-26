import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Smart Bill of Materials (BOM) & SMD Manufacturing Export sheet.
/// Groups physical parts with assigned real SMD MPNs, LCSC codes, live My Parts Bin stock vs. shortage,
/// estimated build cost, and exports Full BOM CSV, Need-to-Order Shopping CSV, JLCPCB BOM & Pick-and-Place CPL,
/// Markdown, 1:1 Print PDF, and Gerber ZIP.
struct SmartBOMSheet: View {
    @ObservedObject var store: WorkbenchStore
    @ObservedObject private var binStore = PartsBinStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var isAssigning = false

    private var rows: [SmartBOMRow] {
        SmartBOMGenerator.rows(
            from: store.snapshot,
            pcb: store.pcbLayout,
            assignedRealParts: store.assignedRealParts,
            allParts: binStore.allParts,
            binEntries: binStore.binEntries
        )
    }

    var body: some View {
        let bomRows = rows
        let totalParts = bomRows.reduce(0) { $0 + $1.quantity }
        let assignedPartCount = bomRows.filter { $0.realPartID != nil }.reduce(0) { $0 + $1.quantity }
        let totalShortageUnits = bomRows.reduce(0) { $0 + $1.shortageCount }
        let estimatedBuildCostUSD = bomRows.reduce(0.0) { $0 + ($1.extendedCostUSD ?? 0) }
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Smart Bill of Materials & SMD Manufacturing")
                        .font(.system(size: 16, weight: .bold))
                    Text("\(totalParts) physical part\(totalParts == 1 ? "" : "s") across \(bomRows.count) line item\(bomRows.count == 1 ? "" : "s") · \(assignedPartCount) real MPNs assigned · Ratings verified against live simulation")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    guard !isAssigning else { return }
                    isAssigning = true
                    Task {
                        defer { isAssigning = false }
                        _ = await store.autoAssignRealParts(preferSMD: true, binStore: binStore)
                    }
                } label: {
                    Label(isAssigning ? "Assigning…" : "Auto-Assign SMD Parts", systemImage: "wand.and.stars")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isAssigning)

                Button {
                    let rec = binStore.consumePartsForBuild(rows: bomRows, boardCount: 1, projectTitle: store.documentTitle)
                    if rec.totalUnitsDeducted > 0 {
                        store.notify("Deducted \(rec.totalUnitsDeducted) pcs from My Parts Bin for 1× \(store.documentTitle)")
                    } else {
                        store.notify("No stocked real parts in My Bin to deduct — assign SMD parts first", isError: true)
                    }
                } label: {
                    Label("Build 1 Board (−Bin)", systemImage: "minus.rectangle.fill")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(assignedPartCount == 0)
                .help("Deduct the parts used to solder 1 physical board from My Parts Bin (undoable)")

                if let last = binStore.lastBuildDeduction {
                    Button {
                        if binStore.undoLastBuildDeduction() {
                            store.notify("Restored deducted parts from “\(last.projectTitle)” back into My Parts Bin")
                        }
                    } label: {
                        Label("Undo Build", systemImage: "arrow.uturn.backward")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Restore \(last.totalUnitsDeducted) pcs deducted for “\(last.projectTitle)”")
                }

                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            // Summary cards
            HStack(spacing: 10) {
                summaryChip(title: "Board Size", value: "\(Int(store.pcbLayout.widthMM)) × \(Int(store.pcbLayout.heightMM)) mm")
                summaryChip(title: "Copper Stackup", value: "\(store.pcbLayout.stackup.shortLabel)")
                summaryChip(
                    title: "Parts Bin Coverage",
                    value: totalShortageUnits == 0 && assignedPartCount > 0
                        ? "All In Bin ✓"
                        : "\(max(0, totalParts - totalShortageUnits))/\(totalParts) in bin · \(totalShortageUnits) short"
                )
                summaryChip(
                    title: "Est. Parts Cost",
                    value: estimatedBuildCostUSD > 0 ? String(format: "$%.2f", estimatedBuildCostUSD) : "Assign parts"
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            // BOM Table
            List {
                Section {
                    ForEach(bomRows) { row in
                        HStack(alignment: .top, spacing: 12) {
                            Text("\(row.quantity)×")
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 34, alignment: .trailing)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 7) {
                                    Text(row.mpn ?? row.partName)
                                        .font(.system(size: 13, weight: .semibold, design: row.mpn != nil ? .monospaced : .default))
                                    Text(row.valueDisplay)
                                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                                    if let pkg = row.packageCode {
                                        Text(pkg)
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(Color.purple.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                                            .foregroundStyle(Color.purple)
                                    }
                                    if let lcsc = row.lcscCode {
                                        Text(lcsc)
                                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(row.designators.joined(separator: ", "))
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                HStack(spacing: 8) {
                                    Text(row.manufacturer ?? row.footprintName)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                    Text("·").foregroundStyle(.tertiary)
                                    Text(row.recommendedRating)
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                        .foregroundStyle((row.peakPowerW ?? 0) > 0.25 ? .orange : .secondary)
                                    if let loc = row.binLocation, !loc.isEmpty {
                                        Text("·").foregroundStyle(.tertiary)
                                        Text("Bin: \(loc)")
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(.green)
                                    }
                                }
                                if !row.notes.isEmpty {
                                    Text(row.notes)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()

                            // Right: Bin Stock Status & Extended Cost
                            VStack(alignment: .trailing, spacing: 3) {
                                if let inBin = row.quantityInBin {
                                    if row.shortageCount == 0 {
                                        Text("In Bin: \(inBin)")
                                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(Color.green.opacity(0.16), in: Capsule())
                                            .foregroundStyle(Color.green)
                                    } else {
                                        Text("Need \(row.shortageCount) (Bin: \(inBin))")
                                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.18), in: Capsule())
                                            .foregroundStyle(Color.orange)
                                    }
                                } else {
                                    Text("Generic")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.tertiary)
                                }

                                if let ext = row.extendedCostUSD {
                                    Text(String(format: "$%.2f", ext))
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .listStyle(.inset)

            Divider()

            // Export Actions Footer
            HStack(spacing: 7) {
                Button {
                    saveTextFile(
                        content: SmartBOMGenerator.needToOrderCSV(rows: bomRows),
                        defaultName: "\(store.documentTitle)-OrderList.csv",
                        ext: "csv"
                    )
                } label: {
                    Label("Order List CSV…", systemImage: "cart.fill")
                }
                .buttonStyle(.bordered)
                .disabled(totalShortageUnits == 0)
                .help("Export only parts missing or short in My Parts Bin")

                Menu {
                    Button {
                        saveTextFile(
                            content: SmartBOMGenerator.jlcpcbBOMCSV(rows: bomRows),
                            defaultName: "\(store.documentTitle)-JLCPCB-BOM.csv",
                            ext: "csv"
                        )
                    } label: {
                        Label("JLCPCB SMT BOM CSV…", systemImage: "list.bullet.rectangle")
                    }
                    Button {
                        saveTextFile(
                            content: SmartBOMGenerator.jlcpcbCPLCSV(pcb: store.pcbLayout, snapshot: store.snapshot),
                            defaultName: "\(store.documentTitle)-JLCPCB-CPL.csv",
                            ext: "csv"
                        )
                    } label: {
                        Label("JLCPCB Pick-and-Place CPL CSV…", systemImage: "scope")
                    }
                    Divider()
                    Button {
                        saveTextFile(
                            content: SmartBOMGenerator.csv(rows: bomRows),
                            defaultName: "\(store.documentTitle)-Full-BOM.csv",
                            ext: "csv"
                        )
                    } label: {
                        Label("Full BOM CSV…", systemImage: "tablecells")
                    }
                    Button {
                        saveTextFile(
                            content: SmartBOMGenerator.markdown(title: store.documentTitle, rows: bomRows),
                            defaultName: "\(store.documentTitle)-BOM.md",
                            ext: "md"
                        )
                    } label: {
                        Label("Markdown BOM…", systemImage: "doc.plaintext")
                    }
                } label: {
                    Label("JLCPCB / BOM CSV", systemImage: "square.and.arrow.down")
                }
                .menuStyle(.borderedButton)
                .fixedSize()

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
                    Label("Export Gerber ZIP…", systemImage: "archivebox.fill")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(14)
        }
        .frame(width: 840, height: 600)
        .onAppear {
            store.syncPhysicalLayoutsIfNeeded()
        }
    }

    private func summaryChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    private func saveTextFile(content: String, defaultName: String, ext: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = defaultName
        panel.allowedContentTypes = [ext == "csv" ? .commaSeparatedText : .plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
            store.notify("Exported \(url.lastPathComponent)")
        } catch {
            store.notify("Failed to export BOM: \(error.localizedDescription)", isError: true)
        }
    }
}
