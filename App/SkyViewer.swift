import SwiftUI
import SceneKit
import UniformTypeIdentifiers

@main
struct SkyViewerApp: App {
    var body: some Scene { WindowGroup { Library() } }
}

struct Library: View {
    @State private var items = [Item]()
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
                } footer: { Text("仅在本机读取。当前支持三角面 OBJ 预览，其他资源仅列出信息。") }
                if let source {
                    let visible = items.filter { $0.matches(query, kind) }
                    Section("\(visible.count) 项资源") {
                        if visible.isEmpty { Text("未找到匹配的资源") }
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
            .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
                do {
                    let input = Source(url: try result.get())
                    busy = true; error = ""
                    Task { @MainActor in
                        defer { busy = false }
                        do {
                            items = try await Task.detached(priority: .userInitiated) { try input.list() }.value
                            source = input; kind = nil; query = ""
                        } catch { self.error = error.localizedDescription }
                    }
                } catch { self.error = error.localizedDescription }
            }
        }
    }
}

struct Detail: View {
    let source: Source
    let item: Item
    @State private var scene: SCNScene?
    @State private var file: URL?
    @State private var message = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item.path).font(.caption).textSelection(.enabled)
            Text("\(item.kind.rawValue) · \(item.bytes) B")
            if let scene {
                SceneView(scene: scene, options: [.allowsCameraControl, .autoenablesDefaultLighting])
                if let file { ShareLink(item: file) }
            } else if !message.isEmpty { Text(message) }
            else if item.kind == .obj { ProgressView() }
            else { Text("本版仅提供该类型的索引信息。") }
            Spacer()
        }.padding().navigationTitle("资源详情").navigationBarTitleDisplayMode(.inline)
        .task {
            guard item.kind == .obj, scene == nil else { return }
            let input = source, selected = item
            do {
                let (model, data) = try await Task.detached(priority: .userInitiated) {
                    let data = try input.read(selected)
                    return (try Geometry(data), data)
                }.value
                try Task.checkCancellation()
                scene = Preview.make(model)
                let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".obj")
                try data.write(to: out, options: .atomic)
                file = out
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
