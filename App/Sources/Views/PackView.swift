import KorobkaCore
import KorobkaEngine
import SwiftUI

struct PackView: View {
    @Environment(Session.self) private var session
    @Bindable var model: PackModel

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                SourcesCard(model: model)
                formatPicker
                if model.storesOnly {
                    StatusLine("RAR keeps files uncompressed. For a smaller archive, choose 7Z.", tone: .neutral)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
                PasswordCard(model: model)
                WindowsCard(model: model)
                MoreOptions(model: model)
            }
            .padding(Theme.margin)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
    }

    private var formatPicker: some View {
        HStack(spacing: 8) {
            ForEach(ArchiveFormat.allCases) { format in
                ChoiceTile(title: format.title, detail: format.detail, isSelected: model.options.format == format) {
                    model.options.format = format
                }
            }
        }
    }

    private var bottomBar: some View {
        BottomBar {
            FolderMenu(folder: $model.folder, source: model.sources.first?.deletingLastPathComponent())
        } trailing: {
            Button("Back") { session.startOver() }
                .controlSize(.large)
            MainButton("Pack", systemImage: "shippingbox.fill") { session.pack(model) }
                .disabled(!model.canPack)
        }
    }
}

// MARK: - What goes in

private struct SourcesCard: View {
    @Bindable var model: PackModel

    var body: some View {
        Card {
            HStack(spacing: 6) {
                TextField("Archive name", text: $model.name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 18, weight: .semibold))
                Text(verbatim: "." + model.options.format.fileExtension)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Divider()
            VStack(spacing: 2) {
                ForEach(model.sources.prefix(visibleRows), id: \.self) { url in
                    SourceRow(url: url, canRemove: model.sources.count > 1) { model.remove(url) }
                }
                if model.sources.count > visibleRows {
                    Text("and \(model.sources.count - visibleRows) more")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 28)
                }
            }
            HStack {
                summary
                Spacer()
                Button("Add Files…", systemImage: "plus") { FilePanels.chooseAnything { model.add($0) } }
                    .buttonStyle(.borderless)
            }
            .font(.callout)
        }
    }

    private let visibleRows = 6

    @ViewBuilder private var summary: some View {
        if let plan = model.plan {
            FileSummary(count: plan.fileCount, size: plan.totalSize)
        } else {
            ProgressView().controlSize(.small)
        }
    }
}

private struct SourceRow: View {
    let url: URL
    let canRemove: Bool
    let remove: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 20, height: 20)
            Text(verbatim: url.lastPathComponent)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if canRemove {
                Button("Remove", systemImage: "xmark.circle.fill", action: remove)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .opacity(isHovered ? 1 : 0)
            }
        }
        .frame(height: 26)
        .contentShape(.rect)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Password

private struct PasswordCard: View {
    @Bindable var model: PackModel

    var body: some View {
        Card {
            Toggle(isOn: $model.usesPassword.animation(.snappy)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Password").fontWeight(.semibold)
                    if !model.options.format.supportsPassword {
                        Text("TAR.GZ has no encryption. Choose ZIP or 7Z.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .disabled(!model.options.format.supportsPassword)

            if model.usesPassword, model.options.format.supportsPassword {
                NewPasswordField(password: $model.password)
                passwordNote
                if model.options.format == .zip {
                    zipProtection
                } else if model.storesOnly {
                    StatusLine("File names will be hidden too.", tone: .good)
                } else {
                    Toggle("Hide file names too", isOn: $model.options.hidesNames)
                }
            }
        }
    }

    @ViewBuilder private var passwordNote: some View {
        switch model.passwordCheck {
        case .notASCII:
            StatusLine(
                "For ZIP, use only Latin letters, digits and symbols. Other letters may not open on Windows.",
                tone: .caution)
        case .containsLineBreak:
            StatusLine("The password contains a line break. Type it again.", tone: .caution)
        case .short where !model.password.isEmpty:
            StatusLine("Short passwords are quick to guess.", tone: .caution)
        case .short, .fine:
            EmptyView()
        }
    }

    private var zipProtection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What will they open it with?")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ChoiceTile(
                    title: "7-Zip or WinRAR", detail: "AES-256, strong protection",
                    isSelected: model.options.zipProtection == .aes256
                ) { model.options.zipProtection = .aes256 }
                ChoiceTile(
                    title: "Windows Explorer", detail: "Nothing to install, but easy to crack",
                    isSelected: model.options.zipProtection == .zipCrypto
                ) { model.options.zipProtection = .zipCrypto }
            }
        }
    }
}

// MARK: - Windows check

private struct WindowsCard: View {
    @Bindable var model: PackModel
    @State private var showsRenames = false

    var body: some View {
        Card {
            if let plan = model.plan {
                if model.options.audience == .macOnly {
                    StatusLine("Names and links will stay exactly as they are on this Mac.", tone: .neutral)
                } else {
                    windowsReport(plan)
                }
                if !plan.unreadable.isEmpty {
                    StatusLine("\(plan.unreadable.count) items cannot be read and will be skipped.", tone: .caution)
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Checking file names…").foregroundStyle(.secondary)
                }
                .font(.callout)
            }
        }
    }

    @ViewBuilder private func windowsReport(_ plan: PackingPlan) -> some View {
        StatusLine("File names will be readable on Windows", tone: .good)

        if plan.junkCount > 0 {
            StatusLine("\(plan.junkCount) macOS service files will be left out", tone: .good)
        }
        if !plan.visibleRenames.isEmpty {
            HStack(alignment: .firstTextBaseline) {
                StatusLine("\(plan.visibleRenames.count) names not allowed on Windows will be changed", tone: .good)
                Spacer()
                Button(showsRenames ? "Hide" : "Show") { withAnimation(.snappy) { showsRenames.toggle() } }
                    .buttonStyle(.link)
                    .font(.callout)
            }
            if showsRenames { renames(plan.visibleRenames) }
        }
        if !plan.skippedLinks.isEmpty {
            StatusLine(
                "\(plan.skippedLinks.count) links lead nowhere or repeat a folder and will be skipped", tone: .neutral)
        }
        if plan.longPathCount > 0 {
            StatusLine(
                "\(plan.longPathCount) paths are very long. On Windows, unpack closer to the root of the drive.",
                tone: .caution)
        }
        if plan.containsApplication {
            HStack(alignment: .firstTextBaseline) {
                StatusLine("There is a Mac app inside. To run it on another Mac, pack it as is.", tone: .caution)
                Spacer()
                Button("Pack for Mac") { model.options.audience = .macOnly }
                    .font(.callout)
            }
        }
    }

    private func renames(_ renames: [PackingPlan.Rename]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(renames.prefix(50)) { rename in
                HStack(spacing: 6) {
                    Text(verbatim: rename.original).foregroundStyle(.secondary)
                    Image(systemName: "arrow.right")
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                    Text(verbatim: rename.fixed)
                }
                .lineLimit(1)
                .truncationMode(.middle)
            }
            if renames.count > 50 {
                Text("and \(renames.count - 50) more").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .padding(.leading, 24)
    }
}

// MARK: - More

private struct MoreOptions: View {
    @Bindable var model: PackModel
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup("More options", isExpanded: $isExpanded) {
            Card {
                if !model.storesOnly {
                    Picker("Compression", selection: $model.options.level) {
                        ForEach(CompressionLevel.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                if model.options.format.supportsVolumes {
                    Picker("Split into parts", selection: $model.options.volumeSize) {
                        Text("Do not split").tag(VolumeSize?.none)
                        ForEach(VolumeSize.allCases) { Text($0.title).tag(VolumeSize?.some($0)) }
                    }
                    if model.options.volumeSize != nil {
                        StatusLine(partsNote, tone: .neutral)
                    }
                }
                Toggle(isOn: $model.isMacOnly) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Only for Mac")
                        Text("Keep symbolic links and exact names, as apps require.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 4)
    }

    private var partsNote: LocalizedStringKey {
        model.options.format == .rar
            ? "The recipient needs all the parts and WinRAR or 7-Zip."
            : "The recipient needs all the parts and 7-Zip."
    }
}
