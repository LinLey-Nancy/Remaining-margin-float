$script:TrayAppIcon = New-TrayAppIcon
$script:TrayMenu = New-Object System.Windows.Forms.ContextMenuStrip
$trayOpenItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayOpenItem.Text = '打开详情'
$trayOpenItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    Show-ExistingWindow
    Set-ExpandedState -Expanded $true
}))
$trayRefreshItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayRefreshItem.Text = '立即刷新'
$trayRefreshItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    Show-ExistingWindow
    Invoke-Refresh
}))
$traySourceItem = New-Object System.Windows.Forms.ToolStripMenuItem
$traySourceItem.Text = '数据源'
$script:TrayCodexSourceItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayCodexSourceItem.Text = 'Codex'
$script:TrayCodexSourceItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    if ($script:ActiveProvider -eq 'Codex') { return }
    Set-ActiveProvider -Provider 'Codex' -Refresh
}))
$script:TrayDeepSeekSourceItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayDeepSeekSourceItem.Text = 'DeepSeek'
$script:TrayDeepSeekSourceItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    if ($script:ActiveProvider -eq 'DeepSeek') { return }
    Set-ActiveProvider -Provider 'DeepSeek'
    $credential = Get-DeepSeekCredential
    if ($credential.ApiKey) {
        Invoke-Refresh
    }
    else {
        Show-ExistingWindow
        [void](Show-ConfigProfileDialog -Provider 'DeepSeek' -Mode 'Add')
        Invoke-Refresh
        Sync-ProviderMenuState
    }
}))
$script:TrayKimiSourceItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayKimiSourceItem.Text = 'Kimi Code'
$script:TrayKimiSourceItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    if ($script:ActiveProvider -eq 'Kimi') { return }
    Set-ActiveProvider -Provider 'Kimi'
    $credential = Get-KimiCredential
    if ($credential.Token) {
        Invoke-Refresh
    }
    else {
        Show-ExistingWindow
        [void](Show-ConfigProfileDialog -Provider 'Kimi' -Mode 'Add')
        Invoke-Refresh
        Sync-ProviderMenuState
    }
}))
[void]$traySourceItem.DropDownItems.Add($script:TrayCodexSourceItem)
[void]$traySourceItem.DropDownItems.Add($script:TrayDeepSeekSourceItem)
[void]$traySourceItem.DropDownItems.Add($script:TrayKimiSourceItem)
$script:TrayCodexOfficialAccessItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayCodexOfficialAccessItem.Text = 'Codex 官方接口（读取登录凭据）'
$script:TrayCodexOfficialAccessItem.CheckOnClick = $true
$script:TrayCodexOfficialAccessItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    $enabled = [bool]$script:TrayCodexOfficialAccessItem.Checked
    [void](Set-CodexOfficialAccess -Enabled $enabled -Confirm:$enabled)
}))
$script:TrayConfigProfileItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayConfigProfileItem.Text = '当前配置：空'
# Kept enabled on purpose: a disabled ToolStripMenuItem greys out its whole
# drop-down, so DeepSeek and Kimi Code could not switch saved profiles at all.
$script:TrayKimiWslItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayKimiWslItem.Text = '在 WSL 中使用'
$script:TrayKimiWslItem.CheckOnClick = $true
$script:TrayKimiWslItem.ToolTipText = '从 WSL 发行版的 ~/.kimi-code 读取本机读取配置与本地记录'
$script:TrayKimiWslItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    Set-KimiUseWsl -Enabled ([bool]$script:TrayKimiWslItem.Checked)
}))
$script:TrayTopmostItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayTopmostItem.Text = '始终置顶'
$script:TrayTopmostItem.CheckOnClick = $true
$script:TrayTopmostItem.Checked = $window.Topmost
$script:TrayTopmostItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    $window.Topmost = $script:TrayTopmostItem.Checked
    $topmostMenu.IsChecked = $window.Topmost
    Save-Settings
}))
$script:TrayLowAlertsItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayLowAlertsItem.Text = Get-LowRemainingAlertMenuText
$script:TrayLowAlertsItem.CheckOnClick = $true
$script:TrayLowAlertsItem.Checked = $script:LowRemainingAlertsEnabled
$script:TrayLowAlertsItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    Set-LowRemainingAlertsEnabled -Enabled $script:TrayLowAlertsItem.Checked
}))
$script:TrayLowAlertThresholdItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayLowAlertThresholdItem.Text = '快速下降阈值…'
$script:TrayLowAlertThresholdItem.Add_Click((
    New-RmfEventHandler -Kind Event -Callback {
        Show-ExistingWindow
        [void](Show-LowRemainingAlertSettings)
    }
))
$trayBudgetItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayBudgetItem.Text = '预算基准…'
$trayBudgetItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    Show-ExistingWindow
    [void](Show-BudgetBaselineDialog)
}))
$script:TrayEdgeDockItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayEdgeDockItem.Text = '贴边隐藏'
$script:TrayEdgeDockItem.CheckOnClick = $true
$script:TrayEdgeDockItem.Checked = $script:EdgeDockEnabled
$script:TrayEdgeDockItem.ToolTipText = '拖到屏幕左侧或右侧后，自动收为竖向能量条'
$script:TrayEdgeDockItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    Set-EdgeDockEnabled -Enabled $script:TrayEdgeDockItem.Checked
}))
$trayDataItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayDataItem.Text = '数据与诊断'
$trayDiagnosticsItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayDiagnosticsItem.Text = '查看脱敏诊断…'
$trayDiagnosticsItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    Show-ExistingWindow
    Show-RuntimeDiagnostics
}))
$trayOpenLogsItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayOpenLogsItem.Text = '打开运行日志目录'
$trayOpenLogsItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    Open-RuntimeLogDirectory
}))
$trayExportHistoryItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayExportHistoryItem.Text = '导出使用记录…'
$trayExportHistoryItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    Show-ExistingWindow
    Show-UsageHistoryExportDialog
}))
$trayImportHistoryItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayImportHistoryItem.Text = '导入使用记录…'
$trayImportHistoryItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    Show-ExistingWindow
    Show-UsageHistoryImportDialog
}))
[void]$trayDataItem.DropDownItems.Add($trayDiagnosticsItem)
[void]$trayDataItem.DropDownItems.Add($trayOpenLogsItem)
[void]$trayDataItem.DropDownItems.Add(
    (New-Object System.Windows.Forms.ToolStripSeparator)
)
[void]$trayDataItem.DropDownItems.Add($trayExportHistoryItem)
[void]$trayDataItem.DropDownItems.Add($trayImportHistoryItem)
$trayUpdateMenu = New-Object System.Windows.Forms.ToolStripMenuItem
$trayUpdateMenu.Text = '软件更新'
$script:TrayUpdateItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayUpdateItem.Text = '检查更新…'
$script:TrayUpdateItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    Start-UpdateCheck -Manual
}))
$script:TrayAutoUpdateItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayAutoUpdateItem.Text = '自动更新并重启（仅合适网络）'
$script:TrayAutoUpdateItem.CheckOnClick = $true
$script:TrayAutoUpdateItem.Checked = $script:AutoUpdateEnabled
$script:TrayAutoUpdateItem.ToolTipText = (
    '仅在 Windows 判定为非按流量计费、非漫游且未受流量限制时执行'
)
$script:TrayAutoUpdateItem.Add_Click((
    New-RmfEventHandler -Kind Event -Callback {
        $enabled = [bool]$script:TrayAutoUpdateItem.Checked
        [void](Set-AutoUpdateEnabled -Enabled $enabled -Confirm:$enabled)
    }
))
[void]$trayUpdateMenu.DropDownItems.Add($script:TrayUpdateItem)
[void]$trayUpdateMenu.DropDownItems.Add(
    (New-Object System.Windows.Forms.ToolStripSeparator)
)
[void]$trayUpdateMenu.DropDownItems.Add($script:TrayAutoUpdateItem)
$trayStartupItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayStartupItem.Text = '设置开机启动'
$trayStartupClickHandler = {
    param($sender, $eventArgs)
    [void](Set-StartupMode -Mode ([string]$sender.Tag))
}
foreach ($startupOption in @(
    [pscustomobject]@{ Mode = 'Off'; Header = '关闭' },
    [pscustomobject]@{ Mode = 'Task'; Header = '计划任务（推荐）' },
    [pscustomobject]@{ Mode = 'Registry'; Header = '注册表（兼容）' },
    [pscustomobject]@{ Mode = 'StartupFolder'; Header = '启动文件夹（备用）' }
)) {
    $trayStartupOption = New-Object System.Windows.Forms.ToolStripMenuItem
    $trayStartupOption.Text = $startupOption.Header
    $trayStartupOption.Tag = $startupOption.Mode
    $trayStartupOption.Add_Click((
        New-RmfEventHandler -Kind Event -Callback $trayStartupClickHandler
    ))
    $script:TrayStartupItems[$startupOption.Mode] = $trayStartupOption
    [void]$trayStartupItem.DropDownItems.Add($trayStartupOption)
}
$trayStartupServiceItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayStartupServiceItem.Text = 'Windows 服务（不适用于桌面窗口）'
$trayStartupServiceItem.Enabled = $false
$trayStartupServiceItem.ToolTipText = '服务运行在隔离会话中，无法显示悬浮窗'
[void]$trayStartupItem.DropDownItems.Add(
    (New-Object System.Windows.Forms.ToolStripSeparator)
)
[void]$trayStartupItem.DropDownItems.Add($trayStartupServiceItem)
$trayAlertItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayAlertItem.Text = '提醒'
[void]$trayAlertItem.DropDownItems.Add($script:TrayLowAlertsItem)
[void]$trayAlertItem.DropDownItems.Add($script:TrayLowAlertThresholdItem)
[void]$trayAlertItem.DropDownItems.Add($trayBudgetItem)
$trayDisplayItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayDisplayItem.Text = '显示'
[void]$trayDisplayItem.DropDownItems.Add($script:TrayTopmostItem)
[void]$trayDisplayItem.DropDownItems.Add($script:TrayEdgeDockItem)
$trayAppearanceItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayAppearanceItem.Text = '外观'
$trayAppearanceClickHandler = {
    param($sender, $eventArgs)
    Set-AppearanceMode -Mode ([string]$sender.Tag)
}
foreach ($trayModeOption in @(
    [pscustomobject]@{ Mode = 'Light'; Header = '浅色' },
    [pscustomobject]@{ Mode = 'Dark'; Header = '深色' }
)) {
    $trayModeItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $trayModeItem.Text = $trayModeOption.Header
    $trayModeItem.Tag = $trayModeOption.Mode
    $trayModeItem.CheckOnClick = $false
    $trayModeItem.Add_Click((
        New-RmfEventHandler -Kind Event -Callback $trayAppearanceClickHandler
    ))
    if ($trayModeOption.Mode -eq 'Light') {
        $script:AppearanceLightMenuItems += $trayModeItem
    } else {
        $script:AppearanceDarkMenuItems += $trayModeItem
    }
    [void]$trayAppearanceItem.DropDownItems.Add($trayModeItem)
}
$script:TrayAppearanceItem = $trayAppearanceItem
$trayMoreItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayMoreItem.Text = '更多'
[void]$trayMoreItem.DropDownItems.Add($script:TrayCodexOfficialAccessItem)
[void]$trayMoreItem.DropDownItems.Add($script:TrayKimiWslItem)
[void]$trayMoreItem.DropDownItems.Add(
    (New-Object System.Windows.Forms.ToolStripSeparator)
)
[void]$trayMoreItem.DropDownItems.Add($script:TrayUpdateItem)
[void]$trayMoreItem.DropDownItems.Add($script:TrayAutoUpdateItem)
[void]$trayMoreItem.DropDownItems.Add($trayStartupItem)
$traySeparator = New-Object System.Windows.Forms.ToolStripSeparator
$trayExitItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayExitItem.Text = '退出'
$trayExitItem.Add_Click((New-RmfEventHandler -Kind Event -Callback {
    $window.Close()
}))
[void]$script:TrayMenu.Items.Add($trayOpenItem)
[void]$script:TrayMenu.Items.Add($trayRefreshItem)
[void]$script:TrayMenu.Items.Add($traySourceItem)
[void]$script:TrayMenu.Items.Add($script:TrayConfigProfileItem)
[void]$script:TrayMenu.Items.Add(
    (New-Object System.Windows.Forms.ToolStripSeparator)
)
[void]$script:TrayMenu.Items.Add($trayAlertItem)
[void]$script:TrayMenu.Items.Add($trayDisplayItem)
[void]$script:TrayMenu.Items.Add($trayAppearanceItem)
[void]$script:TrayMenu.Items.Add($trayDataItem)
[void]$script:TrayMenu.Items.Add($trayMoreItem)
[void]$script:TrayMenu.Items.Add($traySeparator)
[void]$script:TrayMenu.Items.Add($trayExitItem)
Sync-AppearanceMenus

$script:TrayNotifyIcon = New-Object System.Windows.Forms.NotifyIcon
$script:TrayNotifyIcon.Icon = $script:TrayAppIcon
$script:TrayNotifyIcon.Text = 'Remaining Margin Float · 单击打开详情'
$script:TrayNotifyIcon.ContextMenuStrip = $script:TrayMenu
$script:TrayNotifyIcon.Add_MouseClick((New-RmfEventHandler -Kind FormsMouse -Callback {
    param($sender, $eventArgs)
    if ($eventArgs.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        Show-ExistingWindow
        Set-ExpandedState -Expanded $true
    }
}))
$script:TrayNotifyIcon.Visible = $true
Sync-ProviderMenuState
Sync-EdgeDockMenuState
Sync-StartupMenuState
Sync-LowAlertMenuState
Sync-UpdateMenuState
if (-not $isDiagnosticRun) {
    # Startup usually happens before WiFi, VPN or a proxy is ready; a first
    # attempt at 8 seconds is the one most likely to fail.
    $script:NextAutomaticUpdateCheckAt = [DateTimeOffset]::Now.AddSeconds(30)
}

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(1)
$script:TimerTickBusy = $false
$timer.Add_Tick((New-RmfEventHandler -Kind Event -Callback {
    if ($script:TimerTickBusy) { return }
    $script:TimerTickBusy = $true
    try {
        Invoke-RefreshTimerTick
        Invoke-UpdateTimerTick
    }
    finally {
        $script:TimerTickBusy = $false
    }
}))
$timer.Start()

$activationTimer = New-Object Windows.Threading.DispatcherTimer
$activationTimer.Interval = [TimeSpan]::FromMilliseconds(180)
$activationTimer.Add_Tick((New-RmfEventHandler -Kind Event -Callback {
    if ($script:ActivationEvent -and $script:ActivationEvent.WaitOne(0)) {
        Show-ExistingWindow
    }
}))
$activationTimer.Start()

if ($releaseGuiCheck) {
    $script:RmfGuiCheckInnerHandler = New-RmfEventHandler `
        -Kind Event `
        -Callback {
            $script:RmfGuiCheckPassed = (
                $null -ne $script:LowAlertThresholdMenuItem -and
                $null -ne $script:TrayLowAlertThresholdItem -and
                $null -ne $script:AutoUpdateMenuItem -and
                $null -ne $script:TrayAutoUpdateItem -and
                $null -ne $script:TrayUpdateItem -and
                [string]$script:TrayLowAlertsItem.Text -eq
                    (Get-LowRemainingAlertMenuText)
            )
            $savedOfficialAccess = $script:CodexOfficialAccessEnabled
            $savedProvider = $script:ActiveProvider
            try {
                # A fresh install starts blank, and the blank state issues no
                # request at all. This probe exercises the refresh pipeline, so
                # it picks a data source explicitly before refreshing.
                $script:ActiveProvider = 'Codex'
                $script:CodexOfficialAccessEnabled = $false
                Invoke-Refresh
                $trayHasThemeMenu = @($script:TrayMenu.Items | Where-Object {
                    $_.PSObject.Properties['Text'] -and [string]$_.Text -eq '主题'
                }).Count -gt 0
                $windowHasThemeMenu = @($Surface.ContextMenu.Items | Where-Object {
                    $null -ne $_ -and $_.PSObject.Properties['Header'] -and
                    [string]$_.Header -eq '主题'
                }).Count -gt 0
                $script:RmfGuiCheckPassed = (
                    $script:RmfGuiCheckPassed -and
                    -not $trayHasThemeMenu -and
                    -not $windowHasThemeMenu
                )
                $savedAppearanceMode = $script:AppearanceMode
                try {
                    $script:TrayAppearanceItem.DropDownItems[1].PerformClick()
                    $darkApplied = (
                        $script:AppearanceMode -eq 'Dark' -and
                        ([Windows.Media.SolidColorBrush]$window.Resources['Surface']).Color.ToString() -eq '#FF171D1A'
                    )
                    $script:TrayAppearanceItem.DropDownItems[0].PerformClick()
                    $lightApplied = (
                        $script:AppearanceMode -eq 'Light' -and
                        ([Windows.Media.SolidColorBrush]$window.Resources['Surface']).Color.ToString() -eq '#FFFCFCFA'
                    )
                    $appearanceShape = (
                        $null -ne $script:AppearanceMenu -and
                        $script:AppearanceMenu.Items.Count -eq 2 -and
                        $script:TrayAppearanceItem.DropDownItems.Count -eq 2
                    )
                    $script:RmfGuiCheckPassed = (
                        $script:RmfGuiCheckPassed -and
                        $darkApplied -and $lightApplied -and $appearanceShape
                    )
                } finally {
                    Set-AppearanceMode -Mode $savedAppearanceMode -SkipSave
                }
                $script:RmfRefreshDataProbePassed = (
                    $script:LastSnapshot -and
                    [string]$WindowLabel.Text -ne '读取失败'
                )
                $script:RmfRefreshDataProbeDetails = (
                    'label={0}; source={1}; bridgeFailures={2}' -f
                    [string]$WindowLabel.Text,
                    [string]$SourceText.Text,
                    (Get-RmfEventBridgeFailureCount)
                )
            }
            finally {
                $script:CodexOfficialAccessEnabled = $savedOfficialAccess
                $script:ActiveProvider = $savedProvider
            }
            Set-RefreshBusy -Busy $true
        }
    $window.Dispatcher.BeginInvoke(
        [Windows.Threading.DispatcherPriority]::Background,
        (New-RmfAction -Callback {
            $script:RmfGuiCheckInnerHandler.Invoke(
                $null,
                [EventArgs]::Empty
            )
        })
    ) | Out-Null
}

if ($CheckMultiAccountSimulation) {
    # Only the recorded steps are reported: refresh helpers called along the
    # way may return incidental values, and those are not part of the report.
    $simulation = @(
        Get-MultiAccountSimulation | Where-Object {
            $_ -is [pscustomobject] -and $_.PSObject.Properties['Step']
        }
    )
    $simulation | ConvertTo-Json -Depth 5
    $window.Close()
    $script:RmfStopLoading = $true
    return
}

if ($CheckConfigProfiles) {
    Get-ConfigProfilesDiagnostic | ConvertTo-Json
    $window.Close()
    $script:RmfStopLoading = $true
    return
}

if ($CheckRefreshCoordinator) {
    $savedOfficialAccess = $script:CodexOfficialAccessEnabled
    $savedDemo = [bool]$Demo
    try {
        $script:ActiveProvider = 'Codex'
        $script:CodexOfficialAccessEnabled = $false
        $Demo = $true
        $script:AppContext.Refresh.IsBusy = $false

        $manualCaptureBefore = $script:UsageStateDiagnosticCaptureCount
        $manualStopwatch = [Diagnostics.Stopwatch]::StartNew()
        Invoke-Refresh
        $manualStopwatch.Stop()
        $manualLabel = [string]$WindowLabel.Text
        $manualSource = [string]$SourceText.Text
        $manualRemaining = [int]$script:AppContext.Refresh.RemainingSeconds
        $manualStateCaptured =
            $script:UsageStateDiagnosticCaptureCount -gt $manualCaptureBefore

        $script:AppContext.Refresh.NextAt =
            [DateTimeOffset]::Now.AddSeconds(-1)
        $script:AppContext.Refresh.RemainingSeconds = 0
        $automaticCaptureBefore = $script:UsageStateDiagnosticCaptureCount
        Invoke-RefreshTimerTick
        $automaticLabel = [string]$WindowLabel.Text
        $automaticRemaining =
            [int]$script:AppContext.Refresh.RemainingSeconds
        $automaticText = [string]$AutoRefreshText.Text
        $automaticStateCaptured =
            $script:UsageStateDiagnosticCaptureCount -gt $automaticCaptureBefore

        $script:AppContext.Refresh.NextAt =
            [DateTimeOffset]::Now.AddSeconds(3)
        Invoke-RefreshTimerTick
        $countdownBefore =
            [int]$script:AppContext.Refresh.RemainingSeconds
        Start-Sleep -Milliseconds 1100
        Invoke-RefreshTimerTick
        $countdownAfter =
            [int]$script:AppContext.Refresh.RemainingSeconds

        $savedLastSnapshot = $script:LastSnapshot
        $script:CodexOfficialAccessEnabled = $true
        $officialRefreshKeepsVisibleSnapshot = -not (
            Test-ShouldPresentCodexLocalSnapshot
        )
        $script:LastSnapshot = $null
        $initialOfficialRefreshCanUseLocalPreview =
            Test-ShouldPresentCodexLocalSnapshot
        $initialOfficialLocalPreviewIsDisplayOnly = -not (
            Test-ShouldPersistCodexLocalSnapshot
        )
        $script:LastSnapshot = $savedLastSnapshot

        [pscustomobject]@{
            ManualRefreshSucceeded = (
                $script:LastSnapshot -and
                $manualLabel -ne '读取失败'
            )
            AutomaticRefreshSucceeded = (
                $script:LastSnapshot -and
                $automaticLabel -ne '读取失败'
            )
            ZeroSecondStateRecovered = (
                $automaticRemaining -gt 0 -and
                $automaticText -notlike '0 秒*'
            )
            CountdownAdvanced = $countdownAfter -lt $countdownBefore
            RefreshIntervalSeconds = $script:RefreshIntervalSeconds
            ManualStateCaptured = $manualStateCaptured
            AutomaticStateCaptured = $automaticStateCaptured
            ManualLabel = $manualLabel
            ManualSource = $manualSource
            ManualRemaining = $manualRemaining
            ManualElapsedMs = $manualStopwatch.ElapsedMilliseconds
            AutomaticLabel = $automaticLabel
            AutomaticRemaining = $automaticRemaining
            AutomaticText = $automaticText
            CountdownBefore = $countdownBefore
            CountdownAfter = $countdownAfter
            OfficialRefreshKeepsVisibleSnapshot =
                $officialRefreshKeepsVisibleSnapshot
            InitialOfficialRefreshCanUseLocalPreview =
                $initialOfficialRefreshCanUseLocalPreview
            InitialOfficialLocalPreviewIsDisplayOnly =
                $initialOfficialLocalPreviewIsDisplayOnly
        } | ConvertTo-Json
    }
    finally {
        $Demo = $savedDemo
        $script:CodexOfficialAccessEnabled = $savedOfficialAccess
        $timer.Stop()
        $activationTimer.Stop()
        $window.Close()
    }
    $script:RmfStopLoading = $true
    return
}

$window.Add_Closing((New-RmfEventHandler -Kind Cancel -Callback {
    $closingTimer = [Diagnostics.Stopwatch]::StartNew()
    Write-RuntimeLog -Event 'App.Closing.Begin' -Message '开始关闭应用'
    $script:IsClosing = $true
    if ($script:EdgeRevealTimer) { $script:EdgeRevealTimer.Stop() }
    if ($script:EdgeHideTimer) { $script:EdgeHideTimer.Stop() }
    $timer.Stop()
    $activationTimer.Stop()
    [void](Stop-UsageHistoryRepair)
    if ($script:DeepSeekHttpClient) {
        $script:DeepSeekHttpClient.CancelPendingRequests()
        $script:DeepSeekHttpClient.Dispose()
        $script:DeepSeekHttpClient = $null
    }
    if ($script:UpdateHttpClient) {
        $script:UpdateHttpClient.CancelPendingRequests()
        $script:UpdateHttpClient.Dispose()
        $script:UpdateHttpClient = $null
    }
    if (
        $script:AppContext.Refresh.Codex.RequestTask -or
        $script:AppContext.Refresh.Codex.RetryAfter
    ) {
        Cancel-CodexRefresh
    }
    if ($script:CodexHttpClient) {
        $script:CodexHttpClient.CancelPendingRequests()
        $script:CodexHttpClient.Dispose()
        $script:CodexHttpClient = $null
    }
    if ($script:AppContext.Refresh.DeepSeek.Request) {
        $script:AppContext.Refresh.DeepSeek.Request.Dispose()
        $script:AppContext.Refresh.DeepSeek.Request = $null
    }
    if (
        $script:AppContext.Refresh.Kimi.RequestTask -or
        $script:AppContext.Refresh.Kimi.RetryAfter
    ) {
        Cancel-KimiRefresh
    }
    if ($script:AppContext.Refresh.Kimi.Request) {
        $script:AppContext.Refresh.Kimi.Request.Dispose()
        $script:AppContext.Refresh.Kimi.Request = $null
    }
    if ($script:KimiHttpClient) {
        $script:KimiHttpClient.CancelPendingRequests()
        $script:KimiHttpClient.Dispose()
        $script:KimiHttpClient = $null
    }
    if ($script:LastSnapshot -and [bool]$script:LastSnapshot.Available) {
        try {
            $exitStateTimer = [Diagnostics.Stopwatch]::StartNew()
            [void](Save-UsageStateSnapshot `
                -Snapshot $script:LastSnapshot `
                -Reason 'AppExit')
            $exitStateTimer.Stop()
            Write-RuntimeLog `
                -Level $(if ($exitStateTimer.ElapsedMilliseconds -ge 250) {
                    'Warning'
                } else {
                    'Debug'
                }) `
                -Event 'App.Closing.StateSaved' `
                -Message '退出状态已保存' `
                -ElapsedMilliseconds $exitStateTimer.ElapsedMilliseconds
        }
        catch {
            Write-RuntimeLog `
                -Level 'Error' `
                -Event 'App.Closing.StateSaveFailed' `
                -Message $_.Exception.Message
            Set-RuntimeDiagnosticStatus `
                -Area 'StateHistory' `
                -Status 'Error' `
                -Message $_.Exception.Message
        }
    }
    Save-Settings
    if ($script:TrayNotifyIcon) {
        $script:TrayNotifyIcon.Visible = $false
        $script:TrayNotifyIcon.Dispose()
        $script:TrayNotifyIcon = $null
    }
    if ($script:TrayMenu) {
        $script:TrayMenu.Dispose()
        $script:TrayMenu = $null
    }
    if ($script:TrayAppIcon) {
        $script:TrayAppIcon.Dispose()
        $script:TrayAppIcon = $null
    }
    if ($script:ActivationEvent) {
        $script:ActivationEvent.Dispose()
    }
    if ($script:AppMutex) {
        try { $script:AppMutex.ReleaseMutex() } catch {
            # Releasing is best-effort; ownership may already be gone.
        }
        $script:AppMutex.Dispose()
    }
    $closingTimer.Stop()
    Write-RuntimeLog `
        -Level $(if ($closingTimer.ElapsedMilliseconds -ge 1000) {
            'Warning'
        } else {
            'Info'
        }) `
        -Event 'App.Closing.Completed' `
        -Message '应用关闭清理完成' `
        -ElapsedMilliseconds $closingTimer.ElapsedMilliseconds `
        -Data @{
            EventBridgeFailures = Get-RmfEventBridgeFailureCount
            HistoryUpdateCount = $script:UsageHistoryUpdateCount
            HistoryUpdateLastMs = $script:UsageHistoryUpdateLastMilliseconds
            HistoryUpdateLastError = $script:UsageHistoryUpdateLastError
            PendingHistoryUpdates = $script:PendingUsageHistoryUpdates.Count
        }
    Stop-RmfEventBridge
}))

$embeddedHostOwnsMessageLoop = Get-Variable `
    -Name 'RmfHostOwnsMessageLoop' `
    -ErrorAction SilentlyContinue
if (
    -not $embeddedHostOwnsMessageLoop -or
    -not [bool]$embeddedHostOwnsMessageLoop.Value
) {
    [void]$window.ShowDialog()
}
