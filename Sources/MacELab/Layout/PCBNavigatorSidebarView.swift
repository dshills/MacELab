import SwiftUI

/// Mode-aware Left Sidebar for PCB & 3D Studio modes:
/// Searchable Parts/Footprints list, Netlist navigator with live highlighting, and Subsystem Rooms + Power Zones.
struct PCBNavigatorSidebarView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    enum SectionTab: String, CaseIterable, Identifiable {
        case parts = "Parts"
        case nets = "Nets"
        case rooms = "Rooms"
        var id: String { rawValue }
    }

    enum PartFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case front = "Front"
        case back = "Back"
        case smd = "SMD"
        case tht = "THT"
        case hot = "Hot"
        var id: String { rawValue }
    }

    @State private var section: SectionTab = .parts
    @State private var partFilter: PartFilter = .all
    @State private var searchText = ""

    private var netInfo: PhysicalNetInfo { store.pcbAnalysis.netInfo }
    private var physicsReport: PCBPhysicsReport { store.pcbAnalysis.physicsReport }

    private var ratsnestByNet: [String: Int] {
        var counts: [String: Int] = [:]
        for line in store.pcbAnalysis.ratsnest {
            counts[line.netID, default: 0] += 1
        }
        return counts
    }

    private var traceLengthByNet: [String: Double] {
        var lengths: [String: Double] = [:]
        for tr in store.pcbLayout.traces {
            lengths[tr.netID, default: 0] += tr.lengthMM
        }
        return lengths
    }

    private var componentsByID: [String: ComponentModel] {
        Dictionary(uniqueKeysWithValues: (store.snapshot?.components ?? []).map { ($0.id, $0) })
    }

    var body: some View {
        let report = physicsReport
        let info = netInfo
        let compsMap = componentsByID

        VStack(spacing: 0) {
            // Header + Board Summary
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(store.canvasMode == .pcb3D ? "3D Board Explorer" : "PCB Navigator")
                        .font(.system(size: 13, weight: .bold))
                    Spacer()
                    Text("\(store.pcbLayout.stackup.badgeLabel) · \(store.pcbLayout.placements.count)p")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(palette.accentSoft, in: Capsule())
                }

                // Segmented Navigator Mode (solid-accent Studio bar)
                HStack(spacing: 2) {
                    ForEach(SectionTab.allCases) { tab in
                        let active = section == tab
                        Button {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                section = tab
                            }
                        } label: {
                            Text(tab.rawValue)
                                .font(.system(size: 11, weight: active ? .semibold : .medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4.5)
                                .background(
                                    active ? AnyShapeStyle(palette.accent) : AnyShapeStyle(Color.clear),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .foregroundStyle(active ? palette.onAccent : Color.primary.opacity(0.75))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2.5)
                .background(palette.fieldBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))

                // Search bar
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField("Search \(section.rawValue.lowercased())…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))

                if section == .parts {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(PartFilter.allCases) { filter in
                                let active = partFilter == filter
                                Button {
                                    partFilter = filter
                                } label: {
                                    Text(filter.rawValue)
                                        .font(.system(size: 10, weight: active ? .semibold : .medium))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2.5)
                                        .background(active ? palette.accentSoft : palette.surfaceSubtle, in: Capsule())
                                        .foregroundStyle(active ? palette.accent : .secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(10)

            Rectangle().fill(palette.borderSubtle).frame(height: 1)

            // Active Section List
            ScrollView {
                LazyVStack(spacing: 4) {
                    switch section {
                    case .parts:
                        partsListContent(compsMap: compsMap, report: report)
                    case .nets:
                        netsListContent(info: info, report: report)
                    case .rooms:
                        roomsListContent(report: report)
                    }
                }
                .padding(8)
            }

            Rectangle().fill(palette.borderSubtle).frame(height: 1)

            // Consistent Explore Examples Footer
            VStack(spacing: 6) {
                Button {
                    store.activeModal = .examples
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "sparkles.rectangle.stack")
                            .font(.system(size: 14))
                            .foregroundStyle(palette.accent)
                            .frame(width: 26, height: 26)
                            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 6.5))

                        VStack(alignment: .leading, spacing: 1) {
                            Text("Explore Examples")
                                .font(.system(size: 12, weight: .semibold))
                            Text("\(store.totalExampleCount) circuits (2L / 4L / 6L)")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(8)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(8)
        }
        .background(palette.sidebarBackground)
    }

    // MARK: - Parts Tab

    @ViewBuilder
    private func partsListContent(compsMap: [String: ComponentModel], report: PCBPhysicsReport) -> some View {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = store.pcbLayout.placements.filter { pl in
            let comp = compsMap[pl.componentID]
            let thermal = report.thermalEstimates[pl.componentID]
            let matchesFilter: Bool = {
                switch partFilter {
                case .all:   return true
                case .front: return pl.side == .front
                case .back:  return pl.side == .back
                case .smd:   return pl.footprintStyle == .smd
                case .tht:   return pl.footprintStyle == .tht
                case .hot:   return (thermal?.estimatedTempC ?? 25) >= 40.0
                }
            }()
            guard matchesFilter else { return false }
            if q.isEmpty { return true }
            let kind = comp?.kind.lowercased() ?? ""
            let fpName = comp.map { PhysicalFootprintLibrary.footprint(for: $0, placement: pl).name.lowercased() } ?? ""
            return pl.componentID.lowercased().contains(q) || kind.contains(q) || fpName.contains(q)
        }

        if filtered.isEmpty {
            emptyLabel("No footprints match “\(searchText.isEmpty ? partFilter.rawValue : searchText)”")
        } else {
            ForEach(filtered) { pl in
                let comp = compsMap[pl.componentID]
                let fp = comp.map { PhysicalFootprintLibrary.footprint(for: $0, placement: pl) }
                let thermal = report.thermalEstimates[pl.componentID]
                let isSelected = store.snapshot?.selected == pl.componentID

                Button {
                    store.focusPCBPart(pl.componentID)
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(pl.componentID)
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(isSelected ? palette.accent : .primary)
                                if let v = comp?.value, let u = comp?.unit {
                                    Text(EngineeringFormat.value(v, unit: u))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Text(fp?.name ?? comp?.kind ?? "Part")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        HStack(spacing: 4) {
                            if let temp = thermal?.estimatedTempC, temp >= 40 {
                                Text("\(Int(temp.rounded()))°")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1.5)
                                    .background((temp >= 58 ? palette.danger : palette.warning).opacity(0.18), in: Capsule())
                                    .foregroundStyle(temp >= 58 ? palette.danger : palette.warning)
                            }

                            Text(pl.side == .front ? "F" : "B")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .frame(width: 16, height: 16)
                                .background(
                                    (pl.side == .front ? Color(red: 0.92, green: 0.30, blue: 0.28) : Color(red: 0.28, green: 0.62, blue: 0.98)).opacity(0.20),
                                    in: RoundedRectangle(cornerRadius: 4)
                                )
                                .foregroundStyle(pl.side == .front ? Color(red: 0.92, green: 0.30, blue: 0.28) : Color(red: 0.28, green: 0.62, blue: 0.98))

                            Text(pl.footprintStyle == .smd ? "SMD" : "THT")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1.5)
                                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 4))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(isSelected ? palette.accentSoft : palette.surfaceElevated.opacity(0.65), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(isSelected ? palette.accent : palette.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Focus on PCB") { store.focusPCBPart(pl.componentID) }
                    Button("Rotate 90°") { store.rotatePCBPart(componentID: pl.componentID) }
                    Button(pl.side == .front ? "Flip to Back (B.Cu)" : "Flip to Front (F.Cu)") {
                        store.flipPCBSide(componentID: pl.componentID)
                    }
                    Button(pl.footprintStyle == .smd ? "Switch to Through-Hole" : "Switch to SMD") {
                        store.setPCBFootprintStyle(
                            componentID: pl.componentID,
                            style: pl.footprintStyle == .smd ? .tht : .smd
                        )
                    }
                }
            }
        }
    }

    // MARK: - Nets Tab

    @ViewBuilder
    private func netsListContent(info: PhysicalNetInfo, report: PCBPhysicsReport) -> some View {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lengths = traceLengthByNet
        let unrouted = ratsnestByNet

        let sortedNets = info.netToTerminals.keys.sorted { a, b in
            let aGnd = a == info.groundNetID
            let bGnd = b == info.groundNetID
            if aGnd != bGnd { return aGnd }
            let aSup = a == info.supplyNetID
            let bSup = b == info.supplyNetID
            if aSup != bSup { return aSup }
            let ca = info.netToTerminals[a]?.count ?? 0
            let cb = info.netToTerminals[b]?.count ?? 0
            if ca != cb { return ca > cb }
            return a < b
        }.filter { q.isEmpty || $0.lowercased().contains(q) }

        if store.highlightedNetID != nil {
            Button {
                store.highlightedNetID = nil
            } label: {
                HStack {
                    Image(systemName: "xmark.circle")
                    Text("Clear Net Highlight")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(palette.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .padding(.bottom, 4)
        }

        if sortedNets.isEmpty {
            emptyLabel("No nets match “\(searchText)”")
        } else {
            ForEach(sortedNets, id: \.self) { netID in
                let pins = info.netToTerminals[netID]?.count ?? 0
                let lenMM = lengths[netID] ?? 0
                let unroutedCnt = unrouted[netID] ?? 0
                let isHighlighted = store.highlightedNetID == netID
                let isGnd = netID == info.groundNetID
                let isPwr = netID == info.supplyNetID || report.netClasses[netID] == .powerRail || report.netClasses[netID] == .highCurrent
                let dotColor: Color = isGnd ? Color(red: 0.22, green: 0.78, blue: 0.60)
                    : (isPwr ? Color(red: 0.96, green: 0.62, blue: 0.20) : palette.accent)

                Button {
                    store.highlightedNetID = isHighlighted ? nil : netID
                } label: {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(dotColor)
                            .frame(width: 7, height: 7)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(netID)
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(isHighlighted ? palette.accent : .primary)
                                if isGnd {
                                    Text("GND")
                                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(dotColor.opacity(0.18), in: Capsule())
                                        .foregroundStyle(dotColor)
                                } else if isPwr {
                                    Text("PWR")
                                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(dotColor.opacity(0.18), in: Capsule())
                                        .foregroundStyle(dotColor)
                                }
                            }
                            Text("\(pins) pins · \(String(format: "%.1f", lenMM)) mm Cu")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 4)

                        if unroutedCnt > 0 {
                            Text("\(unroutedCnt) open")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(palette.warning.opacity(0.20), in: Capsule())
                                .foregroundStyle(palette.warning)
                        } else if let curr = info.netPeakCurrentA[netID], curr >= 0.005 {
                            Text(EngineeringFormat.value(curr, unit: "A"))
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(isHighlighted ? palette.accentSoft : palette.surfaceElevated.opacity(0.65), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(isHighlighted ? palette.accent : palette.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Rooms & Power Zones Tab

    @ViewBuilder
    private func roomsListContent(report: PCBPhysicsReport) -> some View {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rooms = store.pcbLayout.rooms.filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.domainTag.lowercased().contains(q) }
        let zones = store.pcbLayout.powerZones.filter { q.isEmpty || $0.label.lowercased().contains(q) || $0.netID.lowercased().contains(q) }

        if !rooms.isEmpty {
            sectionHeader("FUNCTIONAL ROOMS (\(rooms.count))")
            ForEach(rooms) { room in
                let color = roomColor(for: room.domainTag)
                Button {
                    store.focusPCB(at: PCBPointMM(x: room.xMM + room.widthMM * 0.5, y: room.yMM + room.heightMM * 0.5))
                } label: {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(color)
                            .frame(width: 4, height: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(room.name)
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                            Text("\(room.memberIDs.count) parts · \(Int(room.widthMM.rounded()))×\(Int(room.heightMM.rounded())) mm")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "scope")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(color.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }

        if !zones.isEmpty {
            sectionHeader("SPLIT POWER ZONES (\(zones.count))")
                .padding(.top, rooms.isEmpty ? 0 : 8)
            ForEach(zones) { zone in
                let isHl = store.highlightedNetID == zone.netID
                Button {
                    store.highlightedNetID = isHl ? nil : zone.netID
                    store.focusPCB(at: PCBPointMM(x: zone.xMM + zone.widthMM * 0.5, y: zone.yMM + zone.heightMM * 0.5))
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.square.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Color(red: 0.96, green: 0.62, blue: 0.20))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(zone.label) (\(zone.layer.rawValue))")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            Text("\(Int(zone.widthMM.rounded()))×\(Int(zone.heightMM.rounded())) mm · Net \(zone.netID)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(isHl ? palette.accentSoft : palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(isHl ? palette.accent : palette.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }

        if rooms.isEmpty && zones.isEmpty {
            emptyLabel("Compact single-zone \(report.archetype.shortLabel) board — multi-subsystem rooms activate automatically on larger circuits.")
        }
    }

    private func roomColor(for tag: String) -> Color {
        switch tag {
        case "power":   return Color(red: 0.96, green: 0.62, blue: 0.20)
        case "analog":  return Color(red: 0.34, green: 0.80, blue: 0.96)
        case "digital": return Color(red: 0.72, green: 0.48, blue: 0.98)
        case "drive":   return Color(red: 0.94, green: 0.38, blue: 0.36)
        default:        return palette.accent
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        HStack {
            Text(text)
                .font(.system(size: 10, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
    }

    private func emptyLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(18)
            .frame(maxWidth: .infinity)
    }
}
