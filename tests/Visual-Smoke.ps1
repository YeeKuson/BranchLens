param(
    [Parameter(Mandatory = $false)]
    [string] $CompatibilityPlaceholder = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class BranchLensVisualSmokeNative
{
    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);
}
'@

$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) (
    'BranchLens-VisualSmoke-' + [Guid]::NewGuid().ToString('N')
)
$repository = Join-Path $testRoot '主仓库'
$worktree = Join-Path $testRoot 'feature-worktree'
[void] [System.IO.Directory]::CreateDirectory($repository)

& git -C $repository init -b main | Out-Null
& git -C $repository config user.name BranchLensTest
& git -C $repository config user.email branchlens@example.invalid
& git -C $repository commit --allow-empty -m initial | Out-Null
& git -C $repository branch 'feature/visual-smoke'
& git -C $repository worktree add $worktree 'feature/visual-smoke' | Out-Null

$projectRoot = Split-Path -Parent $PSScriptRoot
$mainScript = Join-Path $projectRoot 'BranchLens.ps1'
$branchLensProcess = $null
$explorerWindow = $null

try {
    [void] (Start-Process -FilePath 'explorer.exe' -ArgumentList @($worktree) -PassThru)
    Start-Sleep -Seconds 2

    $shell = New-Object -ComObject Shell.Application
    for ($attempt = 0; $attempt -lt 20 -and $null -eq $explorerWindow; $attempt++) {
        foreach ($window in $shell.Windows()) {
            try {
                $path = [string] $window.Document.Folder.Self.Path
                if ($path.Replace('/', '\').Equals(
                    $worktree.Replace('/', '\'),
                    [System.StringComparison]::OrdinalIgnoreCase
                )) {
                    $explorerWindow = $window
                    break
                }
            }
            catch [System.Runtime.InteropServices.COMException] {
                continue
            }
        }
        if ($null -eq $explorerWindow) {
            Start-Sleep -Milliseconds 250
        }
    }

    if ($null -eq $explorerWindow) {
        throw [System.InvalidOperationException]::new(
            'Could not locate the visual smoke-test Explorer window.'
        )
    }

    $branchLensProcess = Start-Process -FilePath 'powershell.exe' -ArgumentList @(
        '-NoProfile',
        '-ExecutionPolicy', 'Bypass',
        '-WindowStyle', 'Hidden',
        '-File', $mainScript
    ) -WorkingDirectory $projectRoot -WindowStyle Hidden -PassThru
    Start-Sleep -Seconds 2

    $explorerHandle = [IntPtr]::new([int64] $explorerWindow.HWND)
    [void] [BranchLensVisualSmokeNative]::SetForegroundWindow($explorerHandle)
    Start-Sleep -Seconds 6

    $logPath = Join-Path ([System.IO.Path]::GetTempPath()) 'BranchLens\BranchLens.log'
    if (-not [System.IO.File]::Exists($logPath)) {
        throw [System.InvalidOperationException]::new('BranchLens did not create its log file.')
    }

    $logText = [System.IO.File]::ReadAllText($logPath)
    $expectedLog = "Badge shown: head=feature/visual-smoke; path=$worktree"
    if (-not $logText.Contains($expectedLog)) {
        throw [System.InvalidOperationException]::new(
            'BranchLens did not report the expected worktree badge.'
        )
    }

    Write-Output $expectedLog
}
finally {
    if ($null -ne $branchLensProcess) {
        $branchLensProcess.Refresh()
        if (-not $branchLensProcess.HasExited) {
            Stop-Process -Id $branchLensProcess.Id -Force
        }
    }

    if ($null -ne $explorerWindow) {
        try {
            $explorerWindow.Quit()
        }
        catch [System.Runtime.InteropServices.COMException] {
            Write-Warning 'The test Explorer window could not be closed automatically.'
        }
    }
}
