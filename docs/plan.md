# 开发方案 / 需求索引

## 决策与范围
本地优先。输入只通过文件选择器获得；不启动包内程序，不访问已安装应用目录，不处理受保护资源。参考 XianXiaoWei/SkyModelViewer-Android 的功能划分，2942490390 和 Wouldubeinta 的 Fmod-Bank-Tools 仅作需求参考；上游授权与 SDK 分发条款尚未核实，不复制实现。原生 SwiftUI + SceneKit 快速验证几何，后续专用材质改 Metal。SwiftPM 和 XcodeGen 共用核心源码；ZIPFoundation 0.9.19 (MIT) 负责 ZIP 目录与流读取，发布前保留依赖声明和许可证。无联网业务、无遥测。

## v0.1.0 契约
R1 系统文件选择器（UIDocumentPickerViewController，asCopy）→ Source：选中后立即复制到应用临时目录，不依赖安全作用域；拒绝目录，替换或失败时清理副本；按 ZIP 条目名查找，不写入用户目录；IPA/APK 不假定固定前缀。最多 50000 条，拒绝歧义、路径穿越和链接；目录削减并非完整恶意压缩包防护。R2 Catalog → Item(path,bytes,kind) + ScanReport：忽略未知扩展并统计后缀与条目数，路径唯一，大小 UInt64；按路径和类型过滤；peek 仅读前 64 字节用于格式指纹。R3 Source → Geometry/Preview：按需读取 ≤4 MiB UTF-8 OBJ（正向三角面索引，顶点和面各 ≤100000，拒绝非有限坐标、负索引、多边形、越界、缺面；不加载外部材质）与 ≤4 MiB KTX 1/2（ASTC/ETC2/EAC/8-bit，Metal 解码，拒绝超压缩及未知格式）。分享只提供已验证 OBJ。退出后重新导入。R4 CI：每次 dev 推送测试；指向 main 的 PR 对候选合并树复测并编译；仅同仓 dev 合入 main 的 closed+merged 事件允许生成 Payload/SkyViewer.app，复测合并 SHA 后上传未签名包，保留 7 天。

## 验收与交付
合成样本 XCTest：分类、过滤、重复路径、路径异常、容量、几何及临时 ZIP。手测：把 docs/triangle.obj 分别放进 Payload/Demo.app/Data 和 assets/Data 后压缩成 zip，副本改后缀 ipa/apk；三次分别导入，搜索 triangle，旋转、缩放、分享并比较内容。用损坏包、空包、取消和超限文件确认报错或空状态可恢复。iPhone/iPad 分别验证。CI 不代替真机。

维护者在 Settings → Rules → main 要求 PR、严格最新 whitebox、禁止强推/删除和绕过。私库套餐若不支持，人工核对 PR head 与 checks 后才允许合并，不能声称已强制保护。失败保留 dev，回滚通过 dev 上的反向提交和新 PR。合并后核对 artifact 和版本；不自动发布 Release。

## 路线与退出条件
- 0.2 模型：对照授权 fixture 验证 mesh 顶点、索引、法线，LZ4/meshopt；KTX 先检查实际像素格式，再验证 ETC2/ASTC；无样本不承诺兼容。
- 0.3 音频：BANK 元数据和 PCM/WAV 试听优先；FADPCM/Vorbis 按授权与样本决定，未知编码显式报错；不带桌面 FMOD 库。
- 0.4 导出：OBJ/GLB 回读比对几何和坐标；增加本地索引缓存与失效测试。
- 0.5 骨骼、动作与衣柜：关键帧比对、骨骼绑定、缺失资源降级。
- 0.6 地图：分块与内存回收，低内存设备压测。1.0：真机矩阵、依赖许可、隐私、签名与回归通过后决定分发。跨应用扫描、悬浮自动化不在路线内。
