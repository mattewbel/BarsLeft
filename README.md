# Bars Left

Claude Code, Codex, Antigravity(agy) 남은 사용량을 작업 표시줄 아이콘 하나로 보는 윈도우 트레이 앱이에요.
원래 제가 쓰려고 만들었는데, 달라는 분들이 있어서 올려요.

## 어떻게 보이나요

- 막대 한 줄이 도구 하나예요. 기본은 위에서부터 Codex(흰색), Claude(주황), agy(파랑)이고, 순서랑 색은 메뉴에서 바꿀 수 있어요.
- 한 줄에 5칸, 한 칸이 20%예요. 쓰고 있는 칸은 남은 만큼 아래부터 채워져요.
- 지금 줄어드는 칸은 다른 칸보다 조금 넓게 그려요. 트레이 아이콘이 워낙 작아서 칸 5개가 다 비슷해 보이는데, 이렇게 하니까 지금 몇 번째 칸인지 바로 보이더라고요. 125% 배율(아이콘 20px)이면 칸 폭이 3, 3, 4, 3, 3px이고, 다른 배율에서도 비슷한 비율로 맞춰요. ("꽉 채움" 모양일 때)
- 아이콘을 클릭하면 정확한 %랑 리셋 시각이 나오고, 마우스만 올려도 요약이 떠요.
- 설치 안 된 도구는 알아서 빠져요.
- 인터넷으로 보내는 건 없어요. 설정이랑 기록도 이 PC에만 남아요. (아래 "개인정보" 참고)

## 필요한 것

- Windows 10/11. 윈도우에 기본으로 있는 PowerShell 5.1로 돌아가서 따로 설치할 건 없어요.
- 아래 중 하나 이상 설치하고 로그인돼 있어야 해요. 터미널용 CLI가 없어도 Claude 데스크톱 앱이나 Codex 데스크톱 앱만 있으면 그 안에 든 걸 찾아서 써요.
  - `claude` (Claude Code, 또는 Claude 데스크톱 앱의 Claude Code): Pro/Max 구독으로 로그인했을 때만 사용량이 나와요. API 키로 쓰면 안 나와요. 데스크톱 앱만 쓰고 앱에서 Code 탭을 한 번도 안 썼다면 앱 안에 Claude Code가 아직 없어서 못 찾아요. 그럴 땐 메뉴의 "표시할 도구"에서 Claude를 누르면 연결 창이 떠요. 거기서 "설치하고 로그인하기"를 누르면 돼요. (직접 하려면 PowerShell에서 `irm https://claude.ai/install.ps1 | iex`, 그다음 `claude auth login`)
  - `codex` (OpenAI Codex CLI, 또는 Codex 데스크톱 앱): ChatGPT 계정으로 로그인하면 그 계정 한도가 나와요.
  - `agy` (Google Antigravity CLI, `agy usage` 명령이 있는 v1.5.22 이상. "로그인하기" 버튼은 v1.5.28 이상): Gemini API 키로 로그인했으면 안 나와요. Antigravity 앱(에디터)에는 agy가 안 들어 있어서 따로 설치해야 해요. 이것도 연결 창에서 할 수 있어요.

## 설치

1. zip을 받아요.
2. 압축 풀기 전에 zip을 오른쪽 클릭해서 속성에 들어간 다음, 아래쪽 "차단 해제"를 체크하고 확인을 눌러요. 이걸 안 하면 실행할 때마다 보안 경고가 떠요.
3. 계속 둘 폴더에 풀어요. (예: `문서\BarsLeft`)
   - 다운로드 폴더에서 그냥 돌리진 마세요. 나중에 다운로드 폴더를 정리하면 자동 시작이 소리 없이 안 돼요.
   - 윈도우 기본 압축 풀기를 쓰면 `BarsLeft-v1.0.3\BarsLeft\`처럼 폴더가 한 겹 더 생길 수 있는데, 안쪽 `BarsLeft` 폴더만 옮기면 돼요.
   - 폴더는 나중에 옮겨도 괜찮아요. 옮기고 한 번 다시 실행하면 자동 시작 경로도 따라 바뀌어요.
4. `Start-BarsLeft.cmd`를 더블클릭해요. 창은 안 뜨고 작업 표시줄 오른쪽에 아이콘만 생겨요.
   - 파란 "Windows의 PC 보호" 창이 뜨면 2번을 빼먹은 거예요. "추가 정보"를 누르고 "실행"을 누르거나, 2번을 하고 다시 실행하면 돼요.
5. 컴퓨터 켤 때 같이 켜지게 하려면 아이콘을 클릭해서 "윈도우 시작 시 실행"을 체크해요.

아이콘이 안 보이면 작업 표시줄 오른쪽 `^` 안에 숨어 있을 거예요. 밖으로 끌어내거나, 설정 > 개인 설정 > 작업 표시줄 > 기타 시스템 트레이 아이콘에서 "Windows PowerShell"을 켜 주세요.

## 메뉴

| 메뉴 | 하는 일 |
|---|---|
| 지금 새로고침 | 바로 다시 읽어요. 메뉴를 열 때도 마지막으로 읽은 지 1분이 넘었으면 다시 읽어요. |
| 표시할 도구 | 아이콘이랑 메뉴에 보여줄 도구를 골라요. 끈 도구는 다음 새로고침부터 안 읽어요. 못 찾은 도구는 "(못 찾음, 눌러서 연결)"로 나오고, 누르면 설치·로그인을 도와주는 연결 창이 떠요. "실행 파일 위치 직접 지정"에서 파일을 직접 고를 수도 있어요. |
| 빈 칸 색 | 다 쓴 칸 색이에요. 같은 색 흐리게(기본), 밝기 맞춤, 회색, 보색, 밝게, 검정(빈 칸 숨김), 반투명 중에 골라요. 같은 색 흐리게, 밝기 맞춤, 회색은 작업 표시줄 테마를 따라가서 밝은 테마면 연하게 바뀌어요. 검정은 아이콘 뒤에 검은 판이 깔려요. |
| 아이콘 모양 | 꽉 채움(기본. 지금 칸이 넓고, 크기에 따라 가장자리에 0~2px 여백) 또는 클래식(칸 크기가 다 같고 투명 여백) |
| 막대 순서 | 위에서 아래로 막대 순서를 골라요. 아이콘, 마우스 올렸을 때 요약, 메뉴에 다 같이 적용돼요. 숨긴 도구는 맨 뒤로 가요. |
| 막대 색 | 도구마다 채운 칸, 빈 칸 색을 직접 골라요. 색 선택 창의 "사용자 지정 색"에 넣어 둔 색은 저장돼요. "기본값으로"를 누르면 원래 색으로 돌아가요. |
| 아이콘에 표시할 한도 | 도구마다 따로 골라요. 5시간 한도(기본, 없으면 주간), 주간 한도, 가장 적게 남은 한도(모델별 한도 포함) |
| 새로고침 간격 | 1분, 5분(기본), 15분, 또는 "직접 입력"으로 1~60분. 15분 넘게 자리를 비우면 15분보다 자주 읽지 않고, 1시간 넘게 비우면 1시간에 한 번만 읽고(돌아오면 원래 간격으로), 잠금 화면에선 안 읽어요. |
| 20% 아래로 떨어지면 알림 | 20% 밑으로 내려가면 윈도우 알림을 한 번 띄워요. |
| 윈도우 시작 시 실행 | 로그인할 때 같이 켜져요. 폴더 경로가 너무 길면 안 켜지고 안내가 떠요. |
| Language / 언어 | 한국어 / English |
| 설정·로그 폴더 열기 | `%APPDATA%\AIUsageTray`를 열어요. 설정(`settings.json`)이랑 기록(`log.txt`)이 들어 있어요. |

## 개인정보

- 이 앱은 밖으로 아무것도 안 보내요. 인터넷 통신 코드 자체가 없고, 사용 통계나 업데이트 확인도 안 해요. 연결 창에서 "설치하고 로그인하기"나 "로그인하기"를 직접 눌렀을 때만, 보이는 PowerShell 창에서 각 회사의 공식 설치·로그인 명령을 실행해요.
- 설정이랑 기록은 이 PC의 `%APPDATA%\AIUsageTray`에만 저장돼요. (회사 PC처럼 이 폴더를 서버로 옮겨 두는 설정이 있으면 거기 저장돼요.)
- 하는 일은 PC에 깔린 CLI(`claude -p /usage`, `codex app-server`, `agy usage`)를 실행해서 출력을 읽는 것뿐이에요. 사용량 숫자는 CLI가 원래 하던 대로 자기 서버(Anthropic, OpenAI, Google)에서 받아 와요. CLI를 직접 쓸 때랑 같은 통신이고, 이 앱이 따로 더 보내는 건 없어요.
- 로그인 정보나 키가 들어 있는 파일은 안 읽어요. Claude 사용량이 안 나올 때만 `claude auth status`로 로그인돼 있는지 물어보고, 그 답은 저장하지 않아요.
- AI한테 질문(모델 호출)은 안 보내요.
- Claude Code 훅(hook)은 사용량을 읽는 동안 안 돌게 꺼 둬요. (회사 정책으로 강제된 훅은 못 꺼요.)
- `log.txt`에는 켜고 끈 시각, 오류, 직접 고른 파일 위치, 설치·로그인 창을 연 기록이 남아요. 메일 주소, 윈도우 사용자 폴더 이름, 키처럼 생긴 글자는 가려서 저장하는데, 다 걸러진다고 장담은 못 해요. 제보하실 땐 꼭 한 번 열어 보고 보내 주세요.

## 안 될 때

- "사용량을 못 읽었어요": 그 CLI를 터미널에서 직접 실행해서 로그인돼 있는지 봐 주세요. CLI가 업데이트되면서 출력 모양이 바뀐 거라면 이 앱도 고쳐야 해서, `log.txt`를 붙여서 이슈로 남겨 주세요.
- "요청이 잦다고 잠시 막혔어요": 사용량 조회를 짧은 간격으로 계속하면 서비스(특히 Claude)가 잠깐 막을 수 있어요. 그러면 앱이 그 도구만 30분 쉬었다가 다시 읽어요. 새로고침 간격은 5분 이상을 추천해요.
- "응답이 없어요" / "인터넷 연결을 확인해 주세요": 네트워크가 끊겼거나 CLI가 멈춘 경우예요. 1분 뒤에 한 번 더 시도하고, 그동안은 마지막으로 읽은 값을 보여줘요.
- 마우스 올렸을 때 숫자 뒤에 `!`: 이번엔 못 읽어서 예전 값을 보여주는 중이라는 뜻이에요. 메뉴를 열면 이유랑 몇 시 값인지 나와요.
- "(못 찾음, 눌러서 연결)"로 나옴: 눌러서 뜨는 연결 창에서 "설치하고 로그인하기"를 누르면 PowerShell 창이 열려서 공식 설치 명령으로 설치하고 로그인까지 이어서 해요. 끝나면 "다시 찾기"를 눌러 주세요. 이미 깔려 있는데 이렇게 나오면 메뉴에서 "지금 새로고침"을 눌러 보세요. npm, WinGet, Scoop, 데스크톱 앱, VS Code·Cursor 확장 같은 흔한 설치 위치는 알아서 찾아요. 그래도 못 찾으면 "표시할 도구 > 실행 파일 위치 직접 지정"에서 `claude.exe`(또는 `claude.cmd`) 같은 파일을 직접 골라 주세요. 위치를 모르겠으면 터미널에서 `where.exe claude`를 쳐 보면 나와요. 데스크톱 앱 실행 파일(Claude 앱, Codex 앱 자체)은 고르면 안 돼요. 사용량은 CLI로만 읽을 수 있어서, 고르면 안내 창이 떠요. WSL(리눅스) 안에만 깔린 경우나 웹으로만 쓰는 경우는 지원 안 해요.
- "로그인이 풀렸어요": 메뉴에서 그 줄을 누르면 바로 다시 로그인할 수 있어요. 아래 "로그인이 풀렸을 때"를 봐 주세요.
- "API 키로 쓰는 중이라 사용량이 안 보여요": 구독 계정이 아니라 API 키로 실행되고 있어서, 로그인만 다시 해서는 안 나와요. API 키 설정(Claude는 윈도우 환경 변수 `ANTHROPIC_API_KEY`, agy는 Gemini API 키 설정)을 빼고 앱을 껐다 켜 주세요. 다른 프로그램이 그 키를 쓸 수도 있어서 앱이 대신 지우지는 않아요.
- "직접 고른 파일로 사용량을 못 읽었어요": 그 줄을 누르면 같은 창이 떠요. 로그인하거나 "파일 직접 고르기"로 다른 파일을 고르면 돼요. 메뉴의 "자동으로 찾기로 되돌리기"도 있어요.
- 백신 경고: 창 없이 돌리려고 `conhost.exe --headless`를 쓰는데, 일부 보안 프로그램이 이걸 수상하게 볼 수 있어요. 스크립트(`usage-tray.ps1`)는 그냥 열어서 내용을 볼 수 있어요.
- 배율을 바꾼 뒤 아이콘이 흐림: 껐다가 다시 켜 주세요.

## 로그인이 풀렸을 때

잘 쓰다가 갑자기 "로그인이 풀렸어요"가 뜰 수 있어요. 대부분 고장이 아니라 CLI 로그인 기간이 끝난 거예요.

1. 트레이 메뉴에서 "로그인이 풀렸어요" 줄을 눌러요.
2. 뜨는 창에서 "로그인하기"를 누르고, 브라우저에서 평소 쓰는 구독 계정으로 로그인해요.
3. 끝나면 "다시 읽기"를 눌러요.

도구마다 풀리는 정도가 달라요.

- Claude Code: 평소엔 알아서 연장되는데, 가끔 다시 로그인해야 해요. 만든 사람 PC에선 로그인 기간이 한 달쯤이었고, 매일 썼는데도 그때 풀렸어요. 더 자주 풀린다는 분들도 있어요. (공식으로 정해진 기간은 못 찾았어요.)
- Codex: 쓰는 동안 알아서 갱신돼서 풀리는 일이 적은 편이에요.
- agy: 저장된 로그인으로 알아서 이어져요. 얼마나 가는지는 공식 안내를 못 찾았어요.

로그인이 풀리면 윈도우 알림으로도 한 번 알려줘요. ("20% 아래로 떨어지면 알림"을 꺼 두면 이 알림도 안 떠요.)

## 고쳐 쓰기

앱 전체가 `usage-tray.ps1` 텍스트 파일 하나라서 메모장으로도 열리고, Codex나 Claude Code 같은 AI 코딩 도구한테 고쳐 달라고 하기 편해요.

1. 압축 푼 폴더에서 AI 도구를 실행해요. (예: 폴더 주소창에 `cmd`를 입력하고 `codex`나 `claude` 실행)
2. 바꾸고 싶은 걸 말로 하면 돼요. 처음엔 "이 폴더의 AGENTS.md 먼저 읽고 ○○ 바꿔 줘. 고친 다음 자체 검사도 돌려 줘."처럼 말하면 좋아요. (예: "막대를 4칸으로 바꿔 줘", "빈 칸 색에 보라색 추가해 줘")
3. 폴더에 있는 `AGENTS.md`(그리고 `CLAUDE.md`, `GEMINI.md`)는 AI 도구가 알아서 읽는 안내 파일이에요. 파일 구조랑 꼭 지켜야 할 규칙(특히 UTF-8 BOM으로 저장하기)이 적혀 있어서, AI가 앱을 망가뜨리는 걸 막아 줘요.
4. 고친 뒤엔 메뉴에서 "종료"를 누르고 `Start-BarsLeft.cmd`를 다시 실행하세요.

고친 버전을 다시 배포하실 거라면: Codex 사용량은 `codex app-server`로 읽는데, OpenAI가 이 방식을 상업용이나 호스팅 서비스에는 허용하지 않아요. 그래서 돈을 받지 않는 비상업적 용도로만 배포해 주세요.

## 삭제

1. 메뉴에서 "윈도우 시작 시 실행" 체크를 꺼요. (작업 관리자에서 꺼 뒀다면 체크가 비어 보이는데, 그럴 땐 한 번 켰다가 다시 끄면 돼요.)
2. "설정·로그 폴더 열기"로 설정 폴더를 열어 둬요.
3. "종료"를 눌러요.
4. 열어 둔 설정 폴더(`%APPDATA%\AIUsageTray`)랑 앱 폴더를 지우면 끝이에요.
5. (선택) 알림에 "Bars Left" 이름을 띄우려고 등록해 둔 항목도 지우려면 PowerShell에서 `Remove-Item HKCU:\Software\Classes\AppUserModelId\BarsLeft` 를 실행해요. 안 지워도 문제는 없어요.

## 라이선스

비상업적으로는 마음대로 쓰고, 고치고, 다시 배포하셔도 돼요. 상업적으로 쓰는 것만 안 돼요. (팔거나, 유료 제품·서비스에 넣거나, 돈 버는 일에 쓰는 것)

- 정식 이름은 PolyForm Noncommercial License 1.0.0이고, 전체 내용은 `LICENSE` 파일에 있어요(영어). 이 설명과 다르면 `LICENSE` 파일이 우선이에요.
- 다시 배포하실 땐 `LICENSE` 파일을 같이 넣어 주세요. 맨 위 `Required Notice: Copyright (c) 2026 mattewbel ...` 줄도 남겨 주세요.
- v1.0.2까지는 MIT로 배포했고, 그 버전들은 그대로 MIT예요.
- 있는 그대로 드리는 거라 쓰다가 생긴 문제는 책임지지 않아요.

개인이 만든 앱이고 Anthropic, OpenAI, Google과는 관계없어요. Claude, Codex, Antigravity는 각 회사 상표예요.

---

# Bars Left (English)

A small Windows tray app that shows how much Claude Code, OpenAI Codex and Google Antigravity (agy) usage you have left. I built it for myself, a few people asked for it, so here it is.

- One bar per tool: Codex (white), Claude (orange) and agy (blue), top to bottom by default. You can change the order and colors in the menu.
- 5 cells per bar, 20% each. The cell you're in fills from the bottom.
- The cell that's draining right now is drawn a bit wider than the others. Tray icons are tiny and five equal cells all look the same, so this makes it easy to see which 20% you're in. At 125% scaling (20px icon) that's 3-3-4-3-3px, and other scales use about the same ratio. (Filled style only.)
- Click the icon for exact numbers and reset times, or just hover for a summary.
- Tools you don't have installed are skipped.
- Nothing gets sent anywhere. Settings and the log stay on your PC (see Privacy).

### Requirements

- Windows 10/11. It runs on the built-in PowerShell 5.1, so there's nothing else to install.
- At least one of `claude`, `codex` or `agy` (v1.5.22+; the "Log in" button needs v1.5.28+), logged in. Claude needs a Pro/Max login and agy a Google account login; API-key logins don't have usage limits to show. Codex shows your ChatGPT plan limits. If you only have the Claude or Codex desktop app, the app finds the CLI bundled inside it. If you've never used the Code tab in the Claude desktop app, there's no Claude Code inside it yet. In that case click Claude under Tools to show; a connect window opens, and "Install and log in" does the rest. (By hand: `irm https://claude.ai/install.ps1 | iex` in PowerShell, then `claude auth login`.) The Antigravity app (editor) doesn't include agy either, so agy needs its own install, which the connect window can also do.

### Install

1. Right-click the zip, open Properties, tick Unblock, then unzip it somewhere permanent. Not Downloads: if you clean that folder up later, autostart quietly stops working.
2. Double-click `Start-BarsLeft.cmd`. No window opens, you just get the tray icon. If a blue "Windows protected your PC" box shows up, click More info and then Run anyway (or do the Unblock step).
3. Tick "Start with Windows" in the menu if you want it to start at login.

Can't find the icon? Look inside the `^` on the taskbar, or turn on Windows PowerShell under Settings > Personalization > Taskbar > Other system tray icons.

### Menu

Refresh now, Tools to show (tools that weren't found say "not found, click to connect" and open a connect window; also Set executable location), Empty cell color, Icon style (Filled / Classic), Bar order, Bar colors (per tool, with reset), Limit shown on icon (per tool: 5-hour / weekly / lowest remaining), Refresh every 1/5/15 min or a custom 1-60 min, Notify below 20%, Start with Windows, Language, Open settings/log folder, Quit.

### Troubleshooting

- "Couldn't read usage": run the CLI in a terminal and make sure you're logged in. If the CLI changed its output format, this app needs an update, so please open an issue with your `log.txt`.
- "Too many requests for now": checking usage very often can get it briefly blocked (Claude's usage check in particular). The app then waits 30 minutes before reading that tool again. 5 minutes or more is a good interval.
- "No response" / "Check your internet connection": it tries again after a minute and keeps showing the last values in the meantime.
- A `!` after a number in the hover text means it's an older value from the last successful read.
- Shown as "(not found, click to connect)": click it, then "Install and log in" in the connect window. A PowerShell window opens, installs it with the official command and starts the login. Click "Find again" when you're done. If it's already installed, the app checks the usual places (npm, WinGet, Scoop, desktop apps, VS Code / Cursor extensions). If it still can't find it, pick the file under Tools to show > Set executable location. `where.exe claude` in a terminal shows where it is. Don't pick the desktop app itself (the Claude or Codex app); usage can only be read through the CLI, so you'll get a message instead. WSL-only installs aren't supported.
- "Logged out": click that line in the menu to log in again. See "When a login expires" below.
- "Using an API key, so there's no usage to show": the CLI is running with an API key instead of your subscription, so logging in again isn't enough. Remove the API key setting (Claude: the `ANTHROPIC_API_KEY` environment variable, agy: its Gemini API key setting), then restart the app. It won't remove the key for you, since other programs may use it.
- "Couldn't read usage with the file you picked": click that line for the same window. Log in, or use "Choose file" to pick another file. "Find automatically again" in the menu works too.
- Antivirus warning: the launcher uses `conhost.exe --headless` to run without a window. `usage-tray.ps1` is plain text if you want to check what it does.

### When a login expires

"Logged out" can show up out of nowhere. Usually nothing is broken; the CLI's login just ran out.

1. Click the "Logged out" line in the tray menu.
2. Click "Log in" and sign in with your subscription account in the browser.
3. Click "Read again".

How often it happens depends on the tool:

- Claude Code: it normally renews itself, but now and then you have to log in again. On the author's PC a login was good for about a month and ran out even with daily use. Some people report it happening more often. (I couldn't find an official number.)
- Codex: it renews itself while you use it, so this is less common.
- agy: it picks up the saved login by itself. I couldn't find how long that lasts.

You also get one Windows notification when it happens, unless "Notify below 20%" is turned off.

### Privacy

- The app itself doesn't send anything. No networking code, no telemetry, no update check. Only when you click "Install and log in" or "Log in" in the connect window does it open a visible PowerShell window that runs the vendor's official install or login command.
- Settings and the log live only in `%APPDATA%\AIUsageTray` (on a managed work PC that folder might be redirected to a server). Emails, your user folder name and anything that looks like a key are masked in the log, but have a quick look before you attach it to an issue.
- It just runs the CLIs you already have (`claude -p /usage`, `codex app-server`, `agy usage`) and reads the output. The CLIs get the numbers from their own services the same way they always do, and the app doesn't add anything to that.
- It never sends prompts and never reads credential files. Only when Claude usage can't be read, it runs `claude auth status` to check whether you're logged in, and doesn't save the answer. Your Claude Code hooks are turned off while it reads usage (except ones enforced by company policy).

### Customizing

The whole app is one text file, `usage-tray.ps1`. Open the folder in Codex, Claude Code or similar and say what you want. A good first prompt: "Read AGENTS.md in this folder first, then change ... and run the self-test." `AGENTS.md` (and `CLAUDE.md` / `GEMINI.md`) explains how the file is laid out and the rules that keep it from breaking, like saving as UTF-8 with BOM.

### Uninstall

1. Untick "Start with Windows". If you turned it off in Task Manager, tick it once and untick it again.
2. Click "Open settings/log folder", then Quit.
3. Delete that folder (`%APPDATA%\AIUsageTray`) and the app folder.
4. (Optional) To also remove the entry that gives notifications the "Bars Left" name, run `Remove-Item HKCU:\Software\Classes\AppUserModelId\BarsLeft` in PowerShell. Leaving it is harmless.

### License

PolyForm Noncommercial 1.0.0 (see `LICENSE`), Copyright (c) 2026 mattewbel. Use it, change it and share it for any noncommercial purpose; commercial use isn't allowed. If you share it, include `LICENSE` with its `Required Notice` line. Versions up to v1.0.2 were released under MIT and stay that way. Provided as is, no warranty.

Not affiliated with Anthropic, OpenAI or Google. Claude, Codex and Antigravity are trademarks of their owners.
