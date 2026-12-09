#!/usr/bin/env python3
"""Stateless helper for the SquidCtl Omarchy bar plugin.

Reads/writes ~/.config/squidctl/env atomically (exact same format as SquidCtl desktop),
reads live status/telemetry from squid-server.log + nvidia-smi, and controls the
local squid-qwen4 / squid5090 server via ~/Work/models/opencode-squid.sh.
"""

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.request

HOME = os.path.expanduser("~")
CONFIG_DIR = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config"), "squidctl")
ENV_PATH = os.path.join(CONFIG_DIR, "env")
USER_PRESETS_PATH = os.path.join(CONFIG_DIR, "presets.json")
MODELS_DIR = os.path.join(HOME, "Work", "models")
LOG_PATH = os.path.join(MODELS_DIR, "squid-server.log")
ENSURE_SCRIPT = os.path.join(MODELS_DIR, "opencode-squid.sh")

DEFAULT_CFG = {
    "MODEL": "inkblot",
    "UNCENSOR": "1",
    "PRIOR": "auto",
    "CTX": "131072",
    "MAX_OUT": "65536",
    "BASIN": "1",
    "KV": "wht_q4",
    "LOCAL_KV": "wht_q4",
    "N2": "auto",
    "FAST": "1",
    "MTP": "7",
    "DEMOTE": "300",
    "PORT": "8080",
    "SQUID_BASIN_RESIDENT": "2048",
    "SQUID_BASIN_CAP": "8",
    "SQUID_BASIN_ALPHA": "0.25",
    "SQUID_BASIN_COFETCH": "1",
    "SQUID_DSPARK_RING": "16384",
    "SQUID_DRAFT_VOCAB": "auto",
    "SQUID_PREFIX_STORE": "1",
    "SQUID_PREFIX_CACHE_RAM_MB": "4096",
    "SQUID_PREFIX_CACHE_DISK_MB": "16384",
    "SQUID_VISION": "1",
    "SQUID_IMAGE_MAX_TOKENS": "1600",
    "SQUID_HTTP_RECV_TIMEOUT_S": "10",
    "SQUID_HTTP_SEND_TIMEOUT_S": "30",
    "QWEN4_MODE": "nvfp4",
    "QWEN4_KV": "q4",
    "QWEN4_EFFORT": "high",
    "QWEN4_BASIN": "0",
    "QWEN4_VRAM_LAYERS": "0",
    "QWEN4_PLE": "1",
    "QWEN4_MTP": "1",
    "QWEN4_MTP_VOCAB": "98304",
    "QWEN4_DFLASH2": "1",
    "QWEN4_DFLASH2_MODE": "nvfp4",
    "QWEN4_DFLASH2_VOCAB": "98304",
    "QWEN4_LOOKUP": "1",
    "QWEN4_PREFIX_RAM_MB": "2048",
    "QWEN4_PREFIX_DIR": "",
    "QWEN4_TEMP": "1.00",
    "QWEN4_TOP_P": "0.95",
    "QWEN4_MIN_P": "0.00",
    "QWEN4_TOP_K": "20",
    "QWEN4_PRESENCE_PENALTY": "1.00",
    "QWEN4_MAX_THINK_TOKENS": "0",
    "QWEN4_LOOP4HC": "0",
    "QWEN4_LOOP4HC_PASSES": "3",
    "QWEN4_LOOP4HC_SPLIT": "1",
    "QWEN4_LOOP4HC_CD": "0.00",
    "QWEN4_LOOP4HC_MTP_ADAPTER": "1",
    "QWEN4_PREFILL_FP8": "1",
    "QWEN4_MOE_SPEC_BUDGET": "0",
    "QWEN4_PI_LORA": "0",
}

EXPORT_KEYS = {
    "SQUID_BASIN_RESIDENT", "SQUID_BASIN_CAP", "SQUID_BASIN_ALPHA", "SQUID_BASIN_COFETCH",
    "SQUID_DSPARK_RING", "SQUID_DRAFT_VOCAB", "SQUID_PREFIX_STORE",
    "SQUID_PREFIX_CACHE_RAM_MB", "SQUID_PREFIX_CACHE_DISK_MB",
    "SQUID_VISION", "SQUID_IMAGE_MAX_TOKENS",
    "SQUID_HTTP_RECV_TIMEOUT_S", "SQUID_HTTP_SEND_TIMEOUT_S",
}

KNOWN_MODELS = [
    ("qwen4", "qwen4-35b-a3b-squid", "Qwen4 · Standard", "35B MoE · Vision & Coding", "squid-qwen4"),
    ("qwen4-obliterated", "qwen4-35b-a3b-obliterated-squid", "Qwen4 · Uncensored", "DealignAI NVFP4", "squid-qwen4"),
    ("inkblot", "inkblot-2-mini-uncensored-squid", "Inkling · Inkblot", "Recommended · loop-safe", "squid5090"),
    ("caveling", "caveling-2-mini-uncensored-squid", "Inkling · Caveling", "Concise reasoning", "squid5090"),
    ("caveling-hermes", "caveling-2-mini-hermes-squid", "Inkling · Caveling+Hermes", "Coding LoRA baked in", "squid5090"),
    ("hermes", "inkling-2-mini-hermes-squid", "Inkling · Hermes", "Coding LoRA baked in", "squid5090"),
    ("base", "inkling-2-mini-uncensored-squid", "Inkling · Uncensored", "Base + Uncensor LoRA", "squid5090"),
    ("official", "inkling-2-mini-official", "Inkling · Official", "Stock checkpoint", "squid5090"),
]

QWEN4_PRESETS = [
    ("qwen4_daily", "Daily Driver", "128K · High think · DFlash 2"),
    ("qwen4_instant", "Fast Instant Reply", "128K · Thinking off · DFlash 2"),
    ("qwen4_quality", "High Precision", "64K · FP8 + BF16 KV · High think"),
    ("qwen4_ultralong", "Ultra-Long Context", "256K · BasinQSA · High think"),
    ("qwen4_decompile", "Decompile & RE", "128K · Low think ≤2K · 16K cap"),
]

SQUID5090_PRESETS = [
    ("daily", "Daily Driver", "128K · BasinKV · WHT-Q4"),
    ("long_session", "Long Session / Big Repo", "256K · BasinKV · WHT-Q4"),
    ("dense", "Dense Memory", "128K · Dense WHT-Q4"),
    ("zero_loss", "Exact Local Attention", "128K · BasinKV + BF16 SWA"),
]

SERVER_PROC_REGEX = r"(^|/)(squid5090|squid-qwen4) serve "

DEFAULT_RE = re.compile(r'^\s*:\s*"\$\{([A-Z0-9_]+):=((?:\\.|[^}])*)\}"')
EXPORT_RE = re.compile(r'^\s*export\s+([A-Z0-9_]+)="\$\{\1:-((?:\\.|[^}])*)\}"')
PLAIN_RE = re.compile(r'^\s*(?:export\s+)?([A-Z0-9_]+)="?([^\n"]*)"?')


def shell_escape(val: str) -> str:
    return (
        val.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("$", "\\$")
        .replace("`", "\\`")
        .replace("}", "\\}")
        .replace("\n", "")
        .replace("\r", "")
    )


def shell_unescape(val: str) -> str:
    return (
        val.replace("\\}", "}")
        .replace("\\`", "`")
        .replace("\\$", "$")
        .replace('\\"', '"')
        .replace("\\\\", "\\")
    )


def parse_env_text(text: str) -> dict:
    cfg = dict(DEFAULT_CFG)
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        m = DEFAULT_RE.match(line) or EXPORT_RE.match(line) or PLAIN_RE.match(line)
        if not m:
            continue
        k, v = m.group(1), shell_unescape(m.group(2))
        if k in cfg:
            cfg[k] = v
    return cfg


def load_env(env_path: str = ENV_PATH) -> dict:
    if os.path.isfile(env_path):
        with open(env_path, "r", encoding="utf-8", errors="replace") as f:
            return parse_env_text(f.read())
    return dict(DEFAULT_CFG)


def save_env(cfg: dict, env_path: str = ENV_PATH) -> None:
    os.makedirs(os.path.dirname(env_path), exist_ok=True)
    q4 = is_qwen4(str(cfg.get("MODEL", DEFAULT_CFG["MODEL"])))
    lines = [
        "# Managed by squidctl — sourced by ~/Work/models/run-squid.sh",
        "# Explicit command-line env vars (e.g. CTX=262144 run-squid.sh) override these values.",
    ]
    for k in DEFAULT_CFG:
        v = str(cfg.get(k, DEFAULT_CFG[k]))
        if k == "SQUID_PREFIX_STORE" and q4:
            continue
        if k == "PRIOR" and (not v or v == "auto"):
            continue
        if k == "QWEN4_PREFIX_DIR" and not v:
            continue
        if k == "QWEN4_MAX_THINK_TOKENS" and v == "0":
            continue
        qv = shell_escape(v)
        if k in EXPORT_KEYS:
            lines.append(f'export {k}="${{{k}:-{qv}}}"')
        else:
            lines.append(f': "${{{k}:={qv}}}"')
    payload = "\n".join(lines) + "\n"
    fd, tmp_path = tempfile.mkstemp(dir=os.path.dirname(env_path), prefix=".env.tmp.")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(payload)
        os.replace(tmp_path, env_path)
    except Exception:
        if os.path.exists(tmp_path):
            os.remove(tmp_path)
        raise


def is_qwen4(model_id: str, models_dir: str = MODELS_DIR) -> bool:
    if model_id in ("qwen4", "qwen4-35b-a3b", "qwen4-obliterated", "qwen4-35b-a3b-obliterated"):
        return True
    return os.path.isfile(os.path.join(model_id, "qwen4-model.safetensors"))


def discover_models_and_addons(models_dir: str = MODELS_DIR) -> tuple[list[dict], dict]:
    models = []
    seen = set()
    for mid, dname, label, cap, eng in KNOWN_MODELS:
        full = os.path.join(models_dir, dname)
        if os.path.isdir(full):
            seen.add(dname)
            models.append({
                "value": mid,
                "label": label,
                "caption": cap,
                "engine": eng,
                "hasUncensor": os.path.isfile(os.path.join(full, "uncensor.safetensors")),
            })
    if not models:
        models.append({
            "value": "inkblot",
            "label": "Inkling · Inkblot",
            "caption": "Default checkpoint",
            "engine": "squid5090",
            "hasUncensor": False,
        })
    addons = {
        "hasDflash2": os.path.isfile(os.path.join(models_dir, "qwen4-35b-a3b-dflash2", "model.safetensors")),
        "hasLoop4hc": (
            os.path.isfile(os.path.join(models_dir, "loop4hc", "loop4hc_v30_qwen4_35b_zero_lora_fp32.safetensors"))
            or os.path.isfile(os.path.join(models_dir, "loop4hc", "loop4hc_v30_qwen4_35b_zero_lora_bf16.safetensors"))
        ),
        "hasPiLora": os.path.isfile(os.path.join(models_dir, "qwen4-pi-lora", "adapter_model.safetensors")),
    }
    return models, addons


def load_user_presets(engine: str, presets_path: str = USER_PRESETS_PATH) -> list[dict]:
    if not os.path.isfile(presets_path):
        return []
    try:
        with open(presets_path, "r", encoding="utf-8") as f:
            arr = json.load(f)
        out = []
        for item in arr if isinstance(arr, list) else []:
            if item.get("engine") == engine and item.get("id") and item.get("name"):
                out.append({
                    "value": str(item["id"]),
                    "label": str(item["name"]),
                    "caption": str(item.get("summary") or "Saved preset"),
                    "env": str(item.get("env") or ""),
                    "user": True,
                })
        return out
    except Exception:
        return []


def effective_qwen4_drafter(cfg: dict, addons: dict) -> str:
    if cfg["QWEN4_DFLASH2"] != "0" and cfg["QWEN4_LOOP4HC"] == "0" and addons["hasDflash2"]:
        return "dflash2"
    try:
        if int(cfg["QWEN4_MTP"]) > 0:
            return f"mtp_{cfg['QWEN4_MTP']}"
    except ValueError:
        pass
    return "off"


def detect_active_preset(cfg: dict, q4: bool, user_presets: list[dict]) -> tuple[str, str]:
    for up in user_presets:
        if up.get("env"):
            cmp = parse_env_text(up["env"])
            cmp["MODEL"] = cfg["MODEL"]
            if cmp == cfg:
                return up["value"], up["label"]
    if q4:
        base_ok = (
            cfg["QWEN4_VRAM_LAYERS"] == "0"
            and cfg["QWEN4_PLE"] != "0"
            and cfg["QWEN4_MTP"] == "1"
            and cfg["QWEN4_MTP_VOCAB"] == "98304"
            and cfg["QWEN4_DFLASH2"] != "0"
            and cfg["QWEN4_DFLASH2_MODE"] == "nvfp4"
            and cfg["QWEN4_DFLASH2_VOCAB"] == "98304"
            and cfg["QWEN4_LOOKUP"] != "0"
            and cfg["QWEN4_LOOP4HC"] == "0"
            and cfg["QWEN4_PI_LORA"] == "0"
            and cfg["QWEN4_PREFILL_FP8"] != "0"
            and cfg["QWEN4_MOE_SPEC_BUDGET"] == "0"
            and cfg["QWEN4_TEMP"] == "1.00"
            and cfg["QWEN4_TOP_P"] == "0.95"
            and cfg["QWEN4_MIN_P"] == "0.00"
            and cfg["QWEN4_TOP_K"] == "20"
            and cfg["QWEN4_PRESENCE_PENALTY"] == "1.00"
        )
        if base_ok:
            if cfg["CTX"] == "131072" and cfg["QWEN4_BASIN"] == "0" and cfg["QWEN4_MODE"] == "nvfp4" and cfg["QWEN4_KV"] == "q4":
                if cfg["QWEN4_EFFORT"] == "high" and cfg["QWEN4_MAX_THINK_TOKENS"] == "0":
                    return "qwen4_daily", "Daily Driver"
                if cfg["QWEN4_EFFORT"] == "off" and cfg["QWEN4_MAX_THINK_TOKENS"] == "0":
                    return "qwen4_instant", "Fast Instant Reply"
                if cfg["QWEN4_EFFORT"] == "low" and cfg["QWEN4_MAX_THINK_TOKENS"] == "2048" and cfg["MAX_OUT"] == "16384":
                    return "qwen4_decompile", "Decompile & RE"
            if cfg["CTX"] == "65536" and cfg["QWEN4_BASIN"] == "0" and cfg["QWEN4_MODE"] == "fp8" and cfg["QWEN4_KV"] == "bf16" and cfg["QWEN4_EFFORT"] == "high" and cfg["QWEN4_MAX_THINK_TOKENS"] == "0":
                return "qwen4_quality", "High Precision"
            if cfg["CTX"] == "262144" and cfg["QWEN4_BASIN"] != "0" and cfg["QWEN4_MODE"] == "nvfp4" and cfg["QWEN4_KV"] == "q4" and cfg["QWEN4_EFFORT"] == "high" and cfg["QWEN4_MAX_THINK_TOKENS"] == "0":
                return "qwen4_ultralong", "Ultra-Long Context"
        return "custom", "Custom"
    if cfg["FAST"] != "0" and cfg["MTP"] == "7" and cfg["DEMOTE"] == "300":
        n2_ok_daily = (cfg["N2"] == "auto" or cfg["N2"] == "96")
        n2_ok_long = (cfg["N2"] == "auto" or cfg["N2"] == "80")
        n2_ok_zero = (cfg["N2"] == "auto" or cfg["N2"] == "64")
        if cfg["CTX"] == "131072" and cfg["BASIN"] != "0" and cfg["LOCAL_KV"] == "wht_q4" and n2_ok_daily:
            return "daily", "Daily Driver"
        if cfg["CTX"] == "262144" and cfg["BASIN"] != "0" and cfg["LOCAL_KV"] == "wht_q4" and n2_ok_long:
            return "long_session", "Long Session / Big Repo"
        if cfg["CTX"] == "131072" and cfg["BASIN"] == "0" and cfg["KV"] == "wht_q4" and cfg["LOCAL_KV"] == "wht_q4" and cfg["N2"] == "0":
            return "dense", "Dense Memory"
        if cfg["CTX"] == "131072" and cfg["BASIN"] != "0" and cfg["LOCAL_KV"] == "bf16" and n2_ok_zero:
            return "zero_loss", "Exact Local Attention"
    return "custom", "Custom"


def probe_server(port: int) -> str:
    alive = subprocess.run(["pgrep", "-f", SERVER_PROC_REGEX], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    if not alive:
        return "stopped"
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{port}/v1/models", timeout=0.6) as r:
            if r.status == 200:
                return "running"
    except Exception:
        pass
    return "starting"


def query_gpu() -> dict:
    try:
        out = subprocess.check_output(
            ["nvidia-smi", "--query-gpu=temperature.gpu,memory.used,memory.total", "--format=csv,noheader,nounits"],
            text=True, stderr=subprocess.DEVNULL, timeout=1.5,
        ).strip()
        line = out.splitlines()[0]
        temp, used, total = [x.strip() for x in line.split(",")]
        return {"tempC": int(float(temp)), "vramUsedMib": int(float(used)), "vramTotalMib": int(float(total))}
    except Exception:
        return {}


def parse_log_telemetry(log_path: str = LOG_PATH) -> dict:
    info = {
        "valid": False, "isQwen4": False, "ctx": 0, "kv": "", "mode": "",
        "basin": False, "drafter": "", "loop4hc": False, "vision": None,
        "freeVram": "", "cachedExperts": "", "lastTps": "",
    }
    if not os.path.isfile(log_path):
        return info
    try:
        sz = os.path.getsize(log_path)
        with open(log_path, "rb") as f:
            head = f.read(8192).decode("utf-8", errors="replace")
            if sz > 16384:
                f.seek(sz - 16384)
                raw_tail = f.read()
                nl = raw_tail.find(b"\n")
                if nl >= 0 and nl + 1 < len(raw_tail):
                    raw_tail = raw_tail[nl + 1:]
                tail = raw_tail.decode("utf-8", errors="replace")
            else:
                tail = head
        src = head + "\n" + tail
    except Exception:
        return info

    def last_m(pat):
        m = None
        for m in re.finditer(pat, src):
            pass
        return m

    rm = last_m(r"\[req\].*decode=[\d.]+ms \(([\d.]+ tok/s)\)")
    if rm:
        info["lastTps"] = rm.group(1)

    q4m = last_m(r"\[engine\] Qwen4 initialized max_ctx=(\d+)\s*\|\s*kv=([^|]+?)\s*\|.*free VRAM=(\d+ MiB)")
    if q4m:
        info["valid"] = True
        info["isQwen4"] = True
        info["ctx"] = int(q4m.group(1))
        info["kv"] = q4m.group(2).strip()
        info["freeVram"] = q4m.group(3)
        mm = last_m(r"\[weights\] Qwen4-35B-A3B loaded mode=(\S+)")
        if mm:
            info["mode"] = mm.group(1)
        cm = last_m(r"\[dcache\] Qwen4 decode cache:\s*(\d+) host experts cached")
        if cm:
            info["cachedExperts"] = f"{int(cm.group(1)):,} experts"
        dfm = last_m(r"\[dflash2\] Loaded block-8 draft mode=(\S+)")
        mtpm = last_m(r"\[weights\] Qwen4-35B-A3B loaded .*\|\s*MTP=(\S+)")
        if dfm:
            info["drafter"] = "dflash2"
        elif mtpm and mtpm.group(1) != "off":
            info["drafter"] = "mtp"
        else:
            info["drafter"] = "off"
        info["loop4hc"] = last_m(r"\[loop4hc\] Loaded sidecar") is not None
        if last_m(r"\[vision\] Qwen4 vision on:") is not None:
            info["vision"] = True
        elif last_m(r"\[vision\] disabled by SQUID_VISION=0") is not None:
            info["vision"] = False
    else:
        cm = last_m(r"\[engine\] Initialized max_ctx=(\d+)\s*\|\s*kv=(\S+)")
        if cm:
            info["valid"] = True
            info["isQwen4"] = False
            info["ctx"] = int(cm.group(1))
            info["kv"] = cm.group(2)
            info["basin"] = last_m(r"\[basin\] Sparse bulk KV ON") is not None
        bm = last_m(r"\[weights\] Experts:\s*(\d+/\d+ banks in VRAM)")
        if bm:
            info["cachedExperts"] = bm.group(1)
        fm = last_m(r"\[mem\] VRAM free after init:\s*(\d+ MiB)")
        if fm:
            info["freeVram"] = fm.group(1)
    return info


def compute_needs_restart(state: str, cfg: dict, q4: bool, addons: dict, tel: dict) -> bool:
    if state not in ("running", "starting") or not tel.get("valid"):
        return False
    if tel["isQwen4"] != q4:
        return True
    try:
        if tel["ctx"] > 0 and tel["ctx"] != int(cfg["CTX"]):
            return True
    except ValueError:
        pass
    if q4:
        if tel["mode"] and tel["mode"] != cfg["QWEN4_MODE"]:
            return True
        if tel["kv"]:
            r_basin = "basin" in tel["kv"].lower()
            if r_basin != (cfg["QWEN4_BASIN"] != "0"):
                return True
            if not r_basin and not tel["kv"].lower().startswith(cfg["QWEN4_KV"].lower()):
                return True
        eff = effective_qwen4_drafter(cfg, addons)
        eff_kind = "mtp" if eff.startswith("mtp") else eff
        if tel["drafter"] and tel["drafter"] != eff_kind:
            return True
        if tel["loop4hc"] != (cfg["QWEN4_LOOP4HC"] != "0"):
            return True
        if tel["vision"] is not None and tel["vision"] != (cfg["SQUID_VISION"] != "0"):
            return True
    else:
        if tel["basin"] != (cfg["BASIN"] != "0"):
            return True
    return False


def build_status(env_path: str = ENV_PATH, models_dir: str = MODELS_DIR, log_path: str = LOG_PATH, presets_path: str = USER_PRESETS_PATH) -> dict:
    cfg = load_env(env_path)
    q4 = is_qwen4(cfg["MODEL"], models_dir)
    models, addons = discover_models_and_addons(models_dir)
    engine = "squid-qwen4" if q4 else "squid5090"
    user_presets = load_user_presets(engine, presets_path)
    active_preset_id, active_preset_label = detect_active_preset(cfg, q4, user_presets)

    cur_model_label = cfg["MODEL"]
    cur_has_uncensor = False
    for m in models:
        if m["value"] == cfg["MODEL"]:
            cur_model_label = m["label"]
            cur_has_uncensor = bool(m["hasUncensor"])
            break

    try:
        port = int(cfg["PORT"])
    except ValueError:
        port = 8080
    try:
        ctx_k = int(cfg["CTX"]) // 1024
    except ValueError:
        ctx_k = 128

    state = probe_server(port)
    tel = parse_log_telemetry(log_path)
    # Only query nvidia-smi while the server is active so we never wake an idle laptop dGPU from D3cold.
    gpu = query_gpu() if state != "stopped" else {}
    needs_restart = compute_needs_restart(state, cfg, q4, addons, tel)

    builtin = QWEN4_PRESETS if q4 else SQUID5090_PRESETS
    preset_opts = [{"value": pid, "label": name, "caption": cap} for pid, name, cap in builtin]
    for up in user_presets:
        preset_opts.append({"value": up["value"], "label": up["label"], "caption": "Saved · " + up["caption"]})

    effort_opts = [
        {"value": "off", "label": "Off (Instant)", "caption": "No thinking block"},
        {"value": "low", "label": "Low", "caption": "Brief reasoning (fast)"},
        {"value": "high", "label": "High", "caption": "Default balanced reasoning"},
        {"value": "xhigh", "label": "Max (xhigh)", "caption": "Deepest reasoning"},
    ]

    if q4:
        drafter_val = effective_qwen4_drafter(cfg, addons)
        speed_opts = []
        if addons["hasDflash2"] and cfg["QWEN4_LOOP4HC"] == "0":
            speed_opts.append({"value": "dflash2", "label": "DFlash 2 (Fastest)", "caption": "~150–197 tok/s"})
        speed_opts.extend([
            {"value": "mtp_2", "label": "MTP · 2-Step", "caption": "Balanced (~103 tok/s · ~59 w/ Loop4-HC)"},
            {"value": "mtp_3", "label": "MTP · 3-Step (Max)", "caption": "Fastest MTP (~111 tok/s median, 121 peak)"},
            {"value": "mtp_1", "label": "MTP · 1-Step", "caption": "Conservative (~96 tok/s)"},
            {"value": "off", "label": "Off", "caption": "No speculative drafting"},
        ])
    else:
        drafter_val = "hybrid_mtp" if (cfg["FAST"] != "0" and cfg["MTP"] != "0") else ("hybrid_nomtp" if cfg["FAST"] != "0" else "gpu_only")
        speed_opts = [
            {"value": "hybrid_mtp", "label": "Hybrid + MTP (Fastest)", "caption": "~80–91 tok/s"},
            {"value": "hybrid_nomtp", "label": "Hybrid (No MTP)", "caption": "CPU+GPU without drafting"},
            {"value": "gpu_only", "label": "GPU-Only", "caption": "~12 tok/s"},
        ]

    return {
        "ok": True,
        "state": state,
        "running": state == "running",
        "starting": state == "starting",
        "isQwen4": q4,
        "model": cfg["MODEL"],
        "modelLabel": cur_model_label,
        "ctxK": ctx_k,
        "port": port,
        "apiUrl": f"http://127.0.0.1:{port}/v1",
        "activePreset": active_preset_id,
        "activePresetLabel": active_preset_label,
        "effort": cfg["QWEN4_EFFORT"],
        "speed": drafter_val,
        "piLora": cfg["QWEN4_PI_LORA"] != "0",
        "loop4hc": cfg["QWEN4_LOOP4HC"] != "0",
        "vision": cfg["SQUID_VISION"] != "0",
        "uncensor": cfg["UNCENSOR"] != "0",
        "hasUncensor": cur_has_uncensor,
        "ssdCache": cfg["QWEN4_PREFIX_DIR"],
        "addons": addons,
        "needsRestart": needs_restart,
        "telemetry": {
            "freeVram": tel["freeVram"],
            "cachedExperts": tel["cachedExperts"],
            "lastTps": tel["lastTps"],
            "gpuTempC": gpu.get("tempC", 0),
            "gpuVramUsedMib": gpu.get("vramUsedMib", 0),
            "gpuVramTotalMib": gpu.get("vramTotalMib", 0),
        },
        "options": {
            "model": models,
            "preset": preset_opts,
            "effort": effort_opts if q4 else [],
            "speed": speed_opts,
        },
    }


def apply_preset_to_cfg(cfg: dict, preset_id: str, presets_path: str = USER_PRESETS_PATH) -> dict:
    if preset_id == "qwen4_daily":
        cfg.update({"CTX": "131072", "MAX_OUT": "16384", "QWEN4_MODE": "nvfp4", "QWEN4_KV": "q4", "QWEN4_EFFORT": "high",
                    "QWEN4_BASIN": "0", "QWEN4_VRAM_LAYERS": "0", "QWEN4_PLE": "1",
                    "QWEN4_MTP": "1", "QWEN4_MTP_VOCAB": "98304", "QWEN4_DFLASH2": "1",
                    "QWEN4_DFLASH2_MODE": "nvfp4", "QWEN4_DFLASH2_VOCAB": "98304", "QWEN4_LOOKUP": "1",
                    "QWEN4_LOOP4HC": "0", "QWEN4_PI_LORA": "0", "QWEN4_PREFILL_FP8": "1", "QWEN4_MOE_SPEC_BUDGET": "0",
                    "QWEN4_TEMP": "1.00", "QWEN4_TOP_P": "0.95", "QWEN4_MIN_P": "0.00",
                    "QWEN4_TOP_K": "20", "QWEN4_PRESENCE_PENALTY": "1.00", "QWEN4_MAX_THINK_TOKENS": "0"})
    elif preset_id == "qwen4_instant":
        cfg.update({"CTX": "131072", "MAX_OUT": "16384", "QWEN4_MODE": "nvfp4", "QWEN4_KV": "q4", "QWEN4_EFFORT": "off",
                    "QWEN4_BASIN": "0", "QWEN4_VRAM_LAYERS": "0", "QWEN4_PLE": "1",
                    "QWEN4_MTP": "1", "QWEN4_MTP_VOCAB": "98304", "QWEN4_DFLASH2": "1",
                    "QWEN4_DFLASH2_MODE": "nvfp4", "QWEN4_DFLASH2_VOCAB": "98304", "QWEN4_LOOKUP": "1",
                    "QWEN4_LOOP4HC": "0", "QWEN4_PI_LORA": "0", "QWEN4_PREFILL_FP8": "1", "QWEN4_MOE_SPEC_BUDGET": "0",
                    "QWEN4_TEMP": "1.00", "QWEN4_TOP_P": "0.95", "QWEN4_MIN_P": "0.00",
                    "QWEN4_TOP_K": "20", "QWEN4_PRESENCE_PENALTY": "1.00", "QWEN4_MAX_THINK_TOKENS": "0"})
    elif preset_id == "qwen4_quality":
        cfg.update({"CTX": "65536", "MAX_OUT": "16384", "QWEN4_MODE": "fp8", "QWEN4_KV": "bf16", "QWEN4_EFFORT": "high",
                    "QWEN4_BASIN": "0", "QWEN4_VRAM_LAYERS": "0", "QWEN4_PLE": "1",
                    "QWEN4_MTP": "1", "QWEN4_MTP_VOCAB": "98304", "QWEN4_DFLASH2": "1",
                    "QWEN4_DFLASH2_MODE": "nvfp4", "QWEN4_DFLASH2_VOCAB": "98304", "QWEN4_LOOKUP": "1",
                    "QWEN4_LOOP4HC": "0", "QWEN4_PI_LORA": "0", "QWEN4_PREFILL_FP8": "1", "QWEN4_MOE_SPEC_BUDGET": "0",
                    "QWEN4_TEMP": "1.00", "QWEN4_TOP_P": "0.95", "QWEN4_MIN_P": "0.00",
                    "QWEN4_TOP_K": "20", "QWEN4_PRESENCE_PENALTY": "1.00", "QWEN4_MAX_THINK_TOKENS": "0"})
    elif preset_id == "qwen4_ultralong":
        cfg.update({"CTX": "262144", "MAX_OUT": "16384", "QWEN4_MODE": "nvfp4", "QWEN4_KV": "q4", "QWEN4_EFFORT": "high",
                    "QWEN4_BASIN": "1", "QWEN4_VRAM_LAYERS": "0", "QWEN4_PLE": "1",
                    "QWEN4_MTP": "1", "QWEN4_MTP_VOCAB": "98304", "QWEN4_DFLASH2": "1",
                    "QWEN4_DFLASH2_MODE": "nvfp4", "QWEN4_DFLASH2_VOCAB": "98304", "QWEN4_LOOKUP": "1",
                    "QWEN4_LOOP4HC": "0", "QWEN4_PI_LORA": "0", "QWEN4_PREFILL_FP8": "1", "QWEN4_MOE_SPEC_BUDGET": "0",
                    "QWEN4_TEMP": "1.00", "QWEN4_TOP_P": "0.95", "QWEN4_MIN_P": "0.00",
                    "QWEN4_TOP_K": "20", "QWEN4_PRESENCE_PENALTY": "1.00", "QWEN4_MAX_THINK_TOKENS": "0"})
    elif preset_id == "qwen4_decompile":
        cfg.update({"CTX": "131072", "MAX_OUT": "16384", "QWEN4_MODE": "nvfp4", "QWEN4_KV": "q4",
                    "QWEN4_EFFORT": "low", "QWEN4_BASIN": "0", "QWEN4_VRAM_LAYERS": "0", "QWEN4_PLE": "1",
                    "QWEN4_MTP": "1", "QWEN4_MTP_VOCAB": "98304", "QWEN4_DFLASH2": "1",
                    "QWEN4_DFLASH2_MODE": "nvfp4", "QWEN4_DFLASH2_VOCAB": "98304", "QWEN4_LOOKUP": "1",
                    "QWEN4_LOOP4HC": "0", "QWEN4_PI_LORA": "0", "QWEN4_PREFILL_FP8": "1", "QWEN4_MOE_SPEC_BUDGET": "0",
                    "QWEN4_TEMP": "1.00", "QWEN4_TOP_P": "0.95", "QWEN4_MIN_P": "0.00",
                    "QWEN4_TOP_K": "20", "QWEN4_PRESENCE_PENALTY": "1.00", "QWEN4_MAX_THINK_TOKENS": "2048"})
    elif preset_id == "daily":
        cfg.update({"CTX": "131072", "BASIN": "1", "KV": "wht_q4", "LOCAL_KV": "wht_q4",
                    "N2": "auto", "FAST": "1", "MTP": "7", "DEMOTE": "300",
                    "SQUID_BASIN_RESIDENT": "2048", "SQUID_BASIN_CAP": "8",
                    "SQUID_BASIN_ALPHA": "0.25", "SQUID_BASIN_COFETCH": "1", "SQUID_DSPARK_RING": "16384"})
    elif preset_id == "long_session":
        cfg.update({"CTX": "262144", "BASIN": "1", "KV": "wht_q4", "LOCAL_KV": "wht_q4",
                    "N2": "80", "FAST": "1", "MTP": "7", "DEMOTE": "300",
                    "SQUID_BASIN_RESIDENT": "2048", "SQUID_BASIN_CAP": "8",
                    "SQUID_BASIN_ALPHA": "0.25", "SQUID_BASIN_COFETCH": "1", "SQUID_DSPARK_RING": "16384"})
    elif preset_id == "dense":
        cfg.update({"CTX": "131072", "BASIN": "0", "KV": "wht_q4", "LOCAL_KV": "wht_q4",
                    "N2": "0", "FAST": "1", "MTP": "7", "DEMOTE": "300",
                    "SQUID_DSPARK_RING": "16384"})
    elif preset_id == "zero_loss":
        cfg.update({"CTX": "131072", "BASIN": "1", "KV": "wht_q4", "LOCAL_KV": "bf16",
                    "N2": "64", "FAST": "1", "MTP": "7", "DEMOTE": "300",
                    "SQUID_BASIN_RESIDENT": "2048", "SQUID_BASIN_CAP": "8",
                    "SQUID_BASIN_ALPHA": "0.25", "SQUID_BASIN_COFETCH": "1", "SQUID_DSPARK_RING": "16384"})
    else:
        for eng in ("squid-qwen4", "squid5090"):
            for up in load_user_presets(eng, presets_path):
                if up["value"] == preset_id and up.get("env"):
                    cur_model = cfg["MODEL"]
                    cfg = parse_env_text(up["env"])
                    cfg["MODEL"] = cur_model
                    return cfg
    return cfg


def apply_setting(key: str, value: str, env_path: str = ENV_PATH, presets_path: str = USER_PRESETS_PATH) -> None:
    cfg = load_env(env_path)
    if key == "model":
        cfg["MODEL"] = value
    elif key == "preset":
        cfg = apply_preset_to_cfg(cfg, value, presets_path)
    elif key == "effort" and value in ("off", "low", "high", "xhigh"):
        cfg["QWEN4_EFFORT"] = value
    elif key == "speed":
        if value == "dflash2":
            cfg["QWEN4_DFLASH2"] = "1"
            cfg["QWEN4_LOOP4HC"] = "0"
        elif value.startswith("mtp_"):
            raw_k = value.split("_", 1)[1]
            try:
                k_int = int(raw_k)
            except ValueError:
                raise ValueError(f"Invalid MTP depth: {value}")
            if not (0 <= k_int <= 7):
                raise ValueError(f"MTP depth out of range [0, 7]: {k_int}")
            cfg["QWEN4_DFLASH2"] = "0"
            cfg["QWEN4_MTP"] = str(k_int)
        elif value == "off":
            cfg["QWEN4_DFLASH2"] = "0"
            cfg["QWEN4_MTP"] = "0"
        elif value == "hybrid_mtp":
            cfg["FAST"] = "1"
            cfg["MTP"] = "7"
        elif value == "hybrid_nomtp":
            cfg["FAST"] = "1"
            cfg["MTP"] = "0"
        elif value == "gpu_only":
            cfg["FAST"] = "0"
            cfg["MTP"] = "0"
    elif key == "piLora":
        cfg["QWEN4_PI_LORA"] = "1" if value in ("1", "true", "on") else "0"
    elif key == "loop4hc":
        cfg["QWEN4_LOOP4HC"] = "1" if value in ("1", "true", "on") else "0"
    elif key == "vision":
        cfg["SQUID_VISION"] = "1" if value in ("1", "true", "on") else "0"
    elif key == "uncensor":
        cfg["UNCENSOR"] = "1" if value in ("1", "true", "on") else "0"
    save_env(cfg, env_path)


def stop_server_sync() -> bool:
    subprocess.run(["pkill", "-f", SERVER_PROC_REGEX], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for tick in range(40):
        alive = subprocess.run(["pgrep", "-f", SERVER_PROC_REGEX], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
        if not alive:
            return True
        if tick == 31:
            subprocess.run(["pkill", "-KILL", "-f", SERVER_PROC_REGEX], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(0.25)
    return False


def start_server_async(env_path: str = ENV_PATH) -> tuple[bool, str]:
    if not os.path.isfile(ENSURE_SCRIPT):
        return False, f"Launcher script not found: {ENSURE_SCRIPT}"
    cfg = load_env(env_path)
    env = os.environ.copy()
    env["SQUID_TOOL"] = "lan"
    env["SQUID_PORT"] = str(cfg.get("PORT", "8080"))
    subprocess.Popen(
        [ENSURE_SCRIPT, "__ensure"],
        env=env,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    return True, ""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--status", action="store_true")
    ap.add_argument("--set", nargs=2, metavar=("KEY", "VALUE"))
    ap.add_argument("--power", choices=["on", "off", "restart"])
    ap.add_argument("--env-path", default=ENV_PATH)
    ap.add_argument("--models-dir", default=MODELS_DIR)
    ap.add_argument("--log-path", default=LOG_PATH)
    ap.add_argument("--presets-path", default=USER_PRESETS_PATH)
    args = ap.parse_args()

    action_err = ""
    if args.set:
        try:
            apply_setting(args.set[0], args.set[1], args.env_path, args.presets_path)
        except ValueError as e:
            print(json.dumps({"ok": False, "error": str(e)}))
            sys.exit(1)
    elif args.power == "off":
        if not stop_server_sync():
            action_err = "Engine did not exit within 10 seconds"
    elif args.power == "on":
        ok, err = start_server_async(args.env_path)
        if not ok:
            action_err = err
    elif args.power == "restart":
        if not stop_server_sync():
            action_err = "Engine did not exit within 10 seconds"
        else:
            ok, err = start_server_async(args.env_path)
            if not ok:
                action_err = err

    if action_err:
        print(json.dumps({"ok": False, "error": action_err}))
        sys.exit(1)

    print(json.dumps(build_status(args.env_path, args.models_dir, args.log_path, args.presets_path)))


if __name__ == "__main__":
    main()
