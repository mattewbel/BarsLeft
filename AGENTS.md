# Notes for AI coding assistants (Codex, Claude Code, Gemini, ...)

The user of this folder may ask you to customize Bars Left (an AI usage tray icon). Read this first.

## Files
- `usage-tray.ps1`: the whole app (Windows PowerShell 5.1 + WinForms). Comments are in Korean.
- `Start-BarsLeft.cmd`: launcher (starts the script with no console window). Keep it ASCII.
- `README.md` (Korean) and `README.en.md` (English): user guide. Keep both short and in step.
- `AGENTS.md` (this file); `CLAUDE.md` and `GEMINI.md` just import it for Claude Code / Gemini CLI.

## Rules that break the app if ignored
1. **Save `usage-tray.ps1` as UTF-8 *with BOM*.** PowerShell 5.1 reads a BOM-less file in the
   system ANSI code page, so the Korean strings get garbled and the script may not even parse.
   In PowerShell: `[IO.File]::WriteAllText($path, $text, (New-Object Text.UTF8Encoding $true))`.
2. **Target Windows PowerShell 5.1**, not PowerShell 7. No `??`, `?.`, ternary `? :`, `&&`/`||`,
   `ForEach-Object -Parallel`, or `-AsHashtable`.
3. The UI thread must never wait on a CLI. CLIs run in the background runspace pool via
   `Start-Refresh`, with a hard timeout and process-tree kill (`Read-Cli`).
4. After every change run the self-test and expect `SELFTEST OK`:
   `powershell -NoProfile -ExecutionPolicy Bypass -File usage-tray.ps1 -SelfTest`
   It checks the parsers, text formatting and icon cell layout only, not the tray, menus or autostart,
   so also try the app itself (next step).
5. To try the change: quit the running tray from its menu (**Quit** / **종료**), then double-click
   `Start-BarsLeft.cmd`. Only one copy can run at a time.

## Map of `usage-tray.ps1` (search for the `# ----------` section headers)
- **Background part (`$lib`)**: `Get-ClaudeUsage`, `Get-CodexUsage`, `Get-AgyUsage` run each CLI
  (via `Start-Cli` / `Read-Cli`); `Convert-ClaudeUsage`, `Convert-CodexUsage`, `Convert-AgyUsage` parse
  the output into objects `{ Window = '5h' | 'week' | 'Nh' | 'Nm'; Name; Left (0-100); Reset }`.
  If a CLI changes its output format, fix the matching `Convert-*` function and extend `-SelfTest`.
  `$lib` runs in a separate background runspace: code inside it cannot use anything defined outside
  it (`$settings`, `Write-Log`, WinForms objects). Pass values in as arguments instead.
- **Settings and strings**: `$settings` (defaults), `$allowed` (valid values; anything else in
  `settings.json` is ignored), `$L` (all menu text, `ko` and `en`). Add new text to both languages.
- **`$tools`** (in the tray app part): one entry per tool, with its command, fallback install paths (wildcards allowed, newest match wins; built by `Get-AltPaths` from the shared `$managers` / `$editors` lists plus per-tool paths; includes the CLIs bundled in the Claude / Codex desktop apps),
  parser function and bar color. A path the user picked in the menu (`pathXxx` setting) wins over PATH and the fallbacks. To add a tool: write a `Get-XxxUsage` parser in `$lib`, add an
  entry to `$tools` (with `Install` / `Login`, the official commands the connect window `Show-Connect` offers for a tool that
  wasn't found or needs a login, and `App`, paths of a desktop app that doesn't include the CLI), add `conn_Xxx` text to `$L`,
  and add `fillXxx` / `emptyXxx` / `basisXxx` / `pathXxx` keys to `$settings` and `basisXxx` to `$allowed`.
  Bar order, menus and the tooltip follow `Get-Order` automatically. Tool names must be letters only
  (the saved `order` setting accepts `[A-Za-z,]`), and the order menu lists every permutation, which
  is fine for 3-4 tools but not for many more.
- **Plan cards** (`# ---------- 요금제 카드` section): the user picks a plan per tool in the menu (`planXxx`, display only, never
  detected). Plan names and tiers (1-4) are in `$plans`; colors are in `$cardLook` / `$cardInk`; `New-Card` draws the background,
  `Add-Motif` the pattern, `Show-CardRow` each row, and `Set-RowStyle` turns rows into cards. With no plan picked, the rows stay plain
  text. Don't use or imitate the companies' logos. A new tool also needs a `$plans` entry, `planXxx` in `$settings` and `$allowed`, and a `$cardLook` entry.
- **Icon drawing**: `Get-Cells` (cell layout), `Get-EmptyColor` (empty-cell color schemes),
  `New-IconBitmap`, `Update-Icon`.
- **Menu**: `Build-Menu` (settings menu), `Get-DataLines` / `Show-Lines` (usage lines at the top).
- **Refresh**: poll timer, 1-minute clock timer, `Start-Refresh`.

## Redistributing a modified version
Codex usage is read through `codex app-server`. OpenAI does not permit app-server authentication in commercial or hosted services, and this app's own license (PolyForm Noncommercial, see `LICENSE`) allows noncommercial use only. Keep derivatives noncommercial, and keep `LICENSE` with its `Required Notice` line.

## Data
User settings and the log are in `%APPDATA%\AIUsageTray` (`settings.json`, `log.txt`).
The app never sends data anywhere itself and never reads credential files; keep it that way.
