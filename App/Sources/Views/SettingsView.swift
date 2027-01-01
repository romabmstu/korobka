import SwiftUI

struct SettingsView: View {
    @Bindable var preferences: Preferences
    @State private var defaultApp = DefaultApp()
    @State private var finderMenu = FinderMenuStatus()

    var body: some View {
        Form {
            Section {
                LabeledContent("App for opening archives") {
                    if defaultApp.isKorobka {
                        Text(verbatim: "Korobka")
                    } else {
                        Button("Use Korobka") { Task { await defaultApp.makeKorobkaDefault() } }
                    }
                }
                LabeledContent("Right-click menu in Finder") {
                    if finderMenu.isEnabled {
                        Text("On")
                    } else {
                        Button("Turn On…") { finderMenu.showSwitch() }
                            .help("Opens System Settings. Turn on Korobka there.")
                    }
                }
                Picker("Double-clicking an archive", selection: $preferences.openAction) {
                    Text("Show what is inside").tag(OpenAction.show)
                    Text("Unpack at once").tag(OpenAction.unpack)
                }
            }
            Section("After unpacking") {
                Toggle("Show the files in Finder", isOn: $preferences.revealsResult)
                Toggle("Move the archive to the Trash", isOn: $preferences.trashesUnpacked)
            }
            UpdateSettings(preferences: preferences)
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { refresh() }
        .followsActivation { refresh() }
    }

    private func refresh() {
        defaultApp.refresh()
        finderMenu.refresh()
    }
}
