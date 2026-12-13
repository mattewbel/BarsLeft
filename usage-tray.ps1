# Bars Left (AI 사용량 트레이 / AI usage tray)
# Copyright (c) 2026 mattewbel. PolyForm Noncommercial 1.0.0: 비상업적 용도로만 (LICENSE 파일 참고)
# 트레이 아이콘을 클릭하면 Claude Code / Codex / agy 남은 사용량을 보여줍니다. 데이터는 이 PC의 CLI에서만 읽고 어디에도 보내지 않습니다.
# 실행: Start-BarsLeft.cmd (창 없이 트레이에만 뜸). 검사: powershell -File usage-tray.ps1 -SelfTest
param([switch]$SelfTest)
$version = '1.0.7'

# ---------- 백그라운드에서 도는 부분 (CLI 실행 + 출력 해석) ----------
$lib = @'
function New-Usage([string]$window, [string]$name, $left, $reset) {
    [pscustomobject]@{ Window = $window; Name = $name; Left = [int][math]::Min(100, [math]::Max(0, [math]::Round([double]$left))); Reset = $reset }
}

function Convert-ClaudeUsage([string]$text) {
    foreach ($line in $text -split "`r?`n") {
        # 가운뎃점(·)이 깨져 들어와도 되게 .*? 로 건너뜀
        if ($line -match '^\s*Current (session|week)(?: \((.+)\))?: (\d+(?:\.\d+)?)% used.*?resets (.+?)(?: \([^)]*\))?\s*$') {
            $name = if ($Matches[2] -and $Matches[2] -ne 'all models') { $Matches[2] } else { '' }
            $window = if ($Matches[1] -eq 'session') { '5h' } else { 'week' }
            $used = [double]$Matches[3]; $reset = $Matches[4]
            try {
                $r = [datetime]::ParseExact($reset, [string[]]@('MMM d, h:mmtt', 'MMM d, htt', 'h:mmtt', 'htt'), [cultureinfo]'en-US', 'AllowWhiteSpaces')
                # 날짜 없는 "3pm"은 이미 지났으면 내일, 연도 없는 "Jan 2"는 지났으면 내년
                if ($reset -match '^[A-Za-z]{3} ') { if ($r -lt (Get-Date).AddDays(-1)) { $r = $r.AddYears(1) } elseif ($r -gt (Get-Date).AddDays(300)) { $r = $r.AddYears(-1) } } elseif ($r -lt (Get-Date)) { $r = $r.AddDays(1) }
                $reset = $r
            } catch {}
            New-Usage $window $name (100 - $used) $reset
        }
    }
}

function Convert-CodexUsage($msg) {   # $msg: JSON-RPC 응답(해석된 객체)
    $rl = $msg.result.rateLimits
    foreach ($w in @($rl.primary, $rl.secondary)) {
        if ($null -eq $w -or $null -eq $w.usedPercent) { continue }
        $window = switch ($w.windowDurationMins) { 300 { '5h' } 10080 { 'week' } default { if (-not $w.windowDurationMins) { '' } elseif ($w.windowDurationMins % 60) { "$($w.windowDurationMins)m" } else { "$($w.windowDurationMins / 60)h" } } }
        $reset = if ($w.resetsAt) { [DateTimeOffset]::FromUnixTimeSeconds([long]$w.resetsAt).LocalDateTime } else { $null }
        New-Usage $window '' (100 - [double]$w.usedPercent) $reset
    }
}

function Convert-AgyUsage([string]$text) {
    foreach ($line in $text -split "`r?`n") {
        $f = $line -split "`t"
        if ($f.Count -lt 3 -or $f[2] -notmatch '(\d+(?:\.\d+)?)\s*%') { continue }
        $left = $Matches[1]
        $group = if ($f[0] -like 'Gemini*') { 'Gemini' } elseif ($f[0] -like 'Claude*') { 'Claude/GPT' } else { $f[0].Trim() }
        $window = if ($f[1] -like 'Weekly*') { 'week' } elseif ($f[1] -like 'Five Hour*') { '5h' } else { $f[1].Trim() }
        $reset = $null
        if ($f.Count -ge 4 -and $f[3].Trim()) { try { $reset = [datetime]$f[3].Trim() } catch {} }
        New-Usage $window $group $left $reset
    }
}

# 못 읽었을 때 이유를 담은 객체
function Test-Usage($u, [string]$raw) {
    if ($u.Count) { return $u }
    $code = if ($raw -match '(?i)too many requests|rate_limit_(error|exceeded)|rate[ -]limit(ed| exceeded| reached)|(status|code|error|HTTP(/[\d.]+)?)\W{0,3}429\b') { 'busy' } elseif ($raw -match 'log ?in|logged|sign(ed)? ?in|authenticat|unauthori[sz]ed|(?<![\\/\w.])401(?![\\/\w])') { 'login' } elseif ($raw -match '(?i)network|internet|offline|ENOTFOUND|ECONN|EAI_AGAIN|ETIMEDOUT|fetch failed|socket|getaddrinfo|unreachable|deadline exceeded|connection') { 'net' } elseif ($raw -match 'Total cost:|API key') { 'nosub' } else { 'nodata' }   # 로그인 안 됐거나 API 키면 claude -p /usage 가 비용 요약만 출력
    [pscustomobject]@{ Error = $code; Detail = $raw }
}

function New-CliStartInfo([string]$exe, [string]$arguments, [string]$tool) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    if ($exe -match '\.(cmd|bat)$') { $psi.FileName = $env:ComSpec; $psi.Arguments = "/d /s /c `"`"$exe`" $arguments`"" }
    else { $psi.FileName = $exe; $psi.Arguments = $arguments }
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.WorkingDirectory = $env:TEMP
    if ($tool -eq 'agy' -and $arguments -eq 'usage') {
        # 사용량 조회에서만 별도 콘솔을 여는 agy 자동 업데이트를 막음. 수동 실행 환경은 유지.
        $psi.EnvironmentVariables['AGY_CLI_DISABLE_AUTO_UPDATE'] = 'true'
    }
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8; $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    $psi
}

function Start-Cli([string]$exe, [string]$arguments, [string]$tool) {
    [Diagnostics.Process]::Start((New-CliStartInfo $exe $arguments $tool))
}

function Stop-Cli($p) {
    try { $p.StandardInput.Close() } catch {}
    try { if (-not $p.WaitForExit(3000)) { & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $p.Id 2>&1 | Out-Null } } catch {}
    $p.Dispose()
}

# 끝날 때까지 기다리되 $seconds 넘으면 프로세스 트리째 종료
function Read-Cli([string]$exe, [string]$arguments, [int]$seconds, $pids, [string]$tool) {
    $p = Start-Cli $exe $arguments $tool; $pids[$tool] = $p.Id
    try {
        $p.StandardInput.Close()
        $out = $p.StandardOutput.ReadToEndAsync(); $err = $p.StandardError.ReadToEndAsync()   # 둘 다 읽어야 버퍼가 차서 멈추지 않음
        if (-not $p.WaitForExit($seconds * 1000)) { throw 'timeout' }
        [void]$out.Wait(3000); [void]$err.Wait(3000)   # 자식 프로세스가 출력 파이프를 물고 있어도 무한 대기 안 함
        "$(if ($out.IsCompleted) { $out.Result })`n$(if ($err.IsCompleted) { $err.Result })"
    } finally { Stop-Cli $p; $pids.Remove($tool) }
}

function Get-ClaudeUsage($exe, $pids, $hooksOff) {
    # 훅 끔: 안 끄면 갱신할 때마다 사용자의 SessionStart 훅이 실행돼 설정을 덮어쓸 수 있음
    $raw = Read-Cli $exe "-p /usage --no-session-persistence --settings `"$hooksOff`"" 60 $pids 'Claude'
    $r = Test-Usage @(Convert-ClaudeUsage $raw) $raw
    if ($r.Error -in 'nosub', 'nodata') {
        $a = try { Read-Cli $exe 'auth status' 20 $pids 'Claude' } catch { '' }
        # API 키 환경 변수가 있으면 로그인돼 있어도 -p 는 그 키를 씀 (apiKeySource). 둘 다 아니면 이유를 모르는 것
        $r.Error = if ($a -match '"loggedIn"\s*:\s*false') { 'login' } elseif ($a -match '"apiKeySource"\s*:\s*"[^"]|"authMethod"\s*:\s*"[^"]*api') { 'nosub' } else { 'nodata' }
    }
    $r
}

function Get-CodexUsage($exe, $pids) {
    $p = Start-Cli $exe 'app-server'; $pids['Codex'] = $p.Id
    try {
        [void]$p.StandardError.ReadToEndAsync()
        # PowerShell 5.1은 입력 맨 앞에 BOM을 써 둠 -> 빈 줄을 먼저 보내 그 줄만 버려지게 함
        $p.StandardInput.WriteLine()
        $p.StandardInput.WriteLine('{"method":"initialize","id":0,"params":{"clientInfo":{"name":"usage_tray","title":"Bars Left","version":"1.0.2"}}}')
        $p.StandardInput.WriteLine('{"method":"initialized"}')
        $p.StandardInput.WriteLine('{"method":"account/rateLimits/read","id":1}')
        $deadline = (Get-Date).AddSeconds(30)
        while ($true) {
            $read = $p.StandardOutput.ReadLineAsync()
            $ms = [int]($deadline - (Get-Date)).TotalMilliseconds
            if ($ms -le 0 -or -not $read.Wait($ms)) { throw 'timeout' }
            if ($null -eq $read.Result) { return Test-Usage @() 'codex app-server exited' }
            try { $msg = $read.Result | ConvertFrom-Json } catch { continue }
            if ($msg.id -eq 1) {
                if ($msg.error) { $c = (Test-Usage @() $read.Result).Error; return [pscustomobject]@{ Error = $(if ($c -eq 'busy') { 'busy' } elseif ($read.Result -match 'auth|login|logged|unauthori|\b401\b' -or $c -eq 'login') { 'login' } elseif ($c -eq 'net') { 'net' } else { 'fail' }); Detail = $read.Result } }
                return Test-Usage @(Convert-CodexUsage $msg) $read.Result
            }
        }
    } finally { Stop-Cli $p; $pids.Remove('Codex') }
}

function Get-AgyUsage($exe, $pids) {
    $raw = Read-Cli $exe 'usage' 30 $pids 'agy'
    Test-Usage @(Convert-AgyUsage $raw) $raw
}
'@

. ([scriptblock]::Create($lib))

# ---------- 설정과 글자 ----------
# 사용량 줄을 눌러 고르는 요금제 (표시용, 직접 고름). Tier = 카드 등급: 1 유료($20 이하) / 2 $100 / 3 $200 / 4 $500. {0} = 배 / x
$plans = @{
    Codex  = [ordered]@{ go = @('Go', 1); plus = @('Plus', 1); pro100 = @('Pro 100', 2); pro200 = @('Pro 200', 3); pro500 = @('Pro 500', 4) }
    Claude = [ordered]@{ pro = @('Pro', 1); max = @('Max', 2); ultra = @('Ultra', 3) }
    agy    = [ordered]@{ plus = @('AI Plus', 1); pro = @('AI Pro', 1); ultra5 = @('AI Ultra 5{0}', 2); ultra20 = @('AI Ultra 20{0}', 3) }
}
$allowed = [ordered]@{
    lang = 'ko', 'en'; scheme = 'tint', 'luma', 'gray', 'comp', 'light', 'black', 'alpha'; shape = 'full', 'classic'
    basisCodex = '5h', 'week', 'min'; basisClaude = '5h', 'week', 'min'; basisagy = '5h', 'week', 'min'; interval = 1..60   # 메뉴의 1/5/15분 + 직접 입력. 1시간 넘게 안 읽으면 아이콘·20% 알림이 너무 늦어짐
    planCodex = @('') + $plans.Codex.Keys; planClaude = @('') + $plans.Claude.Keys; planagy = @('') + $plans.agy.Keys
}
$settings = [ordered]@{
    lang = $(if ((Get-UICulture).TwoLetterISOLanguageName -eq 'ko') { 'ko' } else { 'en' })
    scheme = 'tint'; shape = 'full'; basisCodex = '5h'; basisClaude = '5h'; basisagy = '5h'; interval = 5; alert = $true; hidden = ''; order = 'Codex,Claude,agy'; firstRun = $true
    # 막대 색 (비어 있으면 기본 디자인). palette: 색 선택 창의 '사용자 지정 색' 16칸
    fillCodex = ''; fillClaude = ''; fillagy = ''; emptyCodex = ''; emptyClaude = ''; emptyagy = ''; palette = ''
    planCodex = ''; planClaude = ''; planagy = ''
    pathCodex = ''; pathClaude = ''; pathagy = ''   # 자동으로 못 찾을 때 사용자가 직접 고른 실행 파일
}

$L = @{
    ko = @{
        title = 'AI 남은 사용량'; loading = '불러오는 중…'; asof = '{0} 기준'; left = '{0}% 남음'; reset = '({0} 리셋)'; w5h = '5시간'; wweek = '주간'
        err_timeout = '응답이 없어요 (시간 초과)'; err_fail = '읽기 실패'; err_login = '로그인이 풀렸어요, 눌러서 다시 로그인'; err_busy = '요청이 잦다고 잠시 막혔어요 ({0}에 다시 읽어요)'; err_nosub = 'API 키로 쓰는 중이라 사용량이 안 보여요, 눌러서 방법 보기'; err_net = '인터넷 연결을 확인해 주세요'; m_refresh = '지금 새로고침'; tip_stale = '! 표시: 이번에 못 읽어서 이전 값'
        err_nodata = '사용량을 못 읽었어요 (구독 로그인 확인, 또는 업데이트 필요)'; err_custom = '직접 고른 파일로 사용량을 못 읽었어요, 눌러서 확인'; stale = '(위 값은 {0} 기준)'
        allhidden = '[표시할 도구]에서 도구를 골라 주세요'
        m_tools = '표시할 도구'; notinst = ' (못 찾음, 눌러서 연결)'; notinst_app = ' (앱만 있고 CLI가 없음, 눌러서 연결)'; notfound = ' (못 찾음)'; m_where = '실행 파일 위치 직접 지정'; where_custom = ' (직접 지정)'; where_auto = '자동으로 찾기로 되돌리기'; where_title = '{0} 실행 파일 고르기 (.exe / .cmd)'; where_app = '고른 파일은 데스크톱 앱(또는 에디터) 자체라서 사용량을 못 읽어요. 사용량은 CLI(claude.exe, codex.exe, agy.exe)로 읽어요.'; m_color = '빈 칸 색'
        conn_title = '{0} 연결하기'; conn_Claude = 'Claude 사용량은 Claude Code(claude.exe)로 읽는데, 이 PC에서 못 찾았어요.'; conn_Claude_app = 'Claude 데스크톱 앱은 있지만, 앱에서 Code 탭을 한 번도 안 썼으면 Claude Code가 아직 없어요.'
        conn_Codex = 'Codex 사용량은 codex로 읽는데, 이 PC에서 못 찾았어요. Codex 데스크톱 앱을 쓴다면 앱을 한 번 켠 뒤 [다시 찾기]를 눌러 보세요.'; conn_agy = 'agy 사용량은 Antigravity CLI(agy)로 읽는데, 이 PC에서 못 찾았어요.'; conn_agy_app = 'Antigravity 앱(에디터) 안에는 agy가 들어 있지 않아서 따로 설치해야 해요.'
        conn_steps = "[설치하고 로그인하기]를 누르면 PowerShell 창이 열려서 아래 공식 명령을 실행해요. 회사 서버에서 설치 프로그램을 받아 지금 윈도우 계정에 설치하고, 로그인 화면까지 띄워요. 로그인을 마친 뒤 [다시 찾기]를 눌러 주세요.`n`n이미 다른 곳에 설치돼 있다면 [파일 직접 고르기]로 골라 주세요."
        b_install = '설치하고 로그인하기'; b_copy = '명령 복사'; b_find = '다시 찾기'; b_pick = '파일 직접 고르기'; b_close = '닫기'
        conn_started = 'PowerShell 창에서 설치와 로그인을 마친 뒤 [다시 찾기]를 눌러 주세요.'; conn_copied = '복사했어요. PowerShell에 붙여 넣어 실행해 주세요.'; conn_found = '찾았어요! 사용량을 읽는 중이에요. 이 창은 닫아도 돼요.'; conn_notyet = '아직 못 찾았어요. 설치와 로그인이 끝났는지 확인해 주세요.'
        conn_failed = '설치가 끝나지 않았어요. 위 오류를 확인한 뒤 다시 시도해 주세요.'; conn_launchfail = 'PowerShell 창을 못 열었어요. [명령 복사]로 직접 실행해 주세요.';
        conn_login = '{0}의 사용량을 못 읽었어요. 로그인이 풀렸으면 구독 계정으로 다시 로그인해야 사용량이 보여요.'
        conn_apikey = '지금 구독 계정이 아니라 API 키로 {0}를 쓰고 있어요. 이러면 로그인해도 사용량이 안 나와요. 구독 사용량을 보려면 API 키 설정을 먼저 빼 주세요. (Claude는 윈도우 환경 변수 ANTHROPIC_API_KEY, agy는 Gemini API 키 설정) 다른 프로그램이 그 키를 쓸 수도 있어서 이 앱이 대신 지우지는 않아요. 뺀 다음엔 Bars Left를 껐다 켜 주세요.'
        conn_login_steps = '"로그인하기"를 누르면 PowerShell 창이 열리고 브라우저에서 로그인하게 돼요. 다 되면 "다시 읽기"를 눌러 주세요. 파일을 잘못 고른 거라면 "파일 직접 고르기"로 바꿀 수 있어요.'
        b_login = '로그인하기'; b_retry = '다시 읽기'
        conn_login_started = 'PowerShell 창에서 로그인을 마친 뒤 "다시 읽기"를 눌러 주세요.'; conn_retry = '다시 읽는 중이에요. 잠시 뒤 메뉴에서 확인해 주세요. 이 창은 닫아도 돼요.'
        note_login = '{0} 로그인이 필요해요'; note_login_text = '트레이 메뉴에서 {0} 줄을 누르면 바로 다시 로그인할 수 있어요.'; conn_copyfail = '복사를 못 했어요. 위 칸의 명령을 직접 선택해서 복사해 주세요.'
        scheme_tint = '같은 색 흐리게 (기본)'; scheme_luma = '같은 색, 밝기 맞춤'; scheme_gray = '회색 통일'
        scheme_comp = '보색 (반대색)'; scheme_light = '같은 색 밝게'; scheme_black = '검정 (빈 칸 숨김)'; scheme_alpha = '같은 색 반투명 (테마에 맞춤)'
        m_shape = '아이콘 모양'; shape_full = '꽉 채움'; shape_classic = '클래식 (투명, 여백)'
        m_basis = '아이콘에 표시할 한도'; basis_5h = '5시간 한도 (없으면 주간)'; basis_week = '주간 한도'; basis_min = '가장 적게 남은 한도'
        m_interval = '새로고침 간격'; minutes = '{0}분'; iv_custom = '직접 입력'; iv_prompt = '새로고침 간격 (분, 1~60)'; m_alert = '알림 (20% 아래, 로그인 만료)'; m_auto = '윈도우 시작 시 실행'; auto_long = '프로그램 폴더 경로가 너무 길어서 자동 시작을 켤 수 없어요. 폴더를 더 짧은 곳(예: 문서\BarsLeft)으로 옮긴 뒤 다시 켜 주세요.'
        m_order = '막대 순서 (위에서 아래로)'; order_one = '보이는 도구가 하나뿐이에요'
        m_colors = '막대 색'; c_fill = '채운 칸 색…'; c_empty = '빈 칸 색…'; c_reset = '기본값으로'; c_resetall = '모든 막대 색 기본값으로'
        plan_none = '요금제 표시 안 함'; times = '배'; card_reset = '{0} 리셋 · {1}'; in_d = '{0}일 뒤'; in_h = '{0}시간 뒤'; in_m = '{0}분 뒤'
        m_folder = '설정·로그 폴더 열기 (v{0})'; quit = '종료'; alert_title = '{0} 사용량 {1}% 남음'
        already = '이미 실행 중이에요. 작업 표시줄 오른쪽(^ 안쪽 포함)의 아이콘을 확인하세요.'
        first_title = 'Bars Left가 켜졌어요'
        first_text = '아이콘이 안 보이면 작업 표시줄의 ^ 안을 확인하세요. 항상 보이게 하려면: 설정 > 개인 설정 > 작업 표시줄 > 기타 시스템 트레이 아이콘'
    }
    en = @{
        title = 'AI usage left'; loading = 'Loading…'; asof = 'as of {0}'; left = '{0}% left'; reset = '(resets {0})'; w5h = '5h'; wweek = 'weekly'
        err_timeout = 'No response (timed out)'; err_fail = 'Read failed'; err_login = 'Logged out, click to log in again'; err_busy = 'Too many requests for now (trying again at {0})'; err_nosub = "Using an API key, so there's no usage to show. Click for help"; err_net = 'Check your internet connection'; m_refresh = 'Refresh now'; tip_stale = '! = last known value'
        err_nodata = "Couldn't read usage (check subscription login, or update needed)"; err_custom = "Couldn't read usage with the file you picked, click to check"; stale = '(values above from {0})'
        allhidden = 'Pick tools under [Tools to show]'
        m_tools = 'Tools to show'; notinst = ' (not found, click to connect)'; notinst_app = ' (app only, no CLI; click to connect)'; notfound = ' (not found)'; m_where = 'Set executable location'; where_custom = ' (custom)'; where_auto = 'Find automatically again'; where_title = 'Choose the {0} executable (.exe / .cmd)'; where_app = 'That file is the desktop app (or editor) itself, so it can''t read usage. Usage is read through the CLI (claude.exe, codex.exe, agy.exe).'; m_color = 'Empty cell color'
        conn_title = 'Connect {0}'; conn_Claude = 'Claude usage is read through Claude Code (claude.exe), which wasn''t found on this PC.'; conn_Claude_app = 'The Claude desktop app is installed, but if you''ve never used its Code tab, Claude Code isn''t there yet.'
        conn_Codex = 'Codex usage is read through codex, which wasn''t found on this PC. If you use the Codex desktop app, open it once and click [Find again].'; conn_agy = 'agy usage is read through the Antigravity CLI (agy), which wasn''t found on this PC.'; conn_agy_app = 'The Antigravity app (editor) doesn''t include agy, so it needs a separate install.'
        conn_steps = "[Install and log in] opens a PowerShell window that runs the official command below: it downloads the vendor's installer, installs it for your Windows account and starts the login. When you're logged in, click [Find again].`n`nIf it's already installed somewhere else, use [Choose file]."
        b_install = 'Install and log in'; b_copy = 'Copy command'; b_find = 'Find again'; b_pick = 'Choose file'; b_close = 'Close'
        conn_started = 'Finish installing and logging in in the PowerShell window, then click [Find again].'; conn_copied = 'Copied. Paste it into PowerShell and run it.'; conn_found = 'Found it! Reading usage now. You can close this window.'; conn_notyet = 'Still not found. Check that installing and logging in finished.'
        conn_failed = 'The install didn''t finish. Check the error above and try again.'; conn_launchfail = 'Couldn''t open PowerShell. Use [Copy command] and run it yourself.';
        conn_login = "Couldn't read {0} usage. If it's logged out, log in again with your subscription account."
        conn_apikey = "{0} is running with an API key instead of your subscription, so logging in alone won't show usage. Remove the API key setting first (Claude: the ANTHROPIC_API_KEY environment variable, agy: its Gemini API key setting). Other programs may use that key, so this app won't remove it for you. Then quit and restart Bars Left."
        conn_login_steps = '"Log in" opens a PowerShell window and a browser sign-in. When it''s done, click "Read again". If you picked the wrong file, use "Choose file".'
        b_login = 'Log in'; b_retry = 'Read again'
        conn_login_started = 'Finish logging in in the PowerShell window, then click "Read again".'; conn_retry = 'Reading again. Check the menu in a moment. You can close this window.'
        note_login = '{0}: please log in again'; note_login_text = 'Click the {0} line in the tray menu to log in again.'; conn_copyfail = 'Couldn''t copy. Select the command above and copy it yourself.'
        scheme_tint = 'Same color, faded (default)'; scheme_luma = 'Same color, matched brightness'; scheme_gray = 'Gray'
        scheme_comp = 'Complementary'; scheme_light = 'Same color, light'; scheme_black = 'Black (hide empty cells)'; scheme_alpha = 'Same color, translucent (follows theme)'
        m_shape = 'Icon style'; shape_full = 'Filled'; shape_classic = 'Classic (transparent, margins)'
        m_basis = 'Limit shown on icon'; basis_5h = '5-hour limit (weekly if none)'; basis_week = 'Weekly limit'; basis_min = 'Lowest remaining limit'
        m_interval = 'Refresh every'; minutes = '{0} min'; iv_custom = 'Custom'; iv_prompt = 'Refresh every (minutes, 1-60)'; m_alert = 'Notify (below 20%, login expired)'; m_auto = 'Start with Windows'; auto_long = 'The app folder path is too long for Windows autostart. Move the folder somewhere shorter (for example Documents\BarsLeft) and try again.'
        m_order = 'Bar order (top to bottom)'; order_one = 'Only one tool is shown'
        m_colors = 'Bar colors'; c_fill = 'Filled cell color…'; c_empty = 'Empty cell color…'; c_reset = 'Reset to default'; c_resetall = 'Reset all bar colors'
        plan_none = 'Don''t show a plan'; times = 'x'; card_reset = 'resets {0} · {1}'; in_d = 'in {0}d'; in_h = 'in {0}h'; in_m = 'in {0}m'
        m_folder = 'Open settings/log folder (v{0})'; quit = 'Quit'; alert_title = '{0}: {1}% left'
        already = 'Already running. Look for the icon at the right end of the taskbar (also inside ^).'
        first_title = 'Bars Left is running'
        first_text = "If you can't see the icon, check inside ^ on the taskbar. To always show it: Settings > Personalization > Taskbar > Other system tray icons"
    }
}
function T([string]$k) { $L[$settings.lang][$k] }

function Format-Usage([string]$tool, $u) {
    $head = $tool.PadRight(8)
    $win = switch ($u.Window) { '5h' { T 'w5h' } 'week' { T 'wweek' } default { $u.Window } }
    $reset = if ($u.Reset -is [datetime]) { '   ' + ((T 'reset') -f $u.Reset.ToString('MM\/dd HH:mm')) } elseif ($u.Reset) { '   ' + ((T 'reset') -f $u.Reset) } else { '' }
    "$head$("$($u.Name) $win".Trim())  $((T 'left') -f $u.Left)$reset"
}

# 카드 줄에 따로 놓을 글자: 한도 이름, 숫자, "남음", 리셋
function Get-RowParts($u, [datetime]$now = (Get-Date)) {
    $win = switch ($u.Window) { '5h' { T 'w5h' } 'week' { T 'wweek' } default { $u.Window } }
    $num, $word = ((T 'left') -f $u.Left) -split ' ', 2
    $at = if ($u.Reset -is [datetime]) { $u.Reset.ToString($(if ($u.Reset.Date -eq $now.Date) { 'HH:mm' } else { 'MM\/dd HH:mm' })) } else { $u.Reset }
    $d = if ($u.Reset -is [datetime] -and -not ($u.Reset.Kind -eq 'Unspecified' -and [TimeZoneInfo]::Local.IsAmbiguousTime($u.Reset))) { $u.Reset.ToUniversalTime() - $now.ToUniversalTime() }   # 서머타임이 바뀌는 날에도 맞게 UTC로 뺌. 끝나는 날 두 번 오는 시각을 Claude는 구분해 주지 않아서 남은 시간을 안 적음
    $reset = if ($d -and $d.Ticks -gt 0) {
        $in = if ($d.TotalDays -ge 1) { (T 'in_d') -f $d.Days } elseif ($d.TotalHours -ge 1) { (T 'in_h') -f $d.Hours } else { (T 'in_m') -f [math]::Max(1, $d.Minutes) }
        (T 'card_reset') -f $in, $at
    } elseif ($at) { ((T 'reset') -f $at).Trim(' ()') } else { '' }
    "$($u.Name) $win".Trim(); $num; $word; $reset
}
function Get-PlanName([string]$tool, [string]$id) { $plans[$tool][$id][0] -f (T 'times') }

# 아이콘 칸 배치: 줄 $row 의 5칸 [x, y, 폭, 높이]
# full: 꽉 채움, 지금 줄어드는 칸($active)만 더 넓게 (여백은 크기에 따라 양옆 0~2px)
# classic: 투명 배경, 같은 크기 칸을 가운데 정렬 (처음 버전 모양)
function Get-Cells([int]$size, [string]$shape, [int]$n, [int]$row, [int]$active) {
    if ($shape -eq 'classic') {
        $w = [math]::Floor(($size - 4) / 5)
        $h = [math]::Min([math]::Floor(($size - 2 * ($n - 1)) / $n), [math]::Floor($size * 0.3))
        $x = [math]::Floor(($size - 5 * $w - 4) / 2)
        $y = [math]::Floor(($size - $n * $h - 2 * ($n - 1)) / 2) + $row * ($h + 2)
        foreach ($i in 0..4) { , @(($x + $i * ($w + 1)), $y, $w, $h) }
        return
    }
    $y = [int][math]::Round($row * ($size + 1) / $n); $h = [int][math]::Round(($row + 1) * ($size + 1) / $n) - $y - 1
    # 지금 칸을 다른 칸의 약 4/3배 폭으로 (125% 아이콘의 3px:4px 비율을 모든 크기에서). 남는 픽셀은 양옆 여백(합쳐 2px까지)
    $S = $size - 4; $best = $null
    for ($o = 1; 4 * $o -lt $S; $o++) {
        for ($a = $o + 1; $a -le $S - 4 * $o; $a++) {
            $L = $S - 4 * $o - $a; $d = [math]::Abs($a / $o - 4 / 3)
            if ($L -le 2 -and $d -le 0.35 -and (-not $best -or $d -lt $best[0] -or ($d -eq $best[0] -and $L -lt $best[3]))) { $best = @($d, $o, $a, $L) }
        }
    }
    if ($best) { $widths = @($best[1]) * 5; $widths[$active] = $best[2]; $x = [math]::Floor($best[3] / 2) }
    else {   # 맞는 조합이 없는 크기(24px 등): 지금 칸 +1px, 모자라면 지금 칸에서 가장 먼 칸 -1px
        $base = [math]::Floor($S / 5); $left = $S - 5 * $base - 1
        $widths = @($base) * 5; $widths[$active]++; $x = 0
        if ($left -lt 0) { $widths[$(if ($active -le 2) { 4 } else { 0 })]-- } else { while ($left -gt 2) { $widths[$active]++; $left-- }; $x = [math]::Floor($left / 2) }
    }
    foreach ($i in 0..4) { , @($x, $y, $widths[$i], $h); $x += $widths[$i] + 1 }
}

# 아이콘 막대에 쓸 값. 도구마다 메뉴 [아이콘에 표시할 한도]에서 고른 한도 (5h / week / min)
function Get-IconValue([string]$name) {
    $basis = $settings["basis$name"]
    # "둘 중 적게 남은 쪽"이 아니면 Claude의 모델별 주간 한도(Sonnet only 등)는 뺌
    # agy는 제미나이 한도만 봄 (agy 안의 Claude/GPT 한도는 메뉴에만 보임)
    $u = @($results[$name] | Where-Object { $_ -and -not ($basis -ne 'min' -and $name -eq 'Claude' -and $_.Name) -and -not ($name -eq 'agy' -and $_.Name -ne 'Gemini') })
    if (-not $u.Count) { return $null }
    if ($basis -ne 'min') { $pick = @($u | Where-Object Window -eq $basis); if ($pick.Count) { $u = $pick } }   # 그 한도가 없는 도구는 있는 것 중 가장 적은 값
    ($u | Measure-Object Left -Minimum).Minimum
}

if ($SelfTest) {
    $settings.lang = 'ko'
    $previous = $env:AGY_CLI_DISABLE_AUTO_UPDATE
    $probe = New-CliStartInfo 'agy.exe' 'usage' 'agy'
    if ($probe.EnvironmentVariables['AGY_CLI_DISABLE_AUTO_UPDATE'] -cne 'true' -or -not $probe.CreateNoWindow -or $probe.UseShellExecute) { throw 'agy 사용량 조회 창 설정 오류' }
    foreach ($other in @((New-CliStartInfo 'agy.exe' 'update' 'agy'), (New-CliStartInfo 'claude.exe' 'usage' 'Claude'), (New-CliStartInfo 'codex.exe' 'app-server'))) {
        if ($other.EnvironmentVariables['AGY_CLI_DISABLE_AUTO_UPDATE'] -cne $previous -or $env:AGY_CLI_DISABLE_AUTO_UPDATE -cne $previous) { throw 'agy 사용량 조회 전용 설정이 다른 실행에 적용됨' }
    }
    $c = @(Convert-ClaudeUsage "Current session: 48% used 쨌 resets Dec 10, 10:59pm (Asia/Seoul)`nCurrent week (all models): 66% used · resets Dec 13, 3:59am (Asia/Seoul)`nCurrent week (Sonnet only): 10% used · resets Dec 13, 4am (Asia/Seoul)")
    $f = @($c | ForEach-Object { Format-Usage 'Claude' $_ })
    if ($c.Count -ne 3 -or $f[0] -notmatch '5시간  52% 남음   \(12/10 22:59' -or $f[1] -notmatch '주간  34% 남음   \(12/13 03:59' -or $f[2] -notmatch 'Sonnet only 주간  90% .*12/13 04:00') { throw "Claude 해석 오류: $($f -join ' | ')" }
    $x = @(Convert-CodexUsage ('{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":43.5,"windowDurationMins":10080,"resetsAt":1797335211},"secondary":{"usedPercent":10,"windowDurationMins":300,"resetsAt":1797335211}}}}' | ConvertFrom-Json))
    if ($x.Count -ne 2 -or $x[0].Left -ne 56 -or $x[0].Window -ne 'week' -or $x[1].Left -ne 90 -or $x[1].Window -ne '5h') { throw "Codex 해석 오류" }
    $a = @(Convert-AgyUsage "Gemini Models`tWeekly Limit Remaining`t93%`t2026-12-17T01:08:45Z`nClaude and GPT models`tFive Hour Limit Remaining`t100%`t")
    $f = @($a | ForEach-Object { Format-Usage 'agy' $_ })
    if ($a.Count -ne 2 -or $f[0] -notmatch ('Gemini 주간  93% 남음   \(' + ([datetime]'2026-12-17T01:08:45Z').ToString('MM/dd', [cultureinfo]::InvariantCulture)) -or $f[1] -notmatch 'Claude/GPT 5시간  100% 남음$') { throw "agy 해석 오류: $($f -join ' | ')" }
    $results = @{ agy = @(Convert-AgyUsage "Gemini Models`tWeekly Limit Remaining`t76%`t`nGemini Models`tFive Hour Limit Remaining`t90%`t`nClaude and GPT models`tWeekly Limit Remaining`t49%`t`nClaude and GPT models`tFive Hour Limit Remaining`t55%`t") }
    $v = foreach ($b in '5h', 'week', 'min') { $settings.basisagy = $b; Get-IconValue 'agy' }
    if (($v -join ',') -ne '90,76,76') { throw "agy 아이콘 값 오류: $($v -join ',')" }
    if ((Test-Usage @() 'Please run /login').Error -ne 'login' -or (Test-Usage @() 'Sign in to use Claude Code').Error -ne 'login' -or (Test-Usage @() 'Total cost: $0.0000 Usage: 0 input').Error -ne 'nosub' -or (Test-Usage @() 'API Error: 429 rate_limit_error').Error -ne 'busy' -or (Test-Usage @() '{"code":"rate_limit_exceeded"}').Error -ne 'busy' -or (Test-Usage @() 'HTTP/2 429').Error -ne 'busy' -or (Test-Usage @() '{"rateLimitReachedType":null,"ms":4012}').Error -ne 'nodata' -or (Test-Usage @() '401 Unauthorized').Error -ne 'login' -or (Test-Usage @() 'Not signed in').Error -ne 'login' -or (Test-Usage @() '{"rateLimits":{"primary":null}}').Error -eq 'busy' -or (Test-Usage @() 'C:\tools\429\x.cmd: connection refused').Error -ne 'net' -or (Test-Usage @() 'HTTP 429 Too Many Requests. Total cost: $0').Error -ne 'busy' -or (Test-Usage @() 'something else').Error -ne 'nodata') { throw '오류 분류 오류' }
    if ((Test-Usage @() 'Error: getaddrinfo ENOTFOUND api.example.com').Error -ne 'net' -or (Test-Usage @() 'fetch failed').Error -ne 'net') { throw '인터넷 오류 분류 오류' }
    if ((New-Usage '5h' '' 150 $null).Left -ne 100 -or (New-Usage '5h' '' -20 $null).Left -ne 0) { throw '남은 양 범위 오류' }
    $past = (Get-Date).AddHours(-2); $s = $past.ToString('MMM d, h:mmtt', [cultureinfo]'en-US').ToLower()
    $p = @(Convert-ClaudeUsage "Current session: 10% used · resets $s (Asia/Seoul)")
    if ($p.Count -ne 1 -or $p[0].Reset.Year -ne $past.Year) { throw "방금 지난 리셋이 내년으로 바뀜: $($p[0].Reset)" }
    $r = (@(Get-RowParts (New-Usage 'week' 'Gemini' 37 ([datetime]'2026-12-17 10:08')) ([datetime]'2026-12-18')) -join '|'), (@(Get-RowParts (New-Usage '5h' '' 3 $null)) -join '|'), (Get-PlanName 'agy' 'ultra20')
    if (($r -join ' / ') -ne 'Gemini 주간|37%|남음|12/17 10:08 리셋 / 5시간|3%|남음| / AI Ultra 20배') { throw "카드 글자 오류: $($r -join ' / ')" }
    $now = [datetime]'2026-12-13 15:12'
    $r = @('2026-12-17 10:08', '2026-12-13 20:09', '2026-12-13 15:47', '2026-12-14 01:00', '2026-12-13 15:00' | ForEach-Object { @(Get-RowParts (New-Usage 'week' '' 37 ([datetime]$_)) $now)[3] }) -join '|'
    if ($r -ne '3일 뒤 리셋 · 12/17 10:08|4시간 뒤 리셋 · 20:09|35분 뒤 리셋 · 15:47|9시간 뒤 리셋 · 12/14 01:00|15:00 리셋') { throw "남은 시간 표시 오류: $r" }
    $settings.lang = 'en'
    if ((Get-PlanName 'agy' 'ultra5') -ne 'AI Ultra 5x') { throw '요금제 이름 오류' }
    if ((Format-Usage 'Codex' $x[1]) -notmatch '^Codex   5h  90% left   \(resets ') { throw "영어 표시 오류: $(Format-Usage 'Codex' $x[1])" }
    if ((@(Get-Cells 20 'full' 3 0 2) | ForEach-Object { $_[2] }) -join ',' -ne '3,3,4,3,3') { throw '125% 칸 폭이 바뀜' }
    foreach ($size in 16..48) {   # 사용자 지정 배율이면 18, 22px 같은 크기도 나옴
        foreach ($n in 1..3) {
            foreach ($act in 0..4) {
                for ($r = 0; $r -lt $n; $r++) {
                    $full = @(Get-Cells $size 'full' $n $r $act)
                    $cls = @(Get-Cells $size 'classic' $n $r $act)
                    $last = $full[4]
                    if ($full.Count -ne 5 -or $full[0][0] -lt 0 -or $size - ($last[0] + $last[2]) -lt 0 -or $full[0][0] + $size - ($last[0] + $last[2]) -gt 2 -or ($full | Where-Object { $_[2] -lt 1 -or $_[3] -lt 1 })) { throw "배치 오류 full $size/$n/$r/$act" }
                    for ($k = 1; $k -lt 5; $k++) { if ($full[$k][0] -ne $full[$k - 1][0] + $full[$k - 1][2] + 1) { throw "칸 간격 오류 $size/$act" } }
                    if ($r -eq 0 -and $full[0][1] -ne 0) { throw "배치 오류 full 위 $size/$n" }
                    if ($r -eq $n - 1 -and $full[0][1] + $full[0][3] -ne $size) { throw "배치 오류 full 아래 $size/$n" }
                    if ($full[$act][2] -le (@(0..4 | Where-Object { $_ -ne $act } | ForEach-Object { $full[$_][2] }) | Measure-Object -Maximum).Maximum) { throw "쓰는 칸 강조 오류 $size/$act" }
                    if ($cls | Where-Object { $_[0] -lt 0 -or $_[1] -lt 0 -or $_[0] + $_[2] -gt $size -or $_[1] + $_[3] -gt $size -or $_[2] -lt 1 -or $_[3] -lt 1 }) { throw "배치 오류 classic $size/$n/$r" }
                }
            }
        }
    }
    'SELFTEST OK'
    exit 0
}

# ---------- 트레이 앱 ----------
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Name Native -Namespace UsageTray -MemberDefinition '[DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr h); [DllImport("kernel32.dll")] public static extern bool SetProcessWorkingSetSize(IntPtr h, IntPtr min, IntPtr max); [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i); [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint a, uint b, ref bool c, uint d); [StructLayout(LayoutKind.Sequential)] public struct LASTINPUTINFO { public uint cbSize; public uint dwTime; } [DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LASTINPUTINFO p); [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; } [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string c, string w); [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r); public static uint IdleMs() { var p = new LASTINPUTINFO(); p.cbSize = 8; GetLastInputInfo(ref p); return (uint)Environment.TickCount - p.dwTime; }'
# 하위 메뉴가 왼쪽으로 열릴 때 ▶ 대신 ◀ 를 그림 (WinForms는 늘 오른쪽 화살표만 그림). 자리가 모자라 반대쪽으로 열릴 때도 맞게, WinForms가 계산한 열릴 위치(DropDownLocation, 비공개)를 봄
Add-Type -WarningAction SilentlyContinue -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition 'using System.Drawing; using System.Reflection; using System.Windows.Forms; namespace UsageTray { public class MenuRenderer : ToolStripProfessionalRenderer {
    static readonly PropertyInfo Place = typeof(ToolStripDropDownItem).GetProperty("DropDownLocation", BindingFlags.Instance | BindingFlags.NonPublic | BindingFlags.Public);
    public static bool OpensLeft(ToolStripDropDownItem i) { return i != null && i.HasDropDownItems && ((Point)Place.GetValue(i, null)).X < i.Owner.PointToScreen(i.Bounds.Location).X; }
    protected override void OnRenderArrow(ToolStripArrowRenderEventArgs e) { if (OpensLeft(e.Item as ToolStripDropDownItem)) e.Direction = ArrowDirection.Left; base.OnRenderArrow(e); } } }'

$dir = Join-Path $env:APPDATA 'AIUsageTray'
[void](New-Item -ItemType Directory -Force $dir)
$settingsFile = Join-Path $dir 'settings.json'; $logFile = Join-Path $dir 'log.txt'; $hooksOff = Join-Path $dir 'claude-no-hooks.json'
try {
    $saved = Get-Content $settingsFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
    foreach ($p in $saved.PSObject.Properties) {
        if (-not $settings.Contains($p.Name) -or $p.Value -is [array]) { continue }   # 배열은 아래 -notin 검사를 통과해 버림
        if ($allowed.Contains($p.Name) -and $p.Value -notin $allowed[$p.Name]) { continue }   # 손상되거나 모르는 값은 기본값 유지
        if ($p.Name -match '^(fill|empty)' -and "$($p.Value)" -notmatch '^(#[0-9A-Fa-f]{6})?$') { continue }
        if ($p.Name -eq 'interval' -and "$($p.Value)" -notmatch '^\d+$') { continue }
        if ($p.Name -eq 'order' -and "$($p.Value)" -notmatch '^[A-Za-z,]*$') { continue }
        if ($p.Name -eq 'palette' -and "$($p.Value)" -notmatch '^[0-9,]*$') { continue }
        if ($p.Name -match '^path' -and "$($p.Value)" -notmatch '^([^"]+\.(exe|cmd|bat))?$') { continue }
        $settings[$p.Name] = $p.Value
    }
    $settings.interval = [int]$settings.interval
    if ($saved.basis -is [string] -and $saved.basis -eq 'min') { foreach ($n in 'Codex', 'Claude', 'agy') { $settings["basis$n"] = 'min' } }   # 예전 전체 기준 설정 옮김
} catch {}
function Save-Settings {   # 쓰다 꺼져도 설정 파일이 깨지지 않게: 임시 파일에 다 쓴 뒤 한 번에 바꿔치기 (Move-Item -Force는 기존 파일을 먼저 지움)
    try {
        [pscustomobject]$settings | ConvertTo-Json | Set-Content "$settingsFile.tmp" -Encoding UTF8 -ErrorAction Stop
        if (Test-Path $settingsFile) { [IO.File]::Replace("$settingsFile.tmp", $settingsFile, [NullString]::Value) } else { Move-Item "$settingsFile.tmp" $settingsFile }
    } catch { Write-Log "설정 저장 실패: $_" }
}
function Write-Log([string]$msg) {
    try {
        if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 200KB) { Move-Item $logFile "$logFile.old" -Force }
        $msg = ($msg -replace ('(?i)' + ([regex]::Escape($env:USERPROFILE) -replace '\\\\', '[\\/]+')), '%USERPROFILE%' -replace '\S+@\S+\.\S+', '<email>' -replace '(?i)\b(sk|pk|rk|ghp|gho|ghu|github_pat|xox[abpr])[-_][A-Za-z0-9_\-]{12,}|\bAIza[A-Za-z0-9_\-]{20,}', '<secret>' -replace '(?i)(bearer\s+|(token|api[ _-]?key)["\s]*[:=]\s*"?|[?&]key=)[^\s",&]+', '$1<secret>' -replace '\s+', ' ').Trim()   # 버그 제보로 공유돼도 메일 주소·윈도우 사용자 이름은 안 남게
        Add-Content $logFile "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $($msg.Substring(0, [math]::Min(400, $msg.Length)))" -Encoding UTF8
    } catch {}
}

# 한 번만 실행
$created = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\AIUsageTray', [ref]$created)
if (-not $created) { [void][System.Windows.Forms.MessageBox]::Show((T 'already'), 'Bars Left'); exit }

[System.Windows.Forms.Application]::EnableVisualStyles()
[void][UsageTray.Native]::SetProcessDPIAware()   # 배율 125~150% 화면에서 메뉴 글자가 흐려지지 않게. 배율을 바꾸면 다시 켜야 선명해짐
'usage-tray.ps1', 'Start-BarsLeft.cmd', 'README.md' | ForEach-Object { Unblock-File (Join-Path $PSScriptRoot $_) -ErrorAction SilentlyContinue }   # 인터넷에서 받은 파일 경고가 매번 뜨지 않게 (이 프로그램 파일만)
Set-Content $hooksOff '{"disableAllHooks":true}' -Encoding ASCII
Write-Log "start v$version (PS $($PSVersionTable.PSVersion), Windows $([Environment]::OSVersion.Version))"

# PATH에 없을 때 찾아볼 위치 (앞쪽 우선). 셸 설정에서만 PATH에 넣는 설치 방식(fnm 등)이나 PATH를 안 고친 설치도 찾게
# {0} = 명령 이름. npm 전역 / WinGet / Scoop / Chocolatey / Volta / pnpm / Bun / fnm / nvm-windows
$managers = '%APPDATA%\npm\{0}.cmd', '%LOCALAPPDATA%\Microsoft\WinGet\Links\{0}.exe', '%ProgramFiles%\WinGet\Links\{0}.exe', '%USERPROFILE%\scoop\shims\{0}.exe', '%ProgramData%\chocolatey\bin\{0}.exe',
    '%LOCALAPPDATA%\Volta\bin\{0}.exe', '%LOCALAPPDATA%\pnpm\{0}.cmd', '%USERPROFILE%\.bun\bin\{0}.exe', '%APPDATA%\fnm\node-versions\*\installation\{0}.cmd', '%APPDATA%\nvm\v*\{0}.cmd'
$editors = '.vscode', '.vscode-insiders', '.cursor', '.windsurf'   # 확장이 CLI를 통째로 넣어 두는 편집기들
function Get-AltPaths([string]$cmd, [string[]]$first, [string[]]$ext, [string[]]$last) {
    @($first) + @($managers | ForEach-Object { $_ -f $cmd }) + @(foreach ($e in $editors) { foreach ($x in $ext) { "%USERPROFILE%\$e\extensions\$x" } }) + @($last) |
        Where-Object { $_ } | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_) }
}
# 메뉴와 아이콘 막대의 순서, 막대 색. Alt: 마지막은 데스크톱 앱 안에 든 CLI (데스크톱 앱만 쓰는 사람)
$tools = [ordered]@{
    Codex  = @{ Cmd = 'codex'; Get = 'Get-CodexUsage'; Color = [System.Drawing.Color]::White
        Install = 'irm https://chatgpt.com/codex/install.ps1 | iex'; Login = 'codex login'; App = @()
        Alt = Get-AltPaths 'codex' @('%LOCALAPPDATA%\Programs\OpenAI\Codex\bin\codex.exe', '%USERPROFILE%\.codex\packages\standalone\current\bin\codex.exe') @('openai.chatgpt-*\bin\windows-*\codex.exe') @('%USERPROFILE%\.codex\packages\app-server-daemon\current\bin\codex.exe', '%LOCALAPPDATA%\OpenAI\Codex\bin\*\codex.exe') }
    Claude = @{ Cmd = 'claude'; Get = 'Get-ClaudeUsage'; Color = [System.Drawing.Color]::FromArgb(216, 90, 48)
        Install = 'irm https://claude.ai/install.ps1 | iex'; Login = 'claude auth login'; App = '%LOCALAPPDATA%\AnthropicClaude\claude.exe', '%LOCALAPPDATA%\Claude-Data\*\*', '%LOCALAPPDATA%\Packages\Claude_*\LocalCache\Roaming\Claude'
        Alt = Get-AltPaths 'claude' @('%USERPROFILE%\.local\bin\claude.exe') @('anthropic.claude-code-*\resources\native-binary\claude.exe') @(@('%APPDATA%\Claude\claude-code\*\*\claude.exe', '%APPDATA%\Claude\claude-code\*\claude.exe', '%LOCALAPPDATA%\Claude-Data\*\claude-code\*\*\claude.exe', '%LOCALAPPDATA%\Claude-Data\*\claude-code\*\claude.exe', '%LOCALAPPDATA%\Packages\Claude_*\LocalCache\Roaming\Claude\claude-code\*\*\claude.exe', '%LOCALAPPDATA%\Packages\Claude_*\LocalCache\Roaming\Claude\claude-code\*\claude.exe') -join '|') }
    agy    = @{ Cmd = 'agy'; Get = 'Get-AgyUsage'; Color = [System.Drawing.Color]::FromArgb(55, 138, 221)
        Install = 'irm https://antigravity.google/cli/install.ps1 | iex'; Login = 'agy login'; App = @('%LOCALAPPDATA%\Programs\Antigravity\Antigravity.exe')
        Alt = Get-AltPaths 'agy' @('%LOCALAPPDATA%\agy\bin\agy.exe', '%USERPROFILE%\.gemini\bin\agy.exe') @() @() }
}
$startPath = $env:Path   # 터미널에서 실행했을 때 그 터미널에만 있던 경로도 유지
function Find-Tools {
    # 트레이가 켜진 뒤 설치한 CLI도 찾도록 PATH를 레지스트리에서 다시 읽음
    $env:Path = (($startPath, [Environment]::GetEnvironmentVariable('Path', 'Machine'), [Environment]::GetEnvironmentVariable('Path', 'User')) | ForEach-Object { [Environment]::ExpandEnvironmentVariables("$_") }) -join ';'
    foreach ($name in $tools.Keys) {
        $t = $tools[$name]; $own = $settings["path$name"]
        # 예전 버전에서 데스크톱 앱 파일을 골라 둔 경우: 그 설정은 지우고 자동으로 찾기
        if ($own -and (Test-AppExe $own)) { $settings["path$name"] = ''; $own = ''; Save-Settings; Write-Log "$name 직접 지정 해제: 데스크톱 앱 파일이라 사용량을 못 읽음" }
        # 직접 고른 파일이 먼저, 그다음 PATH (Get-Command는 못 찾을 때 느려서 폴더마다 직접 확인), 그다음 다른 위치
        $mine = $own -and (Test-Path -LiteralPath $own -PathType Leaf)
        $c = $null
        if (-not $mine) { :path foreach ($d in $env:Path -split ';') { $d = $d.Trim('"').TrimEnd('\'); if (-not $d) { continue }; foreach ($x in '.exe', '.bat', '.cmd') { $p = "$d\$($t.Cmd)$x"; if ([IO.File]::Exists($p) -and -not (Test-AppExe $p)) { $c = $p; break path } } } }
        $was = $t.Path
        $t.Path = if ($mine) { $own } elseif ($c) { $c } else {
            # 앞쪽 위치부터 보고 처음 찾은 곳에서 멈춤. '|'로 묶인 위치들은 그중 가장 최근 것 (앱이 업데이트되면 버전 폴더가 여러 개 남음)
            foreach ($a in $t.Alt) { $hit = Get-Item ($a -split '\|') -ErrorAction SilentlyContinue | Where-Object { -not (Test-AppExe $_.FullName) } | Sort-Object LastWriteTime -Descending | Select-Object -First 1; if ($hit) { $hit.FullName; break } }
        }
        if ($was -and $t.Path -ne $was) { $results.Remove($name); $errors.Remove($name); $okTime.Remove($name); $alerted.Remove($name); $loginNoted.Remove($name) }
    }
    # 데스크톱 앱(에디터)만 있고 CLI가 없으면 그걸 안내. Claude 앱은 Code 탭을 안 써 봤으면 CLI가 없고, Antigravity 앱엔 agy가 안 들어 있음
    foreach ($t in $tools.Values) { $t.AppOnly = (-not $t.Path) -and [bool](@($t.App) | Where-Object { $_ } | ForEach-Object { Get-Item ([Environment]::ExpandEnvironmentVariables($_)) -ErrorAction SilentlyContinue } | Select-Object -First 1) }
}
# 데스크톱 앱·에디터 본체 (사용량 명령을 못 알아들음): 스토어 앱 폴더, 또는 파일 정보가 Claude 앱 / Antigravity 에디터
function Test-AppExe([string]$file) {
    if ($file -like "$env:ProgramFiles\WindowsApps\*") { return $true }
    $v = (Get-Item -LiteralPath $file -ErrorAction SilentlyContinue).VersionInfo
    [bool]$v -and (($v.ProductName -eq 'Claude' -and $v.CompanyName -like 'Anthropic*') -or ($v.ProductName -eq 'Antigravity' -and $v.CompanyName -like 'Google*'))
}
function Get-Missing([string]$name) { if ($tools[$name].AppOnly) { T 'notinst_app' } else { T 'notinst' } }
# 사용자가 정한 도구 순서. 설정에 없는 도구(새로 추가된 도구 등)는 뒤에 붙이고, 모르는 이름·중복은 버림
function Get-Order { @(@($settings.order -split ',') + @($tools.Keys) | Where-Object { $_ -cin @($tools.Keys) } | Select-Object -Unique) }
function Get-Shown { foreach ($name in Get-Order) { if ($tools[$name].Path -and ",$($settings.hidden)," -notlike "*,$name,*") { $name } } }

$results = @{}   # 도구 -> 마지막으로 읽은 사용량 객체들
$errors = @{}    # 도구 -> 마지막 실패 { Code; Retry }
$okTime = @{}    # 도구 -> 마지막 성공 시각
$again = @{}     # 도구 -> 지금 읽는 게 끝나면 다시 읽기
$loginNoted = @{}   # 도구 -> 로그인 풀림 알림을 이미 보냈는지 (다시 읽힐 때까지 한 번만)
$alerted = @{}   # 도구 -> 20% 아래 알림을 이미 보냈는지
$jobs = @{}      # 도구 -> 진행 중인 백그라운드 작업
$pids = [hashtable]::Synchronized(@{})   # 도구 -> 실행 중인 CLI 프로세스 번호 (종료할 때 정리용)
$updated = $null
$lastRefresh = [datetime]::MinValue   # UTC로 기록: 서머타임이 바뀌어도 갱신이 멎지 않게
$iconSize = [UsageTray.Native]::GetSystemMetrics(49)   # SM_CXSMICON: 트레이 아이콘 한 변(px), 125% 화면에서 20
$pool = [runspacefactory]::CreateRunspacePool(1, 1); $pool.Open()   # 런스페이스 재사용. CLI는 한 번에 하나씩 (상주·순간 메모리 줄임, 시간 초과가 있어 한 도구가 멈춰도 다음 도구는 읽힘)
$jobScript = 'param($get, $exe, $pids, $hooksOff)' + "`n" + $lib + "`n" +
    'try { & $get $exe $pids $hooksOff } catch { [pscustomobject]@{ Error = $(if ("$_" -eq "timeout") { "timeout" } else { "fail" }); Detail = "$_" } }'

function Test-LightTheme { [Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize', 'SystemUsesLightTheme', 0) -eq 1 }   # 1분마다 불려서 가벼운 방법으로
$light = Test-LightTheme
$mySession = (Get-Process -Id $PID).SessionId

function Get-BarColor([string]$key) { if ($settings[$key]) { [System.Drawing.ColorTranslator]::FromHtml($settings[$key]) } }   # 사용자가 고른 막대 색 (없으면 $null)

function Get-ToolColor([string]$name, [bool]$plate) {
    $u = Get-BarColor "fill$name"; if ($u) { return $u }
    # 검은 판이 없으면 밝은 작업 표시줄에서 흰 막대가 안 보임 -> 진한 회색
    if ($name -eq 'Codex' -and -not $plate -and $light) { return [System.Drawing.Color]::FromArgb(60, 60, 60) }
    $tools[$name].Color
}

function Mix-Color([System.Drawing.Color]$c, [int]$to, [double]$k) {   # $c를 회색 $to 쪽으로 $k 만큼 섞음
    if ([double]::IsNaN($k)) { $k = 0 }
    $k = [math]::Min(1, [math]::Max(0, $k))   # 아주 어둡거나 밝은 막대 색에서도 0~255 를 벗어나지 않게
    [System.Drawing.Color]::FromArgb([int]($c.R + ($to - $c.R) * $k), [int]($c.G + ($to - $c.G) * $k), [int]($c.B + ($to - $c.B) * $k))
}

# 빈 칸 색. 같은 색/밝기 맞춤/회색은 작업 표시줄 테마를 따라감 (어두우면 어둡게, 밝으면 연하게)
function Get-EmptyColor([System.Drawing.Color]$c, [string]$scheme, [string]$shape) {
    switch ($scheme) {
        'luma'  {   # 세 줄 빈 칸 밝기를 같게
            $l = 0.2126 * $c.R + 0.7152 * $c.G + 0.0722 * $c.B
            if ($light) { Mix-Color $c 255 ((200 - $l) / [math]::Max(1, 255 - $l)) } else { Mix-Color $c 0 (1 - 52 / [math]::Max(1, $l)) }
        }
        'gray'  { if ($light) { [System.Drawing.Color]::FromArgb(200, 200, 200) } else { [System.Drawing.Color]::FromArgb(70, 70, 70) } }
        'comp'  { [System.Drawing.Color]::FromArgb(20 + 0.35 * (255 - $c.R), 20 + 0.35 * (255 - $c.G), 20 + 0.35 * (255 - $c.B)) }
        'light' { [System.Drawing.Color]::FromArgb(40 + 0.55 * $c.R, 40 + 0.55 * $c.G, 40 + 0.55 * $c.B) }
        'alpha' { [System.Drawing.Color]::FromArgb(85, $c) }   # 작업 표시줄 색이 비쳐 보임
        'black' { if ($shape -eq 'classic') { [System.Drawing.Color]::Transparent } else { [System.Drawing.Color]::Black } }
        default { if ($light) { Mix-Color $c 245 0.7 } else { Mix-Color $c 0 0.7 } }
    }
}

# 가로 막대(표시하는 도구 수만큼), 줄마다 5칸(한 칸 20%). 덜 찬 칸은 남은 비율만큼 아래에서부터 채움.
# 트레이 실제 크기에 딱 맞춰 그림: 크게 그려 줄이면 칸 사이 틈이 번짐
function New-IconBitmap([string]$scheme, [string]$shape) {
    $bmp = New-Object System.Drawing.Bitmap $iconSize, $iconSize
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $plate = $shape -ne 'classic' -and $scheme -eq 'black'   # 검은 판은 "검정 (빈 칸 숨김)"일 때만. 나머지는 칸 사이로 작업 표시줄 색이 보임
    if ($plate) { $g.Clear([System.Drawing.Color]::Black) }
    $shown = @(Get-Shown)
    if (-not $shown.Count) { $shown = @('', '', '') }   # 보여줄 도구가 없어도 클릭할 수 있게 회색 칸은 그림 (투명 아이콘이 되지 않게)
    for ($row = 0; $row -lt $shown.Count; $row++) {
        $name = $shown[$row]
        $left = if ($name) { Get-IconValue $name }
        $c = if ($name) { Get-ToolColor $name $plate } else { [System.Drawing.Color]::Gray }
        $bg = New-Object System.Drawing.SolidBrush $(if ($null -eq $left) { if ($light -and -not $plate) { [System.Drawing.Color]::FromArgb(205, 205, 205) } else { [System.Drawing.Color]::FromArgb(48, 48, 48) } } elseif (Get-BarColor "empty$name") { Get-BarColor "empty$name" } else { Get-EmptyColor $c $scheme $shape })
        $fill = New-Object System.Drawing.SolidBrush $c
        $active = if ($null -eq $left) { 2 } else { [math]::Min(4, [math]::Max(0, [math]::Ceiling($left / 20) - 1)) }   # 54% -> 셋째 칸
        $i = 0
        foreach ($cell in @(Get-Cells $iconSize $shape $shown.Count $row $active)) {
            $x, $y, $w, $h = $cell
            $g.FillRectangle($bg, $x, $y, $w, $h)
            if ($null -ne $left) {
                # 54% -> 2칸 + 셋째 칸 70%. 조금이라도 남으면 최소 1px. 1.0/0.0: 정수로 쓰면 결과가 정수로 반올림됨
                $part = [math]::Min(1.0, [math]::Max(0.0, ($left - $i * 20) / 20))
                if ($part -gt 0) { $fh = [math]::Max(1, [math]::Round($h * $part)); $g.FillRectangle($fill, $x, $y + $h - $fh, $w, $fh) }
            }
            $i++
        }
        $bg.Dispose(); $fill.Dispose()
    }
    $g.Dispose()
    $bmp
}

$iconKey = $null
function Update-Icon {
    # 칸 모양이 그대로면 아이콘을 다시 만들지 않음
    $key = "$($settings.scheme)|$($settings.shape)|$($settings.lang)|$light|" + (('fill', 'empty' | ForEach-Object { $p = $_; $tools.Keys | ForEach-Object { $settings["$p$_"] } }) -join ',') + '|' + ((Get-Shown | ForEach-Object { "$_=$(Get-IconValue $_)$(if ($errors.Contains($_)) { '!' })" }) -join '|')
    if ($key -eq $script:iconKey) { return }
    $script:iconKey = $key
    $bmp = New-IconBitmap $settings.scheme $settings.shape
    $old = $tray.Icon
    $tray.Icon = [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
    $bmp.Dispose()
    if ($old) { [void][UsageTray.Native]::DestroyIcon($old.Handle); $old.Dispose() }
    $parts = foreach ($name in Get-Shown) { $v = Get-IconValue $name; "$name $(if ($null -eq $v) { '?' } else { $v })%$(if ($null -ne $v -and $errors.Contains($name)) { '!' })" }
    $tip = if ($parts) { $parts -join ' · ' } else { T 'title' }
    if (@(Get-Shown | Where-Object { $errors.Contains($_) -and $null -ne (Get-IconValue $_) }).Count) { $tip += "`n" + (T 'tip_stale') }
    $tray.Text = $tip.Substring(0, [math]::Min(63, $tip.Length))   # 63자 넘으면 예외
}

# ---------- 메뉴 ----------
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$menu.Font = New-Object System.Drawing.Font('Malgun Gothic', 10)
$boldFont = New-Object System.Drawing.Font('Malgun Gothic', 10, [System.Drawing.FontStyle]::Bold)
$dataCount = 0   # 메뉴 맨 위 사용량 줄 수 (그 아래는 설정 항목)

function Remove-MenuItem($it) {   # 미리보기 그림까지 정리
    if ($it -is [System.Windows.Forms.ToolStripMenuItem]) {
        foreach ($s in @($it.DropDownItems)) { Remove-MenuItem $s }
        if ($it.Image) { $it.Image.Dispose() }
    }
    $it.Dispose()
}

function Get-DataLines {
    $ok = @(Get-Shown | Where-Object { $okTime.Contains($_) -and -not $errors.Contains($_) } | ForEach-Object { $okTime[$_] } | Sort-Object)   # 도구마다 읽은 때가 다르면 가장 오래된 시각 (오류 난 도구는 자기 줄에 따로 나옴)
    $head = if ($jobs.Count) { T 'loading' } elseif ($ok.Count) { (T 'asof') -f $ok[0].ToString('HH:mm') } else { '' }
    $want = @("$(T 'title')   $head")   # '-' 는 구분선
    $script:rows = @{}   # 줄 번호 -> 사용량 줄 정보 (누르면 요금제 고르기, 카드 그리기)
    $shown = @(Get-Shown)
    if (-not $shown.Count) {
        $want += '-'
        if (@($tools.Values | Where-Object { $_.Path }).Count) { $want += T 'allhidden' }
        else { foreach ($n in Get-Order) { $want += $n.PadRight(8) + (Get-Missing $n).Trim(' ()') } }   # 누르면 그 도구의 연결 창 (ItemClicked)
    }
    foreach ($name in $shown) {
        $want += '-'
        if ($results.Contains($name)) {
            $i = 0; $n = @($results[$name]).Count
            foreach ($u in $results[$name]) { $rows[$want.Count] = @{ Tool = $name; Usage = $u; Row = $i++; Count = $n }; $want += Format-Usage $name $u }
        }
        if ($errors.Contains($name)) {
            $want += $name.PadRight(8) + (Get-ErrorText $name) + $(if ($okTime.Contains($name)) { '   ' + ((T 'stale') -f $okTime[$name].ToString('HH:mm')) })
        } elseif (-not $results.Contains($name)) { $want += $name.PadRight(8) + (T 'loading') }
    }
    $want
}

function Get-ErrorText([string]$name) { (T "err_$(Get-ErrorCode $name)") -f $errors[$name].Time.AddMinutes(30).ToLocalTime().ToString('HH:mm') }
# 화면에 보일 오류 종류: 직접 고른 파일로 못 읽었으면 custom
function Get-ErrorCode([string]$name) {
    $c = $errors[$name].Code
    if ($c -in 'nodata', 'fail' -and $settings["path$name"] -and $tools[$name].Path -eq $settings["path$name"]) { 'custom' } else { $c }
}

function Show-Lines {
    # 요금제 목록이 열려 있으면 갱신이 줄을 새로 만들며 목록을 없애 버리므로, 닫힌 다음에 바꿈 (Set-RowStyle의 Closed)
    if ($menu.Items | Where-Object { $_.Tag -is [hashtable] -and $_.HasDropDownItems -and $_.DropDown.Visible }) { $script:linesLate = $true; return }
    $want = @(Get-DataLines)
    # 윗부분 사용량 줄만 바꿈 (설정 항목은 그대로 둬야 열린 하위 메뉴가 화면 왼쪽 위로 튀지 않음)
    $have = @($menu.Items)
    $same = $want.Count -eq $dataCount
    for ($k = 0; $same -and $k -lt $want.Count; $k++) { $same = (($want[$k] -eq '-') -eq ($have[$k] -is [System.Windows.Forms.ToolStripSeparator])) }
    $menu.SuspendLayout()
    if ($same) { for ($k = 0; $k -lt $want.Count; $k++) { if ($want[$k] -ne '-') { $have[$k].Text = $want[$k] } } }
    else {
        for ($k = 0; $k -lt $dataCount; $k++) { $it = $menu.Items[0]; $menu.Items.RemoveAt(0); Remove-MenuItem $it }
        for ($k = 0; $k -lt $want.Count; $k++) {
            $it = if ($want[$k] -eq '-') { New-Object System.Windows.Forms.ToolStripSeparator } else { New-Object System.Windows.Forms.ToolStripMenuItem $want[$k] }
            $menu.Items.Insert($k, $it)
        }
        $menu.Items[0].Font = $boldFont
        $script:dataCount = $want.Count
    }
    Set-RowStyle
    $menu.ResumeLayout()
    if ($menu.Visible) { Set-MenuPlace }   # 열린 메뉴는 내용이 바뀌어도 크기를 다시 안 잡아서 잘림
}

# ---------- 요금제 카드 ----------
# 요금제를 고른 도구는 사용량 줄을 카드처럼 그림. 하나도 안 골랐으면 메뉴는 원래 모양 그대로
# 무늬와 색은 직접 만든 것 (각 회사 로고·브랜드 색을 흉내 내지 않음). 아이콘 막대 색과 맞춤
$cardZ = & { $g = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero); $g.DpiX / 96; $g.Dispose() }
$cardW = [int](600 * $cardZ); $rowH = [int](30 * $cardZ)
$cardLook = @{
    Codex  = @{ Accent = '#5B6675'; Metal = '#3A434F', '#4D5865', '#2B323C'; Glow = '#A9B7C9' }
    Claude = @{ Accent = '#C4622F'; Metal = '#7E3314', '#A34A22', '#662609'; Glow = '#E8793C' }
    agy    = @{ Accent = '#2F7FD0'; Metal = '#17467F', '#215FA8', '#123763'; Glow = '#3D97F0' }
}
# 등급별 글자 색: 이름 / 숫자 / 나머지 / 이름표 글자. 0 = 요금제를 안 고른 도구
$cardInk = @('#1A1A1A', '#1A1A1A', '#444444', ''), @('#181C20', '#12161A', '#3B434B', '#FFFFFF'), @('#FFFFFF', '#FFFFFF', '#EDF1F5', '#0F172A'), @('#FFF8E6', '#FFE082', '#E4D9BF', '#2A1A00'), @('#FFFFFF', '#D9FFFA', '#DAD6F2', '#24124A')
$cardFont = @{}
foreach ($f in @('Text', 13, 'Regular'), @('Name', 13, 'Bold'), @('Num', 16, 'Bold'), @('Plan', 11, 'Bold'), @('Small', 12, 'Regular')) { $cardFont[$f[0]] = New-Object System.Drawing.Font 'Malgun Gothic', ([single]($f[1] * $cardZ)), ([System.Drawing.FontStyle]$f[2]), ([System.Drawing.GraphicsUnit]::Pixel) }
$cardFmt = @{}
foreach ($a in 'Near', 'Center', 'Far') { $f = New-Object System.Drawing.StringFormat ([System.Drawing.StringFormat]::GenericTypographic); $f.LineAlignment = 'Center'; $f.FormatFlags = 'NoWrap'; $f.Trimming = 'EllipsisCharacter'; $f.Alignment = $a; $cardFmt[$a] = $f }
$cardBmp = @{}   # 도구 -> 그려 둔 카드 배경 (모양이 바뀔 때만 다시 그림)
$shine = -1.0    # 메뉴를 열 때 지나가는 빛의 위치 0~1 (-1 = 없음)

function Get-Tier([string]$name) { $id = $settings["plan$name"]; if ($id) { $plans[$name][$id][1] } else { 0 } }
function Test-Cards {   # 고대비 테마면 원래 글자 줄로
    -not [System.Windows.Forms.SystemInformation]::HighContrast -and [bool](Get-Shown | Where-Object { Get-Tier $_ })
}
function Get-Argb([string]$hex, [int]$a = 255) { [System.Drawing.Color]::FromArgb($a, [System.Drawing.ColorTranslator]::FromHtml($hex)) }
function New-Grad($x, $y, $w, $h, $colors, [single]$angle = 0, $at = $null) {
    $b = New-Object System.Drawing.Drawing2D.LinearGradientBrush (New-Object System.Drawing.RectangleF ($x - 1), ($y - 1), ($w + 2), ($h + 2)), $colors[0], $colors[-1], $angle
    $cb = New-Object System.Drawing.Drawing2D.ColorBlend $colors.Count
    $cb.Colors = [System.Drawing.Color[]]$colors
    $cb.Positions = [single[]]$(if ($at) { $at } else { 0..($colors.Count - 1) | ForEach-Object { $_ / ($colors.Count - 1) } })
    $b.InterpolationColors = $cb; $b
}
function New-RoundPath([single]$x, [single]$y, [single]$w, [single]$h, [single]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath; $d = $r * 2
    $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90); $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90); $p.CloseFigure(); $p
}

# 숫자와 리셋 시각 사이 빈 구간에 까는 무늬. Codex 사선 / Claude 물결 아치 / agy 등고선
function Add-Motif($g, [string]$name, [int]$w, [int]$h, [string]$hex, [int]$a, [single]$dx = 0) {
    $z = $cardZ; $x0 = 300 * $z; $mw = $w - $x0
    $b = New-Grad $x0 0 $mw $h @((Get-Argb $hex 0), (Get-Argb $hex $a), (Get-Argb $hex $a), (Get-Argb $hex ($a * 0.3)), (Get-Argb $hex ($a * 0.3))) 0 @(0, 0.2, 0.45, 0.6, 1)
    $pen = New-Object System.Drawing.Pen $b, ([single](1.3 * $z)); $x0 += $dx
    switch ($name) {
        'Codex' { for ($y = $rowH; $y -le $h + 1; $y += $rowH) { for ($i = 0; $i * 9 * $z -lt $mw; $i++) { $len = (0.35, 0.55, 0.75, 0.95, 1.15)[$i % 5] * $rowH; $x = $x0 + $i * 9 * $z; $g.DrawLine($pen, [single]$x, [single]$y, [single]($x + $len * 0.7), [single]($y - $len)) } } }
        'Claude' { for ($c = $x0 + 30 * $z; $c -lt $w + 30 * $z; $c += 62 * $z) { for ($r = 8 * $z; $r -lt [math]::Max(36 * $z, $h * 0.8); $r += 7 * $z) { $g.DrawArc($pen, [single]($c - $r), [single]($h + 4 * $z - $r), [single](2 * $r), [single](2 * $r), 180, 180) } } }
        default { for ($j = -2; $j * 7 * $z -lt $h + 14 * $z; $j++) { $g.DrawCurve($pen, [System.Drawing.PointF[]](0..16 | ForEach-Object { New-Object System.Drawing.PointF ($x0 + $_ * $mw / 16), ($z * ($j * 7 + 7 * [math]::Sin($_ * 0.62 + $j * 0.13) + 3 * [math]::Sin($_ * 1.4))) })) } }
    }
    $pen.Dispose(); $b.Dispose()
}

function New-Card([string]$name, [int]$tier, [int]$w, [int]$h) {
    $z = $cardZ; $look = $cardLook[$name]
    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp); $g.SmoothingMode = 'AntiAlias'
    $edge = New-RoundPath ($z / 2) ($z / 2) ($w - $z) ($h - $z) (5 * $z)
    $g.SetClip($edge)
    $bg = switch ($tier) {
        1 { (Get-Argb '#FFFFFF'), (Mix-Color (Get-Argb $look.Accent) 255 0.92), (Mix-Color (Get-Argb $look.Accent) 255 0.77) }
        2 { $look.Metal | ForEach-Object { Get-Argb $_ } }
        3 { (Get-Argb '#0C0D11'), (Get-Argb '#1B1A1E'), (Get-Argb '#101116') }
        4 { (Get-Argb '#0B0818'), (Get-Argb '#1D1638'), (Get-Argb '#0C1526') }
    }
    $b = New-Grad 0 0 $w $h $bg; $g.FillRectangle($b, 0, 0, $w, $h); $b.Dispose()
    if ($tier -ge 3) {   # 어두운 카드 안쪽의 은은한 빛
        $p = New-Object System.Drawing.Drawing2D.GraphicsPath; $p.AddEllipse([single]($w * 0.67 - 150 * $z), [single]($h / 2 - 75 * $z), [single](300 * $z), [single](150 * $z))
        $b = New-Object System.Drawing.Drawing2D.PathGradientBrush $p
        $b.CenterColor = if ($tier -eq 4) { Get-Argb '#8B6CFF' 105 } else { Get-Argb $look.Glow 80 }; $b.SurroundColors = [System.Drawing.Color[]]@(Get-Argb $look.Glow 0)
        $g.FillPath($b, $p); $b.Dispose(); $p.Dispose()
    }
    switch ($tier) {
        1 { Add-Motif $g $name $w $h $look.Accent 28 }
        2 { Add-Motif $g $name $w $h '#FFFFFF' 30 }
        3 { Add-Motif $g $name $w $h '#F3D37A' 47 }
        4 {
            $x = 325 * $z; $lean = $h * 0.55
            foreach ($hex in '#7CF7E8', '#F9A8D4', '#FDE68A') {   # 오팔빛 띠
                $b = New-Object System.Drawing.SolidBrush (Get-Argb $hex 44)
                $g.FillPolygon($b, [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF ($x + $lean), 0), (New-Object System.Drawing.PointF ($x + $lean + 20 * $z), 0), (New-Object System.Drawing.PointF ($x + 20 * $z), $h), (New-Object System.Drawing.PointF $x, $h)))
                $b.Dispose(); $x += 34 * $z
            }
            Add-Motif $g $name $w $h '#7CF7E8' 47; Add-Motif $g $name $w $h '#F9A8D4' 38 (1.8 * $z)
        }
    }
    if ($tier -eq 1) { $b = New-Object System.Drawing.SolidBrush (Get-Argb $look.Accent); $g.FillRectangle($b, 0, 0, [single](4 * $z), $h); $b.Dispose() }
    else { $b = New-Grad 0 0 $w ($h / 2) @((Get-Argb '#FFFFFF' 34), (Get-Argb '#FFFFFF' 5)) 90; $g.FillRectangle($b, 0, 0, $w, [single]($h * 0.45)); $b.Dispose() }   # 윗면 광택
    $g.ResetClip()
    if ($tier -eq 1) { $pen = New-Object System.Drawing.Pen (Get-Argb $look.Accent 120), ([single]$z); $g.DrawPath($pen, $edge); $pen.Dispose() }
    else {   # 은 / 금 / 오팔 테두리
        $c = switch ($tier) { 2 { '#8794A6', '#F2F6FA', '#9AA7B8', '#E6ECF2', '#7C899B' } 3 { '#94601C', '#FFE39A', '#B7802A', '#FFF3C9', '#94601C' } 4 { '#7CF7E8', '#C4B5FD', '#F9A8D4', '#FDE68A', '#7CF7E8' } }
        $b = New-Grad 0 0 $w $h @($c | ForEach-Object { Get-Argb $_ }) 8
        $pw = if ($tier -eq 2) { 1.5 * $z } else { 2 * $z }
        $p = New-RoundPath ($pw / 2) ($pw / 2) ($w - $pw) ($h - $pw) (5 * $z)
        $pen = New-Object System.Drawing.Pen $b, ([single]$pw); $g.DrawPath($pen, $p); $pen.Dispose(); $p.Dispose(); $b.Dispose()
        if ($tier -ge 3) { $p = New-RoundPath (3.5 * $z) (3.5 * $z) ($w - 7 * $z) ($h - 7 * $z) (3 * $z); $pen = New-Object System.Drawing.Pen (Get-Argb '#FFFBE0' 75), ([single](0.8 * $z)); $g.DrawPath($pen, $p); $pen.Dispose(); $p.Dispose() }
        if ($tier -eq 4) {   # 네 모서리 꺾쇠
            $pen = New-Object System.Drawing.Pen (Get-Argb '#F4FBFF' 235), ([single](1.6 * $z)); $o = 6 * $z; $n = 7 * $z
            foreach ($q in @(0, 0, 1, 1), @($w, 0, -1, 1), @(0, $h, 1, -1), @($w, $h, -1, -1)) {
                $x = $q[0] + $o * $q[2]; $y = $q[1] + $o * $q[3]
                $g.DrawLines($pen, [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF ($x + $n * $q[2]), $y), (New-Object System.Drawing.PointF $x, $y), (New-Object System.Drawing.PointF $x, ($y + $n * $q[3]))))
            }
            $pen.Dispose()
        }
    }
    $edge.Dispose(); $g.Dispose()
    $bmp
}

function Add-Text($g, [string]$text, [string]$font, $color, $x, $y, $w, $h, [string]$align = 'Near') {
    $b = New-Object System.Drawing.SolidBrush $color
    $g.DrawString($text, $cardFont[$font], $b, (New-Object System.Drawing.RectangleF ([single]$x), ([single]$y), ([single]$w), ([single]$h)), $cardFmt[$align]); $b.Dispose()
}

# 사용량 줄 하나를 그림 ($r = Get-DataLines 가 만든 줄 정보). 여러 줄짜리 카드는 줄마다 자기 부분만 그림
function Show-CardRow($g, $item) {
    $z = $cardZ; $r = $item.Tag; $name = $r.Tool; $tier = Get-Tier $name; $ink = $cardInk[$tier]
    $m = [int](4 * $z); $w = $item.Width - 2 * $m; $h = $r.Count * $rowH; $top = - $r.Row * $rowH
    $on = $item.Selected -or ($item.HasDropDownItems -and $item.DropDown.Visible)
    $g.Clear([System.Windows.Forms.ProfessionalColors]::ToolStripDropDownBackground)
    if ($tier) {
        $key = "$tier|$w|$h"
        if (-not $cardBmp[$name] -or $cardBmp[$name].Key -ne $key) { if ($cardBmp[$name]) { $cardBmp[$name].Bmp.Dispose() }; $cardBmp[$name] = @{ Key = $key; Bmp = New-Card $name $tier $w $h } }
        $g.DrawImageUnscaled($cardBmp[$name].Bmp, $m, $top)
        if ($shine -ge 0) {   # 비스듬한 빛줄기
            $sw = 54 * $z; $lean = 0.45; $hex = ('#FFFFFF', '#FFFFFF', '#FFF3C4', '#E9FBFF')[$tier - 1]; $a = (150, 80, 100, 125)[$tier - 1]
            $x = $m - $sw - $h * $lean + ($w + $sw + $h * $lean) * $shine
            $s = $g.Save(); $g.SetClip((New-Object System.Drawing.RectangleF ($m + 2 * $z), 0, ($w - 4 * $z), $rowH))
            $g.TranslateTransform([single]($x + $h * $lean), [single]$top); $q = New-Object System.Drawing.Drawing2D.Matrix; $q.Shear(- $lean, 0); $g.MultiplyTransform($q); $q.Dispose()
            $b = New-Grad 0 0 $sw $h @((Get-Argb $hex 0), (Get-Argb $hex $a), (Get-Argb $hex 0)); $g.FillRectangle($b, 0, 0, [single]$sw, $h); $b.Dispose(); $g.Restore($s)
        }
    }
    if ($on) { $b = New-Object System.Drawing.SolidBrush $(if ($tier -le 1) { Get-Argb $cardLook[$name].Accent 40 } else { Get-Argb '#FFFFFF' 38 }); $g.FillRectangle($b, ($m + 5 * $z), (3 * $z), ($w - 10 * $z), ($rowH - 6 * $z)); $b.Dispose() }
    $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'
    $main = Get-Argb $ink[0]; $sub = Get-Argb $ink[2]
    if ($r.Row -eq 0) {
        Add-Text $g $name 'Name' $main ($m + 14 * $z) 0 (50 * $z) $rowH
        if ($tier) {
            $plan = Get-PlanName $name $settings["plan$name"]
            $pw = $g.MeasureString($plan, $cardFont.Plan, 1000, $cardFmt.Near).Width + 14 * $z; $px = $m + 64 * $z; $py = 6 * $z; $ph = 18 * $z
            $c = switch ($tier) { 1 { $cardLook[$name].Accent, $cardLook[$name].Accent } 2 { '#FFFFFF', '#CBD5E1' } 3 { '#FFE9A0', '#C9972B' } 4 { '#E8FFFB', '#EBDDFF', '#FFE1F0' } }
            $p = New-RoundPath $px $py $pw $ph (4 * $z); $b = New-Grad $px $py $pw $ph @($c | ForEach-Object { Get-Argb $_ }) $(if ($tier -eq 4) { 0 } else { 90 }); $g.FillPath($b, $p); $b.Dispose(); $p.Dispose()
            Add-Text $g $plan 'Plan' (Get-Argb $ink[3]) $px $py $pw $ph 'Center'
        }
    }
    $label, $num, $word, $reset = Get-RowParts $r.Usage
    Add-Text $g $label 'Text' $sub ($m + 150 * $z) 0 (124 * $z) $rowH
    $low = $r.Usage.Left -lt 20; $hot = if ($tier -le 1) { '#D32F1E' } else { '#FF8A75' }   # 20% 아래는 알림과 같은 기준으로 붉게
    Add-Text $g $num 'Num' (Get-Argb $(if ($low) { $hot } else { $ink[1] })) ($m + 255 * $z) (-1.2 * $z) (62 * $z) $rowH 'Far'
    # 남은 만큼 켜지는 눈금 20개 (하나가 5%)
    $on = New-Object System.Drawing.SolidBrush (Get-Argb $(if ($low) { $hot } elseif ($tier -le 1) { $cardLook[$name].Accent } else { ('#FFFFFF', '#FFD76A', '#8CF5E8')[$tier - 2] }))
    $off = New-Object System.Drawing.SolidBrush $(if ($tier -le 1) { Get-Argb '#1A1A1A' 38 } else { Get-Argb '#FFFFFF' 58 })
    $g.SmoothingMode = 'None'
    for ($n = 0; $n -lt 20; $n++) { $th = $(if ($n % 5) { 7 } else { 12 }) * $z; $g.FillRectangle($(if ($n * 5 -lt $r.Usage.Left) { $on } else { $off }), [single]($m + (358 + $n * 3.2) * $z), [single](($rowH - $th) / 2), [single](1.6 * $z), [single]$th) }
    $g.SmoothingMode = 'AntiAlias'; $on.Dispose(); $off.Dispose()
    Add-Text $g $word 'Small' $sub ($m + 322 * $z) 0 (40 * $z) $rowH
    Add-Text $g $reset 'Small' $sub ($w + $m - 178 * $z) 0 (160 * $z) $rowH 'Far'
}

$menuFrame = & { $m = New-Object System.Windows.Forms.ContextMenuStrip; $m.Font = $menu.Font; $s = 'x' * 60; $i = $m.Items.Add($s); $i.Font = $boldFont; [void]$i.DropDownItems.Add('x'); $m.GetPreferredSize([System.Drawing.Size]::Empty).Width - [System.Windows.Forms.TextRenderer]::MeasureText($s, $boldFont).Width; $m.Dispose() }   # 메뉴 폭에서 글자를 뺀 나머지 (체크 자리, 화살표 등)

# 도구마다 첫 사용량 줄에 요금제 고르는 하위 메뉴를 달고, 카드로 그릴 때는 크기를 맞추고 기본 글자를 끔
function Set-RowStyle {
    $script:cardsOn = Test-Cards; $wide = $cardW
    if ($cardsOn) { for ($k = 1; $k -lt $dataCount; $k++) { if (-not $rows[$k]) { $wide = [math]::Max($wide, [System.Windows.Forms.TextRenderer]::MeasureText($menu.Items[$k].Text, $menu.Font).Width + $menuFrame) } } }   # 긴 오류 줄이 있으면 카드도 그만큼 넓게
    if ($menuAt -and $wide -gt [System.Windows.Forms.Screen]::FromPoint($menuAt).WorkingArea.Width) { $script:cardsOn = $false }   # 화면이 카드보다 좁으면 원래 글자 줄로
    for ($k = 0; $k -lt $dataCount; $k++) {
        $it = $menu.Items[$k]; $r = $rows[$k]
        if ($it -is [System.Windows.Forms.ToolStripSeparator]) { $it.Tag = if ($cardsOn) { 'gap' }; continue }
        $it.Tag = $r
        $key = if ($r -and $r.Row -eq 0) { "plan$($r.Tool)" } else { '' }   # 요금제는 도구마다 하나라서 첫 줄에만
        if ("$($it.DropDown.Tag)" -ne $key) {   # 새로 생겼거나 다른 줄로 바뀐 자리
            foreach ($o in @($it.DropDownItems)) { $it.DropDownItems.Remove($o); Remove-MenuItem $o }
            $new = $null -eq $it.DropDown.Tag; $it.DropDown.Tag = $key
            if ($key) {
                $o = [ordered]@{}; foreach ($id in $allowed[$key]) { $o[$id] = if ($id) { Get-PlanName $r.Tool $id } else { T 'plan_none' } }; Add-Choices $it $key $o
                if ($new) { $it.DropDown.add_Closed({ if ($linesLate) { $script:linesLate = $false; [void]$menu.BeginInvoke([Action] { if ($menu.Visible) { Show-Lines } }) } }) }
            }
        }
        foreach ($o in $it.DropDownItems) { $o.Checked = $o.Tag -eq "$key=$($settings[$key])" }
        $card = $r -and $cardsOn
        $it.AccessibleName = $it.Text + $(if ($key -and (Get-Tier $r.Tool)) { "  $(Get-PlanName $r.Tool $settings[$key])" })   # 그림으로만 나오는 요금제 이름을 화면 읽기 프로그램에도
        $it.AutoSize = -not $card; $it.DisplayStyle = if ($card) { 'None' } else { 'ImageAndText' }
        if ($card) { $it.Size = New-Object System.Drawing.Size $wide, $rowH }
    }
    # 메뉴 폭과 화살표 자리는 가장 긴 글자로 정해짐 -> 카드 폭이 나오게 맨 위 제목 뒤에 빈칸을 붙임
    if ($cardsOn) { $x = $menu.Items[0]; while ([System.Windows.Forms.TextRenderer]::MeasureText($x.Text, $boldFont).Width -lt $cardW - $menuFrame) { $x.Text += [char]0xA0 } }
}

$menu.Renderer = New-Object UsageTray.MenuRenderer   # 하위 메뉴도 이걸 물려받음 (화살표 방향 말고는 기본과 같음)
$menu.Renderer.add_RenderMenuItemBackground({ param($s, $e) if ($cardsOn -and $e.Item.Tag -is [hashtable]) { Show-CardRow $e.Graphics $e.Item } })
$menu.Renderer.add_RenderArrow({   # 어두운 카드에서 안 보이는 기본 검은 화살표 위에 카드 글자색으로 조금 크게 덧그림
    param($s, $e)
    if (-not $cardsOn -or $e.Item.Tag -isnot [hashtable]) { return }
    $d = if ($e.Direction -eq 'Left') { -$cardZ } else { $cardZ }; $q = $e.ArrowRectangle; $x = $q.Left + $q.Width / 2 - 3 * $d; $y = $q.Top + $q.Height / 2
    $b = New-Object System.Drawing.SolidBrush (Get-Argb $cardInk[(Get-Tier $e.Item.Tag.Tool)][2])
    $e.Graphics.FillPolygon($b, [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF $x, ($y - 5 * $cardZ)), (New-Object System.Drawing.PointF ($x + 5 * $d), $y), (New-Object System.Drawing.PointF $x, ($y + 5 * $cardZ)))); $b.Dispose()
})
$menu.Renderer.add_RenderSeparator({ param($s, $e) if ("$($e.Item.Tag)" -eq 'gap') { $e.Graphics.Clear([System.Windows.Forms.ProfessionalColors]::ToolStripDropDownBackground) } })

# 메뉴를 열 때 카드 위로 빛이 한 번 지나감. 윈도우에서 애니메이션 효과를 껐으면 안 함
$shineTimer = New-Object System.Windows.Forms.Timer; $shineTimer.Interval = 15
$shineClock = New-Object System.Diagnostics.Stopwatch
$shineTimer.add_Tick({
    $u = $shineClock.ElapsedMilliseconds / 480
    if ($u -ge 1 -or -not $menu.Visible) { $script:shine = -1.0; $shineTimer.Stop() } else { $script:shine = 1 - [math]::Pow(1 - $u, 3) }
    for ($k = 0; $k -lt $dataCount; $k++) { if ($menu.Items[$k].Tag -is [hashtable]) { $menu.Items[$k].Invalidate() } }
})
function Start-Shine {
    $on = $true; [void][UsageTray.Native]::SystemParametersInfo(0x1042, 0, [ref]$on, 0)   # SPI_GETCLIENTAREAANIMATION
    if ($cardsOn -and $on) { $script:shine = 0.0; $shineClock.Restart(); $shineTimer.Start() }
}

function Open-Menu { $tray.GetType().GetMethod('ShowContextMenu', [Reflection.BindingFlags]'Instance,NonPublic').Invoke($tray, $null) }   # 오른쪽 클릭과 같은 길로 엶

# 메뉴를 항상 같은 자리(누른 곳에서 가장 가까운 화면 구석)에 붙이고, 하위 메뉴는 모두 화면 안쪽으로 열리게 함
function Set-MenuPlace {
    $wa = [System.Windows.Forms.Screen]::FromPoint($menuAt).WorkingArea
    $p = $menu.GetPreferredSize([System.Drawing.Size]::Empty)
    $atLeft = $menuAt.X -lt $wa.Left + $wa.Width / 2; $atTop = $menuAt.Y -lt $wa.Top + $wa.Height / 2
    $x = if ($atLeft) { $wa.Left } else { [math]::Max($wa.Left, $wa.Right - $p.Width) }
    $y = if ($atTop) { $wa.Top } else { [math]::Max($wa.Top, $wa.Bottom - $p.Height) }
    $menu.DefaultDropDownDirection = if ($atLeft) { 'Right' } else { 'Left' }
    foreach ($it in $menu.Items) { if ($it -is [System.Windows.Forms.ToolStripMenuItem] -and $it.HasDropDownItems) { $it.DropDown.DefaultDropDownDirection = $menu.DefaultDropDownDirection } }   # 3단계 메뉴는 방향을 물려받지 않음
    $menu.Bounds = New-Object System.Drawing.Rectangle $x, $y, $p.Width, $p.Height
    # 이미 열려 있는 하위 메뉴도 다시 붙임. 위치를 아무 값으로나 바꾸면 WinForms가 부모 항목 옆의 제자리를 다시 계산함
    $m = $menu
    while ($it = $m.Items | Where-Object { $_ -is [System.Windows.Forms.ToolStripMenuItem] -and $_.HasDropDownItems -and $_.DropDown.Visible } | Select-Object -First 1) { $m = $it.DropDown; $m.Left += 1 }
}

function New-Item2([string]$text, $parent) {
    $it = New-Object System.Windows.Forms.ToolStripMenuItem $text
    if ($parent) { [void]$parent.DropDownItems.Add($it) } else { [void]$menu.Items.Add($it) }
    $it
}

# 하나만 고르는 하위 메뉴. Tag = "설정이름=값" (반복문 변수는 클릭 때 마지막 값이 되므로 Tag에서 읽음)
function Add-Choices($parent, [string]$key, $options) {
    foreach ($id in $options.Keys) {
        $it = New-Item2 $options[$id] $parent
        $it.Tag = "$key=$id"; $it.Checked = ("$($settings[$key])" -eq "$id")
        $it.add_Click({ param($s) Set-Choice $s })
    }
}
function Show-Interval($m) {   # 새로고침 간격 메뉴의 체크와 "직접 입력 (N분)…" 글자
    foreach ($o in @($m.DropDownItems | Where-Object { "$($_.Tag)" -like 'interval=*' })) {
        if ($o.Tag -eq 'interval=custom') {
            $own = $settings.interval -notin 1, 5, 15
            $o.Checked = $own; $o.Text = (T 'iv_custom') + $(if ($own) { ' (' + ((T 'minutes') -f $settings.interval) + ')' }) + '…'
        } else { $o.Checked = $o.Tag -eq "interval=$($settings.interval)" }
    }
}
function Set-CustomInterval($item) {   # 1~60분 직접 입력
    $f = New-Object System.Windows.Forms.Form -Property @{ Text = 'Bars Left'; TopMost = $true; FormBorderStyle = 'FixedDialog'; MaximizeBox = $false; MinimizeBox = $false
        StartPosition = 'CenterScreen'; AutoSize = $true; AutoSizeMode = 'GrowAndShrink'; Padding = (New-Object System.Windows.Forms.Padding 10); Font = $menu.Font }
    $p = New-Object System.Windows.Forms.FlowLayoutPanel -Property @{ AutoSize = $true; WrapContents = $false }
    $num = New-Object System.Windows.Forms.NumericUpDown -Property @{ Minimum = 1; Maximum = 60; Value = $settings.interval; Width = [int]($f.Font.Height * 4) }
    $ok = New-Object System.Windows.Forms.Button -Property @{ Text = 'OK'; DialogResult = 'OK'; AutoSize = $true }
    $no = New-Object System.Windows.Forms.Button -Property @{ DialogResult = 'Cancel'; Size = (New-Object System.Drawing.Size 0, 0); TabStop = $false }   # Esc로 닫기
    $p.Controls.Add((New-Object System.Windows.Forms.Label -Property @{ Text = (T 'iv_prompt'); AutoSize = $true; Anchor = 'Left' }))
    $p.Controls.Add($num); $p.Controls.Add($ok); $p.Controls.Add($no)
    $f.Controls.Add($p); $f.AcceptButton = $ok; $f.CancelButton = $no; $f.ActiveControl = $num
    if ($f.ShowDialog() -eq 'OK') { $settings.interval = [int]$num.Value; Save-Settings; Write-Log "새로고침 간격 직접 입력: $($settings.interval)분" }
    $f.Dispose()
    Show-Interval $item.OwnerItem
}
function Set-Choice($item) {
    $k, $v = $item.Tag -split '=', 2
    $settings[$k] = if ($k -eq 'interval') { [int]$v } else { $v }
    foreach ($o in $item.Owner.Items) { if ($o -is [System.Windows.Forms.ToolStripMenuItem]) { $o.Checked = ($o -eq $item) } }
    Save-Settings
    if ($k -eq 'interval') { Show-Interval $item.OwnerItem }
    if ($k -in 'lang', 'order') { Build-Menu }   # 도구별 하위 메뉴 순서도 바뀜
    Update-Icon
    if ($k -like 'plan*') { $script:keepPlace = $true; [void]$menu.BeginInvoke([Action] { Open-Menu }) }   # 바뀐 카드를 바로 보여 주려고 같은 자리에 다시 엶
}
$zoom = 3   # 메뉴 미리보기 배율 (아이콘이 작아 구분이 어려워서 크게)
function Get-TaskbarColor {
    # 지금 작업 표시줄의 실제 색: 작업 표시줄 윗줄을 찍어 가장 많이 나온 색 (아이콘·버튼 위 색은 소수라 빠짐)
    try {
        $r = New-Object UsageTray.Native+RECT
        $h = [UsageTray.Native]::FindWindow('Shell_TrayWnd', $null)
        if ($h -ne [IntPtr]::Zero -and [UsageTray.Native]::GetWindowRect($h, [ref]$r) -and ($r.Right - $r.Left) -gt 20) {
            $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
            if ($r.Top -ge $vs.Top -and $r.Bottom -le $vs.Bottom) {   # 자동 숨김으로 화면 밖에 있으면 건너뜀
                $w = $r.Right - $r.Left
                $strip = New-Object System.Drawing.Bitmap $w, 1
                $g = [System.Drawing.Graphics]::FromImage($strip)
                $g.CopyFromScreen($r.Left, $r.Top + 2, 0, 0, (New-Object System.Drawing.Size $w, 1))
                $g.Dispose()
                $count = @{}
                for ($x = 0; $x -lt $w; $x += 4) { $count[$strip.GetPixel($x, 0).ToArgb()]++ }
                $strip.Dispose()
                $top = $count.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 1
                return [System.Drawing.Color]::FromArgb($top.Key)
            }
        }
    } catch {}
    if ($light) { [System.Drawing.Color]::FromArgb(243, 243, 243) } else { [System.Drawing.Color]::FromArgb(32, 32, 32) }
}
function New-Preview([string]$scheme, [string]$shape, [System.Drawing.Color]$bar) {
    # 실제 아이콘을 픽셀 그대로 키우고, 뒤에 작업 표시줄 색을 깔아 실제로 보일 모습대로 그림
    $src = New-IconBitmap $scheme $shape
    $s = $iconSize * $zoom + 4
    $img = New-Object System.Drawing.Bitmap $s, $s
    $g = [System.Drawing.Graphics]::FromImage($img)
    $g.Clear($bar)
    $g.InterpolationMode = 'NearestNeighbor'; $g.PixelOffsetMode = 'Half'
    $g.DrawImage($src, 2, 2, $iconSize * $zoom, $iconSize * $zoom)
    $g.Dispose(); $src.Dispose()
    $img
}
function Get-Permutations([string[]]$a) {
    if ($a.Count -le 1) { return , $a }
    foreach ($x in $a) { foreach ($rest in Get-Permutations @($a | Where-Object { $_ -ne $x })) { , (@($x) + $rest) } }
}

function Set-OrderChoices($parent) {
    # 지금 보이는 도구끼리의 순서만 고름 (숨기거나 설치 안 된 도구는 맨 뒤에 그대로 둠)
    foreach ($it in @($parent.DropDownItems)) { $parent.DropDownItems.Remove($it); Remove-MenuItem $it }
    $shown = @(Get-Shown)
    if ($shown.Count -lt 2) { $it = New-Item2 (T 'order_one') $parent; $it.Enabled = $false; return }
    $rest = @(Get-Order | Where-Object { $_ -notin $shown })
    foreach ($p in Get-Permutations @($tools.Keys | Where-Object { $_ -in $shown })) {   # 선택지 줄 순서는 늘 같게
        $it = New-Item2 ($p -join '  ·  ') $parent
        $it.Tag = 'order=' + ((@($p) + $rest) -join ',')
        $it.Checked = ($p -join ',') -eq ($shown -join ',')
        $it.add_Click({ param($s) Set-Choice $s })
    }
    Set-Previews $parent
}

function Set-Previews($parent) {   # 하위 메뉴를 열 때 지금 값으로 미리보기를 다시 그림
    $bar = Get-TaskbarColor
    foreach ($it in $parent.DropDownItems) {
        $k, $id = $it.Tag -split '=', 2
        $old = $it.Image
        $it.ImageScaling = 'None'   # 메뉴가 그림을 작게 줄이지 않게
        if ($k -eq 'order') {   # 그 순서로 바꾼 아이콘을 미리 그림
            $keep = $settings.order; $settings.order = $id
            $it.Image = New-Preview $settings.scheme $settings.shape $bar
            $settings.order = $keep
        } else {
            $it.Image = if ($k -eq 'scheme') { New-Preview $id $settings.shape $bar } else { New-Preview $settings.scheme $id $bar }
        }
        if ($old) { $old.Dispose() }
    }
}

$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$runCmd = "conhost.exe --headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""   # 짧게: Run 값은 260자 제한
$approvedKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'   # 작업 관리자 [시작 앱]에서 끈 상태가 여기 남음
function Get-Autostart { (Get-ItemProperty $runKey -ErrorAction SilentlyContinue).AIUsageTray }
function Test-AutostartOn {
    if (-not (Get-Autostart)) { return $false }
    $b = (Get-ItemProperty $approvedKey -ErrorAction SilentlyContinue).AIUsageTray
    -not ($b -and $b[0] % 2)   # 첫 바이트가 홀수면 작업 관리자에서 꺼 둔 것
}

function Build-Menu {
    $menu.SuspendLayout()
    $items = @($menu.Items); $menu.Items.Clear(); foreach ($it in $items) { Remove-MenuItem $it }
    $script:dataCount = 0
    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $it = New-Item2 (T 'm_refresh')
    $it.add_Click({ Start-Refresh })   # 30분 대기 중인 도구도 바로 다시 읽음
    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

    $m = New-Item2 (T 'm_tools')
    foreach ($name in Get-Order) { $it = New-Item2 $name $m; $it.Tag = $name; $it.add_Click({ param($s) if ($tools[$s.Tag].Path) { Switch-Tool $s.Tag } else { Show-Connect $s.Tag } }) }
    $m.add_DropDownOpening({
        param($s)
        foreach ($it in @($s.DropDownItems | Where-Object { $tools.Contains("$($_.Tag)") })) {
            $installed = [bool]$tools[$it.Tag].Path
            $it.Text = $it.Tag + $(if (-not $installed) { Get-Missing $it.Tag })
            $it.Checked = $installed -and ",$($settings.hidden)," -notlike "*,$($it.Tag),*"
        }
    })
    [void]$m.DropDownItems.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $w = New-Item2 (T 'm_where') $m
    foreach ($name in Get-Order) { $it = New-Item2 "$name…" $w; $it.Tag = $name; $it.add_Click({ param($s) Select-ToolPath $s.Tag }) }
    [void]$w.DropDownItems.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $it = New-Item2 (T 'where_auto') $w; $it.add_Click({ Reset-ToolPaths })
    $w.add_DropDownOpening({
        param($s)
        Find-Tools
        foreach ($it in $s.DropDownItems) {
            if ($tools.Contains("$($it.Tag)")) {
                $p = $tools[$it.Tag].Path
                $it.Text = "$($it.Tag)…" + $(if ($settings["path$($it.Tag)"] -and $p -eq $settings["path$($it.Tag)"]) { T 'where_custom' } elseif (-not $p) { T 'notfound' })
                $it.ToolTipText = $p
            } elseif ($it -is [System.Windows.Forms.ToolStripMenuItem]) { $it.Enabled = [bool]($settings.pathCodex + $settings.pathClaude + $settings.pathagy) }
        }
    })

    $m = New-Item2 (T 'm_color'); $m.DropDown.ImageScalingSize = New-Object System.Drawing.Size ($iconSize * $zoom + 4), ($iconSize * $zoom + 4)
    $o = [ordered]@{}; foreach ($id in $allowed.scheme) { $o[$id] = T "scheme_$id" }
    Add-Choices $m 'scheme' $o
    $m.add_DropDownOpening({ param($s) Set-Previews $s })

    $m = New-Item2 (T 'm_shape'); $m.DropDown.ImageScalingSize = New-Object System.Drawing.Size ($iconSize * $zoom + 4), ($iconSize * $zoom + 4)
    Add-Choices $m 'shape' ([ordered]@{ full = T 'shape_full'; classic = T 'shape_classic' })
    $m.add_DropDownOpening({ param($s) Set-Previews $s })

    $m = New-Item2 (T 'm_order'); $m.DropDown.ImageScalingSize = New-Object System.Drawing.Size ($iconSize * $zoom + 4), ($iconSize * $zoom + 4)
    [void]$m.DropDownItems.Add('-')   # 열 때 지금 보이는 도구로 채움 (빈 하위 메뉴는 화살표가 안 생김)
    $m.add_DropDownOpening({ param($s) Set-OrderChoices $s })

    $m = New-Item2 (T 'm_colors')
    foreach ($name in Get-Order) {
        $tm = New-Item2 $name $m
        $tm.Image = New-Swatch (Get-CurrentColor "fill$name"); $tm.Tag = "fill$name"
        foreach ($part in 'fill', 'empty') {
            $it = New-Item2 (T "c_$part") $tm; $it.Tag = "$part$name"
            $it.Image = New-Swatch (Get-CurrentColor "$part$name")
            $it.add_Click({ param($s) Select-BarColor $s.Tag })
        }
        $it = New-Item2 (T 'c_reset') $tm; $it.Tag = $name
        $it.add_Click({ param($s) Reset-BarColors @($s.Tag) })
    }
    [void]$m.DropDownItems.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $m.add_DropDownOpening({ param($s) Update-Swatches $s })
    $it = New-Item2 (T 'c_resetall') $m
    $it.add_Click({ Reset-BarColors @($tools.Keys) })

    $m = New-Item2 (T 'm_basis')
    foreach ($name in Get-Order) {
        $tm = New-Item2 $name $m
        Add-Choices $tm "basis$name" ([ordered]@{ '5h' = T 'basis_5h'; week = T 'basis_week'; min = T 'basis_min' })
    }

    $m = New-Item2 (T 'm_interval')
    $o = [ordered]@{}; foreach ($v in 1, 5, 15) { $o["$v"] = (T 'minutes') -f $v }
    Add-Choices $m 'interval' $o
    [void]$m.DropDownItems.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $it = New-Item2 '' $m; $it.Tag = 'interval=custom'; $it.add_Click({ param($s) Set-CustomInterval $s })
    Show-Interval $m

    $it = New-Item2 (T 'm_alert'); $it.Checked = [bool]$settings.alert
    $it.add_Click({ param($s) $settings.alert = -not $settings.alert; $s.Checked = $settings.alert; Save-Settings })

    $it = New-Item2 (T 'm_auto'); $it.Checked = Test-AutostartOn; $script:autoItem = $it
    $it.add_Click({
        param($s)
        if (Test-AutostartOn) { Remove-ItemProperty $runKey -Name AIUsageTray -ErrorAction SilentlyContinue; Remove-ItemProperty $approvedKey -Name AIUsageTray -ErrorAction SilentlyContinue }
        else {
            if ($runCmd.Length -gt 259) { [void][System.Windows.Forms.MessageBox]::Show((T 'auto_long'), 'Bars Left'); return }   # Run 값은 260자 제한: 넘으면 조용히 실패하므로 알림
            if (-not (Test-Path $runKey)) { [void](New-Item $runKey) }
            Set-ItemProperty $runKey -Name AIUsageTray -Value $runCmd
            Remove-ItemProperty $approvedKey -Name AIUsageTray -ErrorAction SilentlyContinue
        }
        $s.Checked = Test-AutostartOn
    })

    $m = New-Item2 'Language / 언어'
    Add-Choices $m 'lang' ([ordered]@{ ko = '한국어'; en = 'English' })

    $it = New-Item2 ((T 'm_folder') -f $version)
    $it.add_Click({ Start-Process explorer.exe "`"$dir`"" })
    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $it = New-Item2 (T 'quit')
    $it.add_Click({ Stop-App })
    $menu.ResumeLayout()
    Show-Lines
}

function Update-Swatches($parent) {
    foreach ($tm in @($parent.DropDownItems)) {
        foreach ($it in @($tm) + @($tm.DropDownItems)) {
            if ("$($it.Tag)" -match '^(fill|empty)') { $old = $it.Image; $it.Image = New-Swatch (Get-CurrentColor $it.Tag); if ($old) { $old.Dispose() } }
        }
    }
}

function New-Swatch([System.Drawing.Color]$c) {   # 메뉴에 붙일 색 견본
    $b = New-Object System.Drawing.Bitmap 16, 16
    $g = [System.Drawing.Graphics]::FromImage($b)
    $g.Clear([System.Drawing.Color]::Gray); $br = New-Object System.Drawing.SolidBrush $c
    $g.FillRectangle($br, 1, 1, 14, 14); $br.Dispose(); $g.Dispose()
    $b
}

function Get-CurrentColor([string]$key) {   # 지금 아이콘에 실제로 쓰이는 색
    $name = $key -replace '^(fill|empty)', ''
    $c = Get-ToolColor $name ($settings.scheme -eq 'black' -and $settings.shape -ne 'classic')
    if ($key -like 'fill*') { return $c }
    $e = Get-BarColor $key; if ($e) { return $e }
    $e = Get-EmptyColor $c $settings.scheme $settings.shape
    [System.Drawing.Color]::FromArgb(255, $e)   # 반투명·투명 색도 견본은 불투명하게
}

function Select-BarColor([string]$key) {
    $dlg = New-Object System.Windows.Forms.ColorDialog
    $dlg.FullOpen = $true; $dlg.AnyColor = $true
    $dlg.Color = Get-CurrentColor $key
    if ($settings.palette) { $dlg.CustomColors = [int[]]($settings.palette -split ',') }   # 저장해 둔 '사용자 지정 색'
    # 트레이 프로그램이 띄운 창은 다른 창 뒤에 숨기 쉬움 -> 맨 위에 고정된 보이지 않는 창을 주인으로 삼아 띄움
    $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true; ShowInTaskbar = $false; FormBorderStyle = 'None'; Opacity = 0; StartPosition = 'Manual'; Size = (New-Object System.Drawing.Size 1, 1); Location = [System.Windows.Forms.Cursor]::Position }
    $owner.Show(); $owner.Activate()
    $ok = $dlg.ShowDialog($owner) -eq 'OK'
    $owner.Dispose()
    if ($ok) { $settings[$key] = '#{0:X2}{1:X2}{2:X2}' -f $dlg.Color.R, $dlg.Color.G, $dlg.Color.B }
    $settings.palette = ($dlg.CustomColors | ForEach-Object { "$_" }) -join ','   # 취소해도 '사용자 지정 색' 칸은 저장
    $dlg.Dispose()
    Save-Settings; Update-Icon; Build-Menu
}

function Reset-BarColors([string[]]$names) {
    foreach ($n in $names) { $settings["fill$n"] = ''; $settings["empty$n"] = '' }
    Save-Settings; Update-Icon; Build-Menu
}

function Select-ToolPath([string]$name) {   # 자동으로 못 찾을 때(특이한 곳에 설치한 경우 등) 실행 파일을 직접 고름
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = (T 'where_title') -f $name; $dlg.Filter = 'exe / cmd / bat|*.exe;*.cmd;*.bat'
    if ($tools[$name].Path) { $dlg.InitialDirectory = Split-Path $tools[$name].Path }
    $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true; ShowInTaskbar = $false; FormBorderStyle = 'None'; Opacity = 0; StartPosition = 'Manual'; Size = (New-Object System.Drawing.Size 1, 1); Location = [System.Windows.Forms.Cursor]::Position }
    $owner.Show(); $owner.Activate()
    $ok = $dlg.ShowDialog($owner) -eq 'OK'
    $owner.Dispose(); $file = $dlg.FileName; $dlg.Dispose()
    if (-not $ok -or $file -notmatch '^[^"]+\.(exe|cmd|bat)$') { return }
    # 데스크톱 앱 본체(예전 설치의 claude.exe, 스토어·MSIX 앱)를 고르면 사용량 명령을 못 알아들으니 막고 안내
    if (Test-AppExe $file) { [void][System.Windows.Forms.MessageBox]::Show((T 'where_app'), 'Bars Left'); if (-not $tools[$name].Path) { Show-Connect $name }; return }
    $settings["path$name"] = $file
    $settings.hidden = (@($settings.hidden -split ',' | Where-Object { $_ -and $_ -ne $name })) -join ','   # 고른 도구는 보이게
    Save-Settings; Write-Log "$name 위치 직접 지정: $file"
    Start-Refresh @($name); Update-Icon; Show-Lines
}

function Show-Connect([string]$name) {   # 못 찾은 도구: 공식 명령으로 설치·로그인하거나 파일을 직접 고르게 도와주는 창
    $t = $tools[$name]
    $fix = [bool]$t.Path   # CLI는 찾았는데 못 읽음 -> 그 파일로 로그인 (PATH의 다른 CLI가 로그인되는 일 없게 경로를 직접 씀)
    $login = if ($fix) { "& '$([Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($t.Path))'" + ($t.Login -replace '^\S+', '') }
    $cmd = if ($fix) { $login } else { "$($t.Install)`r`n$($t.Login)" }
    $f = New-Object System.Windows.Forms.Form -Property @{ Text = 'Bars Left - ' + ((T 'conn_title') -f $name); TopMost = $true; FormBorderStyle = 'FixedDialog'; MaximizeBox = $false; MinimizeBox = $false
        StartPosition = 'CenterScreen'; AutoSize = $true; AutoSizeMode = 'GrowAndShrink'; Padding = (New-Object System.Windows.Forms.Padding 10); Font = $menu.Font }
    $p = New-Object System.Windows.Forms.FlowLayoutPanel -Property @{ FlowDirection = 'TopDown'; AutoSize = $true; WrapContents = $false }
    $dpi = $f.CreateGraphics(); $w = [int](500 * $dpi.DpiX / 96); $dpi.Dispose()   # 화면 배율에 맞춘 창 너비
    $msg = if ($fix) { ((T $(if ($errors.Contains($name) -and $errors[$name].Code -eq 'nosub') { 'conn_apikey' } else { 'conn_login' })) -f $name) + "`n`n" + (T 'conn_login_steps') } else { (T "conn_$name") + $(if ($t.AppOnly) { ' ' + (T "conn_$($name)_app") }) + "`n`n" + (T 'conn_steps') }
    $p.Controls.Add((New-Object System.Windows.Forms.Label -Property @{ Text = $msg; AutoSize = $true; MaximumSize = (New-Object System.Drawing.Size $w, 0) }))
    $p.Controls.Add((New-Object System.Windows.Forms.TextBox -Property @{ Text = $cmd; ReadOnly = $true; Multiline = $true; TabStop = $false; Width = $w; Height = [int]($w / 10); Font = (New-Object System.Drawing.Font('Consolas', 10)) }))
    $row = New-Object System.Windows.Forms.FlowLayoutPanel -Property @{ AutoSize = $true; WrapContents = $false }
    $status = New-Object System.Windows.Forms.Label -Property @{ AutoSize = $true; MaximumSize = (New-Object System.Drawing.Size $w, 0); ForeColor = [System.Drawing.Color]::DarkBlue }
    foreach ($b in $(if ($fix) { 'login', 'copy', 'retry', 'pick', 'close' } else { 'install', 'copy', 'find', 'pick', 'close' })) {
        $btn = New-Object System.Windows.Forms.Button -Property @{ Text = (T "b_$b"); Tag = $b; AutoSize = $true }
        $btn.add_Click({
            param($s)
            switch ($s.Tag) {
                'install' {
                    # 보이는 PowerShell 창에서 공식 설치 명령 -> 새 PATH 읽기 -> 로그인. 사용자가 눌렀을 때만, 진행 상황이 다 보이게
                    # 설치 스크립트는 실패하면 exit 해서 창이 닫히므로 따로 띄운 PowerShell에서 실행 (오류 메시지가 창에 남게)
                    $fail = (T 'conn_failed') -replace "'", "''"
                    $run = "powershell -NoProfile -ExecutionPolicy Bypass -Command `"$($t.Install)`"; if (`$LASTEXITCODE) { Write-Host '$fail' -ForegroundColor Yellow } else { `$env:Path = [Environment]::GetEnvironmentVariable('Path', 'User') + ';' + [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + `$env:Path; $($t.Login) }"
                    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($run))
                    try {
                        Start-Process powershell.exe -ArgumentList '-NoExit', '-NoProfile', '-EncodedCommand', $enc -ErrorAction Stop
                        $s.Enabled = $false; Write-Log "$name 설치 창 열기"; $status.Text = T 'conn_started'
                    } catch { Write-Log "$name 설치 창 실패: $_"; $status.Text = T 'conn_launchfail' }
                }
                'login' {
                    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($login))
                    try {
                        Start-Process powershell.exe -ArgumentList '-NoExit', '-NoProfile', '-EncodedCommand', $enc -ErrorAction Stop
                        Write-Log "$name 로그인 창 열기"; $status.Text = T 'conn_login_started'
                    } catch { Write-Log "$name 로그인 창 실패: $_"; $status.Text = T 'conn_launchfail' }
                }
                'retry' {
                    if ($jobs.Contains($name)) { $again[$name] = $true } else { Start-Refresh @($name) }   # 로그인 전에 시작한 읽기는 결과를 버리고 다시 읽음
                    Show-Lines
                    $status.Text = if ($errors.Contains($name) -and $errors[$name].Code -eq 'busy') { Get-ErrorText $name } else { T 'conn_retry' }
                }
                'copy' { try { [System.Windows.Forms.Clipboard]::SetText($cmd); $status.Text = T 'conn_copied' } catch { $status.Text = T 'conn_copyfail' } }   # 다른 프로그램이 클립보드를 잡고 있으면 실패
                'find' {
                    Find-Tools
                    if ($tools[$name].Path) {
                        $settings.hidden = (@($settings.hidden -split ',' | Where-Object { $_ -and $_ -ne $name })) -join ','
                        $errors.Remove($name); Save-Settings; Write-Log "$name 다시 찾기: 찾음"
                        Start-Refresh @($name); Update-Icon; Show-Lines; $status.Text = T 'conn_found'
                    } else { $status.Text = T 'conn_notyet' }
                }
                'pick' { $f.Tag = 'pick'; $f.Close() }
                'close' { $f.Close() }
            }
        })
        $row.Controls.Add($btn)
    }
    $p.Controls.Add($row); $p.Controls.Add($status); $f.Controls.Add($p)
    [void]$f.ShowDialog()
    $pick = $f.Tag -eq 'pick'; $f.Dispose()
    if ($pick) { Select-ToolPath $name }
}

function Reset-ToolPaths {
    foreach ($n in $tools.Keys) { $settings["path$n"] = '' }
    Save-Settings; Start-Refresh; Update-Icon; Show-Lines
}

function Switch-Tool([string]$name) {
    $h = @($settings.hidden -split ',' | Where-Object { $_ })
    $settings.hidden = if ($name -in $h) { ($h | Where-Object { $_ -ne $name }) -join ',' } else { (@($h) + $name) -join ',' }
    Save-Settings
    Update-Icon
    Start-Refresh @($name)
}

function Stop-App {
    $tray.Visible = $false
    foreach ($id in @($pids.Values)) { & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $id 2>&1 | Out-Null }   # 읽는 중이던 CLI가 남지 않게
    Write-Log 'quit'
    $tray.Dispose()
    [Environment]::Exit(0)
}

# ---------- 갱신 ----------
function Test-Alert([string]$name) {
    if ($name -notin @(Get-Shown)) { return }   # 읽는 도중에 숨긴 도구
    $v = Get-IconValue $name
    if ($null -eq $v -or $v -ge 20) { $alerted.Remove($name); return }
    if ($alerted.Contains($name) -or -not $settings.alert) { return }
    $alerted[$name] = $true
    Show-Note ((T 'alert_title') -f $name, $v) (@($results[$name] | ForEach-Object { (Format-Usage $name $_) -replace "^$name\s+", '' -replace '\s{2,}', ' ' }) -join "`n") 'Warning'
}

# 윈도우 알림. 트레이 풍선(ShowBalloonTip)은 제목 줄에 앱 이름 대신 "Microsoft.Explorer.Notification.{…}"이 떠서
# 앱 ID를 등록하고(HKCU\Software\Classes\AppUserModelId\BarsLeft: 이름·아이콘) 그걸로 보냄. 안 되면 예전 풍선으로
function Show-Note([string]$title, [string]$text, [string]$kind) {
    try {
        if (-not $script:noteReady) {
            $png = Join-Path $dir 'icon.png'
            $small = New-IconBitmap $settings.scheme $settings.shape
            $big = New-Object System.Drawing.Bitmap ($iconSize * 4), ($iconSize * 4)
            $g = [System.Drawing.Graphics]::FromImage($big); $g.InterpolationMode = 'NearestNeighbor'; $g.PixelOffsetMode = 'Half'
            $g.DrawImage($small, 0, 0, $big.Width, $big.Height); $g.Dispose(); $small.Dispose()
            $big.Save($png, [System.Drawing.Imaging.ImageFormat]::Png); $big.Dispose()
            $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Software\Classes\AppUserModelId\BarsLeft')
            $k.SetValue('DisplayName', 'Bars Left'); $k.SetValue('IconUri', $png); $k.Close()
            [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
            [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom, ContentType = WindowsRuntime]
            $script:noteReady = $true
        }
        $x = New-Object Windows.Data.Xml.Dom.XmlDocument
        $x.LoadXml('<toast><visual><binding template="ToastGeneric"><text>' + [Security.SecurityElement]::Escape($title) + '</text><text>' + [Security.SecurityElement]::Escape($text) + '</text></binding></visual></toast>')
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('BarsLeft').Show((New-Object Windows.UI.Notifications.ToastNotification $x))
    } catch { Write-Log "윈도우 알림 실패, 풍선으로 대신: $($_.Exception.Message)"; $tray.ShowBalloonTip(10000, $title, $text, $kind) }
}

function Start-Refresh([string[]]$only, [switch]$Auto) {
    if (-not $only) { $script:lastRefresh = [datetime]::UtcNow }   # 한 도구만 다시 읽을 때는 전체 갱신 일정을 밀지 않음
    Find-Tools; Update-Icon
    foreach ($name in @(Get-Shown)) {
        if (($only -and $name -notin $only) -or $jobs.Contains($name)) { continue }
        # 3번 연속 실패한 도구(로그인 안 됨 등)는 자동 갱신 때 30분에 한 번만 시도. 메뉴를 열면 바로 시도
        $e = $errors[$name]
        # 요청이 너무 잦다고 거절당한 도구는 메뉴를 열어도 30분 쉼 (계속 두드리면 더 오래 막힐 수 있음)
        if ($e -and (($Auto -and $e.Fails -ge 3) -or $e.Code -eq 'busy') -and ([datetime]::UtcNow - $e.Time).TotalMinutes -lt 30) { continue }
        $ps = [powershell]::Create(); $ps.RunspacePool = $pool
        [void]$ps.AddScript($jobScript).AddArgument($tools[$name].Get).AddArgument($tools[$name].Path).AddArgument($pids).AddArgument($hooksOff)
        $jobs[$name] = @{ PS = $ps; Handle = $ps.BeginInvoke(); Path = $tools[$name].Path }
    }
    if ($jobs.Count) { $poll.Start() }
}

# 진행 중인 작업이 있을 때만 0.3초마다 확인
$poll = New-Object System.Windows.Forms.Timer
$poll.Interval = 300
$poll.add_Tick({
    $changed = $false; $stale = @()
    foreach ($name in @($jobs.Keys)) {
        $j = $jobs[$name]
        if (-not $j.Handle.IsCompleted) { continue }
        $changed = $true
        try { $out = @($j.PS.EndInvoke($j.Handle)) } catch { $out = @([pscustomobject]@{ Error = 'fail'; Detail = "$($_.Exception.InnerException.Message)" }) }
        $j.PS.Dispose(); $jobs.Remove($name)
        if ($j.Path -ne $tools[$name].Path -or $again.Contains($name)) { $again.Remove($name); $stale += $name; continue }   # 읽는 도중에 실행 파일이 바뀌었거나 "다시 읽기"를 누름 -> 버리고 다시 읽음
        $err = @($out | Where-Object { $_.Error }) | Select-Object -First 1
        if (-not $out.Count) { $err = [pscustomobject]@{ Error = 'nodata'; Detail = '' } }
        if ($err) {
            # 실패해도 마지막 정상값은 그대로 둠. 일시적 실패(시간 초과 등)는 1분 뒤 한 번만 다시 시도
            $prev = $errors[$name]
            $errors[$name] = @{ Code = $err.Error; Retry = ($err.Error -in 'timeout', 'fail', 'net') -and -not $prev; Fails = 1 + $(if ($prev) { $prev.Fails } else { 0 }); Time = [datetime]::UtcNow }
            Write-Log "$name $($err.Error): $($err.Detail)"
            if ($err.Error -eq 'login' -and $settings.alert -and -not $loginNoted.Contains($name) -and $name -in @(Get-Shown)) { $loginNoted[$name] = $true; Show-Note ((T 'note_login') -f $name) ((T 'note_login_text') -f $name) 'Warning' }
        } else {
            $results[$name] = $out; $errors.Remove($name); $loginNoted.Remove($name); $okTime[$name] = Get-Date
            Test-Alert $name
        }
    }
    if ($stale) { Start-Refresh $stale }
    if (-not $jobs.Count) { $poll.Stop(); $script:updated = Get-Date }
    if ($changed) { Update-Icon; if ($menu.Visible) { Show-Lines } }   # 닫힌 메뉴는 열 때(Opening) 새로 만듦
    # 상주 앱이라 새로고침이 끝나면 다 쓴 메모리를 정리하고 윈도우에 돌려줌 (CLI 출력 처리로 한 번에 수십 MB가 쌓임)
    if (-not $jobs.Count -and -not $menu.Visible) { [GC]::Collect(); [GC]::WaitForPendingFinalizers(); [GC]::Collect(); [void][UsageTray.Native]::SetProcessWorkingSetSize([Diagnostics.Process]::GetCurrentProcess().Handle, [IntPtr](-1), [IntPtr](-1)) }
})

# 1분마다: 갱신할 때가 됐는지 확인 (절전에서 깨어난 뒤, 리셋 시각이 지난 뒤도 여기서 잡힘)
$clock = New-Object System.Windows.Forms.Timer
$clock.Interval = 60 * 1000
$clock.add_Tick({
    $theme = Test-LightTheme
    if ($theme -ne $script:light) { $script:light = $theme; Update-Icon }
    if ($cardsOn -and $menu.Visible) { $menu.Invalidate() }   # 열어 둔 카드의 남은 시간
    if ($jobs.Count) { return }
    $now = Get-Date
    # 자리를 비우면 덜 자주 읽음 (CLI 실행은 CPU·메모리를 꽤 씀): 15분 넘게 -> 최소 15분, 1시간 넘게 -> 1시간. 돌아오면 원래 간격으로
    $idle = [UsageTray.Native]::IdleMs()
    $minutes = if ($idle -gt 60 * 60 * 1000) { 60 } elseif ($idle -gt 15 * 60 * 1000) { [math]::Max(15, $settings.interval) } else { $settings.interval }
    $due = $lastRefresh.AddMinutes($minutes) -le [datetime]::UtcNow
    $shown = @(Get-Shown)
    if (-not $due) { $due = [bool](@($shown | ForEach-Object { $results[$_] }) | Where-Object { $_.Reset -is [datetime] -and $_.Reset -lt $now -and $_.Reset.ToUniversalTime() -gt $lastRefresh }) }
    $retry = @($errors.Keys | Where-Object { $errors[$_].Retry -or ($errors[$_].Code -eq 'busy' -and $_ -in $shown -and ([datetime]::UtcNow - $errors[$_].Time).TotalMinutes -ge 30) })
    if (-not $due -and -not $retry) { return }
    if (Get-Process LogonUI -ErrorAction SilentlyContinue | Where-Object SessionId -eq $mySession) { return }   # 잠금 화면 동안은 안 읽음 (풀리면 다음 1분 안에 갱신)
    foreach ($r in $retry) { $errors[$r].Retry = $false }
    if ($due) { Start-Refresh -Auto } else { Start-Refresh $retry }
})

$tray = New-Object System.Windows.Forms.NotifyIcon
$tray.ContextMenuStrip = $menu
Find-Tools
Build-Menu
Update-Icon
$tray.Visible = $true
if ((Get-Autostart) -and (Get-Autostart) -ne $runCmd) { Set-ItemProperty $runKey -Name AIUsageTray -Value $runCmd }   # 폴더를 옮겼으면 자동 시작 경로도 고침
if ($settings.firstRun) { Show-Note (T 'first_title') (T 'first_text') 'Info'; $settings.firstRun = $false; Save-Settings }
Start-Refresh
$clock.Start()
$menu.add_ItemClicked({
    param($s, $e)
    if ($e.ClickedItem.Text -match '^(\S+)\s') {
        $n = $matches[1]
        if ($tools.Contains($n) -and -not $tools[$n].Path -and $e.ClickedItem.Text -like "*$((Get-Missing $n).Trim(' ()'))") { $menu.Close(); Show-Connect $n }
        # 로그인 풀림·API 키·직접 고른 파일 문제 줄을 누르면 로그인 도와주는 창
        elseif ($tools.Contains($n) -and $errors.Contains($n) -and (Get-ErrorCode $n) -in 'login', 'nosub', 'custom' -and $e.ClickedItem.Text -like "*$(T "err_$(Get-ErrorCode $n)")*") { $menu.Close(); Show-Connect $n }
    }
})
$menu.add_Opening({ if (-not $keepPlace) { $script:menuAt = [System.Windows.Forms.Cursor]::Position }; $script:keepPlace = $false; if (([datetime]::UtcNow - $lastRefresh).TotalSeconds -gt 60) { Start-Refresh }; $autoItem.Checked = Test-AutostartOn; Show-Lines })
$menu.add_Opened({ Set-MenuPlace; Start-Shine })
$tray.add_MouseUp({
    param($s, $e)
    # 왼쪽 클릭에도 오른쪽 클릭과 같은 메뉴를 띄움
    if ($e.Button -eq 'Left') {
        Open-Menu
    }
})

[System.Windows.Forms.Application]::Run()
