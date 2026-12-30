import Foundation

/// Pixel layout resolved from a KTX 1 (OpenGL) or KTX 2 (Vulkan) container.
enum TextureLayout: Equatable {
    case rgba8, rgb8, rg8, r8
    case astc(width: Int, height: Int, srgb: Bool)
    case etc2RGB(srgb: Bool)
    case etc2RGBA(srgb: Bool)
    case eacR11(signed: Bool)
    case eacRG11(signed: Bool)

    var isCompressed: Bool {
        switch self {
        case .rgba8, .rgb8, .rg8, .r8: return false
        default: return true
        }
    }
    var blockWidth: Int {
        switch self {
        case .rgba8, .rgb8, .rg8, .r8: return 1
        case .astc(let w, _, _): return w
        case .etc2RGB, .etc2RGBA, .eacR11, .eacRG11: return 4
        }
    }
    var blockHeight: Int {
        switch self {
        case .rgba8, .rgb8, .rg8, .r8: return 1
        case .astc(_, let h, _): return h
        case .etc2RGB, .etc2RGBA, .eacR11, .eacRG11: return 4
        }
    }
    var bytesPerBlock: Int {
        switch self {
        case .rgba8: return 4
        case .rgb8: return 3
        case .rg8: return 2
        case .r8: return 1
        case .astc: return 16
        case .etc2RGB, .etc2RGBA, .eacR11: return 8
        case .eacRG11: return 16
        }
    }
    var name: String {
        switch self {
        case .rgba8: return "RGBA8"
        case .rgb8: return "RGB8"
        case .rg8: return "RG8"
        case .r8: return "R8"
        case .astc(let w, let h, let srgb): return "ASTC \(w)x\(h)\(srgb ? " sRGB" : "")"
        case .etc2RGB(let srgb): return "ETC2 RGB\(srgb ? " sRGB" : "")"
        case .etc2RGBA(let srgb): return "ETC2 RGBA\(srgb ? " sRGB" : "")"
        case .eacR11(let signed): return "EAC R11\(signed ? " signed" : "")"
        case .eacRG11(let signed): return "EAC RG11\(signed ? " signed" : "")"
        }
    }
    func expectedBytes(width: Int, height: Int) -> Int {
        let bw = (width + blockWidth - 1) / blockWidth
        let bh = (height + blockHeight - 1) / blockHeight
        return bw * bh * bytesPerBlock
    }
}

struct KTXImage: Equatable {
    let width: Int
    let height: Int
    let layout: TextureLayout
    let levelData: Data
    /// Bytes per row (or per row of blocks) of level 0, including KTX 1's 4-byte row alignment.
    let rowBytes: Int

    var dataRows: Int {
        layout.isCompressed ? (height + layout.blockHeight - 1) / layout.blockHeight : height
    }

    private static func bytesPerRow(_ layout: TextureLayout, width: Int, aligned: Bool) -> Int {
        if layout.isCompressed {
            return ((width + layout.blockWidth - 1) / layout.blockWidth) * layout.bytesPerBlock
        }
        let raw = width * layout.bytesPerBlock
        return aligned ? ((raw + 3) / 4) * 4 : raw
    }

    private static let ktx1ID: [UInt8] = [0xAB, 0x4B, 0x54, 0x58, 0x20, 0x31, 0x31, 0xBB, 0x0D, 0x0A, 0x1A, 0x0A]
    private static let ktx2ID: [UInt8] = [0xAB, 0x4B, 0x54, 0x58, 0x20, 0x32, 0x30, 0xBB, 0x0D, 0x0A, 0x1A, 0x0A]

    static func parse(_ data: Data) throws -> KTXImage {
        guard data.count >= 80 else { throw Problem.truncated }
        let id = Array(data[data.startIndex ..< data.startIndex + 12])
        if id == ktx1ID {
            return try parse1(data)
        } else if id == ktx2ID {
            return try parse2(data)
        }
        throw Problem.invalid
    }

    private static func u32(_ data: Data, _ offset: Int, little: Bool) throws -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { throw Problem.truncated }
        let b = Array(data[data.startIndex + offset ..< data.startIndex + offset + 4])
        return little
            ? UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24
            : UInt32(b[3]) | UInt32(b[2]) << 8 | UInt32(b[1]) << 16 | UInt32(b[0]) << 24
    }

    private static func u64(_ data: Data, _ offset: Int) throws -> UInt64 {
        let lo = try u32(data, offset, little: true)
        let hi = try u32(data, offset + 4, little: true)
        return UInt64(lo) | UInt64(hi) << 32
    }

    private static func slice(_ data: Data, _ offset: UInt64, _ length: UInt64) throws -> Data {
        guard offset <= UInt64(data.count), length <= UInt64(data.count) - offset,
              length <= UInt64(Source.limit) else { throw Problem.truncated }
        let start = data.startIndex + Int(offset)
        return Data(data[start ..< start + Int(length)])
    }

    private static func parse1(_ data: Data) throws -> KTXImage {
        let marker = try u32(data, 12, little: true)
        guard marker == 0x04030201 else { throw Problem.unsupported }
        let internalFormat = try u32(data, 28, little: true)
        let width = try u32(data, 36, little: true)
        let height = try u32(data, 40, little: true)
        let depth = try u32(data, 44, little: true)
        let layers = try u32(data, 48, little: true)
        let faces = try u32(data, 52, little: true)
        let kv = try u32(data, 60, little: true)
        guard width > 0, height > 0, height <= 16384, width <= 16384,
              depth <= 1, layers <= 1, faces <= 1, kv <= UInt32(data.count - 64) else { throw Problem.invalid }
        guard let layout = glLayout(internalFormat) else { throw Problem.unsupported }
        let kvEnd = 64 + Int(kv)
        let imageSize = try u32(data, kvEnd, little: true)
        let rowBytes = Self.bytesPerRow(layout, width: Int(width), aligned: true)
        let rows = layout.isCompressed ? (Int(height) + layout.blockHeight - 1) / layout.blockHeight : Int(height)
        let need = UInt32(rowBytes * rows)
        guard imageSize >= need else { throw Problem.truncated }
        let level = try slice(data, UInt64(kvEnd + 4), UInt64(imageSize))
        return KTXImage(width: Int(width), height: Int(height), layout: layout, levelData: level, rowBytes: rowBytes)
    }

    private static func parse2(_ data: Data) throws -> KTXImage {
        let vkFormat = try u32(data, 12, little: true)
        let width = try u32(data, 20, little: true)
        let height = try u32(data, 24, little: true)
        let depth = try u32(data, 28, little: true)
        let layers = try u32(data, 32, little: true)
        let faces = try u32(data, 36, little: true)
        let supercompression = try u32(data, 44, little: true)
        guard supercompression == 0 else { throw Problem.unsupported }
        guard width > 0, height > 0, height <= 16384, width <= 16384,
              depth <= 1, layers <= 1, faces == 1 else { throw Problem.invalid }
        guard let layout = vkLayout(vkFormat) else { throw Problem.unsupported }
        let offset = try u64(data, 80)
        let length = try u64(data, 88)
        let rowBytes = Self.bytesPerRow(layout, width: Int(width), aligned: false)
        let rows = layout.isCompressed ? (Int(height) + layout.blockHeight - 1) / layout.blockHeight : Int(height)
        guard offset >= 104, length >= UInt64(rowBytes * rows) else { throw Problem.truncated }
        let level = try slice(data, offset, length)
        return KTXImage(width: Int(width), height: Int(height), layout: layout, levelData: level, rowBytes: rowBytes)
    }

    /// OpenGL `glInternalFormat` values used by KTX 1.0.
    private static func glLayout(_ format: UInt32) -> TextureLayout? {
        switch format {
        case 0x8058: return .rgba8
        case 0x8051: return .rgb8
        case 0x822B: return .rg8
        case 0x8229: return .r8
        case 0x9274: return .etc2RGB(srgb: false)
        case 0x9275: return .etc2RGB(srgb: true)
        case 0x9276: return .etc2RGBA(srgb: false)
        case 0x9277: return .etc2RGBA(srgb: true)
        case 0x9278: return .eacR11(signed: false)
        case 0x9279: return .eacR11(signed: true)
        case 0x927A: return .eacRG11(signed: false)
        case 0x927B: return .eacRG11(signed: true)
        case 0x93B0: return .astc(width: 4, height: 4, srgb: false)
        case 0x93B1: return .astc(width: 5, height: 4, srgb: false)
        case 0x93B2: return .astc(width: 5, height: 5, srgb: false)
        case 0x93B3: return .astc(width: 6, height: 5, srgb: false)
        case 0x93B4: return .astc(width: 6, height: 6, srgb: false)
        case 0x93B5: return .astc(width: 8, height: 5, srgb: false)
        case 0x93B6: return .astc(width: 8, height: 6, srgb: false)
        case 0x93B7: return .astc(width: 8, height: 8, srgb: false)
        case 0x93B8: return .astc(width: 10, height: 5, srgb: false)
        case 0x93B9: return .astc(width: 10, height: 6, srgb: false)
        case 0x93BA: return .astc(width: 10, height: 8, srgb: false)
        case 0x93BB: return .astc(width: 10, height: 10, srgb: false)
        case 0x93BC: return .astc(width: 12, height: 10, srgb: false)
        case 0x93BD: return .astc(width: 12, height: 12, srgb: false)
        case 0x93D0: return .astc(width: 4, height: 4, srgb: true)
        case 0x93D1: return .astc(width: 5, height: 4, srgb: true)
        case 0x93D2: return .astc(width: 5, height: 5, srgb: true)
        case 0x93D3: return .astc(width: 6, height: 5, srgb: true)
        case 0x93D4: return .astc(width: 6, height: 6, srgb: true)
        case 0x93D5: return .astc(width: 8, height: 5, srgb: true)
        case 0x93D6: return .astc(width: 8, height: 6, srgb: true)
        case 0x93D7: return .astc(width: 8, height: 8, srgb: true)
        case 0x93D8: return .astc(width: 10, height: 5, srgb: true)
        case 0x93D9: return .astc(width: 10, height: 6, srgb: true)
        case 0x93DA: return .astc(width: 10, height: 8, srgb: true)
        case 0x93DB: return .astc(width: 10, height: 10, srgb: true)
        case 0x93DC: return .astc(width: 12, height: 10, srgb: true)
        case 0x93DD: return .astc(width: 12, height: 12, srgb: true)
        default: return nil
        }
    }

    /// Vulkan `vkFormat` values used by KTX 2.0.
    private static func vkLayout(_ format: UInt32) -> TextureLayout? {
        switch format {
        case 9: return .r8
        case 16: return .rg8
        case 23: return .rgb8
        case 37: return .rgba8
        case 131: return .etc2RGB(srgb: false)
        case 132: return .etc2RGB(srgb: true)
        case 133: return .etc2RGBA(srgb: false)
        case 134: return .etc2RGBA(srgb: true)
        case 135: return .etc2RGBA(srgb: false)
        case 136: return .etc2RGBA(srgb: true)
        case 137: return .eacR11(signed: false)
        case 138: return .eacR11(signed: true)
        case 139: return .eacRG11(signed: false)
        case 140: return .eacRG11(signed: true)
        case 157: return .astc(width: 4, height: 4, srgb: false)
        case 158: return .astc(width: 5, height: 4, srgb: false)
        case 159: return .astc(width: 5, height: 5, srgb: false)
        case 160: return .astc(width: 6, height: 5, srgb: false)
        case 161: return .astc(width: 6, height: 6, srgb: false)
        case 162: return .astc(width: 8, height: 5, srgb: false)
        case 163: return .astc(width: 8, height: 6, srgb: false)
        case 164: return .astc(width: 8, height: 8, srgb: false)
        case 165: return .astc(width: 10, height: 5, srgb: false)
        case 166: return .astc(width: 10, height: 6, srgb: false)
        case 167: return .astc(width: 10, height: 8, srgb: false)
        case 168: return .astc(width: 10, height: 10, srgb: false)
        case 169: return .astc(width: 12, height: 10, srgb: false)
        case 170: return .astc(width: 12, height: 12, srgb: false)
        case 171: return .astc(width: 4, height: 4, srgb: true)
        case 172: return .astc(width: 5, height: 4, srgb: true)
        case 173: return .astc(width: 5, height: 5, srgb: true)
        case 174: return .astc(width: 6, height: 5, srgb: true)
        case 175: return .astc(width: 6, height: 6, srgb: true)
        case 176: return .astc(width: 8, height: 5, srgb: true)
        case 177: return .astc(width: 8, height: 6, srgb: true)
        case 178: return .astc(width: 8, height: 8, srgb: true)
        case 179: return .astc(width: 10, height: 5, srgb: true)
        case 180: return .astc(width: 10, height: 6, srgb: true)
        case 181: return .astc(width: 10, height: 8, srgb: true)
        case 182: return .astc(width: 10, height: 10, srgb: true)
        case 183: return .astc(width: 12, height: 10, srgb: true)
        case 184: return .astc(width: 12, height: 12, srgb: true)
        default: return nil
        }
    }
}
