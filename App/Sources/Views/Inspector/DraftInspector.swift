import KorobkaCore
import SwiftUI

/// How to pack: name, format, password, place.
struct DraftInspector: View {
    @Environment(Session.self) private var session
    @Bindable var draft: DraftModel

    var body: some View {
        InspectorPane {
            ArchiveIcon(fileExtension: fileExtension)
            name
            format
            PasswordSection(draft: draft)
            OptionRow("Save to") {
                FolderMenu(folder: $draft.folder, home: draft.sources.first?.deletingLastPathComponent())
            }
            MoreOptions(draft: draft)
            remarks
        } buttons: {
            WideButton("Create Archive", isProminent: true) { session.create(draft) }
                .keyboardShortcut(.defaultAction)
                .disabled(!draft.canCreate)
        }
    }

    private var fileExtension: String { draft.options.format.fileExtension }

    private var name: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                TextField("Archive name", text: $draft.name)
                    .textFieldStyle(.roundedBorder)
                Text(verbatim: "." + fileExtension)
                    .foregroundStyle(.secondary)
            }
            if let alternative = draft.alternativeName {
                Note("Will be saved as “\(alternative)”")
            }
        }
    }

    private var format: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Format", selection: $draft.options.format) {
                ForEach(ArchiveFormat.allCases) { Text(verbatim: $0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if let note = draft.formatNote { Note(note) }
        }
    }

    @ViewBuilder private var remarks: some View {
        if let plan = draft.plan {
            if plan.audience == .macOnly {
                Note("There is a Mac app inside, so names and links stay exactly as they are.")
            }
            if !plan.unreadable.isEmpty {
                Note("\(plan.unreadable.count) items cannot be read and will be left out.", tone: .problem)
                    .help(plan.unreadable.prefix(20).joined(separator: "\n"))
            }
            if !plan.skippedLinks.isEmpty {
                Note("\(plan.skippedLinks.count) links lead nowhere and will be left out.")
                    .help(plan.skippedLinks.prefix(20).joined(separator: "\n"))
            }
        }
    }
}

private struct PasswordSection: View {
    @Bindable var draft: DraftModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            OptionRow("Password") {
                Toggle("Password", isOn: $draft.isEncrypted)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(!draft.options.format.supportsPassword)
            }
            if draft.isEncrypted {
                NewPasswordField(draft: draft)
                if let problem = draft.passwordProblem { Note(problem, tone: .problem) }
                if draft.options.format == .zip, !draft.hasNothingToEncrypt {
                    OptionRow("Encryption") {
                        Picker("Encryption", selection: $draft.options.zipProtection) {
                            Text("Strong").tag(ZipProtection.aes256)
                            Text("Simple").tag(ZipProtection.zipCrypto)
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
                if !draft.hasNothingToEncrypt { Note(draft.protectionNote) }
            }
        }
    }
}

private struct MoreOptions: View {
    @Bindable var draft: DraftModel
    @State private var isExpanded = false

    var body: some View {
        if !draft.storesOnly || draft.options.format.supportsVolumes {
            DisclosureGroup("More", isExpanded: $isExpanded) {
                VStack(alignment: .leading, spacing: 10) {
                    if !draft.storesOnly {
                        OptionRow("Compression") {
                            Picker("Compression", selection: $draft.options.level) {
                                ForEach(CompressionLevel.allCases) { Text($0.title).tag($0) }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                    if draft.options.format.supportsVolumes {
                        OptionRow("Split") {
                            Picker("Split", selection: $draft.options.volumeSize) {
                                Text("No").tag(VolumeSize?.none)
                                Divider()
                                ForEach(VolumeSize.allCases) { Text($0.title).tag(VolumeSize?.some($0)) }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                        if draft.options.volumeSize != nil {
                            Note("The recipient needs all the parts.")
                        }
                    }
                }
                .padding(.top, 10)
            }
        }
    }
}

// MARK: - What to say about the choice

extension DraftModel {
    /// Who can open such an archive.
    fileprivate var formatNote: LocalizedStringKey? {
        switch options.format {
        case .zip: isEncrypted ? nil : "Opens on any computer"
        case .sevenZip:
            isEncrypted
                ? "Smaller than ZIP" : "Smaller than ZIP. The recipient needs 7-Zip, WinRAR or Windows 11."
        case .rar:
            switch (storesOnly, isEncrypted) {
            case (true, true): "Not compressed"
            case (true, false): "Not compressed. The recipient needs WinRAR, 7-Zip or Windows 11."
            case (false, true): nil
            case (false, false): "The recipient needs WinRAR, 7-Zip or Windows 11."
            }
        case .tarGzip: "For Linux and servers. Has no passwords."
        }
    }

    fileprivate var protectionNote: LocalizedStringKey {
        guard options.format == .zip else {
            return "The recipient needs 7-Zip or WinRAR. Even the file names are hidden without the password."
        }
        return switch options.zipProtection {
        case .aes256: "The recipient needs 7-Zip or WinRAR. The file names can be seen without the password."
        case .zipCrypto:
            "Opens in Windows Explorer, but such a password can be cracked. The file names can be seen without it."
        }
    }

    fileprivate var passwordProblem: LocalizedStringKey? {
        if hasNothingToEncrypt { return "There are no files here, so there is nothing to protect." }
        return switch passwordCheck {
        case .notASCII: "For ZIP, use Latin letters, digits and symbols: others may not work on Windows."
        case .containsLineBreak: "The password contains a line break. Type it again."
        case .short: password.isEmpty ? nil : "Short passwords are quick to guess."
        case .fine: nil
        }
    }
}
