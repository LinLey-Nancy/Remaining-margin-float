function Get-KimiCodeDataRoot {
    if (-not [string]::IsNullOrWhiteSpace($env:KIMI_CODE_HOME)) {
        return $env:KIMI_CODE_HOME
    }
    if ($script:KimiUseWsl) {
        return Resolve-KimiWslDataRoot
    }
    return Join-Path $env:USERPROFILE '.kimi-code'
}

function Get-KimiWslDistroNames {
    # 从注册表枚举已安装的 WSL 发行版，不调用 wsl.exe。
    $lxssPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss'
    try {
        if (-not (Test-Path -LiteralPath $lxssPath)) { return @() }
        $names = @(
            Get-ChildItem -LiteralPath $lxssPath | ForEach-Object {
                [string](Get-ItemProperty -LiteralPath $_.PSPath).DistributionName
            } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        )
        return $names
    }
    catch {
        return @()
    }
}

function Test-KimiWslDataRootCandidate {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $false }
    foreach ($marker in @('config.toml', 'credentials', 'sessions')) {
        if (Test-Path -LiteralPath (Join-Path $Path $marker)) { return $true }
    }
    return $false
}

function Resolve-KimiWslDataRootFromBase {
    param([string]$BasePath)

    if ([string]::IsNullOrWhiteSpace($BasePath)) { return $null }
    $rootCandidate = Join-Path $BasePath 'root\.kimi-code'
    if (Test-KimiWslDataRootCandidate -Path $rootCandidate) {
        return $rootCandidate
    }
    $homeRoot = Join-Path $BasePath 'home'
    if (Test-Path -LiteralPath $homeRoot -PathType Container) {
        foreach ($homeDir in @(Get-ChildItem -LiteralPath $homeRoot -Directory)) {
            $candidate = Join-Path $homeDir.FullName '.kimi-code'
            if (Test-KimiWslDataRootCandidate -Path $candidate) {
                return $candidate
            }
        }
    }
    return $null
}

function Resolve-KimiWslDataRoot {
    # 解析结果（含未命中）按进程缓存，切换开关时由 Set-KimiUseWsl 清空。
    if ($script:KimiWslDataRootResolved) { return $script:KimiWslDataRootCache }
    $resolved = $null
    try {
        foreach ($distro in @(Get-KimiWslDistroNames)) {
            foreach ($uncPrefix in @(
                "\\wsl.localhost\$distro",
                "\\wsl`$\$distro"
            )) {
                $resolved = Resolve-KimiWslDataRootFromBase -BasePath $uncPrefix
                if ($resolved) { break }
            }
            if ($resolved) { break }
        }
    }
    catch {
        $resolved = $null
    }
    $script:KimiWslDataRootCache = $resolved
    $script:KimiWslDataRootResolved = $true
    return $resolved
}

function Read-KimiConfigProviders {
    param([string]$DataRoot = (Get-KimiCodeDataRoot))

    if ([string]::IsNullOrWhiteSpace($DataRoot)) { return @() }
    $configPath = Join-Path $DataRoot 'config.toml'
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) { return @() }

    $providers = @()
    $current = $null
    foreach ($line in (Get-Content -LiteralPath $configPath)) {
        if ($line -match '^\s*\[providers\.(?<name>[^.\]]+)\]\s*$') {
            if ($current) { $providers += [pscustomobject]$current }
            $current = [ordered]@{
                Name = $Matches['name']
                BaseUrl = ''
                ApiKey = ''
            }
            continue
        }
        if ($line -match '^\s*\[') {
            if ($current) {
                $providers += [pscustomobject]$current
                $current = $null
            }
            continue
        }
        if (-not $current) { continue }
        if ($line -match '^\s*base_url\s*=\s*"(?<value>[^"]+)"') {
            $current.BaseUrl = $Matches['value']
        }
        elseif ($line -match '^\s*api_key\s*=\s*"(?<value>[^"]+)"') {
            $current.ApiKey = $Matches['value']
        }
    }
    if ($current) { $providers += [pscustomobject]$current }
    return @($providers)
}

function Select-KimiConfigProvider {
    param([object[]]$Providers)

    $withKey = @($Providers | Where-Object {
        -not [string]::IsNullOrWhiteSpace($_.ApiKey)
    })
    $coding = @($withKey | Where-Object { $_.BaseUrl -match 'coding' })
    # 桌面端登录会写入 [providers."managed:..."] 托管条目，其中的 key 可能是
    # 已过期的令牌；同机存在显式配置的 provider 时优先使用后者。
    $selected = $coding | Where-Object {
        $_.Name.Trim('"') -notlike 'managed:*'
    } | Select-Object -First 1
    if (-not $selected) { $selected = $coding | Select-Object -First 1 }
    if (-not $selected) { $selected = $withKey | Select-Object -First 1 }
    return $selected
}

function Resolve-KimiUsageUrl {
    param([string]$BaseUrl)

    $base = if ([string]::IsNullOrWhiteSpace($BaseUrl)) {
        'https://api.kimi.com/coding/v1'
    } else {
        $BaseUrl.Trim().TrimEnd('/')
    }
    if ($base -notmatch '/v1$') { $base = $base + '/v1' }
    return $base + '/usages'
}

function Get-KimiCredential {
    $result = [ordered]@{
        Token = ''
        Hint = ''
        Source = '未配置'
        BaseUrl = ''
        UsageUrl = ''
        AuthMethod = ''
        AutoSource = ''
        AutoHint = ''
        ManualHint = ''
        ProfileId = ''
        ProfileLabel = ''
        Fault = ''
    }

    $profile = Get-ResolvedConfigProfile -Provider 'Kimi'
    if ($profile) {
        $result.ProfileId = [string]$profile.Id
        $result.ProfileLabel = [string]$profile.Label
    }

    # A saved profile is an explicit choice: the local CLI must not silently
    # override it, otherwise a second account could never be used.
    if ($profile -and $profile.Kind -ne 'Auto') {
        $isAutomaticFallback = (
            $script:KimiAutoCredentialRejected -and
            [string]$profile.Id -eq [string]$script:KimiManualFallbackProfileId
        )
        $result.Source = if ($isAutomaticFallback) {
            '配置 · {0}（自动回退）' -f $profile.Label
        } else {
            '配置 · {0}' -f $profile.Label
        }
        $result.BaseUrl = Resolve-ConfigProfileBaseUrl `
            -Provider 'Kimi' `
            -BaseUrl $profile.BaseUrl
        $secret = Get-ConfigProfileSecret -Profile $profile
        if ($null -eq $secret) {
            # Stored but undecryptable: a fault the user has to see, not an
            # ordinary "no configuration".
            $result.Fault = 'KeyUnreadable'
        }
        else {
            $result.Token = $secret
            $result.AuthMethod = 'ApiKey'
            $result.Hint = [string]$profile.KeyHint
            $result.ManualHint = [string]$profile.KeyHint
        }
        $result.UsageUrl = Resolve-KimiUsageUrl -BaseUrl $result.BaseUrl
        return [pscustomobject]$result
    }

    $dataRoot = Get-KimiCodeDataRoot
    # KIMI_CODE_HOME 显式指向时不按 WSL 模式标注来源。
    $usingWslRoot = (
        $script:KimiUseWsl -and
        [string]::IsNullOrWhiteSpace($env:KIMI_CODE_HOME) -and
        -not [string]::IsNullOrWhiteSpace($dataRoot)
    )
    if (-not [string]::IsNullOrWhiteSpace($dataRoot)) {
        $credentialsRoot = Join-Path $dataRoot 'credentials'
        if (Test-Path -LiteralPath $credentialsRoot) {
            $credentialFile = Get-ChildItem -LiteralPath $credentialsRoot `
                -Filter '*.json' -File |
                Sort-Object LastWriteTimeUtc -Descending |
                Select-Object -First 1
            if ($credentialFile) {
                try {
                    $payload = Get-Content -LiteralPath $credentialFile.FullName -Raw -Encoding UTF8 |
                        ConvertFrom-Json
                    $accessToken = [string](Get-ObjectPropertyValue `
                        -Object $payload `
                        -Name 'access_token' `
                        -Default '')
                    if (-not [string]::IsNullOrWhiteSpace($accessToken)) {
                        $result.Token = $accessToken
                        $result.Source = if ($usingWslRoot) {
                            'Kimi Code CLI（WSL · OAuth 登录）'
                        } else {
                            'Kimi Code（OAuth 登录）'
                        }
                        $result.AuthMethod = 'OAuth'
                        $result.AutoSource = 'OAuth 登录'
                        $result.Hint = ''
                    }
                }
                catch {
                    $result.Token = ''
                }
            }
        }

        $providers = @(Read-KimiConfigProviders -DataRoot $dataRoot)
        $configProvider = Select-KimiConfigProvider -Providers $providers
        if ($configProvider) {
            $result.BaseUrl = $configProvider.BaseUrl
            $autoKey = $configProvider.ApiKey.Trim()
            $result.AutoSource = 'config.toml API Key'
            $result.AutoHint = if ($autoKey.Length -gt 4) {
                $autoKey.Substring($autoKey.Length - 4)
            } else { $autoKey }
        }
        if (-not $result.Token -and $configProvider) {
            $result.Token = $configProvider.ApiKey.Trim()
            $result.Source = if ($usingWslRoot) {
                'Kimi Code CLI（WSL config.toml）'
            } else {
                'Kimi Code（config.toml）'
            }
            $result.AuthMethod = 'ApiKey'
            $result.Hint = $result.AutoHint
        }
    }

    $result.UsageUrl = Resolve-KimiUsageUrl -BaseUrl $result.BaseUrl
    return [pscustomobject]$result
}

function Test-KimiManualCredentialFallback {
    # 当前使用的是自动凭证、且某条已保存配置里存在不同的 Key 时，401 之后
    # 才值得切过去重试一次。该函数只负责选中候选并记住 id，实际读取由
    # Get-KimiCredential 通过 Get-ResolvedConfigProfile 完成。
    if ($script:KimiAutoCredentialRejected) { return $false }
    $profile = Get-ResolvedConfigProfile -Provider 'Kimi'
    if (-not $profile -or [string]$profile.Kind -ne 'Auto') { return $false }
    $credential = Get-KimiCredential
    $autoKey = ([string]$credential.Token).Trim()
    if ([string]::IsNullOrWhiteSpace($autoKey)) { return $false }

    foreach ($entry in @(Get-ConfigProfileEntries -Provider 'Kimi' -Refresh)) {
        if ([string]$entry.Kind -eq 'Auto') { continue }
        $savedKey = Get-ConfigProfileSecret -Profile $entry
        if ([string]::IsNullOrWhiteSpace([string]$savedKey)) { continue }
        if ($savedKey.Trim() -ne $autoKey) {
            $script:KimiManualFallbackProfileId = [string]$entry.Id
            # Everything cached so far belongs to the rejected automatic
            # credential. Dropping it prevents the other account's numbers from
            # being presented as the fallback account while the retry is in
            # flight (or if it fails).
            $script:KimiOfficialUsageCache = $null
            $script:LastKimiSnapshot = $null
            if (Get-Command Reset-ProviderRapidDropSession -ErrorAction SilentlyContinue) {
                Reset-ProviderRapidDropSession -ProviderId 'Kimi'
            }
            return $true
        }
    }
    return $false
}

function Get-KimiHttpClient {
    if (-not $script:KimiHttpClient) {
        $client = New-Object System.Net.Http.HttpClient
        $client.Timeout = [TimeSpan]::FromSeconds(12)
        $script:KimiHttpClient = $client
    }
    return $script:KimiHttpClient
}

function New-KimiUsageRequest {
    param($AuthProfile = (Get-KimiCredential))

    if ([string]::IsNullOrWhiteSpace($AuthProfile.Token)) {
        throw '未找到 Kimi Code 登录信息。'
    }

    $request = New-Object System.Net.Http.HttpRequestMessage(
        [System.Net.Http.HttpMethod]::Get,
        $AuthProfile.UsageUrl
    )
    try {
        $request.Headers.Authorization =
            New-Object System.Net.Http.Headers.AuthenticationHeaderValue(
                'Bearer',
                $AuthProfile.Token
            )
        [void]$request.Headers.TryAddWithoutValidation(
            'User-Agent',
            ('remaining-margin-float/{0}' -f $script:AppVersion)
        )
        [void]$request.Headers.TryAddWithoutValidation('Accept', 'application/json')
        return $request
    }
    catch {
        $request.Dispose()
        throw
    }
}

function ConvertTo-KimiWindowMinutes {
    param(
        [double]$Duration,
        [string]$TimeUnit
    )

    if ($Duration -le 0) { return 0 }
    $minutes = switch -Regex ($TimeUnit) {
        'SECOND' { $Duration / 60; break }
        'HOUR' { $Duration * 60; break }
        'DAY' { $Duration * 1440; break }
        default { $Duration }
    }
    if ($minutes -gt [int]::MaxValue) { return 0 }
    return [int][Math]::Round($minutes)
}

function ConvertTo-QuotaWindowValue {
    param(
        $UsedValue,
        [string]$ResetText,
        [int]$WindowMinutes,
        [double]$PercentScale,
        [switch]$RejectNegative
    )

    $usedNumber = 0.0
    if ($UsedValue -is [string]) {
        if (-not [double]::TryParse(
            $UsedValue,
            [Globalization.NumberStyles]::Float,
            [Globalization.CultureInfo]::InvariantCulture,
            [ref]$usedNumber
        )) {
            return $null
        }
    }
    else {
        try { $usedNumber = [double]$UsedValue } catch { return $null }
    }
    $resetAt = [DateTimeOffset]::MinValue
    if (-not [DateTimeOffset]::TryParse(
        $ResetText,
        [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::RoundtripKind,
        [ref]$resetAt
    )) {
        return $null
    }
    if (
        [double]::IsNaN($usedNumber) -or
        [double]::IsInfinity($usedNumber) -or
        ($RejectNegative -and $usedNumber -lt 0) -or
        $resetAt -le [DateTimeOffset]::MinValue
    ) {
        return $null
    }

    return [pscustomobject]@{
        UsedPercent = [Math]::Max(0.0, [Math]::Min(100.0, $usedNumber * $PercentScale))
        WindowMinutes = $WindowMinutes
        ResetsAt = $resetAt.ToUnixTimeSeconds()
    }
}

function ConvertTo-KimiQuotaWindow {
    param(
        $Detail,
        [int]$WindowMinutes
    )

    if (-not $Detail -or $WindowMinutes -le 0) { return $null }
    $usedText = [string](Get-ObjectPropertyValue -Object $Detail -Name 'used' -Default '')
    $resetText = [string](Get-ObjectPropertyValue -Object $Detail -Name 'resetTime' -Default '')
    if ([string]::IsNullOrWhiteSpace($resetText)) {
        return $null
    }

    if ([string]::IsNullOrWhiteSpace($usedText)) {
        # Weekly summary usage entries expose remaining + limit instead of used.
        $remainingText = [string](Get-ObjectPropertyValue -Object $Detail -Name 'remaining' -Default '')
        if ([string]::IsNullOrWhiteSpace($remainingText)) { return $null }
        $remainingNumber = 0.0
        $limitNumber = 100.0
        if (-not [double]::TryParse(
            $remainingText,
            [Globalization.NumberStyles]::Float,
            [Globalization.CultureInfo]::InvariantCulture,
            [ref]$remainingNumber
        )) {
            return $null
        }
        $limitText = [string](Get-ObjectPropertyValue -Object $Detail -Name 'limit' -Default '')
        if (-not [string]::IsNullOrWhiteSpace($limitText) -and
            -not [double]::TryParse(
                $limitText,
                [Globalization.NumberStyles]::Float,
                [Globalization.CultureInfo]::InvariantCulture,
                [ref]$limitNumber
            )) {
            return $null
        }
        if (
            [double]::IsNaN($remainingNumber) -or
            [double]::IsInfinity($remainingNumber) -or
            $remainingNumber -lt 0 -or
            [double]::IsNaN($limitNumber) -or
            [double]::IsInfinity($limitNumber) -or
            $limitNumber -le 0
        ) {
            return $null
        }
        $derivedUsedPercent = ($limitNumber - $remainingNumber) / $limitNumber * 100.0
        return ConvertTo-QuotaWindowValue `
            -UsedValue $derivedUsedPercent `
            -ResetText $resetText `
            -WindowMinutes $WindowMinutes `
            -PercentScale 1.0
    }

    return ConvertTo-QuotaWindowValue `
        -UsedValue $usedText `
        -ResetText $resetText `
        -WindowMinutes $WindowMinutes `
        -PercentScale 1.0
}

function ConvertTo-KimiUsagesQuotaWindow {
    param(
        $Payload,
        [string]$Name,
        [int]$WindowMinutes
    )

    $usages = Get-ObjectPropertyValue -Object $Payload -Name 'usages'
    $entry = Get-ObjectPropertyValue -Object $usages -Name $Name
    if (-not $entry -or $WindowMinutes -le 0) { return $null }

    $ratioValue = Get-ObjectPropertyValue -Object $entry -Name 'used_ratio'
    $resetText = [string](Get-ObjectPropertyValue `
        -Object $entry `
        -Name 'reset_time' `
        -Default '')
    if ($null -eq $ratioValue -or [string]::IsNullOrWhiteSpace($resetText)) {
        return $null
    }

    return ConvertTo-QuotaWindowValue `
        -UsedValue $ratioValue `
        -ResetText $resetText `
        -WindowMinutes $WindowMinutes `
        -PercentScale 100.0 `
        -RejectNegative
}

function ConvertTo-KimiOfficialUsage {
    param(
        $Payload,
        [DateTimeOffset]$SampledAt = [DateTimeOffset]::Now
    )

    if (-not $Payload) { return $null }

    $fiveHourWindow = $null
    $limits = @(Get-ObjectPropertyValue -Object $Payload -Name 'limits' -Default @())
    foreach ($entry in $limits) {
        $window = Get-ObjectPropertyValue -Object $entry -Name 'window'
        $detail = Get-ObjectPropertyValue -Object $entry -Name 'detail'
        $windowMinutes = ConvertTo-KimiWindowMinutes `
            -Duration ([double](Get-ObjectPropertyValue -Object $window -Name 'duration' -Default 0)) `
            -TimeUnit [string](Get-ObjectPropertyValue -Object $window -Name 'timeUnit' -Default '')
        if ([Math]::Abs($windowMinutes - 300) -le 1) {
            $fiveHourWindow = ConvertTo-KimiQuotaWindow `
                -Detail $detail `
                -WindowMinutes 300
        }
    }
    if (-not $fiveHourWindow) {
        # limits[] only appears while a five-hour window has active usage;
        # the summary usages.limit_5h entry stays present across idle gaps
        # and resets, so fall back to it before giving up on the window.
        $fiveHourWindow = ConvertTo-KimiUsagesQuotaWindow `
            -Payload $Payload `
            -Name 'limit_5h' `
            -WindowMinutes 300
    }

    # Kimi Code replaced the weekly quota with a monthly quota. The usages
    # summary exposes it as limit_month_code (Kimi Code) and limit_month_total
    # (all Kimi usage); the product-specific entry wins, the total one is a
    # fallback. The legacy usage / limit_7d weekly fields are still accepted
    # when a server or relay has not switched to monthly limits yet.
    $monthlyWindow = $null
    foreach ($monthKey in @('limit_month_code', 'limit_month_total')) {
        if ($monthlyWindow) { break }
        $monthlyWindow = ConvertTo-KimiUsagesQuotaWindow `
            -Payload $Payload `
            -Name $monthKey `
            -WindowMinutes 43200
    }
    $weeklyWindow = $null
    $usageDetail = Get-ObjectPropertyValue -Object $Payload -Name 'usage'
    if ($usageDetail) {
        $weeklyWindow = ConvertTo-KimiQuotaWindow `
            -Detail $usageDetail `
            -WindowMinutes 10080
    }
    if (-not $weeklyWindow) {
        $weeklyWindow = ConvertTo-KimiUsagesQuotaWindow `
            -Payload $Payload `
            -Name 'limit_7d' `
            -WindowMinutes 10080
    }
    $secondaryPeriod = if ($monthlyWindow) { 'Monthly' } else { 'Weekly' }
    if (-not $fiveHourWindow -and -not $monthlyWindow -and -not $weeklyWindow) {
        return $null
    }

    $user = Get-ObjectPropertyValue -Object $Payload -Name 'user'
    $membership = Get-ObjectPropertyValue -Object $user -Name 'membership'
    return [pscustomobject]@{
        FiveHourWindow = $fiveHourWindow
        # WeeklyWindow is the monthly slot: it holds the monthly quota when the
        # server reports it, and the legacy weekly quota otherwise. The actual
        # weekly window is kept in WeeklyFallbackWindow so both are displayed.
        WeeklyWindow = if ($monthlyWindow) { $monthlyWindow } else { $weeklyWindow }
        WeeklyFallbackWindow = if ($monthlyWindow) { $weeklyWindow } else { $null }
        SecondaryPeriod = $secondaryPeriod
        PlanType = [string](Get-ObjectPropertyValue `
            -Object $membership `
            -Name 'level' `
            -Default '')
        UserId = [string](Get-ObjectPropertyValue `
            -Object $user `
            -Name 'userId' `
            -Default '')
        SampledAt = $SampledAt
        IsCached = $false
    }
}

function Get-KimiCurrentUsageOverride {
    param(
        $OfficialUsage = $script:KimiOfficialUsageCache,
        [DateTimeOffset]$Now = [DateTimeOffset]::Now
    )

    if (-not $OfficialUsage) { return $null }
    $nowUnixSeconds = $Now.ToUnixTimeSeconds()
    $fiveHourWindow = $OfficialUsage.FiveHourWindow
    $weeklyWindow = $OfficialUsage.WeeklyWindow
    if ($fiveHourWindow -and [long]$fiveHourWindow.ResetsAt -le $nowUnixSeconds) {
        $fiveHourWindow = $null
    }
    if ($weeklyWindow -and [long]$weeklyWindow.ResetsAt -le $nowUnixSeconds) {
        $weeklyWindow = $null
    }
    $weeklyFallbackWindow = if (
        $OfficialUsage.PSObject.Properties['WeeklyFallbackWindow']
    ) {
        [object]$OfficialUsage.WeeklyFallbackWindow
    } else { $null }
    if (
        $weeklyFallbackWindow -and
        [long]$weeklyFallbackWindow.ResetsAt -le $nowUnixSeconds
    ) {
        $weeklyFallbackWindow = $null
    }
    if (-not $fiveHourWindow -and -not $weeklyWindow -and -not $weeklyFallbackWindow) {
        return $null
    }

    $secondaryPeriod = if (
        $OfficialUsage.PSObject.Properties['SecondaryPeriod'] -and
        [string]$OfficialUsage.SecondaryPeriod -in @('Weekly', 'Monthly')
    ) {
        [string]$OfficialUsage.SecondaryPeriod
    } else { 'Monthly' }
    return [pscustomobject]@{
        FiveHourWindow = $fiveHourWindow
        WeeklyWindow = $weeklyWindow
        WeeklyFallbackWindow = $weeklyFallbackWindow
        SecondaryPeriod = $secondaryPeriod
        PlanType = [string]$OfficialUsage.PlanType
        UserId = [string]$OfficialUsage.UserId
        SampledAt = [DateTimeOffset]$OfficialUsage.SampledAt
        IsCached = $true
    }
}

function Get-KimiOfficialUsage {
    $now = [DateTimeOffset]::Now
    $currentOfficialUsage = Get-KimiCurrentUsageOverride -Now $now
    if (
        $currentOfficialUsage -and
        ($now - $currentOfficialUsage.SampledAt).TotalSeconds -lt 15
    ) {
        return $currentOfficialUsage
    }

    try {
        $request = New-KimiUsageRequest
        try {
            $response = (Get-KimiHttpClient).SendAsync($request).GetAwaiter().GetResult()
            try {
                if (-not $response.IsSuccessStatusCode) {
                    throw ('Kimi usage request failed with HTTP {0}.' -f
                        [int]$response.StatusCode)
                }
                $content = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
                $payload = $content | ConvertFrom-Json
            }
            finally {
                $response.Dispose()
            }
        }
        finally {
            $request.Dispose()
        }

        $usage = ConvertTo-KimiOfficialUsage -Payload $payload -SampledAt $now
        if (-not $usage) { throw 'Kimi usage response did not contain a quota window.' }
        $script:KimiOfficialUsageCache = $usage
        return $usage
    }
    catch {
        if (
            $_.Exception.Message -match 'HTTP 401' -and
            (Test-KimiManualCredentialFallback)
        ) {
            # 自动凭证被服务端拒绝后标记为失效，立即改用手动 Key 重试一次；
            # 手动 Key 再失败时 Source 已是“手动配置”，不会递归重试。
            $script:KimiAutoCredentialRejected = $true
            return Get-KimiOfficialUsage
        }
        $currentOfficialUsage = Get-KimiCurrentUsageOverride -Now $now
        if (
            $currentOfficialUsage -and
            ($now - $currentOfficialUsage.SampledAt).TotalMinutes -lt 10
        ) {
            return $currentOfficialUsage
        }
        return $null
    }
}

function ConvertFrom-KimiWireUsageLine {
    param([string]$Line)

    if (
        [string]::IsNullOrEmpty($Line) -or
        $Line.IndexOf('"usage.record"', [StringComparison]::Ordinal) -lt 0
    ) {
        return $null
    }

    $usageMatch = [regex]::Match(
        $Line,
        '"usage"\s*:\s*\{[^}]*\}',
        [Text.RegularExpressions.RegexOptions]::CultureInvariant
    )
    $timeMatch = [regex]::Match(
        $Line,
        '"time"\s*:\s*(?<value>\d+)',
        [Text.RegularExpressions.RegexOptions]::CultureInvariant
    )
    if (-not $usageMatch.Success -or -not $timeMatch.Success) { return $null }

    $timeMilliseconds = 0L
    if (-not [long]::TryParse($timeMatch.Groups['value'].Value, [ref]$timeMilliseconds)) {
        return $null
    }
    try {
        $usage = $usageMatch.Value.Substring($usageMatch.Value.IndexOf('{')) |
            ConvertFrom-Json
    }
    catch {
        return $null
    }
    $model = ''
    $modelMatch = [regex]::Match(
        $Line,
        '"model"\s*:\s*"(?<value>[^"]+)"',
        [Text.RegularExpressions.RegexOptions]::CultureInvariant
    )
    if ($modelMatch.Success) { $model = $modelMatch.Groups['value'].Value }

    return [pscustomobject]@{
        Timestamp = [DateTimeOffset]::FromUnixTimeMilliseconds($timeMilliseconds)
        Model = $model
        InputTokens = [double](Get-ObjectPropertyValue -Object $usage -Name 'inputOther' -Default 0)
        OutputTokens = [double](Get-ObjectPropertyValue -Object $usage -Name 'output' -Default 0)
        CachedTokens = [double](Get-ObjectPropertyValue -Object $usage -Name 'inputCacheRead' -Default 0)
        CacheWriteTokens = [double](Get-ObjectPropertyValue -Object $usage -Name 'inputCacheCreation' -Default 0)
    }
}

function Read-FileTailText {
    param(
        [string]$Path,
        [long]$TailBytes
    )

    $stream = [System.IO.File]::Open(
        $Path,
        [System.IO.FileMode]::Open,
        [System.IO.FileAccess]::Read,
        [System.IO.FileShare]::ReadWrite
    )
    try {
        $startOffset = [Math]::Max(0L, $stream.Length - $TailBytes)
        [void]$stream.Seek($startOffset, [System.IO.SeekOrigin]::Begin)
        $byteCount = [int]($stream.Length - $startOffset)
        $buffer = New-Object byte[] $byteCount
        $totalRead = 0
        while ($totalRead -lt $byteCount) {
            $read = $stream.Read($buffer, $totalRead, $byteCount - $totalRead)
            if ($read -le 0) { break }
            $totalRead += $read
        }
        $text = [Text.Encoding]::UTF8.GetString($buffer, 0, $totalRead)
        if ($startOffset -gt 0) {
            $firstLineBreak = $text.IndexOf("`n", [StringComparison]::Ordinal)
            if ($firstLineBreak -ge 0) {
                $text = $text.Substring($firstLineBreak + 1)
            }
            else {
                $text = ''
            }
        }
        return $text
    }
    finally {
        $stream.Dispose()
    }
}

function Read-KimiSessionUsageEvents {
    param([System.IO.FileInfo]$File)

    $cacheKey = '{0}:{1}' -f $File.LastWriteTimeUtc.Ticks, $File.Length
    if ($script:KimiUsageCache.ContainsKey($File.FullName)) {
        $cached = $script:KimiUsageCache[$File.FullName]
        if ($cached.Key -eq $cacheKey) { return $cached.Value }
    }

    $events = [Collections.Generic.List[object]]::new()
    try {
        # Usage records are append-only and normally appear near the end.
        $text = Read-FileTailText -Path $File.FullName -TailBytes 256KB
        foreach ($line in ($text -split "`r?`n")) {
            $usageEvent = ConvertFrom-KimiWireUsageLine -Line $line
            if ($usageEvent) { [void]$events.Add($usageEvent) }
        }
    }
    catch {
        $events = [Collections.Generic.List[object]]::new()
    }

    $value = [pscustomobject]@{ Events = $events }
    $script:KimiUsageCache[$File.FullName] = [pscustomobject]@{
        Key = $cacheKey
        Value = $value
    }
    return $value
}

function Get-KimiLocalUsage {
    $result = [ordered]@{
        TodayTokens = 0.0
        TodayInputTokens = 0.0
        TodayOutputTokens = 0.0
        TodayCachedTokens = 0.0
        LastTurnTokens = 0.0
        LastInputTokens = 0.0
        LastOutputTokens = 0.0
        LastCachedTokens = 0.0
        CacheHitPercent = 0.0
        Model = '暂无本地记录'
        SampledAt = Get-Date
    }

    $dataRoot = Get-KimiCodeDataRoot
    if (-not [string]::IsNullOrWhiteSpace($dataRoot)) {
        $sessionsRoot = Join-Path $dataRoot 'sessions'
        if (Test-Path -LiteralPath $sessionsRoot) {
            $files = @(
                [LocalJsonlFileScanner]::GetFilesNewestFirst($sessionsRoot) |
                    Where-Object {
                        $_.FullName -replace '/', '\' -match '\\agents\\main\\wire\.jsonl$'
                    }
            )
            $todayDate = (Get-Date).Date
            $latest = $null
            foreach ($file in $files) {
                # A file untouched today can still hold the latest turn when no
                # session ran today; only files written today feed the daily sum.
                $summary = Read-KimiSessionUsageEvents -File $file
                foreach ($usageEvent in $summary.Events) {
                    if ($usageEvent.Timestamp.LocalDateTime.Date -ne $todayDate) { continue }
                    $result.TodayTokens += (
                        $usageEvent.InputTokens +
                        $usageEvent.OutputTokens +
                        $usageEvent.CachedTokens +
                        $usageEvent.CacheWriteTokens
                    )
                    $result.TodayInputTokens += $usageEvent.InputTokens +
                        $usageEvent.CachedTokens + $usageEvent.CacheWriteTokens
                    $result.TodayOutputTokens += $usageEvent.OutputTokens
                    $result.TodayCachedTokens += $usageEvent.CachedTokens
                }
                if ($file.LastWriteTime.Date -ne $todayDate -and $latest) { continue }
                $fileLatest = $null
                foreach ($usageEvent in $summary.Events) {
                    if (
                        -not $fileLatest -or
                        $usageEvent.Timestamp -gt $fileLatest.Timestamp
                    ) {
                        $fileLatest = $usageEvent
                    }
                }
                if ($fileLatest -and (-not $latest -or $fileLatest.Timestamp -gt $latest.Timestamp)) {
                    $latest = $fileLatest
                }
            }

            if ($latest) {
                $result.LastTurnTokens = $latest.InputTokens + $latest.OutputTokens +
                    $latest.CachedTokens + $latest.CacheWriteTokens
                $result.LastInputTokens = $latest.InputTokens +
                    $latest.CachedTokens + $latest.CacheWriteTokens
                $result.LastOutputTokens = $latest.OutputTokens
                $result.LastCachedTokens = $latest.CachedTokens
                $cacheBase = $latest.InputTokens + $latest.CachedTokens + $latest.CacheWriteTokens
                $result.CacheHitPercent = if ($cacheBase -gt 0) {
                    [Math]::Round(($latest.CachedTokens / $cacheBase) * 100, 1)
                } else { 0 }
                $result.Model = if ($latest.Model) { $latest.Model } else { '未知模型' }
                $result.SampledAt = $latest.Timestamp.LocalDateTime
            }
        }
    }
    return [pscustomobject]$result
}

function Get-KimiPlanLabel {
    param([string]$PlanType)

    if ([string]::IsNullOrWhiteSpace($PlanType)) { return 'Kimi Code' }
    $labels = @{
        'free' = 'Free'
        'basic' = 'Basic'
        'advanced' = 'Advanced'
        'professional' = 'Professional'
        'enterprise' = 'Enterprise'
    }
    $key = $PlanType.Trim().ToLowerInvariant() -replace '^level[^a-z0-9]*', ''
    $key = $key -replace '[^a-z0-9]', ''
    if ($labels.ContainsKey($key)) { return $labels[$key] }
    $displayName = ($PlanType.Trim() -replace '^level[_-]', '' -replace '[_\-]+', ' ')
    return (Get-Culture).TextInfo.ToTitleCase($displayName)
}

function Get-KimiAccountDisplay {
    param($Credential)

    $profileIsAuto = (
        [string]$Credential.ProfileId -eq
        (Get-ConfigProfileAutoId -Provider 'Kimi')
    )
    $name = if ($Credential.ProfileLabel -and -not $profileIsAuto) {
        'Kimi Code · {0}' -f $Credential.ProfileLabel
    } else {
        '本地 Kimi Code'
    }
    $email = if ([string]$Credential.Fault -eq 'KeyUnreadable') {
        '密钥无法解密，请重新输入'
    }
    else {
        switch ($Credential.AuthMethod) {
            'OAuth' { 'OAuth 登录 · Kimi Code' }
            'ApiKey' {
                if ($Credential.Hint) {
                    '密钥 ••••{0} · {1}' -f $Credential.Hint, $Credential.Source
                } else { [string]$Credential.Source }
            }
            default { '未找到登录信息' }
        }
    }
    return [pscustomobject]@{
        Name = $name
        Email = $email
    }
}

function Get-KimiUsageSnapshot {
    param(
        $OfficialUsageOverride = $null,
        [switch]$SkipOfficialRequest
    )

    if ($Demo) {
        return Get-KimiDemoSnapshot
    }

    $credential = Get-KimiCredential
    $officialUsage = if ($SkipOfficialRequest) {
        $OfficialUsageOverride
    } else {
        Get-KimiOfficialUsage
    }
    $localUsage = Get-KimiLocalUsage

    # The account row names the configuration the user picked, so two accounts are
    # never visually identical. The virtual 本机读取 entry already says
    # "Kimi Code CLI（本机读取）"; prefixing it with "Kimi Code ·" would only
    # duplicate the provider name and crowd the row.
    $accountDisplay = Get-KimiAccountDisplay -Credential $credential
    $accountName = $accountDisplay.Name
    $accountEmail = $accountDisplay.Email

    if (-not $officialUsage) {
        # Match the documented blank states: a stored-but-undecryptable key is a
        # fault, a missing credential asks for configuration, and only a real
        # request failure may mention the official endpoint.
        $emptyMessage = if ([string]$credential.Fault -eq 'KeyUnreadable') {
            '密钥无法解密，请重新输入'
        }
        elseif ([string]::IsNullOrWhiteSpace([string]$credential.Token)) {
            '尚未添加配置'
        }
        else {
            'Kimi 官方接口暂无可用余量数据'
        }
        return [pscustomobject]@{
            ProviderId = 'Kimi'
            AccountId = (Get-PersistedConfigProfileId -Provider 'Kimi')
            Available = $false
            # Renders through the blank layout instead of a placeholder window.
            IsEmptyState = $true
            RemainingPercent = 0
            HasProgress = $false
            WindowLabel = '5 小时余量未知'
            ResetDate = '暂无'
            ResetCountdown = '等待 5 小时额度数据'
            FiveHourAvailable = $false
            FiveHourUsedPercent = 0
            FiveHourRemainingPercent = 0
            FiveHourResetDate = '暂无'
            FiveHourResetCountdown = '等待 5 小时额度数据'
            FiveHourResetAt = $null
            WeeklyAvailable = $false
            WeeklyUsedPercent = 0
            WeeklyRemainingPercent = 0
            WeeklyResetDate = '暂无'
            WeeklyResetCountdown = '等待每月额度数据'
            WeeklyResetAt = $null
            SecondaryPeriod = 'Monthly'
            KimiWeeklyAvailable = $false
            KimiWeeklyUsedPercent = 0
            KimiWeeklyRemainingPercent = 0
            KimiWeeklyResetDate = '暂无'
            KimiWeeklyResetCountdown = '等待每周额度数据'
            KimiWeeklyResetAt = $null
            ResetCount = '未提供'
            PlanType = ''
            Plan = '--'
            PrimaryQuotaPeriod = 'FiveHour'
            AccountName = $accountName
            AccountEmail = $accountEmail
            TodayTokens = $localUsage.TodayTokens
            TodayInputTokens = $localUsage.TodayInputTokens
            TodayOutputTokens = $localUsage.TodayOutputTokens
            TodayCachedTokens = $localUsage.TodayCachedTokens
            TodayCacheHitPercent = 0
            LastTurnTokens = $localUsage.LastTurnTokens
            InputTokens = $localUsage.LastInputTokens
            OutputTokens = $localUsage.LastOutputTokens
            CachedTokens = $localUsage.LastCachedTokens
            CacheHitPercent = $localUsage.CacheHitPercent
            ContextPercent = 0
            SampledAt = Get-Date
            ResetAt = $null
            Status = $emptyMessage
            Source = $emptyMessage
            Model = $localUsage.Model
        }
    }

    $fiveHourWindow = $officialUsage.FiveHourWindow
    $weeklyWindow = $officialUsage.WeeklyWindow
    $kimiWeeklyWindow = if (
        $officialUsage.PSObject.Properties['WeeklyFallbackWindow']
    ) {
        [object]$officialUsage.WeeklyFallbackWindow
    } else { $null }
    $hasFiveHour = $null -ne $fiveHourWindow
    $hasWeekly = $null -ne $weeklyWindow
    $hasKimiWeekly = $null -ne $kimiWeeklyWindow
    $secondaryPeriod = if (
        $officialUsage.PSObject.Properties['SecondaryPeriod'] -and
        [string]$officialUsage.SecondaryPeriod -in @('Weekly', 'Monthly')
    ) {
        [string]$officialUsage.SecondaryPeriod
    } else { 'Monthly' }
    $secondaryLabel = Get-QuotaPeriodLabel -Period $secondaryPeriod
    $planType = [string]$officialUsage.PlanType
    $primaryWindow = if ($hasFiveHour) { $fiveHourWindow } else { $weeklyWindow }
    $primaryQuotaPeriod = if ($hasFiveHour) { 'FiveHour' } else { $secondaryPeriod }
    $hasPrimaryQuota = $null -ne $primaryWindow
    $usedPercent = if ($hasPrimaryQuota) { [double]$primaryWindow.UsedPercent } else { 0.0 }
    $resetTimestamp = if ($hasPrimaryQuota) { [long]$primaryWindow.ResetsAt } else { 0L }
    $isCached = [bool](Get-ObjectPropertyValue `
        -Object $officialUsage `
        -Name 'IsCached' `
        -Default $false)
    $source = if ($isCached) {
        'Kimi 官方用量缓存 · 本地会话令牌汇总'
    } else {
        'Kimi 官方用量接口 · 本地会话令牌汇总'
    }

    $remainingPercent = if ($hasPrimaryQuota) {
        [Math]::Round(100 - $usedPercent)
    } else { 0 }
    $periodLabel = Get-QuotaPeriodLabel -Period $primaryQuotaPeriod
    $windowLabel = if ($hasPrimaryQuota) {
        "${periodLabel}余量"
    } else {
        "${periodLabel}余量未知"
    }
    $resetText = if ($hasPrimaryQuota) {
        Get-ResetText -UnixSeconds $resetTimestamp
    } else {
        [pscustomobject]@{ Date = '暂无'; Countdown = "等待$periodLabel 额度数据" }
    }
    $fiveHourResetText = if ($hasFiveHour) {
        Get-ResetText -UnixSeconds ([long]$fiveHourWindow.ResetsAt)
    } else {
        [pscustomobject]@{ Date = '暂无'; Countdown = '等待 5 小时额度数据' }
    }
    $weeklyResetText = if ($hasWeekly) {
        Get-ResetText -UnixSeconds ([long]$weeklyWindow.ResetsAt)
    } else {
        [pscustomobject]@{
            Date = '暂无'
            Countdown = "等待${secondaryLabel}额度数据"
        }
    }
    $kimiWeeklyResetText = if ($hasKimiWeekly) {
        Get-ResetText -UnixSeconds ([long]$kimiWeeklyWindow.ResetsAt)
    } else {
        [pscustomobject]@{
            Date = '暂无'
            Countdown = '等待每周额度数据'
        }
    }
    $kimiWeeklyUsedPercent = if ($hasKimiWeekly) {
        [double]$kimiWeeklyWindow.UsedPercent
    } else { 0.0 }
    $fiveHourUsedPercent = if ($hasFiveHour) {
        [double]$fiveHourWindow.UsedPercent
    } else { 0.0 }
    $weeklyUsedPercent = if ($hasWeekly) {
        [double]$weeklyWindow.UsedPercent
    } else { 0.0 }

    $status = if (-not $hasPrimaryQuota) { "${periodLabel}余量未知" }
        elseif ($remainingPercent -ge 60) { '状态舒适' }
        elseif ($remainingPercent -ge 30) { '余量平稳' }
        elseif ($remainingPercent -gt 0) { '建议留意' }
        else { '等待重置' }

    return [pscustomobject]@{
        ProviderId = 'Kimi'
        AccountId = (Get-PersistedConfigProfileId -Provider 'Kimi')
        Available = $true
        RemainingPercent = $remainingPercent
        HasProgress = $hasPrimaryQuota
        WindowLabel = $windowLabel
        ResetDate = $resetText.Date
        ResetCountdown = $resetText.Countdown
        FiveHourAvailable = $hasFiveHour
        FiveHourUsedPercent = [Math]::Round($fiveHourUsedPercent)
        FiveHourRemainingPercent = if ($hasFiveHour) {
            [Math]::Round(100 - $fiveHourUsedPercent)
        } else { 0 }
        FiveHourResetDate = $fiveHourResetText.Date
        FiveHourResetCountdown = $fiveHourResetText.Countdown
        FiveHourResetAt = if ($hasFiveHour) {
            [DateTimeOffset]::FromUnixTimeSeconds([long]$fiveHourWindow.ResetsAt)
        } else { $null }
        WeeklyAvailable = $hasWeekly
        WeeklyUsedPercent = [Math]::Round($weeklyUsedPercent)
        WeeklyRemainingPercent = if ($hasWeekly) {
            [Math]::Round(100 - $weeklyUsedPercent)
        } else { 0 }
        WeeklyResetDate = $weeklyResetText.Date
        WeeklyResetCountdown = $weeklyResetText.Countdown
        WeeklyResetAt = if ($hasWeekly) {
            [DateTimeOffset]::FromUnixTimeSeconds([long]$weeklyWindow.ResetsAt)
        } else { $null }
        KimiWeeklyAvailable = $hasKimiWeekly
        KimiWeeklyUsedPercent = [Math]::Round($kimiWeeklyUsedPercent)
        KimiWeeklyRemainingPercent = if ($hasKimiWeekly) {
            [Math]::Round(100 - $kimiWeeklyUsedPercent)
        } else { 0 }
        KimiWeeklyResetDate = $kimiWeeklyResetText.Date
        KimiWeeklyResetCountdown = $kimiWeeklyResetText.Countdown
        KimiWeeklyResetAt = if ($hasKimiWeekly) {
            [DateTimeOffset]::FromUnixTimeSeconds(
                [long]$kimiWeeklyWindow.ResetsAt
            )
        } else { $null }
        SecondaryPeriod = $secondaryPeriod
        ResetCount = '未提供'
        PlanType = $planType
        Plan = Get-KimiPlanLabel -PlanType $planType
        PrimaryQuotaPeriod = $primaryQuotaPeriod
        AccountName = $accountName
        AccountEmail = $accountEmail
        TodayTokens = $localUsage.TodayTokens
        TodayInputTokens = $localUsage.TodayInputTokens
        TodayOutputTokens = $localUsage.TodayOutputTokens
        TodayCachedTokens = $localUsage.TodayCachedTokens
        TodayCacheHitPercent = if ($localUsage.TodayInputTokens -gt 0) {
            [Math]::Round(
                ($localUsage.TodayCachedTokens / $localUsage.TodayInputTokens) * 100,
                1
            )
        } else { 0 }
        LastTurnTokens = $localUsage.LastTurnTokens
        InputTokens = $localUsage.LastInputTokens
        OutputTokens = $localUsage.LastOutputTokens
        CachedTokens = $localUsage.LastCachedTokens
        CacheHitPercent = $localUsage.CacheHitPercent
        ContextPercent = 0
        SampledAt = ([DateTimeOffset]$officialUsage.SampledAt).LocalDateTime
        ResetAt = if ($hasPrimaryQuota) {
            [DateTimeOffset]::FromUnixTimeSeconds($resetTimestamp)
        } else { $null }
        Status = $status
        Source = $source
        Model = $localUsage.Model
    }
}

function Get-KimiUnavailableSnapshot {
    param([string]$Reason = '请先在 Kimi Code 中登录')

    $accountName = '本地 Kimi Code'
    $accountEmail = '未找到登录信息'
    try {
        $accountDisplay = Get-KimiAccountDisplay -Credential (Get-KimiCredential)
        $accountName = $accountDisplay.Name
        $accountEmail = $accountDisplay.Email
    }
    catch {
        # A failure snapshot must still render even if credentials are
        # unreadable; the reason line carries the actual error.
    }

    return [pscustomobject]@{
        ProviderId = 'Kimi'
        AccountId = (Get-PersistedConfigProfileId -Provider 'Kimi')
        Available = $false
        RemainingPercent = 0
        HasProgress = $false
        WindowLabel = '5 小时余量未知'
        ResetDate = '暂无'
        ResetCountdown = $Reason
        FiveHourAvailable = $false
        FiveHourUsedPercent = 0
        FiveHourRemainingPercent = 0
        FiveHourResetDate = '暂无'
        FiveHourResetCountdown = '等待 5 小时额度数据'
        FiveHourResetAt = $null
        WeeklyAvailable = $false
        WeeklyUsedPercent = 0
        WeeklyRemainingPercent = 0
        WeeklyResetDate = '暂无'
        WeeklyResetCountdown = '等待每月额度数据'
        WeeklyResetAt = $null
        SecondaryPeriod = 'Monthly'
        KimiWeeklyAvailable = $false
        KimiWeeklyUsedPercent = 0
        KimiWeeklyRemainingPercent = 0
        KimiWeeklyResetDate = '暂无'
        KimiWeeklyResetCountdown = '等待每周额度数据'
        KimiWeeklyResetAt = $null
        ResetCount = '未提供'
        PlanType = ''
        Plan = '--'
        PrimaryQuotaPeriod = 'FiveHour'
        AccountName = $accountName
        AccountEmail = $accountEmail
        TodayTokens = 0
        TodayInputTokens = 0
        TodayOutputTokens = 0
        TodayCachedTokens = 0
        TodayCacheHitPercent = 0
        LastTurnTokens = 0
        InputTokens = 0
        OutputTokens = 0
        CachedTokens = 0
        CacheHitPercent = 0
        ContextPercent = 0
        SampledAt = Get-Date
        ResetAt = $null
        Status = '等待数据'
        Source = $Reason
        Model = '暂无本地记录'
    }
}

function Get-KimiDemoSnapshot {
    return [pscustomobject]@{
        ProviderId = 'Kimi'
        AccountId = (Get-PersistedConfigProfileId -Provider 'Kimi')
        Available = $true
        RemainingPercent = 90
        HasProgress = $true
        WindowLabel = '5 小时余量'
        ResetDate = '9月8日 18:04'
        ResetCountdown = '2 小时 36 分钟后'
        FiveHourAvailable = $true
        FiveHourUsedPercent = 10
        FiveHourRemainingPercent = 90
        FiveHourResetDate = '9月8日 18:04'
        FiveHourResetCountdown = '2 小时 36 分钟后'
        FiveHourResetAt = [DateTimeOffset]::Now.AddHours(2)
        WeeklyAvailable = $true
        WeeklyUsedPercent = 2
        WeeklyRemainingPercent = 98
        WeeklyResetDate = '1月20日 00:00'
        WeeklyResetCountdown = '26 天后'
        WeeklyResetAt = [DateTimeOffset]::Now.AddDays(26)
        SecondaryPeriod = 'Monthly'
        KimiWeeklyAvailable = $true
        KimiWeeklyUsedPercent = 9
        KimiWeeklyRemainingPercent = 91
        KimiWeeklyResetDate = '9月15日 21:04'
        KimiWeeklyResetCountdown = '6 天 11 小时后'
        KimiWeeklyResetAt = [DateTimeOffset]::Now.AddDays(6)
        ResetCount = '未提供'
        PlanType = 'LEVEL_ADVANCED'
        Plan = 'Advanced'
        PrimaryQuotaPeriod = 'FiveHour'
        AccountName = '本地 Kimi Code'
        AccountEmail = '密钥 ••••a1b2 · 演示配置'
        TodayTokens = 96420
        TodayInputTokens = 95180
        TodayOutputTokens = 1240
        TodayCachedTokens = 88260
        TodayCacheHitPercent = 92.7
        LastTurnTokens = 21381
        InputTokens = 21100
        OutputTokens = 102
        CachedTokens = 18176
        CacheHitPercent = 86.1
        ContextPercent = 0
        SampledAt = Get-Date
        ResetAt = [DateTimeOffset]::Now.AddHours(2)
        Status = '状态舒适'
        Source = '演示数据'
        Model = 'kimi-for-coding/k3'
    }
}
