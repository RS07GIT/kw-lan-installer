# Kane's Wrath — Serverless Direct LAN Installer

Drop-in pure-Rust `winmm.dll` shim that lets two friends play **Command & Conquer 3: Kane's Wrath** (Steam 1.3) over the internet through the game's built-in **Multiplayer → Network (LAN)** menu — no EA/GameSpy servers, no VPN, and no admin installer required.

## Install With Your LLM / Coding Agent

Point your AI assistant (Claude Code, Codex, Antigravity, Cursor, etc.) at this repo and ask:

> Clone `https://github.com/RS07GIT/kw-lan-installer` and follow `AGENTS.md` to install it for my Steam copy of Command & Conquer 3: Kane's Wrath.

## Files in This Repo

- `AGENTS.md` (`CLAUDE.md`) — ordered installation procedure and verification criteria for agents.
- `winmm.dll` — 32-bit pure-Rust `winmm.dll` proxy + virtual LAN (`10.250.0.x`) + STUN/UDP hole-punching shim (zero non-system runtime dependencies).
- `kwlan.ini` — preconfigured connection settings (`ServerUrl` and `Room`).
- `SHA256SUMS.txt` — checksum for verifying `winmm.dll` integrity.
- `upload-logs.ps1` — helper script that collects `kwlan.log`, `kwlan.ini`, `Options.ini`, GPU/display info, recent `cnc3ep1.dat` crash events, and connectivity checks, then uploads them to a write-only S3 bucket (`powershell -NoProfile -ExecutionPolicy Bypass -File .\upload-logs.ps1`).
- `TROUBLESHOOTING.md` — diagnostics for Direct3D launch crashes, log uploads, NAT fallback, and clean uninstall.
