"""Local tests using a simulated sysfs LED and a jsonfilter stub."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class BridgeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir = Path(self.tmp.name)
        self.led = self.dir / "led"
        self.led.mkdir()
        for name, value in {
            "multi_index": "red green blue", "multi_intensity": "20 10 30",
            "brightness": "50", "trigger": "none",
        }.items():
            (self.led / name).write_text(value + "\n")
        stub = self.dir / "jsonfilter"
        stub.write_text("""#!/usr/bin/env python3
import json, sys
try:
    value = json.loads(sys.argv[2])
    for key in sys.argv[4][2:].split('.'):
        value = value[key]
    if isinstance(value, (dict, list)):
        print(json.dumps(value))
    else:
        print(value)
except (ValueError, KeyError, TypeError):
    pass
""")
        stub.chmod(0o755)
        self.config = self.dir / "config"
        self.config.write_text(
            "MQTT_HOST=localhost\nMQTT_USERNAME=test\nMQTT_PASSWORD=test\n"
            f"RGB_LED='{self.led}'\nSTATE_FILE='{self.dir}/state.json'\n"
            "CHANNEL_ORDER=grb\n"
        )
        self.env = dict(os.environ, PATH=f"{self.dir}:{os.environ['PATH']}",
                        ROUTER_RGB_CONFIG=str(self.config), ROUTER_RGB_LIBRARY_ONLY="1")

    def apply(self, payload):
        return subprocess.run(
            ["sh", "-c", '. "$1"; apply_command "$2"', "sh",
             str(ROOT / "bridge.sh"), json.dumps(payload)],
            env=self.env, capture_output=True, text=True
        )

    def test_color_brightness_and_restore(self):
        self.assertEqual(self.apply({"state": "ON", "brightness": 32,
                                     "color": {"r": 1, "g": 2, "b": 3}}).returncode, 0)
        self.assertEqual((self.led / "multi_intensity").read_text().strip(), "2 1 3")
        self.assertEqual(self.apply({"state": "OFF"}).returncode, 0)
        self.assertEqual((self.led / "brightness").read_text().strip(), "0")
        saved = json.loads((self.dir / "state.json").read_text())
        self.assertEqual(saved["brightness"], 32)
        result = subprocess.run(["sh", "-c", '. "$1"; LAST_BRIGHTNESS=32; apply_command \'{"state":"ON"}\'', "sh",
                                 str(ROOT / "bridge.sh")], env=self.env)
        self.assertEqual(result.returncode, 0)
        self.assertEqual((self.led / "brightness").read_text().strip(), "32")

    def test_invalid_commands_do_not_write(self):
        for payload in ({"brightness": 256}, {"brightness": -1},
                        {"color": {"r": 1, "g": 2}}, {"state": "INVALID"}):
            with self.subTest(payload=payload):
                self.assertNotEqual(self.apply(payload).returncode, 0)
                self.assertEqual((self.led / "brightness").read_text().strip(), "50")
                self.assertFalse((self.dir / "state.json").exists())

    def test_rgb_order(self):
        self.config.write_text(self.config.read_text().replace("CHANNEL_ORDER=grb", "CHANNEL_ORDER=rgb"))
        self.assertEqual(self.apply({"color": {"r": 4, "g": 5, "b": 6}}).returncode, 0)
        self.assertEqual((self.led / "multi_intensity").read_text().strip(), "4 5 6")


if __name__ == "__main__":
    unittest.main()
