#if !UX481
import FanControls
#endif
import SwiftUI
import WorkspaceCore

struct Controls: View {
    @ObservedObject var model: Coordinator
    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    list("Settings", SectionName.settings)
                    Spacer().frame(height: 12)
                    list("Tools", SectionName.tools)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: 160).padding(10).background(.thinMaterial)
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                Text(model.sectionName.rawValue).font(.title2.bold())
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        switch model.sectionName {
                        case .recovery: RecoveryView(model: model)
                        case .navigator: NavigatorView(model: model)
                        case .groups: GroupView(model: model)
                        case .keys: QuickView(model: model)
                        case .reader: ReaderView(model: model)
                        case .touch: TouchToolsView(model: model)
                        #if !UX481
                        case .fans: FanEditor(pad: model.pad)
                        #endif
                        case .input: InputView(model: model)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
                }
                HStack {
                    Text(model.status).font(.callout).foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                        .accessibilityLabel("Status, " + model.status)
                    if model.sectionName == .groups && model.groupActive {
                        Button("Cancel") { model.cancelGroup() }
                            .keyboardShortcut(.cancelAction)
                            .accessibilityLabel("Cancel pending arrangement")
                    }
                }
            }.padding(20)
        }
        .frame(minWidth: 850, minHeight: 320)
    }

    @ViewBuilder private func list(_ title: String, _ sections: [SectionName]) -> some View {
        Text(title).font(.caption.bold()).foregroundColor(.secondary).padding(.horizontal, 10).padding(.bottom, 2)
        ForEach(sections) { section in
            let chosen = model.sectionName == section
            Button {
                model.sectionName = section
                model.status = ""
                if section == .navigator { model.updateNavigator() }
                if section == .keys { model.loadApplications() }
            } label: {
                HStack(spacing: 8) {
                    // The symbols differ in width, and the names should still line up.
                    Image(systemName: section.icon).frame(width: 22)
                    Text(section.rawValue)
                }
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .padding(.horizontal, 8)
                .foregroundColor(chosen ? .white : .primary)
                .background(chosen ? Color.accentColor : Color.clear)
                .cornerRadius(6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(chosen ? .isSelected : [])
        }
    }
}

/// The name shown in Finder, or the last part of the identifier when the app is not installed.
func appName(_ bundle: String) -> String {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else {
        return bundle.split(separator: ".").last.map(String.init) ?? bundle
    }
    let name = FileManager.default.displayName(atPath: url.path)
    return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
}

/// One rounded group, like the ones in System Settings.
struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) { content }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
    }
}

private struct RecoveryView: View {
    @ObservedObject var model: Coordinator
    var body: some View {
        Card { displays }
        Card { access }
        Card { recovery }
    }

    @ViewBuilder private var displays: some View {
        Text(model.match).font(.headline)
        if !model.paired {
            Text("Unplug other monitors, and put the ScreenPad below the main screen in System Settings, Displays.")
        }
        if model.proposal != nil {
            Toggle("A is on the main screen", isOn: $model.upperConfirmed)
            Toggle("B is on the ScreenPad", isOn: $model.lowerConfirmed)
            HStack {
                Button("Confirm") { model.confirmPairing() }
                    .disabled(!model.upperConfirmed || !model.lowerConfirmed)
                    .buttonStyle(.borderedProminent)
                Button("Cancel") { model.dismissMarkers() }.keyboardShortcut(.cancelAction)
            }
        } else {
            HStack {
                if model.paired {
                    Button("Identify displays") { model.beginPairing() }
                } else {
                    Button("Identify displays") { model.beginPairing() }.buttonStyle(.borderedProminent)
                }
                Button("Forget displays") { model.forgetPair() }.disabled(model.port.binding == nil)
                Button("Refresh") { model.refresh() }
            }
        }
    }

    @ViewBuilder private var access: some View {
        Text(model.trusted ? "Accessibility access is on" : "Accessibility access is off").font(.headline)
        #if UX481
        Text("The app needs it to move windows, find them by title, and press menu items for Quick Keys.")
        #else
        Text(
            "The app needs it to move windows, find them by title, press menu items for Quick Keys, notice Fn+F8, F9, F11, and the power button, and start HelloID on the lock screen."
        )
        #endif
        if !model.trusted {
            Button("Request Accessibility…") {
                guard model.port.consoleActive else { return }
                AX.requestPermission()
            }
            .buttonStyle(.borderedProminent)
            Text("Turn the app on in System Settings, then come back and choose Refresh.").foregroundColor(.secondary)
        }
    }

    /// Moving a window that stayed behind works up to macOS 13. Later versions move the windows themselves.
    private var canCheck: Bool { ProcessInfo.processInfo.operatingSystemVersion.majorVersion <= 13 }

    @ViewBuilder private var recovery: some View {
        Text("If the ScreenPad is dark or disconnected").font(.headline)
        HStack {
            Button(WorkspaceItem.rescue.label) { model.choose(.rescue) }
                .disabled(!model.trusted || !model.paired)
                .keyboardShortcut("u", modifiers: [.command, .shift])
            Button(WorkspaceItem.undo.title) { model.choose(.undo) }
                .disabled(!model.workspace.canUndo || !model.trusted)
        }
        Text("Is a window missing? Go to its app and choose Zoom in the Window menu, or look in Mission Control.")
        if canCheck, model.port.binding != nil {
            Text(
                "You can also choose the window in its app's Window menu, then Check missing window in this app's menu. Open the menu again within 15 seconds to confirm."
            )
            if model.paired {
                Button("Test this") { model.checkRecoverySetup() }.disabled(model.proposal != nil)
            }
        }
    }
}

private struct NavigatorView: View {
    @ObservedObject var model: Coordinator
    var body: some View {
        HStack {
            TextField("Find an app or window", text: $model.search)
            Button("Refresh") { model.updateNavigator() }
        }
        let rows = model.rows.filter {
            model.search.isEmpty || $0.app.localizedCaseInsensitiveContains(model.search)
                || $0.title.localizedCaseInsensitiveContains(model.search)
        }
        if rows.isEmpty { Text("No windows found on the current desktops.") }
        LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(rows) { row in
                HStack(spacing: 4) {
                    Button {
                        model.navigate(row)
                    } label: {
                        HStack(spacing: 10) {
                            if let icon = row.icon { Image(nsImage: icon).resizable().frame(width: 32, height: 32) }
                            VStack(alignment: .leading) {
                                Text(row.app).font(.headline)
                                if !row.title.isEmpty { Text(row.title).lineLimit(1).foregroundColor(.secondary) }
                            }
                            Spacer()
                            Text(row.panel.name).font(.caption.bold())
                        }.frame(minHeight: 48).padding(.horizontal, 10).contentShape(Rectangle())
                    }
                    let send = row.panel == .upper ? WorkspaceItem.down : .up
                    Button {
                        model.navigate(row, to: row.panel.opposite)
                    } label: {
                        Image(systemName: send.icon).frame(width: 48, height: 48).contentShape(Rectangle())
                    }
                    .help(send.title)
                    .accessibilityLabel("\(send.title), \(row.app)")
                }.buttonStyle(RailButton())
            }
        }
    }
}

private struct InputView: View {
    @ObservedObject var model: Coordinator
    var body: some View {
        Card { shortcuts }
        Card { dragging }
    }

    @ViewBuilder private var shortcuts: some View {
        Toggle("Use shortcuts with Control + Option + Command", isOn: $model.chords)
            .onChange(of: model.chords) { _ in model.saveInputs() }
        if !model.conflicts.isEmpty {
            Text("Another app already uses " + model.conflicts.joined(separator: ", ")).foregroundColor(.orange)
        }
        ForEach(WorkspaceShortcut.bindings, id: \.rawValue) { key in
            HStack {
                Text(key.chord ? "⌃⌥⌘" + key.key : key.key).font(.body.monospaced())
                    .frame(width: 110, alignment: .leading)
                Text(key.action.title)
            }
        }
    }

    @ViewBuilder private var dragging: some View {
        Picker("Drop zones while dragging a window", selection: $model.drags) {
            ForEach(DragZones.allCases, id: \.self) { Text($0.label) }
        }
        .onChange(of: model.drags) { _ in model.saveInputs() }
        Text(
            "Drag a window by its title bar and drop it on a zone, or on the name of the other screen. A window dragged out of its zone gets its old size back."
        )
    }
}
