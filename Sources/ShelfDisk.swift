import Foundation
import Darwin
import CryptoKit

/// One writer owns the private directory. Background copies work in unique
/// subdirectories. The store keeps their source payloads alive until completion.
final class ShelfDisk: Sendable {
    let root: URL
    private let lock: Int32
    private var items: URL { root.appendingPathComponent("Items", isDirectory: true) }
    private var drags: URL { root.appendingPathComponent("Drag Copies", isDirectory: true) }
    private var manifest: URL { root.appendingPathComponent("Shelves.json") }
    private static var permissions: [FileAttributeKey: Any] { [.posixPermissions: 0o700] }

    init(directory: URL) throws {
        guard Self.local(directory) else { throw ShelfProblem("The private storage folder must be local.") }
        try Self.ensurePrivate(directory)
        root = directory.standardizedFileURL.resolvingSymlinksInPath()
        let fd = Darwin.open(root.appendingPathComponent("Store.lock").path, O_RDWR | O_CREAT | O_NOFOLLOW, 0o600)
        guard fd >= 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            if fd >= 0 { Darwin.close(fd) }
            throw ShelfProblem("Cove’s storage is unavailable or already in use.")
        }
        lock = fd
        try Self.ensurePrivate(items)
        try Self.ensurePrivate(drags)
        var transient = drags
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try? transient.setResourceValues(attributes)
    }

    deinit { Darwin.close(lock) }

    static func local(_ url: URL) -> Bool {
        url.isFileURL && (url.host ?? "").isEmpty && url.path.hasPrefix("/") && !url.path.contains("\0")
    }

    static func safeName(_ name: String, limit: Int = 255) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name != "." && name != ".." &&
        !name.contains("/") && !name.contains(":") && !name.contains("\\") &&
        name.rangeOfCharacter(from: .controlCharacters) == nil && name.utf8.count <= limit
    }

    static func inside(_ child: URL, _ directory: URL) -> Bool {
        let path = child.standardizedFileURL.path.lowercased()
        let base = directory.standardizedFileURL.path.lowercased()
        return path == base || path.hasPrefix(base == "/" ? "/" : base + "/")
    }

    private static func mode(_ url: URL) -> mode_t? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return info.st_mode & S_IFMT
    }

    static func accessible(_ url: URL, folder: Bool? = nil) -> Bool {
        guard local(url), let kind = mode(url), kind == S_IFREG || kind == S_IFDIR else { return false }
        if let folder, (kind == S_IFDIR) != folder { return false }
        return FileManager.default.isReadableFile(atPath: url.path)
    }

    private static func ensurePrivate(_ url: URL) throws {
        let fm = FileManager.default
        if mode(url) == nil {
            try fm.createDirectory(at: url, withIntermediateDirectories: true, attributes: permissions)
        }
        guard mode(url) == S_IFDIR else { throw ShelfProblem("A private folder is missing or was replaced.") }
    }

    static func read(_ url: URL, limit: Int) throws -> Data {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw ShelfProblem("A saved item cannot be read.") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= limit else {
            throw ShelfProblem("A saved item is not a supported file.")
        }
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit, data.count == info.st_size else { throw ShelfProblem("A saved item changed while reading.") }
        return data
    }

    func load() throws -> Data? {
        if Self.mode(manifest) == nil && errno == ENOENT {
            // Missing metadata is not proof that old payloads can be discarded.
            for folder in [items, drags] {
                if try !FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty {
                    throw ShelfProblem("The shelf index is missing. Existing private files were left in place.")
                }
            }
            return nil
        }
        return try Self.read(manifest, limit: 32 * 1024 * 1024)
    }

    func save(_ data: Data) throws {
        guard data.count <= 32 * 1024 * 1024 else { throw ShelfProblem("The shelf index has reached its size limit.") }
        guard Self.mode(root) == S_IFDIR else { throw ShelfProblem("Storage is no longer available.") }
        let temp = root.appendingPathComponent(UUID().uuidString + ".tmp")
        try writePayload(data, to: temp)
        defer { unlink(temp.path) }
        guard Darwin.rename(temp.path, manifest.path) == 0 else { throw ShelfProblem("Could not save the shelf index.") }
    }

    func payload(_ id: UUID, _ kind: ShelfKind) -> URL {
        let ext = kind == .image ? "png" : kind == .link ? "webloc" : "txt"
        return items.appendingPathComponent(id.uuidString + "." + ext)
    }

    func writePayload(_ data: Data, to url: URL) throws {
        guard Self.mode(root) == S_IFDIR, Self.mode(items) == S_IFDIR else {
            throw ShelfProblem("Private storage is no longer available.")
        }
        try data.write(to: url, options: .withoutOverwriting)
        guard chmod(url.path, 0o600) == 0 else {
            unlink(url.path)
            throw ShelfProblem("Could not secure the private file.")
        }
    }

    func prune(keeping ids: Set<UUID>) {
        guard Self.mode(root) == S_IFDIR, Self.mode(items) == S_IFDIR,
              let files = try? FileManager.default.contentsOfDirectory(at: items, includingPropertiesForKeys: nil) else { return }
        for file in files where ["png", "txt", "webloc"].contains(file.pathExtension) {
            if let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent), !ids.contains(id) {
                unlink(file.path)
            }
        }
    }

    func dragBatches() throws -> [URL] {
        guard Self.mode(root) == S_IFDIR, Self.mode(drags) == S_IFDIR else {
            throw ShelfProblem("The drag-copy folder is unavailable.")
        }
        return try FileManager.default.contentsOfDirectory(at: drags, includingPropertiesForKeys: nil)
            .filter { UUID(uuidString: $0.lastPathComponent) != nil && Self.mode($0) == S_IFDIR }
    }

    func removeBatches(_ batches: [URL]) throws {
        for copy in batches {
            guard copy.deletingLastPathComponent().path == drags.path,
                  UUID(uuidString: copy.lastPathComponent) != nil,
                  Self.mode(root) == S_IFDIR, Self.mode(drags) == S_IFDIR else {
                throw ShelfProblem("The drag-copy folder changed. Cleanup stopped.")
            }
            if Self.mode(copy) == S_IFDIR { try FileManager.default.removeItem(at: copy) }
        }
    }

    func removeOldDrags() {
        if let batches = try? dragBatches() { try? removeBatches(batches) }
    }

    private static func scratch(in folder: URL, prefix: String = "") throws -> URL {
        let directory = folder.appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: permissions)
        return directory
    }

    private static func variant(_ title: String, number: Int, folder: Bool = false) -> String {
        guard number > 1 else { return title }
        let suffix = " (\(number))"
        let ext = folder ? "" : (title as NSString).pathExtension
        let tail = ext.isEmpty || ext.utf8.count > 200 ? "" : "." + ext
        var base = String(title.dropLast(tail.count))
        while base.utf8.count + suffix.utf8.count + tail.utf8.count > 255 && !base.isEmpty { base.removeLast() }
        return base + suffix + tail
    }

    /// A copied link must continue to point inside its own copy. Resolve
    /// links component by component without opening an external destination.
    private static func checkLink(_ link: URL, in folder: URL) throws {
        var base = link.deletingLastPathComponent()
        var remaining = [link.lastPathComponent]
        var count = 0
        let problem = ShelfProblem("“\(link.lastPathComponent)” is a broken or external symbolic link. Choose its target instead.")
        while let component = remaining.popLast() {
            if component == "." { continue }
            if component == ".." {
                guard base.path != folder.path else { throw problem }
                base.deleteLastPathComponent()
                continue
            }
            let next = base.appendingPathComponent(component, isDirectory: false)
            switch mode(next) {
            case S_IFLNK:
                count += 1
                guard count <= 40 else { throw problem }
                let target = try FileManager.default.destinationOfSymbolicLink(atPath: next.path)
                guard !target.hasPrefix("/"), !target.contains("\\"), !target.contains(":") else { throw problem }
                remaining.append(contentsOf: target.split(separator: "/").reversed().map(String.init))
            case S_IFDIR: base = next
            case S_IFREG: guard remaining.isEmpty else { throw problem }
            default: throw problem
            }
        }
    }

    private static func checkTree(_ folder: URL) throws {
        var failure: Error?
        guard let entries = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [],
            options: [], errorHandler: { _, error in failure = error; return false }) else {
            throw ShelfProblem("This folder cannot be read.")
        }
        for case let child as URL in entries {
            try Task.checkCancellation()
            switch mode(child) {
            case S_IFREG, S_IFDIR: continue
            case S_IFLNK: try checkLink(child, in: folder)
            default: throw ShelfProblem("This folder contains an unavailable or special file. Choose regular files instead.")
            }
        }
        if let failure { throw failure }
    }

    private static func verify(_ copied: URL, entry: ShelfEntry) throws {
        if entry.folder {
            guard mode(copied) == S_IFDIR else { throw ShelfProblem("The source folder changed. Try again.") }
            try checkTree(copied)
            return
        }
        guard mode(copied) == S_IFREG else { throw ShelfProblem("The source file changed. Try again.") }
        if let digest = entry.digest {
            let data = try read(copied, limit: entry.kind == .image ? 64 * 1024 * 1024 : 2 * 1024 * 1024)
            let result = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard result == digest else {
                throw ShelfProblem("“\(entry.name)” changed in private storage. Remove it and paste it again.")
            }
        }
    }

    private func preflight(_ entries: [ShelfEntry], destination: URL) throws {
        for entry in entries {
            try Task.checkCancellation()
            let source = entry.url.resolvingSymlinksInPath()
            guard !entry.missing, Self.mode(source) == (entry.folder ? S_IFDIR : S_IFREG) else {
                throw ShelfProblem("“\(entry.name)” is missing or unavailable. No copies were exported.")
            }
            if entry.kind == .file {
                guard !Self.inside(source, root), !Self.inside(root, source), !Self.inside(destination, source) else {
                    throw ShelfProblem("Choose a separate folder. A source contains the destination or Cove’s private storage.")
                }
                if entry.folder { try Self.checkTree(source) }
            } else {
                guard Self.inside(source, items), Self.mode(items) == S_IFDIR else {
                    throw ShelfProblem("A private payload is no longer available.")
                }
            }
        }
    }

    private func copy(_ entries: [ShelfEntry], to directory: URL) throws -> [URL] {
        var next = [String: Int]()
        var urls = [URL]()
        for entry in entries {
            try Task.checkCancellation()
            let key = entry.name.lowercased()
            var number = next[key] ?? 1
            var target: URL
            repeat {
                target = directory.appendingPathComponent(Self.variant(entry.name, number: number, folder: entry.folder), isDirectory: entry.folder)
                number += 1
            } while Self.mode(target) != nil
            next[key] = number
            // Prefer an independent copy-on-write clone, never a hard link.
            if clonefile(entry.url.path, target.path, UInt32(CLONE_NOFOLLOW)) != 0 {
                try FileManager.default.copyItem(at: entry.url, to: target)
            }
            try Self.verify(target, entry: entry)
            try Task.checkCancellation()
            urls.append(target)
        }
        return urls
    }

    func drag(_ entries: [ShelfEntry]) throws -> [URL] {
        guard Self.mode(root) == S_IFDIR, Self.mode(drags) == S_IFDIR else {
            throw ShelfProblem("The drag-copy folder is unavailable.")
        }
        try preflight(entries, destination: drags)
        let scratch = try Self.scratch(in: drags)
        do { return try copy(entries, to: scratch) }
        catch { try? FileManager.default.removeItem(at: scratch); throw error }
    }

    func export(_ entries: [ShelfEntry], title: String, into folder: URL, zip: Bool) throws -> URL {
        guard Self.local(folder) else { throw ShelfProblem("Choose a local destination folder.") }
        let destination = folder.standardizedFileURL.resolvingSymlinksInPath()
        guard Self.mode(destination) == S_IFDIR, !Self.inside(destination, root) else {
            throw ShelfProblem("Choose a destination folder outside Cove’s private storage.")
        }
        try preflight(entries, destination: destination)
        let scratch = try Self.scratch(in: destination, prefix: ".cove-")
        defer { try? FileManager.default.removeItem(at: scratch) }
        let output = scratch.appendingPathComponent(title, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false, attributes: Self.permissions)
        _ = try copy(entries, to: output)
        try Task.checkCancellation()
        var finished = output
        if zip {
            finished = scratch.appendingPathComponent(title + ".zip")
            let tool = Process()
            tool.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            tool.arguments = ["-c", "-k", "--norsrc", "--keepParent", output.path, finished.path]
            tool.standardOutput = FileHandle.nullDevice
            tool.standardError = FileHandle.nullDevice
            try tool.run()
            tool.waitUntilExit()
            guard tool.terminationStatus == 0, Self.mode(finished) == S_IFREG else {
                throw ShelfProblem("The ZIP archive could not be completed.")
            }
        }
        try Task.checkCancellation()
        for index in 1...10000 {
            let name = Self.variant(title, number: index, folder: true) + (zip ? ".zip" : "")
            let target = destination.appendingPathComponent(name, isDirectory: !zip)
            if renamex_np(finished.path, target.path, UInt32(RENAME_EXCL)) == 0 { return target }
            if errno != EEXIST { throw ShelfProblem("Could not place the export in the selected folder.") }
        }
        throw ShelfProblem("There are too many similarly named exports here.")
    }
}
