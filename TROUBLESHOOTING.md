# Troubleshooting

## Launch crash: `Direct3D error 0x8876086c (D3DERR_INVALIDCALL)`
Kane's Wrath's 32-bit Direct3D 9 renderer fails `CreateDevice` on some modern GPUs/ultrawide displays when `Options.ini` requests a non-native fullscreen resolution.
1. Check current primary resolution (`System.Windows.Forms.Screen::PrimaryScreen.Bounds`).
2. Edit `%APPDATA%\Command & Conquer 3 Kane's Wrath\Profiles\<Profile>\Options.ini` and set `Resolution = <width> <height>` to native resolution (keeping a `.bak` copy).
3. Alternative: add `-win -xres 1920 -yres 1080` in Steam → Kane's Wrath → Properties → Launch Options.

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
If anything fails (launch crash, missing `Welcome`, stuck on `WS_RELAY`, or no peer visible in the Network lobby), run:
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\upload-logs.ps1 -Note "short description of what happened"
```
What it collects (and nothing else):
- `kwlan.log` (capped under 380 KB), `kwlan.ini`, installed `winmm.dll` SHA-256, and `RetailExe\1.3` file listing
- GPU/display mode and `%APPDATA%\Command & Conquer 3 Kane's Wrath\Profiles\*\Options.ini`
- Running `cnc3*` processes, Windows Firewall profile state, TCP 443 reachability to the signaling host, and recent 24h `cnc3ep1` Windows Application crash events

Pass `-DryRun` to write the exact report to `%TEMP%` for inspection without uploading. Uploads go over HTTPS to a **write-only** S3 bucket (only the host can read them; objects expire automatically after 30 days). Share the printed `Key:` with the host.

## Clean Uninstall
Delete these three files from `<installpath>\RetailExe\1.3\`:
- `winmm.dll`
- `kwlan.ini`
- `kwlan.log`

No system files or registry keys are modified by the shim.
