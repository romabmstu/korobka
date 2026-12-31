import KorobkaCore
import KorobkaEngine
import SwiftUI

/// The panel on the right: everything about the archive itself.
struct InspectorView: View {
    @Environment(Session.self) private var session

    var body: some View {
        Group {
            switch session.screen {
            case .start: Color.clear
            case .draft(let draft): DraftInspector(draft: draft)
            case .archive(let model):
                if model.contents == nil {
                    Color.clear
                } else if let created = model.created {
                    CreatedInspector(model: model, archive: created)
                } else {
                    ArchiveInspector(model: model)
                }
            }
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .acceptsFiles()
    }

    static let width: CGFloat = 288
}

/// Settings on top, buttons at the bottom. While something runs, its progress
/// takes the place of the buttons.
struct InspectorPane<Content: View, Buttons: View>: View {
    @Environment(Session.self) private var session
    @ViewBuilder var content: Content
    @ViewBuilder var buttons: Buttons

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) { content }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    // Not `maxWidth`: in a window that opens with files already
                    // in it, the scroll view offers its contents too much, and
                    // they keep the wrong width until something changes.
                    .frame(width: InspectorView.width, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            // Touching the toolbar, the scroll view would slide under it and hide
            // its first lines when the panel appears.
            .padding(.top, 1)
            .disabled(session.work != nil)

            VStack(spacing: 8) {
                if let work = session.work {
                    WorkProgressView(work: work) { session.cancel() }
                } else {
                    buttons
                }
            }
            .controlSize(.large)
            .padding(16)
        }
    }
}

private struct WorkProgressView: View {
    let work: Work
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(work.title)
                Spacer()
                if let fraction = work.fraction {
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            // Zero instead of an endless animation, which runs on for a while
            // after the real numbers have come.
            ProgressView(value: work.fraction ?? 0)
                .progressViewStyle(.linear)
                .labelsHidden()
            WideButton("Cancel", action: cancel)
                .keyboardShortcut(.cancelAction)
        }
    }
}

/// Icon, name and size of the archive in hand. The icon can be dragged into a
/// chat or an email.
struct ArchiveHeading<Details: View>: View {
    let file: URL
    @ViewBuilder var details: Details

    var body: some View {
        VStack(spacing: 4) {
            ArchiveIcon(fileExtension: file.pathExtension)
                .onDrag { NSItemProvider(object: file as NSURL) }
                .help("Drag it to a chat or an email")
            Text(verbatim: file.lastPathComponent)
                .font(.headline)
                .lineLimit(3)
                .truncationMode(.middle)
                .textSelection(.enabled)
            details
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}

struct ArchiveIcon: View {
    let fileExtension: String

    var body: some View {
        Image(nsImage: FileIcons.icon(forExtension: fileExtension))
            .resizable()
            .frame(width: 64, height: 64)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}
