# Agent 工作契约
先读 docs/handoff.md、docs/plan.md、CHANGELOG.md，再查看所在分支、git status、git diff 和 main...dev。先回报已完成/当前状态/下一步。不要将聊天当作事实来源。

- 每次仅做一个验收切片。需求变动先写交接中的范围、影响、非目标与验收，再改源码。结束记录测试命令、结果链接、阻塞、下一步；历史只保留结论。禁存对话原文、密钥、用户文件、游戏内容和签名材料。
- Core Agent 仅 Sources/ViewerCore 与 Tests；UI Agent 仅 App；交付负责人维护 project.yml、Package.swift、CI、文档并审核完整差异。并行时先约定接口、禁止交叉覆盖。未经授权不改权限、分支保护、签名、发布渠道或历史。开发只写 dev；禁止直接写 main、强推、跳过检查或用失败重跑掩盖故障。
- Swift 5.9+，4 空格；耗时 I/O 不占主线程，解析器拒绝越界和超预算输入。依赖精确锁版本，新增依赖需记录许可证及升级理由。不要照搬未审计上游源码、桌面库或资源。
- 每次增量补正反例并跑 swift test、iOS 编译；PR 对最新合并候选执行 whitebox，结果缺失或非 success 一律不合并。仅同仓 dev→main 的合并可制 IPA。禁止手动触发、push 触发打包或上传到外部服务。
