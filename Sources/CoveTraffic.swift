import AppKit
import SwiftUI
import QuickLookUI
import ImageIO

enum CoveImport {
    static let types: [NSPasteboard.PasteboardType] = [.fileURL, .png, .tiff, .URL, .string]

    // Some pasteboard producers flag only the first representation or item.
    // Check the whole batch before requesting any lazily supplied payload.
    static func isProtected(_ types: [NSPasteboard.PasteboardType]) -> Bool {
        let markers = ["concealedtype", "transienttype", "onepassword", "1password", "passwordmanager"]
        return types.contains { type in
            let raw = type.rawValue.lowercased()
            return markers.contains(where: { raw.contains($0) })
        }
    }

    static func decode(_ items: [NSPasteboardItem]) -> [ShelfInput] {
        guard !items.contains(where: { isProtected($0.types) }) else { return [] }
        return items.compactMap { item -> ShelfInput? in
            if let raw = item.string(forType: .fileURL) {
                guard let url = URL(string: raw), url.isFileURL, !url.path.isEmpty else { return nil }
                return .file(url)
            }
            if let data = item.data(forType: .png) { return .image(data) }
            if let data = item.data(forType: .tiff) {
                guard data.count <= 128 * 1024 * 1024,
                      let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                      let w = props[kCGImagePropertyPixelWidth] as? Int, w > 0,
                      let h = props[kCGImagePropertyPixelHeight] as? Int, h > 0, w <= 40_000_000 / h,
                      let bitmap = NSBitmapImageRep(data: data),
                      let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
                return .image(png)
            }
            guard let value = item.string(forType: .URL) ?? item.string(forType: .string) else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if !trimmed.contains(where: \.isWhitespace), let url = URL(string: trimmed),
               ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil { return .link(url) }
            return .text(value)
        }
    }
}

@MainActor
class CoveDropSurface: NSView {
    weak var model: CoveModel?
    var hovering: ((Bool) -> Void)?
    var reveal: (() -> Void)?

    init(frame: NSRect, model: CoveModel) {
        self.model = model
        super.init(frame: frame)
        registerForDraggedTypes(CoveImport.types)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }

    private func accepts(_ sender: NSDraggingInfo) -> Bool {
        guard let model, model.canAcceptDrop else { return false }
        return !(sender.draggingSource is CoveDragSurface)
            && sender.draggingSourceOperationMask.contains(.copy)
            && !CoveImport.isProtected(sender.draggingPasteboard.types ?? [])
            && sender.draggingPasteboard.availableType(from: CoveImport.types) != nil
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let ok = accepts(sender)
        hovering?(ok)
        return ok ? .copy : []
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { hovering?(false) }
    override func draggingEnded(_ sender: NSDraggingInfo) { hovering?(false) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { accepts(sender) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        hovering?(false)
        guard let model, accepts(sender) else { return false }
        let inputs = CoveImport.decode(sender.draggingPasteboard.pasteboardItems ?? [])
        reveal?()
        return model.importItems(inputs)
    }
}

@MainActor
final class CoveDragSurface: NSView, NSDraggingSource {
    var tap: ((NSEvent) -> Void)?
    var context: (() -> NSMenu)?
    var urls: (() async -> [URL])?
    private var preparation: Task<Void, Never>?
    private var down: NSEvent?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        preparation?.cancel()
        down = event
    }
    override func mouseUp(with event: NSEvent) {
        preparation?.cancel()
        guard down != nil else { return }
        down = nil
        tap?(event)
    }
    override func rightMouseDown(with event: NSEvent) {
        if let menu = context?() { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
    static func outgoing(_ urls: [URL], at p: NSPoint) -> [NSDraggingItem] {
        urls.enumerated().map { offset, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let offset = CGFloat(min(offset, 5)) * 3
            let image = NSWorkspace.shared.icon(forFile: url.path)
            item.setDraggingFrame(NSRect(x: p.x - 19 + offset, y: p.y - 19 - offset, width: 38, height: 38),
                                  contents: image)
            return item
        }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start = down else { return }
        let first = start.locationInWindow, now = event.locationInWindow
        guard hypot(now.x - first.x, now.y - first.y) > 4 else { return }
        down = nil
        guard let urls else { return }
        preparation = Task { [weak self] in
            let files = await urls()
            guard let self, !files.isEmpty, !Task.isCancelled, let window = self.window,
                  window.isVisible, NSEvent.pressedMouseButtons & 1 != 0 else { return }
            let items = Self.outgoing(files, at: self.convert(window.mouseLocationOutsideOfEventStream, from: nil))
            let session = self.beginDraggingSession(with: items, event: event, source: self)
            session.draggingFormation = .stack
            session.animatesToStartingPositionsOnCancelOrFail = true
        }
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }
}

struct CoveDragTarget: NSViewRepresentable {
    let model: CoveModel
    let entry: ShelfEntry?
    func makeNSView(context: Context) -> CoveDragSurface { CoveDragSurface() }
    func updateNSView(_ view: CoveDragSurface, context: Context) {
        view.urls = { [weak model] in await model?.dragURLs(for: entry?.id) ?? [] }
        view.tap = { [weak model] event in
            guard let model else { return }
            if let entry {
                if event.clickCount > 1 { model.preview(entry) }
                else { model.pick(entry.id, modifiers: event.modifierFlags) }
            } else { model.copyFiles() }
        }
        view.context = { [weak model] in model?.contextMenu(entry) ?? NSMenu() }
    }
}

struct CoveHandle: NSViewRepresentable {
    final class Handle: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ nsView: Handle, context: Context) {}
}

@MainActor
final class CovePreview: NSPanel {
    private var viewer: QLPreviewView?
    private let address = NSTextField(wrappingLabelWithString: "")
    private var entries: [ShelfEntry] = []
    private var current = 0

    init() {
        let frame = NSRect(x: 0, y: 0, width: 570, height: 460)
        super.init(contentRect: frame, styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .floating
        hidesOnDeactivate = false
        minSize = NSSize(width: 260, height: 160)
        let container = NSView(frame: frame)
        contentView = container
        address.isSelectable = true
        address.font = .systemFont(ofSize: 16)
        address.lineBreakMode = .byCharWrapping
        address.maximumNumberOfLines = 0
        address.frame = frame.insetBy(dx: 24, dy: 24)
        address.autoresizingMask = [.width, .height]
        container.addSubview(address)
    }
    override var canBecomeKey: Bool { true }
    func show(_ entry: ShelfEntry, in list: [ShelfEntry]) {
        entries = list.filter { !$0.missing }
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        current = index
        displayCurrent()
        if !isVisible { center() }
        makeKeyAndOrderFront(nil)
    }
    private func displayCurrent() {
        let entry = entries[current]
        title = "\(entry.name)   (\(current + 1)/\(entries.count))"
        guard let host = contentView else { return }
        if entry.kind == .link {
            // Display pasted addresses locally. A web preview could contact a site.
            viewer?.previewItem = nil
            viewer?.isHidden = true
            address.stringValue = entry.text ?? entry.name
            address.isHidden = false
            return
        }
        address.isHidden = true
        if viewer == nil, let fresh = QLPreviewView(frame: host.bounds, style: .normal) {
            fresh.autoresizingMask = [.width, .height]
            fresh.shouldCloseWithWindow = false
            host.addSubview(fresh)
            viewer = fresh
        }
        viewer?.isHidden = false
        viewer?.previewItem = entry.url as NSURL
    }
    func key(_ code: UInt16) -> Bool {
        if code == 53 || code == 49 { close(); return true }
        guard !entries.isEmpty, [123, 124, 125, 126].contains(code) else { return false }
        current = (current + ([123, 126].contains(code) ? -1 : 1) + entries.count) % entries.count
        displayCurrent()
        return true
    }
    override func close() {
        // QLPreviewView cannot accept another item after close. Recreate it
        // when this reusable panel is shown again.
        viewer?.close()
        viewer?.removeFromSuperview()
        viewer = nil
        address.stringValue = ""
        entries.removeAll()
        super.close()
    }
}
