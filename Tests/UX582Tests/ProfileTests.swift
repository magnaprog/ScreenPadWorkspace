// Copyright (c) 2026 Kevin Lee. Licensed under the GNU GPL v3. See LICENSE.

import XCTest
@testable import WorkspaceCore

final class ProfileTests: XCTestCase {
    func testDefaultBuildKeepsItsPanelPair() throws {
        let main = Rect(0, 0, 1920, 1080)
        let pad = Rect(0, 1080, 1920, 550)
        var screens = [
            Display(.init(key: "A", vendor: 0x4c83, product: 0x4143), frame: main,
                    visible: main, builtIn: true, primary: true, scale: 2),
            Display(.init(key: "B", vendor: 0x09e5, product: 0x085f), frame: pad,
                    visible: pad, builtIn: false, scale: 2),
        ]
        func propose() throws -> Pairing {
            let rows = try Display.checkingRoutes(screens, online: screens.map(\.identity)) { _, _ in true }
            return try Pairing.propose(rows)
        }
        XCTAssertNoThrow(try propose())
        screens[0].identity = .init(key: "A", vendor: 0x0dae, product: 0x14d5)
        screens[1].identity = .init(key: "B", vendor: 0x09e5, product: 0x087f)
        XCTAssertThrowsError(try propose())
    }
}
