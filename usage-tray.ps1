# Bars Left (AI 사용량 트레이 / AI usage tray)
# Copyright (c) 2026 mattewbel. PolyForm Noncommercial 1.0.0: 비상업적 용도로만 (LICENSE 파일 참고)
# 트레이 아이콘을 클릭하면 Claude Code / Codex / agy 남은 사용량을 보여줍니다. 데이터는 이 PC의 CLI에서만 읽고 어디에도 보내지 않습니다.
# 실행: Start-BarsLeft.cmd (창 없이 트레이에만 뜸). 검사: powershell -File usage-tray.ps1 -SelfTest
param([switch]$SelfTest)
$version = '1.0.5'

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

function Start-Cli([string]$exe, [string]$arguments) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    if ($exe -match '\.(cmd|bat)$') { $psi.FileName = $env:ComSpec; $psi.Arguments = "/d /s /c `"`"$exe`" $arguments`"" }
    else { $psi.FileName = $exe; $psi.Arguments = $arguments }
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.WorkingDirectory = $env:TEMP
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8; $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    [Diagnostics.Process]::Start($psi)
}

function Stop-Cli($p) {
    try { $p.StandardInput.Close() } catch {}
    try { if (-not $p.WaitForExit(3000)) { & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $p.Id 2>&1 | Out-Null } } catch {}
    $p.Dispose()
}

# 끝날 때까지 기다리되 $seconds 넘으면 프로세스 트리째 종료
function Read-Cli([string]$exe, [string]$arguments, [int]$seconds, $pids, [string]$tool) {
    $p = Start-Cli $exe $arguments; $pids[$tool] = $p.Id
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
$allowed = [ordered]@{
    lang = 'ko', 'en'; scheme = 'tint', 'luma', 'gray', 'comp', 'light', 'black', 'alpha'; shape = 'full', 'classic'
    basisCodex = '5h', 'week', 'min'; basisClaude = '5h', 'week', 'min'; basisagy = '5h', 'week', 'min'; interval = 1..60   # 메뉴의 1/5/15분 + 직접 입력. 1시간 넘게 안 읽으면 아이콘·20% 알림이 너무 늦어짐
}
$settings = [ordered]@{
    lang = $(if ((Get-UICulture).TwoLetterISOLanguageName -eq 'ko') { 'ko' } else { 'en' })
    scheme = 'tint'; shape = 'full'; basisCodex = '5h'; basisClaude = '5h'; basisagy = '5h'; interval = 5; alert = $true; hidden = ''; order = 'Codex,Claude,agy'; firstRun = $true
    # 막대 색 (비어 있으면 기본 디자인). palette: 색 선택 창의 '사용자 지정 색' 16칸
    fillCodex = ''; fillClaude = ''; fillagy = ''; emptyCodex = ''; emptyClaude = ''; emptyagy = ''; palette = ''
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
        m_interval = '새로고침 간격'; minutes = '{0}분'; iv_custom = '직접 입력'; iv_prompt = '새로고침 간격 (분, 1~60)'; m_alert = '20% 아래로 떨어지면 알림'; m_auto = '윈도우 시작 시 실행'; auto_long = '프로그램 폴더 경로가 너무 길어서 자동 시작을 켤 수 없어요. 폴더를 더 짧은 곳(예: 문서\BarsLeft)으로 옮긴 뒤 다시 켜 주세요.'
        m_order = '막대 순서 (위에서 아래로)'; order_one = '보이는 도구가 하나뿐이에요'
        m_colors = '막대 색'; c_fill = '채운 칸 색…'; c_empty = '빈 칸 색…'; c_reset = '기본값으로'; c_resetall = '모든 막대 색 기본값으로'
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
        m_interval = 'Refresh every'; minutes = '{0} min'; iv_custom = 'Custom'; iv_prompt = 'Refresh every (minutes, 1-60)'; m_alert = 'Notify when below 20%'; m_auto = 'Start with Windows'; auto_long = 'The app folder path is too long for Windows autostart. Move the folder somewhere shorter (for example Documents\BarsLeft) and try again.'
        m_order = 'Bar order (top to bottom)'; order_one = 'Only one tool is shown'
        m_colors = 'Bar colors'; c_fill = 'Filled cell color…'; c_empty = 'Empty cell color…'; c_reset = 'Reset to default'; c_resetall = 'Reset all bar colors'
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
    $settings.lang = 'en'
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
Add-Type -Name Native -Namespace UsageTray -MemberDefinition '[DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr h); [DllImport("kernel32.dll")] public static extern bool SetProcessWorkingSetSize(IntPtr h, IntPtr min, IntPtr max); [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i); [StructLayout(LayoutKind.Sequential)] public struct LASTINPUTINFO { public uint cbSize; public uint dwTime; } [DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LASTINPUTINFO p); [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; } [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string c, string w); [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r); public static uint IdleMs() { var p = new LASTINPUTINFO(); p.cbSize = 8; GetLastInputInfo(ref p); return (uint)Environment.TickCount - p.dwTime; }'

$dir = Join-Path $env:APPDATA 'AIUsageTray'
[void](New-Item -ItemType Directory -Force $dir)
$settingsFile = Join-Path $dir 'settings.json'; $logFile = Join-Path $dir 'log.txt'; $hooksOff = Join-Path $dir 'claude-no-hooks.json'
try {
    $saved = Get-Content $settingsFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
    foreach ($p in $saved.PSObject.Properties) {
        if (-not $settings.Contains($p.Name)) { continue }
        if ($allowed.Contains($p.Name) -and $p.Value -notin $allowed[$p.Name]) { continue }   # 손상되거나 모르는 값은 기본값 유지
        if ($p.Name -match '^(fill|empty)' -and "$($p.Value)" -notmatch '^(#[0-9A-Fa-f]{6})?$') { continue }
        if ($p.Name -eq 'interval' -and "$($p.Value)" -notmatch '^\d+$') { continue }
        if ($p.Name -eq 'order' -and "$($p.Value)" -notmatch '^[A-Za-z,]*$') { continue }
        if ($p.Name -eq 'palette' -and "$($p.Value)" -notmatch '^[0-9,]*$') { continue }
        if ($p.Name -match '^path' -and "$($p.Value)" -notmatch '^([^"]+\.(exe|cmd|bat))?$') { continue }
        $settings[$p.Name] = $p.Value
    }
    $settings.interval = [int]$settings.interval
    if ($saved.basis -eq 'min') { foreach ($n in 'Codex', 'Claude', 'agy') { $settings["basis$n"] = 'min' } }   # 예전 전체 기준 설정 옮김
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
    $head = if ($jobs.Count) { T 'loading' } elseif ($updated) { (T 'asof') -f $updated.ToString('HH:mm') } else { '' }
    $want = @("$(T 'title')   $head")   # '-' 는 구분선
    $shown = @(Get-Shown)
    if (-not $shown.Count) {
        $want += '-'
        if (@($tools.Values | Where-Object { $_.Path }).Count) { $want += T 'allhidden' }
        else { foreach ($n in Get-Order) { $want += $n.PadRight(8) + (Get-Missing $n).Trim(' ()') } }   # 누르면 그 도구의 연결 창 (ItemClicked)
    }
    foreach ($name in $shown) {
        $want += '-'
        if ($results.Contains($name)) { $want += @($results[$name] | ForEach-Object { Format-Usage $name $_ }) }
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
    $menu.ResumeLayout()
    if ($menu.Visible) { Set-MenuPlace }   # 열린 메뉴는 내용이 바뀌어도 크기를 다시 안 잡아서 잘림
}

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
$menu.add_Opening({ $script:menuAt = [System.Windows.Forms.Cursor]::Position; if (([datetime]::UtcNow - $lastRefresh).TotalSeconds -gt 60) { Start-Refresh }; $autoItem.Checked = Test-AutostartOn; Show-Lines })
$menu.add_Opened({ Set-MenuPlace })
$tray.add_MouseUp({
    param($s, $e)
    # 왼쪽 클릭에도 오른쪽 클릭과 같은 메뉴를 띄움
    if ($e.Button -eq 'Left') {
        $tray.GetType().GetMethod('ShowContextMenu', [Reflection.BindingFlags]'Instance,NonPublic').Invoke($tray, $null)
    }
})

[System.Windows.Forms.Application]::Run()
