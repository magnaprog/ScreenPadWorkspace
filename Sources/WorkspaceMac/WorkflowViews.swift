import SwiftUI
import WorkspaceCore

struct GroupView: View {
    @ObservedObject var model: Coordinator
    var body: some View {
        Text(
            "**Arrange** places the front window of each app that is open. **Open and arrange** also opens the missing apps and linked files."
        )
        HStack {
            TextField("Name of a new group", text: $model.groupName)
            Button("Choose apps") { model.chooseGroupApps() }
            Button("Save group") { model.captureGroup() }
                .disabled(model.groupName.isEmpty || model.groups.count >= 12)
        }.disabled(!model.paired || !model.trusted || model.groupActive)
        if !model.captureChoices.isEmpty {
            GroupChoices(model: model)
        }
        HStack {
            Picker("Wait for apps up to", selection: $model.groupLimit) {
                ForEach(GroupLaunch.Limit.allCases, id: \.self) { limit in
                    Text("\(limit.rawValue) seconds").tag(limit)
                }
            }.fixedSize().disabled(model.groupActive)
            Spacer()
            Button(WorkspaceItem.undo.title) { model.choose(.undo) }
                .help("Apps and files stay open.")
                .disabled(model.groupActive || !model.workspace.canUndo || !model.paired || !model.trusted)
        }
        ForEach(model.groups + TaskGroup.presets, id: \.name) { group in
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(group.name).font(.headline)
                        Spacer()
                        if model.groups.contains(group) {
                            Button("Remove") { model.removeGroup(group) }.disabled(model.groupActive)
                        }
                    }
                    ForEach(group.slots, id: \.app) { slot in
                        HStack {
                            Text(appName(slot.app)).lineLimit(1).help(slot.app).frame(width: 180, alignment: .leading)
                            Text(slot.panel.name + (slot.zone.map { ", " + $0.title } ?? "")).foregroundColor(.secondary)
                            Spacer()
                            if model.groups.contains(group) {
                                PlacementMenu(model: model, group: group, slot: slot)
                            }
                            if model.documentType(for: slot.app) != nil {
                                if model.hasBookmark(for: slot.app, in: group) {
                                    Button("Unlink") { model.removeBookmark(for: slot.app, in: group) }
                                } else {
                                    Button("Link file…") { model.chooseBookmark(for: slot.app, in: group) }
                                }
                            }
                        }.disabled(model.groupActive)
                    }
                    HStack {
                        Button("Arrange") { model.runGroup(group, launch: false) }
                        Button("Open and arrange…") { model.runGroup(group, launch: true) }
                            .buttonStyle(.borderedProminent)
                    }.disabled(!model.paired || !model.trusted || model.groupActive)
                }.padding(6)
            }
        }
    }
}

private struct GroupChoices: View {
    @ObservedObject var model: Coordinator
    var body: some View {
        VStack(alignment: .leading) {
            Text("Choose up to eight apps. The group saves where their windows are now.")
            ForEach(model.captureChoices, id: \.self) { app in
                Toggle(
                    appName(app),
                    isOn: Binding(
                        get: { model.selectedApps.contains(app) },
                        set: { chosen in
                            if chosen { model.selectedApps.insert(app) } else { model.selectedApps.remove(app) }
                        }
                    )
                )
                .disabled(!model.selectedApps.contains(app) && model.selectedApps.count >= 8)
            }
        }.disabled(model.groupActive)
    }
}

private struct PlacementMenu: View {
    @ObservedObject var model: Coordinator
    let group: TaskGroup
    let slot: Slot
    var body: some View {
        Menu("Place") {
            ForEach(Panel.allCases, id: \.self) { panel in
                Menu(panel.name) {
                    ForEach(Zone.allCases, id: \.self) { zone in
                        Button(zone.title) { model.place(slot.app, in: group, on: panel, zone: zone) }
                    }
                }
            }
        }
        .fixedSize()
        .accessibilityLabel("Change placement for " + appName(slot.app))
        .accessibilityValue(slot.zone?.title ?? "Saved position")
    }
}

struct QuickView: View {
    @ObservedObject var model: Coordinator

    private func choice<T>(_ key: WritableKeyPath<QuickProfile, T>) -> Binding<T> {
        Binding(
            get: { (model.profiles[model.profileBundle] ?? QuickProfile())[keyPath: key] },
            set: { value in
                var profile = model.profiles[model.profileBundle] ?? QuickProfile()
                profile[keyPath: key] = value
                model.saveProfile(profile)
            })
    }

    var body: some View {
        Card { choices }
    }

    @ViewBuilder private var choices: some View {
        Text(
            "Pick two menu commands and a dial for each app. Use them from Quick Keys on the bar or in the menu while the app is in front."
        )
        HStack {
            row("App") {
                Picker("App", selection: $model.profileBundle) {
                    ForEach(model.applications, id: \.self) { bundle in Text(appName(bundle)).tag(bundle) }
                }
            }
            Button("Refresh") { model.loadApplications() }
        }
        if !model.profileBundle.isEmpty {
            row("First button") { Picker("First button", selection: choice(\.first)) { commands } }
            row("Second button") { Picker("Second button", selection: choice(\.second)) { commands } }
            row("Dial") {
                Picker("Dial", selection: choice(\.dial)) {
                    ForEach(Dial.allCases, id: \.self) { option in Text(option.rawValue.capitalized).tag(option) }
                }
            }
            Text("Drag the dial sideways, or use its minus and plus buttons. Only apps with English menus work.")
                .foregroundColor(.secondary)
            Button("Reset this app") { model.saveProfile(QuickProfile()) }
        }
    }

    /// Labels of one width, so the menus line up.
    private func row<Menu: View>(_ name: String, @ViewBuilder _ menu: () -> Menu) -> some View {
        HStack {
            Text(name).frame(width: 110, alignment: .leading).accessibilityHidden(true)
            menu().labelsHidden()
        }
    }

    var commands: some View {
        ForEach(QuickCommand.allCases, id: \.self) { command in
            Text(command.route.joined(separator: " > ")).tag(command)
        }
    }
}

struct ReaderView: View {
    @ObservedObject var model: Coordinator
    var body: some View {
        Card { reading }
    }

    @ViewBuilder private var reading: some View {
        Text("One text on both screens").font(.headline)
        Text(
            "Opens a plain text file of up to 1 MB. The text starts on the main screen and goes on below it on the ScreenPad. Scroll either window, or press Page Up or Page Down. Escape closes both."
        )
        if model.readerOpen {
            Picker(
                "Text size",
                selection: Binding(get: { model.reader.textSize }, set: { model.changeReaderSize($0) })
            ) {
                ForEach(ReaderSize.allCases, id: \.self) { size in
                    Text("\(size.rawValue) pt").accessibilityLabel("\(size.rawValue) points").tag(size)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 360)
            .disabled(model.choosingText)
            HStack {
                Button("Return to text") { model.returnToReader() }.buttonStyle(.borderedProminent)
                Button("Close both windows") { model.reader.close() }
            }
        } else {
            Button("Choose text file…") { model.openReader() }
                .buttonStyle(.borderedProminent).disabled(!model.paired || model.choosingText)
        }
        Text(
            "Sleep, a display change, or switching users also closes the text."
        )
        .foregroundColor(.secondary)
    }
}
