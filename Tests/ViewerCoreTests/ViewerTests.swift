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
