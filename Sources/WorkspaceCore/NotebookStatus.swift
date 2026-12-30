// Copyright (c) 2026 Kevin Lee. Licensed under the GNU GPL v3. See LICENSE.

import CoreFoundation
import Foundation
#if os(macOS)
import IOKit
#endif

/// Last values published by the UX481 drivers, not direct measurements of hardware state.
public enum NotebookStatus {
    #if os(macOS)
    public static func current() -> [String] {
        lines(smc: service("AsusSMC"), core: service("DuoLink"), touch: service("DuoLinkTouch"),
              panels: services("VoodooI2CTouchscreenHIDEventDriver", limit: 2))
            + batteryStatus(service("AppleSmartBattery"))
    }

    private static func service(_ name: String) -> [String: Any] {
        services(name, limit: 1).first ?? [:]
    }

    private static func services(_ name: String, limit: Int) -> [[String: Any]] {
        var iterator: io_iterator_t = 0
        guard let match = IOServiceMatching(name),
            IOServiceGetMatchingServices(kIOMainPortDefault, match, &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var found: [[String: Any]] = []
        while true {
            let entry = IOIteratorNext(iterator)
            if entry == 0 { return IOIteratorIsValid(iterator) != 0 ? found : [] }
            defer { IOObjectRelease(entry) }
            var values: Unmanaged<CFMutableDictionary>?
            guard found.count < limit, IORegistryEntryCreateCFProperties(entry, &values, nil, 0) == KERN_SUCCESS,
                let properties = values?.takeRetainedValue() as? [String: Any]
            else { return [] }
            found.append(properties)
        }
    }
    #endif

    private static func flag(_ value: Any?) -> Bool? {
        guard let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
        return n.boolValue
    }

    private static func number(_ raw: Any?, min: Int = 0, max: Int) -> Int? {
        guard let n = raw as? NSNumber, CFGetTypeID(n) == CFNumberGetTypeID(),
            ["c", "C", "s", "S", "i", "I", "l", "L", "q", "Q"].contains(String(cString: n.objCType)),
            let value = Int(n.stringValue), (min...max).contains(value)
        else { return nil }
        return value
    }

    static func batteryStatus(_ battery: [String: Any]) -> [String] {
        guard let installed = flag(battery["BatteryInstalled"]) else { return ["Battery: unknown"] }
        guard installed else { return ["Battery: not installed"] }
        // Report the last capacity and charging flag, not a charge limit or a trend.
        var capacity = "capacity unknown"
        if let full = number(battery["MaxCapacity"], max: 100_000), full > 0,
            let remaining = number(battery["CurrentCapacity"], max: full) {
            let percent = (remaining * 100 + full / 2) / full
            capacity = "\(remaining)/\(full) (\(percent)%)"
        }
        let charging = flag(battery["IsCharging"]).map { $0 ? "on" : "off" } ?? "unknown"
        var lines = ["Battery: \(capacity), charging flag: \(charging)"]
        if let connected = flag(battery["ExternalConnected"]) {
            var supply = connected ? "connected" : "disconnected"
            if connected, let capable = flag(battery["ExternalChargeCapable"]) {
                supply += capable ? ", charge capable" : ", not charge capable"
            }
            lines.append("External power: " + supply)
        }
        // XNU stores signed mA in a 32-bit OSNumber. The SMBus current field is one signed word.
        if let raw = number(battery["Amperage"], min: Int(Int16.min), max: Int(UInt32.max)),
            let current = Int16(exactly: Int32(truncatingIfNeeded: raw)) {
            lines.append("Reported battery current: \(current) mA")
        }
        return lines
    }

    private static func panelReports(_ panels: [[String: Any]]) -> [String] {
        ["ScreenPad", "main"].compactMap { role in
            let matches = panels.filter { $0["TouchMappingRole"] as? String == role }
            if role == "main" && matches.isEmpty { return nil } // The main digitizer is optional.
            let name = role == "main" ? "Main screen" : "ScreenPad"
            guard matches.count == 1, let panel = matches.first,
                panel["TouchMappingBackend"] as? String == "stock-native-routes",
                number(panel["TouchMappingRevision"], max: 4) == 4
            else { return "\(name) touch: route not confirmed" }
            if panel["TouchMappingStatus"] as? String == "ambiguous-display" {
                return "\(name) touch: ambiguous display"
            }
            guard let finger = number(panel["TouchMappingTouchReports"], max: Int.max),
                let pen = number(panel["TouchMappingPenReports"], max: Int.max),
                let moves = number(panel["TouchMappingRepositions"], max: Int.max)
            else { return "\(name): no report sample" }
            return "\(name) sample: \(finger) touch, \(pen) pen, \(moves) repositions"
        }
    }

    static func lines(smc: [String: Any], core: [String: Any], touch: [String: Any], panels: [[String: Any]] = []) -> [String] {
        var result: [String] = []
        if smc["AsusSMC-Version"] as? String == "1.5.2" {
            if flag(smc["ScreenPadSupported"]) == true, let on = flag(smc["ScreenPadEnabled"]) {
                let level = number(smc["ScreenPadBrightness"], max: 255).map { "\($0)/255" } ?? "unknown"
                result.append(on ? "ScreenPad: on, brightness \(level)" : "ScreenPad: off")
            } else {
                result.append("ScreenPad: unknown")
            }
            if let locked = flag(smc["FnLock"]) {
                result.append(locked ? "Fn Lock: on" : "Fn Lock: off")
            }
            if let enabled = flag(smc["IsTouchpadEnabled"]) {
                result.append(enabled ? "AsusSMC trackpad: enabled" : "AsusSMC trackpad: disabled")
            }
            if let conservative = flag(smc["BatteryConservativeMode"]) {
                result.append("Last charge limit request: " + (conservative ? "80%" : "100%"))
            }
            if flag(smc["FanECReady"]) == false {
                result.append("Fan controller: not ready")
            } else if flag(smc["FanControlSupported"]) == true, let mode = number(smc["FanMode"], max: 1) {
                result.append("Last fan request: " + (mode == 0 ? "Automatic" : "Full Speed"))
            } else {
                result.append("Last fan request: unknown")
            }
            if smc["FanSpeedMethod"] as? String == "RTAH", let count = number(smc["FanCount"], max: 2), count > 0 {
                for index in 0..<count {
                    let rpm = number(smc["Fan\(index)RPM"], max: 0x3fff).map { "\($0) RPM" } ?? "unknown"
                    result.append("Fan \(index + 1): \(rpm)")
                }
            } else {
                result.append("Raw fan readings: unavailable")
            }
        } else {
            result.append("AsusSMC 1.5.2: missing, ambiguous or different version")
        }

        guard core["VersionInfo"] as? String == "1.1.0", touch["VersionInfo"] as? String == "1.1.0" else {
            return result + ["DuoLink 1.1.0: missing or mismatched pair"]
        }
        let ready = core["StockInputVersion"] as? String == "2.9.1 RELEASE"
            && core["InputCoreStatus"] as? String == "stock-core-ready"
            && core["TouchRouteStatus"] as? String == "stock-HID-ready"
            && flag(core["TouchRoutesReady"]) == true && flag(core["TouchCallbacksRegistered"]) == true
            && touch["TouchMappingBackend"] as? String == "stock-native-routes"
            && flag(touch["CallbacksRegistered"]) == true && touch["NotificationStatus"] as? String == "registered"
            && flag(touch["TouchscreenNotifierRegistered"]) == true && flag(touch["TouchpadNotifierRegistered"]) == true
        guard ready else { return result + ["DuoLink: input hooks not confirmed"] }
        return result + ["DuoLink: input hooks registered"] + panelReports(panels)
    }
}
