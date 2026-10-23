"""Focused launcher guards; all process starts mocked, no emulator operations."""
from pathlib import Path
import contextlib
import io
import os
import tempfile
import unittest
from unittest.mock import patch, Mock

import launch


class LauncherTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.android = self.home / '.android'
        avd = self.android / 'avd/existing.avd'
        avd.mkdir(parents=True)
        (avd / 'config.ini').write_text('AvdId=existing\n')
        (avd.parent / 'existing.ini').write_text('path=' + str(avd) + '\n')
        self.sdk = self.home / 'sdk'
        executable = self.sdk / 'emulator/emulator'
        executable.parent.mkdir(parents=True)
        executable.write_text('fixture-only')
        executable.chmod(0o700)
        self.args = ['--enable-metal-argument-buffers', '--avd', 'existing', '--sdk', str(self.sdk)]

    def test_explicit_opt_in_required(self):
        with patch.object(launch.subprocess, 'Popen') as child, contextlib.redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit) as error:
                launch.main(['--avd', 'existing'])
            self.assertEqual(error.exception.code, 2)
            child.assert_not_called()

    def test_only_existing_avd_and_safe_name(self):
        with patch.dict(os.environ, {}, clear=True):
            self.assertTrue(launch.existing_avd('existing', self.android).is_dir())
            for name in ('missing', '../existing', '.', 'space name'):
                with self.assertRaises(ValueError):
                    launch.existing_avd(name, self.android)

    def test_process_detection_ignores_unrelated_tools(self):
        text = ' 42 /sdk/emulator/emulator\n43 /sdk/emulator/qemu/darwin-aarch64/qemu-system-aarch64\n44 /tools/emulator-review\n45 /Applications/Android Studio.app/Contents/MacOS/studio\n'
        self.assertEqual(launch.emulator_pids(text), [42, 43])

    def test_injection_is_local_and_no_other_environment_changes(self):
        inherited = {'KEEP': 'unchanged'}
        actual = launch.launch_environment(Path('/fixture/helper.dylib'), inherited)
        self.assertEqual(inherited, {'KEEP': 'unchanged'})
        self.assertEqual(actual, {'KEEP': 'unchanged', 'WW_EMULATOR_METAL_ARGUMENT_BUFFERS': '1',
                                 'ANDROID_EMUGL_VERBOSE': '1', 'DYLD_INSERT_LIBRARIES': '/fixture/helper.dylib'})
        with self.assertRaises(ValueError):
            launch.launch_environment(Path('/fixture/helper.dylib'), {'DYLD_INSERT_LIBRARIES': 'other'})

    def run_main(self, refusal=None, returncode=7, embedded=False):
        child = Mock()
        child.wait.return_value = returncode
        env = {'ANDROID_USER_HOME': str(self.android)}
        args = self.args + (['--embedded'] if embedded else [])
        with patch.dict(os.environ, env, clear=True), patch.object(launch.platform, 'system', return_value='Darwin'), \
             patch.object(launch.platform, 'machine', return_value='arm64'), \
             patch.object(launch, 'require_no_emulator', side_effect=refusal) as guard, \
             patch.object(launch, 'verified_build', return_value=True), \
             patch.object(launch, 'build') as build, \
             patch.object(launch.subprocess, 'Popen', return_value=child) as spawn, \
             patch.object(launch.signal, 'signal'), contextlib.redirect_stdout(io.StringIO()), \
             contextlib.redirect_stderr(io.StringIO()):
            if refusal:
                with self.assertRaises(SystemExit) as error:
                    launch.main(args)
                self.assertEqual(error.exception.code, 1)
                build.assert_not_called()
                spawn.assert_not_called()
                return
            result = launch.main(args)
            self.assertEqual(guard.call_count, 2)
            build.assert_not_called()
            command = spawn.call_args.args[0]
            expected = [str(self.sdk.resolve() / 'emulator/emulator'), '-avd', 'existing',
                        '-gpu', 'host', '-no-snapshot-load', '-no-snapshot-save', '-no-boot-anim',
                        '-no-audio', '-memory', '2048', '-cores', '4']
            if embedded:
                expected += ['-qt-hide-window', '-grpc-use-token', '-idle-grpc-timeout', '300']
            self.assertEqual(command, expected)
            self.assertNotIn('-wipe-data', command)
            self.assertTrue(spawn.call_args.kwargs['start_new_session'])
            self.assertEqual(spawn.call_args.kwargs['env'], {
                **env, 'WW_EMULATOR_METAL_ARGUMENT_BUFFERS': '1', 'ANDROID_EMUGL_VERBOSE': '1',
                'DYLD_INSERT_LIBRARIES': str(launch.DEFAULT_OUTPUT / launch.LIBRARY)})
            self.assertEqual(dict(os.environ), env)
            return result

    def test_running_emulator_refuses_before_build_or_launch(self):
        self.run_main(ValueError('Emulator already running'))

    def test_existing_build_launches_only_emulator_and_preserves_exit(self):
        self.assertEqual(self.run_main(), 7)

    def test_embedded_uses_authenticated_studio_flags_and_preserves_guards(self):
        self.assertEqual(self.run_main(embedded=True), 7)

    def test_embedded_running_emulator_still_refuses_before_launch(self):
        self.run_main(ValueError('Emulator already running'), embedded=True)

    def test_signal_exit_maps_to_shell_status(self):
        self.assertEqual(self.run_main(returncode=-15), 143)


if __name__ == '__main__':
    unittest.main()
