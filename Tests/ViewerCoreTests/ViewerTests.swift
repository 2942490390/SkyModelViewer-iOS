import XCTest
import ZIPFoundation
@testable import ViewerCore

final class ViewerTests: XCTestCase {
    let vertices = "v 0 0 0\nv 1 0 0\nv 0 1 0\n"
    func testKindsAndSearch() throws {
        var catalog = Catalog()
        for path in ["a.OBJ", "a.mesh", "a.ktx2", "Audio/A.bank", "a.animpack", "Objects.level.bin", "Other.bin"] {
            try catalog.add(path, bytes: 5)
        }
        XCTAssertEqual(catalog.items.map(\.kind), Kind.allCases)
        XCTAssertTrue(catalog.items[3].matches("audio", .bank))
        XCTAssertFalse(catalog.items[3].matches("", .mesh))
    }
    func testPaths() throws {
        var catalog = Catalog()
        for name in ["../bad", "/abs", "a//b", "a\\b", "a/./x", "x\0y", String(repeating: "a", count: 1025)] {
            XCTAssertThrowsError(try catalog.add(name, bytes: 0))
        }
        try catalog.add("valid.obj", bytes: 1)
        XCTAssertThrowsError(try catalog.add("valid.obj", bytes: 1))
    }
    func testIndices() throws {
        let model = try Geometry(Data((vertices + "f 1/2 2//1 3 # test").utf8))
        XCTAssertEqual(model.indices, [0, 1, 2]); XCTAssertEqual(model.points.count, 3)
        for face in ["", "f 0 2 3", "f -1 2 3", "f 4 2 3", "f 1 2 3 1", "v nan 0 0\nf 1 2 3"] {
            XCTAssertThrowsError(try Geometry(Data((vertices + face).utf8)))
        }
    }
    func testBudgetBeforeIO() {
        let source = Source(url: URL(fileURLWithPath: "/absent.zip"))
        XCTAssertThrowsError(try source.read(Item(path: "x.obj", bytes: UInt64.max, kind: .obj))) { error in
            guard case Problem.limit = error else { return XCTFail("unexpected error") }
        }
    }
    func testArchiveRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ipa")
        defer { try? FileManager.default.removeItem(at: url) }
        let data = Data((vertices + "f 1 2 3").utf8)
        do {
            let archive = try Archive(url: url, accessMode: .create)
            try archive.addEntry(with: "Payload/Demo.app/Data/a.obj", type: .file, uncompressedSize: Int64(data.count), compressionMethod: .deflate) { position, count in
                data.subdata(in: Int(position)..<min(data.count, Int(position) + count))
            }
        }
        let source = Source(url: url)
        let item = try XCTUnwrap(source.list().first)
        XCTAssertEqual(try source.read(item), data)
    }
}

extension ViewerTests {
    private func le32(_ v: UInt32) -> [UInt8] {
        [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]
    }
    private func le64(_ v: UInt64) -> [UInt8] {
        le32(UInt32(v & 0xFFFFFFFF)) + le32(UInt32(v >> 32))
    }
    private func makeKTX1(internalFormat: UInt32, width: UInt32, height: UInt32, payload: Data) -> Data {
        var d = Data([0xAB, 0x4B, 0x54, 0x58, 0x20, 0x31, 0x31, 0xBB, 0x0D, 0x0A, 0x1A, 0x0A])
        d.append(contentsOf: le32(0x04030201))
        d.append(contentsOf: le32(0))
        d.append(contentsOf: le32(1))
        d.append(contentsOf: le32(0))
        d.append(contentsOf: le32(internalFormat))
        d.append(contentsOf: le32(0))
        d.append(contentsOf: le32(width))
        d.append(contentsOf: le32(height))
        d.append(contentsOf: [UInt8](repeating: 0, count: 20))
        d.append(contentsOf: le32(UInt32(payload.count)))
        d.append(payload)
        return d
    }
    private func makeKTX2(vkFormat: UInt32, width: UInt32, height: UInt32, scheme: UInt32, payload: Data) -> Data {
        var d = Data([0xAB, 0x4B, 0x54, 0x58, 0x20, 0x32, 0x30, 0xBB, 0x0D, 0x0A, 0x1A, 0x0A])
        d.append(contentsOf: le32(vkFormat))
        d.append(contentsOf: le32(1))
        d.append(contentsOf: le32(width))
        d.append(contentsOf: le32(height))
        d.append(contentsOf: le32(0))
        d.append(contentsOf: le32(0))
        d.append(contentsOf: le32(1))
        d.append(contentsOf: le32(1))
        d.append(contentsOf: le32(scheme))
        d.append(contentsOf: [UInt8](repeating: 0, count: 32))
        d.append(contentsOf: le64(104))
        d.append(contentsOf: le64(UInt64(payload.count)))
        d.append(contentsOf: le64(UInt64(payload.count)))
        d.append(payload)
        return d
    }
    func testKTX1ASTC() throws {
        let payload = Data(repeating: 0x5A, count: 16)
        let image = try KTXImage.parse(makeKTX1(internalFormat: 0x93B0, width: 4, height: 4, payload: payload))
        XCTAssertEqual(image.layout, .astc(width: 4, height: 4, srgb: false))
        XCTAssertEqual(image.rowBytes, 16)
        XCTAssertEqual(image.levelData, payload)
    }
    func testKTX2RGBA8() throws {
        let payload = Data(repeating: 0x11, count: 16)
        let image = try KTXImage.parse(makeKTX2(vkFormat: 37, width: 2, height: 2, scheme: 0, payload: payload))
        XCTAssertEqual(image.layout, .rgba8)
        XCTAssertEqual(image.rowBytes, 8)
        XCTAssertEqual(image.levelData, payload)
    }
    func testKTXRejectsInvalidAndSupercompressed() {
        XCTAssertThrowsError(try KTXImage.parse(Data([0xAB, 0x4B, 0x54, 0x58])))
        let supercompressed = makeKTX2(vkFormat: 37, width: 2, height: 2, scheme: 3, payload: Data(repeating: 0, count: 16))
        XCTAssertThrowsError(try KTXImage.parse(supercompressed))
        let unknown = makeKTX1(internalFormat: 0x9999, width: 4, height: 4, payload: Data(repeating: 0, count: 16))
        XCTAssertThrowsError(try KTXImage.parse(unknown))
    }
    func testScanDiagnosticsAndPeek() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: url) }
        let known = Data([0x01, 0x02, 0x03, 0x04])
        let other = Data("x".utf8)
        let archive = try Archive(url: url, accessMode: .create)
        try archive.addEntry(with: "Data/a.mesh", type: .file, uncompressedSize: Int64(known.count), compressionMethod: .deflate) { p, c in
            known.subdata(in: Int(p)..<min(known.count, Int(p) + c))
        }
        try archive.addEntry(with: "Data/readme.txt", type: .file, uncompressedSize: Int64(other.count), compressionMethod: .deflate) { p, c in
            other.subdata(in: Int(p)..<min(other.count, Int(p) + c))
        }
        let source = Source(url: url)
        let report = try source.scan()
        XCTAssertEqual(report.entries, 2)
        XCTAssertEqual(report.items.count, 1)
        XCTAssertEqual(report.unknown, [UnknownType(ext: "txt", count: 1)])
        XCTAssertEqual(try source.peek(report.items[0]), known)
    }
}
