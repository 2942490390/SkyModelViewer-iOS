import Foundation

struct Geometry {
    var points = [SIMD3<Float>]()
    var indices = [Int32]()
    init(_ data: Data) throws {
        guard data.count <= Source.limit, let text = String(data: data, encoding: .utf8) else { throw Problem.geometry }
        for line in text.split(whereSeparator: { $0.isNewline }) {
            let fields = line.prefix(while: { $0 != "#" }).split(whereSeparator: { $0.isWhitespace })
            guard let tag = fields.first else { continue }
            if tag == "v" {
                guard points.count < 100000, fields.count >= 4 else { throw Problem.geometry }
                let xyz = fields[1...3].compactMap { Float($0) }
                guard xyz.count == 3, xyz.allSatisfy({ $0.isFinite && abs($0) <= 1e8 }) else { throw Problem.geometry }
                points.append(SIMD3(xyz[0], xyz[1], xyz[2]))
            } else if tag == "f" {
                guard indices.count < 300000, fields.count == 4 else { throw Problem.geometry }
                for field in fields.dropFirst() {
                    guard let value = Int32(field.prefix(while: { $0 != "/" })), value > 0, Int(value) <= points.count else { throw Problem.geometry }
                    indices.append(value - 1)
                }
            }
        }
        guard !indices.isEmpty else { throw Problem.geometry }
    }
}
