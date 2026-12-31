import AppKit
import KorobkaCore

/// An outline view that reports the keys people try on files.
final class FileOutlineView: NSOutlineView {
    enum Key { case space, delete }

    /// Returns whether the key was used.
    var onKey: (Key) -> Bool = { _ in false }

    override func keyDown(with event: NSEvent) {
        let key: Key? =
            switch event.keyCode {
            case 49: .space
            case 51, 117: .delete
            default: nil
            }
        if let key, onKey(key) { return }
        super.keyDown(with: event)
    }
}

final class NameCell: NSTableCellView {
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let note = NSTextField(labelWithString: "")

    init(_ id: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        identifier = id
        imageView = icon
        textField = title
        title.lineBreakMode = .byTruncatingMiddle
        note.lineBreakMode = .byTruncatingTail
        note.textColor = .secondaryLabelColor
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        note.setContentCompressionResistancePriority(.fittingSizeCompression, for: .horizontal)
        for view in [icon, title, note] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            note.leadingAnchor.constraint(equalTo: title.trailingAnchor, constant: 8),
            note.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    func show(_ node: ArchiveNode, note text: String?) {
        icon.image = FileIcons.icon(for: node)
        title.stringValue = node.name
        title.toolTip = node.name
        note.stringValue = text ?? ""
        note.isHidden = text == nil
    }
}

final class SizeCell: NSTableCellView {
    private let label = NSTextField(labelWithString: "")

    init(_ id: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        identifier = id
        textField = label
        label.alignment = .right
        label.textColor = .secondaryLabelColor
        label.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    func show(_ node: ArchiveNode) {
        // An empty folder has no size worth a number.
        label.stringValue = node.isDirectory && node.size == 0 ? "–" : node.size.fileSize
    }
}
