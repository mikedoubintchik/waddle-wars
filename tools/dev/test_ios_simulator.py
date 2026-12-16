import contextlib
import io
import json
import unittest
from unittest.mock import patch

from ios_simulator import main


OLD_DEVICE = "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA"
QA_DEVICE = "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB"


def fixture(*entries):
    runtimes, devices = [], {}
    for platform, version, udid, available in entries:
        identifier = f"com.apple.CoreSimulator.SimRuntime.{platform}-{version.replace('.', '-')}"
        runtimes.append({"identifier": identifier, "version": version, "isAvailable": available})
        devices[identifier] = [{"udid": udid, "state": "Booted", "isAvailable": True}]
    return {"runtimes": runtimes, "devices": devices}


OLD = ("iOS", "26.5", OLD_DEVICE, True)
QA = ("iOS", "27.2.1", QA_DEVICE, True)


class IosSimulatorTest(unittest.TestCase):
    def setUp(self):
        self.inventory = self.enterContext(patch("ios_simulator.subprocess.check_output"))
        self.run_command = self.enterContext(patch("ios_simulator.subprocess.run"))
        self.run_command.return_value.returncode = 0

    def check_failure(self, args, reason, code=1):
        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr), self.assertRaises(SystemExit) as raised:
            main(args)
        self.assertEqual(raised.exception.code, code)
        self.assertIn(reason, stderr.getvalue())
        self.run_command.assert_not_called()

    def test_missing_runtime_rejects_old_non_ios_and_unavailable_runtimes(self):
        self.inventory.return_value = json.dumps(fixture(OLD, ("tvOS", "27.2", QA_DEVICE, True),
                                                          ("iOS", "27.1", QA_DEVICE, False)))
        self.check_failure(["--device", OLD_DEVICE, "boot"], "No available iOS 27.x")
        self.inventory.assert_called_once_with(["xcrun", "simctl", "list", "-j"], text=True)

    def test_old_requested_device_does_not_fall_back(self):
        self.inventory.return_value = json.dumps(fixture(OLD, QA))
        self.check_failure(["--device", OLD_DEVICE, "launch", "com.example.test"], "requested device")

    def test_validated_device_is_used_for_each_operation(self):
        self.inventory.return_value = json.dumps(fixture(OLD, QA))
        args = ["--device", QA_DEVICE.lower()]
        with contextlib.redirect_stdout(io.StringIO()) as stdout:
            self.assertEqual(main([*args, "check"]), 0)
        self.assertEqual(stdout.getvalue().strip(), QA_DEVICE)
        self.run_command.assert_not_called()
        for action, params, expected in (
            ("bootstatus", [], ["bootstatus", QA_DEVICE, "-b"]),
            ("install", ["app with spaces.app"], ["install", QA_DEVICE, "app with spaces.app"]),
            ("launch", ["com.example.test"], ["launch", QA_DEVICE, "com.example.test"]),
            ("screenshot", ["qa.png"], ["io", QA_DEVICE, "screenshot", "qa.png"]),
        ):
            with self.subTest(action=action):
                self.assertEqual(main([*args, action, *params]), 0)
                self.run_command.assert_called_with(["xcrun", "simctl", *expected], check=False)

    def test_rejects_non_uuid_and_device_creation_before_reading_inventory(self):
        self.check_failure(["--device", "booted", "boot"], "must be a simulator UUID", code=2)
        self.check_failure(["--device", QA_DEVICE, "create"], "invalid choice", code=2)
        self.inventory.assert_not_called()
