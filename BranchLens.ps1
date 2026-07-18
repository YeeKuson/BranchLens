using module .\src\BranchLens.Core.psm1

param(
    [switch] $SmokeTest,
    [string] $InspectPath = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class BranchLensNativeWindow
{
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT
    {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    public static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);

    [DllImport("user32.dll")]
    public static extern uint GetDpiForWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool IsWindow(IntPtr hWnd);
}
'@

class ExplorerWindowState {
    [IntPtr] $Handle
    [string] $Directory
    [int] $Left
    [int] $Top
    [int] $Right
    [int] $Bottom
    [uint32] $Dpi
}

$badgeXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="320" Height="38" WindowStyle="None" AllowsTransparency="True"
        Background="Transparent" ResizeMode="NoResize" ShowInTaskbar="False"
        ShowActivated="False" Topmost="True">
    <Border x:Name="BadgeBorder" Background="#EE111827" BorderBrush="#64748B"
            BorderThickness="1" CornerRadius="9" Padding="11,5" Cursor="Hand">
        <Grid>
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto" />
                <ColumnDefinition Width="*" />
                <ColumnDefinition Width="Auto" />
            </Grid.ColumnDefinitions>
            <Border Background="#2563EB" CornerRadius="5" Padding="7,2" Margin="0,0,9,0">
                <TextBlock Text="Git" Foreground="White" FontWeight="SemiBold" FontSize="12" />
            </Border>
            <TextBlock x:Name="BranchText" Grid.Column="1" Text="branch" Foreground="#F8FAFC"
                       FontFamily="Consolas" FontWeight="SemiBold" FontSize="14"
                       VerticalAlignment="Center" TextTrimming="CharacterEllipsis" />
            <TextBlock Grid.Column="2" Text="&#x25BC;" Foreground="#94A3B8" FontSize="10"
                       VerticalAlignment="Center" Margin="8,0,0,0" />
        </Grid>
    </Border>
</Window>
'@

$panelXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="560" Height="620" WindowStyle="None" AllowsTransparency="True"
        Background="Transparent" ResizeMode="NoResize" ShowInTaskbar="False"
        Topmost="True">
    <Border Background="#FA0B1220" BorderBrush="#64748B" BorderThickness="1"
            CornerRadius="12" Padding="18">
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto" />
                <RowDefinition Height="Auto" />
                <RowDefinition Height="*" />
                <RowDefinition Height="Auto" />
            </Grid.RowDefinitions>
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*" />
                    <ColumnDefinition Width="Auto" />
                </Grid.ColumnDefinitions>
                <StackPanel>
                    <TextBlock Text="BranchLens" Foreground="#F8FAFC" FontSize="21"
                               FontWeight="SemiBold" />
                    <TextBlock x:Name="RepositoryText" Foreground="#94A3B8" FontSize="12"
                               Margin="0,3,0,0" TextTrimming="CharacterEllipsis" />
                </StackPanel>
                <Button x:Name="CloseButton" Grid.Column="1" Content="&#x2715;" Width="30" Height="30"
                        Background="#1E293B" Foreground="#CBD5E1" BorderBrush="#475569" />
            </Grid>
            <Border Grid.Row="1" Background="#172033" CornerRadius="8" Padding="12,9"
                    Margin="0,14,0,12">
                <StackPanel>
                    <TextBlock Text="CURRENT BRANCH" Foreground="#60A5FA" FontSize="10"
                               FontWeight="Bold" />
                    <TextBlock x:Name="CurrentBranchText" Foreground="#F8FAFC"
                               FontFamily="Consolas" FontSize="17" FontWeight="SemiBold"
                               Margin="0,4,0,0" />
                    <TextBlock x:Name="CurrentPathText" Foreground="#94A3B8" FontSize="11"
                               Margin="0,4,0,0" TextTrimming="CharacterEllipsis" />
                </StackPanel>
            </Border>
            <TextBox x:Name="DetailsText" Grid.Row="2" Background="#07101E" Foreground="#CBD5E1"
                     BorderBrush="#334155" BorderThickness="1" Padding="12"
                     FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                     VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto"
                     TextWrapping="NoWrap" />
            <StackPanel Grid.Row="3" Orientation="Horizontal" HorizontalAlignment="Right"
                        Margin="0,12,0,0">
                <Button x:Name="CopyButton" Content="复制当前分支" Padding="13,7" Margin="0,0,8,0"
                        Background="#1E293B" Foreground="#E2E8F0" BorderBrush="#475569" />
                <Button x:Name="RefreshButton" Content="立即刷新" Padding="13,7"
                        Background="#2563EB" Foreground="White" BorderBrush="#3B82F6" />
            </StackPanel>
        </Grid>
    </Border>
</Window>
'@

function Write-BranchLensLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Message
    )

    try {
        if (-not [System.IO.Directory]::Exists($script:LogDirectory)) {
            [void] [System.IO.Directory]::CreateDirectory($script:LogDirectory)
        }
        $line = '{0:yyyy-MM-dd HH:mm:ss.fff} {1}' -f [DateTime]::Now, $Message
        [System.IO.File]::AppendAllText(
            $script:LogPath,
            $line + [Environment]::NewLine,
            [System.Text.UTF8Encoding]::new($false)
        )
    }
    catch [System.IO.IOException] {
        [System.Diagnostics.Debug]::WriteLine($_.Exception.Message)
    }
    catch [System.UnauthorizedAccessException] {
        [System.Diagnostics.Debug]::WriteLine($_.Exception.Message)
    }
}

function Get-ExplorerWindowState {
    [CmdletBinding()]
    [OutputType([ExplorerWindowState])]
    param()

    $foregroundHandle = [BranchLensNativeWindow]::GetForegroundWindow()
    if ($foregroundHandle -eq [IntPtr]::Zero) {
        return $null
    }

    [uint32] $foregroundProcessId = 0
    [void] [BranchLensNativeWindow]::GetWindowThreadProcessId(
        $foregroundHandle,
        [ref] $foregroundProcessId
    )

    if ($foregroundProcessId -eq [System.Diagnostics.Process]::GetCurrentProcess().Id) {
        if ($null -ne $script:LastExplorerState -and
            [BranchLensNativeWindow]::IsWindow($script:LastExplorerState.Handle)) {
            return $script:LastExplorerState
        }
        return $null
    }

    try {
        $foregroundProcess = [System.Diagnostics.Process]::GetProcessById(
            [int] $foregroundProcessId
        )
        if (-not $foregroundProcess.ProcessName.Equals(
            'explorer',
            [System.StringComparison]::OrdinalIgnoreCase
        )) {
            $foregroundProcess.Dispose()
            return $null
        }
        $foregroundProcess.Dispose()
    }
    catch [System.ArgumentException] {
        return $null
    }

    try {
        $shellWindows = $script:ShellApplication.Windows()
        foreach ($shellWindow in $shellWindows) {
            try {
                $windowHandle = [IntPtr]::new([int64] $shellWindow.HWND)
                if ($windowHandle -ne $foregroundHandle) {
                    continue
                }

                $directory = [string] $shellWindow.Document.Folder.Self.Path
                if (-not [System.IO.Directory]::Exists($directory)) {
                    return $null
                }

                $rectangle = [BranchLensNativeWindow+RECT]::new()
                if (-not [BranchLensNativeWindow]::GetWindowRect($windowHandle, [ref] $rectangle)) {
                    return $null
                }

                $state = [ExplorerWindowState]::new()
                $state.Handle = $windowHandle
                $state.Directory = $directory
                $state.Left = $rectangle.Left
                $state.Top = $rectangle.Top
                $state.Right = $rectangle.Right
                $state.Bottom = $rectangle.Bottom
                $state.Dpi = [BranchLensNativeWindow]::GetDpiForWindow($windowHandle)
                if ($state.Dpi -eq 0) {
                    $state.Dpi = 96
                }
                return $state
            }
            catch [System.Runtime.InteropServices.COMException] {
                Write-BranchLensLog -Message "Explorer window became unavailable: $($_.Exception.Message)"
            }
            catch [System.Management.Automation.RuntimeException] {
                Write-BranchLensLog -Message "Explorer window could not be inspected: $($_.Exception.Message)"
            }
        }
    }
    catch [System.Runtime.InteropServices.COMException] {
        Write-BranchLensLog -Message "Windows Shell is unavailable: $($_.Exception.Message)"
    }
    catch [System.UnauthorizedAccessException] {
        Write-BranchLensLog -Message "Windows Shell access was denied: $($_.Exception.Message)"
    }

    return $null
}

function Set-WindowPositionForExplorer {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ExplorerWindowState] $State
    )

    $scale = [double] $State.Dpi / 96.0
    $explorerRight = [double] $State.Right / $scale
    $explorerTop = [double] $State.Top / $scale
    $script:BadgeWindow.Left = $explorerRight - $script:BadgeWindow.Width - 28
    $script:BadgeWindow.Top = $explorerTop + 76

    $script:PanelWindow.Left = $explorerRight - $script:PanelWindow.Width - 28
    $script:PanelWindow.Top = $script:BadgeWindow.Top + $script:BadgeWindow.Height + 8
}

function Format-SnapshotDetails {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [GitWorkspaceSnapshot] $Snapshot
    )

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('WORKTREES')
    foreach ($worktree in $Snapshot.Worktrees) {
        $marker = if ($worktree.IsCurrent) { '✓' } else { ' ' }
        $branch = if ($worktree.IsDetached) {
            "detached@$($worktree.Head.Substring(0, [Math]::Min(7, $worktree.Head.Length)))"
        }
        elseif ($worktree.IsBare) {
            '(bare)'
        }
        else {
            $worktree.Branch
        }
        $state = if ($worktree.IsLocked) {
            ' [locked]'
        }
        elseif ($worktree.IsPrunable) {
            ' [prunable]'
        }
        else {
            ''
        }
        $lines.Add("$marker $branch$state")
        $lines.Add("    $($worktree.Path)")
    }

    $lines.Add('')
    $lines.Add("LOCAL BRANCHES ($($Snapshot.LocalBranches.Count))")
    foreach ($branch in $Snapshot.LocalBranches) {
        $marker = if ($branch.IsCurrent) {
            '✓'
        }
        elseif ($branch.WorktreePath.Length -gt 0) {
            '●'
        }
        else {
            ' '
        }
        $suffix = if ($branch.WorktreePath.Length -gt 0 -and -not $branch.IsCurrent) {
            "  [$($branch.WorktreePath)]"
        }
        else {
            ''
        }
        $lines.Add("$marker $($branch.Name)$suffix")
    }

    $lines.Add('')
    $lines.Add("REMOTE BRANCHES ($($Snapshot.RemoteBranches.Count))")
    if ($Snapshot.RemoteBranches.Count -eq 0) {
        $lines.Add('  (none)')
    }
    else {
        foreach ($branch in $Snapshot.RemoteBranches) {
            $lines.Add("  $($branch.Name)")
        }
    }

    return $lines -join [Environment]::NewLine
}

function Update-BranchLensView {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ExplorerWindowState] $State,

        [Parameter(Mandatory = $true)]
        [GitInspectionResult] $Inspection
    )

    if (-not $Inspection.IsGitRepository) {
        $script:BadgeWindow.Hide()
        $script:PanelWindow.Hide()
        return
    }

    $script:CurrentSnapshot = $Inspection.Snapshot
    $displayHead = $Inspection.Snapshot.GetDisplayHead()
    $script:BranchText.Text = $displayHead
    $script:BadgeBorder.ToolTip = $Inspection.Snapshot.WorktreeRoot
    $script:RepositoryText.Text = $Inspection.Snapshot.CommonGitDirectory
    $script:CurrentBranchText.Text = $displayHead
    $script:CurrentPathText.Text = $Inspection.Snapshot.WorktreeRoot
    $script:DetailsText.Text = Format-SnapshotDetails -Snapshot $Inspection.Snapshot
    Set-WindowPositionForExplorer -State $State

    $displayKey = "$displayHead|$($Inspection.Snapshot.WorktreeRoot)"
    if (-not $displayKey.Equals(
        $script:LastDisplayedKey,
        [System.StringComparison]::OrdinalIgnoreCase
    )) {
        Write-BranchLensLog -Message (
            "Badge shown: head=$displayHead; path=$($Inspection.Snapshot.WorktreeRoot)"
        )
        $script:LastDisplayedKey = $displayKey
    }

    if (-not $script:BadgeWindow.IsVisible) {
        $script:BadgeWindow.Show()
    }
}

function Request-ImmediateRefresh {
    [CmdletBinding()]
    param()

    $script:LastQueryTime = [DateTime]::MinValue
    $script:LastQueriedPath = ''
}

function Stop-BranchLens {
    [CmdletBinding()]
    param()

    $script:ExitRequested = $true
    $script:RefreshTimer.Stop()
    $script:PanelWindow.Hide()
    $script:BadgeWindow.Hide()
    $script:NotifyIcon.Visible = $false
    $script:NotifyIcon.Dispose()
    [System.Windows.Application]::Current.Shutdown()
}

$script:LogDirectory = Join-Path ([System.IO.Path]::GetTempPath()) 'BranchLens'
$script:LogPath = Join-Path $script:LogDirectory 'BranchLens.log'
$script:LastExplorerState = $null
$script:CurrentSnapshot = $null
$script:LastQueriedPath = ''
$script:LastQueryTime = [DateTime]::MinValue
$script:LastDisplayedKey = ''
$script:ExitRequested = $false

if ($InspectPath.Length -gt 0) {
    $inspection = Get-GitWorkspaceSnapshot -Directory $InspectPath -TimeoutMilliseconds 5000
    if (-not $inspection.IsGitRepository) {
        Write-Output "$($inspection.ErrorCode): $($inspection.ErrorMessage)"
        exit 2
    }
    Write-Output (Format-SnapshotDetails -Snapshot $inspection.Snapshot)
    exit 0
}

$script:BadgeWindow = [Windows.Markup.XamlReader]::Parse($badgeXaml)
$script:PanelWindow = [Windows.Markup.XamlReader]::Parse($panelXaml)
$script:BranchText = $script:BadgeWindow.FindName('BranchText')
$script:BadgeBorder = $script:BadgeWindow.FindName('BadgeBorder')
$script:RepositoryText = $script:PanelWindow.FindName('RepositoryText')
$script:CurrentBranchText = $script:PanelWindow.FindName('CurrentBranchText')
$script:CurrentPathText = $script:PanelWindow.FindName('CurrentPathText')
$script:DetailsText = $script:PanelWindow.FindName('DetailsText')
$copyButton = $script:PanelWindow.FindName('CopyButton')
$refreshButton = $script:PanelWindow.FindName('RefreshButton')
$closeButton = $script:PanelWindow.FindName('CloseButton')

if ($SmokeTest) {
    Write-Output 'BranchLens UI loaded successfully.'
    exit 0
}

$createdNew = $false
$script:SingleInstanceMutex = [System.Threading.Mutex]::new(
    $true,
    'Local\BranchLens.SingleInstance',
    [ref] $createdNew
)
if (-not $createdNew) {
    $script:SingleInstanceMutex.Dispose()
    exit 0
}

$script:ShellApplication = New-Object -ComObject Shell.Application
$script:BadgeBorder.Add_MouseLeftButtonUp({
    if ($script:PanelWindow.IsVisible) {
        $script:PanelWindow.Hide()
    }
    elseif ($null -ne $script:CurrentSnapshot -and $null -ne $script:LastExplorerState) {
        Set-WindowPositionForExplorer -State $script:LastExplorerState
        $script:PanelWindow.Show()
        $script:PanelWindow.Activate()
    }
})
$copyButton.Add_Click({
    if ($null -ne $script:CurrentSnapshot) {
        [System.Windows.Clipboard]::SetText($script:CurrentSnapshot.GetDisplayHead())
    }
})
$refreshButton.Add_Click({ Request-ImmediateRefresh })
$closeButton.Add_Click({ $script:PanelWindow.Hide() })

$script:NotifyIcon = [System.Windows.Forms.NotifyIcon]::new()
$script:NotifyIcon.Icon = [System.Drawing.SystemIcons]::Information
$script:NotifyIcon.Text = 'BranchLens - Git worktree branch indicator'
$script:NotifyIcon.Visible = $true
$trayMenu = [System.Windows.Forms.ContextMenuStrip]::new()
$refreshMenuItem = $trayMenu.Items.Add('立即刷新')
$exitMenuItem = $trayMenu.Items.Add('退出 BranchLens')
$refreshMenuItem.Add_Click({ Request-ImmediateRefresh })
$exitMenuItem.Add_Click({ Stop-BranchLens })
$script:NotifyIcon.ContextMenuStrip = $trayMenu
$script:NotifyIcon.Add_DoubleClick({
    if ($script:PanelWindow.IsVisible) {
        $script:PanelWindow.Hide()
    }
    elseif ($null -ne $script:CurrentSnapshot -and $null -ne $script:LastExplorerState) {
        Set-WindowPositionForExplorer -State $script:LastExplorerState
        $script:PanelWindow.Show()
        $script:PanelWindow.Activate()
    }
    else {
        $script:NotifyIcon.ShowBalloonTip(
            2500,
            'BranchLens',
            '请先打开一个 Git 项目文件夹。',
            [System.Windows.Forms.ToolTipIcon]::Info
        )
    }
})

$script:RefreshTimer = [System.Windows.Threading.DispatcherTimer]::new()
$script:RefreshTimer.Interval = [TimeSpan]::FromMilliseconds(700)
$script:RefreshTimer.Add_Tick({
    $state = Get-ExplorerWindowState
    if ($null -eq $state) {
        $script:BadgeWindow.Hide()
        $script:PanelWindow.Hide()
        return
    }

    $script:LastExplorerState = $state
    Set-WindowPositionForExplorer -State $state
    $pathChanged = -not $state.Directory.Equals(
        $script:LastQueriedPath,
        [System.StringComparison]::OrdinalIgnoreCase
    )
    $refreshDue = ([DateTime]::Now - $script:LastQueryTime).TotalSeconds -ge 2.0
    if (-not $pathChanged -and -not $refreshDue) {
        return
    }

    $script:LastQueriedPath = $state.Directory
    $script:LastQueryTime = [DateTime]::Now
    $inspection = Get-GitWorkspaceSnapshot -Directory $state.Directory
    if (-not $inspection.IsGitRepository -and
        $inspection.ErrorCode -notin @('NotGitRepository', 'PathNotFound')) {
        Write-BranchLensLog -Message "$($inspection.ErrorCode): $($inspection.ErrorMessage)"
    }
    Update-BranchLensView -State $state -Inspection $inspection
})

$application = [System.Windows.Application]::new()
$application.ShutdownMode = [System.Windows.ShutdownMode]::OnExplicitShutdown
$script:RefreshTimer.Start()
$script:NotifyIcon.ShowBalloonTip(
    1800,
    'BranchLens 已启动',
    '打开 Git 文件夹即可看到当前分支。',
    [System.Windows.Forms.ToolTipIcon]::Info
)
Write-BranchLensLog -Message 'BranchLens started.'

try {
    [void] $application.Run()
}
finally {
    if (-not $script:ExitRequested) {
        $script:NotifyIcon.Visible = $false
        $script:NotifyIcon.Dispose()
    }
    $script:SingleInstanceMutex.ReleaseMutex()
    $script:SingleInstanceMutex.Dispose()
    Write-BranchLensLog -Message 'BranchLens stopped.'
}
