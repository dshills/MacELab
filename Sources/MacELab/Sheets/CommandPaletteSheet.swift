import SwiftUI

/// Spotlight-style Command Palette indexing all 242 ELab backend commands with
/// schema-driven native SwiftUI parameter forms + optional JSON editor.
struct CommandPaletteSheet: View {
    @ObservedObject var store: WorkbenchStore
    let initialCommandID: String?
    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""
    @State private var selectedCommandID: String?
    @State private var fieldValues: [String: String] = [:]
    @State private var boolValues: [String: Bool] = [:]
    @State private var useRawJSON = false
    @State private var rawJSONText = "{}"
    @State private var lastOutput: String?

    private var commands: [CapabilitySpec] {
        let all = store.catalog?.commands ?? []
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return all }
        return all.filter { cmd in
            cmd.id.lowercased().contains(q) ||
            (cmd.summary?.lowercased().contains(q) ?? false) ||
            (cmd.description?.lowercased().contains(q) ?? false)
        }
    }

    private var selectedCommand: CapabilitySpec? {
        guard let id = selectedCommandID else { return nil }
        return store.catalog?.commands.first(where: { $0.id == id })
    }

    private struct SchemaField: Identifiable {
        let id: String
        let name: String
        let type: String
        let description: String?
        let enumOptions: [String]?
        let required: Bool
    }

    private func resolveRef(_ obj: [String: JSONValue]) -> [String: JSONValue] {
        var cur = obj
        var depth = 0
        while let ref = cur["$ref"]?.stringValue, depth < 6 {
            depth += 1
            let direct = store.catalog?.schemas?[ref]?.objectValue
            let stripped = ref.replacingOccurrences(of: "#/$defs/", with: "")
                .replacingOccurrences(of: "#/definitions/", with: "")
            guard let target = direct ?? store.catalog?.schemas?[stripped]?.objectValue else { break }
            // Preserve outer description if target has none
            var merged = target
            if merged["description"] == nil, let desc = cur["description"] {
                merged["description"] = desc
            }
            cur = merged
        }
        // Unwrap nullable anyOf/oneOf (including numeric/string const variants)
        if cur["type"] == nil, let variants = (cur["anyOf"] ?? cur["oneOf"])?.arrayValue {
            var constStrings: [String] = []
            var firstNonNull: [String: JSONValue]?
            for variant in variants {
                guard let vObj = variant.objectValue else { continue }
                let resolved = resolveRef(vObj)
                if resolved["type"]?.stringValue == "null" { continue }
                if let c = resolved["const"] {
                    switch c {
                    case .string(let s) where !s.isEmpty: constStrings.append(s)
                    case .int(let i): constStrings.append("\(i)")
                    case .number(let d) where d.isFinite: constStrings.append(String(format: "%g", locale: Locale(identifier: "en_US_POSIX"), d))
                    default: break
                    }
                    if firstNonNull == nil {
                        var synthetic = resolved
                        switch c {
                        case .int: synthetic["type"] = .string("integer")
                        case .number: synthetic["type"] = .string("number")
                        case .bool: synthetic["type"] = .string("boolean")
                        default: synthetic["type"] = .string("string")
                        }
                        firstNonNull = synthetic
                    }
                } else if firstNonNull == nil {
                    firstNonNull = resolved
                }
            }
            if var merged = firstNonNull {
                if merged["enum"] == nil && !constStrings.isEmpty {
                    merged["enum"] = .array(constStrings.map { .string($0) })
                }
                if merged["description"] == nil, let desc = cur["description"] {
                    merged["description"] = desc
                }
                return merged
            }
        }
        return cur
    }

    private func fields(for command: CapabilitySpec) -> [SchemaField] {
        guard let schema = resolvedSchema(for: command),
              let props = schema["properties"]?.objectValue else { return [] }
        let reqSet = Set((schema["required"]?.arrayValue ?? []).compactMap(\.stringValue))
        return props.keys.sorted().map { key in
            let rawProp = props[key]?.objectValue ?? [:]
            let prop = resolveRef(rawProp)
            let typeStr = prop["type"]?.stringValue ?? "string"
            let desc = rawProp["description"]?.stringValue ?? prop["description"]?.stringValue
            let rawEnums = prop["enum"]?.arrayValue?.compactMap { v -> String? in
                switch v {
                case .string(let s): return s.isEmpty ? nil : s
                case .int(let i): return "\(i)"
                case .number(let d) where d.isFinite: return String(format: "%g", locale: Locale(identifier: "en_US_POSIX"), d)
                default: return nil
                }
            }
            let enums = (rawEnums?.isEmpty == false) ? rawEnums : nil
            return SchemaField(
                id: key,
                name: key,
                type: typeStr,
                description: desc,
                enumOptions: enums,
                required: reqSet.contains(key)
            )
        }
    }

    private func resolvedSchema(for command: CapabilitySpec) -> [String: JSONValue]? {
        let raw = command.inputSchema ?? command.paramsSchema ?? command.params
        guard let obj = raw?.objectValue else { return nil }
        return resolveRef(obj)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Search header
            HStack(spacing: 10) {
                Image(systemName: "command")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                TextField("Search all \(store.catalog?.commands.count ?? 242) ELab commands…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(14)

            Divider()

            HSplitView {
                // Command List
                List(commands, selection: $selectedCommandID) { cmd in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cmd.id)
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        if let summary = cmd.summary ?? cmd.description, !summary.isEmpty {
                            Text(summary)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .padding(.vertical, 3)
                    .tag(cmd.id)
                }
                .listStyle(.inset)
                .frame(minWidth: 260, idealWidth: 300)

                // Parameter Form & Execution Pane
                VStack(alignment: .leading, spacing: 12) {
                    if let cmd = selectedCommand {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(cmd.id)
                                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                                Spacer()
                                Toggle("Raw JSON", isOn: $useRawJSON)
                                    .toggleStyle(.switch)
                                    .controlSize(.mini)
                            }
                            if let desc = cmd.summary ?? cmd.description {
                                Text(desc)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Divider()

                        if useRawJSON {
                            TextEditor(text: $rawJSONText)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(minHeight: 180)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
                        } else {
                            let schemaFields = fields(for: cmd)
                            if schemaFields.isEmpty {
                                Text("This command takes no parameters. Click Run Command below.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .padding(.vertical, 12)
                            } else {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 10) {
                                        ForEach(schemaFields) { field in
                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack(spacing: 4) {
                                                    Text(field.name.replacingOccurrences(of: "_", with: " ").capitalized)
                                                        .font(.system(size: 12, weight: .semibold))
                                                    if field.required {
                                                        Text("*").foregroundStyle(.red)
                                                    }
                                                    Spacer()
                                                    Text(field.type)
                                                        .font(.system(size: 10, design: .monospaced))
                                                        .foregroundStyle(.tertiary)
                                                }

                                                if field.type == "boolean" {
                                                    Toggle("Enabled", isOn: Binding(
                                                        get: { boolValues[field.name] ?? false },
                                                        set: { boolValues[field.name] = $0 }
                                                    ))
                                                    .toggleStyle(.switch)
                                                    .controlSize(.small)
                                                } else if let options = field.enumOptions, !options.isEmpty {
                                                    Picker(field.name, selection: Binding(
                                                        get: { fieldValues[field.name] ?? (field.required ? (options.first ?? "") : "") },
                                                        set: { fieldValues[field.name] = $0 }
                                                    )) {
                                                        if !field.required {
                                                            Text("(Default)").tag("")
                                                        }
                                                        ForEach(options, id: \.self) { Text($0).tag($0) }
                                                    }
                                                    .labelsHidden()
                                                } else {
                                                    TextField(field.description ?? field.name, text: Binding(
                                                        get: { fieldValues[field.name] ?? "" },
                                                        set: { fieldValues[field.name] = $0 }
                                                    ))
                                                    .textFieldStyle(.roundedBorder)
                                                    .font(.system(size: 12, design: .monospaced))
                                                }

                                                if let desc = field.description, !desc.isEmpty {
                                                    Text(desc)
                                                        .font(.system(size: 10.5))
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                        }
                                    }
                                    .padding(.trailing, 6)
                                }
                            }
                        }

                        if let output = lastOutput {
                            Divider()
                            ScrollView {
                                Text(output)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxHeight: 110)
                        }

                        Spacer(minLength: 0)

                        HStack {
                            Spacer()
                            Button("Run Command") {
                                execute(cmd)
                            }
                            .buttonStyle(.borderedProminent)
                            .keyboardShortcut(.return, modifiers: .command)
                        }
                    } else {
                        Spacer()
                        HStack {
                            Spacer()
                            Text("Select any command on the left to inspect its parameters and run it.")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        Spacer()
                    }
                }
                .padding(16)
                .frame(minWidth: 360)
            }
        }
        .frame(width: 780, height: 540)
        .onAppear {
            if let initial = initialCommandID {
                selectedCommandID = initial
                prefillFields(for: initial)
            } else {
                selectedCommandID = commands.first?.id
            }
        }
        .onChange(of: selectedCommandID) { _, newID in
            if let newID { prefillFields(for: newID) }
        }
    }

    private func prefillFields(for commandID: String) {
        fieldValues = [:]
        boolValues = [:]
        lastOutput = nil
        if let selected = store.snapshot?.selected, !selected.isEmpty {
            fieldValues["id"] = selected
            fieldValues["component_id"] = selected
        }
        if let recID = store.snapshot?.recording?.id, !recID.isEmpty, commandID.hasPrefix("recording.") {
            fieldValues["id"] = recID
        }
        let cmd = commands.first(where: { $0.id == commandID }) ?? store.catalog?.commands.first(where: { $0.id == commandID })
        let schemaProps = cmd.flatMap { resolvedSchema(for: $0)?["properties"]?.objectValue } ?? [:]
        var jsonPrefill: [String: String] = [:]
        if schemaProps["id"] != nil, let idVal = fieldValues["id"], !idVal.isEmpty {
            jsonPrefill["id"] = idVal
        } else if schemaProps["component_id"] != nil, let cidVal = fieldValues["component_id"], !cidVal.isEmpty {
            jsonPrefill["component_id"] = cidVal
        }
        if jsonPrefill.isEmpty {
            rawJSONText = "{}"
        } else {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? enc.encode(jsonPrefill), let str = String(data: data, encoding: .utf8) {
                rawJSONText = str
            } else {
                rawJSONText = "{}"
            }
        }
    }

    private func execute(_ cmd: CapabilitySpec) {
        var params: [String: JSONValue] = [:]
        if useRawJSON {
            if let data = rawJSONText.data(using: .utf8),
               let obj = try? JSONDecoder().decode([String: JSONValue].self, from: data) {
                params = obj
            } else {
                store.notify("Invalid JSON parameters", isError: true)
                return
            }
        } else {
            for field in fields(for: cmd) {
                if field.type == "boolean" {
                    if let b = boolValues[field.name] {
                        params[field.name] = .bool(b)
                    } else if field.required {
                        params[field.name] = .bool(false)
                    }
                } else {
                    let fallback = field.required ? (field.enumOptions?.first ?? "") : ""
                    let raw = (fieldValues[field.name] ?? fallback).trimmingCharacters(in: .whitespacesAndNewlines)
                    if raw.isEmpty { continue }
                    if field.type == "integer", let iv = Int(raw) {
                        params[field.name] = .int(iv)
                    } else if field.type == "number" {
                        guard let dv = Double(raw), dv.isFinite else {
                            store.notify("Invalid number for \(field.name)", isError: true)
                            return
                        }
                        params[field.name] = .number(dv)
                    } else if (field.type == "array" || field.type == "object"),
                              let data = raw.data(using: .utf8),
                              let parsed = try? JSONDecoder().decode(JSONValue.self, from: data) {
                        params[field.name] = parsed
                    } else {
                        params[field.name] = .string(raw)
                    }
                }
            }
        }

        Task {
            if let reply = await store.runCommand(cmd.id, params: params, toastMessage: "Ran \(cmd.id)") {
                if let res = reply.result {
                    lastOutput = String(res.prettyPrinted.prefix(1500))
                } else {
                    lastOutput = "Completed successfully."
                }
            }
        }
    }
}
