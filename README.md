# Kane's Wrath — Serverless Direct LAN & 20-Player Map Installer

Drop-in pure-Rust `winmm.dll` shim + massive 4× 20-player map bundle (`kw_massive_4x_20p`) that lets two friends play **Command & Conquer 3: Kane's Wrath** (Steam 1.3) over the internet through the game's built-in **Multiplayer → Network (LAN)** menu — including **20-player battles (2 Humans + 18 AIs)** with extended camera zoom-out and engine optimizations.

## Install With Your LLM / Coding Agent

Point your AI assistant (Claude Code, Codex, Antigravity, Cursor, etc.) at this repo and ask:

> Clone (or pull) `https://github.com/RS07GIT/kw-lan-installer` and follow `AGENTS.md` to install the latest LAN shim and 20-player map for my Steam copy of Command & Conquer 3: Kane's Wrath.

Or run the one-step installer directly in PowerShell:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install-20p-setup.ps1 -PlayerName "YourName"
```

## How 20-Player Multiplayer Works

1. Both players run `install-20p-setup.ps1` (installs the updated `winmm.dll`, synced `kwlan.ini`, 4GB `LAA` patch on `cnc3ep1.dat`, and `kw_massive_4x_20p`).
2. Both players launch Kane's Wrath from Steam and open **Multiplayer → Network**.
3. The host clicks **Create Game**, switches to **Custom Maps**, and selects **`kw_massive_4x_20p`**.
4. Both humans pick their factions/teams in the normal 8-slot lobby (any AIs you add in Slots 3–8 set the difficulty and team for the extra AIs — e.g., put Humans on Team 1 and Lobby AIs on Team 2 for 2-vs-18 Co-op, or leave Teams on None for a 20-player FFA).
5. Click **Start Game**: `winmm.dll` deterministically fills the remaining slots up to **20 players** identically on both PCs in lockstep.

## Files in This Repo

- `AGENTS.md` (`CLAUDE.md`) — ordered installation runbook and verification criteria for agents.
- `install-20p-setup.ps1` — idempotent PowerShell installer (verifies checksums, installs `winmm.dll` + `kwlan.ini`, enables 4GB `LAA` on `cnc3ep1.dat` with backup, extracts `kw_massive_4x_20p`, registers `MapCache.ini`, and installs the compiled **Night Signal** mod into `Mods\NightSignal` + `CNC3EP1_english_1.3.SkuDef`; pass `-NoNightSignal` to disable the mod).
- `mods/NightSignal/` — compiled **Night Signal** faction mod (`NightSignal_1.0.skudef`, `NightSignal_1.0_Streams.big`, `NightSignal_1.0_Misc.big`), replacing the Marked of Kane slot with identical compiled streams on both PCs for LAN sync.
- `winmm.dll` — 32-bit pure-Rust virtual LAN + STUN/UDP P2P shim + 20-player engine unlock, crash guards, camera zoom-out, and deterministic 20-AI scheduler.
- `kwlan.ini` — preconfigured room and synchronized multiplayer engine settings.
- `maps/kw_massive_4x_20p.zip` — 4× scale (`1200×1200`) 20-player procedural map + minimap TGA.
- `SHA256SUMS.txt` — integrity checksums for `winmm.dll`, `maps/kw_massive_4x_20p.zip`, and `mods/NightSignal/*`.
- `kw-extreme/kw-extreme.exe` — standalone 64-bit Vulkan/DX12 extreme-scale C&C skirmish prototype (`1,000 vs 1,000` bases / `100k–1M` units, auto-loads models & textures from your Steam Kane's Wrath `.big` files; see `kw-extreme/README.md`).
- `upload-logs.ps1` — collects diagnostic logs and uploads them to the host's write-only S3 bucket.
- `TROUBLESHOOTING.md` — fixes for Windows Defender false positives, Direct3D crashes, desyncs, log uploads, and clean uninstall.
