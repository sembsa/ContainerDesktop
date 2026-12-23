import XCTest

final class VolumeDiskTests: XCTestCase {
    /// The two bytes below are what 1.7 and 1.8 wrote at feature_compat.
    private func superblock(compat: UInt8, magic: [UInt8] = [0x53, 0xEF]) -> Data {
        var bytes = [UInt8](repeating: 0, count: 1024)
        bytes[0x38] = magic[0]; bytes[0x39] = magic[1]; bytes[0x5C] = compat
        return Data(bytes)
    }

    func testJournalBit() {
        XCTAssertEqual(VolumeDisk.hasJournal(superblock: superblock(compat: 0x0C)), true)
        XCTAssertEqual(VolumeDisk.hasJournal(superblock: superblock(compat: 0x08)), false)
    }

    func testAnythingButExt4IsUnknown() {
        XCTAssertNil(VolumeDisk.hasJournal(superblock: superblock(compat: 0x0C, magic: [0, 0])))
        XCTAssertNil(VolumeDisk.hasJournal(superblock: Data()))
    }

    func testReadsFromTheSuperblockOffset() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try (Data(count: 1024) + superblock(compat: 0x0C)).write(to: url)
        XCTAssertEqual(VolumeDisk.read(url.path).hasJournal, true)
        XCTAssertNotNil(VolumeDisk.read(url.path).usedBytes)
        XCTAssertEqual(VolumeDisk.read("/nonexistent"), VolumeDisk(usedBytes: nil, hasJournal: nil))
    }

    func testKubeconfigsAreOwnerOnly() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appending(path: UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let file = dir.appending(path: "old.yaml")
        fm.createFile(atPath: file.path, contents: Data(), attributes: [.posixPermissions: 0o644])
        KubeconfigManager.restrictPermissions(in: dir)
        XCTAssertEqual(try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(try fm.attributesOfItem(atPath: dir.path)[.posixPermissions] as? Int, 0o700)
    }
}
