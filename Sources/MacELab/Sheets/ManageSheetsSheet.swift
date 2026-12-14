import SwiftUI

struct ManageSheetsSheet: View {
    @ObservedObject var store: WorkbenchStore
    @Environment(\.dismiss) private var dismiss

    @State private var newChildName = ""
    @State private var renameText = ""
    @State private var destinationSheetID = ""
    @State private var portName = ""
    @State private var localTerminal = ""
    @State private var otherTerminal = ""
    @State private var linkedSourceID = ""
    @State private var linkedName = ""

    private var allSheets: [SheetModel] {
        [SheetModel(id: "", name: "Main", parent: nil, template: nil)] + (store.snapshot?.sheets ?? [])
    }

    private var activeSheetID: String {
        store.snapshot?.activeSheet ?? ""
    }

    private var localTerminals: [String] {
        (store.snapshot?.components ?? [])
            .filter { ($0.sheet ?? "") == activeSheetID }
            .flatMap { c in c.terminals.map { "\(c.id).\($0)" } }
    }

    private var otherTerminals: [String] {
        (store.snapshot?.components ?? [])
            .filter { ($0.sheet ?? "") != activeSheetID }
            .flatMap { c in c.terminals.map { "\(c.id).\($0)" } }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Manage Schematic Sheets")
                        .font(.system(size: 16, weight: .bold))
                    Text("Organize large circuits across connected sheets or reuse linked copies.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Existing Sheets List
                    GroupBox("Project Sheets (\(allSheets.count))") {
                        VStack(spacing: 6) {
                            ForEach(allSheets) { sheet in
                                HStack {
                                    Image(systemName: sheet.id.isEmpty ? "house.fill" : (sheet.template != nil ? "link" : "doc.text"))
                                        .foregroundStyle(sheet.id == activeSheetID ? Color.accentColor : .secondary)
                                    Text(sheet.name)
                                        .font(.system(size: 13, weight: sheet.id == activeSheetID ? .semibold : .regular))
                                    if let tmpl = sheet.template, !tmpl.isEmpty {
                                        Text("Linked")
                                            .font(.system(size: 10, weight: .semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                                    }
                                    Spacer()
                                    if sheet.id != activeSheetID {
                                        Button("Open") {
                                            Task { await store.runCommand("sheet.open", params: ["id": .string(sheet.id)]) }
                                        }
                                        .controlSize(.small)
                                    } else {
                                        Text("Active")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                    if !sheet.id.isEmpty {
                                        Button(role: .destructive) {
                                            Task { await store.runCommand("sheet.delete", params: ["id": .string(sheet.id)]) }
                                        } label: {
                                            Image(systemName: "trash")
                                        }
                                        .buttonStyle(.borderless)
                                        .controlSize(.small)
                                    }
                                }
                                .padding(.vertical, 3)
                            }
                        }
                        .padding(6)
                    }

                    // Rename current sheet (when on a child sheet)
                    if !activeSheetID.isEmpty {
                        GroupBox("Rename Current Sheet") {
                            HStack {
                                TextField("New sheet name", text: $renameText)
                                    .textFieldStyle(.roundedBorder)
                                Button("Rename") {
                                    let trimmed = renameText.trimmingCharacters(in: .whitespaces)
                                    guard !trimmed.isEmpty else { return }
                                    Task {
                                        let ok = await store.runCommand("sheet.rename", params: [
                                            "id": .string(activeSheetID),
                                            "name": .string(trimmed)
                                        ], toastMessage: "Renamed sheet to \(trimmed)")
                                        if ok != nil { renameText = "" }
                                    }
                                }
                                .buttonStyle(.bordered)
                                .disabled(renameText.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                            .padding(6)
                        }
                    }

                    // Add Child Sheet
                    GroupBox("Add Child Sheet under Current Sheet") {
                        HStack {
                            TextField("Child sheet name (e.g. Filter)", text: $newChildName)
                                .textFieldStyle(.roundedBorder)
                            Button("Add Child Sheet") {
                                let name = newChildName.trimmingCharacters(in: .whitespaces)
                                guard !name.isEmpty else { return }
                                let id = "S\(Int.random(in: 100...9999))"
                                Task {
                                    let ok = await store.runCommand("sheet.create", params: [
                                        "id": .string(id),
                                        "name": .string(name),
                                        "parent": .string(activeSheetID)
                                    ], toastMessage: "Created sheet \(name)")
                                    if ok != nil { newChildName = "" }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(newChildName.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        .padding(6)
                    }

                    // Move Selected Parts (filter to component IDs only; sheet.move rejects wire IDs)
                    let componentIDSet = Set((store.snapshot?.components ?? []).map(\.id))
                    let movablePartIDs = store.selectedIDs.filter { componentIDSet.contains($0) }.sorted()
                    if !movablePartIDs.isEmpty {
                        GroupBox("Move Selected Parts (\(movablePartIDs.count))") {
                            HStack {
                                Picker("Destination", selection: $destinationSheetID) {
                                    ForEach(allSheets) { s in
                                        Text(s.name).tag(s.id)
                                    }
                                }
                                Button("Move Selection") {
                                    let ids = movablePartIDs
                                    Task {
                                        await store.runCommand("sheet.move", params: [
                                            "ids": .array(ids.map { .string($0) }),
                                            "sheet": .string(destinationSheetID)
                                        ], toastMessage: "Moved \(ids.count) part(s)")
                                    }
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(6)
                        }
                    }

                    // Connect Named Port Across Sheets
                    if !otherTerminals.isEmpty && !localTerminals.isEmpty {
                        GroupBox("Connect Named Port Across Sheets") {
                            VStack(spacing: 8) {
                                TextField("Port name (e.g. OUT)", text: $portName)
                                    .textFieldStyle(.roundedBorder)
                                HStack {
                                    Picker("Local terminal", selection: $localTerminal) {
                                        ForEach(localTerminals, id: \.self) { Text($0).tag($0) }
                                    }
                                    Picker("Other sheet terminal", selection: $otherTerminal) {
                                        ForEach(otherTerminals, id: \.self) { Text($0).tag($0) }
                                    }
                                }
                                HStack {
                                    Spacer()
                                    Button("Connect Port") {
                                        Task {
                                            let ok = await store.runCommand("sheet.port.connect", params: [
                                                "name": .string(portName.trimmingCharacters(in: .whitespaces)),
                                                "from": .string(localTerminal),
                                                "to": .string(otherTerminal)
                                            ], toastMessage: "Connected port \(portName)")
                                            if ok != nil { portName = "" }
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(portName.trimmingCharacters(in: .whitespaces).isEmpty)
                                }
                            }
                            .padding(6)
                        }
                    }

                    // Linked Sheet Reuse
                    let leafSheets = (store.snapshot?.sheets ?? []).filter { ($0.template ?? "").isEmpty }
                    if !leafSheets.isEmpty {
                        GroupBox("Reuse Sheet (Linked Copies)") {
                            VStack(spacing: 8) {
                                HStack {
                                    Picker("Source sheet", selection: $linkedSourceID) {
                                        ForEach(leafSheets) { Text($0.name).tag($0.id) }
                                    }
                                    TextField("Linked copy name", text: $linkedName)
                                        .textFieldStyle(.roundedBorder)
                                    Button("Place Linked Sheet") {
                                        let id = "L\(Int.random(in: 100...9999))"
                                        Task {
                                            let ok = await store.runCommand("sheet.instance.create", params: [
                                                "id": .string(id),
                                                "name": .string(linkedName.trimmingCharacters(in: .whitespaces)),
                                                "parent": .string(activeSheetID),
                                                "template": .string(linkedSourceID)
                                            ], toastMessage: "Placed linked copy \(linkedName)")
                                            if ok != nil { linkedName = "" }
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    .disabled(linkedName.trimmingCharacters(in: .whitespaces).isEmpty || linkedSourceID.isEmpty)
                                }

                                if !activeSheetID.isEmpty {
                                    HStack {
                                        Text("Propagate layout & internal wiring from this source sheet to its linked copies:")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Button("Apply to Linked Sheets") {
                                            Task {
                                                await store.runCommand("sheet.template.apply", params: ["id": .string(activeSheetID)], toastMessage: "Updated linked copies")
                                            }
                                        }
                                        .controlSize(.small)
                                    }
                                }
                            }
                            .padding(6)
                        }
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 620, height: 540)
        .onAppear { syncPickerDefaults() }
        .onChange(of: activeSheetID) { _, _ in syncPickerDefaults() }
        .onChange(of: store.snapshot?.sheets?.count ?? 0) { _, _ in syncPickerDefaults() }
    }

    private func syncPickerDefaults() {
        if !allSheets.contains(where: { $0.id == destinationSheetID }) {
            destinationSheetID = allSheets.first?.id ?? ""
        }
        if !localTerminals.contains(localTerminal) {
            localTerminal = localTerminals.first ?? ""
        }
        if !otherTerminals.contains(otherTerminal) {
            otherTerminal = otherTerminals.first ?? ""
        }
        let leaves = (store.snapshot?.sheets ?? []).filter { ($0.template ?? "").isEmpty }
        if !leaves.contains(where: { $0.id == linkedSourceID }) {
            linkedSourceID = leaves.first?.id ?? ""
        }
    }
}
