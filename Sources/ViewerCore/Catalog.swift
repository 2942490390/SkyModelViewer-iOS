import Foundation
import ZIPFoundation

enum Problem: LocalizedError {
    case invalid, limit, geometry
    var errorDescription: String? {
        switch self {
        case .invalid: return "文件无效、路径重复或资源已变化，请重新导入。"
        case .limit: return "目录过大或 OBJ 超出预览限制。"
        case .geometry: return "仅支持有限坐标和正向索引的三角面 OBJ。"
        }
    }
}

enum Kind: String, CaseIterable {
    case obj = "OBJ", mesh = "模型", texture = "贴图", bank = "音频库", animation = "动作", level = "地图"
}
struct Item: Identifiable, Equatable {
    let path: String
    let bytes: UInt64
    let kind: Kind
    var id: String { path }
    func matches(_ text: String, _ category: Kind?) -> Bool {
        (category == nil || category == kind) && (text.isEmpty || path.localizedCaseInsensitiveContains(text))
    }
}
struct Catalog {
    private var seen = Set<String>()
    private(set) var items = [Item]()
    mutating func add(_ path: String, bytes: UInt64) throws {
        guard path.utf8.count <= 1024, !path.contains("\\"), !path.contains("\0"),
              !path.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }),
              seen.insert(path).inserted else { throw Problem.invalid }
        let kind: Kind
        switch (path as NSString).pathExtension.lowercased() {
        case "obj": kind = .obj
        case "mesh", "meshes": kind = .mesh
        case "ktx", "ktx2": kind = .texture
        case "bank": kind = .bank
        case "animpack": kind = .animation
        case "bin" where path.lowercased().hasSuffix(".level.bin"): kind = .level
        default: return
        }
        items.append(Item(path: path, bytes: bytes, kind: kind))
    }
}
struct Source {
    let url: URL
    static let limit = 4 * 1024 * 1024
    private func scoped<T>(_ body: () throws -> T) rethrows -> T {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }
    func list() throws -> [Item] {
        try scoped {
            var catalog = Catalog()
            if url.pathExtension.lowercased() == "obj" {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                guard let size, size >= 0 else { throw Problem.invalid }
                try catalog.add(url.lastPathComponent, bytes: UInt64(size))
            } else {
                let archive = try Archive(url: url, accessMode: .read)
                for (index, entry) in archive.enumerated() {
                    guard index < 50000 else { throw Problem.limit }
                    if entry.type == .directory { continue }
                    guard entry.type == .file else { throw Problem.invalid }
                    try catalog.add(entry.path, bytes: UInt64(entry.uncompressedSize))
                }
            }
            return catalog.items.sorted { $0.path < $1.path }
        }
    }
    func read(_ item: Item) throws -> Data {
        guard item.kind == .obj, item.bytes <= UInt64(Self.limit) else { throw Problem.limit }
        return try scoped {
            var data = Data()
            if url.pathExtension.lowercased() == "obj" {
                guard url.lastPathComponent == item.path else { throw Problem.invalid }
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                data = try file.read(upToCount: Self.limit + 1) ?? Data()
            } else {
                let archive = try Archive(url: url, accessMode: .read)
                guard let entry = archive[item.path], entry.type == .file,
                      UInt64(entry.uncompressedSize) == item.bytes else { throw Problem.invalid }
                let crc = try archive.extract(entry) { chunk in
                    guard chunk.count <= Self.limit - data.count else { throw Problem.limit }
                    data.append(chunk)
                }
                guard crc == entry.checksum else { throw Problem.invalid }
            }
            guard UInt64(data.count) == item.bytes else { throw Problem.invalid }
            return data
        }
    }
}
