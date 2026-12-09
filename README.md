# SquidCtl

Desktop control panel for `squid-qwen4` and `squid5090` on Omarchy:

![SquidCtl Quick Settings](docs/screenshots/quick-settings.png)

- **2-step sidebar (`1. Model` → `2. Preset`):** Groups local checkpoints into **Qwen4-35B-A3B** (`Standard`, `Uncensored`) and **Inkling-2-Mini** (`Inkblot`, `Caveling`, `Caveling + Hermes`, `Hermes`, `Uncensored`, `Official`) with an inline variant selector, built-in presets, and **custom saved user presets** (`~/.config/squidctl/presets.json`).
- **3 focused tabs (`Quick Settings`, `Advanced`, `Server Log`):** Keeps everyday controls in plain English up front, moves low-level quantization/cache/sampling/network knobs into a searchable **Advanced** tab, and highlights errors, warnings, and `[req]` lines in an auto-scrolling **Server Log** tab.
- **Explicit active, disabled & conflict states:** Checks add-on availability on disk (`DFlash 2`, `Loop4-HC`, `Loop4-HC MTP Adapter`, `Pi Coding LoRA`), unifies mutually exclusive controls (`DFlash 2` vs `MTP k=1/2/3` vs `Off`; `BasinKV` vs `Dense VRAM`), shows live **8 GB VRAM Fit** estimates, warns on conflicts with one-click fixes, and tracks **Running vs. Pending Restart** drift.
- **Native SSD Prefix Cache picker & API tools:** Browse for a persistent `.q4kv` cache folder via native `FolderDialog`, copy the OpenAI-compatible API URL, or run a one-click **Test** request from the header.

Settings are saved atomically to `~/.config/squidctl/env`, which `~/Work/models/run-squid.sh` sources automatically (while keeping explicit CLI environment variable overrides working).

## Screenshots

### Advanced Settings (with Search & Precision Controls)
![SquidCtl Advanced Settings](docs/screenshots/advanced.png)

### Live Server Log
![SquidCtl Server Log](docs/screenshots/server-log.png)

## Build, test, and install

```sh
./bin/build
./bin/test
install -m 755 build/squidctl ~/.local/bin/squidctl
```

## Omarchy bar plugin (`squidctl.panel`)

An Omarchy Shell bar widget is included in [omarchy-plugin/squidctl.panel](omarchy-plugin/squidctl.panel) with a server On/Off switch, live GPU/VRAM & tok/s stats, quick Model/Preset/Thinking/Speed/Add-on controls, API URL copy, and one-click launch into full SquidCtl:

```sh
cp -r omarchy-plugin/squidctl.panel ~/.config/omarchy/plugins/squidctl.panel
omarchy-plugin-validate ~/.config/omarchy/plugins/squidctl.panel
omarchy-restart-shell
```

## Keyboard shortcuts

| Key | Action |
|---|---|
| `1` – `5` | Select built-in preset (Qwen4: Daily Driver, Fast Instant Reply, High Precision, Ultra-Long Context, Decompile & Reverse Engineering; Inkling `1`–`4`: Daily Driver, Long Session / Big Repo, Dense Memory, Exact Local Attention) |
| `Space` / `Ctrl+R` | Save and start/restart the active engine (`squid-qwen4` / `squid5090`) |
| `Ctrl+S` | Save settings to `~/.config/squidctl/env` |
| `S` | Start or stop the active engine |
| `L` | Toggle Server Log view |
| `?` | Toggle keyboard shortcut overlay |
| `Q` | Quit (prompts if there are unsaved changes) |
