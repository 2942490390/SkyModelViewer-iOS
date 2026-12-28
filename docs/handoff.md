# 交接 · v0.1.0 开发候选
目标：导入→分类→检索→OBJ 预览。范围：新项目，无历史迁移。未授权：自动发版、改系统权限、存储资源副本、跨应用操作。

环境：手机端无 Swift/Xcode；GitHub 私库 2942490390/SkyModelViewer-iOS，main 与 dev 从 aee14e4 初始化。已编写 Package.swift、project.yml、Sources（索引/读取/几何）、App（文件选择、过滤、详情、预览）、Tests、工作流和文档。尚未实际验证 CI，不能据此认定测试通过。查 PR Checks 的 whitebox 与 Actions 的 IPA；以最新 SHA 为准，未合并不要找 IPA。

恢复：先看 AGENTS.md、当前 PR 和差异。检查 macOS runner 配额、Actions 写权限、分支规则；修复失败后再走 PR。通过后核对产物目录和真机签名安装。下一切片：取得授权的小型 mesh/ktx/bank 样本及预期数据，再做格式验证。没有样本时勿推断 iOS 目录与 Android 相同。禁止放宽合并门禁、路径与容量限制。
