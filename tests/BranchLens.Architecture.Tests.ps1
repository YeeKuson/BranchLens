Describe 'BranchLens architecture boundaries' {
    $projectRoot = Split-Path -Parent $PSScriptRoot
    $mainScript = Join-Path $projectRoot 'BranchLens.ps1'
    $coreModule = Join-Path $projectRoot 'src\BranchLens.Core.psm1'

    It 'keeps direct git process access inside the core module' {
        $uiSource = [System.IO.File]::ReadAllText($mainScript)
        $uiSource.Contains('git.exe') | Should Be $false
        $uiSource.Contains('Get-GitWorkspaceSnapshot') | Should Be $true
    }

    It 'does not contain Git commands that mutate a repository' {
        $coreSource = [System.IO.File]::ReadAllText($coreModule)
        $forbiddenPatterns = @(
            "'checkout'",
            "'switch'",
            "'reset'",
            "'clean'",
            "'commit'",
            "'push'",
            "'worktree', 'add'",
            "'worktree', 'remove'"
        )

        foreach ($pattern in $forbiddenPatterns) {
            $coreSource.Contains($pattern) | Should Be $false
        }
    }

    It 'uses UTF-8 BOM for every Windows PowerShell source file' {
        $scriptFiles = Get-ChildItem -Path $projectRoot -Recurse -File |
            Where-Object Extension -in @('.ps1', '.psm1')

        foreach ($scriptFile in $scriptFiles) {
            $bytes = [System.IO.File]::ReadAllBytes($scriptFile.FullName)
            $bytes[0] | Should Be 239
            $bytes[1] | Should Be 187
            $bytes[2] | Should Be 191
        }
    }
}
