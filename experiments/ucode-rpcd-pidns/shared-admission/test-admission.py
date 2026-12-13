#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check the shared dispatch and descriptor lifetime with inert host readers."""

import json
from pathlib import Path
import shlex
import subprocess
import tempfile


with tempfile.TemporaryDirectory() as temporary:
    work = Path(temporary)
    source = Path(__file__).with_name('fw1500shared').read_text()
    plugin = work / 'plugin'
    plugin.write_text(source.replace('cd /tmp/fw1504', 'cd ' + shlex.quote(temporary)))
    plugin.chmod(0o700)
    for method in ('rules', 'resolve'):
        reader = work / ('reader-' + method)
        reader.write_text(f'#!/bin/sh\necho {method}\nread -r unused\n')
        reader.chmod(0o700)

    def call(method):
        return subprocess.run([plugin, 'call', method], text=True,
                              capture_output=True, input='\n', timeout=2)

    listing = subprocess.check_output([plugin, 'list'], text=True)
    assert json.loads(listing) == {'rules': {}, 'resolve': {'addresses': []}}
    invalid = call('unknown')
    assert invalid.returncode and not invalid.stdout
    assert not (work / 'slot-one').exists()

    workers = []
    try:
        for method in ('rules', 'resolve'):
            reader = subprocess.Popen([plugin, 'call', method], text=True,
                                      stdin=subprocess.PIPE, stdout=subprocess.PIPE)
            workers.append(reader)
            assert reader.stdout.readline().strip() == method
        for method in ('rules', 'resolve'):
            busy = call(method)
            assert busy.returncode == 0 and json.loads(busy.stdout) == {'busy': True}
        workers[1].communicate(input='\n', timeout=2)
        assert workers[1].returncode == 0 and workers[0].poll() is None
        assert call('resolve').stdout == 'resolve\n'
    finally:
        for reader in workers:
            if reader.poll() is None:
                reader.terminate()
            reader.communicate(timeout=2)

    assert call('rules').stdout == 'rules\n'
    (work / 'slot-one').unlink()
    (work / 'slot-one').mkdir()
    broken = call('resolve')
    assert broken.returncode and not broken.stdout
    print('PASS shared slots, fixed methods, recovery and fail-closed slot open')
