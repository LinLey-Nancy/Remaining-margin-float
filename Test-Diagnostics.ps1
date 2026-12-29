param(
    [string]$ScriptPath = (Join-Path $PSScriptRoot 'src\RemainingMarginFloat.ps1')
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

# Every probe runs against a throwaway data root. The shipped app may be open
# and persisting its own settings, and the probes write settings, the spend
# ledger and usage history; sharing the live root makes assertions flaky and
# would overwrite the user's real preferences.
$diagnosticDataRoot = [IO.Path]::GetFullPath(
    (Join-Path ([IO.Path]::GetTempPath()) (
        'RmfDiagnostics-{0}' -f [Guid]::NewGuid().ToString('N')
    ))
)
$diagnosticLocalAppData = Join-Path $diagnosticDataRoot 'LocalAppData'
[void][IO.Directory]::CreateDirectory($diagnosticLocalAppData)
$env:LOCALAPPDATA = $diagnosticLocalAppData

$resolvedScriptPath = [IO.Path]::GetFullPath($ScriptPath)
if (-not (Test-Path -LiteralPath $resolvedScriptPath -PathType Leaf)) {
    throw "Application script is missing: $resolvedScriptPath"
}

# Read the shipped version instead of hard-coding it, so a release bump cannot
# silently invalidate the version label check.
$versionFile = Join-Path $PSScriptRoot 'VERSION'
if (-not (Test-Path -LiteralPath $versionFile -PathType Leaf)) {
    throw "VERSION file is missing: $versionFile"
}
$expectedVersionLabel = 'v' + (Get-Content -LiteralPath $versionFile -Raw).Trim()

function Invoke-JsonDiagnostic {
    param([string]$Name)

    $output = @(
        & powershell.exe -NoProfile -NonInteractive -STA `
            -File $resolvedScriptPath "-$Name" 2>&1
    )
    if ($LASTEXITCODE -ne 0) {
        throw "Diagnostic $Name failed:`n$($output -join [Environment]::NewLine)"
    }
    try {
        return ($output -join [Environment]::NewLine) | ConvertFrom-Json
    }
    catch {
        throw "Diagnostic $Name did not return valid JSON: $($_.Exception.Message)"
    }
}

function Assert-Diagnostic {
    param(
        [bool]$Condition,
        [string]$Message
    )

    if (-not $Condition) {
        throw "Diagnostic assertion failed: $Message"
    }
}

function Invoke-EmptyProfilePerformanceDiagnostic {
    $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
    $profileRoot = [IO.Path]::GetFullPath(
        (Join-Path $tempRoot (
            'RemainingMarginFloat.EmptyProfile.{0}.{1}' -f
                $PID,
                [Guid]::NewGuid().ToString('N')
        ))
    )
    if (-not $profileRoot.StartsWith(
        $tempRoot,
        [StringComparison]::OrdinalIgnoreCase
    )) {
        throw 'Empty-profile diagnostic escaped the temporary directory.'
    }

    $previousUserProfile = $env:USERPROFILE
    try {
        [void](New-Item `
            -ItemType Directory `
            -Path (Join-Path $profileRoot '.codex\sessions') `
            -Force)
        [void](New-Item `
            -ItemType Directory `
            -Path (Join-Path $profileRoot '.claude\projects') `
            -Force)
        $env:USERPROFILE = $profileRoot
        return Invoke-JsonDiagnostic -Name 'CheckRefreshPerformance'
    }
    finally {
        $env:USERPROFILE = $previousUserProfile
        if (
            (Test-Path -LiteralPath $profileRoot) -and
            $profileRoot.StartsWith(
                $tempRoot,
                [StringComparison]::OrdinalIgnoreCase
            )
        ) {
            Remove-Item -LiteralPath $profileRoot -Recurse -Force
        }
    }
}

& powershell.exe -NoProfile -File (Join-Path $PSScriptRoot 'Test-Themes.ps1') -ScriptPath $resolvedScriptPath
if ($LASTEXITCODE -ne 0) { throw 'Theme diagnostics failed.' }

$configProfiles = Invoke-JsonDiagnostic -Name 'CheckConfigProfiles'
& powershell.exe -NoProfile -NonInteractive -STA -File (Join-Path $PSScriptRoot 'Test-ConfigProfileDialogs.ps1') -ScriptPath $resolvedScriptPath
if ($LASTEXITCODE -ne 0) { throw 'Configuration dialog regression checks failed.' }
Assert-Diagnostic -Condition (
    [string]$configProfiles.KimiDefault -eq 'https://api.kimi.com/coding/v1' -and
    [string]$configProfiles.KimiTrimsTrailingSlash -eq 'https://api.kimi.com/coding/v1' -and
    [string]$configProfiles.KimiAddsScheme -eq 'https://api.kimi.com/coding/v1' -and
    [string]$configProfiles.KimiAddsVersion -eq 'https://relay.example.com/v1' -and
    [string]$configProfiles.KimiKeepsHttp -eq 'http://127.0.0.1:8080/coding/v1' -and
    [string]$configProfiles.DeepSeekDefault -eq 'https://api.deepseek.com' -and
    [string]$configProfiles.DeepSeekStripsAnthropic -eq 'https://api.deepseek.com' -and
    [string]$configProfiles.DeepSeekStripsVersion -eq 'https://api.deepseek.com' -and
    [bool]$configProfiles.DeepSeekRejectsBadScheme
) -Message 'Interface address normalization'
Assert-Diagnostic -Condition (
    [bool]$configProfiles.AddedKeyRoundTrip -and
    [string]$configProfiles.AddedHint -eq '0000' -and
    [string]$configProfiles.AddedBaseUrl -eq 'https://api.kimi.com/coding/v1' -and
    [bool]$configProfiles.ShortKeyRejected -and
    [bool]$configProfiles.EmptyLabelRejected
) -Message 'Saved configuration is written and validated'
Assert-Diagnostic -Condition (
    [bool]$configProfiles.DuplicateLabelRejected -and
    [string]$configProfiles.DuplicateLabelMessage -match '配置已存在'
) -Message 'Duplicate configuration names are rejected with a readable message'
Assert-Diagnostic -Condition (
    [string]$configProfiles.UpdatedLabel -eq '个人号' -and
    [bool]$configProfiles.UpdatedKeyKeptWhenBlank -and
    [bool]$configProfiles.UpdatedKeyReplacedWhenTyped
) -Message 'Editing a configuration keeps the key unless the user retypes it'
Assert-Diagnostic -Condition (
    [bool]$configProfiles.AutoIsVirtualAndFirst -and
    [bool]$configProfiles.AutoNotPersisted -and
    [bool]$configProfiles.RemoveAutoRejected -and
    [bool]$configProfiles.RemoveSucceeds
) -Message 'The local-read profile is virtual and cannot be edited or deleted'
Assert-Diagnostic -Condition (
    [bool]$configProfiles.ResolvedFallsBackToAuto -and
    [bool]$configProfiles.ResolvedHonoursSelection -and
    [bool]$configProfiles.ResolvedAfterDeletion -and
    [bool]$configProfiles.ProfileOverridesLocalCli
) -Message 'The selected configuration outranks the locally detected one'
Assert-Diagnostic -Condition (
    [bool]$configProfiles.AutoCredentialFallsBackToSavedProfile -and
    [bool]$configProfiles.PersistedIdResolvesMissingSelection
) -Message 'A rejected local credential falls back to a saved profile without ghost account ids'
Assert-Diagnostic -Condition (
    [bool]$configProfiles.CorruptedDocumentFallsBack -and
    [bool]$configProfiles.MigrationCreatesOneEntry -and
    [bool]$configProfiles.MigrationIsIdempotent -and
    [bool]$configProfiles.MigrationKeepsKey -and
    [string]$configProfiles.MigrationLabel -eq '配置 1'
) -Message 'Legacy single-slot keys migrate once and survive a damaged document'
Assert-Diagnostic -Condition (
    [bool]$configProfiles.LegacyHistoryAdoptedByFirstProfile -and
    [bool]$configProfiles.LegacyHistoryDroppedOnceProfileHasOwn -and
    [bool]$configProfiles.LedgerIsolatesAccounts -and
    [bool]$configProfiles.StateHistoryIsolatesAccounts
) -Message 'History, spend ledger and state snapshots are isolated per account'
Assert-Diagnostic -Condition (
    [string]$configProfiles.BudgetOverLimit -match '已超' -and
    [string]$configProfiles.BudgetUnderLimit -match '还能用' -and
    [bool]$configProfiles.BudgetUnsetIsInert -and
    [bool]$configProfiles.BudgetKeyIncludesAccount -and
    [bool]$configProfiles.BudgetExceededFlag -and
    [bool]$configProfiles.BudgetNotExceededFlag
) -Message 'The budget baseline is evaluated per quota window and per account'
Assert-Diagnostic -Condition (
    [bool]$configProfiles.DeepSeekBudgetAmountPreserved -and
    [bool]$configProfiles.DeepSeekBudgetUsesMonthlySpend -and
    [bool]$configProfiles.DeepSeekBudgetRowVisible
) -Message 'DeepSeek monetary budgets keep their amount, compare monthly spend and render'
Assert-Diagnostic -Condition (
    [bool]$configProfiles.EmptySnapshotIsBlank -and
    [bool]$configProfiles.EmptyFaultShowsStatusOnly
) -Message 'The blank state renders without content and only reports faults'
Assert-Diagnostic -Condition (
    [bool]$configProfiles.DetectionReadsClaudeSettings -and
    [bool]$configProfiles.DetectionStripsAnthropicSuffix -and
    [int]$configProfiles.KimiDetectionCount -ge 1
) -Message 'Detecting existing local configuration reads the CLI and Claude Code files'

# ConvertFrom-Json hands a top-level array back as a single object, so the
# steps have to be enumerated before they can be counted.
$multiAccount = @(
    foreach ($step in (Invoke-JsonDiagnostic -Name 'CheckMultiAccountSimulation')) {
        $step
    }
)
$multiAccountFailures = @(
    $multiAccount | Where-Object { -not $_.Passed }
)
Assert-Diagnostic -Condition (
    $multiAccount.Count -ge 20 -and
    $multiAccountFailures.Count -eq 0
) -Message (
    'Simulated user journey: ' + (
        @($multiAccountFailures | ForEach-Object {
            '{0}({1})' -f $_.Step, $_.Detail
        }) -join '; '
    )
)

$codex = Invoke-JsonDiagnostic -Name 'CheckCodexRateLimitSelection'
foreach ($property in $codex.PSObject.Properties) {
    if ($property.Value -is [bool]) {
        Assert-Diagnostic -Condition $property.Value -Message (
            "CheckCodexRateLimitSelection.$($property.Name)"
        )
    }
}
Assert-Diagnostic -Condition ($codex.SelectedUsedPercent -eq 22) `
    -Message 'Codex selected used percent'
Assert-Diagnostic -Condition ($codex.SelectedResetAt -eq 1893459600) `
    -Message 'Codex selected reset timestamp'

$contracts = Invoke-JsonDiagnostic -Name 'CheckProviderContracts'
Assert-Diagnostic -Condition (
    [Math]::Abs([double]$contracts.CodexUsedPercent - 18) -lt 0.0001 -and
    $contracts.CodexWindowMinutes -eq 300 -and
    $contracts.CodexFiveHourUsedPercent -eq 18 -and
    $contracts.CodexWeeklyUsedPercent -eq 37 -and
    $contracts.CodexPlan -eq 'prolite'
) -Message 'Codex official response contract fixture'
Assert-Diagnostic -Condition (
    $contracts.CodexPlusPrimaryPeriod -eq 'FiveHour' -and
    $contracts.CodexProPrimaryPeriod -eq 'Weekly' -and
    $contracts.CodexProLitePrimaryPeriod -eq 'Weekly' -and
    @($contracts.CodexProAliasPeriods | Where-Object { $_ -ne 'Weekly' }).Count -eq 0
) -Message 'Codex plan selects the correct primary quota period'
Assert-Diagnostic -Condition (
    $contracts.CodexSnapshotPrimaryPeriod -eq 'Weekly' -and
    $contracts.CodexSnapshotRemainingPercent -eq 63 -and
    $contracts.CodexSnapshotFiveHourUsedPercent -eq 18 -and
    $contracts.CodexSnapshotFiveHourRemainingPercent -eq 82 -and
    $contracts.CodexSnapshotWeeklyUsedPercent -eq 37 -and
    $contracts.CodexSnapshotWeeklyRemainingPercent -eq 63
) -Message 'Codex snapshot preserves both quota windows for Pro'
Assert-Diagnostic -Condition (
    [bool]$contracts.CodexProWithoutWeeklyRemainsUnknown
) -Message 'Codex Pro does not fall back to five-hour quota when weekly data is missing'
Assert-Diagnostic -Condition (
    $contracts.CodexProMaxPrimaryPeriod -eq 'Weekly' -and
    @($contracts.CodexProMaxAliasPeriods | Where-Object { $_ -ne 'Weekly' }).Count -eq 0 -and
    $contracts.CodexProMaxLabel -eq 'Pro Max'
) -Message 'Codex Pro Max selects the weekly primary quota period'
Assert-Diagnostic -Condition (
    [bool]$contracts.CodexProMaxSnapshotUsesWeekly
) -Message 'Codex Pro Max presents the weekly window instead of the five-hour window'
Assert-Diagnostic -Condition (
    [bool]$contracts.CodexProMaxWithoutWeeklyRemainsUnknown
) -Message 'Codex Pro Max does not fall back to five-hour quota when weekly data is missing'
Assert-Diagnostic -Condition (
    [bool]$contracts.CodexBlankPlanWeeklyUsesWeekly
) -Message 'A weekly-only Codex payload without plan_type still uses its weekly window'
Assert-Diagnostic -Condition (
    [bool]$contracts.CodexNonFiniteQuotaValuesRejected
) -Message 'Codex quota parser rejects non-finite percentage and duration values'
Assert-Diagnostic -Condition (
    [bool]$contracts.ProCacheIgnoresExpiredFiveHourWindow
) -Message 'Codex Pro cache validity follows the weekly quota window'
Assert-Diagnostic -Condition (
    $contracts.DeepSeekEventCount -eq 2 -and
    $contracts.DeepSeekPrimaryTokens -eq 3000000 -and
    [Math]::Abs([double]$contracts.DeepSeekPrimaryCostCny - 9.025) -lt 0.0001
) -Message 'DeepSeek log and pricing contract fixture'
Assert-Diagnostic -Condition (
    [bool]$contracts.DeepSeekAvailable -and
    [Math]::Abs([double]$contracts.DeepSeekBalance - 86.4) -lt 0.0001 -and
    $contracts.DeepSeekBudgetPercent -eq 72
) -Message 'DeepSeek balance response contract fixture'
Assert-Diagnostic -Condition (
    $contracts.PricingSchemaVersion -eq 1 -and
    $contracts.PricingCurrency -eq 'CNY'
) -Message 'DeepSeek versioned pricing catalog'
Assert-Diagnostic -Condition (
    [Math]::Abs([double]$contracts.KimiFiveHourUsedPercent - 10) -lt 0.0001 -and
    [Math]::Abs([double]$contracts.KimiSecondaryUsedPercent - 20) -lt 0.0001 -and
    [string]$contracts.KimiSecondaryPeriod -eq 'Monthly' -and
    [int]$contracts.KimiSecondaryWindowMinutes -eq 43200 -and
    $contracts.KimiPlan -eq 'LEVEL_ADVANCED' -and
    $contracts.KimiPlanLabel -eq 'Advanced'
) -Message 'Kimi official usages response contract fixture'
Assert-Diagnostic -Condition (
    $contracts.KimiSnapshotPrimaryPeriod -eq 'FiveHour' -and
    $contracts.KimiSnapshotRemainingPercent -eq 90 -and
    $contracts.KimiSnapshotFiveHourRemainingPercent -eq 90 -and
    $contracts.KimiSnapshotSecondaryRemainingPercent -eq 80 -and
    $contracts.KimiSnapshotSecondaryPeriod -eq 'Monthly' -and
    [bool]$contracts.KimiDualLongWindows -and
    [bool]$contracts.KimiDualSnapshotWindows
) -Message 'Kimi snapshot preserves both quota windows plus the legacy weekly window'
Assert-Diagnostic -Condition (
    [bool]$contracts.KimiNonFiniteQuotaValuesRejected
) -Message 'Kimi quota parser rejects non-finite and malformed values'
Assert-Diagnostic -Condition (
    [bool]$contracts.KimiCacheDropsExpiredWindows
) -Message 'Kimi cached usage is discarded after quota windows expire'
Assert-Diagnostic -Condition (
    [bool]$contracts.KimiMonthTotalFallback -and
    [bool]$contracts.KimiMonthlyOnlyPrimary -and
    [bool]$contracts.KimiMalformedMonthFallsBack
) -Message 'Kimi monthly quota fallback and monthly-only primary window'

Assert-Diagnostic -Condition (
    [bool]$contracts.KimiUsagesSummaryFallback -and
    [bool]$contracts.KimiUsagesWeeklyFallback
) -Message 'Kimi usages summary keeps quota windows when limits are absent (legacy weekly fallback)'
Assert-Diagnostic -Condition (
    [bool]$contracts.KimiRemainingOnlyWeeklyParsed -and
    [bool]$contracts.KimiRemainingWindowScalingAndValidation
) -Message 'Kimi weekly remaining/limit parsing for usage summary without used field'

Assert-Diagnostic -Condition (
    [bool]$contracts.KimiLimitsPreferredOverUsagesSummary -and
    [bool]$contracts.KimiMalformedUsagesSummaryRejected
) -Message 'Kimi limits precedence and malformed usages summary rejection'
Assert-Diagnostic -Condition (
    $contracts.KimiWireEventCount -eq 2 -and
    $contracts.KimiWireLatestTokens -eq 108010 -and
    $contracts.KimiWireLatestModel -eq 'kimi-for-coding/k3'
) -Message 'Kimi wire.jsonl usage records contract fixture'
Assert-Diagnostic -Condition (
    [bool]$contracts.KimiConfigPrefersExplicitProviderOverManaged -and
    [bool]$contracts.KimiConfigManagedProviderUsedWhenOnlyOption -and
    [bool]$contracts.KimiConfigEmptySelectionReturnsNull
) -Message 'Kimi config.toml provider selection prefers explicit entries over desktop managed ones'
foreach ($propertyName in @(
    'FreshnessStatesClassified'
    'FallbackSnapshotPreservesSample'
    'CurrentOfficialUsagePreferred'
    'ExpiredOfficialUsageFallsBackToLocal'
    'TransientRefreshFailuresClassified'
    'RefreshRetryBackoffBounded'
)) {
    Assert-Diagnostic `
        -Condition ([bool]$contracts.$propertyName) `
        -Message "ProviderContracts.$propertyName"
}

$performance = Invoke-JsonDiagnostic -Name 'CheckRefreshPerformance'
Assert-Diagnostic -Condition (
    $performance.MeasurementCount -eq 3 -and
    [double]$performance.ColdReadMs -ge 0 -and
    [double]$performance.WarmReadMs -ge 0
) -Message 'Codex local refresh performance baseline'
Assert-Diagnostic -Condition (
    $performance.DeepSeekMeasurementCount -eq 3 -and
    [double]$performance.DeepSeekColdReadMs -ge 0 -and
    [double]$performance.DeepSeekWarmReadMs -ge 0
) -Message 'DeepSeek local refresh performance baseline'
Assert-Diagnostic -Condition (
    $performance.TailSyntheticFileBytes -eq 8MB -and
    $performance.HeadSyntheticFileBytes -eq 8MB -and
    [bool]$performance.TailOnlyPayloadSelected -and
    [bool]$performance.HeadOnlyPayloadIgnored -and
    [bool]$performance.HeadOnlyRateLimitIgnored
) -Message 'Codex bounded session tail regression'
Assert-Diagnostic -Condition (
    [bool]$performance.DeepSeekAggregateCacheHit -and
    [bool]$performance.DeepSeekAggregateCacheInvalidated
) -Message 'DeepSeek aggregate cache invalidation'

$emptyProfilePerformance = Invoke-EmptyProfilePerformanceDiagnostic
Assert-Diagnostic -Condition (
    $emptyProfilePerformance.SessionFileCount -eq 0 -and
    $emptyProfilePerformance.SessionBytes -eq 0 -and
    $emptyProfilePerformance.DeepSeekFileCount -eq 0 -and
    $emptyProfilePerformance.DeepSeekBytes -eq 0 -and
    $emptyProfilePerformance.TailSyntheticFileBytes -eq 8MB -and
    $emptyProfilePerformance.HeadSyntheticFileBytes -eq 8MB -and
    [bool]$emptyProfilePerformance.TailOnlyPayloadSelected -and
    [bool]$emptyProfilePerformance.HeadOnlyPayloadIgnored -and
    [bool]$emptyProfilePerformance.HeadOnlyRateLimitIgnored
) -Message 'Empty-profile refresh performance regression'

$deepSeek = Invoke-JsonDiagnostic -Name 'CheckDeepSeekData'
Assert-Diagnostic -Condition ([bool]$deepSeek.Available) -Message 'DeepSeek availability'
Assert-Diagnostic -Condition ([bool]$deepSeek.SecureStorageRoundTrip) `
    -Message 'DeepSeek DPAPI round trip'
Assert-Diagnostic -Condition ($deepSeek.DedupedUsageTokens -eq 40) `
    -Message 'DeepSeek duplicate token handling'
Assert-Diagnostic -Condition ($deepSeek.DedupedUsageMessages -eq 1) `
    -Message 'DeepSeek duplicate message handling'
Assert-Diagnostic -Condition ($deepSeek.ParserUsageTokens -eq 424) `
    -Message 'DeepSeek usage parser'
Assert-Diagnostic -Condition (
    [Math]::Abs([double]$deepSeek.PricingUsageCostCny - 9.025) -lt 0.0001
) -Message 'DeepSeek price calculation'
Assert-Diagnostic -Condition ([bool]$deepSeek.ClaudeModelLogIgnored) `
    -Message 'DeepSeek Claude model log ignored'
Assert-Diagnostic -Condition ([bool]$deepSeek.DshUsageExcludesClaudeModel) `
    -Message 'dsh usage excludes Claude model sessions'
Assert-Diagnostic -Condition ($deepSeek.DshUsageTokens -eq 160) `
    -Message 'dsh usage token totals'
Assert-Diagnostic -Condition ($deepSeek.DshUsageLastTurnTokens -eq 27) `
    -Message 'dsh usage last turn'
Assert-Diagnostic -Condition ($deepSeek.DshUsageModel -eq 'deepseek-flash') `
    -Message 'dsh usage model'

$stateHistory = Invoke-JsonDiagnostic -Name 'CheckStateHistory'
foreach ($propertyName in @(
    'RoundTrip'
    'ContentDeduplicated'
    'RollingRetentionApplied'
    'EncryptedAtRest'
    'CurrentIndexWritten'
    'CorruptLatestFallback'
    'CorruptManifestFallback'
    'LegacyStateAdopted'
    'OwnStateWinsOverNewerLegacy'
    'LargeLegacyRestoreFast'
    'LargeLegacyIncrementalSaveFast'
    'LegacyManifestUntouched'
    'TemporaryFilesCleaned'
)) {
    Assert-Diagnostic -Condition ([bool]$stateHistory.$propertyName) `
        -Message "StateHistory.$propertyName"
}

$runtimeLog = Invoke-JsonDiagnostic -Name 'CheckRuntimeLog'
foreach ($property in $runtimeLog.PSObject.Properties) {
    if ($property.Value -is [bool]) {
        Assert-Diagnostic -Condition $property.Value -Message (
            "RuntimeLog.$($property.Name)"
        )
    }
}

$history = Invoke-JsonDiagnostic -Name 'CheckUsageHistory'
Assert-Diagnostic -Condition ($history.Trend5HChange -eq -20) `
    -Message '5-hour history trend'
Assert-Diagnostic -Condition ($history.Trend7Change -eq -20) `
    -Message '7-day history trend'
Assert-Diagnostic -Condition (
    $history.DepletionStatus -eq 'Depleting' -and
    [Math]::Abs([double]$history.DepletionHours - 6) -lt 0.01
) -Message 'Depletion forecast'
Assert-Diagnostic -Condition ([bool]$history.ResetBoundaryRespected) `
    -Message 'Forecast reset boundary'
Assert-Diagnostic -Condition ([bool]$history.ResetJumpStartsNewSegment) `
    -Message 'Forecast reset segment'
Assert-Diagnostic -Condition ([bool]$history.StableUsageDetected) `
    -Message 'Stable usage forecast'
Assert-Diagnostic -Condition ([bool]$history.RecentAccelerationDetected) `
    -Message 'Forecast follows accelerated recent drop'
Assert-Diagnostic -Condition ([bool]$history.RecentNoiseIgnored) `
    -Message 'Forecast ignores sub-threshold recent noise'
Assert-Diagnostic -Condition (
    [bool]$history.TrendResetStartsNewBaseline -and
    [bool]$history.RollingWindowCarriesBoundary -and
    [bool]$history.MultipleResetUsesLatestBaseline -and
    [bool]$history.SubThresholdNoiseIgnored
) -Message 'Trend reset and rolling-window semantics'
Assert-Diagnostic -Condition (
    [bool]$history.GapResetRestartsAtCurrentValue -and
    [bool]$history.GapWithoutResetKeepsHistory -and
    [bool]$history.RecentResetKeepsSplitSegments
) -Message 'Stretched trend gap and reset anchoring'
Assert-Diagnostic -Condition (
    [bool]$history.MinuteSamplesRetained -and
    [bool]$history.ManualRefreshSampleRetained
) -Message 'Automatic and manual refresh sample retention'
Assert-Diagnostic -Condition (
    [bool]$history.LargeHistoryReadFast -and
    [bool]$history.LargeHistoryInsightsFast -and
    $history.LargeHistorySampleCount -eq 7200
) -Message 'Large usage-history read and insight performance'
Assert-Diagnostic -Condition ([bool]$history.LowThresholdCrossingDetected) `
    -Message 'Low threshold crossing'
Assert-Diagnostic -Condition ([bool]$history.RepeatedLowAlertSuppressed) `
    -Message 'Repeated low alert suppression'
Assert-Diagnostic -Condition (
    [bool]$history.CustomLowThresholdCrossingDetected
) -Message 'Custom low alert threshold crossing'
Assert-Diagnostic -Condition ([bool]$history.PersistenceRoundTrip) `
    -Message 'History persistence round trip'
Assert-Diagnostic -Condition ([bool]$history.RestartReloadRoundTrip) `
    -Message 'History restart reload round trip'
Assert-Diagnostic -Condition ([bool]$history.AccountHistoryIsolated) `
    -Message 'Usage history keeps accounts isolated through trend analysis and persistence'
Assert-Diagnostic -Condition ([bool]$history.LegacyHistoryMigration) `
    -Message 'Legacy history schema migration'
Assert-Diagnostic -Condition ([bool]$history.LegacyWeeklyCodexMigrated) `
    -Message 'Legacy weekly Codex history migration'
Assert-Diagnostic -Condition ([bool]$history.WeeklyQuotaHistoryIsolated) `
    -Message 'Explicit weekly Codex history remains isolated from five-hour data'
Assert-Diagnostic -Condition ([bool]$history.CalendarDateAligned) `
    -Message 'History local calendar date alignment'
Assert-Diagnostic -Condition ([bool]$history.ImportMergeRoundTrip) `
    -Message 'History import merge round trip'
Assert-Diagnostic -Condition ([bool]$history.InvalidImportRejected) `
    -Message 'Invalid history import rejection'
Assert-Diagnostic -Condition ([bool]$history.OversizedImportRejected) `
    -Message 'Oversized history import rejection'
Assert-Diagnostic -Condition ([bool]$history.FutureSampleExcluded) `
    -Message 'Future clock-skew sample exclusion'
Assert-Diagnostic -Condition ([bool]$history.DiagnosticRedaction) `
    -Message 'Runtime diagnostic redaction'
Assert-Diagnostic -Condition ([bool]$history.HistorySampleContainsNoAccountData) `
    -Message 'History privacy fields'
Assert-Diagnostic -Condition ([bool]$history.CodexRapidDropDetected) `
    -Message 'Codex rapid percentage drop detection'
Assert-Diagnostic -Condition ([bool]$history.CodexRapidDropThresholdRespected) `
    -Message 'Codex rapid drop custom threshold'
Assert-Diagnostic -Condition ([bool]$history.RapidDropUsesWindowStartSample) `
    -Message 'Rapid drop uses the window start sample instead of the peak'
Assert-Diagnostic -Condition ([bool]$history.CodexRapidDropRequiresProgress) `
    -Message 'Codex rapid drop progress requirement'
Assert-Diagnostic -Condition ([bool]$history.RapidDropTimeWindowRespected) `
    -Message 'Rapid drop custom time window'
Assert-Diagnostic -Condition ([bool]$history.DeepSeekAmountRapidDropDetected) `
    -Message 'DeepSeek rapid amount drop detection'
Assert-Diagnostic -Condition ([bool]$history.DeepSeekPercentRapidDropDetected) `
    -Message 'DeepSeek rapid percentage drop detection'
Assert-Diagnostic -Condition ([bool]$history.DeepSeekPercentRequiresBudget) `
    -Message 'DeepSeek percentage drop budget requirement'
Assert-Diagnostic -Condition ([bool]$history.DeepSeekDualMetricHistory) `
    -Message 'DeepSeek percentage and balance history'
Assert-Diagnostic -Condition ([bool]$history.FractionalHistoryPrecision) `
    -Message 'Fractional percentage and balance history precision'
Assert-Diagnostic -Condition (
    [bool]$history.RapidDropWindowValidation -and
    [bool]$history.RapidDropThresholdValidation
) -Message 'Rapid drop setting validation'

$placement = Invoke-JsonDiagnostic -Name 'CheckPlacement'
Assert-Diagnostic -Condition (
    $placement.Expanded.Left -eq 1520 -and
    $placement.Expanded.Top -eq 520 -and
    $placement.Restored.Left -eq $placement.Anchor.Left -and
    $placement.Restored.Top -eq $placement.Anchor.Top
) -Message 'Window placement and restoration'

$edge = Invoke-JsonDiagnostic -Name 'CheckEdgeDocking'
Assert-Diagnostic -Condition (
    $edge.LeftDetected -eq 'Left' -and
    $edge.RightDetected -eq 'Right' -and
    $null -eq $edge.CenterDetected -and
    $edge.LeftHidden -eq -66 -and
    $edge.RightHidden -eq 1906
) -Message 'Edge docking geometry'
Assert-Diagnostic -Condition (
    [bool]$edge.MultiDpiWorkAreaConverted -and
    [bool]$edge.TaskbarWorkAreaPreserved -and
    [bool]$edge.NegativeMonitorCoordinatesPreserved -and
    [bool]$edge.WorkAreaChangeDetected
) -Message 'Per-monitor DPI and taskbar work-area geometry'

$startup = Invoke-JsonDiagnostic -Name 'CheckStartup'
Assert-Diagnostic -Condition ($startup.Source -eq 'PowerShell') `
    -Message 'Source startup path'
Assert-Diagnostic -Condition (
    $startup.CommandLine -notmatch 'ExecutionPolicy\s+Bypass' -and
    $startup.CommandLine -notmatch 'WindowStyle\s+Hidden'
) -Message 'Source startup command policy'

$updates = Invoke-JsonDiagnostic -Name 'CheckUpdates'
foreach ($propertyName in @(
    'NewerVersionDetected'
    'CurrentVersionNotNewer'
    'InstallerSelected'
    'TrustedAssetUrlAccepted'
    'UntrustedAssetUrlRejected'
    'ChecksumParsed'
    'MultiLineChecksumRejected'
    'ByteHashVerified'
    'PayloadVerified'
    'PayloadMismatchRejected'
    'EmbeddedVersionMismatchRejected'
    'UnsignedInstallerNotAutoTrusted'
    'ReleaseStateStarted'
    'ReleaseStateCompleted'
    'RateLimitFallbackCompleted'
    'FallbackInstallerSelected'
    'UntrustedReleaseRedirectRejected'
    'DownloadStateStarted'
    'PartialDownloadFailureReset'
    'SuccessfulDownloadCompleted'
    'CancelledReleaseReset'
    'UnrestrictedAutoUpdateAllowed'
    'MeteredAutoUpdateDeferred'
    'RestrictedAutoUpdateBlocked'
    'SourceModeAutoUpdateRejected'
    'AutoDownloadIntentPreserved'
    'AutomaticInstallerArgumentsSafe'
    'AutomaticRestartRequested'
    'TransportFailureFallsBack'
    'CheckFailureBackoffScheduled'
    'ManualClickDuringBusyEscalated'
    'HtmlAssetListParsed'
    'HtmlAssetListMissingRejected'
    'InstallerSizeExactFalseAllowsRoundedSize'
    'InstallerSizeExactFalseStillVerifiesHash'
    'WatchdogResetAfterDeadline'
    'StreamingDownloadVerified'
    'StreamingDownloadProgressReported'
    'StreamingDownloadRetriedOnFailure'
)) {
    Assert-Diagnostic `
        -Condition ([bool]$updates.$propertyName) `
        -Message "CheckUpdates.$propertyName"
}
Assert-Diagnostic -Condition ($updates.Version -eq '1.8.0') `
    -Message 'Update release version'

$transitions = Invoke-JsonDiagnostic -Name 'CheckTransitions'
Assert-Diagnostic -Condition ($transitions.VersionText -eq $expectedVersionLabel) `
    -Message 'Expanded details version label'
Assert-Diagnostic -Condition ([bool]$transitions.SingleInstanceUserScoped) `
    -Message 'Per-user single-instance object names'
Assert-Diagnostic -Condition ([bool]$transitions.DeactivationCallbackObserved) `
    -Message 'Window deactivation callback'
Assert-Diagnostic -Condition ([bool]$transitions.ReentrantCallbackObserved) `
    -Message 'Reentrant event callback'
Assert-Diagnostic -Condition ([bool]$transitions.TaskViewHidden) `
    -Message 'Task view visibility'
Assert-Diagnostic -Condition (
    $transitions.ExpandedWidth -eq 400 -and
    $transitions.ExpandedHeight -eq 522 -and
    $transitions.ReopenedWidth -eq 400 -and
    $transitions.ReopenedHeight -eq 522 -and
    $transitions.InactiveWidth -eq 80 -and
    $transitions.InactiveHeight -eq 80 -and
    $transitions.ExpandedVisibility -eq 'Visible' -and
    $transitions.ReopenedVisibility -eq 'Visible' -and
    $transitions.InactiveVisibility -eq 'Collapsed'
) -Message 'Window transition states'
Assert-Diagnostic -Condition (
    $transitions.UpperClampedRemaining -eq 100 -and
    $transitions.UpperClampedUsed -eq 0 -and
    $transitions.LowerClampedRemaining -eq 0 -and
    $transitions.LowerClampedUsed -eq 100
) -Message 'Progress clamping'
Assert-Diagnostic -Condition (
    [Math]::Abs(
        [double]$transitions.FractionalProgressRemaining - 72.4
    ) -lt 0.0001 -and
    [Math]::Abs(
        [double]$transitions.FractionalProgressUsed - 27.6
    ) -lt 0.0001 -and
    $transitions.FractionalBlendRed -eq 128
) -Message 'Fractional progress and palette interpolation'
Assert-Diagnostic -Condition (
    $transitions.CodexSettingsVisibility -eq 'Collapsed' -and
    $transitions.DeepSeekSettingsVisibility -eq 'Visible'
) -Message 'Current-configuration row follows the active data source'
Assert-Diagnostic -Condition (
    $transitions.KimiSettingsVisibility -eq 'Visible' -and
    $transitions.KimiCodexAccessVisibility -eq 'Collapsed' -and
    [bool]$transitions.KimiSourceChecked
) -Message 'Kimi provider menu state'
Assert-Diagnostic -Condition (
    $transitions.CodexWslVisibility -eq 'Visible' -and
    $transitions.DeepSeekWslVisibility -eq 'Visible' -and
    $transitions.KimiWslVisibility -eq 'Visible'
) -Message 'The WSL switch stays visible for every data source'
Assert-Diagnostic -Condition (
    [string]$transitions.CodexProfileHeader -eq '当前配置：空' -and
    [string]$transitions.DeepSeekProfileHeader -match '^当前配置：' -and
    [string]$transitions.KimiProfileHeader -match '^当前配置：'
) -Message 'The current-configuration header names the live profile'
Assert-Diagnostic -Condition (
    [bool]$transitions.KimiWslMenuVisibleOnlyForKimi -and
    [bool]$transitions.KimiWslCheckedStatesSynced
) -Message 'Kimi WSL toggle menu visibility and check state sync'
Assert-Diagnostic -Condition (
    [bool]$transitions.KimiWslSettingRoundTrip -and
    [bool]$transitions.KimiWslLegacyRestoreDefaultsFalse
) -Message 'Kimi WSL setting persistence round trip'
Assert-Diagnostic -Condition (
    [bool]$transitions.KimiWslHomeCandidateHit -and
    [bool]$transitions.KimiWslRootCandidateHit -and
    [bool]$transitions.KimiWslEmptyBaseReturnsNull -and
    [bool]$transitions.KimiWslResolutionCached -and
    [bool]$transitions.KimiWslEnvOverrideWins
) -Message 'Kimi WSL data root resolution'
Assert-Diagnostic -Condition (
    [bool]$transitions.KimiWslMissingDataSemantics -and
    [bool]$transitions.KimiWslCredentialSourceLabeled
) -Message 'Kimi WSL missing-data semantics and credential source label'
Assert-Diagnostic -Condition (
    $transitions.KimiCompactValue -eq '90' -and
    $transitions.KimiCompactSuffix -eq '%' -and
    [string]$transitions.KimiLabel.StartsWith('5 ') -and
    $transitions.KimiQuotaPanelVisible -eq 'Visible' -and
    $transitions.KimiMetricPanelVisible -eq 'Collapsed' -and
    -not [string]::IsNullOrWhiteSpace([string]$transitions.KimiWeeklyBandText) -and
    [string]$transitions.KimiSecondaryLabel -eq '每月额度' -and
    [string]$transitions.KimiWeeklySecondaryBandText -match '后' -and
    $transitions.KimiFiveHourBandVisible -eq 'Collapsed' -and
    $transitions.KimiMonthlyBandVisible -eq 'Visible' -and
    $transitions.KimiWeeklyBandVisible -eq 'Visible' -and
    [int]$transitions.KimiWeeklyBandGridRow -eq 0 -and
    [int]$transitions.KimiMonthlyBandGridRow -eq 2 -and
    [string]$transitions.KimiWeeklyTitleText -eq '每周额度' -and
    [string]$transitions.KimiMonthlyTitleText -eq '每月额度' -and
    [string]$transitions.KimiWeeklyRemainingText -eq '91%' -and
    [string]$transitions.KimiMonthlyRemainingText -eq '98%' -and
    $transitions.KimiHeaderBarRemainingPercent -eq 90 -and
    $transitions.KimiWeeklyBarRemainingPercent -eq 91 -and
    $transitions.KimiMonthlyBarRemainingPercent -eq 98 -and
    [bool]$transitions.KimiQuotaBandsFitInsideCard -and
    [string]$transitions.KimiPlanBadge -eq 'Advanced' -and
    -not [string]::IsNullOrWhiteSpace([string]$transitions.KimiBreakdownTitle) -and
    $transitions.KimiExpandedHeight -eq 570
) -Message 'Kimi dual-window quota UI'
Assert-Diagnostic -Condition (
    [string]$transitions.KimiLiveHeaderLabel -eq '5 小时余量' -and
    [string]$transitions.KimiLiveHeaderValue -eq '83' -and
    [double]$transitions.KimiLiveHeaderBarPercent -eq 83 -and
    [string]$transitions.KimiLiveWeeklyTitle -eq '每周额度' -and
    [string]$transitions.KimiLiveWeeklyRemaining -eq '100%' -and
    [double]$transitions.KimiLiveWeeklyBarPercent -eq 100 -and
    [string]$transitions.KimiLiveMonthlyTitle -eq '每月额度' -and
    [string]$transitions.KimiLiveMonthlyRemaining -eq '68%' -and
    [double]$transitions.KimiLiveMonthlyBarPercent -eq 68 -and
    $transitions.KimiLiveFiveHourBandVisible -eq 'Collapsed' -and
    [bool]$transitions.KimiLiveQuotaLayoutReady -and
    $transitions.KimiLiveExpandedHeight -eq 570
) -Message 'Kimi live API payload binds 5-hour header and weekly/monthly card bars'
Assert-Diagnostic -Condition (
    $transitions.KimiMonthlyOnlyLabel -eq '每月余量' -and
    $transitions.KimiMonthlyOnlyValue -eq '65' -and
    $transitions.KimiMonthlyOnlyTrendTitle -eq '每月额度趋势' -and
    $transitions.KimiMonthlyOnlyPanelVisible -eq 'Collapsed'
) -Message 'Kimi monthly-only quota uses monthly labels'
Assert-Diagnostic -Condition (
    $transitions.KimiMonthlyDepletedLabel -eq '每月余量' -and
    $transitions.KimiMonthlyDepletedValue -eq '0'
) -Message 'Kimi depleted monthly quota binds the header'
Assert-Diagnostic -Condition (
    [string]$transitions.KimiLowAlertMenuText -match '每月' -and
    @($transitions.KimiLowCheckTitles | Where-Object { $_ -match '每月余量偏低' }).Count -eq 1 -and
    @($transitions.KimiLowCheckTitles | Where-Object { $_ -match '每周' }).Count -eq 0 -and
    @($transitions.KimiLowCheckKeys | Where-Object { $_ -match '\|Monthly\|Low$' }).Count -eq 1
) -Message 'Kimi monthly alert labels and keys'
Assert-Diagnostic -Condition (
    [bool]$transitions.DeepSeekExpandedLabelVisible -and
    [double]$transitions.DeepSeekLabelProgressGap -ge 0
) -Message 'DeepSeek expanded window label is not clipped'
Assert-Diagnostic -Condition (
    $transitions.DeepSeekCompactValue -eq '72' -and
    $transitions.DeepSeekCompactSuffix -eq '%' -and
    -not [string]::IsNullOrWhiteSpace([string]$transitions.DeepSeekLabel) -and
    [string]$transitions.DeepSeekMetricTitle -eq '今日花费' -and
    [string]$transitions.DeepSeekTodaySpendText -match '0\.58$' -and
    [string]$transitions.DeepSeekTodaySpendHint -eq '按余额变化统计' -and
    # The stub puts 1.78 on the first day of the month and 0.58 on today; on the
    # first of a month those collapse into one bucket holding only 0.58.
    [string]$transitions.DeepSeekMonthSpendText -match '(2\.36|0\.58)$' -and
    [string]$transitions.DeepSeekMonthSpendHint -eq '本月 1 日以来' -and
    $transitions.DeepSeekTodayTokenValue -eq '382.6K' -and
    $transitions.DeepSeekMonthlyTokenValue -eq '2.8M' -and
    $transitions.DeepSeekProgressRemaining -eq 72 -and
    $transitions.DeepSeekProgressUsed -eq 28
) -Message 'DeepSeek budget UI'
Assert-Diagnostic -Condition (
    $transitions.DeepSeekBalanceCompactValue -eq '86.4' -and
    $transitions.DeepSeekBalanceCompactSuffix -eq '' -and
    -not [string]::IsNullOrWhiteSpace(
        [string]$transitions.DeepSeekBalanceCompactLabel
    ) -and
    $transitions.DeepSeekNoBudgetProgressRemaining -eq 0 -and
    $transitions.DeepSeekNoBudgetProgressUsed -eq 100
) -Message 'DeepSeek balance-only UI'
Assert-Diagnostic -Condition (
    @($transitions.MetricValueFontFamilies).Count -eq 4 -and
    @($transitions.MetricValueFontFamilies | Where-Object {
        $_ -ne 'Segoe UI Variable Display'
    }).Count -eq 0 -and
    @($transitions.MetricValueFontSizes | Where-Object {
        [double]$_ -ne 21
    }).Count -eq 0 -and
    @($transitions.MetricValueFontWeights | Where-Object {
        $_ -ne 'SemiBold'
    }).Count -eq 0
) -Message 'Metric typography'
Assert-Diagnostic -Condition (
    [bool]$transitions.FooterTextAligned
) -Message 'Detail footer version and refresh text alignment'
$edgeEnergyInsets = @($transitions.EdgeEnergyInsets | ForEach-Object {
    [double]$_
})
Assert-Diagnostic -Condition (
    [bool]$transitions.ActivationRevealedEdgeDock -and
    [bool]$transitions.EdgeRailHitTest -and
    $transitions.EdgeRailAlpha -ge 8 -and
    [bool]$transitions.EdgeDepletedMaskOpaque -and
    [bool]$transitions.EdgeDepletedMaskNeutralGray -and
    [bool]$transitions.EdgeEnvironmentResynced -and
    $transitions.EdgeRevealHitWidth -eq 14 -and
    $transitions.EdgeTrackWidth -eq 12 -and
    [bool]$transitions.EdgeTrackFlush -and
    [bool]$transitions.EdgeEnergyContainedByOutline -and
    $edgeEnergyInsets.Count -eq 4 -and
    @($edgeEnergyInsets | Where-Object { $_ -le 0 }).Count -eq 0 -and
    [Math]::Abs($edgeEnergyInsets[0] + $edgeEnergyInsets[2] - 2) -lt 0.01 -and
    [Math]::Abs($edgeEnergyInsets[1] + $edgeEnergyInsets[3] - 2) -lt 0.01 -and
    @($transitions.EdgeOutlineThickness | Where-Object { $_ -ne 1 }).Count -eq 0 -and
    @($transitions.EdgeOutlineCorners | Where-Object { $_ -ne 2 }).Count -eq 0 -and
    [bool]$transitions.EdgePixelAlignedAcrossCycles -and
    [bool]$transitions.AnimatedEdgePixelAligned -and
    [bool]$transitions.AnimatedRevealPixelAligned -and
    [bool]$transitions.HoverTimerRevealedEdgeDock -and
    [bool]$transitions.HoverRevealPixelAligned -and
    $transitions.MaximumEdgePixelGap -eq 0 -and
    [bool]$transitions.EdgeSpacingStable -and
    [bool]$transitions.EdgeGapStableAcrossCycles -and
    [bool]$transitions.EdgeDockAnchorStable -and
    $transitions.HiddenSurfaceAlpha -eq 0
) -Message 'Edge transition behavior'
Assert-Diagnostic -Condition (
    [bool]$transitions.CompactHeaderRestored -and
    [bool]$transitions.ExpandedHeaderHierarchy
) -Message 'Expanded header alignment and font hierarchy'
Assert-Diagnostic -Condition (
    [bool]$transitions.CollapseControlInWindowCorner
) -Message 'Collapse control sits in the window corner clear of the account row'
Assert-Diagnostic -Condition ([bool]$transitions.TokenSummaryVisualReady) `
    -Message 'Token summary visual grouping'
Assert-Diagnostic -Condition ([bool]$transitions.AlertKeysIsolateQuotaPeriods) `
    -Message 'Codex alert deduplication isolates five-hour and weekly periods'
Assert-Diagnostic -Condition ([bool]$transitions.AlertKeysIsolateAccounts) `
    -Message 'Alert deduplication isolates separate accounts'

Assert-Diagnostic `
    -Condition (
        -not [string]::IsNullOrWhiteSpace([string]$transitions.Trend5HText) -and
        $transitions.Trend5HPointCount -ge 2 -and
        -not [string]::IsNullOrWhiteSpace(
            [string]$transitions.Trend5HMetaText
        )
    ) `
    -Message '5-hour trend UI'
Assert-Diagnostic `
    -Condition (
        -not [string]::IsNullOrWhiteSpace([string]$transitions.Trend7Text) -and
        $transitions.Trend7PointCount -ge 2 -and
        -not [string]::IsNullOrWhiteSpace(
            [string]$transitions.Trend7MetaText
        )
    ) `
    -Message '7-day trend UI'
Assert-Diagnostic `
    -Condition ([bool]$transitions.TrendCardsFollowQuotaPalette) `
    -Message 'Trend card backgrounds follow quota palette'
Assert-Diagnostic `
    -Condition ([bool]$transitions.ProQuotaLayoutReady) `
    -Message 'Codex Pro uses the weekly-only quota layout'
Assert-Diagnostic `
    -Condition ([bool]$transitions.PlusMissingFiveHourRemainsUnknown) `
    -Message 'Missing Codex Plus five-hour quota remains unknown'
Assert-Diagnostic `
    -Condition ([bool]$transitions.PlusWeeklyOnlyDoesNotDriveMonitoring) `
    -Message 'Weekly-only data does not drive Codex Plus monitoring'
Assert-Diagnostic `
    -Condition ([bool]$transitions.PlusFiveHourWinsConflictingQuotaValues) `
    -Message 'Five-hour quota wins conflicting Codex Plus values'
Assert-Diagnostic `
    -Condition ([bool]$transitions.PlusWeeklyDepletedBindsHeaderToWeekly) `
    -Message 'A depleted weekly quota drives the Codex Plus header'
Assert-Diagnostic `
    -Condition ([bool]$transitions.PlusWeeklyDepletedPreservesPrimaryQuotaChannel) `
    -Message 'Header binding does not move the primary quota channel'
Assert-Diagnostic `
    -Condition ([bool]$transitions.PlusWeeklyDepletedKeepsResetAtOnPrimaryChannel) `
    -Message 'Header binding keeps the snapshot reset on the primary channel'
Assert-Diagnostic `
    -Condition ([bool]$transitions.PlusWeeklyDepletedKeepsTrendOnFiveHour) `
    -Message 'Header binding keeps the trend on the five-hour channel'
Assert-Diagnostic `
    -Condition ([bool]$transitions.PlusWeeklyDepletedNeutralGrayIsKnownZero) `
    -Message 'A depleted but known quota stays distinct from an unknown quota'
Assert-Diagnostic `
    -Condition ([bool]$transitions.PlusWeeklyDepletedKeepsPlusExpandedHeight) `
    -Message 'Header binding does not change the expanded layout height'
Assert-Diagnostic `
    -Condition ([bool]$transitions.PlusWeeklyDepletedTrayTextUsesWeekly) `
    -Message 'Tray text follows the bound header quota'
Assert-Diagnostic `
    -Condition ([bool]$transitions.PlusPartialWeeklyKeepsFiveHourHeader) `
    -Message 'A partly used weekly quota does not drive the Codex Plus header'
Assert-Diagnostic `
    -Condition ([bool]$transitions.PlusWeeklyUnavailableKeepsFiveHourHeader) `
    -Message 'An unavailable weekly quota does not drive the Codex Plus header'
Assert-Diagnostic `
    -Condition ([bool]$transitions.PlusFiveHourUnknownWithHealthyWeeklyKeepsUnknownHeader) `
    -Message 'A missing five-hour quota stays unknown while weekly is healthy'
Assert-Diagnostic `
    -Condition ([bool]$transitions.ProDowngradedWeeklyKeepsWeeklyHeader) `
    -Message 'Codex Pro keeps the weekly header when five-hour is depleted'
Assert-Diagnostic `
    -Condition ([bool]$transitions.ProMaxKeepsWeeklyHeader) `
    -Message 'Codex Pro Max shows its plan badge and keeps the weekly header'
Assert-Diagnostic `
    -Condition ([bool]$transitions.TrendTimeAxisAligned) `
    -Message 'Trend chart uses elapsed-time x coordinates'
Assert-Diagnostic `
    -Condition ([bool]$transitions.ResetTrendUiStartsAccumulating) `
    -Message 'Reset trend UI starts a new baseline without increase text'
Assert-Diagnostic `
    -Condition ([bool]$transitions.MultipleResetTrendSegmentsRendered) `
    -Message '5-hour resets stay segmented while 7-day trend connects smoothly'
Assert-Diagnostic `
    -Condition (-not [string]::IsNullOrWhiteSpace([string]$transitions.PredictionText)) `
    -Message 'Depletion forecast UI'
Assert-Diagnostic `
    -Condition ([bool]$transitions.LowAlertMenuChecked) `
    -Message 'Low-alert menu UI'
Assert-Diagnostic -Condition (
    [string]$transitions.LowAlertThresholdMenuText -match '≤35%' -and
    [string]$transitions.LowAlertThresholdMenuText -match '每周 ≤30%' -and
    [string]$transitions.UsageAlertSettingsMenuText -match '45' -and
    [string]$transitions.UsageAlertSettingsMenuHeader -eq '快速下降阈值…'
) -Message 'Custom low-alert threshold menu UI'
Assert-Diagnostic -Condition (
    [bool]$transitions.LowAlertThresholdPersisted -and
    [bool]$transitions.AutoUpdateSettingPersisted -and
    [bool]$transitions.RapidDropSettingsPersisted -and
    [bool]$transitions.LowAlertThresholdInvalidFallback -and
    [bool]$transitions.LowAlertThresholdDialogReady -and
    -not [string]::IsNullOrWhiteSpace(
        [string]$transitions.RapidDropStatusText
    )
) -Message 'Custom low-alert threshold persistence'
Assert-Diagnostic -Condition (
    [bool]$transitions.AlertSettingsIsolateProviders -and
    [bool]$transitions.AlertSettingsRoundTripPreservesNestedBlock
) -Message 'Alert settings are stored per data source'
Assert-Diagnostic `
    -Condition ([bool]$transitions.LowAlertThresholdDialogQuotaRows) `
    -Message 'The alert settings dialog offers one threshold per quota window'
Assert-Diagnostic -Condition (
    [bool]$transitions.LowAlertChecksSplitPerWindow -and
    [bool]$transitions.WindowThresholdsAreIndependent -and
    [bool]$transitions.DeepSeekLowChecksSplit -and
    [bool]$transitions.RapidDropWindowsSplitPerQuota
) -Message 'Low-remaining and rapid-drop checks are evaluated per quota window'
Assert-Diagnostic `
    -Condition ([bool]$transitions.RapidDropStatusUpdatedImmediately) `
    -Message 'Custom rapid-drop settings update the detail status immediately'
Assert-Diagnostic `
    -Condition ([bool]$transitions.RapidDropDisabledShowsHourlyChange) `
    -Message 'Disabled rapid-drop alerts still show the hourly change'
Assert-Diagnostic `
    -Condition ([bool]$transitions.RapidDropReenabledRestoresConfiguredWindow) `
    -Message 'Re-enabled rapid-drop alerts restore the configured window'
Assert-Diagnostic -Condition (
    [bool]$transitions.FallbackProvenanceDisplayed -and
    [bool]$transitions.DisplayOnlyPreservedHistory
) -Message 'Fallback freshness display preserves successful snapshot history'

$refresh = Invoke-JsonDiagnostic -Name 'CheckRefreshCoordinator'
Assert-Diagnostic -Condition ([bool]$refresh.ManualRefreshSucceeded) `
    -Message 'Manual Codex refresh'
Assert-Diagnostic -Condition ([bool]$refresh.AutomaticRefreshSucceeded) `
    -Message 'Automatic Codex refresh at zero seconds'
Assert-Diagnostic -Condition ([bool]$refresh.ZeroSecondStateRecovered) `
    -Message 'Zero-second countdown recovery'
Assert-Diagnostic -Condition ([bool]$refresh.CountdownAdvanced) `
    -Message 'Absolute refresh countdown advancement'
Assert-Diagnostic -Condition (
    [int]$refresh.RefreshIntervalSeconds -eq 60
) -Message 'One-minute automatic refresh interval'
Assert-Diagnostic -Condition (
    [bool]$refresh.ManualStateCaptured -and
    [bool]$refresh.AutomaticStateCaptured
) -Message 'Successful manual and automatic refreshes capture full state'
Assert-Diagnostic -Condition (
    [bool]$refresh.OfficialRefreshKeepsVisibleSnapshot -and
    [bool]$refresh.InitialOfficialRefreshCanUseLocalPreview -and
    [bool]$refresh.InitialOfficialLocalPreviewIsDisplayOnly
) -Message 'Official refresh suppresses repeated local preview UI updates'


$diagnosticSummary = [pscustomobject]@{
    ConfigProfiles = 'Passed'
    ConfigProfileDialogs = 'Passed'
    MultiAccountSimulation = 'Passed ({0} steps)' -f $multiAccount.Count
    CodexRateLimitSelection = 'Passed'
    ProviderContracts = 'Passed'
    RefreshPerformance = (
        'Passed - Codex {0}/{1} ms - DeepSeek {2}/{3} ms' -f
            $performance.ColdReadMs,
            $performance.WarmReadMs,
            $performance.DeepSeekColdReadMs,
            $performance.DeepSeekWarmReadMs
    )
    EmptyProfilePerformance = 'Passed'
    DeepSeekData = 'Passed'
    UsageHistory = 'Passed'
    StateHistory = 'Passed'
    RuntimeLog = 'Passed'
    Placement = 'Passed'
    EdgeDocking = 'Passed'
    Startup = 'Passed'
    Updates = 'Passed'
    Transitions = 'Passed'
    RefreshCoordinator = 'Passed'
}

if (Test-Path -LiteralPath $diagnosticDataRoot) {
    Remove-Item -LiteralPath $diagnosticDataRoot -Recurse -Force
}
$diagnosticSummary
