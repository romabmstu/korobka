import AppKit
import KorobkaCore
import SwiftUI

/// Password for a new archive: visible on demand, generated in one click.
struct NewPasswordField: View {
    @Binding var password: String
    @State private var isVisible = false

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if isVisible {
                    TextField("Password", text: $password)
                        .font(.body.monospaced())
                } else {
                    SecureField("Password", text: $password)
                }
            }
            .textFieldStyle(.roundedBorder)
            .controlSize(.large)

            Button(isVisible ? "Hide Password" : "Show Password", systemImage: isVisible ? "eye.slash" : "eye") {
                isVisible.toggle()
            }
            .help(isVisible ? "Hide Password" : "Show Password")
            Button("Create a Strong Password", systemImage: "dice") {
                password = PasswordGenerator.make()
                isVisible = true
            }
            .help("Create a Strong Password")
            Button("Copy Password", systemImage: "doc.on.doc") { Clipboard.copySecret(password) }
                .help("Copy Password")
                .disabled(password.isEmpty)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }
}

/// Asks for the password of an existing archive.
struct PasswordPrompt: View {
    let isWrong: Bool
    @Binding var password: String
    let submit: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                SecureField("Password for the archive", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .focused($isFocused)
                    .onSubmit { if !password.isEmpty { submit() } }
            }
            if isWrong {
                StatusLine("Wrong password. Check the keyboard layout and Caps Lock.", tone: .caution)
            }
        }
        .onAppear { isFocused = true }
    }
}

@MainActor
enum Clipboard {
    /// Clipboard managers that respect the convention will not keep the password.
    static func copySecret(_ text: String) {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
    }
}
