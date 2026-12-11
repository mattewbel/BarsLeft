# Bars Left — AI 사용량 트레이

Claude Code · Codex · Antigravity(agy)의 **남은 사용량**을 윈도우 작업 표시줄 아이콘 하나로 보여주는 작은 프로그램입니다.

- 아이콘의 가로 막대 한 줄이 도구 하나입니다. 기본은 위에서부터 **Codex(흰색) · Claude(주황) · agy(파랑)** 순서이고, 순서와 색은 메뉴에서 바꿀 수 있습니다.
- 한 줄은 5칸이고, 한 칸이 20%입니다. 덜 찬 칸은 남은 만큼 아래에서부터 채워집니다.
- **이 앱만의 특징: 지금 줄어들고 있는 칸만 더 넓게 그립니다.** 트레이 아이콘은 한 변이 16~48px밖에 안 되어서 칸 5개가 다 비슷해 보이는데, 지금 쓰고 있는 칸만 다른 칸보다 약 1.3배 넓어서 "몇 번째 칸(몇 %대)까지 왔는지"가 한눈에 들어옵니다. 화면 배율 125%(아이콘 20px)에서는 칸 폭이 3·3·4·3·3px로 딱 1px 차이이고, 다른 배율에서도 같은 비율이 되도록 맞춥니다. 아이콘 크기는 그대로입니다. (기본 모양 "꽉 채움"에서 적용)
- 아이콘을 클릭하면 정확한 숫자와 리셋 시각이 나옵니다. 마우스를 올리기만 해도 요약이 나옵니다.
- 설치되어 있지 않은 도구는 자동으로 빠집니다.
- **모든 것이 이 PC 안에서 처리됩니다.** 이 프로그램은 인터넷으로 아무것도 보내지 않고, 설정과 기록도 이 PC에만 저장합니다. (자세한 내용은 아래 "개인정보")

## 필요한 것

- Windows 10 / 11. 윈도우에 기본으로 들어 있는 PowerShell 5.1을 쓰므로 따로 설치할 것은 없습니다.
- 아래 CLI 중 하나 이상이 설치되어 있고 로그인되어 있어야 합니다.
  - `claude` (Claude Code): **구독(Pro/Max) 로그인**일 때만 사용량 정보가 있습니다. API 키로 쓰는 경우에는 표시되지 않습니다.
  - `codex` (OpenAI Codex CLI): ChatGPT 계정 로그인일 때 그 계정의 사용 한도를 보여줍니다.
  - `agy` (Google Antigravity CLI, `agy usage` 명령이 있는 v1.5.22 이상): Gemini API 키로 로그인한 경우에는 표시되지 않습니다.

## 설치

1. zip 파일을 받습니다.
2. 압축을 풀기 **전에** zip 파일을 오른쪽 클릭하고 **속성**으로 들어가, 아래쪽 **차단 해제**에 체크한 뒤 **확인**을 누릅니다. 이렇게 하면 실행할 때마다 보안 경고가 뜨지 않습니다.
3. 계속 둘 폴더에 압축을 풉니다. 예: `문서\BarsLeft`.
   - **다운로드 폴더에서 바로 실행하지 마세요.** 나중에 다운로드 폴더를 정리하면 자동 시작이 조용히 멈춥니다.
   - 윈도우 기본 "압축 풀기"를 쓰면 `BarsLeft-v1.0.0\BarsLeft\` 처럼 폴더가 한 겹 더 생길 수 있습니다. 안쪽 `BarsLeft` 폴더를 원하는 곳으로 옮기면 됩니다.
   - 나중에 폴더를 옮겨도 됩니다. 옮긴 뒤 한 번 다시 실행하면 자동 시작 경로도 따라 바뀝니다.
4. **`Start-BarsLeft.cmd`** 를 더블클릭합니다. 창은 뜨지 않고 작업 표시줄 오른쪽에 아이콘만 생깁니다.
   - 파란색 **"Windows의 PC 보호"** 창이 뜨면 2번(차단 해제)을 빠뜨린 것입니다. **추가 정보 → 실행** 을 누르거나, 2번을 한 뒤 다시 실행하세요.
5. 컴퓨터를 켤 때 자동으로 실행하려면 아이콘을 클릭한 뒤 **윈도우 시작 시 실행**에 체크합니다.

> 아이콘이 안 보이면 작업 표시줄 오른쪽 **^** 안에 숨어 있습니다. 끌어서 밖으로 꺼내거나, **설정 > 개인 설정 > 작업 표시줄 > 기타 시스템 트레이 아이콘** 에서 **Windows PowerShell** 을 켜세요.

## 메뉴

| 항목 | 설명 |
|---|---|
| 지금 새로고침 | 바로 다시 읽습니다. (메뉴를 열 때도 마지막으로 읽은 지 1분이 지났으면 자동으로 다시 읽습니다.) |
| 표시할 도구 | 아이콘과 메뉴에 보여줄 도구를 고릅니다. 끈 도구는 다음 새로고침부터 읽지 않습니다. |
| 빈 칸 색 | 다 쓴 칸의 색입니다. 같은 색 흐리게(기본) / 밝기 맞춤 / 회색 / 보색 / 밝게 / 검정(빈 칸 숨김) / 반투명 중에서 고릅니다. 같은 색·밝기 맞춤·회색은 작업 표시줄 테마를 따라가서, 밝은 테마에서는 연한 색으로 바뀝니다. 검정을 고르면 아이콘 뒤에 검은 판이 깔립니다. |
| 아이콘 모양 | 꽉 채움(기본. 지금 칸을 넓게 강조하고, 크기에 따라 가장자리에 0~2px 여백) 또는 클래식(칸 크기가 모두 같고 투명 여백) |
| 막대 순서 | 위에서 아래로 막대 순서를 고릅니다. 고른 순서는 아이콘, 마우스 올렸을 때 요약, 메뉴의 사용량 줄과 도구별 하위 메뉴에 모두 적용됩니다. 숨긴 도구는 맨 뒤에 둡니다. |
| 막대 색 | 도구마다 채운 칸 색과 빈 칸 색을 직접 고릅니다. 색 선택 창의 "사용자 지정 색"에 넣어 둔 색은 저장되어 다음에도 남습니다. "기본값으로"로 원래 색으로 되돌립니다. |
| 아이콘에 표시할 한도 | 도구마다 따로 고릅니다. 5시간 한도(기본, 없으면 주간) / 주간 한도 / 가장 적게 남은 한도(모델별 한도 포함) |
| 새로고침 간격 | 1분 / 5분(기본) / 15분. 15분 넘게 자리를 비우면 자동으로 15분 간격이 되고, 잠금 화면에서는 읽지 않습니다. |
| 20% 아래로 떨어지면 알림 | 남은 양이 20% 아래로 내려가면 윈도우 알림을 한 번 띄웁니다. |
| 윈도우 시작 시 실행 | 로그인할 때 자동으로 실행합니다. 프로그램 폴더 경로가 너무 길면 켜지지 않고 안내가 뜹니다. |
| Language / 언어 | 한국어 / English |
| 설정·로그 폴더 열기 | `%APPDATA%\AIUsageTray`. 설정(`settings.json`)과 오류 기록(`log.txt`)이 들어 있습니다. |

## 개인정보

- **이 프로그램은 외부로 아무것도 보내지 않습니다.** 인터넷 통신 코드가 아예 없고, 사용 통계 수집이나 업데이트 확인도 하지 않습니다.
- 설정(`settings.json`)과 오류 기록(`log.txt`)은 이 PC의 `%APPDATA%\AIUsageTray` 폴더에만 저장됩니다. (회사 PC처럼 이 폴더를 회사 서버로 옮겨 두는 설정이 있으면 그곳에 저장됩니다.)
- 이 프로그램은 이 PC에 설치된 CLI(`claude -p /usage`, `codex app-server`, `agy usage`)를 실행해서 그 출력을 읽기만 합니다. 남은 사용량 숫자는 그 CLI가 평소처럼 자기 서비스(Anthropic·OpenAI·Google)에서 받아 옵니다. CLI를 직접 쓸 때와 같은 통신이고, 이 프로그램이 따로 보태는 것은 없습니다.
- 로그인 정보나 키가 들어 있는 파일은 읽지 않습니다.
- 트레이는 각 CLI의 **사용량 조회 명령만** 실행하고, AI에게 질문(모델 호출)을 보내지 않습니다.
- 사용 중인 Claude Code 훅(hook)은 사용량을 읽을 때 실행되지 않도록 꺼 둡니다. (회사가 관리 정책으로 강제한 훅은 끌 수 없습니다.)
- `log.txt` 에는 실행·종료 시각과 오류 내용만 남고, 메일 주소·윈도우 사용자 폴더 이름·키처럼 보이는 문자열은 가려집니다. 그래도 제보할 때는 한 번 열어 보고 보내 주세요.

## 문제 해결

- **"사용량을 못 읽었어요"**: 해당 CLI를 터미널에서 직접 실행해서 로그인되어 있는지 확인하세요. CLI가 업데이트되어 출력 형식이 바뀐 경우라면 이 프로그램도 업데이트가 필요합니다. `log.txt` 를 첨부해 제보해 주세요.
- **"응답이 없어요" / "인터넷 연결을 확인해 주세요"**: 네트워크가 끊겼거나 CLI가 멈춘 경우입니다. 1분 뒤 자동으로 한 번 더 시도하고, 그동안 마지막으로 읽은 값을 그대로 보여줍니다.
- **마우스를 올렸을 때 숫자 뒤에 `!`**: 이번에 읽지 못해서 이전 값을 보여주고 있다는 뜻입니다. 메뉴를 열면 이유와 몇 시 값인지 나옵니다.
- **설치했는데 "(설치 안 됨)"으로 나옴**: 메뉴의 **지금 새로고침** 을 누르세요. 그래도 안 되면 터미널에서 `claude` / `codex` / `agy` 가 실행되는지 확인하세요.
- **백신 경고**: 창 없이 실행하려고 `conhost.exe --headless` 를 씁니다. 일부 보안 프로그램이 이를 의심스럽게 볼 수 있습니다. 스크립트(`usage-tray.ps1`)는 그대로 열어서 내용을 확인할 수 있습니다.
- **배율(DPI)을 바꾼 뒤 아이콘이 흐림**: 프로그램을 종료하고 다시 실행하세요.

## 내 입맛대로 고치기

프로그램 전체가 `usage-tray.ps1` 파일 하나(텍스트)라서 메모장으로 열어 볼 수 있고, Codex·Claude Code 같은 AI 코딩 도구에게 고쳐 달라고 하기 쉽습니다.

1. 압축을 푼 폴더에서 AI 도구를 실행합니다. 예: 폴더 주소창에 `cmd` 를 입력하고 `codex` 또는 `claude` 를 실행합니다.
2. 원하는 것을 말로 설명합니다. 처음에는 이렇게 요청하면 좋습니다: **"이 폴더의 AGENTS.md를 먼저 읽고, ○○를 바꿔 줘. 고친 뒤에는 자체 검사를 실행해 줘."** 예: "막대를 4칸으로 바꿔 줘", "빈 칸 색에 보라색 옵션을 추가해 줘".
3. 폴더에 있는 `AGENTS.md` (`CLAUDE.md`, `GEMINI.md`)는 AI 도구가 자동으로 읽는 안내서입니다. 파일 구조와 꼭 지켜야 할 규칙(특히 **UTF-8 BOM으로 저장**)이 적혀 있어서 AI가 프로그램을 망가뜨리지 않게 도와줍니다.
4. 고친 뒤에는 메뉴의 **종료** 를 누르고 `Start-BarsLeft.cmd` 를 다시 실행하세요.

> 고친 버전을 다시 배포할 때: Codex 사용량은 `codex app-server` 로 읽는데, OpenAI는 이 방식을 **상업용·호스팅 서비스에는 허용하지 않습니다**. 개인용·무료 오픈소스로만 배포하세요.

## 삭제

1. 메뉴에서 **윈도우 시작 시 실행** 체크를 끕니다. (작업 관리자에서 꺼 두었다면 체크가 비어 보입니다. 그때는 한 번 체크했다가 다시 끄세요.)
2. 메뉴의 **설정·로그 폴더 열기** 를 눌러 설정 폴더를 열어 둡니다.
3. **종료** 를 누릅니다.
4. 열어 둔 설정 폴더(`%APPDATA%\AIUsageTray`)와 프로그램 폴더를 지웁니다.

**라이선스: MIT** (`LICENSE` 파일). 누구나 자유롭게 고치고, 다시 배포하고, 다른 곳에 써도 됩니다. 원래 저작권 문구(`Copyright (c) 2026 mattewbel`)와 라이선스 문구만 남겨 주세요. 프로그램은 있는 그대로 제공되며, 사용으로 생긴 문제에 만든 사람은 책임지지 않습니다.

이 프로그램은 개인이 만든 것으로, Anthropic · OpenAI · Google과 관련이 없습니다. Claude, Codex, Antigravity는 각 회사의 상표입니다.

---

# Bars Left (English)

A tiny Windows tray icon that shows the **remaining usage** of Claude Code, OpenAI Codex and Google Antigravity (agy).

- One horizontal bar per tool. By default, from top to bottom: **Codex (white), Claude (orange), agy (blue)**. Order and colors can be changed in the menu.
- Each bar has 5 cells, and each cell is 20%. A partly used cell fills from the bottom.
- **What makes it different: only the cell that is draining right now is drawn wider.** A tray icon is only 16-48px, so five cells look alike; the active cell is about 1.3 times as wide as the others, so you see at a glance which 20% step you are in. At 125% display scaling (20px icon) the cells are 3-3-4-3-3px, exactly 1px apart, and other scales keep the same proportion. The icon stays the same size. (Default "Filled" style.)
- Click the icon for exact numbers and reset times. Hover over it for a quick summary.
- Tools that are not installed are hidden automatically.
- **Everything stays on this PC.** The app sends nothing over the internet, and its settings and log are stored only on this PC (see Privacy below).

**Requirements:**
- Windows 10/11 with the built-in PowerShell 5.1.
- At least one of `claude`, `codex` or `agy` (v1.5.22+), logged in. Claude needs a subscription (Pro/Max) login and agy a Google account login; API-key logins have no usage limits to show. Codex shows your ChatGPT plan limits.

**Install:**
1. Right-click the zip, open **Properties**, tick **Unblock**, and unzip it to a permanent folder (not Downloads: cleaning that folder later would silently break autostart).
2. Double-click **`Start-BarsLeft.cmd`**. No window opens; only the tray icon appears. If a blue "Windows protected your PC" box appears, click **More info → Run anyway** (or do the Unblock step).
3. In the menu, tick **Start with Windows**.

If you can't see the icon, look inside **^** on the taskbar, or go to Settings > Personalization > Taskbar > Other system tray icons and turn on **Windows PowerShell**.

**Menu:** Refresh now · Tools to show · Empty cell color · Icon style (Filled / Classic) · Bar order · Bar colors (per tool, with reset) · Limit shown on icon (per tool: 5-hour / weekly / lowest remaining) · Refresh every 1/5/15 min · Notify below 20% · Start with Windows · Language · Open settings/log folder · Quit.

**Troubleshooting:**
- "Couldn't read usage": run the CLI in a terminal and check that you are logged in. If the CLI changed its output format, this app needs an update; please report it with `log.txt`.
- "No response" / "Check your internet connection": it retries after 1 minute and keeps showing the last values.
- A `!` after a number in the hover text means that value is from an earlier successful read.
- Antivirus warning: the launcher uses `conhost.exe --headless` to run without a window. You can read `usage-tray.ps1` yourself.

**Privacy:**
- **The app itself sends nothing anywhere.** It has no networking code, no telemetry and no update check.
- Settings and the log live only in `%APPDATA%\AIUsageTray` on this PC (on a managed work PC that folder may be redirected to a company server). Email addresses, your user folder name and key-like strings in the log are masked.
- It runs the locally installed CLIs (`claude -p /usage`, `codex app-server`, `agy usage`) and reads their output. The CLIs fetch the numbers from their own services (Anthropic, OpenAI, Google) just as when you run them yourself; the app adds nothing to that.
- It only runs each CLI's usage command and sends no prompts (no model calls). It never reads credential files. Your Claude Code hooks are turned off while it reads usage (hooks enforced by company policy cannot be).

**Customize it:** the whole app is one text file, `usage-tray.ps1`. Open the folder in an AI coding tool (Codex, Claude Code, ...) and describe what you want. Start with: *"Read AGENTS.md in this folder first, then change ... and run the self-test."* `AGENTS.md` / `CLAUDE.md` / `GEMINI.md` tell the AI how the file is laid out and what must not break (save as UTF-8 **with BOM**).

**Uninstall:**
1. Untick **Start with Windows** (if you disabled it in Task Manager, tick it once and untick it again).
2. Click **Open settings/log folder**, then **Quit**.
3. Delete that folder (`%APPDATA%\AIUsageTray`) and the app folder.

**License: MIT** (see `LICENSE`). Copyright (c) 2026 mattewbel. Provided "as is", without warranty.

This project is not affiliated with Anthropic, OpenAI or Google. Claude, Codex and Antigravity are trademarks of their respective owners.
