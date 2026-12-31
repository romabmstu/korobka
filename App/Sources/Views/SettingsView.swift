import SwiftUI

struct SettingsView: View {
    @Bindable var preferences: Preferences
    @State private var defaultApp = DefaultApp()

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
                Picker("Double-clicking an archive", selection: $preferences.openAction) {
                    Text("Show what is inside").tag(OpenAction.show)
                    Text("Unpack at once").tag(OpenAction.unpack)
                }
            }
            Section("After unpacking") {
                Toggle("Show the files in Finder", isOn: $preferences.revealsResult)
                Toggle("Move the archive to the Trash", isOn: $preferences.trashesUnpacked)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { defaultApp.refresh() }
    }
}
