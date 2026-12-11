# Kane's Wrath Serverless LAN — Agent Install Runbook

Install `winmm.dll` and `kwlan.ini` into the user's Steam installation of **Command & Conquer 3: Kane's Wrath** so the game's built-in **Multiplayer → Network (LAN)** screen tunnels directly to the host over AWS WebSocket signaling + STUN/UDP hole-punching.

Read [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md) when any of these branches occur:
- the game crashes on launch with `Direct3D error 0x8876086c (D3DERR_INVALIDCALL)`
- `kwlan.log` fails to connect, logs errors, stays on `WS_RELAY`, or the peer is missing in the Network lobby
- any step fails or the user asks to send diagnostic logs to the host (run `powershell -NoProfile -ExecutionPolicy Bypass -File .\upload-logs.ps1 -Note "<summary>"` and share the returned S3 key)
- the user asks to uninstall or revert to vanilla

## Steps

### 1. Locate the Kane's Wrath `RetailExe\1.3\` folder
Find the Steam install path from the Windows registry first:
```powershell
(Get-ItemProperty "HKLM:\SOFTWARE\WOW6432Node\Electronic Arts\Electronic Arts\Command and Conquer 3 Kanes Wrath" -ErrorAction SilentlyContinue).installpath
```
If empty, inspect Steam's `libraryfolders.vdf` (typically `C:\Program Files (x86)\Steam\steamapps\libraryfolders.vdf`) for a library containing `steamapps\common\Command and Conquer 3 - Kane's Wrath`. Target directory is `<installpath>\RetailExe\1.3`.

**Done when:** `<installpath>\RetailExe\1.3\cnc3ep1.dat` exists on disk.

### 2. Verify and copy `winmm.dll` and `kwlan.ini`
Copy `winmm.dll` and `kwlan.ini` from this repository into `<installpath>\RetailExe\1.3\`. Compute the SHA-256 hash of the copied `winmm.dll` and compare it against `SHA256SUMS.txt` (case-insensitive).

**Done when:** both `<installpath>\RetailExe\1.3\winmm.dll` and `<installpath>\RetailExe\1.3\kwlan.ini` exist and the installed `winmm.dll` SHA-256 matches `SHA256SUMS.txt`.

### 3. Personalize `PlayerName` in `kwlan.ini`
Ask the user what name to use for logs (or use their Windows username if they prefer) and set `PlayerName=<name>` in `<installpath>\RetailExe\1.3\kwlan.ini`. Keep `Enabled=1`, `ServerUrl`, `Room`, and `StunServers` at their values from this repository.

**Done when:** `<installpath>\RetailExe\1.3\kwlan.ini` has `Enabled=1`, the repository's `ServerUrl` and `Room` intact, and the user's `PlayerName`.

### 4. Pre-flight check `Options.ini` resolution
Read `%APPDATA%\Command & Conquer 3 Kane's Wrath\Profiles\*\Options.ini` (if present) and compare `Resolution = W H` against the primary monitor's current resolution. On modern GPUs (especially AMD RDNA 4 and ultrawide displays), non-native fullscreen resolutions trigger `D3DERR_INVALIDCALL`; if mismatched, back up `Options.ini` to `Options.ini.bak` and update `Resolution` to the native desktop width and height (see [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md)).

**Done when:** `Options.ini` matches native display resolution (or no profile exists yet).

### 5. Live connectivity verification
Ask the user to launch **Command & Conquer 3: Kane's Wrath** from Steam and open **Multiplayer → Network**. Within ~1 second, `kwlan` injects live status lines directly into the in-game Network lobby chat (`[kwlan] AWS OK | IP 10.250.0.x | STUN ... | Room: ...`), and typing `!status` in lobby chat prints live peer/P2P/packet counters. Also inspect `<installpath>\RetailExe\1.3\kwlan.log` for:
- `pure-Rust IAT hooks installed on main executable`
- `WebSocket connected`
- `received Welcome` with an assigned `virtual_ip=10.250.0.x`
- `bound virtual LAN UDP socket` on port `8086`

Once both players are in **Multiplayer → Network**, `kwlan` announces `DIRECT P2P active ... | RTT <N>ms` in both the in-game lobby chat and `kwlan.log`, and hosted games appear natively in the LAN lobby.

**Done when:** `received Welcome` and a `10.250.0.x` virtual IP appear in `kwlan.log` and the `kwlan` status banner appears in the in-game Network lobby chat.
