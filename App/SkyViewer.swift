import SwiftUI
import SceneKit

@main
struct SkyViewerApp: App {
    var body: some Scene { WindowGroup { Library() } }
}

struct Library: View {
    @State private var items = [Item]()
    @State private var report: ScanReport?
    @State private var source: Source?
    @State private var query = ""
    @State private var kind: Kind?
    @State private var picking = false
    @State private var busy = false
    @State private var error = ""
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { picking = true } label: {
                        Label("导入 IPA、APK、ZIP 或 OBJ", systemImage: "folder.badge.plus")
                    }.disabled(busy)
                    if busy { ProgressView("正在建立索引…") }
                    if !error.isEmpty { Text(error).foregroundColor(.red) }
                    if let source { Text(source.url.lastPathComponent).font(.caption) }
                    Picker("类型", selection: $kind) {
                        Text("全部").tag(nil as Kind?)
                        ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                    }
                } footer: { Text("仅在本机读取。支持三角面 OBJ 与 KTX 贴图预览，其他资源列出索引与文件头。") }
                if let source {
                    let visible = items.filter { $0.matches(query, kind) }
                    Section("\(visible.count) 项资源") {
                        if visible.isEmpty {
                            if let report, report.entries > 0 {
                                Text("已扫描 \(report.entries) 个文件、\(report.directories) 个目录，未匹配当前筛选。")
                                ForEach(report.unknown) { u in
                                    Text("未识别后缀 .\(u.ext) · \(u.count) 个").font(.caption).foregroundColor(.secondary)
                                }
                            } else {
                                Text("未找到匹配的资源")
                            }
                        }
                        ForEach(visible) { item in
                            NavigationLink { Detail(source: source, item: item) } label: {
                                VStack(alignment: .leading) {
                                    Text((item.path as NSString).lastPathComponent).lineLimit(1)
                                    Text("\(item.kind.rawValue) · \(item.bytes) B").font(.caption).foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("资源库").searchable(text: $query, prompt: "搜索文件名或路径")
            .sheet(isPresented: $picking) {
                FilePicker(
                    onPick: { url in picked(url) },
                    onCancel: { picking = false }
                )
            }
        }
    }

    private func picked(_ url: URL) {
        do {
            let staged = try Self.stage(url)
            picking = false
            beginImport(staged)
        } catch {
            picking = false
            self.error = error.localizedDescription
        }
    }

    private func beginImport(_ url: URL) {
        let input = Source(url: url)
        busy = true; error = ""
        Task { @MainActor in
            defer { busy = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) { try input.scan() }.value
                items = result.items; report = result
                let old = source?.url
                source = input; kind = nil; query = ""
                if let old, old != url { Self.removeImported(old) }
            } catch {
                self.error = error.localizedDescription
                Self.removeImported(url)
            }
        }
    }

    private static func stage(_ url: URL) throws -> URL {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else { throw ImportError.folder }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("SkyViewerImports", isDirectory: true)
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let name = url.lastPathComponent.isEmpty ? "import" : url.lastPathComponent
        let dest = folder.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            do { try FileManager.default.moveItem(at: url, to: dest) }
            catch { try FileManager.default.copyItem(at: url, to: dest) }
            return dest
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw ImportError.stage
        }
    }

    private static func removeImported(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}

enum ImportError: LocalizedError, Equatable {
    case folder, stage
    var errorDescription: String? {
        switch self {
        case .folder: return "请选择文件，而不是文件夹。"
        case .stage: return "无法读取所选文件，请重试。"
        }
    }
}

struct Detail: View {
    let source: Source
    let item: Item
    @State private var scene: SCNScene?
    @State private var texture: KTXImage?
    @State private var fingerprint = ""
    @State private var file: URL?
    @State private var message = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item.path).font(.caption).textSelection(.enabled)
            Text("\(item.kind.rawValue) · \(item.bytes) B")
            if let scene {
                SceneView(scene: scene, options: [.allowsCameraControl, .autoenablesDefaultLighting])
                if let file { ShareLink(item: file) }
            } else if let texture {
                KTXPreview(image: texture)
            } else if !message.isEmpty {
                Text(message).font(.caption).foregroundColor(.red)
            } else if item.kind == .obj || item.kind == .texture {
                ProgressView()
            } else if !fingerprint.isEmpty {
                Text("文件头（前 \(fingerprint.split(separator: " ").count) 字节）")
                    .font(.caption).foregroundColor(.secondary)
                Text(fingerprint).font(.footnote).textSelection(.enabled)
                Text("本版仅提供索引信息与文件头；该格式的几何/音频解码待授权样本验证。")
                    .font(.caption).foregroundColor(.secondary)
            } else {
                Text("本版仅提供该类型的索引信息。")
            }
            Spacer()
        }.padding().navigationTitle("资源详情").navigationBarTitleDisplayMode(.inline)
        .task(id: item) {
            scene = nil; texture = nil; fingerprint = ""; message = ""
            let input = source, selected = item
            do {
                switch selected.kind {
                case .obj:
                    let (model, data) = try await Task.detached(priority: .userInitiated) {
                        let data = try input.read(selected)
                        return (try Geometry(data), data)
                    }.value
                    try Task.checkCancellation()
                    scene = Preview.make(model)
                    let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".obj")
                    try data.write(to: out, options: .atomic)
                    file = out
                case .texture:
                    let data = try await Task.detached(priority: .userInitiated) { try input.read(selected) }.value
                    try Task.checkCancellation()
                    texture = try KTXImage.parse(data)
                default:
                    let head = try await Task.detached(priority: .userInitiated) { try input.peek(selected) }.value
                    try Task.checkCancellation()
                    fingerprint = head.map { String(format: "%02X", $0) }.joined(separator: " ")
                }
            } catch { message = error.localizedDescription }
        }
        .onDisappear {
            if let file { try? FileManager.default.removeItem(at: file) }
            file = nil; scene = nil
        }
    }
}

enum Preview {
    static func make(_ model: Geometry) -> SCNScene {
        let scene = SCNScene()
        let vertices = model.points.map { SCNVector3($0.x, $0.y, $0.z) }
        let element = SCNGeometryElement(indices: model.indices, primitiveType: .triangles)
        let mesh = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices)], elements: [element])
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = UIColor.systemTeal
        material.isDoubleSided = true
        mesh.materials = [material]
        let node = SCNNode(geometry: mesh)
        let sphere = node.boundingSphere
        let scale = 1 / max(sphere.radius, 0.00001)
        node.scale = SCNVector3(scale, scale, scale)
        node.position = SCNVector3(-sphere.center.x * scale, -sphere.center.y * scale, -sphere.center.z * scale)
        scene.rootNode.addChildNode(node)
        let camera = SCNNode()
        camera.camera = SCNCamera(); camera.position = SCNVector3(0, 0, 4)
        scene.rootNode.addChildNode(camera)
        return scene
    }
}
