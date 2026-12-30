# SkyModelViewer iOS · 0.1.0 交接（2026-12-29）

## 当前目标
为内部设备验收生成未签名 IPA，不是公开发布。入口：[PR #1](https://github.com/2942490390/SkyModelViewer-iOS/pull/1)、[最新检查](https://github.com/2942490390/SkyModelViewer-iOS/pull/1/checks)、[Actions](https://github.com/2942490390/SkyModelViewer-iOS/actions)。先读 [Agent 约束](../AGENTS.md)、[验收要求](plan.md)、[变更记录](../CHANGELOG.md) 和 main...dev 差异。以最新提交的检查为准。

## 已完成
- SwiftUI + SceneKit 本地 IPA/APK/ZIP 目录、搜索过滤、三角 OBJ 解析预览与临时分享。App/SkyViewer.swift 负责 UI，Sources/ViewerCore 负责索引与几何，Tests/ViewerCoreTests 负责白盒验证。其他专用格式只索引。
- 工作流已启用：[检查](../.github/workflows/checks.yml)、[合并打包](../.github/workflows/ipa.yml)。不再需要迁移模板。dev 推送与同仓 dev → main PR 执行 `swift test --enable-code-coverage`、XcodeGen 生成及模拟器 Debug 编译；仅合并后复测并打包。手机环境没有本地 Xcode。
- `eaf3c5d` 的 [dev](https://github.com/2942490390/SkyModelViewer-iOS/actions/runs/52357415196) 和 [PR](https://github.com/2942490390/SkyModelViewer-iOS/actions/runs/52357427541) 均成功。已审阅该版完整差异。PR 已转正式，随后 [ready_for_review 运行](https://github.com/2942490390/SkyModelViewer-iOS/actions/runs/52365827879) 于北京时间 03:26:38 取消，检查接口没有给出原因；并非通过。与 [前次取消](ci-52354027003.md) 相隔两次成功运行，不能据此推断配额或代码故障。

## 下一步与边界
本次仅修订交接和版本记录，借正常 dev push 与 PR synchronize 复验，不修改业务逻辑和门禁。查 PR 最新 head、base、差异和两项最新 whitebox；取消、缺失、排队、失败均不得合并。若再次取消，先检查 Actions 注释、运行器及账户限制，不反复提交文档。核查分支保护；未确认强制保护。真机导入、手势、分享、异常恢复未验收，模拟器编译不能替代。检查通过并符合合并条件后，锁定确认过的 head 合并，不直推 main。核验 Release、Payload/SkyViewer.app、压缩包校验、Artifact 链接和保留期；记录结果再标记版本。禁止自动发布、存储密钥、签名材料或用户资源。

## CI 去重复验 · 2026-12-29 23:43（北京时间）
- `9b42198` 将 `checks.yml` 改为先由轻量 `route` 作业分流：同仓 `dev -> main` 开放 PR 已覆盖当前 SHA 时跳过 push 侧 whitebox，避免同一提交并发两次 macOS 检查；新增 `concurrency` 防止同组作业叠加。
- 本地 YAML 解析与 13/13 分流用例通过；云端 [push 运行](https://github.com/2942490390/SkyModelViewer-iOS/actions/runs/52552534169) 的 whitebox 已按预期 skipped，仅 [PR 运行](https://github.com/2942490390/SkyModelViewer-iOS/actions/runs/52552543885) 申请 macOS 运行器。
- 该 PR whitebox 排队 15 分 03 秒后被取消（0 计费毫秒、无步骤执行），与 `52451319769`、`52365827879` 的 903/904 秒取消一致，属于运行器排队超时而非编译失败。main 分支保护在当前私库套餐下不可用（API 403），继续人工核对 PR head 与最新 whitebox；本次文档提交用于触发新的去重后验证，不合并、不打包。

## 导入选择器修复 · 2026-12-30（北京时间）
- 现象：真机点击「导入」后进入系统文件选择器，文件无法选中。
- 原因：旧实现用 SwiftUI `.fileImporter` 且只允许 `[.data]`；未声明的自定义后缀（.mesh/.meshes/.ipa/.apk）容易被置灰，且该入口在部分真机/新系统上只弹出面板但不回调；未使用 `asCopy`，后续在后台任务里重新获取安全作用域读取易失败。
- 范围：`App/FilePicker.swift` 改用 `UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)`；`App/SkyViewer.swift` 在选中回调立即把副本移入 `tmp/SkyViewerImports/<uuid>/` 再建索引，拒绝文件夹，成功替换或失败时清理副本。非目标：不解析 `.mesh` 几何、不改 `ViewerCore` 解析与 0.2 里程碑。
- 验收：`swift test`、XcodeGen 生成与 iOS 模拟器编译由 whitebox 执行；真机导入、取消重开、选择文件夹提示需人工确认。

## 0.2 切片：KTX 预览与 ZIP 诊断 · 2026-12-30 20:20（北京时间）
- 现状回顾：v0.1.0 仅完成 6 类后缀索引 + 三角 OBJ 预览；路线 0.2–1.0 尚未实现。`.mesh/.meshes/.bank/.animpack/.level.bin` 属专有二进制格式，缺少授权 fixture 与格式文档，按 plan.md「无样本不承诺兼容」。
- 本次新增：`ViewerCore/KTX.swift` 解析 KTX 1.0/2.0 容器（ASTC/ETC2/EAC/8-bit 通道格式，显式拒绝超压缩及未知格式）；`Source.scan()` 输出条目数、目录数与未识别后缀统计；`Source.peek()` 读取前 64 字节文件头。`App/KTXPreview.swift` 用 Metal 解码显示贴图；详情页展示其他类型文件头。新增 4 项白盒测试。
- 非目标：不解析 mesh 几何、BANK 音频、动作与地图，不跨应用扫描，不做 1.0 分发。
- 验收：whitebox 跑 `swift test`、XcodeGen 与模拟器编译；真机 KTX 像素正确性及 mesh 格式需授权样本确认。
