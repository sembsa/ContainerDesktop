import Foundation

/// What `container volume ls` leaves out, read from the volume's disk image.
struct VolumeDisk: Sendable, Equatable {
    /// Space the sparse image really takes; the CLI reports only its capacity.
    let usedBytes: Int64?
    /// Fixed when the volume is created: 1.8 journals new volumes, older CLIs did not.
    let hasJournal: Bool?

    static func read(_ path: String) -> VolumeDisk {
        let url = URL(fileURLWithPath: path)
        let used = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize
        var superblock: Data?
        if let file = try? FileHandle(forReadingFrom: url) {
            defer { try? file.close() }
            if (try? file.seek(toOffset: 1024)) != nil { superblock = try? file.read(upToCount: 1024) }
        }
        return VolumeDisk(usedBytes: used.map(Int64.init), hasJournal: superblock.flatMap(hasJournal(superblock:)))
    }

    /// `nil` when this is not an ext4 superblock (magic 0xEF53 at 0x38).
    static func hasJournal(superblock: Data) -> Bool? {
        let bytes = [UInt8](superblock)
        guard bytes.count > 0x5C, bytes[0x38] == 0x53, bytes[0x39] == 0xEF else { return nil }
        return bytes[0x5C] & 0x04 != 0 // s_feature_compat: HAS_JOURNAL
    }
}
