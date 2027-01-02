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
}
