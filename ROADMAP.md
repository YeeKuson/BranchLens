# BranchLens Roadmap

## 当前阶段

第一版 MVP 已实现并验证，可通过 `启动 BranchLens.cmd` 双击运行。

## 已完成

- 建立只读 Git/worktree 行为合同；
- 实现普通仓库、子目录和 linked worktree 识别；
- 实现当前分支、detached HEAD 和 unborn branch 识别；
- 实现全部 worktree、本地分支和远程分支读取；
- 实现跟随前台 Explorer 的 WPF 分支徽章；
- 实现点击展开的 worktree/分支面板；
- 实现托盘刷新、退出和单实例运行；
- 实现中文/空格路径支持和 Windows PowerShell UTF-8 BOM 约束；
- 完成双击启动链路的真实 WPF 进程测试；
- 完成真实 Explorer＋linked worktree 端到端测试。
- 项目自身已初始化为 Git 仓库，并使用 `main` 作为默认分支。

## 进行中

- 无。

## 待办

- 收集实际使用中的 Windows 11 多标签 Explorer 兼容性反馈；
- 根据反馈决定是否增加可选的开机启动；
- 根据反馈决定是否制作签名安装器或单文件可执行版本；
- 如有明确需求，再考虑 macOS/Linux 的独立前端。

## 阻塞

- 无。

## 最近验证

- 2026-07-18：9 项 Pester 测试通过；
- 2026-07-18：WPF XAML 加载 smoke test 通过；
- 2026-07-18：真实 BranchLens 进程持续运行并写入启动日志；
- 2026-07-18：真实 Explorer 打开临时 linked worktree 后，日志确认显示
  `feature/visual-smoke`，且路径对应正确 worktree；
- 安全审查禁止全屏截图，因此端到端验收使用不采集桌面内容的状态日志完成。
