import Foundation
import Combine
import CryptoKit
import ImageIO

enum ShelfColor: String, Codable, CaseIterable, Sendable { case teal, blue, violet, rose, amber, green }
enum ShelfKind: String, Codable, CaseIterable, Sendable { case file, image, link, text }
enum ShelfSort: String, CaseIterable, Sendable { case name, kind, newest, oldest }
enum ShelfInput: Sendable { case file(URL), image(Data), link(URL), text(String) }

struct ShelfEntry: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let kind: ShelfKind
    let url: URL
    let addedAt: Date
    let originalName: String
    fileprivate(set) var name: String
    let digest: String?
    let folder: Bool

    var missing: Bool { !ShelfDisk.accessible(url, folder: folder) }
    var text: String? {
        guard kind == .text || kind == .link, !missing,
              let data = try? ShelfDisk.read(url, limit: 2 * 1024 * 1024) else { return nil }
        if kind == .text { return String(data: data, encoding: .utf8) }
        let map = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String]
        return map?["URL"]
    }

    fileprivate var key: String { kind.rawValue + ":" + (digest ?? url.standardizedFileURL.path) }
}

struct Shelf: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    fileprivate(set) var name: String
    fileprivate(set) var color: ShelfColor
    fileprivate(set) var entries: [ShelfEntry]
    fileprivate init(name: String, color: ShelfColor) {
        id = UUID()
        self.name = name
        self.color = color
        entries = []
    }
}

struct ShelfProblem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var shelves: [Shelf]
    @Published private(set) var activeID: UUID
    @Published private(set) var canUndo = false
    var active: Shelf { shelves.first { $0.id == activeID } ?? shelves[0] }
    let directory: URL

    private struct State: Codable {
        var version = 1
        var shelves: [Shelf]
        var activeID: UUID
    }

    private let disk: ShelfDisk
    private var removed: State?
    private var transfers = [UUID: [ShelfEntry]]()

    init(directory: URL? = nil) throws {
        let base = try directory ?? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ).appendingPathComponent("Cove/Shelves", isDirectory: true)
        let disk = try ShelfDisk(directory: base)
        self.disk = disk
        self.directory = disk.root
        if let data = try disk.load() {
            let state = try JSONDecoder().decode(State.self, from: data)
            try Self.validate(state, disk)
            shelves = state.shelves
            activeID = state.activeID
        } else {
            let initial = Shelf(name: "Main", color: .teal)
            shelves = [initial]
            activeID = initial.id
            try disk.save(JSONEncoder().encode(State(shelves: [initial], activeID: initial.id)))
        }
        disk.prune(keeping: Set(shelves.flatMap(\.entries).map(\.id)))
        disk.removeOldDrags()
    }

    private static func validate(_ state: State, _ disk: ShelfDisk) throws {
        let error = ShelfProblem("This shelf database is not valid. No data was replaced.")
        guard state.version == 1, (1...100).contains(state.shelves.count),
              state.shelves.contains(where: { $0.id == state.activeID }) else { throw error }
        var ids = Set<UUID>()
        var names = Set<String>()
        for shelf in state.shelves {
            guard ids.insert(shelf.id).inserted, ShelfDisk.safeName(shelf.name, limit: 160),
                  names.insert(shelf.name.lowercased()).inserted else { throw error }
            var keys = Set<String>()
            for item in shelf.entries {
                guard ids.insert(item.id).inserted, keys.insert(item.key).inserted,
                      ShelfDisk.safeName(item.name), ShelfDisk.safeName(item.originalName),
                      ShelfDisk.local(item.url) else { throw error }
                if item.kind == .file {
                    guard item.digest == nil, !ShelfDisk.inside(item.url, disk.root) else { throw error }
                } else {
                    guard item.url.path == disk.payload(item.id, item.kind).path,
                          item.digest?.count == 64, item.digest?.allSatisfy(\.isHexDigit) == true else { throw error }
                }
            }
        }
    }

    // Persist before publishing. Keep removed private payloads for a single
    // undo, and keep any payloads an asynchronous transfer is still reading.
    private func commit(_ list: [Shelf], _ id: UUID, undo: State? = nil) throws {
        let state = State(shelves: list, activeID: id)
        try Self.validate(state, disk)
        try disk.save(JSONEncoder().encode(state))
        removed = undo
        canUndo = undo != nil
        shelves = list
        activeID = id
        prune()
    }

    private func prune() {
        let retained = shelves + (removed?.shelves ?? [])
        var ids = Set(retained.flatMap(\.entries).map(\.id))
        for entry in transfers.values.joined() { ids.insert(entry.id) }
        disk.prune(keeping: ids)
    }

    private func edit(removal: Bool = false, _ update: (inout Shelf) throws -> Void) throws {
        var list = shelves
        guard let i = list.firstIndex(where: { $0.id == activeID }) else { throw ShelfProblem("Select a shelf first.") }
        try update(&list[i])
        guard list != shelves else { return }
        let prior = removal ? State(shelves: shelves, activeID: activeID) : nil
        try commit(list, activeID, undo: prior)
    }

    func select(_ id: UUID) throws {
        guard shelves.contains(where: { $0.id == id }) else { throw ShelfProblem("That shelf no longer exists.") }
        if activeID != id { try commit(shelves, id, undo: removed) }
    }

    private func title(_ name: String, except id: UUID? = nil) throws -> String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ShelfDisk.safeName(value, limit: 160) else { throw ShelfProblem("Use a short name without slashes or colons.") }
        guard !shelves.contains(where: { $0.id != id && $0.name.lowercased() == value.lowercased() }) else {
            throw ShelfProblem("A shelf already uses that name.")
        }
        return value
    }

    func create(name: String, color: ShelfColor) throws {
        guard shelves.count < 100 else { throw ShelfProblem("Up to 100 shelves are supported.") }
        let shelf = Shelf(name: try title(name), color: color)
        try commit(shelves + [shelf], shelf.id)
    }

    func rename(name: String, color: ShelfColor) throws {
        let value = try title(name, except: activeID)
        try edit { $0.name = value; $0.color = color }
    }

    func deleteActive() throws {
        guard shelves.count > 1 else { throw ShelfProblem("Keep at least one shelf.") }
        let rest = shelves.filter { $0.id != activeID }
        try commit(rest, rest[0].id, undo: State(shelves: shelves, activeID: activeID))
    }

    private func reference(_ original: URL) throws -> (url: URL, folder: Bool) {
        guard ShelfDisk.local(original) else { throw ShelfProblem("Choose a local file or folder.") }
        let url = original.standardizedFileURL
        let resolved = url.resolvingSymlinksInPath()
        guard ShelfDisk.accessible(url), !ShelfDisk.inside(resolved, disk.root), !ShelfDisk.inside(disk.root, resolved) else {
            throw ShelfProblem("Choose an available file or folder separate from Cove’s storage. Drag the target of a symbolic link.")
        }
        guard ShelfDisk.safeName(url.lastPathComponent) else { throw ShelfProblem("This filename cannot be staged safely.") }
        return (url, try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true)
    }

    /// Replace only the reference. Never move or rename either source.
    func relink(_ id: UUID, to file: URL) throws {
        guard let index = active.entries.firstIndex(where: { $0.id == id }) else {
            throw ShelfProblem("This item is no longer on the selected shelf.")
        }
        let old = active.entries[index]
        guard old.kind == .file, old.missing else { throw ShelfProblem("Only missing original files can be relinked.") }
        let selected = try reference(file)
        guard old.folder == selected.folder else { throw ShelfProblem(old.folder ? "Choose a folder." : "Choose a file.") }
        let original = selected.url.lastPathComponent
        var name = original
        if old.name != old.originalName {
            let stem = old.folder ? old.name : (old.name as NSString).deletingPathExtension
            let ext = old.folder ? "" : selected.url.pathExtension
            name = stem + (ext.isEmpty ? "" : "." + ext)
        }
        guard ShelfDisk.safeName(name) else { throw ShelfProblem("The replacement name is too long.") }
        let item = ShelfEntry(id: id, kind: .file, url: selected.url, addedAt: old.addedAt,
                              originalName: original, name: name, digest: nil, folder: old.folder)
        guard !active.entries.contains(where: { $0.id != id && $0.key == item.key }) else {
            throw ShelfProblem("That original is already on this shelf.")
        }
        try edit { $0.entries[index] = item }
    }

    @discardableResult
    func add(_ items: [ShelfInput]) throws -> Int {
        var keys = Set(active.entries.map(\.key))
        var appended = [ShelfEntry]()
        do {
            for input in items {
                let id = UUID(), kind: ShelfKind, url: URL, name: String
                var folder = false, data: Data?
                switch input {
                case .file(let original):
                    let source = try reference(original)
                    url = source.url
                    folder = source.folder
                    kind = .file
                    name = url.lastPathComponent
                case .image(let bytes):
                    guard bytes.count <= 64 * 1024 * 1024, bytes.starts(with: [137,80,78,71,13,10,26,10]),
                          bytes.suffix(12).elementsEqual([0,0,0,0,73,69,78,68,174,66,96,130]),
                          let image = CGImageSourceCreateWithData(bytes as CFData, nil),
                          CGImageSourceGetCount(image) > 0, CGImageSourceGetStatus(image) == .statusComplete,
                          CGImageSourceCopyPropertiesAtIndex(image, 0, nil) != nil else {
                        throw ShelfProblem("Use a valid PNG image up to 64 MiB.")
                    }
                    kind = .image
                    name = "Image.png"
                    data = bytes
                    url = disk.payload(id, kind)
                case .text(let text):
                    guard !text.isEmpty, text.utf8.count <= 2 * 1024 * 1024 else {
                        throw ShelfProblem("Use nonempty text up to 2 MiB.")
                    }
                    kind = .text
                    name = "Text.txt"
                    data = Data(text.utf8)
                    url = disk.payload(id, kind)
                case .link(let link):
                    guard ["http", "https"].contains(link.scheme?.lowercased() ?? ""),
                          let host = link.host, !host.isEmpty, link.user == nil, link.password == nil,
                          link.absoluteString.utf8.count <= 16384 else {
                        throw ShelfProblem("Use an HTTP or HTTPS link without embedded credentials.")
                    }
                    kind = .link
                    name = ShelfDisk.safeName(host, limit: 160) ? host + ".webloc" : "Link.webloc"
                    data = try PropertyListSerialization.data(fromPropertyList: ["URL": link.absoluteString], format: .xml, options: 0)
                    url = disk.payload(id, kind)
                }
                guard ShelfDisk.safeName(name) else { throw ShelfProblem("This filename cannot be staged safely.") }
                let digest = data.map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
                let entry = ShelfEntry(id: id, kind: kind, url: url, addedAt: Date(),
                                       originalName: name, name: name, digest: digest, folder: folder)
                guard keys.insert(entry.key).inserted else { continue }
                if let data { try disk.writePayload(data, to: url) }
                appended.append(entry)
            }
            if !appended.isEmpty { try edit { $0.entries.append(contentsOf: appended) } }
            return appended.count
        } catch {
            prune()
            throw error
        }
    }

    func remove(_ ids: Set<UUID>) throws {
        guard !ids.isEmpty else { return }
        _ = try selected(ids)
        try edit(removal: true) { $0.entries.removeAll { ids.contains($0.id) } }
    }

    /// Move references. Reject conflicts to preserve both shelves’ copy names.
    func move(_ ids: Set<UUID>, to destination: UUID) throws {
        let entries = try selected(ids)
        guard destination != activeID,
              let source = shelves.firstIndex(where: { $0.id == activeID }),
              let target = shelves.firstIndex(where: { $0.id == destination }) else {
            throw ShelfProblem("Choose a different shelf.")
        }
        let existing = Set(shelves[target].entries.map(\.key))
        guard entries.allSatisfy({ !existing.contains($0.key) }) else {
            throw ShelfProblem("The destination already has one of those items. Nothing was moved.")
        }
        var list = shelves
        list[source].entries.removeAll { ids.isEmpty || ids.contains($0.id) }
        list[target].entries.append(contentsOf: entries)
        try commit(list, activeID, undo: State(shelves: shelves, activeID: activeID))
    }

    func clear() throws { try edit(removal: true) { $0.entries.removeAll() } }
    func undo() throws {
        guard let prior = removed else { return }
        try commit(prior.shelves, prior.activeID)
    }

    func sort(_ order: ShelfSort) throws {
        try edit { shelf in
            shelf.entries.sort {
                switch order {
                case .name: return $0.name.localizedStandardCompare($1.name) == .orderedAscending
                case .kind: return $0.kind.rawValue < $1.kind.rawValue
                case .newest: return $0.addedAt > $1.addedAt
                case .oldest: return $0.addedAt < $1.addedAt
                }
            }
        }
    }

    func batchRename(_ ids: Set<UUID>, prefix: String, start: Int = 1) throws {
        if !ids.isEmpty { _ = try selected(ids) }
        let prefix = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (0...999999999).contains(start), prefix.isEmpty || ShelfDisk.safeName(prefix, limit: 160) else {
            throw ShelfProblem("Use a short prefix without slashes or colons and a nonnegative starting number.")
        }
        var next = start
        try edit { shelf in
            for index in shelf.entries.indices where ids.isEmpty || ids.contains(shelf.entries[index].id) {
                let item = shelf.entries[index]
                let ext = item.folder ? "" : (item.originalName as NSString).pathExtension
                let name = (prefix.isEmpty ? "" : prefix + "-") + String(format: "%02d", next) + (ext.isEmpty ? "" : "." + ext)
                guard ShelfDisk.safeName(name) else { throw ShelfProblem("The resulting filename is too long.") }
                shelf.entries[index].name = name
                next += 1
            }
        }
    }

    func resetNames(_ ids: Set<UUID>) throws {
        if !ids.isEmpty { _ = try selected(ids) }
        try edit { shelf in
            for i in shelf.entries.indices where ids.isEmpty || ids.contains(shelf.entries[i].id) {
                shelf.entries[i].name = shelf.entries[i].originalName
            }
        }
    }

    private func selected(_ ids: Set<UUID>) throws -> [ShelfEntry] {
        let entries = active.entries.filter { ids.isEmpty || ids.contains($0.id) }
        guard !entries.isEmpty, ids.isEmpty || entries.count == ids.count else {
            throw ShelfProblem("Select available items on this shelf.")
        }
        return entries
    }

    func urls(for ids: Set<UUID>) throws -> [URL] {
        try disk.drag(selected(ids))
    }

    private func transfer<T: Sendable>(_ ids: Set<UUID>, work: @Sendable @escaping (ShelfDisk, [ShelfEntry]) throws -> T) async throws -> T {
        let token = UUID(), entries = try selected(ids)
        transfers[token] = entries
        defer { transfers[token] = nil; prune() }
        let task = Task.detached(priority: .userInitiated) { [disk] in try work(disk, entries) }
        return try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
    }

    func prepareURLs(for ids: Set<UUID>) async throws -> [URL] {
        try await transfer(ids) { try $0.drag($1) }
    }

    /// Capture only completed batches. A transfer that begins during cleanup
    /// uses a distinct directory and is never part of this snapshot.
    func purgeTemporaryCopies() async throws {
        guard transfers.isEmpty else { throw ShelfProblem("Wait for the current transfer to finish.") }
        let batches = try disk.dragBatches()
        try await Task.detached(priority: .utility) { [disk] in
            try disk.removeBatches(batches)
        }.value
    }

    func export(_ ids: Set<UUID>, to folder: URL, zip: Bool) async throws -> URL {
        let title = active.name
        return try await transfer(ids) { try $0.export($1, title: title, into: folder, zip: zip) }
    }
}
