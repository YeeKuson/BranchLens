# BranchLens

BranchLens 是一个 Windows 文件资源管理器旁的 Git 分支提示工具。打开普通 Git
项目或 linked worktree 时，它会在资源管理器右上方显示该文件夹真实对应的分支。

## 启动

1. 确保电脑已经安装 Git for Windows；使用 Claude Code 或 Codex 管理 Git 项目时，
   通常已经满足这个条件。
2. 双击 [`启动 BranchLens.cmd`](启动%20BranchLens.cmd) 。
3. 打开任意 Git 项目文件夹，并让该资源管理器窗口处于前台。
4. 右上方将在两秒内出现当前分支徽章。

程序启动后没有命令行窗口，会常驻系统托盘。需要退出时，右键托盘中的 BranchLens
图标，选择“退出 BranchLens”。重复双击启动文件不会打开多个实例。

## 能看到什么

- 当前文件夹所属 worktree 的真实分支；
- 普通仓库、linked worktree 和仓库内任意深层子目录；
- 同一仓库的全部 worktree 及各自分支；
- 全部本地分支；
- 全部远程跟踪分支；
- detached HEAD、unborn branch、locked/prunable worktree 状态；
- 中文、空格和斜杠分支名。

点击分支徽章可以展开完整列表。当前 worktree 使用 `✓` 标记，其他 worktree
正在使用的分支使用 `●` 标记。

## 安全边界

BranchLens 是只读工具。它只运行查询类 Git 命令，不会执行：

- `git checkout` 或 `git switch`；
- `git add`、`git commit` 或 `git push`；
- worktree 的创建、删除或清理；
- 仓库文件修改；
- 开机启动配置修改。

它也不会向 Explorer 注入 DLL。徽章是独立 WPF 窗口，因此程序出错不会导致
Explorer 一起崩溃。

## 常见问题

### 双击后没有显示徽章

依次检查：

1. 当前资源管理器窗口是否处于前台；
2. 当前目录是否已经执行过 `git init`，或是否位于 Git 项目内部；
3. 在 PowerShell 中运行 `git --version` 是否能看到版本号；
4. 系统托盘中是否存在 BranchLens 图标。

运行日志位于：

```text
%TEMP%\BranchLens\BranchLens.log
```

### 为什么切到其他软件后徽章会消失

这是预期行为。徽章只在对应的 Explorer 窗口处于前台时显示，避免遮挡 Codex、
Claude Code 或其他应用。

### 是否能直接切换分支

第一版不支持。工具的职责是准确回答“这个文件夹现在属于哪个分支”，不承担会修改
工作区的操作。

## 代码说明书

### 一句话概述

程序读取前台 Explorer 的目录，把该目录交给 Git 查询，再把当前分支贴在 Explorer
右上方。

### 数据怎么走

1. `BranchLens.ps1` 每 700 毫秒查看一次前台窗口。
2. 只有前台进程是 `explorer.exe` 时，才读取当前文件夹路径。
3. 路径变化或距离上次查询超过两秒时，调用 `Get-GitWorkspaceSnapshot`。
4. 核心模块调用只读 Git 命令，解析当前 HEAD、worktree 和分支。
5. Git 文件夹显示徽章；非 Git 文件夹隐藏徽章。
6. 点击徽章后，将同一份快照展开为 worktree、本地分支和远程分支列表。

### 关键文件

- `启动 BranchLens.cmd`：用户双击的启动入口。
- `BranchLens.ps1`：Explorer 跟踪、WPF 界面、托盘和刷新循环。
- `src/BranchLens.Core.psm1`：只读 Git 命令、worktree 解析和类型化结果。
- `docs/CONTRACTS.md`：输入、输出、副作用、错误和行为边界。
- `tests/BranchLens.Core.Tests.ps1`：Git 和 worktree 自动化测试。
- `tests/BranchLens.Architecture.Tests.ps1`：只读边界和编码约束测试。
- `tests/Visual-Smoke.ps1`：真实 Explorer＋linked worktree 集成验收。

## 开发验证

使用 Windows PowerShell 5.1：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Run-Tests.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\BranchLens.ps1 -SmokeTest
```

Explorer 集成验收会打开并关闭一个临时 Explorer 窗口：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Visual-Smoke.ps1
```

## 当前限制

- 目前只支持 Windows；
- 依赖本机已有 `git.exe`；
- 网络盘上的 Git 仓库可能因查询超时而暂时不显示；
- Windows 11 多标签 Explorer 目前按 Shell 返回的活动标签识别；
- 第一版没有安装器和开机自启，启动入口是一个可双击的 `.cmd` 文件。
