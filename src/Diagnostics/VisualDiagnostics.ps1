if ($CaptureVisuals) {
    if ([string]::IsNullOrWhiteSpace($CaptureDirectory)) {
        throw 'CaptureDirectory is required when CaptureVisuals is enabled.'
    }

    function Wait-ForCaptureUi {
        param([int]$Milliseconds)

        $frame = New-Object Windows.Threading.DispatcherFrame
        $captureTimer = New-Object Windows.Threading.DispatcherTimer
        $captureTimer.Interval = [TimeSpan]::FromMilliseconds($Milliseconds)
        $captureTimer.Add_Tick({
            $captureTimer.Stop()
            $frame.Continue = $false
        })
        $captureTimer.Start()
        [Windows.Threading.Dispatcher]::PushFrame($frame)
    }

    function Set-CaptureUsageHistory {
        param(
            $Snapshot,
            [double[]]$Values
        )

        $hoursAgo = @(168, 120, 72, 48, 24, 12, 4, 0)
        $now = [DateTimeOffset]::Now
        $history = New-Object Collections.Generic.List[object]
        for ($index = 0; $index -lt $hoursAgo.Count; $index++) {
            $sampleSnapshot = $Snapshot.PSObject.Copy()
            if ([bool]$sampleSnapshot.HasProgress) {
                $sampleSnapshot.RemainingPercent = $Values[$index]
            }
            if (
                [string]$sampleSnapshot.ProviderId -eq 'DeepSeek' -and
                $sampleSnapshot.PSObject.Properties['TotalBalance']
            ) {
                $sampleSnapshot.TotalBalance = [Math]::Round(
                    120 * ($Values[$index] / 100),
                    2
                )
            }
            foreach ($sample in @(
                ConvertTo-UsageHistorySamples `
                    -Snapshot $sampleSnapshot `
                    -ObservedAt $now.AddHours(-$hoursAgo[$index])
            )) {
                $history.Add($sample)
            }
        }
        $script:UsageHistoryCache = $history.ToArray()

        # Screenshots must not show the empty placeholder, so the spend ledger
        # gets a fixed today/this-month pair as well.
        $captureLocalNow = [DateTimeOffset]::Now
        $captureToday = $captureLocalNow.ToString(
            'yyyy-MM-dd',
            [Globalization.CultureInfo]::InvariantCulture
        )
        $captureMonthStart = $captureLocalNow.ToString(
            'yyyy-MM-01',
            [Globalization.CultureInfo]::InvariantCulture
        )
        $captureLedgerDays = New-Object Collections.Generic.List[object]
        if ($captureMonthStart -ne $captureToday) {
            $captureMonthDay = New-SpendLedgerDay -Date $captureMonthStart
            $captureMonthDay.Spent = 1.78
            $captureLedgerDays.Add($captureMonthDay)
        }
        $captureTodayDay = New-SpendLedgerDay -Date $captureToday
        $captureTodayDay.Spent = 0.58
        $captureLedgerDays.Add($captureTodayDay)
        # The snapshot carries the live profile id, and the ledger is scoped per
        # account, so the stub has to use the same one or the cards stay empty.
        $captureAccountId = if ($Snapshot.PSObject.Properties['AccountId']) {
            [string]$Snapshot.AccountId
        } else { '' }
        $captureLedgerProvider = New-SpendLedgerProvider `
            -ProviderId 'DeepSeek' `
            -Unit 'CNY' `
            -AccountId $captureAccountId
        $captureLedgerProvider.Days = $captureLedgerDays.ToArray()
        $captureLedger = Get-EmptySpendLedger
        $captureLedger.Providers = @($captureLedgerProvider)
        $script:SpendLedgerCache = $captureLedger
        $script:SpendLedgerLoaded = $true
    }

    $captureRoot = [IO.Path]::GetFullPath($CaptureDirectory)
    [void][IO.Directory]::CreateDirectory($captureRoot)
    $window.ShowInTaskbar = $false
    $captureOrigin = Get-RmfDiagnosticWindowOrigin -Margin 12
    $window.Left = $captureOrigin.Left
    $window.Top = $captureOrigin.Top
    $window.ShowActivated = $false
    $window.Show()
    Wait-ForCaptureUi -Milliseconds 80
    Set-RefreshBusy -Busy $false

    $previewSnapshot = Get-DeepSeekDemoSnapshot
    Set-CaptureUsageHistory `
        -Snapshot $previewSnapshot `
        -Values @(96, 93, 90, 86, 82, 78, 74, 72)
    Update-UsageView -Snapshot $previewSnapshot
    Set-ExpandedState -Expanded $false -Immediate

    $captureFiles = [ordered]@{}
    foreach ($state in @(
        [pscustomobject]@{ Name = 'compact-high'; Percent = 82 },
        [pscustomobject]@{ Name = 'compact-mid'; Percent = 50 },
        [pscustomobject]@{ Name = 'compact-low'; Percent = 18 }
    )) {
        $RemainingValue.Text = [string]$state.Percent
        $CompactPrefix.Text = ''
        $CompactSuffix.Text = '%'
        Set-Progress -Percent $state.Percent
        Wait-ForCaptureUi -Milliseconds 40
        $capturePath = Join-Path $captureRoot ($state.Name + '.png')
        Save-VisualPng -Element $window -Path $capturePath
        $captureFiles[$state.Name] = $capturePath
    }

    $script:EdgeDockSide = 'Left'
    $window.Top = $captureOrigin.Top
    Set-Progress -Percent 82
    Set-EdgeDockReveal -Revealed $false -Immediate
    Wait-ForCaptureUi -Milliseconds 40
    $edgeLeftPath = Join-Path $captureRoot 'edge-energy-left.png'
    Save-VisualPng -Element $window -Path $edgeLeftPath
    $captureFiles['edge-energy-left'] = $edgeLeftPath
    $script:EdgeDockSide = 'Right'
    Set-EdgeDockReveal -Revealed $false -Immediate
    Wait-ForCaptureUi -Milliseconds 40
    $edgeRightPath = Join-Path $captureRoot 'edge-energy-right.png'
    Save-VisualPng -Element $window -Path $edgeRightPath
    $captureFiles['edge-energy-right'] = $edgeRightPath
    Clear-EdgeDock
    $window.Left = $captureOrigin.Left

    $balancePreviewSnapshot = Get-DeepSeekDemoSnapshot
    $balancePreviewSnapshot.HasProgress = $false
    $balancePreviewSnapshot.WindowLabel = '余额'
    Update-UsageView -Snapshot $balancePreviewSnapshot
    Set-ExpandedState -Expanded $false -Immediate
    Wait-ForCaptureUi -Milliseconds 40
    $compactBalancePath = Join-Path $captureRoot 'compact-balance.png'
    Save-VisualPng -Element $window -Path $compactBalancePath
    $captureFiles['compact-balance'] = $compactBalancePath

    Set-CaptureUsageHistory `
        -Snapshot $previewSnapshot `
        -Values @(96, 93, 90, 86, 82, 78, 74, 72)
    Update-UsageView -Snapshot $previewSnapshot
    Set-ExpandedState -Expanded $true -Immediate
    Wait-ForCaptureUi -Milliseconds 60
    $expandedPath = Join-Path $captureRoot 'expanded-high.png'
    Save-VisualPng -Element $window -Path $expandedPath
    $captureFiles['expanded-high'] = $expandedPath

    $RemainingValue.Text = '18'
    $PrimaryMetricValue.Text = '82%'
    $PrimaryMetricHint.Text = '剩余 18%'
    Set-Progress -Percent 18
    Wait-ForCaptureUi -Milliseconds 40
    $expandedLowPath = Join-Path $captureRoot 'expanded-low.png'
    Save-VisualPng -Element $window -Path $expandedLowPath
    $captureFiles['expanded-low'] = $expandedLowPath

    $codexPreviewSnapshot = [pscustomobject]@{
        ProviderId = 'Codex'
        Available = $true
        HasProgress = $true
        RemainingPercent = 68
        WindowLabel = '5 小时余量'
        ResetDate = '8月26日 16:20'
        ResetCountdown = '3 小时 8 分钟后'
        FiveHourAvailable = $true
        FiveHourUsedPercent = 32
        FiveHourRemainingPercent = 68
        FiveHourResetDate = '8月26日 16:20'
        FiveHourResetCountdown = '3 小时 8 分钟后'
        FiveHourResetAt = [DateTimeOffset]::Now.AddHours(3)
        WeeklyAvailable = $true
        WeeklyUsedPercent = 9
        WeeklyRemainingPercent = 91
        WeeklyResetDate = '9月1日 22:25'
        WeeklyResetCountdown = '6 天 9 小时后'
        WeeklyResetAt = [DateTimeOffset]::Now.AddDays(6)
        ResetCount = '状态正常'
        PlanType = 'plus'
        Plan = 'Plus'
        PrimaryQuotaPeriod = 'FiveHour'
        AccountName = '本地 Codex'
        AccountEmail = '本机账户信息'
        TodayTokens = 382640
        TodayInputTokens = 301280
        TodayOutputTokens = 81360
        TodayCachedTokens = 245800
        TodayCacheHitPercent = 64.2
        SampledAt = Get-Date
        ResetAt = [DateTimeOffset]::Now.AddHours(3)
        Status = '额度充足'
        Source = 'Codex 本地会话快照'
    }
    Set-CaptureUsageHistory `
        -Snapshot $codexPreviewSnapshot `
        -Values @(91, 88, 85, 82, 78, 74, 71, 68)
    Update-UsageView -Snapshot $codexPreviewSnapshot

    Clear-EdgeDock
    $window.Left = $captureOrigin.Left
    $window.Top = $captureOrigin.Top
    Set-ExpandedState -Expanded $false -Immediate
    Wait-ForCaptureUi -Milliseconds 40
    $codexPlusCompactPath = Join-Path $captureRoot 'codex-plus-compact.png'
    Save-VisualPng -Element $window -Path $codexPlusCompactPath
    $captureFiles['codex-plus-compact'] = $codexPlusCompactPath

    $codexUnknownSnapshot = $codexPreviewSnapshot.PSObject.Copy()
    $codexUnknownSnapshot.HasProgress = $false
    $codexUnknownSnapshot.RemainingPercent = 0
    $codexUnknownSnapshot.WindowLabel = '5 小时余量未知'
    $codexUnknownSnapshot.ResetDate = '暂无'
    $codexUnknownSnapshot.ResetCountdown = '等待 5 小时额度数据'
    $codexUnknownSnapshot.ResetAt = $null
    $codexUnknownSnapshot.FiveHourAvailable = $false
    $codexUnknownSnapshot.FiveHourUsedPercent = 0
    $codexUnknownSnapshot.FiveHourRemainingPercent = 0
    $codexUnknownSnapshot.FiveHourResetDate = '暂无'
    $codexUnknownSnapshot.FiveHourResetCountdown = '等待 5 小时额度数据'
    $codexUnknownSnapshot.FiveHourResetAt = $null
    Update-UsageView -Snapshot $codexUnknownSnapshot -DisplayOnly
    Set-ExpandedState -Expanded $false -Immediate
    Wait-ForCaptureUi -Milliseconds 40
    $codexUnknownCompactPath = Join-Path $captureRoot 'codex-compact-unknown.png'
    Save-VisualPng -Element $window -Path $codexUnknownCompactPath
    $captureFiles['codex-compact-unknown'] = $codexUnknownCompactPath
    Update-UsageView -Snapshot $codexPreviewSnapshot

    $script:EdgeDockSide = 'Right'
    Set-EdgeDockReveal -Revealed $false -Immediate
    Wait-ForCaptureUi -Milliseconds 40
    $codexPlusEdgePath = Join-Path $captureRoot 'codex-plus-edge.png'
    Save-VisualPng -Element $window -Path $codexPlusEdgePath
    $captureFiles['codex-plus-edge'] = $codexPlusEdgePath

    Clear-EdgeDock
    $window.Left = $captureOrigin.Left
    $window.Top = $captureOrigin.Top
    Set-ExpandedState -Expanded $true -Immediate
    Wait-ForCaptureUi -Milliseconds 40
    if ([Math]::Abs($window.ActualHeight - 522) -gt 0.01) {
        throw "Plus detail height should fit its content at 522, got $($window.ActualHeight)."
    }
    $codexQuotaLayoutReady = (
        [string]$CodexQuotaPanel.Visibility -eq 'Visible' -and
        [string]$ProviderMetricPanel.Visibility -eq 'Collapsed' -and
        [Math]::Abs($QuotaMetricRow.Height.Value - 96) -lt 0.01 -and
        [string]$FiveHourQuotaBand.Visibility -eq 'Visible' -and
        [string]$QuotaDivider.Visibility -eq 'Visible' -and
        [string]$MonthlyQuotaBand.Visibility -eq 'Visible' -and
        [string]$KimiWeeklyQuotaBand.Visibility -eq 'Collapsed' -and
        [string]$MonthlyQuotaBand.VerticalAlignment -eq 'Stretch' -and
        [double]::IsNaN($MonthlyQuotaBand.Height) -and
        [string]$MonthlyUsedValue.Visibility -eq 'Collapsed' -and
        [Windows.Automation.AutomationProperties]::GetName(
            $MonthlyQuotaBand
        ) -match '每周额度，剩余 91%，已用 9%' -and
        $FiveHourUsedValue.Text -eq '32%' -and
        $FiveHourRemainingValue.Text -eq '68%' -and
        $MonthlyUsedValue.Text -eq '9%' -and
        $MonthlyRemainingValue.Text -eq '91%' -and
        $RemainingValue.Text -eq '68' -and
        $WindowLabel.Text -eq '5 小时余量' -and
        $UsageTrendTitle.Text -eq '5 小时额度趋势' -and
        [Math]::Abs($UltraRemainingProgressRow.Height.Value - 68) -lt 0.01
    )
    $expandedCodexPath = Join-Path $captureRoot 'codex-plus-details.png'
    Save-VisualPng -Element $window -Path $expandedCodexPath
    $captureFiles['codex-plus-details'] = $expandedCodexPath

    $codexProPreviewSnapshot = $codexPreviewSnapshot.PSObject.Copy()
    $codexProPreviewSnapshot.HasProgress = $true
    $codexProPreviewSnapshot.RemainingPercent = 91
    $codexProPreviewSnapshot.WindowLabel = '每周余量'
    $codexProPreviewSnapshot.ResetDate = $codexProPreviewSnapshot.WeeklyResetDate
    $codexProPreviewSnapshot.ResetCountdown = `
        $codexProPreviewSnapshot.WeeklyResetCountdown
    $codexProPreviewSnapshot.ResetAt = $codexProPreviewSnapshot.WeeklyResetAt
    $codexProPreviewSnapshot.FiveHourAvailable = $false
    $codexProPreviewSnapshot.PlanType = 'pro'
    $codexProPreviewSnapshot.Plan = 'Pro'
    $codexProPreviewSnapshot.PrimaryQuotaPeriod = 'Weekly'
    Set-CaptureUsageHistory `
        -Snapshot $codexProPreviewSnapshot `
        -Values @(99, 98, 97, 95, 94, 93, 92, 91)
    Update-UsageView -Snapshot $codexProPreviewSnapshot

    Clear-EdgeDock
    $window.Left = $captureOrigin.Left
    $window.Top = $captureOrigin.Top
    Set-ExpandedState -Expanded $false -Immediate
    Wait-ForCaptureUi -Milliseconds 40
    $codexProCompactPath = Join-Path $captureRoot 'codex-pro-compact.png'
    Save-VisualPng -Element $window -Path $codexProCompactPath
    $captureFiles['codex-pro-compact'] = $codexProCompactPath

    $script:EdgeDockSide = 'Right'
    Set-EdgeDockReveal -Revealed $false -Immediate
    Wait-ForCaptureUi -Milliseconds 40
    $codexProEdgePath = Join-Path $captureRoot 'codex-pro-edge.png'
    Save-VisualPng -Element $window -Path $codexProEdgePath
    $captureFiles['codex-pro-edge'] = $codexProEdgePath

    Clear-EdgeDock
    $window.Left = $captureOrigin.Left
    $window.Top = $captureOrigin.Top
    Set-ExpandedState -Expanded $true -Immediate
    Wait-ForCaptureUi -Milliseconds 40
    if ([Math]::Abs($window.ActualHeight - 474) -gt 0.01) {
        throw "Pro detail height should fit its content at 474, got $($window.ActualHeight)."
    }
    $expandedCodexProPath = Join-Path $captureRoot 'codex-pro-details.png'
    Save-VisualPng -Element $window -Path $expandedCodexProPath
    $captureFiles['codex-pro-details'] = $expandedCodexProPath

    # A depleted weekly window with a freshly refilled five-hour window: the
    # headline has to show 0% / weekly, and the edge rail has to be all grey.
    Clear-EdgeDock
    $weeklyDepletedCaptureSnapshot = $codexPreviewSnapshot.PSObject.Copy()
    $weeklyDepletedCaptureSnapshot.RemainingPercent = 100
    $weeklyDepletedCaptureSnapshot.FiveHourAvailable = $true
    $weeklyDepletedCaptureSnapshot.FiveHourUsedPercent = 0
    $weeklyDepletedCaptureSnapshot.FiveHourRemainingPercent = 100
    $weeklyDepletedCaptureSnapshot.FiveHourResetCountdown = '5 小时后'
    $weeklyDepletedCaptureSnapshot.WeeklyUsedPercent = 100
    $weeklyDepletedCaptureSnapshot.WeeklyRemainingPercent = 0
    $weeklyDepletedCaptureSnapshot.WeeklyResetCountdown = '6 天 9 小时后'
    Set-CaptureUsageHistory `
        -Snapshot $weeklyDepletedCaptureSnapshot `
        -Values @(80, 62, 48, 35, 24, 15, 8, 0)
    Update-UsageView -Snapshot $weeklyDepletedCaptureSnapshot
    $window.Left = $captureOrigin.Left
    $window.Top = $captureOrigin.Top
    Set-ExpandedState -Expanded $false -Immediate
    Wait-ForCaptureUi -Milliseconds 40
    $weeklyDepletedCompactPath = Join-Path $captureRoot `
        'codex-weekly-depleted-compact.png'
    Save-VisualPng -Element $window -Path $weeklyDepletedCompactPath
    $captureFiles['codex-weekly-depleted-compact'] = $weeklyDepletedCompactPath

    $script:EdgeDockSide = 'Right'
    Set-EdgeDockReveal -Revealed $false -Immediate
    Wait-ForCaptureUi -Milliseconds 40
    $weeklyDepletedEdgePath = Join-Path $captureRoot `
        'codex-weekly-depleted-edge.png'
    Save-VisualPng -Element $window -Path $weeklyDepletedEdgePath
    $captureFiles['codex-weekly-depleted-edge'] = $weeklyDepletedEdgePath

    Clear-EdgeDock
    $window.Left = $captureOrigin.Left
    $window.Top = $captureOrigin.Top
    $kimiCaptureSnapshot = Get-KimiDemoSnapshot
    $kimiCaptureSnapshot.AccountName = 'Kimi Code · 备用配置（未加密 API）'
    $kimiCaptureSnapshot.AccountEmail = `
        '密钥 ••••a1b2 · https://api.kimi.com/coding/v1'
    Set-CaptureUsageHistory `
        -Snapshot $kimiCaptureSnapshot `
        -Values @(74, 71, 69, 66, 63, 61, 59, 57)
    Update-UsageView -Snapshot $kimiCaptureSnapshot
    Set-ExpandedState -Expanded $true -Immediate
    Wait-ForCaptureUi -Milliseconds 60
    $kimiDetailsPath = Join-Path $captureRoot 'kimi-details.png'
    Save-VisualPng -Element $window -Path $kimiDetailsPath
    $captureFiles['kimi-details'] = $kimiDetailsPath

    Clear-EdgeDock
    $window.Close()
    [pscustomobject]$captureFiles | ConvertTo-Json
    $script:RmfStopLoading = $true
    return
}

if ($CheckTransitions) {
    function Wait-ForUi {
        param([int]$Milliseconds)

        $frame = New-Object Windows.Threading.DispatcherFrame
        $transitionTimer = New-Object Windows.Threading.DispatcherTimer
        $transitionTimer.Interval = [TimeSpan]::FromMilliseconds($Milliseconds)
        $transitionTimer.Add_Tick({
            $transitionTimer.Stop()
            $frame.Continue = $false
        })
        $transitionTimer.Start()
        [Windows.Threading.Dispatcher]::PushFrame($frame)
    }

    $singleInstanceScoped = (
        $script:SingleInstanceObjectNames.Mutex.EndsWith(
            '.' + $script:SingleInstanceObjectNames.Scope,
            [StringComparison]::Ordinal
        ) -and
        $script:SingleInstanceObjectNames.ActivationEvent.EndsWith(
            '.' + $script:SingleInstanceObjectNames.Scope,
            [StringComparison]::Ordinal
        ) -and
        $script:SingleInstanceObjectNames.Mutex -ne
            'Local\RemainingMarginFloat.Singleton' -and
        $script:SingleInstanceObjectNames.ActivationEvent -ne
            'Local\RemainingMarginFloat.Activate'
    )
    if (-not $singleInstanceScoped) {
        throw 'Single-instance objects are not scoped to the current Windows user.'
    }

    $window.Opacity = 0
    $window.Left = 1812
    $window.Top = 980
    $window.Show()
    Wait-ForUi -Milliseconds 50
    [void]$window.Activate()
    $deactivationProbe = New-Object Windows.Window
    $deactivationProbe.Width = 1
    $deactivationProbe.Height = 1
    $deactivationProbe.Left = -10000
    $deactivationProbe.Top = -10000
    $deactivationProbe.ShowInTaskbar = $false
    $deactivationProbe.WindowStyle = [Windows.WindowStyle]::None
    $deactivationProbe.Topmost = $true
    try {
        $deactivationProbe.Show()
        [void]$deactivationProbe.Activate()
        Wait-ForUi -Milliseconds 50
    }
    finally {
        $deactivationProbe.Close()
    }
    [void]$window.Activate()
    Wait-ForUi -Milliseconds 50
    if (-not $script:DeactivationCallbackObserved) {
        throw 'Window deactivation callback was not observed.'
    }
    $script:ReentrantCallbackObserved = $false
    $script:ReentrantInnerHandler = New-RmfEventHandler `
        -Kind Event `
        -Callback {
            $script:ReentrantCallbackObserved = $true
        }
    $reentrantOuterHandler = New-RmfEventHandler `
        -Kind Event `
        -Callback {
            $script:ReentrantInnerHandler.Invoke(
                $null,
                [EventArgs]::Empty
            )
        }
    $reentrantOuterHandler.Invoke($null, [EventArgs]::Empty)
    Wait-ForUi -Milliseconds 50
    if (-not $script:ReentrantCallbackObserved) {
        throw 'Reentrant event callback was not observed.'
    }
    $script:ReentrantInnerHandler = $null
    $extendedStyle = Get-WindowExtendedStyle
    $taskViewHidden = (
        ($extendedStyle -band 0x00000080) -ne 0 -and
        ($extendedStyle -band 0x00040000) -eq 0
    )
    $testTrayIcon = New-TrayAppIcon
    $trayIconWidth = $testTrayIcon.Width
    $trayIconHeight = $testTrayIcon.Height
    $testTrayIcon.Dispose()
    Set-Progress -Percent 140
    $upperClampedRemaining = $RemainingProgressColumn.Width.Value
    $upperClampedUsed = $UsedProgressColumn.Width.Value
    Set-Progress -Percent -20
    $lowerClampedRemaining = $RemainingProgressColumn.Width.Value
    $lowerClampedUsed = $UsedProgressColumn.Width.Value
    Set-Progress -Percent 72.4
    $fractionalProgressRemaining = $RemainingProgressColumn.Width.Value
    $fractionalProgressUsed = $UsedProgressColumn.Width.Value
    $fractionalBlend = Get-BlendedColor `
        -From '#000000' `
        -To '#FFFFFF' `
        -Amount 0.5
    $script:ActiveProvider = 'Codex'
    Sync-ProviderMenuState
    $codexSettingsVisibility = [string]$script:ConfigProfileMenuItem.Visibility
    $codexProfileHeader = [string]$script:ConfigProfileMenuItem.Header
    $codexWslVisibility = [string]$script:KimiWslMenuItem.Visibility
    $script:ActiveProvider = 'DeepSeek'
    Sync-ProviderMenuState
    $deepSeekSettingsVisibility = [string]$script:ConfigProfileMenuItem.Visibility
    $deepSeekProfileHeader = [string]$script:ConfigProfileMenuItem.Header
    $deepSeekWslVisibility = [string]$script:KimiWslMenuItem.Visibility
    $script:ActiveProvider = 'Kimi'
    Sync-ProviderMenuState
    $kimiSettingsVisibility = [string]$script:ConfigProfileMenuItem.Visibility
    $kimiProfileHeader = [string]$script:ConfigProfileMenuItem.Header
    $kimiCodexAccessVisibility = [string]$script:CodexOfficialAccessMenuItem.Visibility
    $kimiWslVisibility = [string]$script:KimiWslMenuItem.Visibility
    $kimiSourceChecked = [bool]$script:KimiSourceMenuItem.IsChecked
    $script:ActiveProvider = 'DeepSeek'
    Sync-ProviderMenuState
    $diagnosticNow = [DateTimeOffset]::Now
    $script:UsageHistoryCache = @(
        foreach ($item in @(
            @{ Hours = 21; Percent = 91; Balance = 109.2 },
            @{ Hours = 15; Percent = 86; Balance = 103.2 },
            @{ Hours = 9; Percent = 80; Balance = 96.0 },
            @{ Hours = 4; Percent = 76; Balance = 91.2 },
            @{ Hours = 1; Percent = 73; Balance = 87.6 }
        )) {
            foreach ($metric in @(
                @{ Type = 'Percent'; Value = $item.Percent; Unit = '%' },
                @{ Type = 'Balance'; Value = $item.Balance; Unit = 'CNY' }
            )) {
                [pscustomobject]@{
                    Version = 2
                    ProviderId = 'DeepSeek'
                    AccountId = ''
                    ObservedAtUtc = $diagnosticNow.AddHours(-$item.Hours)
                    LocalDate = $diagnosticNow.AddHours(-$item.Hours).ToString('yyyy-MM-dd')
                    TimeZoneId = [TimeZoneInfo]::Local.Id
                    UtcOffsetMinutes = 0
                    MetricType = $metric.Type
                    RemainingValue = $metric.Value
                    Unit = $metric.Unit
                    ResetAtUtc = ''
                }
            }
        }
    )
    $deepSeekCheckSnapshot = Get-DeepSeekDemoSnapshot
    # Deterministic spend ledger stub: today's and this month's spend are read
    # from it, so the two cards render known values. The baseline mirrors the
    # demo snapshot balance, which keeps any ledger update a no-op.
    $ledgerStubNow = [DateTimeOffset]::Now
    $ledgerStubToday = $ledgerStubNow.ToString(
        'yyyy-MM-dd',
        [Globalization.CultureInfo]::InvariantCulture
    )
    $ledgerStubMonthStart = $ledgerStubNow.ToString(
        'yyyy-MM-01',
        [Globalization.CultureInfo]::InvariantCulture
    )
    $ledgerStubDays = New-Object Collections.Generic.List[object]
    if ($ledgerStubMonthStart -ne $ledgerStubToday) {
        $ledgerStubMonthDay = New-SpendLedgerDay -Date $ledgerStubMonthStart
        $ledgerStubMonthDay.Spent = 1.78
        $ledgerStubDays.Add($ledgerStubMonthDay)
    }
    $ledgerStubTodayDay = New-SpendLedgerDay -Date $ledgerStubToday
    $ledgerStubTodayDay.Spent = 0.58
    $ledgerStubDays.Add($ledgerStubTodayDay)
    # The snapshot carries the live profile id, and the ledger is scoped per
    # account, so the stub has to use the same one or the cards stay empty.
    $ledgerStubAccountId = if (
        $deepSeekCheckSnapshot.PSObject.Properties['AccountId']
    ) {
        [string]$deepSeekCheckSnapshot.AccountId
    } else { '' }
    $ledgerStubProvider = New-SpendLedgerProvider `
        -ProviderId 'DeepSeek' `
        -Unit 'CNY' `
        -AccountId $ledgerStubAccountId
    $ledgerStubProvider.Days = $ledgerStubDays.ToArray()
    $ledgerStubProvider.LastBalance = [double]$deepSeekCheckSnapshot.TotalBalance
    $ledgerStub = Get-EmptySpendLedger
    $ledgerStub.Providers = @($ledgerStubProvider)
    $script:SpendLedgerCache = $ledgerStub
    $script:SpendLedgerLoaded = $true

    Update-UsageView -Snapshot $deepSeekCheckSnapshot
    $deepSeekCompactValue = $RemainingValue.Text
    $deepSeekCompactSuffix = $CompactSuffix.Text
    $deepSeekLabel = $WindowLabel.Text
    $deepSeekTodaySpendText = $PrimaryMetricValue.Text
    $deepSeekTodaySpendHint = $PrimaryMetricHint.Text
    $deepSeekMetricTitle = $MetricOneTitle.Text
    $deepSeekMonthSpendText = $TodayTokens.Text
    $deepSeekMonthSpendHint = $MetricTwoHint.Text
    $deepSeekTodayTokenValue = $LastTurnTokens.Text
    $deepSeekMonthlyTokenValue = $CacheHit.Text
    $deepSeekProgressRemaining = $RemainingProgressColumn.Width.Value
    $deepSeekProgressUsed = $UsedProgressColumn.Width.Value
    $deepSeekCheckSnapshot.HasProgress = $false
    $deepSeekCheckSnapshot.WindowLabel = '余额'
    Update-UsageView -Snapshot $deepSeekCheckSnapshot
    $deepSeekBalanceCompactValue = $RemainingValue.Text
    $deepSeekBalanceCompactSuffix = $CompactSuffix.Text
    $deepSeekBalanceCompactLabel = $WindowLabel.Text
    $deepSeekNoBudgetProgressRemaining = $RemainingProgressColumn.Width.Value
    $deepSeekNoBudgetProgressUsed = $UsedProgressColumn.Width.Value
    $metricValueFontFamilies = @(
        $PrimaryMetricValue.FontFamily.Source
        $TodayTokens.FontFamily.Source
        $LastTurnTokens.FontFamily.Source
        $CacheHit.FontFamily.Source
    )
    $metricValueFontSizes = @(
        $PrimaryMetricValue.FontSize
        $TodayTokens.FontSize
        $LastTurnTokens.FontSize
        $CacheHit.FontSize
    )
    $metricValueFontWeights = @(
        $PrimaryMetricValue.FontWeight.ToString()
        $TodayTokens.FontWeight.ToString()
        $LastTurnTokens.FontWeight.ToString()
        $CacheHit.FontWeight.ToString()
    )
    $trend5HPointCount = $Trend5HLine.Points.Count
    $trend7PointCount = $Trend7Line.Points.Count
    $trend5HMetaTextValue = $Trend5HMetaText.Text
    $trend7MetaTextValue = $Trend7MetaText.Text
    $rapidDropStatusTextValue = $RapidDropText.Text

    $timeAxisSamples = @(
        [pscustomobject]@{
            ObservedAtUtc = $diagnosticNow.AddHours(-2)
            RemainingValue = 90
            MetricType = 'Percent'
        },
        [pscustomobject]@{
            ObservedAtUtc = $diagnosticNow.AddHours(-1)
            RemainingValue = 80
            MetricType = 'Percent'
        },
        [pscustomobject]@{
            ObservedAtUtc = $diagnosticNow
            RemainingValue = 70
            MetricType = 'Percent'
        }
    )
    Set-TrendChart `
        -Canvas $Trend5HCanvas `
        -Polyline $Trend5HLine `
        -Area $Trend5HArea `
        -StartMarker $Trend5HStartMarker `
        -EndMarker $Trend5HEndMarker `
        -Samples $timeAxisSamples `
        -AxisStartUtc $diagnosticNow.AddHours(-2) `
        -AxisEndUtc $diagnosticNow `
        -Hours 5 `
        -Now $diagnosticNow
    $timeAxisWidth = if ($Trend5HCanvas.ActualWidth -gt 10) {
        [double]$Trend5HCanvas.ActualWidth
    } else { [double]$Trend5HCanvas.Width }
    $trendTimeAxisAligned = (
        $Trend5HLine.Points.Count -eq 3 -and
        [Math]::Abs([double]$Trend5HLine.Points[0].X) -lt 0.1 -and
        [Math]::Abs(
            [double]$Trend5HLine.Points[1].X - ($timeAxisWidth * 0.5)
        ) -lt 0.5 -and
        [Math]::Abs(
            [double]$Trend5HLine.Points[2].X - $timeAxisWidth
        ) -lt 0.5
    )

    $resetUiSamples = @(
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow.AddHours(-3); MetricType = 'Percent'; RemainingValue = 37; Unit = '%'; ResetAtUtc = '' },
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow.AddHours(-2); MetricType = 'Percent'; RemainingValue = 36; Unit = '%'; ResetAtUtc = '' },
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow.AddHours(-1); MetricType = 'Percent'; RemainingValue = 98; Unit = '%'; ResetAtUtc = '' },
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow; MetricType = 'Percent'; RemainingValue = 97; Unit = '%'; ResetAtUtc = '' }
    )
    $resetUiInsights = Measure-UsageInsights `
        -Samples $resetUiSamples `
        -CurrentSample $resetUiSamples[-1] `
        -PreviousSample $resetUiSamples[-2] `
        -Now $diagnosticNow
    Update-UsageInsightView -Insights $resetUiInsights
    $resetTrendUiStartsAccumulating = (
        $Trend5HText.Text -eq (([string][char]0x2193) + ' 1pp') -and
        $Trend7Text.Text -eq (([string][char]0x2193) + ' 1pp') -and
        $Trend5HMetaText.Text -match '^4 .*98.*97' -and
        $Trend7MetaText.Text -match '^4 .*98.*97' -and
        $Trend5HText.Text -notmatch ([string][char]0x2191) -and
        $Trend7Text.Text -notmatch ([string][char]0x2191) -and
        $Trend5HLine.Points.Count -gt 2 -and
        $Trend7Line.Points.Count -gt $resetUiSamples.Count -and
        @($Trend5HCanvas.Children | Where-Object {
            [string]$_.Tag -eq 'UsageTrendDynamicLine'
        }).Count -eq 1 -and
        @($Trend7Canvas.Children | Where-Object {
            [string]$_.Tag -eq 'UsageTrendDynamicLine'
        }).Count -eq 0
    )

    $multipleResetUiSamples = @(
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow.AddHours(-5); MetricType = 'Percent'; RemainingValue = 30; Unit = '%'; ResetAtUtc = '' },
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow.AddHours(-4); MetricType = 'Percent'; RemainingValue = 29; Unit = '%'; ResetAtUtc = '' },
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow.AddHours(-3); MetricType = 'Percent'; RemainingValue = 70; Unit = '%'; ResetAtUtc = '' },
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow.AddHours(-2); MetricType = 'Percent'; RemainingValue = 69; Unit = '%'; ResetAtUtc = '' },
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow.AddHours(-1); MetricType = 'Percent'; RemainingValue = 90; Unit = '%'; ResetAtUtc = '' },
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow; MetricType = 'Percent'; RemainingValue = 89; Unit = '%'; ResetAtUtc = '' }
    )
    $multipleResetUiInsights = Measure-UsageInsights `
        -Samples $multipleResetUiSamples `
        -CurrentSample $multipleResetUiSamples[-1] `
        -PreviousSample $multipleResetUiSamples[-2] `
        -Now $diagnosticNow
    Update-UsageInsightView -Insights $multipleResetUiInsights
    $multipleResetTrendSegmentsRendered = (
        $Trend5HLine.Points.Count -gt 2 -and
        $Trend7Line.Points.Count -gt $multipleResetUiSamples.Count -and
        @($Trend5HCanvas.Children | Where-Object {
            [string]$_.Tag -eq 'UsageTrendDynamicLine'
        }).Count -eq 2 -and
        @($Trend7Canvas.Children | Where-Object {
            [string]$_.Tag -eq 'UsageTrendDynamicLine'
        }).Count -eq 0 -and
        @($Trend5HCanvas.Children | Where-Object {
            [string]$_.Tag -eq 'UsageTrendDynamicArea'
        }).Count -eq 2 -and
        @($Trend7Canvas.Children | Where-Object {
            [string]$_.Tag -eq 'UsageTrendDynamicArea'
        }).Count -eq 0
    )
    if (-not $multipleResetTrendSegmentsRendered) {
        throw '5-hour resets were not segmented or the 7-day trend was not connected smoothly.'
    }

    $singlePointSegmentSamples = @(
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow.AddMinutes(-20); MetricType = 'Percent'; RemainingValue = 36; Unit = '%'; ResetAtUtc = '' },
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow.AddMinutes(-2); MetricType = 'Percent'; RemainingValue = 35; Unit = '%'; ResetAtUtc = '' },
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow; MetricType = 'Percent'; RemainingValue = 90; Unit = '%'; ResetAtUtc = '' }
    )
    $singlePointSegmentInsights = Measure-UsageInsights `
        -Samples $singlePointSegmentSamples `
        -CurrentSample $singlePointSegmentSamples[-1] `
        -PreviousSample $singlePointSegmentSamples[-2] `
        -Now $diagnosticNow
    Update-UsageInsightView -Insights $singlePointSegmentInsights
    $singlePointSegmentRendered = (
        $Trend5HLine.Points.Count -gt 2 -and
        @($Trend5HCanvas.Children | Where-Object {
            [string]$_.Tag -eq 'UsageTrendDynamicLine'
        }).Count -eq 1 -and
        $Trend7Line.Points.Count -gt $singlePointSegmentSamples.Count -and
        @($Trend7Canvas.Children | Where-Object {
            [string]$_.Tag -eq 'UsageTrendDynamicLine'
        }).Count -eq 0 -and
        $Trend5HMetaText.Text -eq '等待更多样本' -and
        $Trend7MetaText.Text -eq '等待更多样本'
    )
    if (-not $singlePointSegmentRendered) {
        throw 'A reset segment with exactly one sample was not rendered.'
    }

    $gapResetUiSamples = @(
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow.AddHours(-3); MetricType = 'Percent'; RemainingValue = 30; Unit = '%'; ResetAtUtc = '' },
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow; MetricType = 'Percent'; RemainingValue = 95; Unit = '%'; ResetAtUtc = '' }
    )
    $gapResetUiInsights = Measure-UsageInsights `
        -Samples $gapResetUiSamples `
        -CurrentSample $gapResetUiSamples[-1] `
        -PreviousSample $gapResetUiSamples[-2] `
        -Now $diagnosticNow
    Update-UsageInsightView -Insights $gapResetUiInsights
    $gapResetTrendRestartedAtCurrent = (
        $Trend5HLine.Points.Count -gt 2 -and
        @($Trend5HCanvas.Children | Where-Object {
            [string]$_.Tag -eq 'UsageTrendDynamicLine'
        }).Count -eq 0 -and
        [Math]::Abs([double]$Trend5HLine.Points[0].X) -lt 0.1 -and
        [Math]::Abs(
            [double]$Trend5HLine.Points[$Trend5HLine.Points.Count - 1].X -
            $timeAxisWidth
        ) -lt 0.5 -and
        [Math]::Abs(
            [double]$Trend5HLine.Points[0].Y -
            [double]$Trend5HLine.Points[$Trend5HLine.Points.Count - 1].Y
        ) -lt 0.001 -and
        $Trend5HMetaText.Text -match '^1 .*95.*95'
    )
    if (-not $gapResetTrendRestartedAtCurrent) {
        throw 'Gap reset trend did not restart at the current value.'
    }

    $staleAnchorSamples = @(
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow.AddHours(-9); MetricType = 'Percent'; RemainingValue = 64; Unit = '%'; ResetAtUtc = '' },
        [pscustomobject]@{ Version = 2; AccountId = ''; ProviderId = 'Codex'; ObservedAtUtc = $diagnosticNow.AddHours(-7); MetricType = 'Percent'; RemainingValue = 62; Unit = '%'; ResetAtUtc = '' }
    )
    $staleAnchorInsights = Measure-UsageInsights `
        -Samples $staleAnchorSamples `
        -CurrentSample $staleAnchorSamples[-1] `
        -PreviousSample $staleAnchorSamples[0] `
        -Now $diagnosticNow
    Update-UsageInsightView -Insights $staleAnchorInsights
    $staleAnchorRendered = (
        $Trend5HLine.Points.Count -gt 2 -and
        [Math]::Abs([double]$Trend5HLine.Points[0].X) -lt 0.1 -and
        [Math]::Abs(
            [double]$Trend5HLine.Points[$Trend5HLine.Points.Count - 1].X -
                $timeAxisWidth
        ) -lt 0.5 -and
        $Trend5HMetaText.Text -match '^0 .*62.*62' -and
        $Trend5HText.Text -eq ([string][char]0x2014 + ' 持平') -and
        [string]$Trend5HEndMarker.Visibility -eq 'Visible' -and
        @($Trend5HCanvas.Children | Where-Object {
            [string]$_.Tag -eq 'UsageTrendDynamicLine'
        }).Count -eq 0
    )
    if (-not $staleAnchorRendered) {
        throw 'A stale anchor sample was not stretched across the 5-hour trend.'
    }

    Update-UsageInsightView -Insights $null
    $dynamicTrendVisualsCleared = (
        $Trend5HLine.Points.Count -eq 0 -and
        $Trend7Line.Points.Count -eq 0 -and
        $Trend5HArea.Points.Count -eq 0 -and
        $Trend7Area.Points.Count -eq 0 -and
        @($Trend5HCanvas.Children | Where-Object {
            [string]$_.Tag -like 'UsageTrendDynamic*'
        }).Count -eq 0 -and
        @($Trend7Canvas.Children | Where-Object {
            [string]$_.Tag -like 'UsageTrendDynamic*'
        }).Count -eq 0 -and
        [string]$Trend5HStartMarker.Visibility -eq 'Collapsed' -and
        [string]$Trend5HEndMarker.Visibility -eq 'Collapsed' -and
        [string]$Trend7StartMarker.Visibility -eq 'Collapsed' -and
        [string]$Trend7EndMarker.Visibility -eq 'Collapsed' -and
        $Trend5HText.Text -eq '暂无数据' -and
        $Trend7Text.Text -eq '暂无数据'
    )
    if (-not $dynamicTrendVisualsCleared) {
        throw 'Trend visuals were not cleared when insights became empty.'
    }

    Set-UsageStatusPalette -Percent 90 -Available $true
    $trendHealthyCardColor = (
        [Windows.Media.SolidColorBrush]$Trend5HCard.Background
    ).Color.ToString()
    $trendHealthyAccentColor = (
        [Windows.Media.SolidColorBrush]$Trend5HEndMarker.Fill
    ).Color.ToString()
    $trendHealthyLineColor = (
        [Windows.Media.SolidColorBrush]$Trend5HLine.Stroke
    ).Color.ToString()

    Set-UsageStatusPalette -Percent 10 -Available $true
    $trendLowCardColor = (
        [Windows.Media.SolidColorBrush]$Trend5HCard.Background
    ).Color.ToString()
    $trendLowAccentColor = (
        [Windows.Media.SolidColorBrush]$Trend5HEndMarker.Fill
    ).Color.ToString()
    $trendLowLineColor = (
        [Windows.Media.SolidColorBrush]$Trend5HLine.Stroke
    ).Color.ToString()
    $trendCardsFollowQuotaPalette = (
        $trendHealthyCardColor -eq $trendLowCardColor -and
        $trendHealthyCardColor -eq (
            [string]([Windows.Media.SolidColorBrush]$window.Resources['Surface']).Color
        ) -and
        $trendHealthyLineColor -eq $trendLowLineColor -and
        (
            $script:HighContrast -or
            $trendHealthyAccentColor -ne $trendLowAccentColor
        )
    )
    Set-UsageStatusPalette -Percent 0 -Available $false

    $script:RapidDropAlertsEnabled = $true
    $script:RapidDropWindowMinutes = 30
    $script:CodexRapidDropPercent = 10.0
    $script:UsageSyncSession.RapidSamples = @()
    $script:UsageSyncSession.RapidChannels = @{}
    $startupLocalSnapshot = $deepSeekCheckSnapshot.PSObject.Copy()
    $startupLocalSnapshot.ProviderId = 'Codex'
    # The source is a DeepSeek demo snapshot and may carry the live profile id.
    # A Codex snapshot has no saved profile, and the scope key must match the
    # unsuffixed Codex form regardless of what is configured on this machine.
    $startupLocalSnapshot.AccountId = ''
    $startupLocalSnapshot.HasProgress = $true
    $startupLocalSnapshot.RemainingPercent = 87
    foreach ($quotaProperty in @{
        FiveHourAvailable = $true
        FiveHourUsedPercent = 13
        FiveHourRemainingPercent = 87
        FiveHourResetDate = '1月1日 17:00'
        FiveHourResetCountdown = '3 小时后'
        FiveHourResetAt = $diagnosticNow.AddHours(3)
        WeeklyAvailable = $true
        WeeklyUsedPercent = 4
        WeeklyRemainingPercent = 96
        WeeklyResetDate = '1月7日 12:00'
        WeeklyResetCountdown = '6 天后'
        WeeklyResetAt = $diagnosticNow.AddDays(6)
    }.GetEnumerator()) {
        $startupLocalSnapshot | Add-Member `
            -NotePropertyName $quotaProperty.Key `
            -NotePropertyValue $quotaProperty.Value `
            -Force
    }
    $startupLocalSnapshot | Add-Member `
        -NotePropertyName TodayCachedTokens `
        -NotePropertyValue 640000 `
        -Force
    $startupLocalSnapshot | Add-Member `
        -NotePropertyName TodayOutputTokens `
        -NotePropertyValue 120000 `
        -Force
    $startupLocalSnapshot | Add-Member `
        -NotePropertyName TodayCacheHitPercent `
        -NotePropertyValue 64.0 `
        -Force
    $startupLocalSnapshot.WindowLabel = '5 小时余量'
    $startupLocalSnapshot.Plan = 'Pro'
    $startupLocalSnapshot | Add-Member `
        -NotePropertyName PlanType `
        -NotePropertyValue 'pro' `
        -Force
    $startupLocalSnapshot | Add-Member `
        -NotePropertyName PrimaryQuotaPeriod `
        -NotePropertyValue 'Weekly' `
        -Force
    $startupLocalSnapshot.Source = '本地会话余量快照'
    $startupLocalSnapshot.SampledAt = $diagnosticNow.AddHours(-8)
    Update-UsageView `
        -Snapshot $startupLocalSnapshot `
        -ObservationContext 'StartupLocal'
    $proQuotaLayoutReady = (
        [string]$CodexQuotaPanel.Visibility -eq 'Collapsed' -and
        [string]$ProviderMetricPanel.Visibility -eq 'Collapsed' -and
        [Math]::Abs($QuotaMetricRow.Height.Value) -lt 0.01 -and
        [Math]::Abs((Get-ExpandedHeightForSnapshot -Snapshot $startupLocalSnapshot) - 474) -lt 0.01 -and
        [string]$FiveHourQuotaBand.Visibility -eq 'Collapsed' -and
        [string]$QuotaDivider.Visibility -eq 'Collapsed' -and
        [string]$MonthlyQuotaBand.Visibility -eq 'Collapsed' -and
        [string]$KimiWeeklyQuotaBand.Visibility -eq 'Collapsed' -and
        [string]$MonthlyUsedValue.Visibility -eq 'Collapsed' -and
        $RemainingValue.Text -eq '96' -and
        $WindowLabel.Text -eq '每周余量' -and
        $UsageTrendTitle.Text -eq '每周额度趋势' -and
        [Math]::Abs($UltraRemainingProgressRow.Height.Value - 96) -lt 0.01
    )
    if (-not $proQuotaLayoutReady) {
        throw (
            'Pro quota layout failed: panel={0}, rowHeight={1}, fiveHour={2}, ' +
            'divider={3}, weekly={4}, weeklyAlign={5}, weeklyHeight={6}, ' +
            'used={7}, remaining={8}, compact={9}, label={10}, trend={11}, ' +
            'progress={12}.'
        ) -f
            [string]$CodexQuotaPanel.Visibility,
            [double]$QuotaMetricRow.Height.Value,
            [string]$FiveHourQuotaBand.Visibility,
            [string]$QuotaDivider.Visibility,
            [string]$MonthlyQuotaBand.Visibility,
            [string]$MonthlyQuotaBand.VerticalAlignment,
            [double]$MonthlyQuotaBand.Height,
            [string]$MonthlyUsedValue.Text,
            [string]$MonthlyRemainingValue.Text,
            [string]$RemainingValue.Text,
            [string]$WindowLabel.Text,
            [string]$UsageTrendTitle.Text,
            [double]$UltraRemainingProgressRow.Height.Value
    }
    $plusSnapshot = $startupLocalSnapshot.PSObject.Copy()
    $plusSnapshot.Plan = 'Plus'
    $plusSnapshot.PlanType = 'plus'
    $plusSnapshot.PrimaryQuotaPeriod = 'FiveHour'
    $plusSnapshot.HasProgress = $true
    $plusSnapshot.RemainingPercent = 87
    $plusSnapshot.WindowLabel = '5 小时余量'
    $plusSnapshot.ResetDate = $plusSnapshot.FiveHourResetDate
    $plusSnapshot.ResetCountdown = $plusSnapshot.FiveHourResetCountdown
    $plusSnapshot.ResetAt = $plusSnapshot.FiveHourResetAt
    $alertKeysIsolateQuotaPeriods = (
        (Get-UsageAlertScopeKey -Snapshot $startupLocalSnapshot) -eq
            'Codex||Weekly' -and
        (Get-UsageAlertScopeKey -Snapshot $plusSnapshot) -eq
            'Codex||FiveHour' -and
        (Get-UsageAlertScopeKey -Snapshot $startupLocalSnapshot) -ne
            (Get-UsageAlertScopeKey -Snapshot $plusSnapshot)
    )
    # The scope key must also separate accounts, otherwise switching profiles
    # silently keeps another account's "already notified" state.
    $accountScopedSnapshot = $plusSnapshot.PSObject.Copy()
    $accountScopedSnapshot.AccountId = 'profile-b'
    $alertKeysIsolateAccounts = (
        (Get-UsageAlertScopeKey -Snapshot $plusSnapshot) -ne
            (Get-UsageAlertScopeKey -Snapshot $accountScopedSnapshot) -and
        (Get-UsageAlertScopeKey -Snapshot $accountScopedSnapshot) -eq
            'Codex|profile-b|FiveHour'
    )
    $plusWeeklyOnlySnapshot = $plusSnapshot.PSObject.Copy()
    $plusWeeklyOnlySnapshot.HasProgress = $false
    $plusWeeklyOnlySnapshot.RemainingPercent = 0
    $plusWeeklyOnlySnapshot.WindowLabel = '5 小时余量未知'
    $plusWeeklyOnlySnapshot.ResetDate = '暂无'
    $plusWeeklyOnlySnapshot.ResetCountdown = '等待 5 小时额度数据'
    $plusWeeklyOnlySnapshot.ResetAt = $null
    $plusWeeklyOnlySnapshot.FiveHourAvailable = $false
    $plusWeeklyOnlySnapshot.FiveHourUsedPercent = 0
    $plusWeeklyOnlySnapshot.FiveHourRemainingPercent = 0
    $plusWeeklyOnlySnapshot.FiveHourResetDate = '暂无'
    $plusWeeklyOnlySnapshot.FiveHourResetCountdown = '等待 5 小时额度数据'
    $plusWeeklyOnlySnapshot.FiveHourResetAt = $null
    Update-UsageView -Snapshot $plusWeeklyOnlySnapshot -DisplayOnly
    $plusMissingFiveHourRemainsUnknown = (
        $RemainingValue.Text -eq '未知' -and
        $CompactSuffix.Text -eq '' -and
        $WindowLabel.Text -eq '5 小时余量未知' -and
        [double]$WindowLabel.FontSize -eq 10 -and
        [Math]::Abs($QuotaMetricRow.Height.Value - 48) -lt 0.01 -and
        [string]$FiveHourQuotaBand.Visibility -eq 'Collapsed' -and
        [string]$QuotaDivider.Visibility -eq 'Collapsed' -and
        [string]$MonthlyQuotaBand.Visibility -eq 'Visible' -and
        [string]$MonthlyUsedValue.Visibility -eq 'Collapsed' -and
        $FiveHourUsedValue.Text -eq '未知' -and
        $FiveHourRemainingValue.Text -eq '未知' -and
        $MonthlyUsedValue.Text -eq '4%' -and
        $MonthlyRemainingValue.Text -eq '96%' -and
        [Math]::Abs($UltraRemainingProgressRow.Height.Value) -lt 0.01 -and
        $UltraProgressTrack.ToolTip -eq '5 小时额度未知'
    )
    $historyCountBeforeWeeklyOnly = @($script:UsageHistoryCache).Count
    $rapidSamplesBeforeWeeklyOnly = @($script:UsageSyncSession.RapidSamples)
    $rapidChannelsBeforeWeeklyOnly = @{}
    foreach ($key in @($script:UsageSyncSession.RapidChannels.Keys)) {
        $rapidChannelsBeforeWeeklyOnly[$key] =
            $script:UsageSyncSession.RapidChannels[$key]
    }
    $lastInsightsBeforeWeeklyOnly = $script:LastUsageInsights
    $lastSnapshotBeforeWeeklyOnly = $script:LastSnapshot
    Update-UsageView `
        -Snapshot $plusWeeklyOnlySnapshot `
        -ObservationContext 'Normal'
    $plusWeeklyOnlyDoesNotDriveMonitoring = (
        @($script:UsageHistoryCache).Count -eq $historyCountBeforeWeeklyOnly -and
        $null -eq $script:LastUsageInsights.CurrentSample -and
        -not [bool]$script:LastUsageInsights.RapidDrop.Available -and
        -not (Test-LowRemainingAlertCondition `
            -Snapshot $plusWeeklyOnlySnapshot `
            -PreviousSample $null `
            -Threshold 20)
    )
    $script:UsageSyncSession.RapidSamples = $rapidSamplesBeforeWeeklyOnly
    $script:UsageSyncSession.RapidChannels = $rapidChannelsBeforeWeeklyOnly
    $script:LastUsageInsights = $lastInsightsBeforeWeeklyOnly
    $script:LastSnapshot = $lastSnapshotBeforeWeeklyOnly
    $conflictingQuotaSnapshot = $plusWeeklyOnlySnapshot.PSObject.Copy()
    $conflictingQuotaSnapshot.RemainingPercent = 96
    $conflictingQuotaSnapshot.FiveHourAvailable = $true
    $conflictingQuotaSnapshot.FiveHourUsedPercent = 82
    $conflictingQuotaSnapshot.FiveHourRemainingPercent = 18
    $conflictingQuotaSnapshot.WeeklyUsedPercent = 4
    $conflictingQuotaSnapshot.WeeklyRemainingPercent = 96
    Update-UsageView -Snapshot $conflictingQuotaSnapshot -DisplayOnly
    $plusFiveHourWinsConflictingQuotaValues = (
        [double]$conflictingQuotaSnapshot.RemainingPercent -eq 18 -and
        $RemainingValue.Text -eq '18' -and
        [Math]::Abs($UltraRemainingProgressRow.Height.Value - 18) -lt 0.01 -and
        (Test-LowRemainingAlertCondition `
            -Snapshot $conflictingQuotaSnapshot `
            -PreviousSample ([pscustomobject]@{
                MetricType = 'Percent'
                RemainingValue = 26
            }) `
            -Threshold 20)
    )
    # A depleted weekly window blocks a Codex Plus account even when the
    # five-hour window has just rolled over, so the header must follow weekly.
    $weeklyDepletedSnapshot = $plusSnapshot.PSObject.Copy()
    $weeklyDepletedSnapshot.HasProgress = $true
    $weeklyDepletedSnapshot.RemainingPercent = 100
    $weeklyDepletedSnapshot.WindowLabel = '5 小时余量'
    $weeklyDepletedSnapshot.FiveHourAvailable = $true
    $weeklyDepletedSnapshot.FiveHourUsedPercent = 0
    $weeklyDepletedSnapshot.FiveHourRemainingPercent = 100
    $weeklyDepletedSnapshot.FiveHourResetDate = '1月1日 20:00'
    $weeklyDepletedSnapshot.FiveHourResetCountdown = '5 小时后'
    $weeklyDepletedSnapshot.FiveHourResetAt = $diagnosticNow.AddHours(5)
    $weeklyDepletedSnapshot.WeeklyAvailable = $true
    $weeklyDepletedSnapshot.WeeklyUsedPercent = 100
    $weeklyDepletedSnapshot.WeeklyRemainingPercent = 0
    $weeklyDepletedSnapshot.WeeklyResetDate = '1月7日 12:00'
    $weeklyDepletedSnapshot.WeeklyResetCountdown = '6 天后'
    $weeklyDepletedSnapshot.WeeklyResetAt = $diagnosticNow.AddDays(6)
    $weeklyDepletedSnapshot.ResetDate =
        $weeklyDepletedSnapshot.FiveHourResetDate
    $weeklyDepletedSnapshot.ResetCountdown =
        $weeklyDepletedSnapshot.FiveHourResetCountdown
    $weeklyDepletedSnapshot.ResetAt = $weeklyDepletedSnapshot.FiveHourResetAt
    Update-UsageView -Snapshot $weeklyDepletedSnapshot -DisplayOnly
    $weeklyDepletedMaskColor = (
        [Windows.Media.SolidColorBrush]$UltraDepletedMask.Background
    ).Color
    $plusWeeklyDepletedBindsHeaderToWeekly = (
        $RemainingValue.Text -eq '0' -and
        $CompactPrefix.Text -eq '' -and
        $CompactSuffix.Text -eq '%' -and
        $WindowLabel.Text -eq '每周余量' -and
        $ExpandedWindowLabel.Text -eq '每周余量' -and
        $DetailsResetDate.Text -eq '1月7日 12:00' -and
        $DetailsResetCountdown.Text -eq '6 天后' -and
        [Math]::Abs($UltraRemainingProgressRow.Height.Value) -lt 0.01 -and
        [Math]::Abs($UltraEmptyProgressRow.Height.Value - 100) -lt 0.01 -and
        [Math]::Abs($RemainingProgressColumn.Width.Value) -lt 0.01 -and
        [Math]::Abs($UsedProgressColumn.Width.Value - 100) -lt 0.01 -and
        $ProgressTrack.ToolTip -eq
            '每周余额 0% · 已使用 100% · 5 小时窗口仍余 100%' -and
        $UltraProgressTrack.ToolTip -eq $ProgressTrack.ToolTip
    )
    $weeklyDepletedSample = ConvertTo-UsageHistorySample `
        -Snapshot $weeklyDepletedSnapshot `
        -ObservedAt $diagnosticNow
    $plusWeeklyDepletedPreservesPrimaryQuotaChannel = (
        [string]$weeklyDepletedSnapshot.PrimaryQuotaPeriod -eq 'FiveHour' -and
        [double]$weeklyDepletedSnapshot.RemainingPercent -eq 100 -and
        [bool]$weeklyDepletedSnapshot.HasProgress -and
        $null -ne $weeklyDepletedSample -and
        [string]$weeklyDepletedSample.QuotaPeriod -eq 'FiveHour' -and
        [double]$weeklyDepletedSample.RemainingValue -eq 100 -and
        [string]$weeklyDepletedSample.MetricType -eq 'Percent' -and
        (Get-UsageAlertScopeKey -Snapshot $weeklyDepletedSnapshot) -eq
            'Codex||FiveHour'
    )
    $plusWeeklyDepletedKeepsResetAtOnPrimaryChannel = (
        $null -ne $weeklyDepletedSnapshot.ResetAt -and
        [Math]::Abs(
            (
                [DateTimeOffset]$weeklyDepletedSnapshot.ResetAt -
                [DateTimeOffset]$weeklyDepletedSnapshot.FiveHourResetAt
            ).TotalSeconds
        ) -lt 1 -and
        [string]$weeklyDepletedSample.ResetAtUtc -eq
            ([DateTimeOffset]$weeklyDepletedSnapshot.FiveHourResetAt).
                ToUniversalTime().
                ToString('o', [Globalization.CultureInfo]::InvariantCulture)
    )
    $plusWeeklyDepletedKeepsTrendOnFiveHour = (
        $UsageTrendTitle.Text -eq '5 小时额度趋势'
    )
    $weeklyDepletedFillStops = @($UltraProgressFill.Background.GradientStops)
    $weeklyDepletedOutlineColor = (
        [Windows.Media.SolidColorBrush]$UltraProgressOutline.BorderBrush
    ).Color
    $weeklyDepletedFlatFill = (
        $weeklyDepletedFillStops.Count -eq 2 -and
        $weeklyDepletedFillStops[0].Color.ToString() -eq
            $weeklyDepletedFillStops[1].Color.ToString()
    )
    $plusWeeklyDepletedNeutralGrayIsKnownZero = (
        $weeklyDepletedMaskColor.A -eq 255 -and
        (
            (@(
                $weeklyDepletedMaskColor.R,
                $weeklyDepletedMaskColor.G,
                $weeklyDepletedMaskColor.B
            ) | Measure-Object -Maximum).Maximum -
            (@(
                $weeklyDepletedMaskColor.R,
                $weeklyDepletedMaskColor.G,
                $weeklyDepletedMaskColor.B
            ) | Measure-Object -Minimum).Minimum
        ) -le 12 -and
        (
            $weeklyDepletedMaskColor.R +
            $weeklyDepletedMaskColor.G +
            $weeklyDepletedMaskColor.B
        ) / 3 -lt 140 -and
        [string]$UltraLevelMarker.Visibility -eq 'Visible' -and
        $weeklyDepletedFlatFill -and
        $weeklyDepletedOutlineColor.ToString() -eq '#CC1C211E'
    )
    $plusWeeklyDepletedKeepsPlusExpandedHeight = (
        [Math]::Abs(
            (Get-ExpandedHeightForSnapshot -Snapshot $weeklyDepletedSnapshot) -
                522
        ) -lt 0.01 -and
        [string]$CodexQuotaPanel.Visibility -eq 'Visible' -and
        [Math]::Abs($QuotaMetricRow.Height.Value - 96) -lt 0.01
    )
    $savedTrayNotifyIcon = $script:TrayNotifyIcon
    try {
        $script:TrayNotifyIcon = [pscustomobject]@{ Text = '' }
        Update-UsageView -Snapshot $weeklyDepletedSnapshot -DisplayOnly
        $weeklyDepletedTrayText = [string]$script:TrayNotifyIcon.Text
    }
    finally {
        $script:TrayNotifyIcon = $savedTrayNotifyIcon
    }
    $plusWeeklyDepletedTrayTextUsesWeekly = (
        $weeklyDepletedTrayText -eq 'Codex 每周余量 0% · 单击打开详情'
    )
    # A weekly window that is merely partly used must not move the header.
    $partialWeeklySnapshot = $plusSnapshot.PSObject.Copy()
    $partialWeeklySnapshot.HasProgress = $true
    $partialWeeklySnapshot.RemainingPercent = 20
    $partialWeeklySnapshot.WindowLabel = '5 小时余量'
    $partialWeeklySnapshot.FiveHourAvailable = $true
    $partialWeeklySnapshot.FiveHourUsedPercent = 80
    $partialWeeklySnapshot.FiveHourRemainingPercent = 20
    $partialWeeklySnapshot.FiveHourResetDate = '1月1日 20:00'
    $partialWeeklySnapshot.FiveHourResetCountdown = '5 小时后'
    $partialWeeklySnapshot.FiveHourResetAt = $diagnosticNow.AddHours(5)
    $partialWeeklySnapshot.WeeklyAvailable = $true
    $partialWeeklySnapshot.WeeklyUsedPercent = 60
    $partialWeeklySnapshot.WeeklyRemainingPercent = 40
    $partialWeeklySnapshot.WeeklyResetDate = '1月7日 12:00'
    $partialWeeklySnapshot.WeeklyResetCountdown = '6 天后'
    $partialWeeklySnapshot.WeeklyResetAt = $diagnosticNow.AddDays(6)
    $partialWeeklySnapshot.ResetDate = $partialWeeklySnapshot.FiveHourResetDate
    $partialWeeklySnapshot.ResetCountdown =
        $partialWeeklySnapshot.FiveHourResetCountdown
    $partialWeeklySnapshot.ResetAt = $partialWeeklySnapshot.FiveHourResetAt
    Update-UsageView -Snapshot $partialWeeklySnapshot -DisplayOnly
    $plusPartialWeeklyKeepsFiveHourHeader = (
        $RemainingValue.Text -eq '20' -and
        $WindowLabel.Text -eq '5 小时余量' -and
        $DetailsResetDate.Text -eq '1月1日 20:00' -and
        [Math]::Abs($UltraRemainingProgressRow.Height.Value - 20) -lt 0.01 -and
        [Math]::Abs($RemainingProgressColumn.Width.Value - 20) -lt 0.01 -and
        $ProgressTrack.ToolTip -eq '5 小时余额 20% · 已使用 80%'
    )
    $weeklyUnavailableSnapshot = $plusSnapshot.PSObject.Copy()
    $weeklyUnavailableSnapshot.HasProgress = $true
    $weeklyUnavailableSnapshot.RemainingPercent = 40
    $weeklyUnavailableSnapshot.WindowLabel = '5 小时余量'
    $weeklyUnavailableSnapshot.FiveHourAvailable = $true
    $weeklyUnavailableSnapshot.FiveHourUsedPercent = 60
    $weeklyUnavailableSnapshot.FiveHourRemainingPercent = 40
    $weeklyUnavailableSnapshot.WeeklyAvailable = $false
    $weeklyUnavailableSnapshot.WeeklyUsedPercent = 0
    $weeklyUnavailableSnapshot.WeeklyRemainingPercent = 0
    Update-UsageView -Snapshot $weeklyUnavailableSnapshot -DisplayOnly
    $plusWeeklyUnavailableKeepsFiveHourHeader = (
        $RemainingValue.Text -eq '40' -and
        $WindowLabel.Text -eq '5 小时余量' -and
        [Math]::Abs($UltraRemainingProgressRow.Height.Value - 40) -lt 0.01
    )
    # An unavailable five-hour window reports 0% like a depleted weekly one,
    # so the rule must read the raw window fields to keep showing "unknown".
    $fiveHourUnknownSnapshot = $plusSnapshot.PSObject.Copy()
    $fiveHourUnknownSnapshot.HasProgress = $false
    $fiveHourUnknownSnapshot.RemainingPercent = 0
    $fiveHourUnknownSnapshot.WindowLabel = '5 小时余量未知'
    $fiveHourUnknownSnapshot.FiveHourAvailable = $false
    $fiveHourUnknownSnapshot.FiveHourUsedPercent = 0
    $fiveHourUnknownSnapshot.FiveHourRemainingPercent = 0
    $fiveHourUnknownSnapshot.WeeklyAvailable = $true
    $fiveHourUnknownSnapshot.WeeklyUsedPercent = 4
    $fiveHourUnknownSnapshot.WeeklyRemainingPercent = 96
    Update-UsageView -Snapshot $fiveHourUnknownSnapshot -DisplayOnly
    $plusFiveHourUnknownWithHealthyWeeklyKeepsUnknownHeader = (
        $RemainingValue.Text -eq '未知' -and
        $CompactSuffix.Text -eq '' -and
        $WindowLabel.Text -eq '5 小时余量未知' -and
        $UltraProgressTrack.ToolTip -eq '5 小时额度未知' -and
        [Math]::Abs($UltraRemainingProgressRow.Height.Value) -lt 0.01
    )
    # The rule is deliberately asymmetric: a weekly-primary plan keeps weekly.
    $proDowngradedSnapshot = $startupLocalSnapshot.PSObject.Copy()
    $proDowngradedSnapshot.Plan = 'Pro'
    $proDowngradedSnapshot.PlanType = 'pro'
    $proDowngradedSnapshot.PrimaryQuotaPeriod = 'Weekly'
    $proDowngradedSnapshot.HasProgress = $true
    $proDowngradedSnapshot.RemainingPercent = 91
    $proDowngradedSnapshot.WindowLabel = '每周余量'
    $proDowngradedSnapshot.FiveHourAvailable = $true
    $proDowngradedSnapshot.FiveHourUsedPercent = 100
    $proDowngradedSnapshot.FiveHourRemainingPercent = 0
    $proDowngradedSnapshot.FiveHourResetAt = $diagnosticNow.AddHours(5)
    $proDowngradedSnapshot.WeeklyAvailable = $true
    $proDowngradedSnapshot.WeeklyUsedPercent = 9
    $proDowngradedSnapshot.WeeklyRemainingPercent = 91
    $proDowngradedSnapshot.WeeklyResetDate = '1月7日 12:00'
    $proDowngradedSnapshot.WeeklyResetCountdown = '6 天后'
    $proDowngradedSnapshot.WeeklyResetAt = $diagnosticNow.AddDays(6)
    $proDowngradedSnapshot.ResetDate = $proDowngradedSnapshot.WeeklyResetDate
    $proDowngradedSnapshot.ResetCountdown =
        $proDowngradedSnapshot.WeeklyResetCountdown
    $proDowngradedSnapshot.ResetAt = $proDowngradedSnapshot.WeeklyResetAt
    Update-UsageView -Snapshot $proDowngradedSnapshot -DisplayOnly
    $proDowngradedWeeklyKeepsWeeklyHeader = (
        $RemainingValue.Text -eq '91' -and
        $WindowLabel.Text -eq '每周余量' -and
        $UsageTrendTitle.Text -eq '每周额度趋势' -and
        [Math]::Abs($UltraRemainingProgressRow.Height.Value - 91) -lt 0.01 -and
        [Math]::Abs(
            (Get-ExpandedHeightForSnapshot -Snapshot $proDowngradedSnapshot) -
                474
        ) -lt 0.01 -and
        [string]$CodexQuotaPanel.Visibility -eq 'Collapsed' -and
        [string]$MonthlyQuotaBand.Visibility -eq 'Collapsed'
    )
    # The $500 Pro tier ships its own plan_type; it must look exactly like the
    # $200 tier and never fall back to the five-hour headline.
    $proMaxSnapshot = $proDowngradedSnapshot.PSObject.Copy()
    $proMaxSnapshot.Plan = 'Pro Max'
    $proMaxSnapshot.PlanType = 'promax'
    $proMaxSnapshot.FiveHourRemainingPercent = 100
    $proMaxSnapshot.FiveHourUsedPercent = 0
    Update-UsageView -Snapshot $proMaxSnapshot -DisplayOnly
    $proMaxKeepsWeeklyHeader = (
        $RemainingValue.Text -eq '91' -and
        $WindowLabel.Text -eq '每周余量' -and
        [string]$PlanBadge.Text -eq 'Pro Max' -and
        $UsageTrendTitle.Text -eq '每周额度趋势' -and
        [Math]::Abs($UltraRemainingProgressRow.Height.Value - 91) -lt 0.01 -and
        [Math]::Abs(
            (Get-ExpandedHeightForSnapshot -Snapshot $proMaxSnapshot) - 474
        ) -lt 0.01 -and
        [string]$CodexQuotaPanel.Visibility -eq 'Collapsed' -and
        [string]$MonthlyQuotaBand.Visibility -eq 'Collapsed'
    )
    Update-UsageView -Snapshot $plusSnapshot -DisplayOnly
    $startupLocalRapidSuppressed = (
        [string]$RapidDropText.Text -match '本地快照不计入快速下降'
    )
    $startupLocalMessage = Format-StartupUsageSnapshotMessage `
        -Snapshot $plusSnapshot `
        -ObservationContext 'StartupLocal'

    $startupOfficialSnapshot = $plusSnapshot.PSObject.Copy()
    $startupOfficialSnapshot.RemainingPercent = 56
    $startupOfficialSnapshot.FiveHourRemainingPercent = 56
    $startupOfficialSnapshot.FiveHourUsedPercent = 44
    $startupOfficialSnapshot.Source = '官方用量接口 · 本地令牌汇总'
    $startupOfficialSnapshot.SampledAt = $diagnosticNow
    Update-UsageView `
        -Snapshot $startupOfficialSnapshot `
        -ObservationContext 'StartupOfficial'
    $startupOfficialRapidSuppressed = (
        [string]$RapidDropText.Text -match '正在建立连续使用基线'
    )
    $startupOfficialMessage = Format-StartupUsageSnapshotMessage `
        -Snapshot $startupOfficialSnapshot `
        -ObservationContext 'StartupOfficial'

    $localPreviewSnapshot = $startupOfficialSnapshot.PSObject.Copy()
    $localPreviewSnapshot.RemainingPercent = 20
    $localPreviewSnapshot.FiveHourRemainingPercent = 20
    $localPreviewSnapshot.FiveHourUsedPercent = 80
    $localPreviewSnapshot.Source = '本地会话余量快照'
    Update-UsageView `
        -Snapshot $localPreviewSnapshot `
        -ObservationContext 'LocalPreview'
    $localPreviewRapidSuppressed = (
        [string]$RapidDropText.Text -match '本地快照不计入快速下降'
    )

    $continuousOfficialSnapshot = $startupOfficialSnapshot.PSObject.Copy()
    $continuousOfficialSnapshot.RemainingPercent = 39
    $continuousOfficialSnapshot.FiveHourRemainingPercent = 39
    $continuousOfficialSnapshot.FiveHourUsedPercent = 61
    $continuousOfficialSnapshot.SampledAt = $diagnosticNow.AddMinutes(1)
    Update-UsageView -Snapshot $continuousOfficialSnapshot
    $continuousRapidDropDetected = (
        [string]$RapidDropText.Text -match '检测到快速下降' -and
        [string]$RapidDropText.Text -match '下降 17pp'
    )
    $gapSnapshot = $continuousOfficialSnapshot.PSObject.Copy()
    $gapSnapshot.RemainingPercent = 20
    $gapSnapshot.FiveHourRemainingPercent = 20
    $gapSnapshot.FiveHourUsedPercent = 80
    $gapInsights = [pscustomobject]@{ RapidDrop = $null }
    $gapInsights = Set-SessionRapidDropInsight `
        -Snapshot $gapSnapshot `
        -Insights $gapInsights `
        -ObservedAt ([DateTimeOffset]::Now.AddSeconds(
            ($script:RefreshIntervalSeconds * 3) + 1
        ))
    $continuityGapReset = (
        -not [bool]$gapInsights.RapidDrop.IsRapid -and
        [string]$gapInsights.RapidDrop.Summary -match '监控间隔中断'
    )
    $startupSnapshotMessagesReady = (
        $startupLocalMessage -match '本地快照.*余量 87%.*\d{2}:\d{2}:\d{2}' -and
        $startupOfficialMessage -match '官方接口.*余量 56%.*\d{2}:\d{2}:\d{2}'
    )
    if (
        -not $startupLocalRapidSuppressed -or
        -not $startupOfficialRapidSuppressed -or
        -not $localPreviewRapidSuppressed -or
        -not $continuousRapidDropDetected -or
        -not $continuityGapReset -or
        -not $startupSnapshotMessagesReady
    ) {
        throw (
            'Startup synchronization alert policy failed: local={0}, ' +
            'official={1}, preview={2}, continuous={3}, gap={4}, messages={5}, ' +
            'text={6}.'
        ) -f
            $startupLocalRapidSuppressed,
            $startupOfficialRapidSuppressed,
            $localPreviewRapidSuppressed,
            $continuousRapidDropDetected,
            $continuityGapReset,
            $startupSnapshotMessagesReady,
            [string]$RapidDropText.Text
    }

    Set-Progress -Percent 82
    Set-ExpandedState -Expanded $false -Immediate
    $compactHeaderRestored = (
        [string]$RemainingSummaryPanel.HorizontalAlignment -eq 'Center' -and
        [string]$RemainingNumberPanel.HorizontalAlignment -eq 'Center' -and
        [double]$RemainingValue.FontSize -eq 28 -and
        [double]$RemainingValue.LineHeight -eq 30 -and
        [string]$WindowLabel.HorizontalAlignment -eq 'Center'
    )
    $anchorLeft = $window.Left
    $anchorTop = $window.Top

    Set-ExpandedState -Expanded $true
    Wait-ForUi -Milliseconds 300
    $expandedWidth = $window.ActualWidth
    $expandedHeight = $window.ActualHeight
    $expandedVisibility = [string]$DetailsPanel.Visibility
    $window.UpdateLayout()
    $resetTextBottom = $DetailsResetCountdown.TranslatePoint(
        (New-Object Windows.Point(0, $DetailsResetCountdown.ActualHeight)),
        $CompactHit
    ).Y
    $headerProgressTop = $ProgressTrack.TranslatePoint(
        (New-Object Windows.Point(0, 0)),
        $CompactHit
    ).Y
    $resetProgressGap = $headerProgressTop - $resetTextBottom
    $expandedHeaderHierarchy = (
        [string]$RemainingSummaryPanel.HorizontalAlignment -eq 'Left' -and
        [string]$RemainingNumberPanel.HorizontalAlignment -eq 'Left' -and
        [double]$RemainingValue.FontSize -eq 42 -and
        [double]$RemainingValue.LineHeight -eq 44 -and
        [double]$CompactPrefix.FontSize -eq 20 -and
        [double]$CompactSuffix.FontSize -eq 20 -and
        [string]$WindowLabel.HorizontalAlignment -eq 'Left' -and
        [string]$ResetSummaryPanel.HorizontalAlignment -eq 'Stretch' -and
        [string]$DetailsResetCountdown.TextTrimming -eq 'CharacterEllipsis' -and
        [double]$DetailsResetPrefix.FontSize -eq 11 -and
        [double]$DetailsResetDate.FontSize -eq 11 -and
        [double]$DetailsResetSeparator.FontSize -eq 11 -and
        [double]$DetailsResetCountdown.FontSize -eq 11 -and
        [double]$DetailsResetDate.FontSize -lt 23 -and
        [double]$DetailsResetDate.FontSize -lt
            [double]$RemainingValue.FontSize -and
        [Math]::Abs($CompactProgressRow.Height.Value - 23) -lt 0.01 -and
        [Windows.Controls.Grid]::GetColumnSpan($ProgressTrack) -eq 3 -and
        $ProgressTrack.ActualWidth -gt 340 -and
        $resetProgressGap -ge 6 -and
        $resetProgressGap -le 14
    )
    # Collapse control placement. A right-aligned button inside the account row
    # used to sit on top of Kimi content: the account name
    # ("Kimi Code · <profile>") and the credential line
    # ("密钥 ••••1234 · <来源>") both reach the right edge of that row, so the
    # arrow covered part of them. The control now lives in the window corner.
    # The probe measures real geometry with Kimi-length strings instead of
    # trusting the XAML, so a regression to the old layout fails here.
    $savedAccountNameForCollapseProbe = [string]$AccountName.Text
    $savedAccountEmailForCollapseProbe = [string]$AccountEmail.Text
    $AccountName.Text = 'Kimi Code · 备用配置（未加密 API）'
    $AccountEmail.Text = '密钥 ••••a1b2 · https://api.kimi.com/coding/v1'
    $window.UpdateLayout()
    Wait-ForUi -Milliseconds 120
    $window.UpdateLayout()
    $collapseTopLeft = $CloseButton.TranslatePoint(
        (New-Object Windows.Point(0, 0)),
        $window
    )
    $collapseBottomRight = $CloseButton.TranslatePoint(
        (
            New-Object Windows.Point(
                $CloseButton.ActualWidth,
                $CloseButton.ActualHeight
            )
        ),
        $window
    )
    $accountTopLeft = $AccountRow.TranslatePoint(
        (New-Object Windows.Point(0, 0)),
        $window
    )
    $accountBottomRight = $AccountRow.TranslatePoint(
        (
            New-Object Windows.Point(
                $AccountRow.ActualWidth,
                $AccountRow.ActualHeight
            )
        ),
        $window
    )
    $badgeRight = $PlanBadge.TranslatePoint(
        (New-Object Windows.Point($PlanBadge.ActualWidth, 0)),
        $window
    ).X
    $detailsRight = $DetailsPanel.TranslatePoint(
        (New-Object Windows.Point($DetailsPanel.ActualWidth, 0)),
        $window
    ).X
    $AccountName.Text = $savedAccountNameForCollapseProbe
    $AccountEmail.Text = $savedAccountEmailForCollapseProbe
    $window.UpdateLayout()
    $collapseClearsAccountRow = (
        $collapseBottomRight.Y -le $accountTopLeft.Y -or
        $collapseTopLeft.Y -ge $accountBottomRight.Y -or
        $collapseBottomRight.X -le $accountTopLeft.X -or
        $collapseTopLeft.X -ge $accountBottomRight.X
    )
    $collapseControlInWindowCorner = (
        [string]$CloseButton.Visibility -eq 'Visible' -and
        $collapseClearsAccountRow -and
        # 12px covers the window inset, the surface border and the button's own
        # top margin, so the control really sits in the corner.
        $collapseTopLeft.Y -le 12 -and
        ($window.ActualWidth - $collapseBottomRight.X) -le 12 -and
        $collapseBottomRight.Y -le $CompactHit.ActualHeight -and
        # A trimmed account name keeps the plan badge inside the card.
        $badgeRight -le $detailsRight -and
        $AccountName.TextTrimming -eq 'CharacterEllipsis'
    )
    $tsCardBgHex = ([Windows.Media.SolidColorBrush]$TokenSummaryCard.Background).Color.ToString()
    $tsSurfaceHex = ([Windows.Media.SolidColorBrush]$window.Resources['Surface']).Color.ToString()
    $tsCardBorderHex = ([Windows.Media.SolidColorBrush]$TokenSummaryCard.BorderBrush).Color.ToString()
    $tsChampagneHex = ([Windows.Media.SolidColorBrush]$window.Resources['Champagne']).Color.ToString()
    $tokenSummaryVisualReady = (
        $TokenSummaryCard.ActualHeight -ge 44 -and
        $TokenSummaryCard.ActualHeight -le 50 -and
        $tsCardBgHex -eq $tsSurfaceHex -and
        $tsCardBorderHex -eq $tsChampagneHex -and
        [Math]::Abs($TokenSummaryCard.BorderThickness.Top - 2) -lt 0.01 -and
        [Math]::Abs($TokenSummaryCard.BorderThickness.Left) -lt 0.01 -and
        [Math]::Abs($TokenSummaryCard.CornerRadius.TopLeft) -lt 0.01 -and
        [Math]::Abs($TokenSummaryDivider.Width - 1) -lt 0.01 -and
        $TokenSummaryDivider.ActualHeight -gt 20
    )
    $footerTextRuns = @(
        $VersionLabelText,
        $AppVersionText,
        $VersionSeparatorText,
        $AutoRefreshText
    )
    $footerTextAligned = (
        [double]$FooterStatusText.LineHeight -eq 14 -and
        [string]$VersionLabelText.FontFamily.Source -eq
            'Microsoft YaHei UI' -and
        [string]$AppVersionText.FontFamily.Source -eq
            'Segoe UI Variable Text' -and
        [string]$AutoRefreshText.FontFamily.Source -eq
            'Microsoft YaHei UI' -and
        @(
            $footerTextRuns | Where-Object {
                [string]$_.BaselineAlignment -ne 'Baseline' -or
                -not [object]::ReferenceEquals(
                    $_.Parent,
                    $FooterStatusText
                )
            }
        ).Count -eq 0
    )
    $trendContentBottom = (
        @(
            $Trend5HCanvas.TranslatePoint(
                (New-Object Windows.Point(0, $Trend5HCanvas.ActualHeight)),
                $DetailsPanel
            ).Y,
            $Trend7Canvas.TranslatePoint(
                (New-Object Windows.Point(0, $Trend7Canvas.ActualHeight)),
                $DetailsPanel
            ).Y,
            $Trend5HMetaText.TranslatePoint(
                (New-Object Windows.Point(0, $Trend5HMetaText.ActualHeight)),
                $DetailsPanel
            ).Y,
            $Trend7MetaText.TranslatePoint(
                (New-Object Windows.Point(0, $Trend7MetaText.ActualHeight)),
                $DetailsPanel
            ).Y
        ) | Measure-Object -Maximum
    ).Maximum
    $rapidDropTextTop = $RapidDropText.TranslatePoint(
        (New-Object Windows.Point(0, 0)),
        $DetailsPanel
    ).Y
    $trendRapidDropGap = $rapidDropTextTop - $trendContentBottom
    if ($trendRapidDropGap -lt 6) {
        throw (
            'Trend content overlaps rapid-drop status: gap={0:0.##}.' -f
                $trendRapidDropGap
        )
    }

    # Reopen while collapse is still animating. A stale collapse callback must
    # never force the expanded window back to compact height.
    Set-ExpandedState -Expanded $false
    Set-ExpandedState -Expanded $true
    Wait-ForUi -Milliseconds 350
    $reopenedWidth = $window.ActualWidth
    $reopenedHeight = $window.ActualHeight
    $reopenedVisibility = [string]$DetailsPanel.Visibility

    Collapse-DetailsIfInactive -Force
    Wait-ForUi -Milliseconds 100
    $inactiveWidth = $window.ActualWidth
    $inactiveHeight = $window.ActualHeight
    $inactiveVisibility = [string]$DetailsPanel.Visibility
    $inactiveLeft = $window.Left
    $inactiveTop = $window.Top

    $script:EdgeDockSide = 'Right'
    $script:EdgeDockWorkArea = $null
    Set-EdgeDockReveal -Revealed $false -Immediate
    $window.UpdateLayout()
    $actualEdgeWorkArea = [Windows.Rect](@(Get-WindowWorkArea)[-1])
    $shiftedEdgeLeft = [double]$actualEdgeWorkArea.Left + 24
    $script:EdgeDockWorkArea = New-Object Windows.Rect(
        $shiftedEdgeLeft,
        $actualEdgeWorkArea.Top,
        $actualEdgeWorkArea.Width,
        $actualEdgeWorkArea.Height
    )
    $edgeEnvironmentResynced = Sync-EdgeDockEnvironment
    $window.UpdateLayout()
    $hiddenTrackX = $UltraProgressTrack.TranslatePoint(
        (New-Object Windows.Point(0, 0)),
        $WindowRoot
    ).X
    $hiddenRailHitTest = $UltraCompactPanel.IsHitTestVisible
    $hiddenRailAlpha = ([Windows.Media.SolidColorBrush]$UltraCompactPanel.Background).Color.A
    $depletedMaskColor = (
        [Windows.Media.SolidColorBrush]$UltraDepletedMask.Background
    ).Color
    $depletedMaskOpaque = $depletedMaskColor.A -eq 255
    $depletedMaskNeutralGray = (
        (
            @(
                $depletedMaskColor.R,
                $depletedMaskColor.G,
                $depletedMaskColor.B
            ) | Measure-Object -Maximum
        ).Maximum -
        (
            @(
                $depletedMaskColor.R,
                $depletedMaskColor.G,
                $depletedMaskColor.B
            ) | Measure-Object -Minimum
        ).Minimum -le 12 -and
        (
            $depletedMaskColor.R +
            $depletedMaskColor.G +
            $depletedMaskColor.B
        ) / 3 -lt 140
    )
    $edgeTrackInset = $UltraProgressTrack.TranslatePoint(
        (New-Object Windows.Point(0, 0)),
        $UltraCompactPanel
    ).X
    $edgeTrackTrailingInset = (
        $UltraCompactPanel.ActualWidth -
        $edgeTrackInset -
        $UltraProgressTrack.ActualWidth
    )
    $edgeRevealHitWidth = $UltraCompactPanel.ActualWidth
    $edgeDockAnchorRight = $script:EdgeDockWorkArea.Right
    $energyFillOrigin = $UltraProgressFill.TranslatePoint(
        (New-Object Windows.Point(0, 0)),
        $UltraProgressTrack
    )
    $energyFillRightInset = (
        $UltraProgressTrack.ActualWidth -
        $energyFillOrigin.X -
        $UltraProgressFill.ActualWidth
    )
    $energyFillBottomInset = (
        $UltraProgressTrack.ActualHeight -
        $energyFillOrigin.Y -
        $UltraProgressFill.ActualHeight
    )
    $outlineThickness = $UltraProgressOutline.BorderThickness
    $outlineCorners = $UltraProgressOutline.CornerRadius
    $horizontalEnergyInset = $energyFillOrigin.X + $energyFillRightInset
    $verticalEnergyInset = $energyFillOrigin.Y + $energyFillBottomInset
    $energyContainedByOutline = (
        $energyFillOrigin.X -gt 0 -and
        $energyFillOrigin.Y -gt 0 -and
        $energyFillRightInset -gt 0 -and
        $energyFillBottomInset -gt 0 -and
        [Math]::Abs($horizontalEnergyInset - 2) -lt 0.01 -and
        [Math]::Abs($verticalEnergyInset - 2) -lt 0.01 -and
        $outlineThickness.Left -eq 1 -and
        $outlineThickness.Top -eq 1 -and
        $outlineThickness.Right -eq 1 -and
        $outlineThickness.Bottom -eq 1 -and
        $outlineCorners.TopLeft -eq 2 -and
        $outlineCorners.TopRight -eq 2 -and
        $outlineCorners.BottomRight -eq 2 -and
        $outlineCorners.BottomLeft -eq 2
    )
    $expectedEdgeGap = 0
    $edgeTrackFlushInPanel = (
        [Math]::Abs([Math]::Min($edgeTrackInset, $edgeTrackTrailingInset)) -lt 0.01 -and
        [Math]::Abs(
            [Math]::Max($edgeTrackInset, $edgeTrackTrailingInset) -
            ($script:EdgeVisibleWidth - $UltraProgressTrack.ActualWidth)
        ) -lt 0.01
    )
    $edgeGapSamples = @()
    $edgePixelGapSamples = @()
    function Get-CurrentEdgePixelGap {
        $helper = New-Object System.Windows.Interop.WindowInteropHelper($window)
        $screenArea = [System.Windows.Forms.Screen]::FromHandle($helper.Handle).WorkingArea
        $edgeElement = if ($script:IsEdgeRevealed) {
            $Surface
        }
        else {
            $UltraProgressTrack
        }
        $visualEdge = if ($script:EdgeDockSide -eq 'Left') {
            $edgeElement.PointToScreen(
                (New-Object Windows.Point(0, 0))
            ).X
        }
        else {
            $edgeElement.PointToScreen(
                (New-Object Windows.Point($edgeElement.ActualWidth, 0))
            ).X
        }
        $screenEdge = if ($script:EdgeDockSide -eq 'Left') {
            [double]$screenArea.Left
        }
        else {
            [double]$screenArea.Right
        }
        return [Math]::Abs($screenEdge - $visualEdge)
    }
    foreach ($side in @('Right', 'Left')) {
        $script:EdgeDockSide = $side
        foreach ($cycle in 1..8) {
            Set-EdgeDockReveal -Revealed $true -Immediate
            Set-EdgeDockReveal -Revealed $false -Immediate
            $window.UpdateLayout()
            $trackX = $UltraProgressTrack.TranslatePoint(
                (New-Object Windows.Point(0, 0)),
                $window
            ).X
            $trackScreenLeft = $window.Left + $trackX
            $edgeGapSamples += if ($side -eq 'Right') {
                $script:EdgeDockWorkArea.Right - (
                    $trackScreenLeft + $UltraProgressTrack.ActualWidth
                )
            } else {
                $trackScreenLeft - $script:EdgeDockWorkArea.Left
            }
            $edgePixelGapSamples += Get-CurrentEdgePixelGap
        }
    }
    $edgeGapStableAcrossCycles = @(
        $edgeGapSamples | Where-Object {
            [Math]::Abs($_ - $expectedEdgeGap) -ge 0.01
        }
    ).Count -eq 0
    $edgeDockAnchorStable = (
        [Math]::Abs(
            $script:EdgeDockWorkArea.Right - $edgeDockAnchorRight
        ) -lt 0.01
    )
    $edgePixelAlignedAcrossCycles = @(
        $edgePixelGapSamples | Where-Object { $_ -ge 0.01 }
    ).Count -eq 0
    $animatedEdgePixelGapSamples = @()
    $animatedRevealPixelGapSamples = @()
    foreach ($side in @('Right', 'Left')) {
        $script:EdgeDockSide = $side
        foreach ($cycle in 1..6) {
            Set-EdgeDockReveal -Revealed $false -Immediate
            Set-EdgeDockReveal -Revealed $true
            Wait-ForUi -Milliseconds ($script:EdgeRevealDurationMs + 90)
            $window.UpdateLayout()
            $animatedRevealPixelGapSamples += Get-CurrentEdgePixelGap
            Set-EdgeDockReveal -Revealed $false
            Wait-ForUi -Milliseconds ($script:EdgeHideDurationMs + 90)
            $window.UpdateLayout()
            $animatedEdgePixelGapSamples += Get-CurrentEdgePixelGap
        }
    }
    $animatedEdgePixelAligned = @(
        $animatedEdgePixelGapSamples | Where-Object { $_ -ge 0.01 }
    ).Count -eq 0
    $animatedRevealPixelAligned = @(
        $animatedRevealPixelGapSamples | Where-Object { $_ -ge 0.01 }
    ).Count -eq 0
    $script:EdgeDockSide = 'Right'
    $script:IsPointerOverSurface = $true
    Set-EdgeDockReveal -Revealed $false -Immediate
    $script:EdgeRevealTimer.Stop()
    $script:EdgeRevealTimer.Start()
    Wait-ForUi -Milliseconds (
        70 + $script:EdgeRevealDurationMs + 70
    )
    $window.UpdateLayout()
    $hoverTimerRevealedEdgeDock = $script:IsEdgeRevealed
    $hoverRevealPixelAligned = (
        $hoverTimerRevealedEdgeDock -and
        (Get-CurrentEdgePixelGap) -lt 0.01
    )
    $script:IsPointerOverSurface = $false
    $script:EdgeDockSide = 'Right'
    Set-EdgeDockReveal -Revealed $false -Immediate
    Set-EdgeDockReveal -Revealed $true -Immediate
    $window.UpdateLayout()
    $revealedTrackX = $UltraProgressTrack.TranslatePoint(
        (New-Object Windows.Point(0, 0)),
        $WindowRoot
    ).X
    $edgeSpacingStable = [Math]::Abs($hiddenTrackX - $revealedTrackX) -lt 0.01
    $script:EdgeDockSide = 'Right'
    Set-EdgeDockReveal -Revealed $false -Immediate
    $window.UpdateLayout()
    $watchdogIdleRepair = Repair-WindowPlacementIfOffScreen -Force
    $window.BeginAnimation([Windows.Window]::LeftProperty, $null)
    $window.Left = $script:EdgeDockWorkArea.Right + 500
    $window.UpdateLayout()
    $watchdogOffScreenRepair = Repair-WindowPlacementIfOffScreen -Force
    $window.UpdateLayout()
    $watchdogExpectedLeft = Get-EdgeDockPlacement `
        -Side 'Right' `
        -Revealed $false `
        -WindowWidth $script:CompactWidth `
        -VisibleWidth $script:EdgeVisibleWidth `
        -WorkLeft $script:EdgeDockWorkArea.Left `
        -WorkRight $script:EdgeDockWorkArea.Right
    $watchdogReanchored = (
        $watchdogOffScreenRepair -and
        [Math]::Abs($window.Left - $watchdogExpectedLeft) -lt 0.01
    )
    $alignCorrectionBoundHonored = (
        (Test-EdgeAlignCorrectionValid `
            -PixelCorrection 0 `
            -MaxCorrectionPixels $script:EdgeAlignMaxCorrectionPixels) -and
        (Test-EdgeAlignCorrectionValid `
            -PixelCorrection $script:EdgeAlignMaxCorrectionPixels `
            -MaxCorrectionPixels $script:EdgeAlignMaxCorrectionPixels) -and
        (-not (Test-EdgeAlignCorrectionValid `
            -PixelCorrection ($script:EdgeAlignMaxCorrectionPixels + 1) `
            -MaxCorrectionPixels $script:EdgeAlignMaxCorrectionPixels)) -and
        (-not (Test-EdgeAlignCorrectionValid `
            -PixelCorrection -500 `
            -MaxCorrectionPixels $script:EdgeAlignMaxCorrectionPixels))
    )
    $placementOutsideProbe = (
        (Test-PlacementOutsideWorkArea `
            -Left 3000 -Top 100 -Width 80 -Height 80 `
            -WorkLeft 0 -WorkTop 0 -WorkRight 2560 -WorkBottom 1392) -and
        (-not (Test-PlacementOutsideWorkArea `
            -Left 2546 -Top 100 -Width 80 -Height 80 `
            -WorkLeft 0 -WorkTop 0 -WorkRight 2560 -WorkBottom 1392)) -and
        (Test-PlacementOutsideWorkArea `
            -Left 100 -Top -500 -Width 80 -Height 80 `
            -WorkLeft 0 -WorkTop 0 -WorkRight 2560 -WorkBottom 1392)
    )
    if ($script:ReducedMotion) {
        # No animation path exists under reduced motion, so there is no
        # in-flight sampling to guard against.
        $alignFlightGuarded = $true
    }
    else {
        Set-EdgeDockReveal -Revealed $false -Immediate
        # Drain samples queued by the immediate reveal so the counts below
        # only observe this probe's own align calls.
        while ($script:PendingEdgeAlignmentSamples.Count -gt 0) {
            [void]$script:PendingEdgeAlignmentSamples.Dequeue()
        }
        Set-EdgeDockReveal -Revealed $true
        $alignDuringAnimation = Align-EdgeDockToPhysicalScreenEdge
        $queuedDuringAnimation = $script:PendingEdgeAlignmentSamples.Count
        $flightGuardWaitMs = 0
        while (
            $script:EdgeDockAnimating -and
            $flightGuardWaitMs -lt 2000
        ) {
            Wait-ForUi -Milliseconds 50
            $flightGuardWaitMs += 50
        }
        # Animation-completion callbacks during the wait may queue their own
        # samples; drain them so the manual align is the only one pending.
        while ($script:PendingEdgeAlignmentSamples.Count -gt 0) {
            [void]$script:PendingEdgeAlignmentSamples.Dequeue()
        }
        $alignAfterAnimation = Align-EdgeDockToPhysicalScreenEdge
        $queuedAfterAnimation = $script:PendingEdgeAlignmentSamples.Count
        Set-EdgeDockReveal -Revealed $false -Immediate
        # The align itself is deferred (returns nothing both ways): during
        # the animation it must not even queue a sample, afterwards it must.
        $alignFlightGuarded = (
            $null -eq $alignDuringAnimation -and
            $queuedDuringAnimation -eq 0 -and
            $null -eq $alignAfterAnimation -and
            $queuedAfterAnimation -eq 1
        )
    }
    if (
        -not $hiddenRailHitTest -or
        $hiddenRailAlpha -lt 8 -or
        -not $depletedMaskOpaque -or
        -not $depletedMaskNeutralGray -or
        -not $edgeEnvironmentResynced -or
        [Math]::Abs($edgeRevealHitWidth - $script:EdgeVisibleWidth) -ge 0.01 -or
        -not $edgeTrackFlushInPanel -or
        -not $edgeSpacingStable -or
        -not $edgeGapStableAcrossCycles -or
        -not $edgeDockAnchorStable -or
        -not $energyContainedByOutline -or
        -not $edgePixelAlignedAcrossCycles -or
        -not $animatedEdgePixelAligned -or
        -not $animatedRevealPixelAligned -or
        -not $hoverRevealPixelAligned -or
        $watchdogIdleRepair -or
        -not $watchdogReanchored -or
        -not $alignCorrectionBoundHonored -or
        -not $placementOutsideProbe -or
        -not $alignFlightGuarded
    ) {
        throw (
            (
                'Edge rail unstable: px={0},anim={1},rev={2},hov={3},' +
                'wgI={4},wgR={5},ab={6},op={7},fg={8},hit={9},alpha={10},' +
                'width={11},insets={12}/{13},spacing={14},cycles={15},' +
                'anchor={16},outline={17}.'
            ) -f
            $edgePixelAlignedAcrossCycles,
            $animatedEdgePixelAligned,
            $animatedRevealPixelAligned,
            $hoverRevealPixelAligned,
            $watchdogIdleRepair,
            $watchdogReanchored,
            $alignCorrectionBoundHonored,
            $placementOutsideProbe,
            $alignFlightGuarded,
            $hiddenRailHitTest,
            $hiddenRailAlpha,
            $edgeRevealHitWidth,
            $edgeTrackInset,
            $edgeTrackTrailingInset,
            $edgeSpacingStable,
            $edgeGapStableAcrossCycles,
            $edgeDockAnchorStable,
            $energyContainedByOutline
        )
    }
    Set-EdgeDockReveal -Revealed $false
    Wait-ForUi -Milliseconds ($script:EdgeHideDurationMs + 60)
    $hiddenSurfaceAlpha = ([Windows.Media.SolidColorBrush]$Surface.Background).Color.A
    if ($hiddenSurfaceAlpha -ne 0) {
        throw 'Compact surface remained visible after the edge-hide animation.'
    }
    Show-ExistingWindow
    $activationRevealedEdgeDock = $script:IsEdgeRevealed
    if (-not $activationRevealedEdgeDock) {
        throw 'Existing-instance activation did not reveal the edge-docked window.'
    }
    Clear-EdgeDock
    $script:RapidDropWindowMinutes = 30
    $script:CodexRapidDropPercent = 10.0
    $settingsHourlyBaselineSnapshot = $startupOfficialSnapshot.PSObject.Copy()
    $settingsHourlyBaselineSnapshot.RemainingPercent = 60
    $settingsHourlyBaselineSnapshot.FiveHourRemainingPercent = 60
    $settingsHourlyBaselineSnapshot.FiveHourUsedPercent = 40
    $settingsBaselineSnapshot = $startupOfficialSnapshot.PSObject.Copy()
    $settingsBaselineSnapshot.RemainingPercent = 56
    $settingsBaselineSnapshot.FiveHourRemainingPercent = 56
    $settingsBaselineSnapshot.FiveHourUsedPercent = 44
    $settingsCurrentSnapshot = $startupOfficialSnapshot.PSObject.Copy()
    $settingsCurrentSnapshot.RemainingPercent = 55
    $settingsCurrentSnapshot.FiveHourRemainingPercent = 55
    $settingsCurrentSnapshot.FiveHourUsedPercent = 45
    $script:UsageSyncSession.RapidSamples = @(
        ConvertTo-UsageHistorySamples `
            -Snapshot $settingsHourlyBaselineSnapshot `
            -ObservedAt ([DateTimeOffset]::Now.AddMinutes(-50))
        ConvertTo-UsageHistorySamples `
            -Snapshot $settingsBaselineSnapshot `
            -ObservedAt ([DateTimeOffset]::Now.AddMinutes(-1))
    )
    $script:UsageSyncSession.RapidChannels = @{
        Codex = 'CodexOfficial'
    }
    Update-UsageView -Snapshot $settingsCurrentSnapshot
    $rapidDropStatusBeforeSettings = [string]$RapidDropText.Text
    # The alert settings below are edited per data source, and the menus mirror
    # the active one, so pin it to the source these scenarios describe.
    $script:ActiveProvider = 'Codex'
    Sync-ActiveAlertSettings
    [void](Set-UsageAlertSettings `
        -ProviderId 'Codex' `
        -LowAlertsEnabled $true `
        -LowFiveHourThreshold 35 `
        -LowWeeklyThreshold 30 `
        -RapidAlertsEnabled $true `
        -WindowMinutes 45 `
        -RapidFiveHourPercent 12.5 `
        -RapidWeeklyPercent 9.5)
    [void](Set-UsageAlertSettings `
        -ProviderId 'DeepSeek' `
        -LowPercentThreshold 25 `
        -LowAmountThreshold 8.5 `
        -RapidMode 'Amount' `
        -RapidPercent 11.5 `
        -RapidAmount 8.5)
    $rapidDropStatusAfterSettings = [string]$RapidDropText.Text
    [void](Set-UsageAlertSettings `
        -ProviderId 'Codex' `
        -RapidAlertsEnabled $false)
    Refresh-RapidDropStatusView
    $rapidDropStatusWhenDisabled = [string]$RapidDropText.Text
    [void](Set-UsageAlertSettings `
        -ProviderId 'Codex' `
        -RapidAlertsEnabled $true)
    Refresh-RapidDropStatusView
    $rapidDropStatusWhenReenabled = [string]$RapidDropText.Text
    $lowAlertThresholdMenuText = [string]$script:LowAlertsMenuItem.Header
    $usageAlertSettingsMenuText =
        [string]$script:LowAlertThresholdMenuItem.ToolTip
    $usageAlertSettingsMenuHeader =
        [string]$script:LowAlertThresholdMenuItem.Header
    $lowAlertSettingsSnapshot = Get-AppSettingsSnapshot
    $lowAlertThresholdDialog = New-LowRemainingAlertSettingsDialog
    $lowAlertThresholdDialogReady = (
        $null -ne $lowAlertThresholdDialog.FindName('LowAlertsEnabledBox') -and
        $null -ne $lowAlertThresholdDialog.FindName('ThresholdBox') -and
        $null -ne $lowAlertThresholdDialog.FindName('RapidAlertsEnabledBox') -and
        $null -ne $lowAlertThresholdDialog.FindName('WindowBox') -and
        $null -ne $lowAlertThresholdDialog.FindName('CodexDropBox') -and
        $null -ne $lowAlertThresholdDialog.FindName('DeepSeekModeBox') -and
        $null -ne $lowAlertThresholdDialog.FindName('DeepSeekDropBox') -and
        $null -ne $lowAlertThresholdDialog.FindName('SaveButton') -and
        $null -ne $lowAlertThresholdDialog.FindName('ErrorText')
    )
    $lowAlertThresholdDialogQuotaRows = (
        $null -ne $lowAlertThresholdDialog.FindName('ThresholdLabel') -and
        $null -ne $lowAlertThresholdDialog.FindName('ThresholdUnitText') -and
        $null -ne $lowAlertThresholdDialog.FindName(
            'SecondaryThresholdLabel'
        ) -and
        $null -ne $lowAlertThresholdDialog.FindName(
            'SecondaryThresholdBox'
        ) -and
        $null -ne $lowAlertThresholdDialog.FindName(
            'SecondaryThresholdUnitText'
        ) -and
        $null -ne $lowAlertThresholdDialog.FindName('QuotaRapidPanel') -and
        $null -ne $lowAlertThresholdDialog.FindName('BalanceRapidPanel') -and
        $null -ne $lowAlertThresholdDialog.FindName('SecondaryDropBox')
    )
    $lowAlertThresholdDialog.Close()
    # Alert settings are stored per data source: editing one source must leave
    # the others untouched, and an unconfigured source keeps its defaults.
    $codexAlertSettings = Get-UsageAlertSettings -ProviderId 'Codex'
    $kimiAlertSettings = Get-UsageAlertSettings -ProviderId 'Kimi'
    $deepSeekAlertSettings = Get-UsageAlertSettings -ProviderId 'DeepSeek'
    $alertSettingsIsolateProviders = (
        [double]$codexAlertSettings.LowFiveHourThreshold -eq 35 -and
        [double]$codexAlertSettings.LowWeeklyThreshold -eq 30 -and
        [double]$codexAlertSettings.RapidFiveHourPercent -eq 12.5 -and
        [double]$codexAlertSettings.RapidWeeklyPercent -eq 9.5 -and
        [double]$kimiAlertSettings.LowFiveHourThreshold -eq 20 -and
        [double]$kimiAlertSettings.LowWeeklyThreshold -eq 20 -and
        [double]$deepSeekAlertSettings.LowPercentThreshold -eq 25 -and
        [double]$deepSeekAlertSettings.LowAmountThreshold -eq 8.5 -and
        [string]$deepSeekAlertSettings.RapidMode -eq 'Amount' -and
        [double]$deepSeekAlertSettings.RapidPercent -eq 11.5 -and
        [double]$deepSeekAlertSettings.RapidAmount -eq 8.5
    )
    $alertSettingsRoundTripPreservesNestedBlock = (
        [double](
            ConvertFrom-Json (
                ConvertTo-SettingsJson -Snapshot $lowAlertSettingsSnapshot
            )
        ).AlertSettings.Codex.LowFiveHourThreshold -eq 35 -and
        [double](
            ConvertFrom-Json (
                ConvertTo-SettingsJson -Snapshot $lowAlertSettingsSnapshot
            )
        ).AlertSettings.Kimi.LowWeeklyThreshold -eq 20
    )
    $weeklyDepletedLowChecks = @(
        Get-UsageAlertLowChecks `
            -Snapshot $weeklyDepletedSnapshot `
            -Insights $null
    )
    $deepSeekLowChecks = @(
        Get-UsageAlertLowChecks `
            -Snapshot $deepSeekCheckSnapshot `
            -Insights $null
    )
    $lowAlertChecksSplitPerWindow = (
        @($weeklyDepletedLowChecks | Where-Object {
            $_.Key -eq 'Codex||FiveHour|Low'
        }).Count -eq 1 -and
        @($weeklyDepletedLowChecks | Where-Object {
            $_.Key -eq 'Codex||Weekly|Low'
        }).Count -eq 1 -and
        @($weeklyDepletedLowChecks | Where-Object {
            $_.Key -eq 'Codex||FiveHour|Low'
        })[0].Title -eq 'Codex 5 小时余量偏低' -and
        @($weeklyDepletedLowChecks | Where-Object {
            $_.Key -eq 'Codex||Weekly|Low'
        })[0].Title -eq 'Codex 每周余量偏低'
    )
    # The weekly window is at 0% while the five-hour window is untouched, and
    # each threshold is compared against its own window only.
    $windowThresholdsAreIndependent = (
        (Test-UsageAlertThresholdCrossed `
            -Available $true -Value 100 -Threshold 35 `
            -PreviousValue $null) -eq $false -and
        (Test-UsageAlertThresholdCrossed `
            -Available $true -Value 0 -Threshold 30 `
            -PreviousValue $null) -and
        (Test-UsageAlertThresholdCrossed `
            -Available $true -Value 20 -Threshold 30 `
            -PreviousValue 90) -and
        (Test-UsageAlertThresholdCrossed `
            -Available $true -Value 30 -Threshold 30 `
            -PreviousValue 90) -and
        (Test-UsageAlertThresholdCrossed `
            -Available $true -Value 20 -Threshold 30 `
            -PreviousValue 10) -eq $false -and
        (Test-UsageAlertThresholdCrossed `
            -Available $false -Value 0 -Threshold 30 `
            -PreviousValue $null) -eq $false
    )
    # DeepSeek keeps a percentage check that needs a budget baseline and a
    # balance check that does not.
    $deepSeekLowChecksSplit = (
        $deepSeekLowChecks.Count -eq 2 -and
        @($deepSeekLowChecks | Where-Object {
            $_.Key -eq 'DeepSeek||Percent|Low'
        }).Count -eq 1 -and
        @($deepSeekLowChecks | Where-Object {
            $_.Key -eq 'DeepSeek||Amount|Low'
        }).Count -eq 1 -and
        @($deepSeekLowChecks | Where-Object {
            $_.Key -eq 'DeepSeek||Amount|Low'
        })[0].Threshold -eq 8.5 -and
        @($deepSeekLowChecks | Where-Object {
            $_.Key -eq 'DeepSeek||Percent|Low'
        })[0].Available -eq $false -and
        @($deepSeekLowChecks | Where-Object {
            $_.Key -eq 'DeepSeek||Amount|Low'
        })[0].Available
    )
    $rapidDropWindowsSplitPerQuota = (
        @(Get-RapidDropQuotaWindows -Snapshot $weeklyDepletedSnapshot).Count -eq
            2 -and
        @(
            Get-RapidDropQuotaWindows -Snapshot $weeklyDepletedSnapshot |
                Where-Object { $_.Period -eq 'Weekly' }
        )[0].Threshold -eq 9.5 -and
        @(
            Get-RapidDropQuotaWindows -Snapshot $weeklyDepletedSnapshot |
                Where-Object { $_.Period -eq 'FiveHour' }
        )[0].Threshold -eq 12.5
    )
    $script:ActiveProvider = 'Kimi'
    $kimiDemoSnapshot = Get-KimiDemoSnapshot
    Update-UsageView -Snapshot $kimiDemoSnapshot
    $kimiCompactValue = $RemainingValue.Text
    $kimiCompactSuffix = $CompactSuffix.Text
    $kimiLabel = $WindowLabel.Text
    $kimiQuotaPanelVisible = [string]$CodexQuotaPanel.Visibility
    $kimiMetricPanelVisible = [string]$ProviderMetricPanel.Visibility
    $kimiWeeklyBandText = $MonthlyResetText.Text
    $kimiSecondaryLabel = '每月额度'
    $kimiWeeklySecondaryBandText = $KimiWeeklyResetText.Text
    $kimiFiveHourBandVisible = [string]$FiveHourQuotaBand.Visibility
    $kimiMonthlyBandVisible = [string]$MonthlyQuotaBand.Visibility
    $kimiWeeklyBandVisible = [string]$KimiWeeklyQuotaBand.Visibility
    $kimiPlanBadge = $PlanBadge.Text
    $kimiBreakdownTitle = $BreakdownTitle.Text
    $kimiExpandedHeight = Get-ExpandedHeightForSnapshot -Snapshot $kimiDemoSnapshot
    $kimiWeeklyBandGridRow = [Windows.Controls.Grid]::GetRow($KimiWeeklyQuotaBand)
    $kimiMonthlyBandGridRow = [Windows.Controls.Grid]::GetRow($MonthlyQuotaBand)
    $kimiWeeklyTitleText = $KimiWeeklyQuotaTitle.Text
    $kimiMonthlyTitleText = $MonthlyQuotaTitle.Text
    $kimiWeeklyRemainingText = $KimiWeeklyRemainingValue.Text
    $kimiMonthlyRemainingText = $MonthlyRemainingValue.Text
    $kimiHeaderBarRemainingPercent = $RemainingProgressColumn.Width.Value
    $kimiWeeklyBarRemainingPercent = $KimiWeeklyRemainingColumn.Width.Value
    $kimiMonthlyBarRemainingPercent = $MonthlyRemainingColumn.Width.Value
    $wasExpandedBeforeKimiProbe = [bool]$script:IsExpanded
    Set-ExpandedState -Expanded $true -Immediate
    Update-UsageView -Snapshot $kimiDemoSnapshot -DisplayOnly
    $window.UpdateLayout()
    $getElementBounds = {
        param($Element)
        $Element.TransformToVisual($window).TransformBounds(
            (New-Object Windows.Rect(0, 0, $Element.ActualWidth, $Element.ActualHeight))
        )
    }
    $quotaCardRect = & $getElementBounds $ThemeQuotaCard
    $weeklyBandRect = & $getElementBounds $KimiWeeklyQuotaBand
    $monthlyBandRect = & $getElementBounds $MonthlyQuotaBand
    $kimiQuotaBandsFitInsideCard = (
        $weeklyBandRect.Top -ge $quotaCardRect.Top - 0.5 -and
        $weeklyBandRect.Bottom -le $quotaCardRect.Bottom + 0.5 -and
        $monthlyBandRect.Top -ge $quotaCardRect.Top - 0.5 -and
        $monthlyBandRect.Bottom -le $quotaCardRect.Bottom + 0.5 -and
        $weeklyBandRect.Top -lt $monthlyBandRect.Top -and
        $weeklyBandRect.Bottom -le $monthlyBandRect.Top + 0.5 -and
        $weeklyBandRect.Height -ge 30 -and
        $monthlyBandRect.Height -ge 30 -and
        (& $getElementBounds $KimiWeeklyQuotaTitle).Bottom -le (& $getElementBounds $ThemeKimiWeeklyTrack).Top + 0.5 -and
        (& $getElementBounds $KimiWeeklyRemainingValue).Bottom -le (& $getElementBounds $ThemeKimiWeeklyTrack).Top + 0.5 -and
        (& $getElementBounds $MonthlyQuotaTitle).Bottom -le (& $getElementBounds $ThemeMonthlyTrack).Top + 0.5 -and
        (& $getElementBounds $MonthlyRemainingValue).Bottom -le (& $getElementBounds $ThemeMonthlyTrack).Top + 0.5
    )

    # End-to-end probe from the real /usages payload shape (weekly usage only
    # carries limit/remaining) down to the rendered header and card bars.
    $kimiLivePayloadJson = '{"usage":{"limit":"100","remaining":"100","resetTime":"2030-01-04T14:42:36Z"},"limits":[{"window":{"duration":300,"timeUnit":"TIME_UNIT_MINUTE"},"detail":{"limit":"100","used":"17","remaining":"83","resetTime":"2030-01-01T08:42:36Z"}}],"usages":{"limit_5h":{"used_ratio":0.17,"reset_time":"2030-01-01T08:42:35Z"},"limit_month_code":{"used_ratio":0.32,"reset_time":"2030-01-20T00:00:00Z"}}}'
    $kimiLiveOfficialUsage = ConvertTo-KimiOfficialUsage `
        -Payload ($kimiLivePayloadJson | ConvertFrom-Json) `
        -SampledAt ([DateTimeOffset]::Now)
    $kimiLiveSnapshot = Get-KimiUsageSnapshot `
        -OfficialUsageOverride $kimiLiveOfficialUsage `
        -SkipOfficialRequest
    Update-UsageView -Snapshot $kimiLiveSnapshot
    Set-ExpandedState -Expanded $true -Immediate
    Update-UsageView -Snapshot $kimiLiveSnapshot -DisplayOnly
    $window.UpdateLayout()
    $kimiLiveHeaderLabel = $WindowLabel.Text
    $kimiLiveHeaderValue = $RemainingValue.Text
    $kimiLiveHeaderBarPercent = $RemainingProgressColumn.Width.Value
    $kimiLiveWeeklyTitle = $KimiWeeklyQuotaTitle.Text
    $kimiLiveWeeklyRemaining = $KimiWeeklyRemainingValue.Text
    $kimiLiveWeeklyBarPercent = $KimiWeeklyRemainingColumn.Width.Value
    $kimiLiveMonthlyTitle = $MonthlyQuotaTitle.Text
    $kimiLiveMonthlyRemaining = $MonthlyRemainingValue.Text
    $kimiLiveMonthlyBarPercent = $MonthlyRemainingColumn.Width.Value
    $kimiLiveFiveHourBandVisible = [string]$FiveHourQuotaBand.Visibility
    $kimiLiveExpandedHeight = $window.ActualHeight
    $kimiLiveQuotaLayoutReady = (
        [string]$CodexQuotaPanel.Visibility -eq 'Visible' -and
        [string]$KimiWeeklyQuotaBand.Visibility -eq 'Visible' -and
        [string]$MonthlyQuotaBand.Visibility -eq 'Visible' -and
        [string]$QuotaDivider.Visibility -eq 'Visible' -and
        [Windows.Controls.Grid]::GetRow($KimiWeeklyQuotaBand) -eq 0 -and
        [Windows.Controls.Grid]::GetRow($QuotaDivider) -eq 1 -and
        [Windows.Controls.Grid]::GetRow($MonthlyQuotaBand) -eq 2 -and
        (& $getElementBounds $KimiWeeklyQuotaBand).Bottom -le (& $getElementBounds $MonthlyQuotaBand).Top + 0.5 -and
        (& $getElementBounds $MonthlyQuotaBand).Bottom -le (& $getElementBounds $ThemeQuotaCard).Bottom + 0.5
    )
    if (-not $wasExpandedBeforeKimiProbe) {
        Set-ExpandedState -Expanded $false -Immediate
    }


    # Kimi Code 月额度：5 小时窗口缺失时月度额度应成为主额度并显示「每月」。
    $kimiMonthlyOnlySnapshot = Get-KimiDemoSnapshot
    $kimiMonthlyOnlySnapshot.SecondaryPeriod = 'Monthly'
    $kimiMonthlyOnlySnapshot.PrimaryQuotaPeriod = 'Monthly'
    $kimiMonthlyOnlySnapshot.FiveHourAvailable = $false
    $kimiMonthlyOnlySnapshot.WeeklyAvailable = $true
    $kimiMonthlyOnlySnapshot.WeeklyUsedPercent = 35
    $kimiMonthlyOnlySnapshot.WeeklyRemainingPercent = 65
    Update-UsageView -Snapshot $kimiMonthlyOnlySnapshot
    $kimiMonthlyOnlyLabel = $WindowLabel.Text
    $kimiMonthlyOnlyValue = $RemainingValue.Text
    $kimiMonthlyOnlyTrendTitle = $UsageTrendTitle.Text
    $kimiMonthlyOnlyPanelVisible = [string]$CodexQuotaPanel.Visibility

    # 5 小时仍有余额、月额度耗尽时头部应改绑每月额度。
    $kimiMonthlyDepletedSnapshot = Get-KimiDemoSnapshot
    $kimiMonthlyDepletedSnapshot.SecondaryPeriod = 'Monthly'
    $kimiMonthlyDepletedSnapshot.PrimaryQuotaPeriod = 'FiveHour'
    $kimiMonthlyDepletedSnapshot.FiveHourAvailable = $true
    $kimiMonthlyDepletedSnapshot.FiveHourUsedPercent = 0
    $kimiMonthlyDepletedSnapshot.FiveHourRemainingPercent = 100
    $kimiMonthlyDepletedSnapshot.FiveHourResetCountdown = '5 小时后'
    $kimiMonthlyDepletedSnapshot.WeeklyAvailable = $true
    $kimiMonthlyDepletedSnapshot.WeeklyUsedPercent = 100
    $kimiMonthlyDepletedSnapshot.WeeklyRemainingPercent = 0
    $kimiMonthlyDepletedSnapshot.WeeklyResetCountdown = '26 天后'
    Update-UsageView -Snapshot $kimiMonthlyDepletedSnapshot
    $kimiMonthlyDepletedLabel = $WindowLabel.Text
    $kimiMonthlyDepletedValue = $RemainingValue.Text
    $kimiLowAlertMenuText = Get-LowRemainingAlertMenuText
    $kimiLowChecks = @(Get-UsageAlertLowChecks `
        -Snapshot $kimiMonthlyOnlySnapshot `
        -Insights $null)
    $kimiLowCheckTitles = @($kimiLowChecks | ForEach-Object { [string]$_.Title })
    $kimiLowCheckKeys = @($kimiLowChecks | ForEach-Object { [string]$_.Key })
    $script:ActiveProvider = 'Codex'

    $script:ActiveProvider = 'DeepSeek'
    Set-ExpandedState -Expanded $true -Immediate
    Update-UsageView -Snapshot (Get-DeepSeekDemoSnapshot)
    $window.UpdateLayout()
    $deepSeekExpandedLabelVisible = (
        [string]$WindowLabel.Visibility -eq 'Collapsed' -and
        [string]$ExpandedWindowLabel.Visibility -eq 'Visible'
    )
    $deepSeekLabelBottom = $ExpandedWindowLabel.TranslatePoint(
        (New-Object Windows.Point(0, $ExpandedWindowLabel.ActualHeight)),
        $CompactHit
    ).Y
    $deepSeekProgressTop = $ProgressTrack.TranslatePoint(
        (New-Object Windows.Point(0, 0)),
        $CompactHit
    ).Y
    $deepSeekLabelProgressGap = $deepSeekProgressTop - $deepSeekLabelBottom
    Set-ExpandedState -Expanded $false -Immediate
    $script:ActiveProvider = 'Codex'

    $lastSnapshotBeforeFallback = $script:LastSnapshot
    $historyCountBeforeFallback = @($script:UsageHistoryCache).Count
    $staleFallbackSnapshot = New-UsageFallbackSnapshot `
        -Snapshot $script:LastSnapshot `
        -Reason '官方接口暂时不可用'
    $staleFallbackSnapshot.SampledAt = [DateTimeOffset]::Now.AddMinutes(-15)
    Update-UsageView -Snapshot $staleFallbackSnapshot -DisplayOnly
    $fallbackProvenanceDisplayed = (
        [string]$SourceText.Text -match
            '显示上次数据（15 分钟前）.*官方接口暂时不可用' -and
        [string]$SampleTime.Text -match '15 分钟前'
    )
    $displayOnlyPreservedHistory = (
        [object]::ReferenceEquals(
            $lastSnapshotBeforeFallback,
            $script:LastSnapshot
        ) -and
        @($script:UsageHistoryCache).Count -eq $historyCountBeforeFallback
    )

    # Kimi「在 WSL 中使用」开关探针：菜单可见性与勾选态、设置持久化往返、
    # WSL 数据根解析（合成目录，不依赖真实 WSL）以及无数据时的语义。
    # 探针期间钉住解析缓存与环境变量，结束前恢复原值，避免污染其他探针。
    $kimiUseWslBeforeProbe = [bool]$script:KimiUseWsl
    $kimiWslCacheBeforeProbe = $script:KimiWslDataRootCache
    $kimiWslResolvedBeforeProbe = [bool]$script:KimiWslDataRootResolved
    $kimiCodeHomeBeforeProbe = [string]$env:KIMI_CODE_HOME
    $kimiWslProbeTemp = Join-Path ([IO.Path]::GetTempPath()) (
        'rmf-kimi-wsl-{0}' -f [Guid]::NewGuid().ToString('N')
    )
    $kimiWslMenuVisibleOnlyForKimi = $false
    $kimiWslCheckedStatesSynced = $false
    $kimiWslSettingRoundTrip = $false
    $kimiWslLegacyRestoreDefaultsFalse = $false
    $kimiWslHomeCandidateHit = $false
    $kimiWslRootCandidateHit = $false
    $kimiWslEmptyBaseReturnsNull = $false
    $kimiWslResolutionCached = $false
    $kimiWslEnvOverrideWins = $false
    $kimiWslMissingDataSemantics = $false
    $kimiWslCredentialSourceLabeled = $false
    try {
        $env:KIMI_CODE_HOME = ''

        # 菜单可见性：开关决定「本机读取」与本地记录从哪里读，任何数据源下都
        # 可见，勾选态跟随开关。托盘菜单项由 TrayHost.ps1 创建，而该组件在本
        # 诊断组件之后才加载，存在时才一并断言。
        $trayKimiWslAvailable = ($null -ne $script:TrayKimiWslItem)
        $script:ActiveProvider = 'DeepSeek'
        Sync-ProviderMenuState
        $kimiWslVisibleForDeepSeek = (
            [string]$script:KimiWslMenuItem.Visibility -eq 'Visible' -and
            (
                -not $trayKimiWslAvailable -or
                [bool]$script:TrayKimiWslItem.Visible
            )
        )
        $script:ActiveProvider = 'Codex'
        Sync-ProviderMenuState
        $kimiWslVisibleForCodex = (
            [string]$script:KimiWslMenuItem.Visibility -eq 'Visible' -and
            (
                -not $trayKimiWslAvailable -or
                [bool]$script:TrayKimiWslItem.Visible
            )
        )
        $script:ActiveProvider = 'Kimi'
        Sync-ProviderMenuState
        $kimiWslVisibleForKimi = (
            [string]$script:KimiWslMenuItem.Visibility -eq 'Visible' -and
            (
                -not $trayKimiWslAvailable -or
                [bool]$script:TrayKimiWslItem.Visible
            )
        )
        $kimiWslMenuVisibleOnlyForKimi = (
            $kimiWslVisibleForDeepSeek -and
            $kimiWslVisibleForCodex -and
            $kimiWslVisibleForKimi
        )
        # 切回非 Kimi 再切换开关，避免触发真实 Kimi 刷新。
        $script:ActiveProvider = 'Codex'
        Set-KimiUseWsl -Enabled $true
        $kimiWslCheckedStatesSynced = (
            [bool]$script:KimiUseWsl -and
            [bool]$script:KimiWslMenuItem.IsChecked -and
            (
                -not $trayKimiWslAvailable -or
                [bool]$script:TrayKimiWslItem.Checked
            )
        )

        # 设置往返：快照与 JSON 保留字段，Restore 恢复勾选，旧格式回退默认。
        $kimiWslSnapshot = Get-AppSettingsSnapshot
        $kimiWslSnapshotJson = ConvertTo-SettingsJson -Snapshot $kimiWslSnapshot
        $kimiWslRestoreFile = Join-Path $kimiWslProbeTemp 'settings.json'
        [void](New-Item -ItemType Directory -Path $kimiWslProbeTemp -Force)
        Set-Content -LiteralPath $kimiWslRestoreFile `
            -Value $kimiWslSnapshotJson -Encoding UTF8
        $script:KimiUseWsl = $false
        Restore-Settings -Path $kimiWslRestoreFile
        $kimiWslSettingRoundTrip = (
            [bool](ConvertFrom-Json $kimiWslSnapshotJson).KimiUseWsl -and
            [bool]$script:KimiUseWsl
        )
        Set-Content -LiteralPath $kimiWslRestoreFile -Value '{}' -Encoding UTF8
        $script:KimiUseWsl = $false
        Restore-Settings -Path $kimiWslRestoreFile
        $kimiWslLegacyRestoreDefaultsFalse = (-not [bool]$script:KimiUseWsl)

        # 数据根解析单元探针：合成 home/root 候选、空目录与缓存语义。
        $wslHomeBase = Join-Path $kimiWslProbeTemp 'home-base'
        $wslRootBase = Join-Path $kimiWslProbeTemp 'root-base'
        $wslEmptyBase = Join-Path $kimiWslProbeTemp 'empty-base'
        [void](New-Item -ItemType Directory -Force -Path (
            Join-Path $wslHomeBase 'home\testuser\.kimi-code'
        ))
        Set-Content -LiteralPath (
            Join-Path $wslHomeBase 'home\testuser\.kimi-code\config.toml'
        ) -Value 'default_model = "k2"' -Encoding UTF8
        [void](New-Item -ItemType Directory -Force -Path (
            Join-Path $wslRootBase 'root\.kimi-code\credentials'
        ))
        Set-Content -LiteralPath (
            Join-Path $wslRootBase 'root\.kimi-code\credentials\x.json'
        ) -Value '{}' -Encoding UTF8
        [void](New-Item -ItemType Directory -Force -Path $wslEmptyBase)
        $kimiWslHomeCandidateHit = (
            (Resolve-KimiWslDataRootFromBase -BasePath $wslHomeBase) -eq
                (Join-Path $wslHomeBase 'home\testuser\.kimi-code')
        )
        $kimiWslRootCandidateHit = (
            (Resolve-KimiWslDataRootFromBase -BasePath $wslRootBase) -eq
                (Join-Path $wslRootBase 'root\.kimi-code')
        )
        $kimiWslEmptyBaseReturnsNull = (
            $null -eq (Resolve-KimiWslDataRootFromBase -BasePath $wslEmptyBase)
        )
        $script:KimiWslDataRootCache = $null
        $script:KimiWslDataRootResolved = $false
        $firstResolvedRoot = Resolve-KimiWslDataRoot
        $secondResolvedRoot = Resolve-KimiWslDataRoot
        $kimiWslResolutionCached = (
            $script:KimiWslDataRootResolved -and
            $secondResolvedRoot -eq $firstResolvedRoot
        )

        # 显式 KIMI_CODE_HOME 始终优先于 WSL 解析。
        $script:KimiUseWsl = $true
        $script:KimiWslDataRootCache = $wslHomeBase
        $script:KimiWslDataRootResolved = $true
        $env:KIMI_CODE_HOME = $wslRootBase
        $kimiWslEnvOverrideWins = ((Get-KimiCodeDataRoot) -eq $wslRootBase)
        $env:KIMI_CODE_HOME = ''

        # WSL 模式下凭证来源标注：合成 config.toml 提供 API Key。
        $wslConfigBase = Join-Path $kimiWslProbeTemp 'config-base'
        [void](New-Item -ItemType Directory -Force -Path (
            Join-Path $wslConfigBase '.kimi-code'
        ))
        Set-Content -LiteralPath (
            Join-Path $wslConfigBase '.kimi-code\config.toml'
        ) -Value (
            "[providers.test]`n" +
            "base_url = `"https://api.kimi.com/coding/v1`"`n" +
            "api_key = `"sk-wsl-probe-1234`"`n"
        ) -Encoding UTF8
        $script:KimiWslDataRootCache = Join-Path $wslConfigBase '.kimi-code'
        $kimiWslCredential = Get-KimiCredential
        $kimiWslCredentialSourceLabeled = (
            [string]$kimiWslCredential.Source -eq 'Kimi Code CLI（WSL config.toml）'
        )

        # 勾选后 WSL 无数据：显示未知/暂无记录，不回退 Windows、不伪装数据。
        $script:KimiWslDataRootCache = $null
        $kimiWslNullRoot = ($null -eq (Get-KimiCodeDataRoot))
        $kimiWslEmptyUsage = Get-KimiLocalUsage
        $kimiWslEmptyCredential = Get-KimiCredential
        $kimiWslMissingDataSemantics = (
            $kimiWslNullRoot -and
            [string]$kimiWslEmptyUsage.Model -eq '暂无本地记录' -and
            [double]$kimiWslEmptyUsage.TodayTokens -eq 0 -and
            [string]$kimiWslEmptyCredential.AutoSource -eq ''
        )
    }
    finally {
        $env:KIMI_CODE_HOME = $kimiCodeHomeBeforeProbe
        $script:ActiveProvider = 'Codex'
        Set-KimiUseWsl -Enabled $kimiUseWslBeforeProbe
        $script:KimiWslDataRootCache = $kimiWslCacheBeforeProbe
        $script:KimiWslDataRootResolved = $kimiWslResolvedBeforeProbe
        Sync-ProviderMenuState
        if (Test-Path -LiteralPath $kimiWslProbeTemp) {
            Remove-Item -LiteralPath $kimiWslProbeTemp -Recurse -Force
        }
    }

    $appearanceModesWork = $false
    $savedAppearanceModeForProbe = [string]$script:AppearanceMode
    try {
        Set-AppearanceMode -Mode 'Dark' -SkipSave
        Set-ExpandedState -Expanded $true -Immediate
        Update-UsageView -Snapshot $plusSnapshot -DisplayOnly
        $window.UpdateLayout()
        $darkItemCheckedCount = 0
        foreach ($mItem in @($script:AppearanceDarkMenuItems)) {
            if ($mItem -is [Windows.Controls.MenuItem]) { if ($mItem.IsChecked) { $darkItemCheckedCount++ } }
            else { if ($mItem.Checked) { $darkItemCheckedCount++ } }
        }
        $lightItemCheckedInDark = 0
        foreach ($mItem in @($script:AppearanceLightMenuItems)) {
            if ($mItem -is [Windows.Controls.MenuItem]) { if ($mItem.IsChecked) { $lightItemCheckedInDark++ } }
            else { if ($mItem.Checked) { $lightItemCheckedInDark++ } }
        }
        $darkPass = (
            $script:AppearanceMode -eq 'Dark' -and
            ([Windows.Media.SolidColorBrush]$window.Resources['Surface']).Color.ToString() -eq '#FF171D1A' -and
            ([Windows.Media.SolidColorBrush]$window.Resources['TextPrimary']).Color.ToString() -eq '#FFECEFEA' -and
            ([Windows.Media.SolidColorBrush]$RemainingValue.Foreground).Color.ToString() -eq '#FFECEFEA' -and
            $darkItemCheckedCount -eq @($script:AppearanceDarkMenuItems).Count -and
            $lightItemCheckedInDark -eq 0 -and
            $TokenSummaryCard.ActualHeight -gt 30 -and
            $window.ActualHeight -gt 500
        )
        Set-AppearanceMode -Mode 'Light' -SkipSave
        Update-UsageView -Snapshot $plusSnapshot -DisplayOnly
        $window.UpdateLayout()
        $lightItemCheckedCount = 0
        foreach ($mItem in @($script:AppearanceLightMenuItems)) {
            if ($mItem -is [Windows.Controls.MenuItem]) { if ($mItem.IsChecked) { $lightItemCheckedCount++ } }
            else { if ($mItem.Checked) { $lightItemCheckedCount++ } }
        }
        $lightPass = (
            $script:AppearanceMode -eq 'Light' -and
            ([Windows.Media.SolidColorBrush]$window.Resources['Surface']).Color.ToString() -eq '#FFFCFCFA' -and
            ([Windows.Media.SolidColorBrush]$RemainingValue.Foreground).Color.ToString() -eq '#FF1C211E' -and
            $lightItemCheckedCount -eq @($script:AppearanceLightMenuItems).Count
        )
        $appearanceModesWork = ($darkPass -and $lightPass)
    }
    finally {
        Set-AppearanceMode -Mode $savedAppearanceModeForProbe -SkipSave
    }

    $result = [pscustomobject]@{
        VersionText = [string]$AppVersionText.Text
        AppearanceModesWork = $appearanceModesWork
        FooterTextAligned = $footerTextAligned
        ExpandedWidth = $expandedWidth
        ExpandedHeight = $expandedHeight
        ExpandedVisibility = $expandedVisibility
        SingleInstanceUserScoped = $singleInstanceScoped
        DeactivationCallbackObserved = $script:DeactivationCallbackObserved
        ReentrantCallbackObserved = $script:ReentrantCallbackObserved
        TaskViewHidden = $taskViewHidden
        TrayIconWidth = $trayIconWidth
        TrayIconHeight = $trayIconHeight
        UpperClampedRemaining = $upperClampedRemaining
        UpperClampedUsed = $upperClampedUsed
        LowerClampedRemaining = $lowerClampedRemaining
        LowerClampedUsed = $lowerClampedUsed
        FractionalProgressRemaining = $fractionalProgressRemaining
        FractionalProgressUsed = $fractionalProgressUsed
        FractionalBlendRed = $fractionalBlend.R
        CodexSettingsVisibility = $codexSettingsVisibility
        DeepSeekSettingsVisibility = $deepSeekSettingsVisibility
        KimiSettingsVisibility = $kimiSettingsVisibility
        KimiCodexAccessVisibility = $kimiCodexAccessVisibility
        CodexProfileHeader = $codexProfileHeader
        DeepSeekProfileHeader = $deepSeekProfileHeader
        KimiProfileHeader = $kimiProfileHeader
        CodexWslVisibility = $codexWslVisibility
        DeepSeekWslVisibility = $deepSeekWslVisibility
        KimiWslVisibility = $kimiWslVisibility
        KimiSourceChecked = $kimiSourceChecked
        KimiWslMenuVisibleOnlyForKimi = $kimiWslMenuVisibleOnlyForKimi
        KimiWslCheckedStatesSynced = $kimiWslCheckedStatesSynced
        KimiWslSettingRoundTrip = $kimiWslSettingRoundTrip
        KimiWslLegacyRestoreDefaultsFalse = $kimiWslLegacyRestoreDefaultsFalse
        KimiWslHomeCandidateHit = $kimiWslHomeCandidateHit
        KimiWslRootCandidateHit = $kimiWslRootCandidateHit
        KimiWslEmptyBaseReturnsNull = $kimiWslEmptyBaseReturnsNull
        KimiWslResolutionCached = $kimiWslResolutionCached
        KimiWslEnvOverrideWins = $kimiWslEnvOverrideWins
        KimiWslMissingDataSemantics = $kimiWslMissingDataSemantics
        KimiWslCredentialSourceLabeled = $kimiWslCredentialSourceLabeled
        KimiCompactValue = $kimiCompactValue
        KimiCompactSuffix = $kimiCompactSuffix
        KimiLabel = $kimiLabel
        KimiQuotaPanelVisible = $kimiQuotaPanelVisible
        KimiMetricPanelVisible = $kimiMetricPanelVisible
        KimiWeeklyBandText = $kimiWeeklyBandText
        KimiSecondaryLabel = $kimiSecondaryLabel
        KimiWeeklySecondaryBandText = $kimiWeeklySecondaryBandText
        KimiFiveHourBandVisible = $kimiFiveHourBandVisible
        KimiMonthlyBandVisible = $kimiMonthlyBandVisible
        KimiWeeklyBandVisible = $kimiWeeklyBandVisible
        KimiMonthlyOnlyLabel = $kimiMonthlyOnlyLabel
        KimiMonthlyOnlyValue = $kimiMonthlyOnlyValue
        KimiMonthlyOnlyTrendTitle = $kimiMonthlyOnlyTrendTitle
        KimiMonthlyOnlyPanelVisible = $kimiMonthlyOnlyPanelVisible
        KimiMonthlyDepletedLabel = $kimiMonthlyDepletedLabel
        KimiMonthlyDepletedValue = $kimiMonthlyDepletedValue
        KimiLowAlertMenuText = $kimiLowAlertMenuText
        KimiLowCheckTitles = $kimiLowCheckTitles
        KimiLowCheckKeys = $kimiLowCheckKeys
        KimiPlanBadge = $kimiPlanBadge
        KimiBreakdownTitle = $kimiBreakdownTitle
        KimiExpandedHeight = $kimiExpandedHeight
        KimiWeeklyBandGridRow = $kimiWeeklyBandGridRow
        KimiMonthlyBandGridRow = $kimiMonthlyBandGridRow
        KimiWeeklyTitleText = $kimiWeeklyTitleText
        KimiMonthlyTitleText = $kimiMonthlyTitleText
        KimiWeeklyRemainingText = $kimiWeeklyRemainingText
        KimiMonthlyRemainingText = $kimiMonthlyRemainingText
        KimiHeaderBarRemainingPercent = $kimiHeaderBarRemainingPercent
        KimiWeeklyBarRemainingPercent = $kimiWeeklyBarRemainingPercent
        KimiMonthlyBarRemainingPercent = $kimiMonthlyBarRemainingPercent
        KimiQuotaBandsFitInsideCard = $kimiQuotaBandsFitInsideCard
        KimiLiveHeaderLabel = $kimiLiveHeaderLabel
        KimiLiveHeaderValue = $kimiLiveHeaderValue
        KimiLiveHeaderBarPercent = $kimiLiveHeaderBarPercent
        KimiLiveWeeklyTitle = $kimiLiveWeeklyTitle
        KimiLiveWeeklyRemaining = $kimiLiveWeeklyRemaining
        KimiLiveWeeklyBarPercent = $kimiLiveWeeklyBarPercent
        KimiLiveMonthlyTitle = $kimiLiveMonthlyTitle
        KimiLiveMonthlyRemaining = $kimiLiveMonthlyRemaining
        KimiLiveMonthlyBarPercent = $kimiLiveMonthlyBarPercent
        KimiLiveFiveHourBandVisible = $kimiLiveFiveHourBandVisible
        KimiLiveQuotaLayoutReady = $kimiLiveQuotaLayoutReady
        KimiLiveExpandedHeight = $kimiLiveExpandedHeight
        DeepSeekExpandedLabelVisible = $deepSeekExpandedLabelVisible
        DeepSeekLabelProgressGap = $deepSeekLabelProgressGap
        DeepSeekCompactValue = $deepSeekCompactValue
        DeepSeekCompactSuffix = $deepSeekCompactSuffix
        DeepSeekLabel = $deepSeekLabel
        DeepSeekTodaySpendText = $deepSeekTodaySpendText
        DeepSeekMonthSpendText = $deepSeekMonthSpendText
        DeepSeekTodaySpendHint = $deepSeekTodaySpendHint
        DeepSeekMonthSpendHint = $deepSeekMonthSpendHint
        DeepSeekMetricTitle = $deepSeekMetricTitle
        DeepSeekTodayTokenValue = $deepSeekTodayTokenValue
        DeepSeekMonthlyTokenValue = $deepSeekMonthlyTokenValue
        DeepSeekProgressRemaining = $deepSeekProgressRemaining
        DeepSeekProgressUsed = $deepSeekProgressUsed
        DeepSeekBalanceCompactValue = $deepSeekBalanceCompactValue
        DeepSeekBalanceCompactSuffix = $deepSeekBalanceCompactSuffix
        DeepSeekBalanceCompactLabel = $deepSeekBalanceCompactLabel
        DeepSeekNoBudgetProgressRemaining = $deepSeekNoBudgetProgressRemaining
        DeepSeekNoBudgetProgressUsed = $deepSeekNoBudgetProgressUsed
        MetricValueFontFamilies = $metricValueFontFamilies
        MetricValueFontSizes = $metricValueFontSizes
        MetricValueFontWeights = $metricValueFontWeights
        RemainingProgressStar = $RemainingProgressColumn.Width.Value
        UsedProgressStar = $UsedProgressColumn.Width.Value
        ReopenedWidth = $reopenedWidth
        ReopenedHeight = $reopenedHeight
        ReopenedVisibility = $reopenedVisibility
        InactiveWidth = $inactiveWidth
        InactiveHeight = $inactiveHeight
        InactiveVisibility = $inactiveVisibility
        InactiveLeft = $inactiveLeft
        InactiveTop = $inactiveTop
        ActivationRevealedEdgeDock = $activationRevealedEdgeDock
        EdgeRailHitTest = $hiddenRailHitTest
        EdgeRailAlpha = $hiddenRailAlpha
        EdgeDepletedMaskOpaque = $depletedMaskOpaque
        EdgeDepletedMaskNeutralGray = $depletedMaskNeutralGray
        EdgeEnvironmentResynced = $edgeEnvironmentResynced
        EdgeTrackInset = $edgeTrackInset
        EdgeTrackTrailingInset = $edgeTrackTrailingInset
        EdgeTrackWidth = $UltraProgressTrack.ActualWidth
        EdgeTrackFlush = ($edgeTrackFlushInPanel -and $edgeGapStableAcrossCycles)
        EdgeEnergyContainedByOutline = $energyContainedByOutline
        EdgeEnergyInsets = @(
            $energyFillOrigin.X,
            $energyFillOrigin.Y,
            $energyFillRightInset,
            $energyFillBottomInset
        )
        EdgeOutlineThickness = @(
            $outlineThickness.Left,
            $outlineThickness.Top,
            $outlineThickness.Right,
            $outlineThickness.Bottom
        )
        EdgeOutlineCorners = @(
            $outlineCorners.TopLeft,
            $outlineCorners.TopRight,
            $outlineCorners.BottomRight,
            $outlineCorners.BottomLeft
        )
        EdgePixelAlignedAcrossCycles = $edgePixelAlignedAcrossCycles
        AnimatedEdgePixelAligned = $animatedEdgePixelAligned
        AnimatedRevealPixelAligned = $animatedRevealPixelAligned
        HoverTimerRevealedEdgeDock = $hoverTimerRevealedEdgeDock
        HoverRevealPixelAligned = $hoverRevealPixelAligned
        MaximumEdgePixelGap = (
            @(
                $edgePixelGapSamples +
                $animatedEdgePixelGapSamples +
                $animatedRevealPixelGapSamples
            ) |
                Measure-Object -Maximum
        ).Maximum
        EdgeRevealHitWidth = $edgeRevealHitWidth
        EdgeSpacingStable = $edgeSpacingStable
        EdgeGapStableAcrossCycles = $edgeGapStableAcrossCycles
        EdgeDockAnchorStable = $edgeDockAnchorStable
        HiddenSurfaceAlpha = $hiddenSurfaceAlpha
        Trend5HText = $Trend5HText.Text
        CompactHeaderRestored = $compactHeaderRestored
        ExpandedHeaderHierarchy = $expandedHeaderHierarchy
        CollapseControlInWindowCorner = $collapseControlInWindowCorner
        TokenSummaryVisualReady = $tokenSummaryVisualReady
        AlertKeysIsolateQuotaPeriods = $alertKeysIsolateQuotaPeriods
        AlertKeysIsolateAccounts = $alertKeysIsolateAccounts
        Trend7Text = $Trend7Text.Text
        Trend5HPointCount = $trend5HPointCount
        Trend7PointCount = $trend7PointCount
        Trend5HMetaText = $trend5HMetaTextValue
        Trend7MetaText = $trend7MetaTextValue
        TrendTimeAxisAligned = $trendTimeAxisAligned
        ResetTrendUiStartsAccumulating = $resetTrendUiStartsAccumulating
        MultipleResetTrendSegmentsRendered = $multipleResetTrendSegmentsRendered
        DynamicTrendVisualsCleared = $dynamicTrendVisualsCleared
        TrendCardsFollowQuotaPalette = $trendCardsFollowQuotaPalette
        ProQuotaLayoutReady = $proQuotaLayoutReady
        PlusMissingFiveHourRemainsUnknown = $plusMissingFiveHourRemainsUnknown
        PlusWeeklyOnlyDoesNotDriveMonitoring = $plusWeeklyOnlyDoesNotDriveMonitoring
        PlusFiveHourWinsConflictingQuotaValues = $plusFiveHourWinsConflictingQuotaValues
        PlusWeeklyDepletedBindsHeaderToWeekly = $plusWeeklyDepletedBindsHeaderToWeekly
        PlusWeeklyDepletedPreservesPrimaryQuotaChannel = $plusWeeklyDepletedPreservesPrimaryQuotaChannel
        PlusWeeklyDepletedKeepsResetAtOnPrimaryChannel = $plusWeeklyDepletedKeepsResetAtOnPrimaryChannel
        PlusWeeklyDepletedKeepsTrendOnFiveHour = $plusWeeklyDepletedKeepsTrendOnFiveHour
        PlusWeeklyDepletedNeutralGrayIsKnownZero = $plusWeeklyDepletedNeutralGrayIsKnownZero
        PlusWeeklyDepletedKeepsPlusExpandedHeight = $plusWeeklyDepletedKeepsPlusExpandedHeight
        PlusWeeklyDepletedTrayTextUsesWeekly = $plusWeeklyDepletedTrayTextUsesWeekly
        PlusPartialWeeklyKeepsFiveHourHeader = $plusPartialWeeklyKeepsFiveHourHeader
        PlusWeeklyUnavailableKeepsFiveHourHeader = $plusWeeklyUnavailableKeepsFiveHourHeader
        PlusFiveHourUnknownWithHealthyWeeklyKeepsUnknownHeader = $plusFiveHourUnknownWithHealthyWeeklyKeepsUnknownHeader
        ProDowngradedWeeklyKeepsWeeklyHeader = $proDowngradedWeeklyKeepsWeeklyHeader
        ProMaxKeepsWeeklyHeader = $proMaxKeepsWeeklyHeader
        PredictionText = $PredictionText.Text
        RapidDropStatusText = $rapidDropStatusTextValue
        StartupLocalRapidSuppressed = $startupLocalRapidSuppressed
        StartupOfficialRapidSuppressed = $startupOfficialRapidSuppressed
        LocalPreviewRapidSuppressed = $localPreviewRapidSuppressed
        ContinuousRapidDropDetected = $continuousRapidDropDetected
        ContinuityGapReset = $continuityGapReset
        StartupSnapshotMessagesReady = $startupSnapshotMessagesReady
        TrendRapidDropGap = $trendRapidDropGap
        UsageHistoryError = $script:LastUsageHistoryError
        LowAlertMenuChecked = [bool]$script:LowAlertsMenuItem.IsChecked
        LowAlertThresholdMenuText = $lowAlertThresholdMenuText
        UsageAlertSettingsMenuText = $usageAlertSettingsMenuText
        UsageAlertSettingsMenuHeader = $usageAlertSettingsMenuHeader
        LowAlertThresholdPersisted = (
            [double]$lowAlertSettingsSnapshot.LowRemainingThreshold -eq 35
        )
        AutoUpdateSettingPersisted = (
            $null -ne $lowAlertSettingsSnapshot.PSObject.Properties[
                'AutoUpdateEnabled'
            ] -and
            [bool]$lowAlertSettingsSnapshot.AutoUpdateEnabled -eq
                [bool]$script:AutoUpdateEnabled
        )
        RapidDropSettingsPersisted = (
            [bool]$lowAlertSettingsSnapshot.RapidDropAlertsEnabled -and
            [int]$lowAlertSettingsSnapshot.RapidDropWindowMinutes -eq 45 -and
            [double]$lowAlertSettingsSnapshot.CodexRapidDropPercent -eq 12.5 -and
            [string]$lowAlertSettingsSnapshot.DeepSeekRapidDropMode -eq 'Amount' -and
            [double]$lowAlertSettingsSnapshot.DeepSeekRapidDropPercent -eq 11.5 -and
            [double]$lowAlertSettingsSnapshot.DeepSeekRapidDropAmount -eq 8.5 -and
            [double]$lowAlertSettingsSnapshot.AlertSettings.Codex.LowFiveHourThreshold -eq 35 -and
            [double]$lowAlertSettingsSnapshot.AlertSettings.Codex.RapidWeeklyPercent -eq 9.5 -and
            [double]$lowAlertSettingsSnapshot.AlertSettings.DeepSeek.LowAmountThreshold -eq 8.5
        )
        AlertSettingsIsolateProviders = $alertSettingsIsolateProviders
        AlertSettingsRoundTripPreservesNestedBlock = (
            $alertSettingsRoundTripPreservesNestedBlock
        )
        LowAlertThresholdDialogQuotaRows = $lowAlertThresholdDialogQuotaRows
        LowAlertChecksSplitPerWindow = $lowAlertChecksSplitPerWindow
        WindowThresholdsAreIndependent = $windowThresholdsAreIndependent
        DeepSeekLowChecksSplit = $deepSeekLowChecksSplit
        RapidDropWindowsSplitPerQuota = $rapidDropWindowsSplitPerQuota
        RapidDropStatusBeforeSettings = $rapidDropStatusBeforeSettings
        RapidDropStatusAfterSettings = $rapidDropStatusAfterSettings
        RapidDropStatusWhenDisabled = $rapidDropStatusWhenDisabled
        RapidDropStatusWhenReenabled = $rapidDropStatusWhenReenabled
        RapidDropStatusUpdatedImmediately = (
            [string]::Equals(
                $rapidDropStatusBeforeSettings,
                '5 小时 30 分钟内下降 1pp · 阈值 10pp',
                [StringComparison]::Ordinal
            ) -and
            [string]::Equals(
                $rapidDropStatusAfterSettings,
                '5 小时 45 分钟内下降 1pp · 阈值 12.5pp',
                [StringComparison]::Ordinal
            )
        )
        RapidDropDisabledShowsHourlyChange = [string]::Equals(
            $rapidDropStatusWhenDisabled,
            '5 小时 1 小时内下降 5pp',
            [StringComparison]::Ordinal
        )
        RapidDropReenabledRestoresConfiguredWindow = [string]::Equals(
            $rapidDropStatusWhenReenabled,
            '5 小时 45 分钟内下降 1pp · 阈值 12.5pp',
            [StringComparison]::Ordinal
        )
        FallbackProvenanceDisplayed = $fallbackProvenanceDisplayed
        DisplayOnlyPreservedHistory = $displayOnlyPreservedHistory
        LowAlertThresholdInvalidFallback = (
            (ConvertTo-LowRemainingThreshold `
                -Value 'invalid' `
                -Fallback 20) -eq 20
        )
        LowAlertThresholdDialogReady = $lowAlertThresholdDialogReady
        Width = $window.Width
        Height = $window.Height
        DetailsVisibility = [string]$DetailsPanel.Visibility
        RestoredLeft = $window.Left
        RestoredTop = $window.Top
        AnchorLeft = $anchorLeft
        AnchorTop = $anchorTop
    }
    $window.Close()
    $result | ConvertTo-Json
    $script:RmfStopLoading = $true
    return
}
