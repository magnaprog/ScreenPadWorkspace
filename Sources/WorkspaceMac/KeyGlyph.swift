import SwiftUI
import WorkspaceCore

/// The symbols printed on the UX582 keys (ASUS manual, pages 42 to 44) in the style of macOS symbols:
/// round corners and line ends, and solid shapes. Drawn on a 48 point grid.
enum KeyGlyph: Equatable {
    case touchpad(on: Bool), camera(on: Bool), screenPad(on: Bool), fnLock(on: Bool), swap, failed
    case fan(FanMode)

    /// The panel has no text, so VoiceOver reads this instead.
    var label: String {
        switch self {
        case .touchpad(let on): return on ? "Trackpad on" : "Trackpad off"
        case .camera(let on): return on ? "Camera on" : "Camera off"
        case .screenPad(let on): return on ? "ScreenPad on" : "ScreenPad off"
        case .fnLock(let on): return on ? "Fn lock on" : "Fn lock off"
        case .swap: return "Windows swapped"
        case .failed: return "Camera busy"
        case .fan(let mode): return "Fan: \(mode.label)"
        }
    }

    /// The key itself shows the crossed-out form. Without the line it means on.
    var crossed: Bool {
        switch self {
        case .touchpad(let on), .camera(let on), .screenPad(let on): return !on
        default: return false
        }
    }

    var strokes: Path {
        Path { path in
            switch self {
            case .touchpad:
                panel(&path, CGRect(x: 3, y: 7, width: 42, height: 34), radius: 7)
                line(&path, (24, 41), (24, 33))
            case .screenPad(let on):
                // The upper display, open at the hinge like on the key.
                path.move(to: CGPoint(x: 3, y: 23))
                path.addLine(to: CGPoint(x: 3, y: 13))
                path.addArc(tangent1End: CGPoint(x: 3, y: 6), tangent2End: CGPoint(x: 10, y: 6), radius: 6)
                path.addLine(to: CGPoint(x: 38, y: 6))
                path.addArc(tangent1End: CGPoint(x: 45, y: 6), tangent2End: CGPoint(x: 45, y: 13), radius: 6)
                path.addLine(to: CGPoint(x: 45, y: 23))
                if !on { panel(&path, Self.lower, radius: 4) }
            case .swap:
                panel(&path, CGRect(x: 3, y: 5, width: 42, height: 38), radius: 7)
                line(&path, (3, 30), (9, 30))
                line(&path, (39, 30), (45, 30))
                for (x, tail, tip, back) in [(18.0, 34.0, 13.5, 19.0), (30.0, 14.0, 34.5, 29.0)] {
                    line(&path, (x, tail), (x, tip))
                    path.move(to: CGPoint(x: x - 5, y: back))
                    path.addLine(to: CGPoint(x: x, y: tip))
                    path.addLine(to: CGPoint(x: x + 5, y: back))
                }
            case .fan:
                path.addEllipse(in: CGRect(x: 3, y: 3, width: 42, height: 42))
            case .camera, .fnLock, .failed: break
            }
        }
    }

    /// A lit ScreenPad is solid. The fan has the key's ring, hub and four blades.
    var fills: Path {
        var path = Path()
        if self == .screenPad(on: true) {
            panel(&path, Self.lower.insetBy(dx: -1.5, dy: -1.5), radius: 5.5)
        }
        guard case .fan = self else { return path }
        path.addEllipse(in: CGRect(x: 21, y: 21, width: 6, height: 6))
        let blade = Path { blade in
            blade.move(to: CGPoint(x: 23, y: 19.5))
            blade.addCurve(to: CGPoint(x: 19, y: 8.5), control1: CGPoint(x: 18.5, y: 17), control2: CGPoint(x: 15, y: 11))
            blade.addCurve(to: CGPoint(x: 26.5, y: 19.5), control1: CGPoint(x: 27, y: 4.5), control2: CGPoint(x: 31.5, y: 13))
            blade.closeSubpath()
        }
        for quarter in 0..<4 {
            path.addPath(blade, transform: CGAffineTransform(translationX: 24, y: 24)
                .rotated(by: CGFloat(quarter) * .pi / 2).translatedBy(x: -24, y: -24))
        }
        return path
    }

    /// The ScreenPad key crosses out only the lower panel.
    var slash: Path {
        Path { path in
            if case .screenPad = self { line(&path, (13, 21), (37, 46)) } else { line(&path, (6, 5), (43, 44)) }
        }
    }

    private static let lower = CGRect(x: 3, y: 29, width: 42, height: 13)

    private func panel(_ path: inout Path, _ rect: CGRect, radius: CGFloat) {
        path.addRoundedRect(in: rect, cornerSize: CGSize(width: radius, height: radius), style: .continuous)
    }

    private func line(_ path: inout Path, _ from: (Double, Double), _ to: (Double, Double)) {
        path.move(to: CGPoint(x: from.0, y: from.1))
        path.addLine(to: CGPoint(x: to.0, y: to.1))
    }
}

/// The glass of macOS 26. Looked up by name, because the app is built with an older SDK.
struct LiquidGlass: NSViewRepresentable {
    typealias Coordinator = Void
    let radius: CGFloat

    func makeNSView(context: NSViewRepresentableContext<LiquidGlass>) -> NSView {
        guard let type = KeyOverlay.glass else { return NSView() }
        let view = type.init()
        view.setValue(radius, forKey: "cornerRadius")
        // The glass of macOS's own volume bar, and like there it never turns dark or light to suit the colors behind. A picture of
        // both on five colors showed the same values. Without these settings the regular glass stays.
        for (name, value) in [("set_variant:", 9), ("set_adaptiveAppearance:", 1)] {
            let setting = NSSelectorFromString(name)
            guard let method = class_getInstanceMethod(type, setting) else { continue }
            typealias Setter = @convention(c) (NSView, Selector, Int) -> Void
            unsafeBitCast(method_getImplementation(method), to: Setter.self)(view, setting, value)
        }
        return view
    }

    func updateNSView(_ view: NSView, context: NSViewRepresentableContext<LiquidGlass>) {}
}

extension CALayer {
    /// The filters macOS uses for its own glass. There is no public way to filter what lies behind a window, and without them only the
    /// looks suffer.
    static func filter(_ name: String, _ values: [String: Any] = [:]) -> NSObject? {
        let make = NSSelectorFromString("filterWithType:")
        guard let type = NSClassFromString("CAFilter") as? NSObject.Type, type.responds(to: make),
            let filter = type.perform(make, with: name)?.takeUnretainedValue() as? NSObject
        else { return nil }
        filter.setValuesForKeys(values)
        return filter
    }

    /// Four rows, for red, green, blue, and opacity. Each holds the share of all four, and what to add.
    static func colorMatrix(_ rows: [Float]) -> NSObject? {
        var rows = rows
        return filter("colorMatrix", ["inputColorMatrix": NSValue(bytes: &rows, objCType: "{CAColorMatrix=ffffffffffffffffffff}")])
    }
}

final class KeyState: ObservableObject {
    @Published var glyph = KeyGlyph.fnLock(on: true)
    /// The bar is coming, up, or leaving.
    @Published var shows = false
    var motion = BarMotion()
}

/// What macOS shows for volume and brightness, for the keys macOS does not know: a bar below the menu bar since macOS 26,
/// and a square before. Control Center draws the bar, and only for its own keys.
struct KeyOverlay: View {
    static let glass = NSClassFromString("NSGlassEffectView") as? NSView.Type
    static let bar = glass != nil
    static let size = bar ? CGSize(width: 292, height: 64) : CGSize(width: 200, height: 200)
    static let radius: CGFloat = 24
    /// macOS's bar grows from the top edge of the screen while it comes, and shrinks towards it.
    static func scale(_ away: Double) -> Double { 1 - 0.097 * away }
    @ObservedObject var state: KeyState
    @Environment(\.accessibilityReduceMotion) private var calm
    private var glyph: KeyGlyph { state.glyph }

    @MainActor static func frame(on screen: NSScreen) -> NSRect {
        let origin = bar
            ? CGPoint(x: min(SystemBar.middle(of: screen) - size.width / 2, screen.frame.maxX - size.width - 20),
                      y: screen.visibleFrame.maxY - size.height - 10)
            : CGPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.minY + 140)
        // The bar needs the room up to the edge it comes from.
        return NSRect(origin: origin, size: CGSize(width: size.width, height: bar ? screen.frame.maxY - origin.y : size.height))
    }

    var body: some View {
        if Self.bar {
            TimelineView(.animation(paused: !state.shows)) { time in
                // While hidden, the window keeps it from being seen, and the glass ready.
                let away = state.shows ? state.motion.away(at: time.date) : 0
                ZStack {
                    LiquidGlass(radius: Self.radius)
                    wide
                }
                .frame(width: Self.size.width, height: Self.size.height)
                // At 0 the glass would stop following the colors behind it.
                .opacity(max(KeyPanel.hidden, 1 - away))
                .frame(maxHeight: .infinity, alignment: .bottom)
                .scaleEffect(calm ? 1 : Self.scale(away), anchor: .top)
            }
            .accessibilityHidden(true)
        } else {
            square
        }
    }

    /// The places and sizes of macOS's own bars: a name, and below it a line with a small symbol at each end.
    private var wide: some View {
        ZStack(alignment: .topLeading) {
            switch glyph {
            case .swap, .failed:
                HStack(spacing: 10) {
                    small(glyph, 18)
                    Text(glyph.label)
                }
                .frame(height: Self.size.height).offset(x: 16)
            default:
                Text(glyph.label).offset(x: 16, y: 11)
                end(on: false).position(x: 21.5, y: 42)
                track
                end(on: true).position(x: 268.5, y: 42)
            }
        }
        .font(.system(size: 13, weight: .medium))
        // macOS's bar stays white in light mode too.
        .foregroundStyle(Color.white)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    }

    /// What the empty and the full line mean, like the small and the large sun of macOS.
    @ViewBuilder private func end(on: Bool) -> some View {
        switch glyph {
        case .fan: small(glyph, on ? 15 : 12)
        case .fnLock: small(.fnLock(on: on), 11)
        case .touchpad: small(.touchpad(on: on), 14)
        case .camera: small(.camera(on: on), 14)
        case .screenPad: small(.screenPad(on: on), 14)
        case .swap, .failed: EmptyView()
        }
    }

    @ViewBuilder private func small(_ glyph: KeyGlyph, _ size: CGFloat) -> some View {
        switch glyph {
        case .fnLock(let on): Image(systemName: on ? "lock.fill" : "lock.open.fill").font(.system(size: size))
        case .failed: Image(systemName: "exclamationmark.triangle.fill").font(.system(size: size))
        case .fan:
            // The ring of the key would be too fine.
            Canvas { context, area in
                context.translateBy(x: area.width / 2, y: area.height / 2)
                context.scaleBy(x: area.width / 36, y: area.height / 36)
                context.translateBy(x: -24, y: -24)
                context.fill(glyph.fills, with: .foreground)
            }
            .frame(width: size, height: size)
        default: drawing(glyph, pen: 4).frame(width: size, height: size)
        }
    }

    /// From 0 to 1, and how many steps there are. The user's own fan curve has no level.
    private var level: (part: Double, steps: Int)? {
        switch glyph {
        case .fan(let mode):
            return FanMode.builtIn.firstIndex(of: mode).map { (Double($0 + 1) / Double(FanMode.builtIn.count), FanMode.builtIn.count) }
        case .touchpad(let on), .camera(let on), .screenPad(let on), .fnLock(let on): return (on ? 1 : 0, 1)
        case .swap, .failed: return nil
        }
    }

    /// Drawn, because a plain shape would turn pale inside the glass.
    private var track: some View {
        Canvas { context, size in
            let line = CGRect(x: 33, y: 39, width: 222, height: 4)
            context.opacity = 0.077
            context.fill(Capsule().path(in: line), with: .foreground)
            context.opacity = 1
            guard let level else {
                // It climbs, like the curve.
                return context.fill(Capsule().path(in: line), with: .linearGradient(
                    Gradient(colors: [.white.opacity(0), .white]), startPoint: CGPoint(x: line.minX, y: 0), endPoint: CGPoint(x: line.maxX, y: 0)))
            }
            if level.part > 0 {
                context.fill(Capsule().path(in: CGRect(x: line.minX, y: line.minY, width: line.width * level.part, height: line.height)), with: .foreground)
            }
            context.opacity = 0.1
            for step in 0...level.steps {
                let x = line.minX + 4 + (line.width - 10) * Double(step) / Double(level.steps)
                context.fill(Circle().path(in: CGRect(x: x, y: 46, width: 2, height: 2)), with: .foreground)
            }
        }
    }

    private var square: some View {
        VStack(spacing: 22) {
            symbol.frame(width: 96, height: 96)
            if case .fan(let mode) = glyph { blocks(mode) }
        }
        .foregroundStyle(.secondary)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Glass(material: .hudWindow, radius: 18))
        .accessibilityHidden(true)
    }

    @ViewBuilder private var symbol: some View {
        switch glyph {
        case .fnLock(let on):
            VStack(spacing: 8) {
                Text("fn").font(.system(size: 54, weight: .medium).italic()).frame(height: 52)
                Image(systemName: on ? "lock.fill" : "lock.open.fill").font(.system(size: 28, weight: .medium))
            }
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 76))
        default: drawing(glyph, pen: 3)
        }
    }

    private func drawing(_ glyph: KeyGlyph, pen: Double) -> some View {
        Canvas { context, size in
            if case .camera = glyph {
                let image = context.resolve(Text(Image(systemName: "camera.fill")).font(.system(size: size.width * 0.77)))
                context.draw(image, at: CGPoint(x: size.width / 2, y: size.height / 2))
            }
            context.scaleBy(x: size.width / 48, y: size.height / 48)
            let line = StrokeStyle(lineWidth: pen, lineCap: .round, lineJoin: .round)
            context.stroke(glyph.strokes, with: .foreground, style: line)
            context.fill(glyph.fills, with: .foreground)
            guard glyph.crossed else { return }
            // Like the keys and macOS symbols, leave a gap on both sides of the line.
            context.blendMode = .destinationOut
            context.stroke(glyph.slash, with: .color(.black), style: StrokeStyle(lineWidth: pen * 2.8, lineCap: .round))
            context.blendMode = .normal
            context.stroke(glyph.slash, with: .foreground, style: line)
        }
    }

    /// How hard the fans may work, in the blocks macOS used for volume before.
    private func blocks(_ mode: FanMode) -> some View {
        let filled = (FanMode.builtIn.firstIndex(of: mode) ?? 3) + 1
        return HStack(alignment: .bottom, spacing: 2) {
            ForEach(1..<5) { step in
                // The user's own curve climbs.
                Rectangle().frame(width: 38, height: mode == .custom ? 7 * Double(step) : 7)
                    .opacity(step <= filled ? 1 : 0.22)
            }
        }
        .frame(height: 7, alignment: .bottom)
    }
}
