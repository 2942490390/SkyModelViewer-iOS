# 交接 · 0.1.0 未验证，禁止合并
目标：导入→分类→检索→三角 OBJ 预览。先读 AGENTS.md、docs/plan.md，再对比 main...dev 和最新 PR。仓库 2942490390/SkyModelViewer-iOS，main 基线 aee14e4。a52d9f5 新增 Package.swift、project.yml、Sources（路径校验/索引/读取/几何）、App（选择/过滤/查看/临时分享）、Tests、docs、CHANGELOG。首版不解码游戏专用格式，不改签名或发布渠道。

阻塞：手机没有 Swift/Xcode；GitHub 连接器写 .github/workflows 被拒绝 insufficient scopes。ci/checks.yml、ci/ipa.yml 只是模板，不会运行。swift test、iOS 构建、真机测试和打包均未执行。未配置分支保护，README 和方案中的 CI 是目标，不是已上线状态。

下一步：仓库所有者授权 Workflows 写入，或在 dev 上通过 GitHub 网页把 ci 下两份 YAML 分别复制到 .github/workflows/checks.yml 和 .github/workflows/ipa.yml。不要把任何密钥写入对话或仓库。启用后以 .github/workflows 为唯一权威，删除重复模板。检查 Actions 配额和 PR 最新候选 whitebox；按 docs/plan.md 设置 main 要求严格最新检查和 PR，禁止绕过。检查不存在/失败绝不合并。通过后更新记录、对最终 SHA 复测、合并并核验 IPA。下一切片需授权 mesh/ktx/bank 样本。禁止放宽输入、测试和发布边界。
