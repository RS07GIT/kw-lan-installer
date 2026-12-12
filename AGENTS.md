# Kane's Wrath Serverless LAN & 20-Player Map — Agent Install Runbook

Install `winmm.dll`, synced `kwlan.ini`, the 4GB Large Address Aware (`LAA`) patch on `cnc3ep1.dat`, and the 20-player massive procedural map (`kw_massive_4x_20p`) into the user's Steam copy of **Command & Conquer 3: Kane's Wrath** (v1.3).

Read [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md) when any of these branches occur:
- Windows Defender flags or quarantines `winmm.dll` (false positive on locally compiled 32-bit Rust DLL)
- the game crashes on launch with `Direct3D error 0x8876086c (D3DERR_INVALIDCALL)`
- `kwlan.log` fails to connect, stays on `WS_RELAY`, peer is missing in Network lobby, or a match desyncs
- any step fails or the user asks to send diagnostic logs to the host (`upload-logs.ps1`)
- the user asks to uninstall or revert `cnc3ep1.dat` to vanilla

## Steps

### 1. Ask for `PlayerName` and run `install-20p-setup.ps1`
Ask the user for their preferred `PlayerName` (or reuse their existing `PlayerName` from `kwlan.ini` if upgrading) and run:
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install-20p-setup.ps1 -PlayerName "<name>"
```
Pass `-InstallDir "<path>"` only if auto-detection cannot find Steam's `Command and Conquer 3 - Kane's Wrath` folder (and pass `-NoNightSignal` only if the user explicitly wants vanilla Marked of Kane instead of the Night Signal mod). The script installs and SHA-256-verifies `winmm.dll`, writes the synced `kwlan.ini`, backs up `cnc3ep1.dat` to `cnc3ep1.dat.orig.bak` and enables 4GB `LAA`, extracts `maps/kw_massive_4x_20p.zip`, registers `kw_massive_4x_20p` in `%APPDATA%\Command & Conquer 3 Kane's Wrath\Maps\MapCache.ini`, and installs the SHA-256-verified compiled **Night Signal** mod into `<installpath>\Mods\NightSignal\` with `try-add-config Mods\NightSignal\NightSignal_1.0.skudef` in `CNC3EP1_english_1.3.SkuDef` (backing up the original to `CNC3EP1_english_1.3.SkuDef.orig.bak`).

**Done when:** `install-20p-setup.ps1` exits `0` and prints `[OK]` for `winmm.dll` SHA-256, `kwlan.ini`, `cnc3ep1.dat` LAA, `kw_massive_4x_20p.map`, `MapCache.ini`, and `Night Signal mod (SHA-256 verified)`.

### 2. Verify multiplayer parity settings
Confirm `<installpath>\RetailExe\1.3\kwlan.ini` preserves these exact repo values (mismatches cause multiplayer desync):
- `Enabled=1`, repo `ServerUrl`, repo `Room`, `OptimizeEngine=1`, `MpFillExtraSlots=1`, `AllowMpSpeed=0`, `BanSuperweapons=0`, `AiDifficulty=4`, `AiVsAiPlayers=0`, `Headless=0`
- `CameraZoomMultiplier=2.5` (safe to adjust locally, `2.5–3.5` recommended for the 4× map)

**Done when:** all parity keys match the repository's `kwlan.ini` and `PlayerName` is set.

### 3. Pre-flight check `Options.ini` resolution
Read `%APPDATA%\Command & Conquer 3 Kane's Wrath\Profiles\*\Options.ini` (if present) and compare `Resolution = W H` against the primary monitor's native resolution. If mismatched, back up to `Options.ini.bak` and update `Resolution` to native desktop width and height (see [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md)).

**Done when:** `Options.ini` matches native display resolution (or no profile exists yet).

### 4. Live connectivity & 20-player map verification
Ask the user to launch **Command & Conquer 3: Kane's Wrath** from Steam and open **Multiplayer → Network**. Confirm in `<installpath>\RetailExe\1.3\kwlan.log`:
- `installed 20+ player engine unlock (MAX_SLOTS 8 -> 22) max_slots=22 patched_loops=11`
- `GameLogic::startNewMPSides (20P MP deterministic AI filler)` installed
- `received Welcome` with a `10.250.0.x` virtual IP (and in-game `[kwlan]` lobby status banner visible)

Once both players are in **Multiplayer → Network**, the host creates a game and selects **kw_massive_4x_20p** under **Custom Maps**. Both players pick their factions/teams in Slots 1–2 (and optionally configure AI difficulty/team in Slots 3–8); when the match launches, Slots 8–19 automatically fill deterministically to **20 total players** on both machines in lockstep.

**Done when:** `kwlan.log` shows the 20-player unlock (`patched_loops=11`), `received Welcome`, and the `[kwlan]` status banner appears in the in-game Network lobby chat.
