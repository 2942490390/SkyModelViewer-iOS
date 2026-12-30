import Foundation
import ZIPFoundation

enum Problem: LocalizedError {
    case invalid, limit, geometry, unsupported, truncated
    var errorDescription: String? {
        switch self {
        case .invalid: return "文件无效、路径重复或资源已变化，请重新导入。"
        case .limit: return "目录过大或文件内容超出预览限制。"
        case .geometry: return "仅支持有限坐标和正向索引的三角面 OBJ。"
        case .unsupported: return "当前不支持该资源的像素格式或压缩方式。"
        case .truncated: return "文件内容不完整或已损坏。"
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
struct UnknownType: Identifiable, Equatable {
    let ext: String
    let count: Int
    var id: String { ext }
}
struct ScanReport: Equatable {
    let items: [Item]
    let entries: Int
    let directories: Int
    let unknown: [UnknownType]
}
struct Catalog {
    private var seen = Set<String>()
    private(set) var items = [Item]()
    static func kind(for path: String) -> Kind? {
        switch (path as NSString).pathExtension.lowercased() {
        case "obj": return .obj
        case "mesh", "meshes": return .mesh
        case "ktx", "ktx2": return .texture
        case "bank": return .bank
        case "animpack": return .animation
        case "bin" where path.lowercased().hasSuffix(".level.bin"): return .level
        default: return nil
        }
    }
    mutating func add(_ path: String, bytes: UInt64) throws {
        guard path.utf8.count <= 1024, !path.contains("\\"), !path.contains("\0"),
              !path.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }),
              seen.insert(path).inserted else { throw Problem.invalid }
        guard let kind = Self.kind(for: path) else { return }
        items.append(Item(path: path, bytes: bytes, kind: kind))
    }
}
private enum StopPeek: Error { case done }
struct Source {
    let url: URL
    static let limit = 4 * 1024 * 1024
    private static let peekBytes = 64
    private func scoped<T>(_ body: () throws -> T) rethrows -> T {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }
    func list() throws -> [Item] { try scan().items }
    func scan() throws -> ScanReport {
        try scoped {
            var catalog = Catalog()
            var entries = 0, directories = 0
            var unknown: [String: Int] = [:]
            func consider(_ path: String, bytes: UInt64) throws {
                guard Catalog.kind(for: path) != nil else {
                    let ext = (path as NSString).pathExtension.lowercased()
                    unknown[ext.isEmpty ? "(无后缀)" : ext, default: 0] += 1
                    return
                }
                try catalog.add(path, bytes: bytes)
            }
            if url.pathExtension.lowercased() == "obj" {
                entries = 1
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                guard let size, size >= 0 else { throw Problem.invalid }
                try consider(url.lastPathComponent, bytes: UInt64(size))
            } else {
                let archive = try Archive(url: url, accessMode: .read)
                for (index, entry) in archive.enumerated() {
                    guard index < 50000 else { throw Problem.limit }
                    if entry.type == .directory { directories += 1; continue }
                    guard entry.type == .file else { throw Problem.invalid }
                    entries += 1
                    try consider(entry.path, bytes: UInt64(entry.uncompressedSize))
                }
            }
            let unknownTypes = unknown.sorted {
                $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key
            }.prefix(6).map { UnknownType(ext: $0.key, count: $0.value) }
            return ScanReport(
                items: catalog.items.sorted { $0.path < $1.path },
                entries: entries, directories: directories, unknown: unknownTypes
            )
        }
    }
    func read(_ item: Item) throws -> Data {
        let lower = item.path.lowercased()
        let isTexture = item.kind == .texture && (lower.hasSuffix(".ktx") || lower.hasSuffix(".ktx2"))
        guard item.bytes <= UInt64(Self.limit), item.kind == .obj || isTexture else { throw Problem.limit }
        return try scoped {
            var data = Data()
            if url.pathExtension.lowercased() == "obj" {
                guard item.kind == .obj, url.lastPathComponent == item.path else { throw Problem.invalid }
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
    /// Reads the first 64 bytes of any indexed file for format fingerprinting.
    func peek(_ item: Item) throws -> Data {
        guard item.bytes > 0, item.bytes <= UInt64(Self.limit) else { throw Problem.limit }
        return try scoped {
            var head = Data()
            if url.pathExtension.lowercased() == "obj" {
                guard item.path == url.lastPathComponent else { throw Problem.invalid }
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                head = try file.read(upToCount: Self.peekBytes) ?? Data()
            } else {
                let archive = try Archive(url: url, accessMode: .read)
                guard let entry = archive[item.path], entry.type == .file else { throw Problem.invalid }
                do {
                    _ = try archive.extract(entry) { chunk in
                        let take = min(chunk.count, Self.peekBytes - head.count)
                        if take > 0 { head.append(chunk.prefix(take)) }
                        guard head.count < Self.peekBytes else { throw StopPeek.done }
                    }
                } catch is StopPeek {}
            }
            guard !head.isEmpty else { throw Problem.truncated }
            return head
        }
    }
}
