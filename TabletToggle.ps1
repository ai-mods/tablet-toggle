# =============================================================================
# TabletToggle - System Tray Toggle for Windows Convertible Devices
# Toggles ConvertibleSlateMode registry key between Laptop (0) and Tablet (1)
# Run as Administrator for HKLM write access
# =============================================================================

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# --- Registry paths ---
$regPathHKLM = "HKLM:\System\CurrentControlSet\Control\PriorityControl"
$regValueName = "ConvertibleSlateMode"

$regPathHKCU = "HKCU:\Software\Microsoft\Windows\CurrentVersion\ImmersiveShell"
$regValueTabletMode = "TabletMode"

$regPathTheme = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"

# --- Config paths ---
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$savedModePath = Join-Path $scriptDir ".last-mode"

# --- Helper: Read current mode (0 = Laptop, 1 = Tablet) ---
function Get-CurrentMode {
    try {
        $val = Get-ItemProperty -Path $regPathHKLM -Name $regValueName -ErrorAction Stop
        return [int]$val.$regValueName
    } catch {
        return 1  # Default assumption: stuck in tablet mode
    }
}

# --- Helper: Detect system theme (returns $true for light taskbar) ---
function Get-IsLightTheme {
    try {
        $val = Get-ItemProperty -Path $regPathTheme -Name "SystemUsesLightTheme" -ErrorAction Stop
        return [bool]$val.SystemUsesLightTheme
    } catch {
        return $false  # Default: dark taskbar
    }
}

# --- Helper: Set mode ---
function Set-Mode {
    param([int]$mode)
    try {
        # HKLM - ConvertibleSlateMode
        if (-not (Test-Path $regPathHKLM)) {
            New-Item -Path $regPathHKLM -Force | Out-Null
        }
        Set-ItemProperty -Path $regPathHKLM -Name $regValueName -Value $mode -Type DWord -Force

        # HKCU - TabletMode
        if (-not (Test-Path $regPathHKCU)) {
            New-Item -Path $regPathHKCU -Force | Out-Null
        }
        Set-ItemProperty -Path $regPathHKCU -Name $regValueTabletMode -Value $mode -Type DWord -Force

        # Persist chosen mode so it survives reboots
        Set-Content -Path $savedModePath -Value $mode -Force

        return $true
    } catch {
        [System.Windows.Forms.MessageBox]::Show(
            "Registry access failed.`nPlease run as Administrator.`n`n$($_.Exception.Message)",
            "TabletToggle - Error",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        )
        return $false
    }
}

# --- Helper: Generate theme-aware icon via GDI+ ---
function New-ThemeIcon {
    param([string]$label, [string]$accentColor)
    $bmp = New-Object System.Drawing.Bitmap(16, 16)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

    $bgBrush = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml($accentColor))
    $g.FillEllipse($bgBrush, 1, 1, 14, 14)

    $font = New-Object System.Drawing.Font("Segoe UI", 7, [System.Drawing.FontStyle]::Bold)
    $sf = New-Object System.Drawing.StringFormat
    $sf.Alignment = [System.Drawing.StringAlignment]::Center
    $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
    $g.DrawString($label, $font, [System.Drawing.Brushes]::White, [System.Drawing.RectangleF]::new(0,0,16,16), $sf)

    $bgBrush.Dispose(); $g.Dispose(); $font.Dispose(); $sf.Dispose()
    return [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
}

# --- Helper: Load or generate icons based on theme ---
function Get-ModeIcons {
    param([bool]$isLight)

    $themeDir = if ($isLight) { "light" } else { "dark" }
    $iconDir = Join-Path $scriptDir "icons\$themeDir"
    $laptopPath = Join-Path $iconDir "laptop.ico"
    $tabletPath = Join-Path $iconDir "tablet.ico"

    if (Test-Path $laptopPath) {
        $laptop = New-Object System.Drawing.Icon($laptopPath)
    } else {
        $color = if ($isLight) { "#1a1a2e" } else { "#4a9eff" }
        $laptop = New-ThemeIcon -label "L" -accentColor $color    }

    if (Test-Path $tabletPath) {
        $tablet = New-Object System.Drawing.Icon($tabletPath)
    } else {
        $color = if ($isLight) { "#c0392b" } else { "#ff6347" }
        $tablet = New-ThemeIcon -label "T" -accentColor $color    }

    return @{ Laptop = $laptop; Tablet = $tablet }
}

# --- Initial icon load ---
$script:isLight = Get-IsLightTheme
$script:icons = Get-ModeIcons -isLight $script:isLight

# --- Build system tray ---
$appContext = New-Object System.Windows.Forms.ApplicationContext

$notifyIcon = New-Object System.Windows.Forms.NotifyIcon
$notifyIcon.Visible = $true

$contextMenu = New-Object System.Windows.Forms.ContextMenuStrip

$menuToggle = New-Object System.Windows.Forms.ToolStripMenuItem
$menuToggle.Text = "Toggle Mode"

$menuSeparator = New-Object System.Windows.Forms.ToolStripSeparator

$menuAutostart = New-Object System.Windows.Forms.ToolStripMenuItem
$menuAutostart.Text = "Run at Startup"
$menuAutostart.CheckOnClick = $true

$menuSeparator2 = New-Object System.Windows.Forms.ToolStripSeparator

$menuUninstall = New-Object System.Windows.Forms.ToolStripMenuItem
$menuUninstall.Text = "Uninstall..."

$menuSeparator3 = New-Object System.Windows.Forms.ToolStripSeparator

$menuExit = New-Object System.Windows.Forms.ToolStripMenuItem
$menuExit.Text = "Exit"

$contextMenu.Items.AddRange(@($menuToggle, $menuSeparator, $menuAutostart, $menuSeparator2, $menuUninstall, $menuSeparator3, $menuExit))
$notifyIcon.ContextMenuStrip = $contextMenu

# --- Helper: Update UI to reflect current state ---
function Update-TrayUI {
    $mode = Get-CurrentMode
    if ($mode -eq 0) {
        $notifyIcon.Icon = $script:icons.Laptop
        $notifyIcon.Text = "Mode: Laptop"
        $menuToggle.Text = "Switch to Tablet Mode"
    } else {
        $notifyIcon.Icon = $script:icons.Tablet
        $notifyIcon.Text = "Mode: Tablet"
        $menuToggle.Text = "Switch to Laptop Mode"
    }
}

# --- Helper: Refresh icons on theme change ---
function Update-ThemeIcons {
    $currentLight = Get-IsLightTheme
    if ($currentLight -ne $script:isLight) {
        $script:isLight = $currentLight
        $script:icons = Get-ModeIcons -isLight $script:isLight
        Update-TrayUI
    }
}

# --- Timer: Poll for theme changes every 5 seconds ---
$themeTimer = New-Object System.Windows.Forms.Timer
$themeTimer.Interval = 5000
$themeTimer.Add_Tick({ Update-ThemeIcons })
$themeTimer.Start()

# --- Helper: Autostart management (via Task Scheduler for admin rights) ---
$taskName = "TabletToggle"
$scriptPath = $MyInvocation.MyCommand.Path

function Test-Autostart {
    $task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    return ($null -ne $task)
}

function Set-Autostart {
    param([bool]$enable)
    if ($enable) {
        $action = New-ScheduledTaskAction -Execute "powershell.exe" `
            -Argument "-ExecutionPolicy Bypass -WindowStyle Hidden -File `"$scriptPath`""
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
        $principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -RunLevel Highest
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
            -ExecutionTimeLimit ([TimeSpan]::Zero)
        Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger `
            -Principal $principal -Settings $settings -Force | Out-Null
    } else {
        Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
    }
}

$menuAutostart.Checked = Test-Autostart

# --- Event: Toggle mode ---
$toggleAction = {
    $current = Get-CurrentMode
    $newMode = if ($current -eq 0) { 1 } else { 0 }
    $success = Set-Mode -mode $newMode

    if ($success) {
        Update-TrayUI
        $modeName = if ($newMode -eq 0) { "Laptop" } else { "Tablet" }
        $notifyIcon.BalloonTipTitle = "TabletToggle"
        $notifyIcon.BalloonTipText = "Switched to $modeName mode"
        $notifyIcon.BalloonTipIcon = [System.Windows.Forms.ToolTipIcon]::Info
        $notifyIcon.ShowBalloonTip(2000)
    }
}

$menuToggle.Add_Click($toggleAction)

# --- Event: Left-click on tray icon also toggles ---
$notifyIcon.Add_MouseClick({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        & $toggleAction
    }
})

# --- Event: Autostart toggle ---
$menuAutostart.Add_Click({
    Set-Autostart -enable $menuAutostart.Checked
})

# --- Event: Uninstall ---
$menuUninstall.Add_Click({
    $result = [System.Windows.Forms.MessageBox]::Show(
        "This will remove the scheduled task and all app data.`nThe script files themselves will not be deleted.`n`nContinue?",
        "TabletToggle - Uninstall",
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question
    )
    if ($result -eq [System.Windows.Forms.DialogResult]::Yes) {
        # Remove autostart shortcut
        Set-Autostart -enable $false
        # Remove app state files
        if (Test-Path $savedModePath) { Remove-Item $savedModePath -Force }

        $notifyIcon.BalloonTipTitle = "TabletToggle"
        $notifyIcon.BalloonTipText = "Uninstalled successfully. Exiting..."
        $notifyIcon.BalloonTipIcon = [System.Windows.Forms.ToolTipIcon]::Info
        $notifyIcon.ShowBalloonTip(2000)

        Start-Sleep -Milliseconds 2000
        $themeTimer.Stop()
        $themeTimer.Dispose()
        $notifyIcon.Visible = $false
        $notifyIcon.Dispose()
        $appContext.ExitThread()
    }
})

# --- Event: Exit ---
$menuExit.Add_Click({
    $themeTimer.Stop()
    $themeTimer.Dispose()
    $notifyIcon.Visible = $false
    $notifyIcon.Dispose()
    $appContext.ExitThread()
})

# --- Restore saved mode on startup (survives reboots) ---
if (Test-Path $savedModePath) {
    $savedMode = [int](Get-Content -Path $savedModePath -ErrorAction SilentlyContinue)
    $currentMode = Get-CurrentMode
    if ($savedMode -ne $currentMode) {
        Set-Mode -mode $savedMode | Out-Null
    }
}

# --- Clean up legacy startup shortcut (if upgrading from older version) ---
$legacyShortcut = Join-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup" "TabletToggle.lnk"
if (Test-Path $legacyShortcut) { Remove-Item $legacyShortcut -Force }

# --- Init UI and run ---
Update-TrayUI
[System.Windows.Forms.Application]::Run($appContext)
