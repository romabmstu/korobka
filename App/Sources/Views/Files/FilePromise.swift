import AppKit
import UniformTypeIdentifiers

/// A file dragged out of an archive. It is unpacked only once the Finder says
/// where it should go.
final class FilePromise: NSObject, NSFilePromiseProviderDelegate {
    private let source: DragSource
    private let queue = OperationQueue()

    private init(_ source: DragSource) {
        self.source = source
    }

    @MainActor
    static func provider(for source: DragSource) -> NSFilePromiseProvider {
        let name = source.node.name as NSString
        let type = source.node.isDirectory ? UTType.folder : UTType(filenameExtension: name.pathExtension) ?? .data
        let promise = FilePromise(source)
        let provider = NSFilePromiseProvider(fileType: type.identifier, delegate: promise)
        // The delegate is weak; this keeps it alive as long as the drag.
        provider.userInfo = promise
        return provider
    }

    func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        source.node.name
    }

    func operationQueue(for provider: NSFilePromiseProvider) -> OperationQueue { queue }

    func filePromiseProvider(
        _ provider: NSFilePromiseProvider, writePromiseTo url: URL,
        completionHandler: @escaping ((any Error)?) -> Void
    ) {
        let done = Completion(completionHandler)
        Task { [source] in
            do {
                try await source.write(to: url)
                done.call(nil)
            } catch {
                done.call(error)
            }
        }
    }

    /// AppKit accepts the call on any thread but does not say so in its types.
    private struct Completion: @unchecked Sendable {
        let call: ((any Error)?) -> Void
        init(_ call: @escaping ((any Error)?) -> Void) { self.call = call }
    }
}
