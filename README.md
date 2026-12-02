# SquidCtl

Desktop control panel for `squid5090-8gb` on Omarchy: switch between the four recommended presets from `USAGE_AND_RECOMMENDATIONS.txt`, choose local checkpoints (`Ex0bit/Inkblot-2-mini`, `Caveling-2-Mini`, `Inkling-2-Mini`, or any folder in `~/Work/models/`), tune engine variables, and start/restart the local server.

Settings are saved atomically to `~/.config/squidctl/env`, which `~/Work/models/run-squid.sh` sources automatically (while keeping explicit CLI environment variable overrides working).

## Build, test, and install

```sh
./bin/build
./bin/test
./bin/install
```

## Keyboard shortcuts

| Key | Action |
|---|---|
| `1` – `4` | Select recommendation preset (Daily Driver, Long-Session 256K, Strictly Dense, Zero-Loss SWA) |
| `Space` / `Ctrl+R` | Save and restart `squid5090` |
| `Ctrl+S` | Save settings to `~/.config/squidctl/env` |
| `S` | Start or stop `squid5090` |
| `L` | Toggle Variables / Server Log view |
| `?` | Toggle keyboard shortcut overlay |
| `Q` | Quit (prompts if there are unsaved changes) |
