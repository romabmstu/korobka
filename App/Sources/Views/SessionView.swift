import KorobkaCore
import KorobkaEngine
import SwiftUI

/// Root of a window: one of four screens, or the progress of current work.
struct SessionView: View {
    @Environment(Session.self) private var session
    @State private var isTargeted = false

    var body: some View {
        @Bindable var session = session
        ZStack {
            Theme.window.ignoresSafeArea()
            if let work = session.work {
                WorkView(work: work) { session.cancel() }
            } else {
                switch session.screen {
                case .start: StartView(isTargeted: isTargeted)
                case .pack(let model): PackView(model: model)
                case .archive(let model): ArchiveView(model: model)
                case .done(let outcome): DoneView(outcome: outcome)
                }
            }
        }
        .frame(minWidth: 500, minHeight: 560)
        .overlay {
            if isTargeted, session.work == nil {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard session.work == nil else { return false }
            session.open(urls)
            return urls.contains(where: \.isFileURL)
        } isTargeted: {
            isTargeted = $0
        }
        .alert(
            session.problem?.title ?? "", isPresented: $session.isShowingProblem, presenting: session.problem
        ) { _ in
            Button("OK") {}
        } message: { problem in
            Text(verbatim: problem.advice)
        }
    }
}

struct StartView: View {
    @Environment(Session.self) private var session
    let isTargeted: Bool

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            BoxArt(openness: isTargeted ? 1 : 0)
                .frame(width: 230)
            Text("Drop files or an archive here")
                .font(.system(size: 22, weight: .semibold))
                .padding(.top, 26)
            Text("Files will be packed so that they open on Windows without surprises. An archive will be opened.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
                .padding(.top, 8)
            MainButton("Choose…") { FilePanels.chooseAnything { session.open($0) } }
                .padding(.top, 22)
            Spacer()
            Spacer()
        }
        .padding(Theme.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct WorkView: View {
    let work: Work
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            BoxArt(openness: openness)
                .frame(width: 170)
                .padding(.bottom, 14)
            Text(work.title)
                .font(.system(size: 18, weight: .semibold))
            ProgressView(value: work.fraction)
                .progressViewStyle(.linear)
                .frame(width: 280)
            // A fixed height keeps the button from jumping with every file name.
            Text(verbatim: work.currentFile ?? " ")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 340)
            Button("Cancel", role: .cancel, action: cancel)
                .keyboardShortcut(.cancelAction)
                .padding(.top, 8)
        }
        .padding(Theme.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The box closes as it fills up and opens as it empties.
    private var openness: Double {
        let fraction = work.fraction ?? 0
        return switch work.phase {
        case .preparing: 1
        case .packing: 1 - fraction
        case .checking: 0
        case .unpacking: max(0.15, fraction)
        }
    }
}
