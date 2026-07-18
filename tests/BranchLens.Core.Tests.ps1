$modulePath = Join-Path $PSScriptRoot '..\src\BranchLens.Core.psm1'
Import-Module $modulePath -Force

Describe 'ConvertFrom-GitWorktreePorcelain' {
    It 'parses normal, detached, locked and prunable worktrees' {
        $nul = [char] 0
        $text = @(
            'worktree C:\repo'
            'HEAD aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
            'branch refs/heads/main'
            ''
            'worktree C:\repo-feature'
            'HEAD bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'
            'detached'
            'locked portable drive'
            'prunable missing gitdir'
            ''
        ) -join $nul

        $result = @(ConvertFrom-GitWorktreePorcelain -Text $text)

        $result.Count | Should Be 2
        $result[0].Path | Should Be 'C:\repo'
        $result[0].Branch | Should Be 'main'
        $result[1].IsDetached | Should Be $true
        $result[1].IsLocked | Should Be $true
        $result[1].LockReason | Should Be 'portable drive'
        $result[1].PrunableReason | Should Be 'missing gitdir'
    }
}

Describe 'ConvertFrom-GitRefs' {
    It 'separates local and remote refs and ignores symbolic remote HEAD' {
        $text = @(
            "refs/heads/feature/api`tC:\repo-api`t"
            "refs/heads/main`tC:\repo`t"
            "refs/remotes/origin/HEAD`t`trefs/remotes/origin/main"
            "refs/remotes/origin/main`t`t"
        ) -join "`n"

        $result = @(ConvertFrom-GitRefs -Text $text -CurrentBranch 'feature/api')

        $result.Count | Should Be 3
        ($result | Where-Object Name -eq 'feature/api').IsCurrent | Should Be $true
        ($result | Where-Object Name -eq 'origin/main').IsRemote | Should Be $true
        @($result | Where-Object Name -eq 'origin/HEAD').Count | Should Be 0
    }
}

Describe 'Get-GitWorkspaceSnapshot integration' {
    It 'returns a stable failure for a non-Git directory' {
        $plainDirectory = Join-Path $TestDrive 'plain folder'
        [void] (New-Item -ItemType Directory -Path $plainDirectory)

        $result = Get-GitWorkspaceSnapshot -Directory $plainDirectory

        $result.IsGitRepository | Should Be $false
        $result.ErrorCode | Should Be 'NotGitRepository'
    }

    It 'identifies the correct branch from a linked worktree nested path' {
        $repository = Join-Path $TestDrive '中文 主仓库'
        $linkedWorktree = Join-Path $TestDrive '功能 worktree'
        [void] (New-Item -ItemType Directory -Path $repository)

        & git -C $repository init -b main | Out-Null
        & git -C $repository config user.name BranchLensTest
        & git -C $repository config user.email branchlens@example.invalid
        & git -C $repository commit --allow-empty -m initial | Out-Null
        & git -C $repository branch 'feature/api'
        & git -C $repository worktree add $linkedWorktree 'feature/api' | Out-Null
        $nestedPath = Join-Path $linkedWorktree 'src\nested'
        [void] (New-Item -ItemType Directory -Path $nestedPath -Force)

        $result = Get-GitWorkspaceSnapshot -Directory $nestedPath -TimeoutMilliseconds 5000

        $result.IsGitRepository | Should Be $true
        $result.Snapshot.CurrentBranch | Should Be 'feature/api'
        $result.Snapshot.IsDetached | Should Be $false
        $result.Snapshot.Worktrees.Count | Should Be 2
        @($result.Snapshot.Worktrees | Where-Object IsCurrent).Count | Should Be 1
        @($result.Snapshot.LocalBranches | Where-Object Name -eq 'main').Count | Should Be 1
        $featureBranch = $result.Snapshot.LocalBranches |
            Where-Object Name -eq 'feature/api'
        (Split-Path -Leaf $featureBranch.WorktreePath) | Should Be '功能 worktree'
    }

    It 'reports detached HEAD with a short commit hash' {
        $repository = Join-Path $TestDrive 'detached-repository'
        [void] (New-Item -ItemType Directory -Path $repository)

        & git -C $repository init -b main | Out-Null
        & git -C $repository config user.name BranchLensTest
        & git -C $repository config user.email branchlens@example.invalid
        & git -C $repository commit --allow-empty -m initial | Out-Null
        & git -C $repository checkout --detach | Out-Null

        $result = Get-GitWorkspaceSnapshot -Directory $repository -TimeoutMilliseconds 5000

        $result.IsGitRepository | Should Be $true
        $result.Snapshot.IsDetached | Should Be $true
        $result.Snapshot.ShortHead.Length | Should BeGreaterThan 0
        $result.Snapshot.GetDisplayHead().StartsWith('detached@') | Should Be $true
    }

    It 'preserves the branch name for an unborn repository' {
        $repository = Join-Path $TestDrive 'unborn-repository'
        [void] (New-Item -ItemType Directory -Path $repository)
        & git -C $repository init -b fresh-start | Out-Null

        $result = Get-GitWorkspaceSnapshot -Directory $repository -TimeoutMilliseconds 5000

        $result.IsGitRepository | Should Be $true
        $result.Snapshot.CurrentBranch | Should Be 'fresh-start'
        $result.Snapshot.IsUnborn | Should Be $true
        $result.Snapshot.ShortHead | Should Be ''
    }
}
