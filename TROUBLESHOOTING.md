# Troubleshooting

## Windows Defender flags `winmm.dll` (exit code `0xC0000906` or missing `winmm.dll`)
Because `winmm.dll` is an unsigned locally compiled 32-bit Rust proxy DLL, Windows Defender's ML heuristic (`Bearfoos.B!ml` / `Wacatac`) can intermittently false-positive and quarantine it.
1. Open **Windows Security → Virus & threat protection → Manage settings → Exclusions → Add an exclusion → Folder**.
2. Add `<installpath>\RetailExe\1.3` (typically `C:\Program Files (x86)\Steam\steamapps\common\Command and Conquer 3 - Kane's Wrath\RetailExe\1.3`).
3. Re-run `install-20p-setup.ps1` and verify `winmm.dll` SHA-256 matches `SHA256SUMS.txt`.

## Launch crash: `Direct3D error 0x8876086c (D3DERR_INVALIDCALL)`
Kane's Wrath's 32-bit Direct3D 9 renderer fails `CreateDevice` on some modern GPUs/ultrawide displays when `Options.ini` requests a non-native fullscreen resolution.
1. Check current primary resolution (`System.Windows.Forms.Screen::PrimaryScreen.Bounds`).
2. Edit `%APPDATA%\Command & Conquer 3 Kane's Wrath\Profiles\<Profile>\Options.ini` and set `Resolution = <width> <height>` to native resolution (keeping a `.bak` copy).
3. Alternative: add `-win -xres 1920 -yres 1080` in Steam → Kane's Wrath → Properties → Launch Options.

## 20-Player Map / Desync Issues
- **Map not visible in Custom Maps:** Re-run `install-20p-setup.ps1` to verify `kw_massive_4x_20p.map` is in `%APPDATA%\Command & Conquer 3 Kane's Wrath\Maps\kw_massive_4x_20p\` and registered under the current user's `%APPDATA%` path in `MapCache.ini`.
- **Mid-game out-of-memory crash on 20P map:** Verify `cnc3ep1.dat` has 4GB Large Address Aware enabled (`install-20p-setup.ps1` prints `[OK] cnc3ep1.dat is already 4GB Large Address Aware`).
- **Multiplayer out-of-sync (desync):** Confirm both players have the **exact same `winmm.dll` SHA-256** and identical `OptimizeEngine=1`, `MpFillExtraSlots=1`, `AllowMpSpeed=0`, `BanSuperweapons=0`, and `AiDifficulty=4` in `kwlan.ini`.

## Connection diagnostics (`kwlan.log`)
All runtime telemetry writes to `<installpath>\RetailExe\1.3\kwlan.log`. For deep debugging, set these keys in `kwlan.ini` and relaunch:
```ini
LogLevel=trace
LogPackets=1
```
- **Missing `WebSocket connected`:** Verify `ServerUrl` starts with `wss://` and outbound TCP 443 is reachable.
- **Shows `WS_RELAY` instead of `DIRECT_P2P`:** One peer is behind a symmetric NAT or strict UDP firewall; gameplay still works automatically over the WebSocket fallback, though enabling outbound UDP or UPnP reduces latency.
- **No peer visible in Network lobby:** Confirm both players have the exact same `Room=` value in `kwlan.ini` and both have entered **Multiplayer → Network**.

## Upload Diagnostic Logs to the Host (Write-Only S3)
If anything fails, run:
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\upload-logs.ps1 -Note "short description of what happened"
```
Pass `-DryRun` to write the exact report to `%TEMP%` without uploading. Share the printed `Key:` with the host.

## Clean Uninstall
1. Delete `winmm.dll`, `kwlan.ini`, and `kwlan.log` from `<installpath>\RetailExe\1.3\`.
2. Optionally restore `cnc3ep1.dat.orig.bak` over `cnc3ep1.dat` to revert the 4GB LAA patch.
3. Optionally delete `%APPDATA%\Command & Conquer 3 Kane's Wrath\Maps\kw_massive_4x_20p`.
