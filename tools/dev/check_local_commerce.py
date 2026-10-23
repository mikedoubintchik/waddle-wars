#!/usr/bin/env python3
"""Run local purchase contracts in a copied project and fresh test save."""
import re
import shutil
import subprocess
import time
from pathlib import Path

from web_preview import GODOT, ROOT, Preview


def main():
    work = ROOT / 'build/shop-local-fixture'
    app = Preview(ROOT, work, GODOT, ROOT / '.godot', local_purchases=True)
    app.sync()
    config = app.project / 'project.godot'
    identity = 'waddle-wars-shop-local-test-' + str(time.time_ns())
    config.write_text(config.read_text().replace(
        'config/custom_user_dir_name="waddle-wars-shop-local"',
        'config/custom_user_dir_name="' + identity + '"').replace(
        'local_test_mode=true', 'local_test_mode=true\nlocal_test_fixture=true'))
    shutil.copytree(ROOT / 'tools/dev/tests', app.project / 'tools/dev/tests', dirs_exist_ok=True)
    for label, arguments in (
        ('import', ['--import']),
        ('test', ['res://tools/dev/tests/local_commerce_test.tscn']),
    ):
        log = work / (label + '.log')
        with log.open('w') as output:
            result = subprocess.run([GODOT, '--headless', '--audio-driver', 'Dummy',
                                     '--path', str(app.project), *arguments],
                                    stdout=output, stderr=subprocess.STDOUT, timeout=300)
        text = log.read_text()
        if result.returncode or 'SCRIPT ERROR:' in text or re.search(r'^ERROR:', text, re.M):
            raise RuntimeError(label + ' failed; see ' + str(log) + '\n' + text[-6000:])
        if label == 'test':
            if not re.search(r'\[local-commerce\] (\d+)/\1 checks passed', text):
                raise RuntimeError('Missing successful fixture completion: ' + str(log))
            print(text.strip())
    print('Isolated fixture passed. Logs: ' + str(work))


if __name__ == '__main__':
    main()
