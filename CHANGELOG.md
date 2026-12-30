# Changelog

## [Unreleased] — 0.1.0
- 新增 SwiftUI 本地归档目录、分类搜索、三角 OBJ 预览及分享。
- 新增 SwiftPM 白盒测试、XcodeGen 工程描述、合并交付规则与交接索引。
- 已启用 GitHub Actions：dev 推送和 PR 执行测试及模拟器编译；仅同仓 dev 合并 main 后运行未签名 IPA 构建。测试历史及复验步骤见[交接](docs/handoff.md)。
- 限制：mesh、KTX、动画、地图、BANK 只索引；未完成真机验收。合并和制品验证后再记录发布日期。
- 0.2 切片：新增 KTX 1/2 贴图预览（ASTC/ETC2/EAC/8-bit，Metal 解码）、ZIP 扫描诊断（条目与未识别后缀统计）及未解析格式文件头指纹。
- 修复导入：改用 UIKit 文件选择器（`asCopy`）替代 SwiftUI `.fileImporter`，允许选择任意文件并在选中后复制到应用临时目录，避免真机上文件置灰、点选无响应及安全作用域读取失败；拒绝文件夹，清理上次导入副本。
