# KW-Extreme (64-Bit C&C Skirmish Prototype — Milestone 2)

Standalone 64-bit Vulkan/DX12 Command & Conquer skirmish engine supporting **1,000 vs 1,000 bases** and **100,000–1,000,000 units**. Automatically reads authentic 3D `W3DMesh` models, `DDS` textures, and `cnc3.csf` strings directly from your local Steam install of *Command & Conquer 3: Kane's Wrath* (with built-in fallback meshes if not installed).

## Run
Double-click `kw-extreme.exe` (zero external DLLs required).
Pass `--kw-dir "<path>"` only if your Steam Kane's Wrath folder isn't auto-detected.

## Controls
- **WASD / Arrows / Right-Drag:** Pan camera
- **Mouse Wheel:** Strategic Zoom (close-up 3D KW models ↔ continental orbital view)
- **Left-Click / Left-Drag:** Select units (hold `Shift` to add) or place selected building
- **Right-Click:** Move / Attack-Move selected units (or set rally if none selected; cancels building placement)
- **Sidebar / Hotkeys `Q E Z X C V`:** Place Power Plant, Refinery (+free Armed Harvester), War Factory, Airfield, Sentry Tower, Tesla Coil (hold `Shift` to chain-place)
- **Unit Buttons:** Left-click `+1`, Shift-click `+5`, Right-click toggles `INF` auto-repeat
- **Minimap:** Left-click/drag to jump camera; Right-click to order selected units
- **`H`:** Jump to your Construction Yard HQ
- **`Ctrl+1..9` / `1..9`:** Save / recall control groups
- **`F1`–`F5` (or sidebar bottom buttons):** `F1` Skirmish (25v25 bases) | `F2` 100k | `F3` 250k | `F4` 500k | `F5` 1,000,000 units
- **`Space` / `[` / `]`:** Pause / speed (`0.25x`–`8x`) | **`Tab`:** Toggle Auto / Icons / 3D KW Models | **`F`:** +20k wave
