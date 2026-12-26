import Foundation
import Combine

// MARK: - Curated Offline SMD-First Real Parts Catalog (~185 Verified Parts)

enum CuratedRealPartLibrary {
    static let catalogRevision = 1

    static let allBundledParts: [RealPartSpec] = {
        var list: [RealPartSpec] = []
        list.append(contentsOf: smdResistors())
        list.append(contentsOf: smdCapacitors())
        list.append(contentsOf: smdInductors())
        list.append(contentsOf: smdDiodesAndLEDs())
        list.append(contentsOf: smdBJTs())
        list.append(contentsOf: smdMOSFETsAndJFETs())
        list.append(contentsOf: smdOpAmpsAndAnalog())
        list.append(contentsOf: smdRegulators())
        list.append(contentsOf: smdLogicAndTimers())
        list.append(contentsOf: thtBreadboardEquivalents())
        return list
    }()

    static let partByID: [String: RealPartSpec] = {
        Dictionary(uniqueKeysWithValues: allBundledParts.map { ($0.id, $0) })
    }()

    static let starterKits: [StarterKitPreset] = {
        let r0805 = allBundledParts.filter { $0.category == .resistor && $0.packageCode == .r0805 }.map(\.id)
        let r0603 = allBundledParts.filter { $0.category == .resistor && $0.packageCode == .r0603 }.map(\.id)
        let c0805 = allBundledParts.filter { $0.category == .capacitor && $0.packageCode == .r0805 }.map(\.id)
        let smdSemis = [
            "smd-bjt-mmbt3904", "smd-bjt-mmbt3906", "smd-bjt-mmbt2222a", "smd-bjt-bc847b", "smd-bjt-bc857b",
            "smd-mos-2n7002", "smd-mos-bss138", "smd-mos-ao3400a", "smd-mos-ao3401a",
            "smd-dio-1n4148w", "smd-dio-ss14", "smd-dio-ss34", "smd-dio-s1m", "smd-dio-bzt52c5v1",
            "smd-led-0805-red", "smd-led-0805-green", "smd-led-0805-blue", "smd-led-0805-amber", "smd-led-0805-white",
            "smd-reg-ams1117-3v3", "smd-reg-ams1117-5v0",
            "smd-ic-lm358dr", "smd-ic-tl072idr", "smd-ic-ne555dr", "smd-ic-74hc595d"
        ]
        let audioPowerSMD = [
            "smd-bjt-mmbt5551", "smd-bjt-mmbt5401", "smd-bjt-mjd31c", "smd-bjt-mjd32c",
            "smd-ic-ne5532dr", "smd-ic-opa2134ua", "smd-mos-aod4184", "smd-mos-irlr2905",
            "smd-dio-ss34", "smd-cap-elec-100u-35v", "smd-cap-elec-470u-35v",
            "smd-ind-10u-6x6", "smd-ind-47u-6x6", "smd-ind-100u-6x6"
        ] + allBundledParts.filter { $0.category == .resistor && ($0.packageCode == .r1206 || $0.packageCode == .r2512) }.map(\.id)
        let thtPack = allBundledParts.filter { !$0.isSMD }.map(\.id)

        return [
            StarterKitPreset(
                id: "kit-0805-resistors",
                title: "0805 E24 Resistor Sample Book",
                subtitle: "\(r0805.count) standard 1% 1/8W values (10 Ω – 1 MΩ)",
                icon: "book.closed.fill",
                defaultLocation: "SMD Resistor Book (0805)",
                defaultQuantity: 50,
                partIDs: r0805
            ),
            StarterKitPreset(
                id: "kit-0603-resistors",
                title: "0603 Resistor Sample Book",
                subtitle: "\(r0603.count) compact 1% 1/10W values (10 Ω – 1 MΩ)",
                icon: "book.closed",
                defaultLocation: "SMD Resistor Book (0603)",
                defaultQuantity: 50,
                partIDs: r0603
            ),
            StarterKitPreset(
                id: "kit-0805-caps",
                title: "0805 MLCC Capacitor Sample Book",
                subtitle: "\(c0805.count) C0G & X7R values (10 pF – 10 µF)",
                icon: "square.grid.3x3.fill",
                defaultLocation: "SMD Cap Book (0805)",
                defaultQuantity: 50,
                partIDs: c0805
            ),
            StarterKitPreset(
                id: "kit-smd-semis",
                title: "SMD Semiconductor Essentials",
                subtitle: "MMBT3904/3906, AO3400A, 1N4148W, SS14, AMS1117, LM358, NE555 & LEDs",
                icon: "cpu.fill",
                defaultLocation: "SMD Drawer A",
                defaultQuantity: 25,
                partIDs: smdSemis
            ),
            StarterKitPreset(
                id: "kit-smd-power-audio",
                title: "SMD Audio & Power Bench Pack",
                subtitle: "DPAK MJD31C/32C, NE5532, 1206/2512 power resistors, SMD electrolytics & coils",
                icon: "bolt.circle.fill",
                defaultLocation: "SMD Power Bin",
                defaultQuantity: 15,
                partIDs: audioPowerSMD
            ),
            StarterKitPreset(
                id: "kit-tht-breadboard",
                title: "Breadboard THT Starter Pack",
                subtitle: "\(thtPack.count) classic through-hole parts (2N3904, TIP31C, DIP-8 ICs, 5mm LEDs)",
                icon: "rectangle.grid.3x2.fill",
                defaultLocation: "Breadboard Organizer",
                defaultQuantity: 20,
                partIDs: thtPack
            )
        ]
    }()

    // MARK: - 1. SMD Resistors (0805, 0603, 1206, 2512)

    private static func smdResistors() -> [RealPartSpec] {
        let twoPin = [
            RealPartPinMapping(pinNumber: 1, terminalName: "1", label: "1"),
            RealPartPinMapping(pinNumber: 2, terminalName: "2", label: "2")
        ]

        // 0805 1% 1/8W Yageo RC0805FR-07 series (JLCPCB Basic staples)
        let r0805Series: [(ohms: Double, code: String, lcsc: String)] = [
            (10, "10R", "C17415"), (22, "22R", "C17560"), (47, "47R", "C17713"),
            (100, "100R", "C17408"), (150, "150R", "C17471"), (220, "220R", "C17557"),
            (330, "330R", "C17630"), (470, "470R", "C17710"), (680, "680R", "C17796"),
            (1_000, "1K", "C17513"), (1_500, "1K5", "C4310"), (2_200, "2K2", "C17520"),
            (3_300, "3K3", "C26010"), (4_700, "4K7", "C17673"), (6_800, "6K8", "C17772"),
            (10_000, "10K", "C17414"), (15_000, "15K", "C17474"), (22_000, "22K", "C17561"),
            (33_000, "33K", "C17633"), (47_000, "47K", "C17714"), (68_000, "68K", "C17799"),
            (100_000, "100K", "C149504"), (220_000, "220K", "C17558"), (470_000, "470K", "C17711"),
            (1_000_000, "1M", "C17514")
        ]
        var out: [RealPartSpec] = r0805Series.map { item in
            RealPartSpec(
                id: "smd-r-0805-\(item.code.lowercased())",
                mpn: "RC0805FR-07\(item.code)L",
                manufacturer: "Yageo",
                category: .resistor,
                compatibleKinds: ["resistor"],
                summary: "0805 1% thick-film SMD chip resistor (1/8 W, 150 V max) — easy to hand-solder and JLCPCB Basic staple.",
                packageCode: .r0805,
                fixedValue: item.ohms,
                fixedUnit: "Ω",
                pinout: twoPin,
                ratings: RealPartRatings(maxVoltageV: 150, maxCurrentA: nil, maxPowerW: 0.125, rthJA: 240, maxTjC: 155, tolerancePct: 1, materialNote: "Thick Film ±100 ppm/°C"),
                simulation: RealPartSimulationProfile(thermal: RealThermalPreset(rthJAKPerW: 240, cthJPerK: 0.008, alphaPerK: 0.0001)),
                lcscCode: item.lcsc,
                typicalUnitPriceUSD: 0.004,
                tags: ["JLCPCB Basic", "SMD Staple", "0805", "1%"],
                source: .bundled,
                catalogRevision: catalogRevision
            )
        }

        // 0603 1% 1/10W Yageo RC0603FR-07 series (compact boards)
        let r0603Series: [(ohms: Double, code: String, lcsc: String)] = [
            (10, "10R", "C22859"), (47, "47R", "C23182"), (100, "100R", "C22775"),
            (220, "220R", "C22962"), (330, "330R", "C23138"), (470, "470R", "C23179"),
            (1_000, "1K", "C21190"), (2_200, "2K2", "C4190"), (3_300, "3K3", "C22978"),
            (4_700, "4K7", "C23162"), (10_000, "10K", "C25804"), (22_000, "22K", "C31850"),
            (47_000, "47K", "C25819"), (100_000, "100K", "C25803"), (470_000, "470K", "C23178"),
            (1_000_000, "1M", "C22935")
        ]
        out.append(contentsOf: r0603Series.map { item in
            RealPartSpec(
                id: "smd-r-0603-\(item.code.lowercased())",
                mpn: "RC0603FR-07\(item.code)L",
                manufacturer: "Yageo",
                category: .resistor,
                compatibleKinds: ["resistor"],
                summary: "0603 compact 1% SMD resistor (1/10 W, 75 V max) for high-density signal routing.",
                packageCode: .r0603,
                fixedValue: item.ohms,
                fixedUnit: "Ω",
                pinout: twoPin,
                ratings: RealPartRatings(maxVoltageV: 75, maxCurrentA: nil, maxPowerW: 0.1, rthJA: 310, maxTjC: 155, tolerancePct: 1, materialNote: "Thick Film ±100 ppm/°C"),
                simulation: RealPartSimulationProfile(thermal: RealThermalPreset(rthJAKPerW: 310, cthJPerK: 0.004, alphaPerK: 0.0001)),
                lcscCode: item.lcsc,
                typicalUnitPriceUSD: 0.003,
                tags: ["JLCPCB Basic", "Compact", "0603", "1%"],
                source: .bundled,
                catalogRevision: catalogRevision
            )
        })

        // 1206 1/4W Medium-Power SMD resistors
        let r1206Series: [(ohms: Double, code: String, lcsc: String)] = [
            (1, "1R", "C25122"), (10, "10R", "C17903"), (47, "47R", "C17946"),
            (100, "100R", "C17901"), (220, "220R", "C17956"), (330, "330R", "C17992"),
            (470, "470R", "C17945"), (1_000, "1K", "C4410"), (2_200, "2K2", "C17936"),
            (4_700, "4K7", "C17935"), (10_000, "10K", "C17902")
        ]
        out.append(contentsOf: r1206Series.map { item in
            RealPartSpec(
                id: "smd-r-1206-\(item.code.lowercased())",
                mpn: "RC1206FR-07\(item.code)L",
                manufacturer: "Yageo",
                category: .resistor,
                compatibleKinds: ["resistor"],
                summary: "1206 1/4 W (200 V) SMD resistor — higher thermal dissipation for LED drivers, bias dividers & snubbers.",
                packageCode: .r1206,
                fixedValue: item.ohms,
                fixedUnit: "Ω",
                pinout: twoPin,
                ratings: RealPartRatings(maxVoltageV: 200, maxCurrentA: nil, maxPowerW: 0.25, rthJA: 160, maxTjC: 155, tolerancePct: 1, materialNote: "Thick Film 1/4W"),
                simulation: RealPartSimulationProfile(thermal: RealThermalPreset(rthJAKPerW: 160, cthJPerK: 0.015, alphaPerK: 0.0001)),
                lcscCode: item.lcsc,
                typicalUnitPriceUSD: 0.008,
                tags: ["Power SMD", "1206", "1/4W"],
                source: .bundled,
                catalogRevision: catalogRevision
            )
        })

        // 2512 1W High-Power SMD resistors (emitter ballast, current sense, dummy loads)
        let r2512Series: [(ohms: Double, code: String, lcsc: String)] = [
            (0.22, "0R22", "C25264"), (0.47, "0R47", "C25269"), (1.0, "1R", "C25275"),
            (4.7, "4R7", "C25285"), (8.2, "8R2", "C25291"), (10, "10R", "C25294"),
            (47, "47R", "C25311"), (100, "100R", "C25321"), (1_000, "1K", "C25345")
        ]
        out.append(contentsOf: r2512Series.map { item in
            RealPartSpec(
                id: "smd-r-2512-\(item.code.lowercased())",
                mpn: "RC2512FK-07\(item.code)L",
                manufacturer: "Yageo",
                category: .resistor,
                compatibleKinds: ["resistor"],
                summary: "2512 1 W high-power SMD resistor — ideal for current sense shunts, Class-AB emitter ballast & power loads.",
                packageCode: .r2512,
                fixedValue: item.ohms,
                fixedUnit: "Ω",
                pinout: twoPin,
                ratings: RealPartRatings(maxVoltageV: 200, maxCurrentA: nil, maxPowerW: 1.0, rthJA: 75, maxTjC: 155, tolerancePct: 1, materialNote: "Power Thick Film 1W"),
                simulation: RealPartSimulationProfile(thermal: RealThermalPreset(rthJAKPerW: 75, cthJPerK: 0.04, alphaPerK: 0.0001)),
                lcscCode: item.lcsc,
                typicalUnitPriceUSD: 0.04,
                tags: ["High Power", "2512", "1W", "Audio/SMPS"],
                source: .bundled,
                catalogRevision: catalogRevision
            )
        })

        return out
    }

    // MARK: - 2. SMD Capacitors (0805 MLCC, 0603 MLCC, SMD Electrolytic)

    private static func smdCapacitors() -> [RealPartSpec] {
        let twoPin = [
            RealPartPinMapping(pinNumber: 1, terminalName: "1", label: "+ / 1"),
            RealPartPinMapping(pinNumber: 2, terminalName: "2", label: "- / 2")
        ]
        let mlcc0805: [(f: Double, code: String, v: Double, diel: String, esr: Double, lcsc: String)] = [
            (10e-12, "10p", 50, "C0G/NP0", 0.05, "C1791"),
            (22e-12, "22p", 50, "C0G/NP0", 0.05, "C1804"),
            (47e-12, "47p", 50, "C0G/NP0", 0.05, "C1809"),
            (100e-12, "100p", 50, "C0G/NP0", 0.05, "C1790"),
            (1e-9, "1n", 50, "X7R", 0.04, "C1588"),
            (10e-9, "10n", 50, "X7R", 0.03, "C1710"),
            (47e-9, "47n", 50, "X7R", 0.025, "C1740"),
            (100e-9, "100n", 50, "X7R", 0.02, "C49678"),
            (470e-9, "470n", 25, "X7R", 0.02, "C13967"),
            (1e-6, "1u", 50, "X7R", 0.015, "C28323"),
            (2.2e-6, "2u2", 25, "X7R", 0.015, "C49257"),
            (4.7e-6, "4u7", 25, "X7R", 0.012, "C1779"),
            (10e-6, "10u", 25, "X5R", 0.01, "C15850")
        ]
        var out: [RealPartSpec] = mlcc0805.map { c in
            RealPartSpec(
                id: "smd-c-0805-\(c.code.lowercased())",
                mpn: "CL21B-\(c.code.uppercased())-\(Int(c.v))V",
                manufacturer: "Samsung Electro-Mechanics",
                category: .capacitor,
                compatibleKinds: ["capacitor"],
                summary: "0805 \(c.diel) multilayer ceramic SMD capacitor (\(Int(c.v)) V, ultra-low ESR ~\(Int(c.esr * 1000)) mΩ).",
                packageCode: .r0805,
                fixedValue: c.f,
                fixedUnit: "F",
                pinout: twoPin,
                ratings: RealPartRatings(maxVoltageV: c.v, maxCurrentA: nil, maxPowerW: nil, rthJA: nil, maxTjC: 125, tolerancePct: c.diel.contains("C0G") ? 5 : 10, materialNote: "\(c.diel) MLCC · ESR \(Int(c.esr * 1000)) mΩ"),
                simulation: RealPartSimulationProfile(passive: RealPassivePreset(esrOhm: c.esr, leakageOhm: 1e9, windingOhm: 0)),
                lcscCode: c.lcsc,
                typicalUnitPriceUSD: 0.012,
                tags: ["JLCPCB Basic", "SMD Staple", "0805", c.diel],
                source: .bundled,
                catalogRevision: catalogRevision
            )
        }

        // Key 0603 compact decoupling caps
        let mlcc0603: [(f: Double, code: String, v: Double, esr: Double, lcsc: String)] = [
            (100e-12, "100p", 50, 0.06, "C14858"),
            (10e-9, "10n", 50, 0.04, "C57112"),
            (100e-9, "100n", 50, 0.025, "C14663"),
            (1e-6, "1u", 25, 0.02, "C15849"),
            (10e-6, "10u", 16, 0.015, "C19702")
        ]
        out.append(contentsOf: mlcc0603.map { c in
            RealPartSpec(
                id: "smd-c-0603-\(c.code.lowercased())",
                mpn: "CL10B-\(c.code.uppercased())-\(Int(c.v))V",
                manufacturer: "Samsung Electro-Mechanics",
                category: .capacitor,
                compatibleKinds: ["capacitor"],
                summary: "0603 compact MLCC decoupling capacitor (\(Int(c.v)) V).",
                packageCode: .r0603,
                fixedValue: c.f,
                fixedUnit: "F",
                pinout: twoPin,
                ratings: RealPartRatings(maxVoltageV: c.v, tolerancePct: 10, materialNote: "X7R 0603 MLCC"),
                simulation: RealPartSimulationProfile(passive: RealPassivePreset(esrOhm: c.esr, leakageOhm: 1e9, windingOhm: 0)),
                lcscCode: c.lcsc,
                typicalUnitPriceUSD: 0.008,
                tags: ["JLCPCB Basic", "Compact", "0603"],
                source: .bundled,
                catalogRevision: catalogRevision
            )
        })

        // Bulk SMD Aluminum Electrolytic Capacitors (with realistic ESR)
        let smdElecs: [(id: String, mpn: String, f: Double, v: Double, esr: Double, pkg: SMDPackageCode, lcsc: String)] = [
            ("smd-cap-elec-10u-35v", "EEE-FK1V100R", 10e-6, 35, 1.35, .smdElec6x5, "C72485"),
            ("smd-cap-elec-47u-35v", "EEE-FK1V470P", 47e-6, 35, 0.45, .smdElec6x5, "C72508"),
            ("smd-cap-elec-100u-35v", "EEE-FK1V101P", 100e-6, 35, 0.28, .smdElec8x10, "C164071"),
            ("smd-cap-elec-220u-35v", "EEE-FK1V221P", 220e-6, 35, 0.16, .smdElec8x10, "C176542"),
            ("smd-cap-elec-470u-35v", "EEE-FK1V471P", 470e-6, 35, 0.12, .smdElec8x10, "C283361")
        ]
        out.append(contentsOf: smdElecs.map { c in
            RealPartSpec(
                id: c.id,
                mpn: c.mpn,
                manufacturer: "Panasonic",
                category: .capacitor,
                compatibleKinds: ["capacitor"],
                summary: "Low-ESR SMD aluminum electrolytic bulk capacitor (\(Int(c.v)) V, ESR \(c.esr) Ω) for rails & audio coupling.",
                packageCode: c.pkg,
                fixedValue: c.f,
                fixedUnit: "F",
                pinout: twoPin,
                ratings: RealPartRatings(maxVoltageV: c.v, maxTjC: 105, tolerancePct: 20, materialNote: "Al Electrolytic · ESR \(c.esr) Ω"),
                simulation: RealPartSimulationProfile(passive: RealPassivePreset(esrOhm: c.esr, leakageOhm: 1e7, windingOhm: 0)),
                lcscCode: c.lcsc,
                typicalUnitPriceUSD: 0.18,
                tags: ["Bulk Power", "Audio", "Electrolytic"],
                source: .bundled,
                catalogRevision: catalogRevision
            )
        })
        return out
    }

    // MARK: - 3. SMD Shielded Power Inductors

    private static func smdInductors() -> [RealPartSpec] {
        let twoPin = [
            RealPartPinMapping(pinNumber: 1, terminalName: "1", label: "1"),
            RealPartPinMapping(pinNumber: 2, terminalName: "2", label: "2")
        ]
        let coils: [(id: String, mpn: String, h: Double, dcr: Double, iSat: Double, pkg: SMDPackageCode, lcsc: String)] = [
            ("smd-ind-4u7-4x4", "NR4018T4R7M", 4.7e-6, 0.09, 2.0, .smdInd4x4, "C169395"),
            ("smd-ind-10u-6x6", "CDRH6D28NP-100NC", 10e-6, 0.065, 2.6, .smdInd6x6, "C169412"),
            ("smd-ind-22u-6x6", "CDRH6D28NP-220NC", 22e-6, 0.12, 1.8, .smdInd6x6, "C169415"),
            ("smd-ind-47u-6x6", "CDRH6D28NP-470NC", 47e-6, 0.24, 1.25, .smdInd6x6, "C169420"),
            ("smd-ind-100u-6x6", "CDRH6D28NP-101NC", 100e-6, 0.48, 0.85, .smdInd6x6, "C169426"),
            ("smd-ind-470u-6x6", "CDRH6D28NP-471NC", 470e-6, 1.9, 0.40, .smdInd6x6, "C339218"),
            ("smd-ind-1m-6x6", "SRR0604-102KL", 1e-3, 3.8, 0.25, .smdInd6x6, "C408415"),
            ("smd-ind-10m-6x6", "SRR0604-103KL", 10e-3, 24.0, 0.09, .smdInd6x6, "C408420")
        ]
        return coils.map { l in
            RealPartSpec(
                id: l.id,
                mpn: l.mpn,
                manufacturer: "Sumida / Taiyo Yuden",
                category: .inductor,
                compatibleKinds: ["inductor"],
                summary: "Magnetically shielded SMD power inductor (DCR \(EngineeringFormat.value(l.dcr, unit: "Ω", digits: 2)), I_sat \(l.iSat) A).",
                packageCode: l.pkg,
                fixedValue: l.h,
                fixedUnit: "H",
                pinout: twoPin,
                ratings: RealPartRatings(maxVoltageV: 100, maxCurrentA: l.iSat, maxPowerW: nil, maxTjC: 125, tolerancePct: 20, materialNote: "Shielded Ferrite · DCR \(l.dcr) Ω"),
                simulation: RealPartSimulationProfile(passive: RealPassivePreset(esrOhm: 0, leakageOhm: 0, windingOhm: l.dcr)),
                lcscCode: l.lcsc,
                typicalUnitPriceUSD: 0.22,
                tags: ["SMPS", "Shielded", "Power SMD"],
                source: .bundled,
                catalogRevision: catalogRevision
            )
        }
    }

    // MARK: - 4. SMD Diodes & LEDs

    private static func smdDiodesAndLEDs() -> [RealPartSpec] {
        let diodePins = [
            RealPartPinMapping(pinNumber: 1, terminalName: "cathode", label: "K (band)"),
            RealPartPinMapping(pinNumber: 2, terminalName: "anode", label: "A")
        ]
        let ledPins = [
            RealPartPinMapping(pinNumber: 1, terminalName: "anode", label: "A (+)"),
            RealPartPinMapping(pinNumber: 2, terminalName: "cathode", label: "K (green mark)")
        ]
        return [
            RealPartSpec(
                id: "smd-dio-1n4148w", mpn: "1N4148W", manufacturer: "Diodes Inc.", category: .diode,
                compatibleKinds: ["diode"], summary: "Fast switching SMD signal diode (100 V, 300 mA, 4 ns trr) — SMD version of 1N4148.",
                packageCode: .sod123, fixedValue: nil, fixedUnit: nil, pinout: diodePins,
                ratings: RealPartRatings(maxVoltageV: 100, maxCurrentA: 0.3, maxPowerW: 0.4, rthJA: 312, maxTjC: 150, materialNote: "Fast Silicon Switching"),
                simulation: RealPartSimulationProfile(
                    diode: RealDiodePreset(saturationCurrentA: 2.5e-9, emissionCoeff: 1.75, seriesResistanceOhm: 0.57),
                    thermal: RealThermalPreset(rthJAKPerW: 312, cthJPerK: 0.008, alphaPerK: 0)
                ),
                lcscCode: "C81598", typicalUnitPriceUSD: 0.015, tags: ["JLCPCB Basic", "SMD Staple", "SOD-123"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-dio-s1m", mpn: "S1M", manufacturer: "ON Semiconductor", category: .diode,
                compatibleKinds: ["diode"], summary: "1000 V, 1 A general-purpose SMD rectifier diode — SMD equivalent of 1N4007.",
                packageCode: .sma, fixedValue: nil, fixedUnit: nil, pinout: diodePins,
                ratings: RealPartRatings(maxVoltageV: 1000, maxCurrentA: 1.0, maxPowerW: 1.2, rthJA: 95, maxTjC: 150, materialNote: "1 A Rectifier (1N4007 SMD)"),
                simulation: RealPartSimulationProfile(
                    diode: RealDiodePreset(saturationCurrentA: 1.4e-8, emissionCoeff: 1.98, seriesResistanceOhm: 0.042),
                    thermal: RealThermalPreset(rthJAKPerW: 95, cthJPerK: 0.025, alphaPerK: 0)
                ),
                lcscCode: "C2489", typicalUnitPriceUSD: 0.025, tags: ["JLCPCB Basic", "Rectifier", "SMA"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-dio-ss14", mpn: "SS14", manufacturer: "Vishay / MDD", category: .diode,
                compatibleKinds: ["schottky", "diode"], summary: "40 V, 1 A low-Vf Schottky barrier diode (Vf ~0.45 V) — ideal for flyback & reverse polarity protection.",
                packageCode: .sma, fixedValue: nil, fixedUnit: nil, pinout: diodePins,
                ratings: RealPartRatings(maxVoltageV: 40, maxCurrentA: 1.0, maxPowerW: 1.0, rthJA: 100, maxTjC: 125, materialNote: "Schottky Vf ≈ 0.45 V"),
                simulation: RealPartSimulationProfile(
                    diode: RealDiodePreset(saturationCurrentA: 1.5e-5, emissionCoeff: 1.08, seriesResistanceOhm: 0.14),
                    thermal: RealThermalPreset(rthJAKPerW: 100, cthJPerK: 0.02, alphaPerK: 0)
                ),
                lcscCode: "C2480", typicalUnitPriceUSD: 0.025, tags: ["JLCPCB Basic", "Schottky", "SMA", "SMPS"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-dio-ss34", mpn: "SS34", manufacturer: "Vishay / MDD", category: .diode,
                compatibleKinds: ["schottky", "diode"], summary: "40 V, 3 A high-current Schottky rectifier in SMB package for buck converters & motor freewheeling.",
                packageCode: .smb, fixedValue: nil, fixedUnit: nil, pinout: diodePins,
                ratings: RealPartRatings(maxVoltageV: 40, maxCurrentA: 3.0, maxPowerW: 2.0, rthJA: 65, maxTjC: 150, materialNote: "3 A Power Schottky"),
                simulation: RealPartSimulationProfile(
                    diode: RealDiodePreset(saturationCurrentA: 3.0e-5, emissionCoeff: 1.06, seriesResistanceOhm: 0.065),
                    thermal: RealThermalPreset(rthJAKPerW: 65, cthJPerK: 0.04, alphaPerK: 0)
                ),
                lcscCode: "C8678", typicalUnitPriceUSD: 0.045, tags: ["JLCPCB Basic", "Power Schottky", "SMB", "SMPS"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-dio-bzt52c3v3", mpn: "BZT52C3V3", manufacturer: "Diodes Inc.", category: .diode,
                compatibleKinds: ["zener"], summary: "3.3 V, 500 mW SMD Zener voltage reference/clamp diode.",
                packageCode: .sod123, fixedValue: 3.3, fixedUnit: "V", pinout: diodePins,
                ratings: RealPartRatings(maxVoltageV: 3.3, maxCurrentA: 0.15, maxPowerW: 0.5, rthJA: 250, maxTjC: 150, tolerancePct: 5, materialNote: "3.3 V Zener"),
                simulation: .none, lcscCode: "C8062", typicalUnitPriceUSD: 0.02, tags: ["Zener", "SOD-123"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-dio-bzt52c5v1", mpn: "BZT52C5V1", manufacturer: "Diodes Inc.", category: .diode,
                compatibleKinds: ["zener"], summary: "5.1 V, 500 mW SMD Zener diode for logic clamp & bias reference.",
                packageCode: .sod123, fixedValue: 5.1, fixedUnit: "V", pinout: diodePins,
                ratings: RealPartRatings(maxVoltageV: 5.1, maxCurrentA: 0.098, maxPowerW: 0.5, rthJA: 250, maxTjC: 150, tolerancePct: 5, materialNote: "5.1 V Zener"),
                simulation: .none, lcscCode: "C8065", typicalUnitPriceUSD: 0.02, tags: ["JLCPCB Basic", "Zener", "SOD-123"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-dio-bzt52c12", mpn: "BZT52C12", manufacturer: "Diodes Inc.", category: .diode,
                compatibleKinds: ["zener"], summary: "12 V, 500 mW SMD Zener diode for gate protection & regulator reference.",
                packageCode: .sod123, fixedValue: 12.0, fixedUnit: "V", pinout: diodePins,
                ratings: RealPartRatings(maxVoltageV: 12.0, maxCurrentA: 0.042, maxPowerW: 0.5, rthJA: 250, maxTjC: 150, tolerancePct: 5, materialNote: "12 V Zener"),
                simulation: .none, lcscCode: "C8068", typicalUnitPriceUSD: 0.02, tags: ["Zener", "SOD-123"], source: .bundled, catalogRevision: catalogRevision
            ),
            // 0805 SMD LEDs (calibrated Shockley Vf: Red ~2.0V, Green ~2.8V, Blue/White ~3.1V)
            RealPartSpec(
                id: "smd-led-0805-red", mpn: "KT-0805R", manufacturer: "Everlight / KENTO", category: .led,
                compatibleKinds: ["led", "red-led"], summary: "0805 Red SMD indicator LED (Vf ≈ 2.0 V, 20 mA max).",
                packageCode: .led0805, fixedValue: nil, fixedUnit: nil, pinout: ledPins,
                ratings: RealPartRatings(maxVoltageV: 5.0, maxCurrentA: 0.025, maxPowerW: 0.06, maxTjC: 85, materialNote: "Red 625 nm · Vf ≈ 2.0 V"),
                simulation: RealPartSimulationProfile(diode: RealDiodePreset(saturationCurrentA: 1e-19, emissionCoeff: 2.0, seriesResistanceOhm: 4.0)),
                lcscCode: "C84256", typicalUnitPriceUSD: 0.015, tags: ["JLCPCB Basic", "SMD Staple", "0805"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-led-0805-green", mpn: "KT-0805G", manufacturer: "Everlight / KENTO", category: .led,
                compatibleKinds: ["led", "green-led"], summary: "0805 Emerald Green SMD indicator LED (Vf ≈ 2.8 V, 20 mA max).",
                packageCode: .led0805, fixedValue: nil, fixedUnit: nil, pinout: ledPins,
                ratings: RealPartRatings(maxVoltageV: 5.0, maxCurrentA: 0.025, maxPowerW: 0.075, maxTjC: 85, materialNote: "Green 525 nm · Vf ≈ 2.8 V"),
                simulation: RealPartSimulationProfile(diode: RealDiodePreset(saturationCurrentA: 1e-24, emissionCoeff: 2.1, seriesResistanceOhm: 6.0)),
                lcscCode: "C2297", typicalUnitPriceUSD: 0.015, tags: ["JLCPCB Basic", "SMD Staple", "0805"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-led-0805-blue", mpn: "KT-0805B", manufacturer: "Everlight / KENTO", category: .led,
                compatibleKinds: ["led", "blue-led"], summary: "0805 Blue SMD indicator LED (Vf ≈ 3.1 V, 20 mA max).",
                packageCode: .led0805, fixedValue: nil, fixedUnit: nil, pinout: ledPins,
                ratings: RealPartRatings(maxVoltageV: 5.0, maxCurrentA: 0.025, maxPowerW: 0.08, maxTjC: 85, materialNote: "Blue 470 nm · Vf ≈ 3.1 V"),
                simulation: RealPartSimulationProfile(diode: RealDiodePreset(saturationCurrentA: 1e-26, emissionCoeff: 2.15, seriesResistanceOhm: 8.0)),
                lcscCode: "C2293", typicalUnitPriceUSD: 0.018, tags: ["JLCPCB Basic", "SMD Staple", "0805"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-led-0805-amber", mpn: "KT-0805Y", manufacturer: "Everlight / KENTO", category: .led,
                compatibleKinds: ["led", "yellow-led"], summary: "0805 Amber/Yellow SMD indicator LED (Vf ≈ 2.0 V, 20 mA max).",
                packageCode: .led0805, fixedValue: nil, fixedUnit: nil, pinout: ledPins,
                ratings: RealPartRatings(maxVoltageV: 5.0, maxCurrentA: 0.025, maxPowerW: 0.06, maxTjC: 85, materialNote: "Yellow 590 nm · Vf ≈ 2.0 V"),
                simulation: RealPartSimulationProfile(diode: RealDiodePreset(saturationCurrentA: 1e-19, emissionCoeff: 2.0, seriesResistanceOhm: 4.5)),
                lcscCode: "C2296", typicalUnitPriceUSD: 0.015, tags: ["JLCPCB Basic", "0805"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-led-0805-white", mpn: "KT-0805W", manufacturer: "Everlight / KENTO", category: .led,
                compatibleKinds: ["led", "white-led"], summary: "0805 White SMD indicator LED (Vf ≈ 3.1 V, 20 mA max).",
                packageCode: .led0805, fixedValue: nil, fixedUnit: nil, pinout: ledPins,
                ratings: RealPartRatings(maxVoltageV: 5.0, maxCurrentA: 0.025, maxPowerW: 0.08, maxTjC: 85, materialNote: "White · Vf ≈ 3.1 V"),
                simulation: RealPartSimulationProfile(diode: RealDiodePreset(saturationCurrentA: 1e-26, emissionCoeff: 2.15, seriesResistanceOhm: 8.0)),
                lcscCode: "C34499", typicalUnitPriceUSD: 0.02, tags: ["JLCPCB Basic", "0805"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-led-0603-red", mpn: "KT-0603R", manufacturer: "Everlight", category: .led,
                compatibleKinds: ["led", "red-led"], summary: "0603 compact Red SMD LED (Vf ≈ 2.0 V, 20 mA max).",
                packageCode: .led0603, fixedValue: nil, fixedUnit: nil, pinout: ledPins,
                ratings: RealPartRatings(maxVoltageV: 5.0, maxCurrentA: 0.02, maxPowerW: 0.05, maxTjC: 85, materialNote: "Red 0603 · Vf ≈ 2.0 V"),
                simulation: .none, lcscCode: "C2286", typicalUnitPriceUSD: 0.012, tags: ["JLCPCB Basic", "Compact", "0603"], source: .bundled, catalogRevision: catalogRevision
            )
        ]
    }

    // MARK: - 5. SMD BJTs (with Authentic Ebers-Moll + Early + Miller Capacitance Profiles!)

    private static func smdBJTs() -> [RealPartSpec] {
        // Standard SOT-23 BJT pinout: Pin 1 = Base, Pin 2 = Emitter, Pin 3 = Collector
        let sot23BJT = [
            RealPartPinMapping(pinNumber: 1, terminalName: "base", label: "B"),
            RealPartPinMapping(pinNumber: 2, terminalName: "emitter", label: "E"),
            RealPartPinMapping(pinNumber: 3, terminalName: "collector", label: "C")
        ]
        // Standard DPAK (TO-252) BJT pinout: Pin 1 = Base, Pin 2 (Tab) = Collector, Pin 3 = Emitter
        let dpakBJT = [
            RealPartPinMapping(pinNumber: 1, terminalName: "base", label: "B"),
            RealPartPinMapping(pinNumber: 2, terminalName: "collector", label: "C (Tab)"),
            RealPartPinMapping(pinNumber: 3, terminalName: "emitter", label: "E")
        ]

        return [
            RealPartSpec(
                id: "smd-bjt-mmbt3904", mpn: "MMBT3904", manufacturer: "ON Semiconductor", category: .bjt,
                compatibleKinds: ["npn"], summary: "40 V, 200 mA general-purpose NPN transistor (SOT-23 version of 2N3904). β ≈ 200, V_A ≈ 100 V.",
                packageCode: .sot23, fixedValue: nil, fixedUnit: nil, pinout: sot23BJT,
                ratings: RealPartRatings(maxVoltageV: 40, maxCurrentA: 0.2, maxPowerW: 0.35, rthJA: 357, maxTjC: 150, materialNote: "NPN · β≈200 · fT=300 MHz"),
                simulation: RealPartSimulationProfile(
                    bipolar: RealBipolarPreset(forwardBeta: 200, reverseBeta: 4.0, saturationCurrentA: 6.7e-15, earlyVoltageV: 74, cbeF: 8e-12, cbcF: 4e-12),
                    thermal: RealThermalPreset(rthJAKPerW: 357, cthJPerK: 0.01, alphaPerK: 0)
                ),
                lcscCode: "C20526", typicalUnitPriceUSD: 0.018, tags: ["JLCPCB Basic", "SMD Staple", "SOT-23"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-bjt-mmbt3906", mpn: "MMBT3906", manufacturer: "ON Semiconductor", category: .bjt,
                compatibleKinds: ["pnp"], summary: "40 V, 200 mA complementary PNP partner to MMBT3904 (SOT-23 version of 2N3906). β ≈ 180.",
                packageCode: .sot23, fixedValue: nil, fixedUnit: nil, pinout: sot23BJT,
                ratings: RealPartRatings(maxVoltageV: 40, maxCurrentA: 0.2, maxPowerW: 0.35, rthJA: 357, maxTjC: 150, materialNote: "PNP · β≈180 · fT=250 MHz"),
                simulation: RealPartSimulationProfile(
                    bipolar: RealBipolarPreset(forwardBeta: 180, reverseBeta: 3.5, saturationCurrentA: 1.4e-14, earlyVoltageV: 60, cbeF: 10e-12, cbcF: 4.5e-12),
                    thermal: RealThermalPreset(rthJAKPerW: 357, cthJPerK: 0.01, alphaPerK: 0)
                ),
                lcscCode: "C2146", typicalUnitPriceUSD: 0.018, tags: ["JLCPCB Basic", "SMD Staple", "SOT-23"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-bjt-mmbt2222a", mpn: "MMBT2222A", manufacturer: "ON Semiconductor", category: .bjt,
                compatibleKinds: ["npn"], summary: "40 V, 600 mA higher-current NPN switching transistor (SOT-23 version of 2N2222A).",
                packageCode: .sot23, fixedValue: nil, fixedUnit: nil, pinout: sot23BJT,
                ratings: RealPartRatings(maxVoltageV: 40, maxCurrentA: 0.6, maxPowerW: 0.35, rthJA: 357, maxTjC: 150, materialNote: "NPN 600 mA · β≈220"),
                simulation: RealPartSimulationProfile(
                    bipolar: RealBipolarPreset(forwardBeta: 220, reverseBeta: 4.0, saturationCurrentA: 1.4e-14, earlyVoltageV: 75, cbeF: 25e-12, cbcF: 8e-12),
                    thermal: RealThermalPreset(rthJAKPerW: 357, cthJPerK: 0.01, alphaPerK: 0)
                ),
                lcscCode: "C8512", typicalUnitPriceUSD: 0.02, tags: ["JLCPCB Basic", "SMD Staple", "SOT-23"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-bjt-bc847b", mpn: "BC847B", manufacturer: "Nexperia", category: .bjt,
                compatibleKinds: ["npn"], summary: "45 V, 100 mA low-noise, high-gain NPN transistor (β ≈ 290) — audio preamp favorite.",
                packageCode: .sot23, fixedValue: nil, fixedUnit: nil, pinout: sot23BJT,
                ratings: RealPartRatings(maxVoltageV: 45, maxCurrentA: 0.1, maxPowerW: 0.25, rthJA: 500, maxTjC: 150, materialNote: "Low-Noise NPN · β≈290"),
                simulation: RealPartSimulationProfile(
                    bipolar: RealBipolarPreset(forwardBeta: 290, reverseBeta: 5.0, saturationCurrentA: 1.8e-14, earlyVoltageV: 80, cbeF: 9e-12, cbcF: 3.5e-12),
                    thermal: RealThermalPreset(rthJAKPerW: 500, cthJPerK: 0.008, alphaPerK: 0)
                ),
                lcscCode: "C2149", typicalUnitPriceUSD: 0.016, tags: ["JLCPCB Basic", "Audio", "Low Noise", "SOT-23"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-bjt-bc857b", mpn: "BC857B", manufacturer: "Nexperia", category: .bjt,
                compatibleKinds: ["pnp"], summary: "45 V, 100 mA low-noise, high-gain PNP partner to BC847B (β ≈ 280).",
                packageCode: .sot23, fixedValue: nil, fixedUnit: nil, pinout: sot23BJT,
                ratings: RealPartRatings(maxVoltageV: 45, maxCurrentA: 0.1, maxPowerW: 0.25, rthJA: 500, maxTjC: 150, materialNote: "Low-Noise PNP · β≈280"),
                simulation: RealPartSimulationProfile(
                    bipolar: RealBipolarPreset(forwardBeta: 280, reverseBeta: 4.5, saturationCurrentA: 2.0e-14, earlyVoltageV: 65, cbeF: 10e-12, cbcF: 4e-12),
                    thermal: RealThermalPreset(rthJAKPerW: 500, cthJPerK: 0.008, alphaPerK: 0)
                ),
                lcscCode: "C2150", typicalUnitPriceUSD: 0.016, tags: ["JLCPCB Basic", "Audio", "Low Noise", "SOT-23"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-bjt-mmbt5551", mpn: "MMBT5551", manufacturer: "ON Semiconductor", category: .bjt,
                compatibleKinds: ["npn"], summary: "160 V, 600 mA high-voltage NPN transistor — classic Class-AB audio input & VAS stage device.",
                packageCode: .sot23, fixedValue: nil, fixedUnit: nil, pinout: sot23BJT,
                ratings: RealPartRatings(maxVoltageV: 160, maxCurrentA: 0.6, maxPowerW: 0.35, rthJA: 357, maxTjC: 150, materialNote: "160 V Audio NPN · β≈160"),
                simulation: RealPartSimulationProfile(
                    bipolar: RealBipolarPreset(forwardBeta: 160, reverseBeta: 3.0, saturationCurrentA: 2.5e-14, earlyVoltageV: 110, cbeF: 20e-12, cbcF: 6e-12),
                    thermal: RealThermalPreset(rthJAKPerW: 357, cthJPerK: 0.01, alphaPerK: 0)
                ),
                lcscCode: "C2145", typicalUnitPriceUSD: 0.022, tags: ["Audio", "High Voltage", "SOT-23"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-bjt-mmbt5401", mpn: "MMBT5401", manufacturer: "ON Semiconductor", category: .bjt,
                compatibleKinds: ["pnp"], summary: "150 V, 600 mA high-voltage PNP partner to MMBT5551 for split-rail audio amplifiers.",
                packageCode: .sot23, fixedValue: nil, fixedUnit: nil, pinout: sot23BJT,
                ratings: RealPartRatings(maxVoltageV: 150, maxCurrentA: 0.6, maxPowerW: 0.35, rthJA: 357, maxTjC: 150, materialNote: "150 V Audio PNP · β≈150"),
                simulation: RealPartSimulationProfile(
                    bipolar: RealBipolarPreset(forwardBeta: 150, reverseBeta: 2.8, saturationCurrentA: 3.0e-14, earlyVoltageV: 95, cbeF: 22e-12, cbcF: 7e-12),
                    thermal: RealThermalPreset(rthJAKPerW: 357, cthJPerK: 0.01, alphaPerK: 0)
                ),
                lcscCode: "C8326", typicalUnitPriceUSD: 0.022, tags: ["Audio", "High Voltage", "SOT-23"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-bjt-mjd31c", mpn: "MJD31CT4G", manufacturer: "ON Semiconductor", category: .bjt,
                compatibleKinds: ["npn"], summary: "100 V, 3 A DPAK SMD NPN power transistor (SMD TIP31C) — ideal for Class-AB power output & linear drivers.",
                packageCode: .dpak, fixedValue: nil, fixedUnit: nil, pinout: dpakBJT,
                ratings: RealPartRatings(maxVoltageV: 100, maxCurrentA: 3.0, maxPowerW: 15.0, rthJA: 45, maxTjC: 150, materialNote: "Power NPN DPAK · 3 A"),
                simulation: RealPartSimulationProfile(
                    bipolar: RealBipolarPreset(forwardBeta: 65, reverseBeta: 2.0, saturationCurrentA: 8e-13, earlyVoltageV: 55, cbeF: 180e-12, cbcF: 45e-12),
                    thermal: RealThermalPreset(rthJAKPerW: 45, cthJPerK: 0.25, alphaPerK: 0)
                ),
                lcscCode: "C74492", typicalUnitPriceUSD: 0.42, tags: ["Power SMD", "Audio", "DPAK"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-bjt-mjd32c", mpn: "MJD32CT4G", manufacturer: "ON Semiconductor", category: .bjt,
                compatibleKinds: ["pnp"], summary: "100 V, 3 A DPAK SMD PNP power transistor (SMD TIP32C) — complementary partner to MJD31C.",
                packageCode: .dpak, fixedValue: nil, fixedUnit: nil, pinout: dpakBJT,
                ratings: RealPartRatings(maxVoltageV: 100, maxCurrentA: 3.0, maxPowerW: 15.0, rthJA: 45, maxTjC: 150, materialNote: "Power PNP DPAK · 3 A"),
                simulation: RealPartSimulationProfile(
                    bipolar: RealBipolarPreset(forwardBeta: 60, reverseBeta: 2.0, saturationCurrentA: 9e-13, earlyVoltageV: 50, cbeF: 190e-12, cbcF: 50e-12),
                    thermal: RealThermalPreset(rthJAKPerW: 45, cthJPerK: 0.25, alphaPerK: 0)
                ),
                lcscCode: "C74493", typicalUnitPriceUSD: 0.44, tags: ["Power SMD", "Audio", "DPAK"], source: .bundled, catalogRevision: catalogRevision
            )
        ]
    }

    // MARK: - 6. SMD MOSFETs & JFETs

    private static func smdMOSFETsAndJFETs() -> [RealPartSpec] {
        // SOT-23 MOSFET: Pin 1 = Gate, Pin 2 = Source, Pin 3 = Drain
        let sot23MOS = [
            RealPartPinMapping(pinNumber: 1, terminalName: "gate", label: "G"),
            RealPartPinMapping(pinNumber: 2, terminalName: "source", label: "S"),
            RealPartPinMapping(pinNumber: 3, terminalName: "drain", label: "D")
        ]
        let dpakMOS = [
            RealPartPinMapping(pinNumber: 1, terminalName: "gate", label: "G"),
            RealPartPinMapping(pinNumber: 2, terminalName: "drain", label: "D (Tab)"),
            RealPartPinMapping(pinNumber: 3, terminalName: "source", label: "S")
        ]
        return [
            RealPartSpec(
                id: "smd-mos-2n7002", mpn: "2N7002", manufacturer: "Nexperia", category: .mosfetJfet,
                compatibleKinds: ["nmos"], summary: "60 V, 300 mA classic logic-level N-MOSFET (Rds_on ~2 Ω) for level shifting & small loads.",
                packageCode: .sot23, fixedValue: nil, fixedUnit: nil, pinout: sot23MOS,
                ratings: RealPartRatings(maxVoltageV: 60, maxCurrentA: 0.3, maxPowerW: 0.35, rthJA: 350, maxTjC: 150, materialNote: "Vth≈2.1V · Rds(on)≈2Ω"),
                simulation: RealPartSimulationProfile(mosfet: RealMOSFETPreset(thresholdV: 2.1, betaAPerV2: 0.22, lambdaPerV: 0.02)),
                lcscCode: "C8545", typicalUnitPriceUSD: 0.018, tags: ["JLCPCB Basic", "SMD Staple", "SOT-23"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-mos-bss138", mpn: "BSS138", manufacturer: "ON Semiconductor", category: .mosfetJfet,
                compatibleKinds: ["nmos"], summary: "50 V, 220 mA ultra-low-threshold N-MOSFET (Vth ≈ 1.3 V) — standard I2C 3.3V↔5V level shifter.",
                packageCode: .sot23, fixedValue: nil, fixedUnit: nil, pinout: sot23MOS,
                ratings: RealPartRatings(maxVoltageV: 50, maxCurrentA: 0.22, maxPowerW: 0.36, rthJA: 350, maxTjC: 150, materialNote: "Vth≈1.3V · Logic Level"),
                simulation: RealPartSimulationProfile(mosfet: RealMOSFETPreset(thresholdV: 1.3, betaAPerV2: 0.16, lambdaPerV: 0.02)),
                lcscCode: "C78284", typicalUnitPriceUSD: 0.022, tags: ["JLCPCB Basic", "Logic-Level", "SOT-23"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-mos-ao3400a", mpn: "AO3400A", manufacturer: "Alpha & Omega", category: .mosfetJfet,
                compatibleKinds: ["nmos"], summary: "30 V, 5.7 A powerhouse SOT-23 N-MOSFET (Rds_on 26 mΩ @ 4.5 V) — drives motors & LED strips from 3.3 V logic.",
                packageCode: .sot23, fixedValue: nil, fixedUnit: nil, pinout: sot23MOS,
                ratings: RealPartRatings(maxVoltageV: 30, maxCurrentA: 5.7, maxPowerW: 1.4, rthJA: 90, maxTjC: 150, materialNote: "Vth≈1.0V · Rds(on)=26mΩ"),
                simulation: RealPartSimulationProfile(mosfet: RealMOSFETPreset(thresholdV: 1.0, betaAPerV2: 11.0, lambdaPerV: 0.02)),
                lcscCode: "C20917", typicalUnitPriceUSD: 0.035, tags: ["JLCPCB Basic", "SMD Staple", "Logic-Level", "SOT-23"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-mos-ao3401a", mpn: "AO3401A", manufacturer: "Alpha & Omega", category: .mosfetJfet,
                compatibleKinds: ["pmos"], summary: "30 V, 4 A SOT-23 P-MOSFET (Rds_on 50 mΩ) — complementary high-side switch to AO3400A.",
                packageCode: .sot23, fixedValue: nil, fixedUnit: nil, pinout: sot23MOS,
                ratings: RealPartRatings(maxVoltageV: 30, maxCurrentA: 4.0, maxPowerW: 1.4, rthJA: 90, maxTjC: 150, materialNote: "P-MOS · Rds(on)=50mΩ"),
                simulation: RealPartSimulationProfile(mosfet: RealMOSFETPreset(thresholdV: 1.0, betaAPerV2: 6.0, lambdaPerV: 0.02)),
                lcscCode: "C15127", typicalUnitPriceUSD: 0.038, tags: ["JLCPCB Basic", "SMD Staple", "High-Side", "SOT-23"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-mos-aod4184", mpn: "AOD4184A", manufacturer: "Alpha & Omega", category: .mosfetJfet,
                compatibleKinds: ["nmos"], summary: "40 V, 50 A DPAK SMD Power N-MOSFET (Rds_on 7 mΩ) for SMPS buck converters & H-bridges.",
                packageCode: .dpak, fixedValue: nil, fixedUnit: nil, pinout: dpakMOS,
                ratings: RealPartRatings(maxVoltageV: 40, maxCurrentA: 50, maxPowerW: 50, rthJA: 40, maxTjC: 175, materialNote: "Power N-MOS · 7 mΩ"),
                simulation: RealPartSimulationProfile(mosfet: RealMOSFETPreset(thresholdV: 1.9, betaAPerV2: 35.0, lambdaPerV: 0.01)),
                lcscCode: "C2769", typicalUnitPriceUSD: 0.36, tags: ["Power SMD", "SMPS", "H-Bridge", "DPAK"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-mos-irlr2905", mpn: "IRLR2905ZTRPBF", manufacturer: "Infineon", category: .mosfetJfet,
                compatibleKinds: ["nmos"], summary: "55 V, 42 A logic-level DPAK power MOSFET (Rds_on 13.5 mΩ) — SMD cousin of IRLZ44N.",
                packageCode: .dpak, fixedValue: nil, fixedUnit: nil, pinout: dpakMOS,
                ratings: RealPartRatings(maxVoltageV: 55, maxCurrentA: 42, maxPowerW: 40, rthJA: 40, maxTjC: 175, materialNote: "55V Logic Power N-MOS"),
                simulation: RealPartSimulationProfile(mosfet: RealMOSFETPreset(thresholdV: 1.8, betaAPerV2: 24.0, lambdaPerV: 0.01)),
                lcscCode: "C74221", typicalUnitPriceUSD: 0.65, tags: ["Power SMD", "Logic-Level", "DPAK"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-jfet-mmbfj201", mpn: "MMBFJ201", manufacturer: "ON Semiconductor", category: .mosfetJfet,
                compatibleKinds: ["njfet"], summary: "40 V low-pinch-off N-channel JFET (SOT-23) — classic high-Z guitar & audio preamp input.",
                packageCode: .sot23, fixedValue: nil, fixedUnit: nil, pinout: [
                    RealPartPinMapping(pinNumber: 1, terminalName: "drain", label: "D"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "source", label: "S"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "gate", label: "G")
                ],
                ratings: RealPartRatings(maxVoltageV: 40, maxCurrentA: 0.05, maxPowerW: 0.225, rthJA: 550, maxTjC: 150, materialNote: "Audio JFET · Vp≈-0.8V"),
                simulation: .none, lcscCode: "C118678", typicalUnitPriceUSD: 0.24, tags: ["Audio", "JFET", "SOT-23"], source: .bundled, catalogRevision: catalogRevision
            )
        ]
    }

    // MARK: - 7. SMD Op-Amps & Comparators (with Live ELab GBW & Slew Rate Dynamics!)

    private static func smdOpAmpsAndAnalog() -> [RealPartSpec] {
        let soic8OpAmp = [
            RealPartPinMapping(pinNumber: 1, terminalName: "out", label: "OUT A"),
            RealPartPinMapping(pinNumber: 2, terminalName: "inverting", label: "IN- A"),
            RealPartPinMapping(pinNumber: 3, terminalName: "noninverting", label: "IN+ A"),
            RealPartPinMapping(pinNumber: 4, terminalName: "vminus", label: "V- / GND"),
            RealPartPinMapping(pinNumber: 8, terminalName: "vplus", label: "V+")
        ]
        let soic8Comparator = [
            RealPartPinMapping(pinNumber: 1, terminalName: "out", label: "OUT A"),
            RealPartPinMapping(pinNumber: 2, terminalName: "inverting", label: "IN- A"),
            RealPartPinMapping(pinNumber: 3, terminalName: "noninverting", label: "IN+ A"),
            RealPartPinMapping(pinNumber: 4, terminalName: "gnd", label: "GND"),
            RealPartPinMapping(pinNumber: 8, terminalName: "vcc", label: "VCC")
        ]
        return [
            RealPartSpec(
                id: "smd-ic-lm358dr", mpn: "LM358DR", manufacturer: "Texas Instruments", category: .opampAnalog,
                compatibleKinds: ["opamp"], summary: "Dual general-purpose single-supply op-amp (1 MHz GBW, 0.3 V/µs slew). Great for DC sensing & slow control.",
                packageCode: .soic8, fixedValue: nil, fixedUnit: nil, pinout: soic8OpAmp,
                ratings: RealPartRatings(maxVoltageV: 32, maxCurrentA: 0.04, maxPowerW: 0.5, rthJA: 120, maxTjC: 125, materialNote: "GBW 1 MHz · Slew 0.3 V/µs"),
                simulation: RealPartSimulationProfile(opamp: RealOpAmpPreset(gbwHz: 1_000_000, slewVPerS: 300_000)),
                lcscCode: "C7950", typicalUnitPriceUSD: 0.09, tags: ["JLCPCB Basic", "SMD Staple", "SOIC-8"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-ic-tl072idr", mpn: "TL072IDR", manufacturer: "Texas Instruments", category: .opampAnalog,
                compatibleKinds: ["opamp"], summary: "Low-noise JFET-input dual audio op-amp (3 MHz GBW, 13 V/µs slew) — crisp, fast audio & active filters.",
                packageCode: .soic8, fixedValue: nil, fixedUnit: nil, pinout: soic8OpAmp,
                ratings: RealPartRatings(maxVoltageV: 36, maxCurrentA: 0.04, maxPowerW: 0.68, rthJA: 112, maxTjC: 150, materialNote: "JFET Input · 3 MHz · 13 V/µs"),
                simulation: RealPartSimulationProfile(opamp: RealOpAmpPreset(gbwHz: 3_000_000, slewVPerS: 13_000_000)),
                lcscCode: "C6962", typicalUnitPriceUSD: 0.24, tags: ["JLCPCB Basic", "Audio", "JFET", "SOIC-8"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-ic-ne5532dr", mpn: "NE5532DR", manufacturer: "Texas Instruments", category: .opampAnalog,
                compatibleKinds: ["opamp"], summary: "Ultra-low-noise hi-fi audio op-amp (10 MHz GBW, 9 V/µs slew) — studio console standard.",
                packageCode: .soic8, fixedValue: nil, fixedUnit: nil, pinout: soic8OpAmp,
                ratings: RealPartRatings(maxVoltageV: 44, maxCurrentA: 0.06, maxPowerW: 0.8, rthJA: 105, maxTjC: 150, materialNote: "Hi-Fi · 10 MHz · 9 V/µs"),
                simulation: RealPartSimulationProfile(opamp: RealOpAmpPreset(gbwHz: 10_000_000, slewVPerS: 9_000_000)),
                lcscCode: "C7426", typicalUnitPriceUSD: 0.22, tags: ["Audio", "Hi-Fi", "Low Noise", "SOIC-8"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-ic-opa2134ua", mpn: "OPA2134UA", manufacturer: "Texas Instruments", category: .opampAnalog,
                compatibleKinds: ["opamp"], summary: "Audiophile FET-input op-amp (8 MHz GBW, 20 V/µs slew, ultra-low THD).",
                packageCode: .soic8, fixedValue: nil, fixedUnit: nil, pinout: soic8OpAmp,
                ratings: RealPartRatings(maxVoltageV: 36, maxCurrentA: 0.035, maxPowerW: 0.7, rthJA: 115, maxTjC: 150, materialNote: "Audiophile · 8 MHz · 20 V/µs"),
                simulation: RealPartSimulationProfile(opamp: RealOpAmpPreset(gbwHz: 8_000_000, slewVPerS: 20_000_000)),
                lcscCode: "C48980", typicalUnitPriceUSD: 3.10, tags: ["Audio", "Audiophile", "SOIC-8"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-ic-mcp6002", mpn: "MCP6002-I/SN", manufacturer: "Microchip", category: .opampAnalog,
                compatibleKinds: ["opamp"], summary: "Low-voltage 1.8–6 V rail-to-rail I/O op-amp (1 MHz GBW, 0.6 V/µs) for 3.3 V / 5 V battery circuits.",
                packageCode: .soic8, fixedValue: nil, fixedUnit: nil, pinout: soic8OpAmp,
                ratings: RealPartRatings(maxVoltageV: 6.0, maxCurrentA: 0.025, maxPowerW: 0.4, rthJA: 149, maxTjC: 125, materialNote: "Rail-to-Rail · 1 MHz · 0.6 V/µs"),
                simulation: RealPartSimulationProfile(opamp: RealOpAmpPreset(gbwHz: 1_000_000, slewVPerS: 600_000)),
                lcscCode: "C7377", typicalUnitPriceUSD: 0.35, tags: ["3.3V Logic", "Rail-to-Rail", "SOIC-8"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-ic-lm393dr", mpn: "LM393DR", manufacturer: "Texas Instruments", category: .opampAnalog,
                compatibleKinds: ["comparator"], summary: "Dual open-collector voltage comparator (2–36 V) for threshold detectors & zero-crossing circuits.",
                packageCode: .soic8, fixedValue: nil, fixedUnit: nil, pinout: soic8Comparator,
                ratings: RealPartRatings(maxVoltageV: 36, maxCurrentA: 0.02, maxPowerW: 0.5, rthJA: 120, maxTjC: 125, materialNote: "Dual Open-Collector Comparator"),
                simulation: .none, lcscCode: "C7953", typicalUnitPriceUSD: 0.08, tags: ["JLCPCB Basic", "Comparator", "SOIC-8"], source: .bundled, catalogRevision: catalogRevision
            )
        ]
    }

    // MARK: - 8. SMD Linear & LDO Regulators

    private static func smdRegulators() -> [RealPartSpec] {
        let sot223Reg = [
            RealPartPinMapping(pinNumber: 1, terminalName: "gnd", label: "GND/ADJ"),
            RealPartPinMapping(pinNumber: 2, terminalName: "out", label: "OUT (Tab)"),
            RealPartPinMapping(pinNumber: 3, terminalName: "in", label: "IN")
        ]
        let dpakReg = [
            RealPartPinMapping(pinNumber: 1, terminalName: "in", label: "IN"),
            RealPartPinMapping(pinNumber: 2, terminalName: "gnd", label: "GND (Tab)"),
            RealPartPinMapping(pinNumber: 3, terminalName: "out", label: "OUT")
        ]
        return [
            RealPartSpec(
                id: "smd-reg-ams1117-3v3", mpn: "AMS1117-3.3", manufacturer: "AMS", category: .regulator,
                compatibleKinds: ["ldo-regulator", "linear-regulator"], summary: "3.3 V, 1 A SOT-223 LDO linear regulator (1.1 V dropout, 15 V max in) — ubiquitous SMD rail staple.",
                packageCode: .sot223, fixedValue: 3.3, fixedUnit: "V", pinout: sot223Reg,
                ratings: RealPartRatings(maxVoltageV: 15, maxCurrentA: 1.0, maxPowerW: 1.2, rthJA: 90, maxTjC: 125, tolerancePct: 1.5, materialNote: "3.3V LDO · Dropout ~1.1V"),
                simulation: RealPartSimulationProfile(regulator: RealRegulatorPreset(dropoutV: 1.1, outputResistanceOhm: 0.1, currentLimitA: 1.0)),
                lcscCode: "C6186", typicalUnitPriceUSD: 0.06, tags: ["JLCPCB Basic", "SMD Staple", "SOT-223"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-reg-ams1117-5v0", mpn: "AMS1117-5.0", manufacturer: "AMS", category: .regulator,
                compatibleKinds: ["ldo-regulator", "linear-regulator"], summary: "5.0 V, 1 A SOT-223 LDO linear regulator (1.1 V dropout, 15 V max in).",
                packageCode: .sot223, fixedValue: 5.0, fixedUnit: "V", pinout: sot223Reg,
                ratings: RealPartRatings(maxVoltageV: 15, maxCurrentA: 1.0, maxPowerW: 1.2, rthJA: 90, maxTjC: 125, tolerancePct: 1.5, materialNote: "5.0V LDO · Dropout ~1.1V"),
                simulation: RealPartSimulationProfile(regulator: RealRegulatorPreset(dropoutV: 1.1, outputResistanceOhm: 0.1, currentLimitA: 1.0)),
                lcscCode: "C6187", typicalUnitPriceUSD: 0.06, tags: ["JLCPCB Basic", "SMD Staple", "SOT-223"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-reg-lm78m05", mpn: "LM78M05CDTX", manufacturer: "ON Semiconductor", category: .regulator,
                compatibleKinds: ["linear-regulator", "ldo-regulator"], summary: "5.0 V, 500 mA rugged DPAK linear regulator (up to 35 V input).",
                packageCode: .dpak, fixedValue: 5.0, fixedUnit: "V", pinout: dpakReg,
                ratings: RealPartRatings(maxVoltageV: 35, maxCurrentA: 0.5, maxPowerW: 2.5, rthJA: 50, maxTjC: 150, tolerancePct: 2, materialNote: "35V Max Input · 5V Reg"),
                simulation: RealPartSimulationProfile(regulator: RealRegulatorPreset(dropoutV: 2.0, outputResistanceOhm: 0.15, currentLimitA: 0.5)),
                lcscCode: "C21139", typicalUnitPriceUSD: 0.28, tags: ["Power SMD", "DPAK"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-reg-xc6206-3v3", mpn: "XC6206P332MR", manufacturer: "Torex", category: .regulator,
                compatibleKinds: ["ldo-regulator"], summary: "3.3 V, 200 mA ultra-low-quiescent (1 µA) SOT-23 LDO for battery-powered projects.",
                packageCode: .sot23, fixedValue: 3.3, fixedUnit: "V", pinout: [
                    RealPartPinMapping(pinNumber: 1, terminalName: "gnd", label: "GND"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "out", label: "VOUT"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "in", label: "VIN")
                ],
                ratings: RealPartRatings(maxVoltageV: 6.0, maxCurrentA: 0.2, maxPowerW: 0.25, rthJA: 400, maxTjC: 125, tolerancePct: 2, materialNote: "Low Iq 1µA · Dropout 0.25V"),
                simulation: RealPartSimulationProfile(regulator: RealRegulatorPreset(dropoutV: 0.25, outputResistanceOhm: 0.25, currentLimitA: 0.2)),
                lcscCode: "C5446", typicalUnitPriceUSD: 0.04, tags: ["JLCPCB Basic", "Low Power", "SOT-23"], source: .bundled, catalogRevision: catalogRevision
            )
        ]
    }

    // MARK: - 9. SMD Timers & Digital Logic

    private static func smdLogicAndTimers() -> [RealPartSpec] {
        let timer555Pins = [
            RealPartPinMapping(pinNumber: 1, terminalName: "gnd", label: "GND"),
            RealPartPinMapping(pinNumber: 2, terminalName: "trigger", label: "TRIG"),
            RealPartPinMapping(pinNumber: 3, terminalName: "out", label: "OUT"),
            RealPartPinMapping(pinNumber: 4, terminalName: "reset", label: "RST"),
            RealPartPinMapping(pinNumber: 5, terminalName: "control", label: "CTRL"),
            RealPartPinMapping(pinNumber: 6, terminalName: "threshold", label: "THRES"),
            RealPartPinMapping(pinNumber: 7, terminalName: "discharge", label: "DISCH"),
            RealPartPinMapping(pinNumber: 8, terminalName: "vcc", label: "VCC")
        ]
        return [
            RealPartSpec(
                id: "smd-ic-ne555dr", mpn: "NE555DR", manufacturer: "Texas Instruments", category: .logicTimer,
                compatibleKinds: ["timer555"], summary: "Classic bipolar 555 timer in SOIC-8 (4.5–16 V, 200 mA output drive).",
                packageCode: .soic8, fixedValue: nil, fixedUnit: nil, pinout: timer555Pins,
                ratings: RealPartRatings(maxVoltageV: 16, maxCurrentA: 0.2, maxPowerW: 0.6, rthJA: 110, maxTjC: 150, materialNote: "Bipolar 555 · 200 mA Out"),
                simulation: .none, lcscCode: "C46749", typicalUnitPriceUSD: 0.11, tags: ["JLCPCB Basic", "SMD Staple", "SOIC-8"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-ic-tlc555cdr", mpn: "TLC555CDR", manufacturer: "Texas Instruments", category: .logicTimer,
                compatibleKinds: ["timer555"], summary: "Low-power CMOS 555 timer in SOIC-8 (2–15 V, 2 MHz max, tiny supply current).",
                packageCode: .soic8, fixedValue: nil, fixedUnit: nil, pinout: timer555Pins,
                ratings: RealPartRatings(maxVoltageV: 15, maxCurrentA: 0.1, maxPowerW: 0.5, rthJA: 110, maxTjC: 150, materialNote: "CMOS 555 · Low Power"),
                simulation: .none, lcscCode: "C10703", typicalUnitPriceUSD: 0.34, tags: ["CMOS", "Low Power", "SOIC-8"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-ic-74hc595d", mpn: "SN74HC595DR", manufacturer: "Texas Instruments", category: .logicTimer,
                compatibleKinds: ["shift-register"], summary: "8-bit serial-in parallel-out shift register with output latches (SOIC-16, 2–6 V).",
                packageCode: .soic16, fixedValue: nil, fixedUnit: nil, pinout: [],
                ratings: RealPartRatings(maxVoltageV: 6.0, maxCurrentA: 0.07, maxPowerW: 0.5, rthJA: 85, maxTjC: 125, materialNote: "CMOS 8-Bit Shift Reg"),
                simulation: .none, lcscCode: "C5947", typicalUnitPriceUSD: 0.12, tags: ["JLCPCB Basic", "Digital", "SOIC-16"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-ic-cd4017bm", mpn: "CD4017BM96", manufacturer: "Texas Instruments", category: .logicTimer,
                compatibleKinds: ["decade-counter"], summary: "CMOS 10-stage decoded decade counter (3–15 V, SOIC-16) for LED chasers & sequencers.",
                packageCode: .soic16, fixedValue: nil, fixedUnit: nil, pinout: [],
                ratings: RealPartRatings(maxVoltageV: 15, maxCurrentA: 0.02, maxPowerW: 0.5, rthJA: 85, maxTjC: 125, materialNote: "CMOS Decade Counter"),
                simulation: .none, lcscCode: "C7516", typicalUnitPriceUSD: 0.15, tags: ["Digital", "SOIC-16"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-ic-74hc00d", mpn: "SN74HC00DR", manufacturer: "Texas Instruments", category: .logicTimer,
                compatibleKinds: ["logic-nand", "logic-and", "logic-or", "logic-nor", "logic-xor", "logic-xnor", "logic-not"],
                summary: "Quad 2-input high-speed CMOS logic gate IC (SOIC-14, 2–6 V).",
                packageCode: .soic14, fixedValue: nil, fixedUnit: nil, pinout: [],
                ratings: RealPartRatings(maxVoltageV: 6.0, maxCurrentA: 0.05, maxPowerW: 0.5, rthJA: 95, maxTjC: 125, materialNote: "74HC Logic · 2–6V"),
                simulation: .none, lcscCode: "C5594", typicalUnitPriceUSD: 0.09, tags: ["JLCPCB Basic", "Digital", "SOIC-14"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-ic-74hc74d", mpn: "SN74HC74DR", manufacturer: "Texas Instruments", category: .logicTimer,
                compatibleKinds: ["d-flipflop", "jk-flipflop", "t-flipflop", "binary-counter"],
                summary: "Dual positive-edge-triggered D flip-flop with preset & clear (SOIC-14, 2–6 V).",
                packageCode: .soic14, fixedValue: nil, fixedUnit: nil, pinout: [],
                ratings: RealPartRatings(maxVoltageV: 6.0, maxCurrentA: 0.05, maxPowerW: 0.5, rthJA: 95, maxTjC: 125, materialNote: "Dual D Flip-Flop"),
                simulation: .none, lcscCode: "C5960", typicalUnitPriceUSD: 0.11, tags: ["JLCPCB Basic", "Digital", "SOIC-14"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "smd-ic-cd4511bm", mpn: "CD4511BM96", manufacturer: "Texas Instruments", category: .logicTimer,
                compatibleKinds: ["bcd-decoder"], summary: "BCD-to-7-segment latch/decoder/driver (3–15 V, SOIC-16).",
                packageCode: .soic16, fixedValue: nil, fixedUnit: nil, pinout: [],
                ratings: RealPartRatings(maxVoltageV: 15, maxCurrentA: 0.025, maxPowerW: 0.5, rthJA: 85, maxTjC: 125, materialNote: "BCD 7-Seg Driver"),
                simulation: .none, lcscCode: "C21112", typicalUnitPriceUSD: 0.24, tags: ["Display", "SOIC-16"], source: .bundled, catalogRevision: catalogRevision
            )
        ]
    }

    // MARK: - 10. THT Breadboard Equivalents (for prototyping on solderless breadboard)

    private static func thtBreadboardEquivalents() -> [RealPartSpec] {
        let to92EBC = [
            RealPartPinMapping(pinNumber: 1, terminalName: "emitter", label: "E"),
            RealPartPinMapping(pinNumber: 2, terminalName: "base", label: "B"),
            RealPartPinMapping(pinNumber: 3, terminalName: "collector", label: "C")
        ]
        let to92CBE = [
            RealPartPinMapping(pinNumber: 1, terminalName: "collector", label: "C"),
            RealPartPinMapping(pinNumber: 2, terminalName: "base", label: "B"),
            RealPartPinMapping(pinNumber: 3, terminalName: "emitter", label: "E")
        ]
        let to220BCE = [
            RealPartPinMapping(pinNumber: 1, terminalName: "base", label: "B"),
            RealPartPinMapping(pinNumber: 2, terminalName: "collector", label: "C (Tab)"),
            RealPartPinMapping(pinNumber: 3, terminalName: "emitter", label: "E")
        ]
        return [
            RealPartSpec(
                id: "tht-bjt-2n3904", mpn: "2N3904", manufacturer: "ON Semiconductor", category: .bjt,
                compatibleKinds: ["npn"], summary: "Classic TO-92 breadboard NPN transistor (40 V, 200 mA, E-B-C pinout).",
                packageCode: .to92, fixedValue: nil, fixedUnit: nil, pinout: to92EBC,
                ratings: RealPartRatings(maxVoltageV: 40, maxCurrentA: 0.2, maxPowerW: 0.625, rthJA: 200, maxTjC: 150, materialNote: "TO-92 E-B-C · β≈200"),
                simulation: RealPartSimulationProfile(
                    bipolar: RealBipolarPreset(forwardBeta: 200, reverseBeta: 4.0, saturationCurrentA: 6.7e-15, earlyVoltageV: 74, cbeF: 8e-12, cbcF: 4e-12),
                    thermal: RealThermalPreset(rthJAKPerW: 200, cthJPerK: 0.02, alphaPerK: 0)
                ),
                lcscCode: "C465528", typicalUnitPriceUSD: 0.08, tags: ["Breadboard", "THT", "TO-92"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "tht-bjt-2n3906", mpn: "2N3906", manufacturer: "ON Semiconductor", category: .bjt,
                compatibleKinds: ["pnp"], summary: "Classic TO-92 breadboard PNP transistor (40 V, 200 mA, E-B-C pinout).",
                packageCode: .to92, fixedValue: nil, fixedUnit: nil, pinout: to92EBC,
                ratings: RealPartRatings(maxVoltageV: 40, maxCurrentA: 0.2, maxPowerW: 0.625, rthJA: 200, maxTjC: 150, materialNote: "TO-92 E-B-C · β≈180"),
                simulation: RealPartSimulationProfile(
                    bipolar: RealBipolarPreset(forwardBeta: 180, reverseBeta: 3.5, saturationCurrentA: 1.4e-14, earlyVoltageV: 60, cbeF: 10e-12, cbcF: 4.5e-12),
                    thermal: RealThermalPreset(rthJAKPerW: 200, cthJPerK: 0.02, alphaPerK: 0)
                ),
                lcscCode: "C465529", typicalUnitPriceUSD: 0.08, tags: ["Breadboard", "THT", "TO-92"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "tht-bjt-bc547b", mpn: "BC547B", manufacturer: "ON Semiconductor", category: .bjt,
                compatibleKinds: ["npn"], summary: "European TO-92 low-noise NPN transistor (45 V, 100 mA) — NOTE: reversed C-B-E pinout vs 2N3904!",
                packageCode: .to92, fixedValue: nil, fixedUnit: nil, pinout: to92CBE,
                ratings: RealPartRatings(maxVoltageV: 45, maxCurrentA: 0.1, maxPowerW: 0.5, rthJA: 250, maxTjC: 150, materialNote: "TO-92 C-B-E! · β≈290"),
                simulation: RealPartSimulationProfile(
                    bipolar: RealBipolarPreset(forwardBeta: 290, reverseBeta: 5.0, saturationCurrentA: 1.8e-14, earlyVoltageV: 80, cbeF: 9e-12, cbcF: 3.5e-12),
                    thermal: RealThermalPreset(rthJAKPerW: 250, cthJPerK: 0.02, alphaPerK: 0)
                ),
                lcscCode: "C118673", typicalUnitPriceUSD: 0.09, tags: ["Breadboard", "THT", "TO-92", "C-B-E"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "tht-bjt-tip31c", mpn: "TIP31C", manufacturer: "ON Semiconductor", category: .bjt,
                compatibleKinds: ["npn"], summary: "100 V, 3 A TO-220 NPN power transistor for breadboard audio & motor driver stages.",
                packageCode: .to220, fixedValue: nil, fixedUnit: nil, pinout: to220BCE,
                ratings: RealPartRatings(maxVoltageV: 100, maxCurrentA: 3.0, maxPowerW: 40.0, rthJA: 62.5, maxTjC: 150, materialNote: "TO-220 B-C-E · 2W bare / 40W HS"),
                simulation: RealPartSimulationProfile(
                    bipolar: RealBipolarPreset(forwardBeta: 65, reverseBeta: 2.0, saturationCurrentA: 8e-13, earlyVoltageV: 55, cbeF: 180e-12, cbcF: 45e-12),
                    thermal: RealThermalPreset(rthJAKPerW: 62.5, cthJPerK: 0.35, alphaPerK: 0)
                ),
                lcscCode: "C74494", typicalUnitPriceUSD: 0.55, tags: ["Breadboard", "THT", "TO-220", "Audio"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "tht-bjt-tip32c", mpn: "TIP32C", manufacturer: "ON Semiconductor", category: .bjt,
                compatibleKinds: ["pnp"], summary: "100 V, 3 A TO-220 PNP complementary partner to TIP31C.",
                packageCode: .to220, fixedValue: nil, fixedUnit: nil, pinout: to220BCE,
                ratings: RealPartRatings(maxVoltageV: 100, maxCurrentA: 3.0, maxPowerW: 40.0, rthJA: 62.5, maxTjC: 150, materialNote: "TO-220 B-C-E · 2W bare / 40W HS"),
                simulation: RealPartSimulationProfile(
                    bipolar: RealBipolarPreset(forwardBeta: 60, reverseBeta: 2.0, saturationCurrentA: 9e-13, earlyVoltageV: 50, cbeF: 190e-12, cbcF: 50e-12),
                    thermal: RealThermalPreset(rthJAKPerW: 62.5, cthJPerK: 0.35, alphaPerK: 0)
                ),
                lcscCode: "C74495", typicalUnitPriceUSD: 0.58, tags: ["Breadboard", "THT", "TO-220", "Audio"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "tht-mos-irlz44n", mpn: "IRLZ44NPBF", manufacturer: "Infineon", category: .mosfetJfet,
                compatibleKinds: ["nmos"], summary: "55 V, 47 A logic-level TO-220 N-MOSFET (Rds_on 22 mΩ) — breadboard power switching icon.",
                packageCode: .to220, fixedValue: nil, fixedUnit: nil, pinout: [
                    RealPartPinMapping(pinNumber: 1, terminalName: "gate", label: "G"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "drain", label: "D (Tab)"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "source", label: "S")
                ],
                ratings: RealPartRatings(maxVoltageV: 55, maxCurrentA: 47, maxPowerW: 110, rthJA: 62, maxTjC: 175, materialNote: "TO-220 Logic-Level · 22mΩ"),
                simulation: .none, lcscCode: "C2507", typicalUnitPriceUSD: 0.85, tags: ["Breadboard", "THT", "TO-220"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "tht-ic-lm358n", mpn: "LM358P", manufacturer: "Texas Instruments", category: .opampAnalog,
                compatibleKinds: ["opamp"], summary: "DIP-8 breadboard dual op-amp (1 MHz GBW, 0.3 V/µs slew).",
                packageCode: .dip8, fixedValue: nil, fixedUnit: nil, pinout: [
                    RealPartPinMapping(pinNumber: 1, terminalName: "out", label: "OUT A"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "inverting", label: "IN- A"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "noninverting", label: "IN+ A"),
                    RealPartPinMapping(pinNumber: 4, terminalName: "vminus", label: "V- / GND"),
                    RealPartPinMapping(pinNumber: 8, terminalName: "vplus", label: "V+")
                ],
                ratings: RealPartRatings(maxVoltageV: 32, maxCurrentA: 0.04, maxPowerW: 0.5, rthJA: 100, maxTjC: 125, materialNote: "DIP-8 · 1 MHz · 0.3 V/µs"),
                simulation: RealPartSimulationProfile(opamp: RealOpAmpPreset(gbwHz: 1_000_000, slewVPerS: 300_000)),
                lcscCode: "C7951", typicalUnitPriceUSD: 0.25, tags: ["Breadboard", "THT", "DIP-8"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "tht-ic-ne555p", mpn: "NE555P", manufacturer: "Texas Instruments", category: .logicTimer,
                compatibleKinds: ["timer555"], summary: "Classic DIP-8 breadboard 555 timer IC.",
                packageCode: .dip8, fixedValue: nil, fixedUnit: nil, pinout: [
                    RealPartPinMapping(pinNumber: 1, terminalName: "gnd", label: "GND"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "trigger", label: "TRIG"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "out", label: "OUT"),
                    RealPartPinMapping(pinNumber: 4, terminalName: "reset", label: "RST"),
                    RealPartPinMapping(pinNumber: 5, terminalName: "control", label: "CTRL"),
                    RealPartPinMapping(pinNumber: 6, terminalName: "threshold", label: "THRES"),
                    RealPartPinMapping(pinNumber: 7, terminalName: "discharge", label: "DISCH"),
                    RealPartPinMapping(pinNumber: 8, terminalName: "vcc", label: "VCC")
                ],
                ratings: RealPartRatings(maxVoltageV: 16, maxCurrentA: 0.2, maxPowerW: 0.6, rthJA: 100, maxTjC: 150, materialNote: "DIP-8 555 Timer"),
                simulation: .none, lcscCode: "C7593", typicalUnitPriceUSD: 0.28, tags: ["Breadboard", "THT", "DIP-8"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "tht-reg-lm7805", mpn: "L7805CV", manufacturer: "STMicroelectronics", category: .regulator,
                compatibleKinds: ["linear-regulator", "ldo-regulator"], summary: "5 V, 1.5 A classic TO-220 linear regulator (up to 35 V input).",
                packageCode: .to220, fixedValue: 5.0, fixedUnit: "V", pinout: [
                    RealPartPinMapping(pinNumber: 1, terminalName: "in", label: "IN"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "gnd", label: "GND (Tab)"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "out", label: "OUT")
                ],
                ratings: RealPartRatings(maxVoltageV: 35, maxCurrentA: 1.5, maxPowerW: 15, rthJA: 50, maxTjC: 125, materialNote: "TO-220 5V Linear Reg"),
                simulation: .none, lcscCode: "C4761", typicalUnitPriceUSD: 0.45, tags: ["Breadboard", "THT", "TO-220"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "tht-dio-1n4148", mpn: "1N4148", manufacturer: "ON Semiconductor", category: .diode,
                compatibleKinds: ["diode"], summary: "Classic DO-35 glass fast switching diode (100 V, 200 mA).",
                packageCode: .do41, fixedValue: nil, fixedUnit: nil, pinout: [
                    RealPartPinMapping(pinNumber: 1, terminalName: "anode", label: "A"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "cathode", label: "K (band)")
                ],
                ratings: RealPartRatings(maxVoltageV: 100, maxCurrentA: 0.2, maxPowerW: 0.5, rthJA: 250, maxTjC: 175, materialNote: "Fast Signal Diode"),
                simulation: RealPartSimulationProfile(thermal: RealThermalPreset(rthJAKPerW: 250, cthJPerK: 0.015, alphaPerK: 0)),
                lcscCode: "C727100", typicalUnitPriceUSD: 0.03, tags: ["Breadboard", "THT"], source: .bundled, catalogRevision: catalogRevision
            ),
            RealPartSpec(
                id: "tht-led-5mm-red", mpn: "WP7113ID", manufacturer: "Kingbright", category: .led,
                compatibleKinds: ["led", "red-led"], summary: "Classic 5 mm through-hole Red LED (long leg = Anode, flat rim = Cathode).",
                packageCode: .led5mm, fixedValue: nil, fixedUnit: nil, pinout: [
                    RealPartPinMapping(pinNumber: 1, terminalName: "anode", label: "A (Long Leg)"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "cathode", label: "K (Flat Rim)")
                ],
                ratings: RealPartRatings(maxVoltageV: 5.0, maxCurrentA: 0.025, maxPowerW: 0.075, maxTjC: 85, materialNote: "5mm Red · Vf ≈ 2.0 V"),
                simulation: .none, lcscCode: "C434409", typicalUnitPriceUSD: 0.06, tags: ["Breadboard", "THT", "5mm"], source: .bundled, catalogRevision: catalogRevision
            )
        ]
    }
}

// MARK: - Persistent My Parts Bin & Custom Parts Store

@MainActor
final class PartsBinStore: ObservableObject {
    static let shared = PartsBinStore()

    @Published private(set) var binEntries: [String: PartsBinEntry] = [:]
    @Published private(set) var customParts: [RealPartSpec] = []
    @Published private(set) var lastBuildDeduction: BinBuildDeduction? = nil

    nonisolated static let lowStockThreshold: Int = 5

    private let dataDirectory: URL
    private var binURL: URL { dataDirectory.appendingPathComponent("parts-bin.json") }
    private var customPartsURL: URL { dataDirectory.appendingPathComponent("custom-parts.json") }

    init(dataDirectory: URL? = nil) {
        if let dir = dataDirectory {
            self.dataDirectory = dir
        } else if let override = ProcessInfo.processInfo.environment["MACELAB_DATA_DIR"], !override.isEmpty {
            self.dataDirectory = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            self.dataDirectory = appSupport.appendingPathComponent("MacELab", isDirectory: true)
        }
        loadFromDisk()
    }

    var allParts: [RealPartSpec] {
        CuratedRealPartLibrary.allBundledParts + customParts
    }

    var totalBinPartTypes: Int {
        binEntries.values.filter { $0.quantityOnHand > 0 }.count
    }

    var totalBinUnitCount: Int {
        binEntries.values.reduce(0) { $0 + max(0, $1.quantityOnHand) }
    }

    func lowStockPartIDs(threshold: Int = PartsBinStore.lowStockThreshold) -> Set<String> {
        Set(binEntries.values.filter { $0.quantityOnHand > 0 && $0.quantityOnHand <= threshold }.map(\.partID))
    }

    func isLowStock(partID: String, threshold: Int = PartsBinStore.lowStockThreshold) -> Bool {
        let q = quantityInBin(partID: partID)
        return q > 0 && q <= threshold
    }

    /// Deducts parts required to build `boardCount` physical boards from My Parts Bin (with 1-click undo).
    @discardableResult
    func consumePartsForBuild(rows: [SmartBOMRow], boardCount: Int = 1, projectTitle: String) -> BinBuildDeduction {
        let boards = max(1, boardCount)
        var deducted: [String: Int] = [:]
        for row in rows {
            guard let pid = row.realPartID, let existing = binEntries[pid], existing.quantityOnHand > 0 else { continue }
            let needed = row.quantity * boards
            let actualDeduct = min(existing.quantityOnHand, needed)
            if actualDeduct > 0 {
                var updated = existing
                updated.quantityOnHand -= actualDeduct
                binEntries[pid] = updated
                deducted[pid, default: 0] += actualDeduct
            }
        }
        saveBin()
        let record = BinBuildDeduction(id: UUID(), projectTitle: projectTitle, boardCount: boards, deductedByPartID: deducted)
        if !deducted.isEmpty {
            lastBuildDeduction = record
        }
        return record
    }

    @discardableResult
    func undoLastBuildDeduction() -> Bool {
        guard let last = lastBuildDeduction else { return false }
        for (pid, qty) in last.deductedByPartID {
            var entry = binEntries[pid] ?? PartsBinEntry(partID: pid, quantityOnHand: 0, locationLabel: "", notes: "", isFavorite: false)
            entry.quantityOnHand += qty
            binEntries[pid] = entry
        }
        lastBuildDeduction = nil
        saveBin()
        return true
    }

    /// Exports My Parts Bin inventory as a round-trippable CSV backup.
    func exportBinCSV() -> String {
        func esc(_ s: String) -> String { "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\"" }
        var lines = ["MPN,Manufacturer,LCSC Part #,Package,Category,Quantity,Location,Notes"]
        let partsByID = Dictionary(allParts.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let sortedEntries = binEntries.values.filter { $0.quantityOnHand > 0 }.sorted {
            (partsByID[$0.partID]?.mpn ?? $0.partID) < (partsByID[$1.partID]?.mpn ?? $1.partID)
        }
        for e in sortedEntries {
            guard let p = partsByID[e.partID] else { continue }
            lines.append([
                esc(p.mpn),
                esc(p.manufacturer),
                esc(p.lcscCode ?? ""),
                esc(p.packageCode.rawValue),
                esc(p.category.rawValue),
                "\(e.quantityOnHand)",
                esc(e.locationLabel),
                esc(e.notes)
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    func part(id: String) -> RealPartSpec? {
        allParts.first(where: { $0.id == id })
    }

    func parts(compatibleWithKind kind: String, smdOnly: Bool = false, inBinOnly: Bool = false) -> [RealPartSpec] {
        let normalizedKind = kind.lowercased()
        return allParts.filter { part in
            let kindOK = part.compatibleKinds.contains(normalizedKind)
                || (normalizedKind.contains("led") && part.category == .led)
            guard kindOK else { return false }
            if smdOnly && !part.isSMD { return false }
            if inBinOnly && !isInBin(partID: part.id) { return false }
            return true
        }
    }

    func quantityInBin(partID: String) -> Int {
        binEntries[partID]?.quantityOnHand ?? 0
    }

    func isInBin(partID: String) -> Bool {
        quantityInBin(partID: partID) > 0
    }

    func entry(for partID: String) -> PartsBinEntry? {
        binEntries[partID]
    }

    func setBinEntry(partID: String, quantity: Int, location: String? = nil, notes: String? = nil, isFavorite: Bool? = nil) {
        let clamped = max(0, quantity)
        let prev = binEntries[partID]
        let finalLoc = location ?? prev?.locationLabel ?? ""
        let finalNotes = notes ?? prev?.notes ?? ""
        let finalFav = isFavorite ?? prev?.isFavorite ?? false

        if clamped == 0 && finalLoc.isEmpty && finalNotes.isEmpty && !finalFav {
            binEntries.removeValue(forKey: partID)
        } else {
            binEntries[partID] = PartsBinEntry(
                partID: partID,
                quantityOnHand: clamped,
                locationLabel: finalLoc,
                notes: finalNotes,
                isFavorite: finalFav
            )
        }
        saveBin()
    }

    func adjustQuantity(partID: String, delta: Int) {
        let current = quantityInBin(partID: partID)
        let existing = binEntries[partID]
        setBinEntry(
            partID: partID,
            quantity: max(0, current + delta),
            location: existing?.locationLabel,
            notes: existing?.notes,
            isFavorite: existing?.isFavorite
        )
    }

    func toggleFavorite(partID: String) {
        let existing = binEntries[partID]
        setBinEntry(
            partID: partID,
            quantity: existing?.quantityOnHand ?? 0,
            location: existing?.locationLabel,
            notes: existing?.notes,
            isFavorite: !(existing?.isFavorite ?? false)
        )
    }

    func applyStarterKit(_ kit: StarterKitPreset) {
        for pid in kit.partIDs {
            let existing = binEntries[pid]
            let newQty = max(existing?.quantityOnHand ?? 0, kit.defaultQuantity)
            let loc = (existing?.locationLabel.isEmpty == false) ? existing!.locationLabel : kit.defaultLocation
            binEntries[pid] = PartsBinEntry(
                partID: pid,
                quantityOnHand: newQty,
                locationLabel: loc,
                notes: existing?.notes ?? "",
                isFavorite: existing?.isFavorite ?? false
            )
        }
        saveBin()
    }

    func clearBin() {
        binEntries.removeAll()
        lastBuildDeduction = nil
        saveBin()
    }

    func addCustomPart(_ part: RealPartSpec, addToBinQty: Int = 0, location: String = "Custom Drawer", syncZeroQuantity: Bool = false) {
        customParts.removeAll(where: { $0.id == part.id })
        customParts.append(part)
        saveCustomParts()
        if addToBinQty > 0 || syncZeroQuantity {
            setBinEntry(partID: part.id, quantity: addToBinQty, location: location)
        }
    }

    func deleteCustomPart(id: String) {
        customParts.removeAll(where: { $0.id == id })
        binEntries.removeValue(forKey: id)
        if let last = lastBuildDeduction {
            var remaining = last.deductedByPartID
            remaining.removeValue(forKey: id)
            lastBuildDeduction = remaining.isEmpty
                ? nil
                : BinBuildDeduction(id: last.id, projectTitle: last.projectTitle, boardCount: last.boardCount, deductedByPartID: remaining)
        }
        saveCustomParts()
        saveBin()
    }

    /// Exports all user-created custom parts as pretty-printed JSON for backup or sharing.
    func exportCustomPartsJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(customParts)
    }

    /// Imports custom parts from a MacELab JSON library file (merges by part ID, avoiding bundled ID collisions) and returns the count imported.
    @discardableResult
    func importCustomPartsJSON(_ data: Data) throws -> Int {
        let decoded = try JSONDecoder().decode([RealPartSpec].self, from: data)
        let bundledIDs = Set(CuratedRealPartLibrary.allBundledParts.map(\.id))
        for rawPart in decoded {
            let resolvedID = bundledIDs.contains(rawPart.id) ? "custom-import-\(rawPart.id)" : rawPart.id
            let safePart = RealPartSpec(
                id: resolvedID,
                mpn: rawPart.mpn,
                manufacturer: rawPart.manufacturer,
                category: rawPart.category,
                compatibleKinds: rawPart.compatibleKinds,
                summary: rawPart.summary,
                packageCode: rawPart.packageCode,
                fixedValue: rawPart.fixedValue,
                fixedUnit: rawPart.fixedUnit,
                pinout: rawPart.pinout,
                ratings: rawPart.ratings,
                simulation: rawPart.simulation,
                lcscCode: rawPart.lcscCode,
                typicalUnitPriceUSD: rawPart.typicalUnitPriceUSD,
                tags: rawPart.tags,
                source: .custom,
                catalogRevision: rawPart.catalogRevision
            )
            customParts.removeAll(where: { $0.id == safePart.id })
            customParts.append(safePart)
        }
        saveCustomParts()
        return decoded.count
    }

    // MARK: - Persistence

    private var batchDepth: Int = 0
    private var pendingBinSave = false
    private var pendingCustomPartsSave = false

    /// Coalesces multiple bin / custom-part mutations (CSV imports, wizard batch stocking) into a single disk write.
    func performBatch(_ body: () -> Void) {
        batchDepth += 1
        defer {
            batchDepth = max(0, batchDepth - 1)
            if batchDepth == 0 {
                if pendingCustomPartsSave {
                    pendingCustomPartsSave = false
                    writeCustomPartsToDisk()
                }
                if pendingBinSave {
                    pendingBinSave = false
                    writeBinToDisk()
                }
            }
        }
        body()
    }

    private func loadFromDisk() {
        if let data = try? Data(contentsOf: binURL),
           let decoded = try? JSONDecoder().decode([String: PartsBinEntry].self, from: data) {
            binEntries = decoded
        }
        if let data = try? Data(contentsOf: customPartsURL),
           let decoded = try? JSONDecoder().decode([RealPartSpec].self, from: data) {
            var seen = Set<String>()
            var deduped: [RealPartSpec] = []
            for p in decoded.reversed() where seen.insert(p.id).inserted {
                deduped.append(p)
            }
            customParts = deduped.reversed()
        }
    }

    private func saveBin() {
        if batchDepth > 0 {
            pendingBinSave = true
            return
        }
        writeBinToDisk()
    }

    private func saveCustomParts() {
        if batchDepth > 0 {
            pendingCustomPartsSave = true
            return
        }
        writeCustomPartsToDisk()
    }

    private func writeBinToDisk() {
        try? FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(binEntries) {
            try? data.write(to: binURL, options: .atomic)
        }
    }

    private func writeCustomPartsToDisk() {
        try? FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(customParts) {
            try? data.write(to: customPartsURL, options: .atomic)
        }
    }
}
