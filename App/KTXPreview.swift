import SwiftUI
import Metal
import CoreGraphics
import UIKit

struct KTXPreview: View {
    let image: KTXImage
    @State private var decoded: UIImage?
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(image.width) × \(image.height) · \(image.layout.name)")
                .font(.caption).foregroundColor(.secondary)
            if let decoded {
                Image(uiImage: decoded)
                    .resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 360)
                    .background(Color.black.opacity(0.2))
            } else if !message.isEmpty {
                Text(message).font(.caption).foregroundColor(.red)
            } else {
                ProgressView()
            }
        }
        .task(id: image) {
            decoded = nil; message = ""
            do {
                let out = try await Task.detached(priority: .userInitiated) {
                    try TextureDecoder.render(image)
                }.value
                decoded = out
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

private enum TextureDecoder {
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct VOut { float4 position [[position]]; float2 uv; };
    vertex VOut vertexMain(uint vid [[vertex_id]]) {
        float2 p[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
        VOut o;
        o.position = float4(p[vid], 0.0, 1.0);
        o.uv = float2((p[vid].x + 1.0) * 0.5, (1.0 - p[vid].y) * 0.5);
        return o;
    }
    fragment half4 fragmentMain(VOut in [[stage_in]],
                                texture2d<half> tex [[texture(0)]],
                                sampler samp [[sampler(0)]]) {
        return tex.sample(samp, in.uv);
    }
    """

    static func render(_ image: KTXImage) throws -> UIImage {
        guard let device = MTLCreateSystemDefaultDevice() else { throw Problem.unsupported }
        guard image.levelData.count >= image.rowBytes * image.dataRows else { throw Problem.truncated }

        let pixelFormat: MTLPixelFormat
        let sourceData: Data
        let bytesPerRow: Int
        if image.layout.isCompressed {
            guard let fmt = compressedFormat(image.layout) else { throw Problem.unsupported }
            pixelFormat = fmt
            sourceData = image.levelData
            bytesPerRow = image.rowBytes
        } else {
            pixelFormat = .rgba8Unorm
            sourceData = expandToRGBA(image)
            bytesPerRow = image.width * 4
        }

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat, width: image.width, height: image.height, mipmapped: false)
        desc.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: desc) else { throw Problem.unsupported }
        let regionW = image.layout.isCompressed
            ? ((image.width + image.layout.blockWidth - 1) / image.layout.blockWidth) * image.layout.blockWidth
            : image.width
        let regionH = image.layout.isCompressed
            ? ((image.height + image.layout.blockHeight - 1) / image.layout.blockHeight) * image.layout.blockHeight
            : image.height
        texture.replace(
            region: MTLRegionMake2D(0, 0, regionW, regionH),
            mipmapLevel: 0,
            withBytes: (sourceData as NSData).bytes,
            bytesPerRow: bytesPerRow
        )

        let outDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: image.width, height: image.height, mipmapped: false)
        outDesc.usage = [.renderTarget, .shaderRead]
        let library: MTLLibrary
        do { library = try device.makeLibrary(source: shader, options: nil) }
        catch { throw Problem.unsupported }
        guard let outTexture = device.makeTexture(descriptor: outDesc),
              let queue = device.makeCommandQueue(),
              let vertex = library.makeFunction(name: "vertexMain"),
              let fragment = library.makeFunction(name: "fragmentMain") else { throw Problem.unsupported }

        let pipelineDesc = MTLRenderPipelineDescriptor()
        pipelineDesc.vertexFunction = vertex
        pipelineDesc.fragmentFunction = fragment
        pipelineDesc.colorAttachments[0].pixelFormat = .bgra8Unorm
        let pipeline = try device.makeRenderPipelineState(descriptor: pipelineDesc)

        let samplerDesc = MTLSamplerDescriptor()
        samplerDesc.minFilter = .nearest
        samplerDesc.magFilter = .nearest
        samplerDesc.sAddressMode = .clampToEdge
        samplerDesc.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDesc) else { throw Problem.unsupported }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = outTexture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { throw Problem.unsupported }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        guard buffer.status == .completed else { throw Problem.unsupported }

        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        outTexture.getBytes(
            &bytes, bytesPerRow: image.width * 4,
            from: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0)
        let data = Data(bytes)
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: data as CFData),
              let cg = CGImage(
                width: image.width, height: image.height,
                bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: image.width * 4,
                space: space, bitmapInfo: info,
                provider: provider, decode: nil, shouldInterpolate: false,
                intent: .defaultIntent
              ) else { throw Problem.unsupported }
        return UIImage(cgImage: cg)
    }

    private static func expandToRGBA(_ image: KTXImage) -> Data {
        let bpp = image.layout.bytesPerBlock
        let src = image.levelData
        let base = src.startIndex
        var out = Data(capacity: image.width * image.height * 4)
        for y in 0..<image.height {
            let row = y * image.rowBytes
            for x in 0..<image.width {
                let i = base + row + x * bpp
                let r = src[i]
                let g = bpp >= 2 ? src[i + 1] : r
                let b = bpp >= 3 ? src[i + 2] : r
                let a = bpp >= 4 ? src[i + 3] : 255
                out.append(contentsOf: [r, g, b, a])
            }
        }
        return out
    }

    /// MTLPixelFormat raw values from Metal.h, avoiding platform naming differences.
    private static func compressedFormat(_ layout: TextureLayout) -> MTLPixelFormat? {
        switch layout {
        case .astc(let w, let h, let srgb):
            let ldr: [[Int]: UInt] = [
                [4, 4]: 204, [5, 4]: 205, [5, 5]: 206, [6, 5]: 207, [6, 6]: 208,
                [8, 5]: 210, [8, 6]: 211, [8, 8]: 212, [10, 5]: 213, [10, 6]: 214,
                [10, 8]: 215, [10, 10]: 216, [12, 10]: 217, [12, 12]: 218
            ]
            let srgbValues: [[Int]: UInt] = [
                [4, 4]: 186, [5, 4]: 187, [5, 5]: 188, [6, 5]: 189, [6, 6]: 190,
                [8, 5]: 192, [8, 6]: 193, [8, 8]: 194, [10, 5]: 195, [10, 6]: 196,
                [10, 8]: 197, [10, 10]: 198, [12, 10]: 199, [12, 12]: 200
            ]
            return MTLPixelFormat(rawValue: srgb ? (srgbValues[[w, h]] ?? 0) : (ldr[[w, h]] ?? 0))
        case .etc2RGB(let srgb): return MTLPixelFormat(rawValue: srgb ? 181 : 180)
        case .etc2RGBA(let srgb): return MTLPixelFormat(rawValue: srgb ? 179 : 178)
        case .eacR11(let signed): return MTLPixelFormat(rawValue: signed ? 172 : 170)
        case .eacRG11(let signed): return MTLPixelFormat(rawValue: signed ? 176 : 174)
        default: return nil
        }
    }
}
