# BranchLens 行为合同

本文档是实现和测试共同遵守的行为边界。第一版只读取 Git 和 Windows
资源管理器状态，不修改仓库、分支、文件或系统配置。

所有由 Windows PowerShell 5.1 直接加载的 `.ps1`、`.psm1` 文件必须使用
UTF-8 BOM 编码，以保证中文 Windows 不会按本地代码页错误解析脚本。

## 1. Git 工作区检查

### 输入

- 一个已经存在的本地目录绝对路径。
- 目录可以是普通 Git 工作区、linked worktree 或其任意子目录。
- 路径可以包含空格、中文和其他 Windows 合法字符。

### 输出

检查结果只能是以下两类之一：

1. `IsGitRepository = false`，并给出不显示徽章的原因；
2. `IsGitRepository = true`，并返回完整的 `GitWorkspaceSnapshot`。

`GitWorkspaceSnapshot` 必须包含：

- 当前 worktree 根目录；
- Git 公共目录；
- 当前分支，或 detached/unborn 状态；
- 当前提交短哈希；
- 同一仓库的全部 worktree；
- 全部本地分支；
- 全部远程跟踪分支。

### 副作用

- 读取目标目录和 Git 元数据；
- 启动本机 `git.exe` 子进程；
- 不创建、修改或删除任何仓库文件；
- 不执行 `switch`、`checkout`、`fetch`、`worktree add/remove` 等写操作。

### 错误

- 路径不存在：返回非 Git 结果，错误代码为 `PathNotFound`；
- 未安装 Git：返回非 Git 结果，错误代码为 `GitNotFound`；
- 不是 Git 工作区：返回非 Git 结果，错误代码为 `NotGitRepository`；
- Git 查询失败：返回非 Git 结果，错误代码为 `GitQueryFailed`；
- 单条 Git 查询超过 1500 ms：终止该子进程并返回 `GitTimeout`。

### 前置和后置条件

- 调用前不要求当前 PowerShell 目录位于仓库内；
- 调用完成后，目标仓库状态必须与调用前一致；
- detached HEAD 显示为 `detached@<short-hash>`；
- unborn branch 保留其分支名，提交哈希为空；
- 每个已被 worktree 使用的本地分支必须带有对应 worktree 路径。

## 2. 资源管理器窗口跟踪

### 输入

- Windows Shell 当前打开的文件资源管理器窗口集合；
- Windows 当前前台窗口句柄。

### 输出

- 前台资源管理器窗口的文件系统目录路径和窗口矩形；
- 当前不是资源管理器或处于“此电脑”等虚拟位置时返回空结果。
- 只有前台进程确实是 `explorer.exe` 时才枚举 Windows Shell 窗口。

### 副作用

- 只读取 Windows Shell 和窗口状态；
- 不导航、不关闭、不激活用户窗口。

### 错误

- Shell COM 临时不可用时记录日志并在下一轮重试；
- Shell 访问被系统拒绝时隐藏徽章并在下一轮重试；
- 单个失效窗口对象不能中断其他窗口的识别。

## 3. 分支徽章界面

### 输入

- 当前资源管理器窗口位置；
- `GitWorkspaceSnapshot` 或非 Git 结果。

### 输出

- Git 工作区：在当前资源管理器右上方显示当前分支徽章；
- 非 Git 目录或非资源管理器窗口：隐藏徽章；
- 点击徽章：显示当前 worktree、其他 worktree、全部本地分支和远程分支。

### 副作用

- 创建无边框 WPF 窗口和托盘图标；
- 点击“复制分支名”时写入 Windows 剪贴板；
- 不修改 Git 仓库；
- 不自动添加开机启动项。

### 错误

- 查询中保留上一次有效显示，避免界面闪烁；
- 查询失败时隐藏徽章，详细原因写入用户临时目录下的日志；
- 徽章首次显示或切换 worktree/分支时记录路径与分支，供自动化验收；
- UI 异常不能导致 Explorer 崩溃，因为本程序不注入 Explorer 进程。

## 4. 启动和退出

- 双击 `启动 BranchLens.cmd` 即可启动；
- 重复启动时只保留一个实例；
- 托盘菜单可以刷新和退出；
- 退出后关闭所有 BranchLens 窗口和托盘图标，不结束 Explorer 或 Git 以外的进程。
