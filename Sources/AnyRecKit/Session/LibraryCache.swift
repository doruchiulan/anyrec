import Foundation

/// `RecordingLibrary.entries` for an interface that keeps asking: a recording whose files
/// have not changed since the last answer keeps its entry, everything else is read again.
/// In memory only, and a value: a reload works on a copy, and the owner keeps the copy of
/// the reload whose answer it used.
public struct LibraryCache: Sendable {
    private var known: [URL: (signature: FolderSignature, entry: LibraryEntry)] = [:]
    private let read: @Sendable (URL) -> LibraryEntry

    public init() { self.init { RecordingLibrary.entry(at: $0) } }

    init(read: @escaping @Sendable (URL) -> LibraryEntry) { self.read = read }

    public mutating func entries(in root: URL) -> [LibraryEntry] {
        var current: [URL: (signature: FolderSignature, entry: LibraryEntry)] = [:]
        let entries = RecordingLibrary.entries(in: root) { folder in
            let layout = RecordingLayout(directory: folder)
            /// Before the read, so a write during it shows as a change the next time.
            let signature = try? FolderSignature(layout)
            if let signature, let old = known[layout.directory], old.signature == signature {
                current[layout.directory] = old
                return old.entry
            }
            guard RecordingLibrary.isRecording(folder) else { return nil }
            let entry = read(folder)
            if let signature { current[layout.directory] = (signature, entry) }
            return entry
        }
        known = current
        return entries
    }
}

/// Everything `RecordingLibrary.entry` depends on, without opening a file: what is in each
/// place of the folder, the folder itself, and the time zone its name is read in. Throws
/// when that cannot be told from here.
struct FolderSignature: Equatable, Sendable {
    private struct Item: Equatable, Sendable {
        let name: String
        let device: dev_t
        let inode: ino_t
        var size: off_t = 0
        /// Nanoseconds. A folder's own times move with files that are listed anyway.
        var modified = 0
        var changed = 0
        var created = 0
    }

    private let zone = TimeZone.current.identifier
    private let places: [[Item]]

    init(_ layout: RecordingLayout) throws {
        places = try RecordingLayout.Place.allCases.map { try Self.items(in: layout.folder($0).path) }
        guard places.first?.isEmpty == false else { throw POSIXError(.ENOENT) }
    }

    /// The folder itself, as ".", and what is in it; empty when there is no such folder.
    private static func items(in folder: String) throws -> [Item] {
        guard let stream = opendir(folder) else {
            if errno == ENOENT { return [] }
            throw failure()
        }
        defer { closedir(stream) }
        var items: [Item] = []
        errno = 0
        while let entry = readdir(stream) {
            let item: Item? = try withUnsafePointer(to: &entry.pointee.d_name) {
                try $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) {
                    strcmp($0, "..") == 0 ? nil : try Self.item($0, in: dirfd(stream))
                }
            }
            if let item { items.append(item) }
            errno = 0
        }
        guard errno == 0 else { throw failure() }
        return items
    }

    private static func item(_ name: UnsafePointer<CChar>, in folder: Int32) throws -> Item {
        var info = stat()
        guard fstatat(folder, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw failure() }
        /// A link's target changes unseen, and a file still in the cloud may not have been readable.
        guard info.st_mode & S_IFMT != S_IFLNK, info.st_flags & UInt32(SF_DATALESS) == 0 else {
            throw CocoaError(.fileReadUnknown)
        }
        var item = Item(name: String(cString: name), device: info.st_dev, inode: info.st_ino)
        if info.st_mode & S_IFMT == S_IFDIR {
            item.created = nanoseconds(info.st_birthtimespec)
        } else {
            item.size = info.st_size
            item.modified = nanoseconds(info.st_mtimespec)
            item.changed = nanoseconds(info.st_ctimespec)
        }
        return item
    }

    private static func nanoseconds(_ time: timespec) -> Int { time.tv_sec &* 1_000_000_000 &+ time.tv_nsec }

    private static func failure() -> POSIXError { POSIXError(.init(rawValue: errno) ?? .EIO) }
}
