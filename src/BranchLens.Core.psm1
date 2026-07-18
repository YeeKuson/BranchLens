Set-StrictMode -Version Latest

class GitCommandResult {
    [int] $ExitCode
    [string] $StandardOutput
    [string] $StandardError
    [bool] $TimedOut
    [bool] $ExecutableMissing

    GitCommandResult(
        [int] $exitCode,
        [string] $standardOutput,
        [string] $standardError,
        [bool] $timedOut,
        [bool] $executableMissing
    ) {
        $this.ExitCode = $exitCode
        $this.StandardOutput = $standardOutput
        $this.StandardError = $standardError
        $this.TimedOut = $timedOut
        $this.ExecutableMissing = $executableMissing
    }

    [bool] IsSuccess() {
        return -not $this.TimedOut -and -not $this.ExecutableMissing -and $this.ExitCode -eq 0
    }
}

class GitWorktreeInfo {
    [string] $Path = ''
    [string] $Head = ''
    [string] $Branch = ''
    [bool] $IsDetached = $false
    [bool] $IsBare = $false
    [bool] $IsLocked = $false
    [string] $LockReason = ''
    [bool] $IsPrunable = $false
    [string] $PrunableReason = ''
    [bool] $IsCurrent = $false
}

class GitBranchInfo {
    [string] $Name = ''
    [string] $FullRef = ''
    [bool] $IsRemote = $false
    [bool] $IsCurrent = $false
    [string] $WorktreePath = ''
}

class GitWorkspaceSnapshot {
    [string] $WorktreeRoot = ''
    [string] $CommonGitDirectory = ''
    [string] $CurrentBranch = ''
    [string] $ShortHead = ''
    [bool] $IsDetached = $false
    [bool] $IsUnborn = $false
    [GitWorktreeInfo[]] $Worktrees = @()
    [GitBranchInfo[]] $LocalBranches = @()
    [GitBranchInfo[]] $RemoteBranches = @()

    [string] GetDisplayHead() {
        if ($this.IsDetached) {
            return "detached@$($this.ShortHead)"
        }

        if ($this.CurrentBranch.Length -gt 0) {
            return $this.CurrentBranch
        }

        return 'unknown'
    }
}

class GitInspectionResult {
    [bool] $IsGitRepository
    [string] $ErrorCode
    [string] $ErrorMessage
    [GitWorkspaceSnapshot] $Snapshot

    GitInspectionResult(
        [bool] $isGitRepository,
        [string] $errorCode,
        [string] $errorMessage,
        [GitWorkspaceSnapshot] $snapshot
    ) {
        $this.IsGitRepository = $isGitRepository
        $this.ErrorCode = $errorCode
        $this.ErrorMessage = $errorMessage
        $this.Snapshot = $snapshot
    }
}

function ConvertTo-NativeArgument {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Argument
    )

    if ($Argument.Length -gt 0 -and $Argument -notmatch '[\s"]') {
        return $Argument
    }

    $builder = [System.Text.StringBuilder]::new()
    [void] $builder.Append('"')
    $backslashCount = 0

    foreach ($character in $Argument.ToCharArray()) {
        if ($character -eq [char] 92) {
            $backslashCount++
            continue
        }

        if ($character -eq [char] 34) {
            [void] $builder.Append(('\' * (($backslashCount * 2) + 1)))
            [void] $builder.Append('"')
            $backslashCount = 0
            continue
        }

        if ($backslashCount -gt 0) {
            [void] $builder.Append(('\' * $backslashCount))
            $backslashCount = 0
        }
        [void] $builder.Append($character)
    }

    if ($backslashCount -gt 0) {
        [void] $builder.Append(('\' * ($backslashCount * 2)))
    }
    [void] $builder.Append('"')
    return $builder.ToString()
}

function Invoke-GitReadOnly {
    [CmdletBinding()]
    [OutputType([GitCommandResult])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $WorkingDirectory,

        [Parameter(Mandatory = $true)]
        [string[]] $Arguments,

        [ValidateRange(100, 30000)]
        [int] $TimeoutMilliseconds = 1500
    )

    $allArguments = [System.Collections.Generic.List[string]]::new()
    $allArguments.Add('-C')
    $allArguments.Add($WorkingDirectory)
    foreach ($argument in $Arguments) {
        $allArguments.Add($argument)
    }

    $quotedArguments = foreach ($argument in $allArguments) {
        ConvertTo-NativeArgument -Argument $argument
    }

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = 'git.exe'
    $startInfo.Arguments = $quotedArguments -join ' '
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    $startInfo.StandardOutputEncoding = $utf8
    $startInfo.StandardErrorEncoding = $utf8

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo

    try {
        [void] $process.Start()
    }
    catch [System.ComponentModel.Win32Exception] {
        $process.Dispose()
        return [GitCommandResult]::new(-1, '', $_.Exception.Message, $false, $true)
    }

    try {
        $standardOutputTask = $process.StandardOutput.ReadToEndAsync()
        $standardErrorTask = $process.StandardError.ReadToEndAsync()

        if (-not $process.WaitForExit($TimeoutMilliseconds)) {
            $process.Kill()
            $process.WaitForExit()
            return [GitCommandResult]::new(
                -1,
                $standardOutputTask.Result,
                $standardErrorTask.Result,
                $true,
                $false
            )
        }

        $process.WaitForExit()
        return [GitCommandResult]::new(
            $process.ExitCode,
            $standardOutputTask.Result,
            $standardErrorTask.Result,
            $false,
            $false
        )
    }
    finally {
        $process.Dispose()
    }
}

function ConvertFrom-GitWorktreePorcelain {
    [CmdletBinding()]
    [OutputType([GitWorktreeInfo[]])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Text
    )

    $worktrees = [System.Collections.Generic.List[GitWorktreeInfo]]::new()
    $current = $null

    foreach ($token in $Text.Split([char] 0)) {
        if ($token.Length -eq 0) {
            if ($null -ne $current) {
                $worktrees.Add($current)
                $current = $null
            }
            continue
        }

        if ($token.StartsWith('worktree ', [System.StringComparison]::Ordinal)) {
            if ($null -ne $current) {
                $worktrees.Add($current)
            }
            $current = [GitWorktreeInfo]::new()
            $current.Path = $token.Substring(9).Replace('/', '\')
            continue
        }

        if ($null -eq $current) {
            continue
        }

        if ($token.StartsWith('HEAD ', [System.StringComparison]::Ordinal)) {
            $current.Head = $token.Substring(5)
        }
        elseif ($token.StartsWith('branch refs/heads/', [System.StringComparison]::Ordinal)) {
            $current.Branch = $token.Substring(18)
        }
        elseif ($token -eq 'detached') {
            $current.IsDetached = $true
        }
        elseif ($token -eq 'bare') {
            $current.IsBare = $true
        }
        elseif ($token -eq 'locked') {
            $current.IsLocked = $true
        }
        elseif ($token.StartsWith('locked ', [System.StringComparison]::Ordinal)) {
            $current.IsLocked = $true
            $current.LockReason = $token.Substring(7)
        }
        elseif ($token -eq 'prunable') {
            $current.IsPrunable = $true
        }
        elseif ($token.StartsWith('prunable ', [System.StringComparison]::Ordinal)) {
            $current.IsPrunable = $true
            $current.PrunableReason = $token.Substring(9)
        }
    }

    if ($null -ne $current) {
        $worktrees.Add($current)
    }

    return $worktrees.ToArray()
}

function ConvertFrom-GitRefs {
    [CmdletBinding()]
    [OutputType([GitBranchInfo[]])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Text,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $CurrentBranch
    )

    $branches = [System.Collections.Generic.List[GitBranchInfo]]::new()
    foreach ($rawLine in $Text.Split([char] 10)) {
        $line = $rawLine.TrimEnd([char] 13)
        if ($line.Length -eq 0) {
            continue
        }

        $fields = $line.Split(
            [char[]] @([char] 9),
            3,
            [System.StringSplitOptions]::None
        )
        if ($fields.Count -lt 1) {
            continue
        }

        $fullRef = $fields[0]
        $worktreePath = if ($fields.Count -ge 2) {
            $fields[1].Replace('/', '\')
        }
        else {
            ''
        }
        $symbolicTarget = if ($fields.Count -ge 3) { $fields[2] } else { '' }
        if ($symbolicTarget.Length -gt 0) {
            continue
        }

        $branch = [GitBranchInfo]::new()
        $branch.FullRef = $fullRef
        $branch.WorktreePath = $worktreePath

        if ($fullRef.StartsWith('refs/heads/', [System.StringComparison]::Ordinal)) {
            $branch.Name = $fullRef.Substring(11)
            $branch.IsCurrent = $branch.Name -ceq $CurrentBranch
        }
        elseif ($fullRef.StartsWith('refs/remotes/', [System.StringComparison]::Ordinal)) {
            $branch.Name = $fullRef.Substring(13)
            $branch.IsRemote = $true
        }
        else {
            continue
        }

        $branches.Add($branch)
    }

    return $branches.ToArray()
}

function Test-SameWindowsPath {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $First,

        [Parameter(Mandatory = $true)]
        [string] $Second
    )

    try {
        $firstFullPath = [System.IO.Path]::GetFullPath($First).TrimEnd('\')
        $secondFullPath = [System.IO.Path]::GetFullPath($Second).TrimEnd('\')
        return $firstFullPath.Equals(
            $secondFullPath,
            [System.StringComparison]::OrdinalIgnoreCase
        )
    }
    catch [System.ArgumentException] {
        return $false
    }
    catch [System.NotSupportedException] {
        return $false
    }
}

function New-GitInspectionFailure {
    [CmdletBinding()]
    [OutputType([GitInspectionResult])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Code,

        [Parameter(Mandatory = $true)]
        [string] $Message
    )

    return [GitInspectionResult]::new($false, $Code, $Message, $null)
}

function Get-GitWorkspaceSnapshot {
    [CmdletBinding()]
    [OutputType([GitInspectionResult])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Directory,

        [ValidateRange(100, 30000)]
        [int] $TimeoutMilliseconds = 1500
    )

    if (-not [System.IO.Directory]::Exists($Directory)) {
        return New-GitInspectionFailure -Code 'PathNotFound' -Message '目录不存在。'
    }

    $rootResult = Invoke-GitReadOnly -WorkingDirectory $Directory -Arguments @(
        'rev-parse', '--show-toplevel'
    ) -TimeoutMilliseconds $TimeoutMilliseconds

    if ($rootResult.ExecutableMissing) {
        return New-GitInspectionFailure -Code 'GitNotFound' -Message '未找到 git.exe。'
    }
    if ($rootResult.TimedOut) {
        return New-GitInspectionFailure -Code 'GitTimeout' -Message 'Git 查询超时。'
    }
    if (-not $rootResult.IsSuccess()) {
        return New-GitInspectionFailure -Code 'NotGitRepository' -Message '当前目录不属于 Git 工作区。'
    }

    $worktreeRoot = $rootResult.StandardOutput.TrimEnd(
        [char[]] @([char] 13, [char] 10)
    ).Replace('/', '\')
    $commonResult = Invoke-GitReadOnly -WorkingDirectory $Directory -Arguments @(
        'rev-parse', '--path-format=absolute', '--git-common-dir'
    ) -TimeoutMilliseconds $TimeoutMilliseconds
    if (-not $commonResult.IsSuccess()) {
        $code = if ($commonResult.TimedOut) { 'GitTimeout' } else { 'GitQueryFailed' }
        return New-GitInspectionFailure -Code $code -Message '无法读取 Git 公共目录。'
    }

    $branchResult = Invoke-GitReadOnly -WorkingDirectory $Directory -Arguments @(
        'symbolic-ref', '--quiet', '--short', 'HEAD'
    ) -TimeoutMilliseconds $TimeoutMilliseconds
    $headResult = Invoke-GitReadOnly -WorkingDirectory $Directory -Arguments @(
        'rev-parse', '--short', 'HEAD'
    ) -TimeoutMilliseconds $TimeoutMilliseconds

    if ($branchResult.TimedOut -or $headResult.TimedOut) {
        return New-GitInspectionFailure -Code 'GitTimeout' -Message '读取当前分支时超时。'
    }

    $currentBranch = if ($branchResult.IsSuccess()) {
        $branchResult.StandardOutput.TrimEnd([char[]] @([char] 13, [char] 10))
    }
    else {
        ''
    }
    $shortHead = if ($headResult.IsSuccess()) {
        $headResult.StandardOutput.TrimEnd([char[]] @([char] 13, [char] 10))
    }
    else {
        ''
    }

    $worktreeResult = Invoke-GitReadOnly -WorkingDirectory $Directory -Arguments @(
        'worktree', 'list', '--porcelain', '-z'
    ) -TimeoutMilliseconds $TimeoutMilliseconds
    if (-not $worktreeResult.IsSuccess()) {
        $code = if ($worktreeResult.TimedOut) { 'GitTimeout' } else { 'GitQueryFailed' }
        return New-GitInspectionFailure -Code $code -Message '无法读取 worktree 列表。'
    }

    $refsResult = Invoke-GitReadOnly -WorkingDirectory $Directory -Arguments @(
        'for-each-ref',
        '--format=%(refname)%09%(worktreepath)%09%(symref)',
        'refs/heads',
        'refs/remotes'
    ) -TimeoutMilliseconds $TimeoutMilliseconds
    if (-not $refsResult.IsSuccess()) {
        $code = if ($refsResult.TimedOut) { 'GitTimeout' } else { 'GitQueryFailed' }
        return New-GitInspectionFailure -Code $code -Message '无法读取分支列表。'
    }

    [GitWorktreeInfo[]] $worktrees = @(
        ConvertFrom-GitWorktreePorcelain -Text $worktreeResult.StandardOutput
    )
    foreach ($worktree in $worktrees) {
        $worktree.IsCurrent = Test-SameWindowsPath -First $worktree.Path -Second $worktreeRoot
    }

    [GitBranchInfo[]] $branches = @(
        ConvertFrom-GitRefs -Text $refsResult.StandardOutput -CurrentBranch $currentBranch
    )
    [GitBranchInfo[]] $localBranches = @(
        $branches | Where-Object { -not $_.IsRemote } | Sort-Object Name
    )
    [GitBranchInfo[]] $remoteBranches = @(
        $branches | Where-Object { $_.IsRemote } | Sort-Object Name
    )

    $snapshot = [GitWorkspaceSnapshot]::new()
    $snapshot.WorktreeRoot = $worktreeRoot
    $snapshot.CommonGitDirectory = $commonResult.StandardOutput.TrimEnd(
        [char[]] @([char] 13, [char] 10)
    ).Replace('/', '\')
    $snapshot.CurrentBranch = $currentBranch
    $snapshot.ShortHead = $shortHead
    $snapshot.IsDetached = $currentBranch.Length -eq 0 -and $shortHead.Length -gt 0
    $snapshot.IsUnborn = $currentBranch.Length -gt 0 -and $shortHead.Length -eq 0
    $snapshot.Worktrees = $worktrees
    $snapshot.LocalBranches = $localBranches
    $snapshot.RemoteBranches = $remoteBranches

    return [GitInspectionResult]::new($true, '', '', $snapshot)
}

Export-ModuleMember -Function @(
    'ConvertFrom-GitRefs',
    'ConvertFrom-GitWorktreePorcelain',
    'Get-GitWorkspaceSnapshot'
)
