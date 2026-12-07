# SquidCtl

Desktop control panel for `squid-qwen4` and `squid5090` on Omarchy: switch between the recommended presets per engine (from `USAGE_AND_RECOMMENDATIONS.txt`, including **Decompile & Code Understanding** for `squid-qwen4`), choose local checkpoints (`Qwen4-35B-A3B`, `Qwen4-35B-A3B Uncensored (DealignAI)`, `Inkblot-2-Mini`, `Caveling-2-Mini`, `Inkling-2-Mini`, or any folder in `~/Work/models/`), tune engine & sampling variables (including Qwen4 DFlash 2 block-8 drafter with lossless Block Verification, Ada FP8 Tensor Core prefill `QWEN4_PREFILL_FP8`, optional cache-aware MoE-Spec CPU budget `QWEN4_MOE_SPEC_BUDGET`, host-MoE MTP, Prompt Lookup, PrefixStore RAM/disk cache, `QWEN4_PRESENCE_PENALTY`, `QWEN4_MAX_THINK_TOKENS`, `QWEN4_MIN_P`, and vision controls), and start/restart the local server.

Settings are saved atomically to `~/.config/squidctl/env`, which `~/Work/models/run-squid.sh` sources automatically (while keeping explicit CLI environment variable overrides working).

## Build, test, and install

```sh
./bin/build
./bin/test
install -m 755 build/squidctl ~/.local/bin/squidctl
```

## Keyboard shortcuts

| Key | Action |
|---|---|
| `1` – `5` | Select recommendation preset (Qwen4: Daily Driver, Fast Instant Reply, High-Precision FP8+BF16 KV, Ultra-Long 256K BasinQSA, Decompile & Code Understanding; Inkling `1`–`4`: Daily Driver, Long-Session 256K, Strictly Dense, Zero-Loss SWA) |
| `Space` / `Ctrl+R` | Save and restart the active engine (`squid-qwen4` / `squid5090`) |
| `Ctrl+S` | Save settings to `~/.config/squidctl/env` |
| `S` | Start or stop the active engine |
| `L` | Toggle Variables / Server Log view |
| `?` | Toggle keyboard shortcut overlay |
| `Q` | Quit (prompts if there are unsaved changes) |
