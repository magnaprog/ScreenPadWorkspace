import Foundation
import WorkspaceCore

enum WorkspaceShortcut: UInt32, CaseIterable {
    case up, down, left, center, right, swap, find, recall, undo, bar, swapKey

    #if UX481
    static let bindings = allCases.filter { $0 != .swapKey }
    #else
    static let bindings = allCases
    #endif

    var action: WorkspaceItem {
        switch self {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .center: return .center
        case .right: return .right
        case .swap, .swapKey: return .swap
        case .find: return .find
        case .recall: return .recall
        case .undo: return .undo
        case .bar: return .bar
        }
    }
    var key: String { ["↑", "↓", "1", "2", "3", "S", "F", "R", "Z", "B", "Task Swap key"][Int(rawValue)] }
    var menuKey: String {
        switch self {
        case .up: return "\u{F700}"
        case .down: return "\u{F701}"
        case .swapKey: return ""
        default: return key.lowercased()
        }
    }
    /// The dedicated key works without the optional chords.
    var chord: Bool { self != .swapKey }
}

/// When a dragged window offers zones to drop it on.
enum DragZones: String, CaseIterable {
    case off, option, always

    var label: String {
        switch self {
        case .off: return "Off"
        case .option: return "While holding Option"
        case .always: return "With every window"
        }
    }
}

enum WorkspaceItem: String, CaseIterable, Identifiable {
    case up, down, left, center, right, leftHalf, rightHalf, full, leftTwoThirds, rightTwoThirds
    case swap, find, groups, quick, reader, save, recall, undo
    case bar, compact, rescue, settings, keys, scratchpad, quit

    var id: String { rawValue }
    var label: String {
        switch self {
        case .up: return "Move up"
        case .down: return "Move down"
        case .left: return "Left third"
        case .center: return "Middle third"
        case .right: return "Right third"
        case .leftHalf: return "Left half"
        case .rightHalf: return "Right half"
        case .leftTwoThirds: return "Left two thirds"
        case .rightTwoThirds: return "Right two thirds"
        case .full: return "Fill ScreenPad"
        case .swap: return "Task Swap"
        case .find: return "Find window"
        case .groups: return "Task Groups"
        case .quick: return "Quick Keys"
        case .reader: return "Reader"
        case .save: return "Save layout"
        case .recall: return "Restore layout"
        case .undo: return "Undo"
        case .bar: return "Hide bar"
        case .compact: return "Collapse"
        case .rescue: return "Bring all windows to main screen"
        case .settings: return "Settings…"
        case .keys: return "Customize Quick Keys"
        case .scratchpad: return "Scratchpad"
        case .quit: return "Quit ScreenPad Workspace"
        }
    }

    /// In a menu, where a longer name has room.
    var title: String {
        switch self {
        case .up: return "Move to main screen"
        case .down: return "Move to ScreenPad"
        case .swap: return "Swap windows of both screens"
        case .undo: return "Undo last move"
        default: return label
        }
    }

    var icon: String {
        switch self {
        case .up: return "arrow.up"
        case .down: return "arrow.down"
        case .left, .center, .right: return "rectangle.split.3x1"
        case .leftHalf: return "rectangle.lefthalf.filled"
        case .rightHalf: return "rectangle.righthalf.filled"
        case .leftTwoThirds: return "rectangle.leadingthird.inset.filled"
        case .rightTwoThirds: return "rectangle.trailingthird.inset.filled"
        case .full: return "rectangle"
        case .swap: return "arrow.up.arrow.down"
        case .find: return "magnifyingglass"
        case .groups: return "square.grid.2x2"
        case .quick, .keys: return "dial.min"
        case .reader: return "book"
        case .save: return "bookmark"
        case .recall: return "bookmark.fill"
        case .undo: return "arrow.uturn.backward"
        case .bar: return "eye.slash"
        case .compact: return "arrow.down.right.and.arrow.up.left"
        case .rescue: return "arrow.up.to.line"
        case .settings: return "gearshape"
        case .scratchpad: return "pencil.tip"
        case .quit: return "power"
        }
    }

    var local: LocalAction? {
        switch self {
        case .up: return .send(.upper)
        case .down: return .send(.lower)
        case .left: return .tile(.leftThird)
        case .center: return .tile(.centerThird)
        case .right: return .tile(.rightThird)
        case .leftHalf: return .tile(.leftHalf)
        case .rightHalf: return .tile(.rightHalf)
        case .leftTwoThirds: return .tile(.leftTwoThirds)
        case .rightTwoThirds: return .tile(.rightTwoThirds)
        case .full: return .tile(.full)
        case .save: return .save
        case .recall: return .recall
        case .swap: return .swap
        case .undo: return .undo
        case .rescue: return .rescue
        default: return nil
        }
    }
}

enum SectionName: String, CaseIterable, Identifiable {
    case recovery = "Displays"
    case input = "Shortcuts"
    case keys = "Quick Keys"
    #if !UX481
    case fans = "Fans"
    #endif
    case navigator = "Find window"
    case groups = "Task Groups"
    case reader = "Reader"
    case touch = "Scratchpad"

    #if UX481
    static let settings: [SectionName] = [.recovery, .input, .keys]
    #else
    static let settings: [SectionName] = [.recovery, .input, .keys, .fans]
    #endif
    static let tools: [SectionName] = [.navigator, .groups, .reader, .touch]
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .recovery: return "display.2"
        case .navigator: return "magnifyingglass"
        case .groups: return "square.grid.2x2"
        case .keys: return "keyboard"
        case .reader: return "book"
        case .touch: return "pencil.tip"
        #if !UX481
        case .fans: return "fanblades"
        #endif
        case .input: return "command"
        }
    }
}

extension WorkspaceFailure {
    var guidance: String {
        switch self {
        case .invalidGeometry, .unpaired:
            return "Use two extended internal displays with the main screen as primary and the ScreenPad below."
        case .externalDisplay: return "Could not verify both internal panels. Check the display connections before pairing."
        case .ambiguous:
            return "A display or window has more than one match. Disconnect lookalike displays and check the layout."
        case .mirrored: return "Turn off mirroring before pairing."
        case .absent, .unknown: return "A saved display is missing or has no reliable identity. Check the connection."
        case .secureInput: return "Leave secure input or the protected field before using this action."
        case .denied: return "Check the active session and Accessibility access under Displays in the settings."
        case .stale: return "The desktop changed. Check the displays and try again."
        case .noWindows: return "There is no window to use here."
        case .missingFocus, .focusChanged: return "Return to the intended window and try again."
        case .minimumSize: return "This window does not fit there. Hide the Dock for more room, or use the main screen."
        case .resistant, .readback:
            return "The app rejected the move or reported different bounds. Check its minimum size."
        case .incompleteRollback: return "Some windows could not be restored. Check both screens, then bring the windows to the main screen."
        case .unsafeInventory: return "A window could not be verified."
        case .timeout: return "The operation timed out. Check for an unresponsive app."
        case .busy: return "Another window operation is still in progress."
        case .invalidGroup: return "Use a unique name up to 60 bytes and one to eight apps."
        case .launchFailed: return "Check whether the app is installed and the document is still available."
        case .commandUnavailable: return "This app has no enabled menu item matching that command."
        case .unsupported: return "This configuration is unsupported."
        default: return "The operation could not be verified. Check the displays in the settings."
        }
    }
}
