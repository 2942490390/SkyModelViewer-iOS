# SkyModelViewer iOS · v0.1.0

SwiftUI 本地资源浏览器，iOS 16+。从「文件」选择 IPA/APK/ZIP 或单个 OBJ，搜索、按类型筛选，点 OBJ 旋转缩放，分享原始 OBJ。其他类型本版只展示路径和大小。只处理有权使用的本地文件，不读取其他应用。

入口：[协作边界](AGENTS.md) → [交接](docs/handoff.md) → [方案与验收](docs/plan.md) → [版本历史](CHANGELOG.md)。按符号搜索 `Catalog` / `Source` / `Geometry` / `Preview` / `whitebox`。

macOS：安装 Xcode 16+ 和 XcodeGen 2.42+，在根目录执行 `swift test && xcodegen generate`，打开 SkyViewer.xcodeproj，选择 SkyViewer 和模拟器。真机自行配置团队和唯一 Bundle ID。CI 提供 unsigned IPA，不是可直接安装的签名包。
