// Copyright (c) 2026 Kevin Lee. Licensed under the GNU GPL v3. See LICENSE.

import XCTest
@testable import WorkspaceCore

final class WorkspaceTests: XCTestCase {
    private func panels(scale: Double = 1) -> [Display] {
        let main = Rect(0, 0, 1920 / scale, 1080 / scale)
        let pad = Rect(0, main.height, main.width, 515 / scale)
        return [
            Display(.init(key: "A", vendor: 0x0dae, product: 0x14d5), frame: main,
                    visible: main, builtIn: true, primary: true, scale: scale),
            Display(.init(key: "B", vendor: 0x09e5, product: 0x087f), frame: pad,
                    visible: pad, builtIn: false, scale: scale),
        ]
    }

    private func routed(_ displays: [Display], confirmed: Bool = true) throws -> [Display] {
        try Display.checkingRoutes(displays, online: displays.map(\.identity)) { _, _ in confirmed }
    }

    func testBothMarkersAndPlacement() throws {
        for scale in [1.0, 1.5] {
            let rows = try routed(panels(scale: scale))
            let proposal = try PairingProposal(rows)
            XCTAssertThrowsError(try proposal.confirm(markers: [.upper], current: rows))
            let pairing = try proposal.confirm(markers: [.lower, .upper], current: rows)
            for edge in BarEdge.allCases {
                let pair = try pairing.resolve(rows, reserved: 30, edge: edge)
                XCTAssertEqual(pair.work(.upper), rows[0].visible)
                let work = pair.work(.lower)
                for zone in Zone.allCases {
                    let frame = zone.frame(in: work)
                    XCTAssertTrue(rows[1].visible.contains(frame))
                    XCTAssertEqual(pair.owner(of: frame), .lower)
                    XCTAssertEqual(frame.overlap(try XCTUnwrap(pair.band)), 0)
                }
                let thirds = [Zone.leftThird, .centerThird, .rightThird].map { $0.frame(in: work) }
                XCTAssertEqual(thirds[0].maxX, thirds[1].x)
                XCTAssertEqual(thirds[1].maxX, thirds[2].x)
                XCTAssertEqual(thirds[2].maxX, work.maxX)
            }
        }
    }

    func testDoNotGuessByPosition() throws {
        let rows = try routed(panels())
        let pairing = try Pairing.propose(rows)
        XCTAssertThrowsError(try pairing.resolve(panels()))
        XCTAssertThrowsError(try Pairing.propose(routed(panels(), confirmed: false)))
        for change in [
            { (d: inout [Display]) in d[0].identity = .init(key: "A", vendor: 0x4c83, product: 0x4143) },
            { $0[1].identity = .init(key: "B", vendor: 0x09e5, product: 0x085f) },
            { $0[1].builtIn = true }, { $0[1].mirrored = true }, { $0[1].rotation = 90 },
            { $0[1].identity = $0[0].identity }, { $0[1].frame = $0[0].frame },
        ] {
            var altered = panels()
            change(&altered)
            XCTAssertThrowsError(try Pairing.propose(routed(altered)))
        }
        var stale = rows
        stale[1].scale = 2
        XCTAssertThrowsError(try pairing.resolve(stale))
        XCTAssertThrowsError(try pairing.resolve([rows[0]]))
    }

    func testSwapAndUndo() throws {
        final class Port: WorkspacePort {
            var desktop: Desktop
            init(_ desktop: Desktop) { self.desktop = desktop }
            func context() -> Context { desktop.context }
            func snapshot() -> Desktop { desktop }
            func read(_ id: WindowID) throws -> Window { try XCTUnwrap(desktop.window(id)) }
            func setFrame(_ frame: Rect, for id: WindowID, in context: Context) throws {
                XCTAssertEqual(context, desktop.context)
                let index = try XCTUnwrap(desktop.windows.firstIndex { $0.id == id })
                desktop.windows[index].frame = frame
            }
            func currentFocus() -> WindowID? { desktop.focus }
            func focus(_ id: WindowID, in context: Context, activate: Bool) { desktop.focus = id }
        }
        let rows = try routed(panels())
        let pair = try Pairing.propose(rows).resolve(rows, reserved: 48)
        let upper = Window(.init(pid: 42, token: 1), app: "editor", frame: pair.work(.upper))
        let lower = Window(.init(pid: 42, token: 2), app: "editor", frame: pair.work(.lower))
        let port = Port(Desktop(context: Context(epoch: 1, pair: pair), windows: [upper, lower], focus: upper.id))
        let workspace = Workspace(port: port, generation: 1)
        XCTAssertEqual(try workspace.perform(.swap).moved, 2)
        XCTAssertEqual(try port.read(upper.id).frame, lower.frame)
        XCTAssertEqual(try port.read(lower.id).frame, upper.frame)
        XCTAssertEqual(try workspace.perform(.undo).moved, 2)
        XCTAssertEqual(port.desktop.windows, [upper, lower])
    }

    func testRecoveryIsNotEnabledOnUntestedSystems() throws {
        let rows = try routed(panels())
        let pairing = try Pairing.propose(rows)
        func screens(_ displays: [Display], _ major: Int) -> RescueScreens {
            .init(active: displays, online: displays.map(\.identity), systemMajor: major, separateSpaces: false)
        }
        XCTAssertThrowsError(try PairedScreens(screens(rows, 26), binding: pairing, epoch: 1, now: 1))
        let ready = try PairedScreens(screens(rows, 13), binding: pairing, epoch: 1, now: 1)
        let lost = try ready.removingLower(screens([rows[0]], 13), binding: pairing, epoch: 2, now: 2)
        let frame = try lost.destination(for: Rect(200, 1100, 600, 300))
        XCTAssertTrue(rows[0].visible.contains(frame))
        XCTAssertThrowsError(try lost.destination(for: Rect(0, 0, 600, 300)))
    }

    func testBatterySnapshot() {
        var sample: [String: Any] = ["BatteryInstalled": true, "CurrentCapacity": 64013,
                                     "MaxCapacity": 80000, "IsCharging": false]
        func report() -> [String] { NotebookStatus.batteryStatus(sample) }
        XCTAssertEqual(report(), ["Battery: 64013/80000 (80%), charging flag: off"])
        sample["IsCharging"] = 1
        XCTAssertEqual(report(), ["Battery: 64013/80000 (80%), charging flag: unknown"])
        for invalid in [false, -1, 80001, UInt64.max, 80.0, "80"] as [Any] {
            sample["CurrentCapacity"] = invalid
            XCTAssertEqual(report(), ["Battery: capacity unknown, charging flag: unknown"])
        }
        sample["CurrentCapacity"] = 0
        XCTAssertEqual(report(), ["Battery: 0/80000 (0%), charging flag: unknown"])
        sample["MaxCapacity"] = 0
        XCTAssertEqual(report(), ["Battery: capacity unknown, charging flag: unknown"])
        sample["BatteryInstalled"] = false
        XCTAssertEqual(report(), ["Battery: not installed"])
        XCTAssertEqual(NotebookStatus.batteryStatus([:]), ["Battery: unknown"])
    }

    func testExternalPowerAndCurrent() {
        var sample: [String: Any] = ["BatteryInstalled": true, "IsCharging": false,
            "ExternalConnected": true, "ExternalChargeCapable": true, "Amperage": -375]
        func report() -> [String] { NotebookStatus.batteryStatus(sample) }
        let negative = ["Battery: capacity unknown, charging flag: off",
                        "External power: connected, charge capable", "Reported battery current: -375 mA"]
        XCTAssertEqual(report(), negative)
        sample["Amperage"] = UInt32(bitPattern: -375)
        XCTAssertEqual(report(), negative)
        sample["ExternalChargeCapable"] = false
        sample["Amperage"] = 0
        XCTAssertEqual(report().last, "Reported battery current: 0 mA")
        XCTAssertEqual(report()[1], "External power: connected, not charge capable")
        sample["ExternalConnected"] = false
        sample["Amperage"] = 450
        XCTAssertEqual(report()[1], "External power: disconnected")
        XCTAssertEqual(report().last, "Reported battery current: 450 mA")
        sample["ExternalConnected"] = 1
        for invalid in [false, "12", -32769, 32768, UInt64.max, UInt64(UInt32.max) + 1, 3.5] as [Any] {
            sample["Amperage"] = invalid
            XCTAssertEqual(report(), [negative[0]])
        }
        sample["Amperage"] = 250
        sample["BatteryInstalled"] = false
        XCTAssertEqual(report(), ["Battery: not installed"])
    }

    func testAsusHotkeyState() {
        var smc: [String: Any] = ["AsusSMC-Version": "1.5.2"]
        func report() -> [String] { NotebookStatus.lines(smc: smc, core: [:], touch: [:]) }
        let absent = report()
        for value in [0, 1, "false", NSNull()] as [Any] {
            smc["FnLock"] = value
            smc["IsTouchpadEnabled"] = value
            smc["BatteryConservativeMode"] = value
            XCTAssertEqual(report(), absent)
        }
        for enabled in [false, true] {
            smc["FnLock"] = enabled
            smc["IsTouchpadEnabled"] = enabled
            smc["BatteryConservativeMode"] = enabled
            let lines = report()
            XCTAssertTrue(lines.contains(enabled ? "Fn Lock: on" : "Fn Lock: off"))
            XCTAssertTrue(lines.contains(enabled ? "AsusSMC trackpad: enabled" : "AsusSMC trackpad: disabled"))
            XCTAssertTrue(lines.contains(enabled ? "Last charge limit request: 80%" : "Last charge limit request: 100%"))
        }
        smc["AsusSMC-Version"] = "1.5.1"
        XCTAssertEqual(report(), NotebookStatus.lines(smc: [:], core: [:], touch: [:]))
    }

    func testDriverStatus() {
        var smc: [String: Any] = ["AsusSMC-Version": "1.5.2", "FanCount": 2, "FanSpeedMethod": "RTAH",
            "FanMode": 1, "FanControlSupported": true, "Fan0RPM": 0, "Fan1RPM": 3650,
            "ScreenPadSupported": true, "ScreenPadEnabled": true, "ScreenPadBrightness": 0]
        let core: [String: Any] = ["VersionInfo": "1.1.0", "StockInputVersion": "2.9.1 RELEASE",
            "InputCoreStatus": "stock-core-ready", "TouchRouteStatus": "stock-HID-ready",
            "TouchRoutesReady": true, "TouchCallbacksRegistered": true]
        var touch: [String: Any] = ["VersionInfo": "1.1.0", "TouchMappingBackend": "stock-native-routes",
            "CallbacksRegistered": true, "NotificationStatus": "registered",
            "TouchscreenNotifierRegistered": true, "TouchpadNotifierRegistered": true]
        var panels: [[String: Any]] = []
        func report() -> [String] { NotebookStatus.lines(smc: smc, core: core, touch: touch, panels: panels) }
        XCTAssertEqual(report(), ["ScreenPad: on, brightness 0/255", "Last fan request: Full Speed",
                                  "Fan 1: 0 RPM", "Fan 2: 3650 RPM", "DuoLink: input hooks registered",
                                  "ScreenPad touch: route not confirmed"])
        let pad: [String: Any] = ["TouchMappingRole": "ScreenPad", "TouchMappingBackend": "stock-native-routes",
            "TouchMappingRevision": 4, "TouchMappingTouchReports": 63, "TouchMappingPenReports": 1,
            "TouchMappingRepositions": 4, "TouchMappingLastX": 123456]
        panels = [pad]
        let sample = "ScreenPad sample: 63 touch, 1 pen, 4 repositions"
        XCTAssertEqual(report().last, sample)
        XCTAssertFalse(report().joined().contains("123456"))
        panels = [pad, pad]
        XCTAssertEqual(report().last, "ScreenPad touch: route not confirmed")
        panels[0]["TouchMappingRole"] = "main"
        panels[0]["TouchMappingPenReports"] = 0
        panels[0]["TouchMappingTouchReports"] = 64
        XCTAssertEqual(Array(report().suffix(2)), [sample, "Main screen sample: 64 touch, 0 pen, 4 repositions"])
        for invalid in [true, -1, 1.0, UInt64.max, "1"] as [Any] {
            panels[0]["TouchMappingPenReports"] = invalid
            XCTAssertEqual(report().last, "Main screen: no report sample")
        }
        panels[0]["TouchMappingStatus"] = "ambiguous-display"
        XCTAssertEqual(report().last, "Main screen touch: ambiguous display")
        panels[0]["TouchMappingRevision"] = 3
        XCTAssertEqual(report().last, "Main screen touch: route not confirmed")
        smc["ScreenPadEnabled"] = false
        smc["FanECReady"] = false
        smc["Fan0RPM"] = true
        smc["Fan1RPM"] = 0xffff
        touch["CallbacksRegistered"] = 1
        XCTAssertEqual(report(), ["ScreenPad: off", "Fan controller: not ready", "Fan 1: unknown",
                                  "Fan 2: unknown", "DuoLink: input hooks not confirmed"])
        smc["AsusSMC-Version"] = "1.5.1"
        touch["VersionInfo"] = "1.0.0"
        XCTAssertEqual(report(), ["AsusSMC 1.5.2: missing, ambiguous or different version",
                                  "DuoLink 1.1.0: missing or mismatched pair"])
    }
}
