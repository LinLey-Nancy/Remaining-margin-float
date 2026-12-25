function New-EmptyUsageSnapshot {
    # The three empty states share one blank data area and differ only in the
    # status line: no configuration at all stays silent, a missing credential or
    # an undecryptable key says so.
    param([string]$Message = '')

    return [pscustomobject][ordered]@{
        ProviderId = ''
        AccountId = ''
        Available = $false
        IsEmptyState = $true
        Fault = ''
        HasProgress = $false
        RemainingPercent = 0
        WindowLabel = ''
        Plan = ''
        AccountName = ''
        AccountEmail = ''
        SampledAt = Get-Date
        Status = $Message
        Source = $Message
        TodayTokens = 0
        InputTokens = 0
        OutputTokens = 0
        CachedTokens = 0
        CacheHitPercent = 0
        ContextPercent = 0
        ResetAt = $null
        ResetDate = ''
        ResetCountdown = ''
        ResetCount = ''
    }
}

function Assert-UsageSnapshotContract {
    param($Snapshot)

    if (-not $Snapshot) {
        throw 'Usage provider returned an empty snapshot.'
    }

    $requiredProperties = @(
        'ProviderId',
        'Available',
        'HasProgress',
        'RemainingPercent',
        'WindowLabel',
        'Plan',
        'AccountName',
        'AccountEmail',
        'SampledAt',
        'Status',
        'Source'
    )
    $missingProperties = @(
        $requiredProperties | Where-Object {
            -not $Snapshot.PSObject.Properties[$_]
        }
    )
    if ($missingProperties.Count -gt 0) {
        throw (
            'Usage provider snapshot is missing required properties: ' +
            ($missingProperties -join ', ')
        )
    }
}

function Format-UsageSnapshotAge {
    param([double]$AgeSeconds)

    $seconds = [Math]::Max(0, $AgeSeconds)
    if ($seconds -lt 90) { return '刚刚' }
    if ($seconds -lt 3600) {
        return '{0} 分钟前' -f [Math]::Max(
            1,
            [Math]::Floor($seconds / 60)
        )
    }
    if ($seconds -lt 86400) {
        return '{0} 小时前' -f [Math]::Max(
            1,
            [Math]::Floor($seconds / 3600)
        )
    }
    return '{0} 天前' -f [Math]::Max(
        1,
        [Math]::Floor($seconds / 86400)
    )
}

function Get-ObjectPropertyValue {
    # The headless history repair exits before provider modules are loaded.
    param(
        $Object,
        [string]$Name,
        $Default = $null
    )

    if ($null -eq $Object) { return $Default }
    $property = $Object.PSObject.Properties[$Name]
    if ($property) { return $property.Value }
    return $Default
}

function Get-QuotaPeriodLabel {
    param([string]$Period)

    switch ($Period) {
        'Weekly' { return '每周' }
        'Monthly' { return '每月' }
        default { return '5 小时' }
    }
}

function Get-QuotaPeriodFieldPrefix {
    # Snapshot fields keep the historical FiveHour / Weekly names. The long
    # quota window of every provider is stored under the Weekly* fields even
    # when the provider reports it as a monthly window (Kimi Code).
    param([string]$Period)

    if ([string]$Period -eq 'FiveHour') { return 'FiveHour' }
    return 'Weekly'
}

function Get-SnapshotSecondaryPeriod {
    # The long quota window is weekly for Codex and monthly for Kimi Code.
    # Snapshots restored from older Kimi versions do not carry SecondaryPeriod
    # and were weekly data, so they stay labelled as weekly until refreshed.
    param($Snapshot)

    if ($Snapshot -and $Snapshot.PSObject.Properties['SecondaryPeriod']) {
        $value = [string]$Snapshot.SecondaryPeriod
        if ($value -in @('Weekly', 'Monthly')) { return $value }
    }
    return 'Weekly'
}

function Get-UsageSnapshotFreshness {
    param(
        $Snapshot,
        [DateTimeOffset]$Now = [DateTimeOffset]::Now,
        [int]$DelayedAfterSeconds = 120,
        [int]$StaleAfterSeconds = 600
    )

    if (-not $Snapshot -or -not $Snapshot.PSObject.Properties['SampledAt']) {
        return [pscustomobject]@{
            State = 'Unknown'
            AgeSeconds = $null
            AgeText = '时间未知'
            IsStale = $false
        }
    }
    $sampledAt = [DateTimeOffset]$Snapshot.SampledAt
    $ageSeconds = [Math]::Max(
        0,
        ($Now.ToUniversalTime() - $sampledAt.ToUniversalTime()).TotalSeconds
    )
    $state = if (-not [bool]$Snapshot.Available) {
        'Unavailable'
    }
    elseif ($ageSeconds -gt $StaleAfterSeconds) {
        'Stale'
    }
    elseif ($ageSeconds -gt $DelayedAfterSeconds) {
        'Delayed'
    }
    else {
        'Fresh'
    }
    return [pscustomobject]@{
        State = $state
        AgeSeconds = [Math]::Round($ageSeconds, 1)
        AgeText = Format-UsageSnapshotAge -AgeSeconds $ageSeconds
        IsStale = $state -eq 'Stale'
    }
}

function Get-CodexCurrentUsageOverride {
    param(
        $OfficialUsage = $script:CodexOfficialUsageCache,
        [DateTimeOffset]$Now = [DateTimeOffset]::Now
    )

    if (-not $OfficialUsage) { return $null }
    $nowUnixSeconds = $Now.ToUnixTimeSeconds()
    $fiveHourWindow = Get-ObjectPropertyValue `
        -Object $OfficialUsage `
        -Name 'FiveHourWindow'
    $weeklyWindow = Get-ObjectPropertyValue `
        -Object $OfficialUsage `
        -Name 'WeeklyWindow'
    if ($fiveHourWindow -and [long]$fiveHourWindow.ResetsAt -le $nowUnixSeconds) {
        $fiveHourWindow = $null
    }
    if ($weeklyWindow -and [long]$weeklyWindow.ResetsAt -le $nowUnixSeconds) {
        $weeklyWindow = $null
    }

    $planType = [string]$OfficialUsage.PlanType
    $primaryPeriod = Get-CodexPrimaryQuotaPeriod -PlanType $planType
    if (
        [string]::IsNullOrWhiteSpace($planType) -and
        -not $fiveHourWindow -and
        $weeklyWindow
    ) {
        $primaryPeriod = 'Weekly'
    }
    $primaryWindow = if ($primaryPeriod -eq 'Weekly') {
        $weeklyWindow
    } else {
        $fiveHourWindow
    }
    if (-not $primaryWindow) {
        # Preserve compatibility with pre-1.9.0 cached objects that did not
        # expose named quota windows.
        if (-not $fiveHourWindow -and -not $weeklyWindow) {
            $legacyResetsAt = [long](Get-ObjectPropertyValue `
                -Object $OfficialUsage `
                -Name 'ResetsAt' `
                -Default 0)
            if ($legacyResetsAt -gt $nowUnixSeconds) {
                $primaryWindow = [pscustomobject]@{
                    UsedPercent = [double]$OfficialUsage.UsedPercent
                    WindowMinutes = [int]$OfficialUsage.WindowMinutes
                    ResetsAt = $legacyResetsAt
                }
            }
        }
        if (-not $primaryWindow) { return $null }
    }

    return [pscustomobject]@{
        UsedPercent = [double]$primaryWindow.UsedPercent
        WindowMinutes = [int]$primaryWindow.WindowMinutes
        ResetsAt = [long]$primaryWindow.ResetsAt
        FiveHourWindow = $fiveHourWindow
        WeeklyWindow = $weeklyWindow
        PlanType = $planType
        SampledAt = [DateTimeOffset]$OfficialUsage.SampledAt
        IsCached = $true
    }
}

function New-UsageFallbackSnapshot {
    param(
        $Snapshot,
        [string]$Reason
    )

    if (-not $Snapshot) { return $null }
    $fallback = $Snapshot.PSObject.Copy()
    $fallback | Add-Member `
        -NotePropertyName IsFallback `
        -NotePropertyValue $true `
        -Force
    $fallback | Add-Member `
        -NotePropertyName FallbackReason `
        -NotePropertyValue $Reason `
        -Force
    return $fallback
}

function Test-TransientRefreshFailure {
    param([int]$StatusCode)

    return (
        $StatusCode -eq 0 -or
        $StatusCode -in @(408, 425, 429, 500, 502, 503, 504)
    )
}

function Get-RefreshRetryDelaySeconds {
    param(
        [int]$Attempt,
        [double]$ServerDelaySeconds = 0,
        [double]$MaximumSeconds = 30
    )

    $exponentialDelay = [Math]::Pow(
        2,
        [Math]::Max(0, $Attempt - 1)
    )
    return [Math]::Min(
        $MaximumSeconds,
        [Math]::Max(1, [Math]::Max($exponentialDelay, $ServerDelaySeconds))
    )
}
