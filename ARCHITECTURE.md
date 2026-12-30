# 架构说明

Remaining Margin Float 保持 Windows PowerShell 5.1、WPF 和零运行时第三方依赖。
源码按职责拆分，但所有组件仍在同一个脚本作用域中执行，以保持窗口状态、事件
处理和异步刷新行为与原单文件版本一致。

## 两种运行形态

### 源码模式

`src\RemainingMarginFloat.ps1` 是统一入口。它读取 `src\Components.psd1`，
按照清单顺序点源各组件，并从 `src\UI\MainWindow.xaml` 加载窗口布局。

### 发布模式

`Build-Package.ps1` 使用同一个组件清单，将入口头部、XAML 和全部组件合并为
一个带 UTF-8 BOM 的 `RemainingMarginFloat.ps1`。发布启动器验证这个脚本的
SHA-256 后，在当前进程的 STA PowerShell Runspace 中初始化它。初始化管线
结束后，C# 启动器接管 WPF `ShowDialog()` 消息循环，使 Runspace 在等待 UI
事件时保持空闲。UI 的生产事件委托通过统一桥接器，在同一 STA 线程上创建短
PowerShell 管线并串行执行。若事件在另一回调执行期间重入，桥接器会先排入
WPF Dispatcher，待当前回调结束后继续执行。

源码模式便于维护，发布构建目录继续保持五个可审查的应用文件：

- `RemainingMarginFloat.exe`
- `RemainingMarginFloat.ps1`
- `README.txt`
- `LICENSE`
- `PRIVACY.md`

`Build-Installer.ps1` 再将这五个文件编译成 Inno Setup 安装程序。正式 Release
只发布 `*-Setup.exe` 与其 SHA-256；安装器提供用户级默认目录、可选安装位置、
开始菜单/桌面快捷方式、覆盖升级和卸载。安装目录写入当前用户注册表后，开机
启动直接指向稳定安装路径；便携目录仍使用原有哈希命名托管副本。安装器额外
内嵌并安装 `Stop-RunningInstances.ps1`：安装与卸载开始前按安装路径精确终止
残留的应用实例（无窗口的后台修复进程立即终止，主窗口先优雅关闭、8 秒宽限后
强制结束，上限 30 秒），只匹配安装目录下的进程，不影响其他路径的便携副本。

## 组件职责

| 目录 | 职责 |
|---|---|
| `App` | 应用初始化、Provider 刷新协调和后台历史补录生命周期 |
| `Core` | 用量快照契约、Provider 价格目录、趋势历史、加密全量状态仓库、耗尽预测和窗口几何等核心逻辑 |
| `Providers` | Codex、DeepSeek 与 Kimi Code 数据读取、解析和快照生成 |
| `Infrastructure` | 本地配置、DPAPI、开机启动、版本更新、持久化和脱敏运行日志 |
| `UI` | WPF 窗口、状态渲染、交互、托盘与 XAML（含浅色 / 深色双模式外观） |
| `Diagnostics` | 数据、窗口、视觉和发布所需的自诊断流程 |

## 浅色 / 深色外观模式与高对比度

外观只提供 Light（浅色）与 Dark（深色）两种模式，不提供多套主题、JSON 主题导入或 AI 主题套件；
`src/Themes/`、`ThemeAuthoring.ps1`、`ThemeHost.ps1`、`ThemeCatalog.ps1`、`ThemeDiagnostics.ps1`、
`Test-Themes.ps1` 与 `docs/THEMES.md` 均已移除。右键菜单与托盘菜单提供「外观」子菜单，内部严格只有
「浅色」「深色」两项（WPF `MenuItem` 与 WinForms `ToolStripMenuItem` 的勾选状态由
`Sync-AppearanceMenus` 统一同步，点击经 `Set-AppearanceMode` 切换），不再包含「主题」入口。
`settings.json` 保存 `AppearanceMode`（`'Light'` / `'Dark'`）；首次未设置时非诊断运行读取系统
`AppsUseLightTheme`（暗色为 Dark，其余为 Light），诊断运行固定默认 Light 以保证探针可重复。
旧版 `ThemeId` 在恢复时忽略、不再写入；历史遗留的 `themes/` 目录不读取、不删除。

`MainWindow.xaml` 所有文字、底色、边框、轨道、徽标、按钮与趋势线均绑定语义画刷键（`Surface`、
`TextPrimary`、`TextSecondary`、`TextMuted`、`Track`、`Border`、`Divider`、`Champagne`、
`ChartLine`、`Sage`、`StatusStrong` 等），XAML 骨架两种模式完全共用。切换模式时
`Get-RmfAppearanceTokens` 给出静态 token 色，经冻结安全的 `Set-RmfBrushColor` 更新资源画刷，
`Set-UsageStatusPalette` 再按「当前模式 + 余量档位（≥40 / 21–39 / ≤20）或未知 / 纯余额」设置
`Sage`（进度条、指示点、趋势线终点与顶线）与 `StatusStrong`（状态文字）：浅色用深色档（`#3E6A52` /
`#8F6B2A` / `#B84B3B`），深色用亮色档（`#8FC3A2` / `#C8B478` / `#E58B7B`），底色始终跟随 `Surface`
（浅色 `#FCFCFA`、深色 `#171D1A`）不染余量色。浅色的主数字色 `#1C211E` 与深色的 `#ECEFEA` 均对底
满足高对比度。`Set-RmfBrushColor` 处理 WPF 渲染后画刷冻结（`IsFrozen`）的情况：未冻结原地改 `.Color`，
已冻结则替换新画刷实例。

`Set-HeaderGeometry` 统一维护紧凑（宽 80 高 80、标签省略 `TextTrimming`、内缩底部进度线）与展开态
（顶部主读数区、1px `CompactDivider`、内边距与字号）的几何与行高；展开总高度契约保持 Plus 522、
Pro 474、Kimi 双长期窗口 570、DeepSeek 560、空态 220、`MaxHeight` 570；`Get-QuotaCardBandSpecs`
决定卡槽内容与顺序（Kimi 先每周后每月），趋势仍由 `Set-TrendChart` 用固定 `Width="158"` 画布绘制
平滑折线（避免宽度回退 NaN）。Windows 高对比度开启时 `Apply-SystemAccessibilityTheme` 与各动态
画刷分支接管为系统色。`Test-Diagnostics.ps1` 的 `AppearanceModesWork` 探针实测两种模式切换、颜色
更新与两组菜单勾选同步；发布 GUI 探针与 `B4` 菜单分组探针验证「外观」仅两项且「主题」入口不存在；
`-CaptureVisuals` 在预置 `AppearanceMode` 的隔离配置下输出两种模式的真实 WPF 截图。

## 配置档案（多账号）

`Core\ConfigProfiles.ps1` 负责同一个数据源下的多套已保存配置。磁盘上只保存用户
手动创建的条目（`%LOCALAPPDATA%\RemainingMarginFloat\configs.json`，带
`SchemaVersion`、原子写与互斥锁，Key 使用 DPAPI `CurrentUser`）；「本机读取」
是读取时派生的虚拟条目，固定排在首位，既不会被写入磁盘，也无法编辑或删除。

- 地址归一化：Kimi 补 `https://`、去尾斜杠、补 `/v1`，请求 `{base}/usages`；
  DeepSeek 额外剥掉 `/v1` 与 `/anthropic`，请求 `{base}/user/balance`；
  非 http/https 一律拒绝
- 凭证解析：`Get-ResolvedConfigProfile` 记住的配置优先，取不到时回落「本机读取」；
  一旦选中手动配置，本机 CLI 的自动读取不再覆盖它
- 迁移：旧 `kimi.json` / `deepseek.json` 的手写 Key 生成一条名为「配置 1」的条目，
  幂等，旧文件保留不写以保证降级可用

账号维度下沉到所有跨时间的存储：快照契约带 `AccountId`，趋势样本、花费台账、加密
状态快照与提醒去重键都按 `ProviderId + AccountId` 分组。多配置之前写入的历史没有
`AccountId`，只在当前配置尚无自身记录时被它接管；一旦该配置有了自己的记录就不再
混入，避免两个账号共用一条曲线。在途请求记录发起时的 `AccountId`，完成时校验不
匹配则丢弃，避免切换瞬间把上一个账号的数据画到新账号界面上。该校验两侧都必须用
`Get-EffectiveConfigProfileId`（当前实际生效的档案 id，默认「本机读取」档案为
`auto-<provider>`），不能直接用 `Get-ActiveConfigProfileId`：后者在未选中自定义
档案时是空字符串，会把默认档案自己的响应误判为上一个账号的迟到结果而全部丢弃。
落盘快照的 `AccountId` 仍按既有约定在无自定义档案时保持空字符串，不得改为
`auto-<provider>`，否则历史趋势与花费台账会对不上。

空态分三种：全新安装没有任何配置时完全空白且不显示任何文案；当前数据源无可用凭证时
空白加「尚未添加配置」；密钥已存储但无法解密时空白加「密钥无法解密，请重新输入」。
`Invoke-Refresh` 在 Codex 分支之前先检查空态，否则空窗口会静默去读取 Codex。

## Provider 契约

Provider 最终向 UI 返回统一快照。`Core\UsageSnapshot.ps1` 在渲染前检查公共
字段，至少包含：

- `ProviderId`
- `Available`
- `HasProgress`
- `RemainingPercent`
- `WindowLabel`
- `Plan`
- `AccountName` / `AccountEmail`
- `SampledAt`
- `Status`
- `Source`
- `AccountId`（无配置的数据源为空字符串）

Codex 快照还携带 `FiveHour*` 与 `Weekly*` 两组周期字段，包括可用性、已用百分比、
剩余百分比和重置时间，并通过 `PlanType` 与 `PrimaryQuotaPeriod` 明确套餐和主周期。
Plus 的 `RemainingPercent` / `HasProgress` 代表 5 小时窗口；`pro` / `prolite` /
`promax` 代表每周窗口。趋势与历史样本按 `FiveHour` / `Weekly` 隔离，`RemainingPercent`、
`HasProgress`、`PrimaryQuotaPeriod` 与 `ResetAt` 始终取套餐主窗口。头部展示是
例外：长期窗口可用且剩余为 0 时，紧凑数字、窗标签、进度条、贴边能量条、重置行
与托盘文本改绑该长期窗口（`Get-CodexQuotaBinding`），但快照字段保持不变，以免把
长期窗口的 0 写进 5 小时趋势通道。低余量提醒与快速下降提醒按各自配额窗口独立判断。
`Weekly*` 是长期窗口的通用槽位：Codex 存放每周数据；Kimi Code 存放月度数据并用
`SecondaryPeriod='Monthly'` 标明周期，旧版 Kimi 每周数据则保持 `Weekly`。

KimiProvider（`Providers\KimiProvider.ps1`）从本机 Kimi Code（CLI 或
Windows 桌面端，两者共用同一数据目录）的本地配置解析
凭证：优先 `credentials\*.json` 的 OAuth 访问令牌（只读 access token，不刷新），
回退 `config.toml` 中 `[providers.*]` 段的 `api_key` 与 `base_url`
（`Select-KimiConfigProvider` 在多个候选中优先选择显式配置的 provider，
桌面端登录写入的 `[providers."managed:..."]` 托管条目仅在没有其他候选时
使用，因为其 key 可能是已过期的令牌），并尊重
`KIMI_CODE_HOME` 环境变量。自动凭证被官方接口判定失效（401）且存在不同的
手动 Key 时，进程内将自动凭证标记为拒绝并立即改用手动 Key 重试
（`Test-KimiManualCredentialFallback`，重启后重新优先尝试自动凭证）；
其余自动读取不可用的情况，回退到用户在“Kimi Code
手动配置…”窗口中输入的 API Key：手动 Key 使用 DPAPI `CurrentUser` 加密，
与 KeyHint 后四位一起保存在 `%LOCALAPPDATA%\RemainingMarginFloat\kimi.json`，
并已加入旧目录 `CodexMarginFloat` 的迁移白名单；快照账号行注明凭证来源
（Kimi Code（OAuth 登录）/ Kimi Code（config.toml）/ 手动配置）。
Kimi 数据根有两种定位模式：默认读取 `%USERPROFILE%\.kimi-code`（或
`KIMI_CODE_HOME` 环境变量，该变量始终最优先）；勾选「在 WSL 中使用」
（`KimiUseWsl` 设置，菜单项仅 Kimi 数据源激活时可见）后，
`Resolve-KimiWslDataRoot` 改为枚举注册表
`HKCU\Software\Microsoft\Windows\CurrentVersion\Lxss` 下的发行版（不调用
`wsl.exe`），依次通过 `\\wsl.localhost\<发行版>` 与 `\\wsl$\<发行版>` 在
`root\.kimi-code` 与 `home\*\.kimi-code` 候选中定位首个含 `config.toml`、
`credentials` 或 `sessions` 之一的目录，解析结果（含未命中）按进程缓存，
切换开关时清空。WSL 模式下找不到数据根时各读取点返回空结果（界面显示
“余量未知 / 暂无本地记录”），不回退 Windows 侧数据；凭证来源标注相应
区分为 Kimi Code CLI（WSL · OAuth 登录）/ Kimi Code CLI（WSL
config.toml）。官方配额接口为 GET `{base_url}/usages`（Bearer
认证，默认 `https://api.kimi.com/coding/v1`），返回 300 分钟的 5 小时滚动窗口
与长期配额。Kimi Code 已把长期配额从每周改为每月：优先读取摘要字段
`usages.limit_month_code`，缺失或非法时回退 `usages.limit_month_total`，周期
记为 `Monthly`；旧接口的 `usage`（需含 `used`）与 `usages.limit_7d` 每周字段
仍作兼容回退，周期记为 `Weekly`。`limits[]` 只在 5 小时窗口有活跃
使用时返回；空闲或刚重置时须回退到摘要字段 `usages.limit_5h`（`used_ratio`
与 `reset_time`），避免主额度在窗口间隙退化为“未知”。快照契约字段与 Codex
对齐：复用 `FiveHour*` / `Weekly*` 两组周期字段（`Weekly*` 为长期窗口槽位，
Kimi 下存放月度数据并由 `SecondaryPeriod` 标明 `Monthly` / `Weekly`），5 小时
窗口为主额度，长期窗口为补充；5 小时缺失时由长期窗口作为主额度，
`PrimaryQuotaPeriod` 随之记为 `Monthly` 或 `Weekly`。Kimi 月度样本在历史、
提醒与预算中的 `QuotaPeriod` 记为 `Monthly`，与旧版 `Weekly` 样本隔离。本地
Token 统计解析 `sessions\**\agents\main\wire.jsonl` 的 `usage.record` 记录
（inputOther/output/inputCacheRead/inputCacheCreation），汇总今日 Token、
最近一轮与缓存命中率，并跳过子代理目录。官方接口失败时沿用上次成功快照，
数据过期后按“余量未知”展示，不伪装 0%。

Provider 可以附加自己的余额、Token、缓存和重置字段，但 UI 的公共状态不应
直接依赖 Provider 的网络响应结构。

## 应用状态

跨组件状态仍由统一脚本作用域持有，以兼容 Windows PowerShell 5.1 和发布宿主。
刷新生命周期已经收敛到 `$script:AppContext.Refresh`：忙碌状态、绝对刷新截止
时间、Codex 请求与重试、DeepSeek 请求都由同一个上下文管理。新增刷新状态时
应优先扩展该上下文，不再增加平行的顶层 `$script:` 变量。

Provider 的响应和日志契约使用 `tests\fixtures` 中的固定脱敏样例回归；价格
常量集中在 `Core\ProviderCatalog.ps1`，修改价格时必须同步调整契约断言。

## 维护约束

- 新组件必须登记在 `src\Components.psd1`，顺序即执行顺序。
- 自动更新只检查公开的 GitHub 最新正式 Release；版本必须是三段语义版本，
  安装器与校验文件必须匹配固定命名及本仓库 HTTPS 下载路径。下载完成后必须
  验证文件大小、SHA-256 和安装器内嵌版本。手动流程只有 Authenticode 有效且
  证书指纹位于代码内置可信列表时才允许应用启动安装器；可信列表为空时只能
  打开文件所在位置。自动流程必须由安装版用户明确启用并接受未签名风险警告，
  只允许在 Windows 报告为可访问互联网、非计费、非漫游且未受流量限制的连接
  上执行。静默参数不得指定安装目录或任务、不得强制结束进程、不得重启 Windows；
  应用重启只能由安装器专用参数与受控 `[Run]` 条目完成。
- 组件不得自行创建新的顶层 Runspace 或改变 STA 模式。
- 打包宿主的 Runspace / 消息循环所有权注入和 UI 事件桥不得删除；生产 UI
  的事件与 Dispatcher Action 都必须通过 `New-RmfEventHandler` /
  `New-RmfAction` 注册。发布测试会实际触发窗口失焦与回调重入，防止
  `ScriptBlockDelegateInvokedFromWrongThread` 和嵌套调用状态异常回归。
  桥接回调经 `Invoke-Command` 在宿主 Runspace 中另起作用域执行，读不到
  定义处的函数局部变量；回调体只能引用 `$script:` 作用域状态或在回调
  内部自行求值（贴边校准的延迟采样状态因此经
  `$script:PendingEdgeAlignmentSamples` 队列传递）。
- UI 事件桥必须在 Runspace 关闭前停止接收回调，并在单个回调失败时隔离异常，
  不得把 PowerShell Runspace 异常传播成 WPF Dispatcher 的未处理异常。
- 官方余量请求期间，1 秒刷新计时器仍须更新等待时间；发布测试必须实际观察
  到计时器推进后才能通过。
- 自动刷新使用绝对的 `NextRefreshAt` 截止时间计算剩余秒数，不依赖 Tick 次数
  递减；任一刷新完成回调异常都必须解除忙碌态并重新安排下一次刷新。
- 自动刷新间隔固定为 60 秒；手动、自动和启动后的首次成功刷新都必须保存完整
  状态。启动时先恢复当前 Provider 的最后有效快照，随后再执行正常刷新；退出
  时补存最后一次有效快照。失败或仅用于展示的回退快照不得写入状态仓库。
- 完整状态保存在 `%LOCALAPPDATA%\RemainingMarginFloat\state-history`，使用
  “时间节点 + 内容寻址对象”结构：节点记录采集/观察时间、Provider、应用版本
  和 SHA-256，正文排除 `SampledAt` 后哈希去重，并用 DPAPI `CurrentUser`
  加密。账户显示名和邮箱可以作为页面状态加密保存，但所有凭据类字段必须在
  序列化前排除。
- 全量状态严格使用滚动 168 小时保留期。每次保存只追加当日 JSONL 节点分片并
  原子替换小型 `current.json`；轻量过期清理每小时最多运行一次，不得在 UI
  刷新或关闭路径重读、重写整个历史。旧 `manifest.json` 在滚动窗口内兼容读取，
  过期后移除。读取最新对象失败时必须向前回退到最近的有效对象。
- `usage-history.jsonl` 通过已编译的有界扫描器读取，在进入 PowerShell/UI 分析前完成
  格式校验、8 日保留窗口和去重，避免逐行 `ConvertFrom-Json` 阻塞主线程。
  磁盘仍保留每个采样；UI 分析对长时间平坦区间使用每 5 分钟代表点，并额外保留所有
  值变化前后的边界点，确保重置、快速下降和趋势拐点不丢失。
- 花费台账（`Core\SpendLedger.ps1`，`%LOCALAPPDATA%\RemainingMarginFloat\`
  `spend-ledger.json`）保存从真实余额变化推导的每日花费，只保留当前月与上一个月；
  7 天保留期的 `usage-history.jsonl` 不足以回答“本月花了多少”，月级统计只能来自
  该台账。台账由 `Update-UsageHistory` 在写入趋势样本后喂入，且必须喂
  `Add-UsageHistorySample` 返回的 `CurrentSamples`：不可用快照会把余额报成 0，
  而完整样本列表是整段历史，两者都会算错。只有 `MetricType = 'Balance'` 的归一化
  样本可以进入台账。
- 归属规则：相邻两次观测间隔 ≤ 20 分钟，或间隔更长但落在同一本地日，下降全额计入
  后一次观测的本地日期；间隔 > 20 分钟且跨本地日时，不猜测具体日期——同月内计入
  当月 `GapDrop`（当日不计，卡片标注“含断档”），跨月则不计入任何月
  （`UnattributedDrop`，月卡片标注“含断档”）。余额上升（充值、赠金）只抬高基线并
  记入当日 `Credit`，不得冲减 `Spent`。
- 台账读取必须纯内存：`Read-SpendLedger` 用 `$script:SpendLedgerCache` 缓存，
  `Get-SpendSummary` 不读盘、不抛异常。`Update-UsageView` 每分钟执行，且
  `-DisplayOnly` 恢复路径同样会走到卡片赋值区，任何一次读盘都会打在主线程上。
  写入使用 `Write-UsageStateAtomicText` 加独立命名互斥体，余额未变化时跳过写盘；
  台账损坏或超限时回退空台账并记入运行日志，不得阻断启动或刷新。
  台账不含账号名称、邮箱与凭据字段，不进入“数据与诊断”导出。
- 启动时可以从全量状态补录 `usage-history.jsonl` 缺失的归一化余量样本，但只
  能由当前 Windows 用户在本机解密，并且不得把账户显示名、邮箱或其他页面字段
  写入趋势历史。补录按 Provider、指标、单位和 UTC 采样时间去重；
  `state-history\usage-history-backfill.json` v2 只记录完成时间、覆盖样本数和
  SHA-256 覆盖指纹。只有指纹与完成时间之前的趋势历史一致时才能沿用增量游标，
  否则必须重新扫描滚动 168 小时窗口，避免导入、清理或替换历史后漏补样本。
- 历史补录在首次刷新完成后转入隐藏后台进程，不得阻塞首屏显示；若用户在补录期间刷新，完成后自动补执行一次。补录进程携带父进程 PID，启动器内的看门狗线程在父进程消失后 3 秒内自行退出，避免孤儿进程长期锁定安装目录。
- 运行日志使用脱敏 JSONL，记录关键生命周期事件和慢操作；单文件 2 MB、
  4 个备份上限。日志失败必须被隔离，不得影响启动、刷新或关闭。
- v1.9.0 之前的 v1/v2 Codex 百分比历史没有 `QuotaPeriod`，其既定语义为每周
  额度；读取时必须迁移为 `Weekly`。v3 及后续记录缺少或包含非法周期时仍须拒绝，
  防止损坏数据进入趋势；所有趋势、预测和提醒继续按周期隔离。
- Codex、DeepSeek 与 Kimi Code 的瞬时失败统一使用有界指数退避，并尊重服务端
  `Retry-After`；显示上次成功快照时必须标记采样年龄和失败原因，且不得把展示
  用回退快照写入历史或再次触发提醒。
- Windows Forms 返回的显示器工作区是物理像素，进入 WPF 布局前必须按当前窗口
  `DpiScaleX` / `DpiScaleY` 转换为逻辑坐标。贴边状态下需监测显示器、DPI 与
  任务栏工作区变化，并重新锚定到当前工作区。
- Codex 会话读取只扫描有界文件尾和最近的额度候选，不得因尾部缺少
  `token_count` 而回扫整个历史日志；今日 Token 汇总仍覆盖当天全部会话。
- Codex 官方与本地限额都必须按窗口时长识别 300 分钟的 5 小时窗口和
  10080 分钟的每周窗口，不得假定 `primary` / `secondary` 的固定含义。Plus 缺少
  明确的 5 小时字段时展示为 5 小时未知；`pro` / `prolite` / `promax`（Pro 的
  $100、$200、$500 三档）始终选择每周字段。
  头部改绑每周窗口必须读取原始 `Weekly*` 字段：回写后的 `HasProgress` /
  `RemainingPercent` 在窗口不可用时同样是 0，据此判断会把「余量未知」误判为
  「每周用完」。绑定只作用于展示函数，不得写进 `Get-CodexQuotaPresentation`，
  否则窗口高度、告警作用域键与启动气泡文案都会被连带改变。
- DeepSeek 本地用量由两个来源合并：Claude Code 日志只接受 `deepseek` 开头的
  模型，显式排除 `claude` 模型；dsh 只读取
  `%USERPROFILE%\.dsh\storages\session_projcache\sessions\*.json` 中 DeepSeek
  模型会话的累计，按会话最后活动时间归入今日或本月。dsh 原始会话日志是 zstd
  压缩的多帧 JSONL，Windows PowerShell 5.1 没有可用的解压器，因此以 dsh 自己
  写出的明文投影缓存为准；该缓存只提供会话级累计，不能拆分单次请求或跨天增量。
- DeepSeek 日志先按完整路径、修改时间和文件长度构建清单键；清单未变化时复用
  今日、本月和最近消息的聚合结果，新增、删除或修改日志后才使用逐文件缓存重新
  聚合。日期或月份边界必须进入清单键，避免跨日复用旧统计。dsh 投影缓存使用同样
  的清单键与逐文件缓存。
- 低余量提醒阈值限制为 1–99 的整数，默认 20；阈值与提醒开关写入 `settings.json`
  的 `AlertSettings` 节点，按 `Codex` / `Kimi` / `DeepSeek` 分组，读取非法旧值时
  回退默认值，不得阻止窗口启动。旧版本的平铺键只用于首次迁移与降级镜像，真源
  始终是每个数据源各自的那一份；`$script:` 上的阈值与开关是当前数据源的镜像，
  切换数据源、保存设置与恢复设置后都必须调用 `Sync-ActiveAlertSettings`。
  序列化必须保留嵌套深度（`ConvertTo-SettingsJson`），否则整块设置会被压成字符串。
- 提醒判定不得依赖当前数据源：低余量检查读快照自带数据源的那套阈值，Codex 与
  Kimi Code 按 5 小时 / 长期配额（Codex 每周、Kimi Code 每月）两条独立规则判断、
  各自去重，DeepSeek 的金额阈值在未设置预算基准时同样有效。诊断从默认值起步，
  不读取运行机器上的设置文件。Kimi 的长期配额阈值仍沿用 `LowWeeklyThreshold` /
  `RapidWeeklyPercent` / `BudgetPercentWeekly` 等既有设置字段，字段名是历史兼容名。
- 快速下降时间范围限制为 5–1440 分钟；百分比点阈值限制为 0.1–100，金额
  阈值限制为 0.01–1,000,000,000。Codex 与 Kimi Code 固定使用百分比点，
  DeepSeek 可在百分比点与余额金额之间切换，所有规则均原子校验后写入
  `settings.json`。
- Kimi Code 的自动凭证只读使用本地配置（CLI 与 Windows 桌面端共用数据目录，OAuth 访问令牌不刷新），不得写入
  应用设置、日志、趋势历史或完整状态；手动配置的 API Key 只能以 DPAPI
  `CurrentUser` 加密形式保存在 `kimi.json`，同样不得进入日志或历史。官方
  `usages` 接口与 Codex 共用有界退避重试（上限 30 秒，尊重 `Retry-After`），
  官方接口另有 15 秒快缓存。
- 诊断提前结束时使用 `RmfStopLoading` 控制流，不直接依赖点源脚本中的 `exit`。
- XAML 仅在 `src\UI\MainWindow.xaml` 维护，构建时自动嵌入。
- 收起详情的箭头按钮固定停靠在窗口右上角（`Surface` 内 `Grid.Row="0"`，右对齐、
  顶对齐），不放在账号行内：Kimi 的账号名（`Kimi Code · <配置名>`）与凭证行
  （`密钥 ••••xxxx · <来源>`）都会顶到账号行右边缘，行内右对齐的按钮会压住这两行
  文字。账号行因此必须让账号名按 `TextTrimming` 截断、套餐徽标固定在行尾；按钮
  可见性随展开状态切换，不能依赖 `DetailsPanel` 的折叠。视觉诊断的
  `CollapseControlInWindowCorner` 探针用 Kimi 长度的账号名与凭证行实测几何位置，
  改回旧布局会直接失败。
- 检查更新的网络链路必须遵守以下规则，任何改动都要保持：
  - `api.github.com` 未认证配额按来源地址共享（60 次/小时），在公司、学校、
    移动网络等共享出口上经常耗尽，因此**任何 API 失败都必须继续走 `releases/latest`
    重定向回退**，不能只对 HTTP 403/429 回退。传输层失败（超时、TLS、DNS、连接
    重置）没有状态码，同样要走回退。
  - 回退链路的信任边界是 `Get-GitHubRedirectReleaseTag` 的 host 与路径白名单，
    放宽触发条件时不得放松这一校验。
  - 安装程序是否存在**一律以 `releases/expanded_assets/<tag>` 页面为准**，不得
    去探测下载端点：GitHub 对下载端点的限流远严于 API，会返回 HTML 404 页，
    按状态码判断会把限流误报成「该版本没有安装程序」。
  - `expanded_assets` 只给出取整后的人类可读大小，所以该路径的
    `InstallerSizeExact` 为 `$false`，`Assert-UpdatePayload` 只校验上限。完整性
    仍由全文件 SHA-256、安装器内嵌版本号和 host/路径白名单保证，这三项任何
    情况下都不得省略。
  - 检查成功才把下次检查推到 6 小时后；失败按 1m/5m/20m/60m 阶梯重试。启动后
    第一次自动检查不得早于 30 秒，此时网络通常尚未就绪。
  - 安装程序必须流式落盘（`ResponseHeadersRead` → `ReadAsStreamAsync` →
    `CopyToAsync`），超时判定基于字节数是否停止增长，而不是传输总时长，否则慢速
    但仍在进行的链路会被误杀。`ResponseHeadersRead` 下 `HttpResponseMessage`
    只能在拷贝结束后释放，提前释放会连带释放内容流并中断传输。
  - 下载失败必须丢弃缓存的 `HttpClient` 重建连接后重试一次；长期复用的连接池在
    被限流时会持续失败。
  - 整个操作必须有看门狗兜底（元数据 90 秒、下载 300 秒），保证菜单不会永久停在
    「正在检查更新…」而无法再次点击。
  - 更新子系统的每次阶段转换都必须写 `Update.*` 运行日志，失败要带阶段、状态码与
    异常类型，否则问题无法事后追溯。
  - 诊断必须覆盖 API 传输层失败后的回退链路。新增此类探针后要先在修复前的代码
    上实测其确实失败，否则不能证明它是有效回归测试。
- 发布包仍以最终合并脚本的 SHA-256 为信任边界。
- 趋势历史只保存脱敏的归一化余量样本，保留期固定为 8 天。
- DeepSeek 有预算基准时，同一采样时间同时记录百分比和余额；前者用于相对
  趋势，后者用于不受预算变更影响的金额快速下降判断。
- 趋势历史 v3 同时保存 UTC、当前本地日期、时区、偏移和额度周期；读取、导入时
  按当前时区重新校准本地日期，并兼容 DeepSeek 的 v1/v2 JSONL。Codex v1/v2
  无周期百分比样本按既定语义迁移为 `Weekly`；v3 及后续缺失或包含非法周期的
  样本必须拒绝。新记录只与相同 `FiveHour` / `Weekly` 周期比较，避免套餐切换后
  污染趋势或触发快速下降误报。头部改绑每周窗口只改展示，样本周期与样本值仍取
  套餐主窗口，重设时间同理。未来时钟偏差样本可以保留在文件中，但不得进入
  当前趋势与预测。
- 使用记录导入必须与现有样本按 Provider、指标、单位和 UTC 时间去重合并；
  导出和运行诊断不得包含账户名称、邮箱、Token、API Key 或原始日志。
- 普通 `push` 与 `pull_request` 通过 Windows 持续集成执行语法解析、源码诊断、
  打包、真实运行策略及安装/卸载检查；标签发布继续由独立发布工作流负责。
- `CheckRefreshPerformance` 使用真实本地 Codex 与 DeepSeek 日志记录冷启动、
  热读取耗时，并用 8 MB 合成日志验证 Codex 会话读取始终限制在文件尾部；
  同时验证 DeepSeek 聚合缓存命中和日志追加后的失效重算。该诊断只在开发和
  CI 主动调用时运行，不改变生产刷新流程，也不保存用户数据。
- CI 与发布工作流固定使用 PSScriptAnalyzer 1.25.0 检查错误级问题，并在独立
  空用户目录中执行刷新性能回归，确保全新环境没有本地日志时仍可完成诊断。
