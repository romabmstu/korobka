import KorobkaCore
import KorobkaEngine
import SwiftUI

struct DoneView: View {
    @Environment(Session.self) private var session
    let outcome: Outcome

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            BoxArt(openness: isPacked ? 0 : 1)
                .frame(width: 150)
            Text(isPacked ? "Packed" : "Unpacked")
                .font(.system(size: 22, weight: .semibold))
                .padding(.top, 20)
            ResultRow(files: outcome.files)
                .padding(.top, 14)
            details
                .frame(maxWidth: 380, alignment: .leading)
                .padding(.top, 16)
            actions
                .padding(.top, 24)
            Spacer()
            Spacer()
        }
        .padding(Theme.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var isPacked: Bool {
        if case .packed = outcome { true } else { false }
    }

    @ViewBuilder private var details: some View {
        VStack(alignment: .leading, spacing: 7) {
            switch outcome {
            case .packed(let archive, let password, let format, let forWindows):
                PackedDetails(archive: archive, hasPassword: password != nil, format: format, forWindows: forWindows)
            case .unpacked(let result, _):
                if !result.damaged.isEmpty {
                    StatusLine("\(result.damaged.count) files are damaged and may be incomplete:", tone: .caution)
                    ForEach(result.damaged.prefix(5), id: \.self) { path in
                        Text(verbatim: path)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .padding(.leading, 24)
                    }
                }
                if result.removedLinks > 0 {
                    StatusLine(
                        "\(result.removedLinks) links leading outside the archive were removed for safety",
                        tone: .neutral)
                }
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button("Start Over") { session.startOver() }
            if case .packed(let archive, let password, _, _) = outcome {
                if let password {
                    Button("Copy Password", systemImage: "key") { Clipboard.copySecret(password) }
                }
                ShareLink(items: archive.files)
            }
            MainButton("Show in Finder") { outcome.reveal() }
        }
        .controlSize(.large)
    }
}

private struct PackedDetails: View {
    let archive: PackedArchive
    let hasPassword: Bool
    let format: ArchiveFormat
    let forWindows: Bool

    var body: some View {
        if let saved {
            StatusLine(
                "\(archive.size.fileSize) instead of \(archive.originalSize.fileSize), \(saved) saved", tone: .good)
        } else {
            StatusLine("Archive size: \(archive.size.fileSize)", tone: .good)
        }
        if forWindows {
            if archive.remainingProblems.isEmpty {
                StatusLine("File names will be readable on Windows", tone: .good)
            } else {
                StatusLine("Some file names may still look wrong on Windows", tone: .caution)
            }
        }
        if archive.isTested {
            StatusLine("Checked: the archive opens without errors", tone: .good)
        }
        if hasPassword {
            StatusLine("Send the password separately from the archive", tone: .neutral)
        }
        if archive.files.count > 1 {
            StatusLine("Send all \(archive.files.count) parts and open the first one", tone: .neutral)
        }
    }

    /// Worth mentioning only when noticeable; photos and videos hardly shrink.
    private var saved: String? {
        guard archive.originalSize > 0 else { return nil }
        let share = 1 - Double(archive.size) / Double(archive.originalSize)
        return share >= 0.05 ? share.formatted(.percent.precision(.fractionLength(0))) : nil
    }
}

/// The finished file. Drag it straight into a chat or an email.
private struct ResultRow: View {
    let files: [URL]

    var body: some View {
        if let first = files.first {
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: first.path))
                    .resizable()
                    .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: first.lastPathComponent)
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if files.count > 1 {
                        Text("and \(files.count - 1) more")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.card, in: .rect(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hairline.opacity(0.6))
            }
            .frame(maxWidth: 380)
            .contentShape(.rect)
            .onDrag { NSItemProvider(object: first as NSURL) }
            .onTapGesture(count: 2) { NSWorkspace.shared.open(first) }
            .help("Drag it to a chat or an email")
        }
    }
}
