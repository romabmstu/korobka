import SwiftUI

/// Appears under the content of every window once a new version has been downloaded.
struct UpdateBanner: View {
    private let updates = Updates.shared

    var body: some View {
        if case .ready(let version) = updates.state {
            HStack(spacing: 12) {
                Text("Korobka \(version) will be installed when you quit")
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button("Restart Now") { updates.restart() }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
    }
}

struct UpdateSettings: View {
    @Bindable var preferences: Preferences
    private let updates = Updates.shared

    var body: some View {
        if updates.isAvailable {
            Section("Updates") {
                Toggle("Install new versions automatically", isOn: $preferences.updatesAutomatically)
                LabeledContent {
                    if case .ready = updates.state {
                        Button("Restart Now") { updates.restart() }
                    } else {
                        Button("Check Now") { updates.check() }
                            .disabled(isBusy)
                    }
                } label: {
                    Text("Version \(Updates.currentVersion)")
                    status
                }
            }
        }
    }

    private var isBusy: Bool {
        switch updates.state {
        case .checking, .downloading: true
        default: false
        }
    }

    @ViewBuilder private var status: some View {
        switch updates.state {
        case .idle: EmptyView()
        case .checking: Text("Checking…")
        case .upToDate: Text("This is the latest version")
        case .downloading(let version): Text("Downloading \(version)…")
        case .ready(let version): Text("\(version) will be installed when you quit")
        case .failed(.offline): Text("Could not connect to GitHub. Check the connection and try again.")
        case .failed(.badRelease): Text("The new version is damaged. Try again later or download it from the website.")
        case .failed(.cannotReplace): Text("Move Korobka to the Applications folder and open it from there.")
        }
    }
}
