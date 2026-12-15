import AppKit
import SwiftUI

/// Only --self-test reaches this code. No status item, drag monitor, actual
/// clipboard, dialogs, global shortcuts, active workspace or live Finder.
@MainActor
enum CoveChecks {
    private static func expect(_ condition: Bool, _ message: String) throws {
        guard condition else { throw ShelfProblem("UI fixture failed: " + message) }
    }
    static func run(_ directory: URL) async throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let root = directory.appendingPathComponent("synthetic-\(UUID().uuidString)", isDirectory: true)
        let source = root.appendingPathComponent("Workshop", isDirectory: true)
        try manager.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        let store = try ShelfStore(directory: root.appendingPathComponent("ShelfData"))
        let model = CoveModel(store, testing: true)
        let panel = CovePanel(model)
        panel.appearance = NSAppearance(named: .aqua)
        panel.orderBack(nil)
        defer { panel.orderOut(nil) }

        func capture(_ name: String) async throws {
            try await Task.sleep(for: .milliseconds(340))
            try expect(panel.alphaValue == 0 && panel.frame.maxX < 0 && panel.frame.maxY < 0, "offscreen window")
            guard let view = panel.contentView else { throw ShelfProblem("No fixture content") }
            view.layoutSubtreeIfNeeded()
            view.displayIfNeeded()
            guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw ShelfProblem("No fixture bitmap") }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            guard let bytes = bitmap.representation(using: .png, properties: [:]), bytes.count > 3500 else {
                throw ShelfProblem("The rendered panel was empty.")
            }
            try bytes.write(to: directory.appendingPathComponent(name + ".png"), options: .atomic)
        }
        try await capture("empty")
        try store.rename(name: "Studio", color: .teal)
        let studio = store.activeID
        try store.create(name: "Research", color: .violet)
        try store.add([.text("Earlier site notes"), .text("Community arts residency")])
        try store.create(name: "인쇄", color: .amber)
        try store.add([.text("인쇄 일정 확인")])
        model.choose(studio)
        let draft = source.appendingPathComponent("Exhibition guide.md")
        try Data("Studio notes\nKeep the opening passage short.".utf8).write(to: draft)
        let table = source.appendingPathComponent("Guest list.csv")
        try Data("Room,Seats\nGallery,18".utf8).write(to: table)
        let image = NSImage(size: NSSize(width: 400, height: 270))
        image.lockFocus()
        NSColor(calibratedRed: 0.96, green: 0.78, blue: 0.53, alpha: 1).setFill()
        NSBezierPath(rect: .init(x: 0, y: 0, width: 400, height: 270)).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: .init(x: 234, y: 153, width: 73, height: 73)).fill()
        NSColor(calibratedRed: 0.08, green: 0.37, blue: 0.46, alpha: 1).setFill()
        NSBezierPath(ovalIn: .init(x: -150, y: -280, width: 550, height: 430)).fill()
        NSColor(calibratedRed: 0.06, green: 0.59, blue: 0.57, alpha: 1).setFill()
        NSBezierPath(ovalIn: .init(x: 70, y: -231, width: 520, height: 336)).fill()
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation else { throw ShelfProblem("Missing fixture image") }
        let photo = NSPasteboardItem()
        photo.setData(tiff, forType: .tiff)
        func string(_ text: String, _ type: NSPasteboard.PasteboardType) -> NSPasteboardItem {
            let data = NSPasteboardItem()
            data.setString(text, forType: type)
            return data
        }
        let file = string(draft.absoluteString, .fileURL)
        file.setString("do not import alternate content", forType: .string)
        let items = [file, photo, string("https://example.org/gallery", .URL), string(table.absoluteString, .fileURL),
                     string("오후 3시까지 최종 시안을 확인하기", .string)]
        for name in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "fixture.1Password"] {
            let marked = string("fixture", .string)
            marked.setString("", forType: NSPasteboard.PasteboardType(name))
            try expect(CoveImport.decode([file, marked]).isEmpty, "skip marked clipboard batch")
        }
        let clipboard = CoveImport.decode(items)
        try expect(clipboard.count == 5 && model.importItems(clipboard), "ingestion")
        try expect(model.rows.map(\.kind) == [.file, .image, .link, .file, .text], "incoming kinds and ordering")
        try expect(model.importItems(clipboard) && model.rows.count == 5, "deduplication")
        model.dismissNotice()
        try expect(model.key(125) && model.key(125, .shift) && model.key(125, .shift) && model.selected.count == 3,
                   "shift selection")
        try await capture("shelf")
        // Verify that the transparent drag handles, not an overlaid button
        // or ScrollView, win hit testing in the visible part of every row.
        func handles(_ view: NSView) -> [CoveDragSurface] {
            if let handle = view as? CoveDragSurface { return [handle] }
            return view.subviews.flatMap { handles($0) }
        }
        guard let content = panel.contentView else { throw ShelfProblem("Missing content view") }
        let regions = handles(content).filter { !$0.isHiddenOrHasHiddenAncestor }
        try expect(regions.count == 6, "five rows and one combined drag handle")
        for (i, region) in regions.enumerated() {
            let point = region.convert(NSPoint(x: region.bounds.midX, y: region.bounds.midY), to: nil)
            try expect(content.hitTest(point) === region, "native drop handle hit \(i)")
        }
        guard let first = regions.first(where: { $0.frame.width > 200 }) else { throw ShelfProblem("Missing drag area") }
        let center = first.convert(NSPoint(x: first.bounds.midX, y: first.bounds.midY), to: nil)
        let clickPair = [NSEvent.EventType.leftMouseDown, .leftMouseUp].compactMap {
            NSEvent.mouseEvent(with: $0, location: center, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        }
        try expect(clickPair.count == 2, "synthetic click construction")
        first.mouseDown(with: clickPair[0])
        first.mouseUp(with: clickPair[1])
        try expect(model.selected.count == 1, "synthetic row click")
        model.pick(model.rows[0].id)
        model.pick(model.rows[2].id, modifiers: [.shift])
        let output = await model.dragURLs(for: model.rows[1].id)
        try expect(output.count == 3 && output.allSatisfy { $0.path.hasPrefix(root.path) && $0 != draft },
                   "drag selected copies")
        let outgoing = CoveDragSurface.outgoing(output, at: NSPoint(x: 8, y: 8))
        try expect(outgoing.count == 3, "native drag item count")
        try expect(model.key(0, .command) && model.selected.count == 5, "select all")
        try expect(model.key(53) && model.selected.isEmpty, "deselect via escape")
        let all = await model.dragURLs(for: nil)
        try expect(all.count == 5, "all outgoing files")
        model.pick(model.rows[1].id)
        model.pick(model.rows[3].id, modifiers: [.command])
        try expect(model.key(51) && model.rows.count == 3, "remove selected")
        try expect(model.key(6, .command) && model.rows.count == 5, "undo removal")
        try expect(model.key(19, .command) && model.rows.count == 2, "numbered shelf")
        model.choose(studio)
        model.ask(.rename)
        try await capture("rename")
        try expect(model.key(53) && model.dialog == nil, "close dialog")
        panel.setContentSize(.init(width: 368, height: 386))
        panel.appearance = NSAppearance(named: .darkAqua)
        model.korean = true
        try await capture("compact")
        model.dragging = true
        try await capture("drop")
        model.dragging = false
        model.ask(.help)
        try expect(!model.canAcceptDrop, "reject incoming files during dialog")
        model.choose(store.shelves[1].id)
        try expect(model.store.activeID == studio, "dialog protects active shelf")
        try await capture("help")
        model.ask(nil)
        model.korean = false
        model.pick(model.rows[0].id)
        let menu = model.contextMenu(model.rows[0])
        guard let move = menu.items.first(where: { $0.title == "Move 1 item to shelf" })?.submenu,
              let other = move.items.firstIndex(where: { $0.title == "Research" }) else {
            throw ShelfProblem("Move menu unavailable")
        }
        move.performActionForItem(at: other)
        try expect(model.rows.count == 4 && model.selected.isEmpty, "contextual shelf move")
        model.undo()
        try expect(model.rows.count == 5, "undo move")
        let original = model.rows[0]
        let changed = source.appendingPathComponent("New location.md")
        try manager.moveItem(at: draft, to: changed)
        try expect(original.missing, "missing reference visible")
        let missingMenu = model.contextMenu(original)
        try expect(missingMenu.items.contains { $0.title.hasPrefix("Locate missing") }, "locate missing menu")
        try store.relink(original.id, to: changed)
        try expect(model.rows.first?.url.standardizedFileURL.path == changed.standardizedFileURL.path && model.rows.first?.missing == false, "corrected reference")
        try manager.moveItem(at: changed, to: draft)
        try store.relink(original.id, to: draft)
        model.busy = "Exporting…"
        try expect(CoveDelegate.terminationReply(for: model) == .terminateCancel && model.message != nil,
                   "protect export from normal quit")
        model.dismissNotice()
        model.busy = nil
        model.preparingDrag = true
        model.korean = true
        try expect(CoveDelegate.terminationReply(for: model) == .terminateCancel && model.message?.contains("종료") == true,
                   "protect drag preparation with Korean notice")
        model.dismissNotice()
        model.preparingDrag = false
        try expect(CoveDelegate.terminationReply(for: model) == .terminateNow &&
                   CoveDelegate.terminationReply(for: nil) == .terminateNow, "idle and startup quit")
        let area = NSRect(x: -1600, y: 100, width: 1600, height: 1000)
        for edge in CoveDock.allCases {
            let frame = edge.frame(size: panel.frame.size, in: area, near: NSPoint(x: -5, y: 70))
            try expect(area.contains(frame), "multi-display positioning")
        }
        try expect((try Data(contentsOf: draft)) == Data("Studio notes\nKeep the opening passage short.".utf8), "original untouched")
        print("Cove UI checks passed. Six offscreen previews, four item kinds, hit tests, synthetic row click, native drag items, undo, shelf keys, moves, relinking, quit protection and positioning.")
    }
}
