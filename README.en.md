# Bars Left

A small Windows tray icon that shows how much Claude, Codex and Antigravity (agy) usage you have left.

[한국어](README.md)

## Reading the icon

Each bar is one tool.

- White is Codex (dark gray on a light taskbar)
- Orange is Claude
- Blue is agy

One cell is 20%. It shows the 5-hour limit by default. Click the icon to see the weekly limit too.

Click a tool's first line in the menu to pick your plan. The tool then shows up as a card, and each plan tier has its own look.

## Install

1. Download the zip from [here](https://github.com/mattewbel/BarsLeft/releases/latest) and unzip it somewhere permanent.
2. Double-click `Start-BarsLeft.cmd`.
3. When the icon shows up on the right of the taskbar, you're done.

Can't see it? Look inside the `^`.

To start it with your PC, tick "Start with Windows" in the menu.

## What you need

Windows 10 or 11, and at least one of these, logged in:

- Claude Code (Pro, Max or Ultra plan)
- Codex (ChatGPT account)
- The latest Antigravity CLI (Google account)

For Claude and Codex, the desktop app is enough. In the Claude app, you need to have used the Code tab once.

## If something's wrong

**Windows shows a warning**

This is a personal app without a company signature, so Windows may ask once the first time. If you got the file from here, click "More info", then "Run anyway".

**A tool wasn't found**

Click the tool under "Tools to show" in the menu. It helps you install it and log in.

**It says logged out**

Your login expired. Click that line in the menu, log in, then click "Read again".

<details>
<summary>Other problems</summary>

<br>

**The warning has no Run button**

If you got the zip from here, right-click it, open Properties, tick "Unblock" at the bottom and unzip it again. On a work PC, ask your admin first.

**Too many requests**

Leave it. It reads again after 30 minutes.

**Using an API key**

There's no usage to show with an API key. Click that line in the menu to see what to do.

**It's installed but still not found**

Pick a file like `claude.exe` under "Tools to show > Set executable location". The desktop app itself and tools inside WSL won't work.

**Still stuck**

Open an [issue](https://github.com/mattewbel/BarsLeft/issues). If you attach `log.txt` (menu: "Open settings/log folder"), check it for personal info first.

</details>

## Privacy

The app doesn't send your information anywhere, and it doesn't read files that hold your logins.

The tools on your PC get the usage from their own servers as usual, and this app only reads the answer.

## Updating and removing

To update, choose "Quit" in the menu, replace the files and start it again.

To remove it, untick "Start with Windows" and click "Open settings/log folder" in the menu. Then choose "Quit" and delete that folder and the app folder.

## Changing it

Open the app folder in Codex or Claude Code and say something like "Read AGENTS.md, then change the bars to 4 cells".

## License

Use it, change it and share it for anything noncommercial. Commercial use isn't allowed. Include the [LICENSE](LICENSE) file when you share it.

Not affiliated with Anthropic, OpenAI or Google.
