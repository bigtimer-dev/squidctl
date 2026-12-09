import json
import os
import sys
import tempfile
import unittest
from unittest import mock

PLUGIN_DIR = os.path.abspath(
    os.path.join(os.path.dirname(__file__), "..", "omarchy-plugin", "squidctl.panel")
)
sys.path.insert(0, PLUGIN_DIR)
import squidctl_helper as helper  # noqa: E402


class SquidctlHelperTests(unittest.TestCase):
    def test_brace_escaping_roundtrip(self):
        with tempfile.TemporaryDirectory() as td:
            env_path = os.path.join(td, "env")
            cfg = dict(helper.DEFAULT_CFG)
            cfg["MODEL"] = "qwen4"
            cfg["QWEN4_PREFIX_DIR"] = "/tmp/a}b$c\"d"
            helper.save_env(cfg, env_path)
            with open(env_path, "r", encoding="utf-8") as f:
                raw = f.read()
            self.assertNotIn("SQUID_PREFIX_STORE", raw)
            self.assertIn("\\}", raw)
            parsed = helper.parse_env_text(raw)
            self.assertEqual(parsed["QWEN4_PREFIX_DIR"], '/tmp/a}b$c"d')

    def test_qwen4_preset_detection_checks_advanced_fields(self):
        cfg = dict(helper.DEFAULT_CFG)
        cfg["MODEL"] = "qwen4"
        cfg["MAX_OUT"] = "16384"
        pid, _ = helper.detect_active_preset(cfg, True, [])
        self.assertEqual(pid, "qwen4_daily")

        cfg["QWEN4_MOE_SPEC_BUDGET"] = "12"
        pid2, _ = helper.detect_active_preset(cfg, True, [])
        self.assertEqual(pid2, "custom")

        cfg = helper.apply_preset_to_cfg(cfg, "qwen4_decompile")
        self.assertEqual(cfg["QWEN4_EFFORT"], "low")
        self.assertEqual(cfg["QWEN4_MAX_THINK_TOKENS"], "2048")
        self.assertEqual(cfg["QWEN4_MOE_SPEC_BUDGET"], "0")
        pid3, _ = helper.detect_active_preset(cfg, True, [])
        self.assertEqual(pid3, "qwen4_decompile")

    def test_mtp_validation(self):
        with tempfile.TemporaryDirectory() as td:
            env_path = os.path.join(td, "env")
            with self.assertRaises(ValueError):
                helper.apply_setting("speed", "mtp_9", env_path=env_path)
            with self.assertRaises(ValueError):
                helper.apply_setting("speed", "mtp_abc", env_path=env_path)
            helper.apply_setting("speed", "mtp_2", env_path=env_path)
            cfg = helper.load_env(env_path)
            self.assertEqual(cfg["QWEN4_MTP"], "2")
            self.assertEqual(cfg["QWEN4_DFLASH2"], "0")

    def test_restart_fails_cleanly_when_stop_fails(self):
        with mock.patch.object(helper, "stop_server_sync", return_value=False), \
             mock.patch.object(helper, "start_server_async") as start_mock, \
             mock.patch("sys.argv", ["squidctl_helper.py", "--power", "restart"]):
            with self.assertRaises(SystemExit) as cm:
                helper.main()
            self.assertEqual(cm.exception.code, 1)
            start_mock.assert_not_called()

    def test_start_server_missing_script(self):
        with tempfile.TemporaryDirectory() as td:
            env_path = os.path.join(td, "env")
            with mock.patch.object(helper, "ENSURE_SCRIPT", os.path.join(td, "missing.sh")):
                ok, err = helper.start_server_async(env_path)
                self.assertFalse(ok)
                self.assertIn("not found", err)


if __name__ == "__main__":
    unittest.main()
