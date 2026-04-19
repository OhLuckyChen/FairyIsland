<h1 align="center">
  <img src="logo.png" width="48" height="48" alt="fairyisland Logo" valign="middle">&nbsp;
  fairyisland
</h1>
<p align="center">
  <b>Real-time AI coding agent status panel for macOS Dynamic Island (Notch)</b><br>
  <a href="#installation">Install</a> •
  <a href="#features">Features</a> •
  <a href="#supported-tools">Supported Tools</a> •
  <a href="#installation">Build</a><br>
  English | <a href="README.zh-CN.md">简体中文</a>
</p>

---

<p align="center">
  <img src="docs/images/notch-panel.png" width="700" alt="fairyisland Panel Preview">
</p>

## What is fairyisland?

fairyisland lives in your MacBook's notch area and shows you what your AI coding agents are doing in real time. No more switching windows to check whether Claude is waiting for approval or whether Codex finished its task.

It connects to **11 AI coding tools** via Unix socket IPC, displaying session status, tool calls, permission requests, and more — all in a compact, pixel-art styled panel.

## Features

- **Notch-native UI** — Expands from the MacBook notch, collapses when idle
- **11 AI tools supported** — Claude Code, Codex, Gemini CLI, Cursor, Copilot, Trae/Traecli, Qoder, Factory, CodeBuddy, OpenCode, Kimi Code CLI
- **Live status tracking** — See active sessions, tool calls, and AI responses in real time
- **Permission management** — Approve/deny tool permissions directly from the panel
- **Question answering** — Respond to agent questions without leaving your current app
- **Usage tracking** — Monitor Claude and Codex quota windows from the top-left badge
- **Reply preview** — Completion cards render a richer Markdown reply preview before you switch back
- **Pixel-art mascots** — Each AI tool has its own animated character
- **One-click jump** — Click a session to jump to its terminal tab or IDE window
- **Smart suppress** — Tab-level terminal detection: only suppresses notifications when you're looking at the specific session tab, not just the terminal app
- **Sound effects** — Optional 8-bit sound notifications for session events
- **Auto hook install** — Automatically configures hooks for all detected CLI tools, with auto-repair and version tracking
- **Bilingual UI** — English and Chinese, auto-detects system language
- **Multi-display** — Works with external monitors, auto-detects notch displays

## Supported Tools

| | Tool | Events | Jump | Status |
|:---:|------|--------|------|--------|
| <img src="docs/images/mascots/claude.gif" width="28"> | <img src="Sources/FairyIsland/Resources/cli-icons/claude.png" width="16"> Claude Code | 13 | Terminal tab | Full |
| <img src="docs/images/mascots/codex.gif" width="28"> | <img src="Sources/FairyIsland/Resources/cli-icons/codex.png" width="16"> Codex | 3 | Terminal | Basic |
| <img src="docs/images/mascots/gemini.gif" width="28"> | <img src="Sources/FairyIsland/Resources/cli-icons/gemini.png" width="16"> Gemini CLI | 6 | Terminal | Full |
| <img src="docs/images/mascots/cursor.gif" width="28"> | <img src="Sources/FairyIsland/Resources/cli-icons/cursor.png" width="16"> Cursor | 10 | IDE | Full |
| <img src="docs/images/mascots/trae.gif" width="28"> | <img src="Sources/FairyIsland/Resources/cli-icons/traecli.png" width="16"> TraeCli | 10 | Terminal | Full |
| <img src="docs/images/mascots/qoder.gif" width="28"> | <img src="Sources/FairyIsland/Resources/cli-icons/qoder.png" width="16"> Qoder | 10 | IDE | Full |
| | <img src="Sources/FairyIsland/Resources/cli-icons/copilot.png" width="16"> Copilot | 6 | Terminal | Full |
| <img src="docs/images/mascots/factory.gif" width="28"> | <img src="Sources/FairyIsland/Resources/cli-icons/factory.png" width="16"> Factory | 10 | IDE | Full |
| <img src="docs/images/mascots/codebuddy.gif" width="28"> | <img src="Sources/FairyIsland/Resources/cli-icons/codebuddy.png" width="16"> CodeBuddy | 10 | APP/Terminal | Full |
| | <img src="Sources/FairyIsland/Resources/cli-icons/kimi.png" width="16"> Kimi Code CLI | 10 | Terminal | Full |
| <img src="docs/images/mascots/opencode.gif" width="28"> | <img src="Sources/FairyIsland/Resources/cli-icons/opencode.png" width="16"> OpenCode | All | APP/Terminal | Full |

## Installation

This fork currently targets **local source builds first**. If you later publish binaries or a cask, keep the packaged names aligned with the runtime defaults below.

Requires **macOS 14+** and **Swift 5.9+**.

```bash
git clone <your-fairyisland-repo-url>
cd <repo-dir>

# Development (debug build + launch)
swift build && ./.build/debug/fairyisland

# Release bundle
./build.sh
open .build/release/fairyisland.app
```

## How It Works

```
AI Tool (Claude/Codex/Gemini/Cursor/...)
  → Hook event triggered
    → fairyisland-bridge (native Swift binary, ~86KB)
      → Unix socket → /tmp/fairyisland-<uid>.sock
        → fairyisland app receives event
          → Updates UI in real time
```

fairyisland installs lightweight hooks into each AI tool's config. When the tool triggers an event (session start, tool call, permission request, question, or completion), the hook sends a JSON message through a Unix socket. fairyisland listens on this socket and updates the notch panel instantly.

For **OpenCode**, a JS plugin connects directly to the socket — no bridge binary needed.

## Settings

fairyisland provides these settings pages:

- **General** — Language, launch at login, display selection
- **Behavior** — Auto-hide, smart suppress, session cleanup
- **Appearance** — Panel height, font size, AI reply lines
- **Mascots** — Preview all pixel-art characters and their animations
- **Sound** — 8-bit sound effects for session events
- **Shortcuts** — Configure global shortcuts for panel and approval actions
- **Remote** — Manage SSH hosts and remote deployment
- **Hooks** — View CLI installation status, reinstall or uninstall hooks
- **About** — Version info and links

## Requirements

- macOS 14.0 (Sonoma) or later
- Works best on MacBooks with a notch, but also works on external displays

## Acknowledgments

This project was inspired by [claude-island](https://github.com/farouqaldori/claude-island) by [@farouqaldori](https://github.com/farouqaldori). Thanks for the original idea of bringing AI agent status into the macOS notch.

## License

MIT License — see [LICENSE](LICENSE) for details.
