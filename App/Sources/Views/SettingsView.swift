import KorobkaEngine
import SwiftUI

struct SettingsView: View {
    @Bindable var preferences: Preferences
    @State private var defaultApp = DefaultApp()

    var body: some View {
        Form {
            Section("Opening archives") {
                Picker("When you double-click an archive", selection: $preferences.openAction) {
                    Text("Show what is inside").tag(OpenAction.show)
                    Text("Unpack at once").tag(OpenAction.unpack)
                }
                LabeledContent("Archives open in Korobka") {
                    if defaultApp.isKorobka {
                        Label("Yes", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good)
                    } else {
                        Button("Make Default") { Task { await defaultApp.makeKorobkaDefault() } }
                    }
                }
                Toggle("Move archives to the Trash after unpacking", isOn: $preferences.trashesUnpacked)
            }
            Section("When it is done") {
                Toggle("Check new archives for errors", isOn: $preferences.testsArchives)
                Toggle("Show the result in Finder", isOn: $preferences.revealsResult)
            }
            Section("RAR") {
                if Toolbox.installedRar() != nil {
                    StatusLine("The rar tool is installed. RAR archives will be compressed.", tone: .good)
                } else {
                    Text(
                        "Korobka creates RAR archives without compression. To compress them, install the rar tool from rarlab.com: Korobka will find it."
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { defaultApp.refresh() }
    }
}
