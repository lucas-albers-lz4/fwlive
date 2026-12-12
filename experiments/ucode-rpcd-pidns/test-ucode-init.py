#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Host proof with ucode as PID 1 and a popen descendant tree."""

import importlib.util
import json
import os
from pathlib import Path
import shlex
import shutil
import signal
import subprocess
import tempfile
import time

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('pidns_test', HERE / 'test-read-nft.py')
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)


def verify(work):
    ucode = shutil.which(os.environ.get('UCODE_BIN', 'ucode')) or ''
    assert os.path.isabs(ucode) and os.access(ucode, os.X_OK), 'UCODE_BIN must be an absolute executable path'
    modules = os.environ.get('UCODE_MODULE_DIR', '')
    assert '\n' not in ucode and '\n' not in modules and ' ' not in ucode
    fixture = work / 'fixture'
    (work / 'fixture.c').write_text(base.FIXTURE)
    subprocess.run(['cc', '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2',
                    str(work / 'fixture.c'), '-o', str(fixture)], check=True)
    script = work / 'nft-ucode'
    script.write_text(f'''#!{ucode}{' -L' + modules if modules else ''}
import {{ popen }} from 'fs';
if (length(ARGV) != 2 || ARGV[0] != 'list' || ARGV[1] != 'ruleset')
    exit(90);
let stream = popen({json.dumps(shlex.join([str(fixture), 'list', 'ruleset']))}, 'r');
if (!stream) exit(91);
let output = stream.read(4096);
if (stream.close() != 0) exit(92);
print(output);
''')
    script.chmod(0o755)
    binaries = []
    for name, deadline in [('timeout', 1200), ('owner', 10000)]:
        binary = work / name
        subprocess.run(['cc', '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2',
                        f'-DNFT_PATH="{script}"', f'-DDEADLINE_MS={deadline}',
                        str(HERE / 'read-nft.c'), '-o', str(binary)], check=True)
        binaries.append(binary)
    ready = work / 'ready'
    res = subprocess.run([binaries[0]], env=base.environment('ok', ready),
                         capture_output=True, timeout=3)
    assert (res.returncode, res.stdout) == (0, b'fixture ruleset\n'), res

    def tree(reader):
        def locate():
            if not ready.is_file():
                return None
            children = Path(f'/proc/{reader}/task/{reader}/children').read_text().split()
            if len(children) != 1:
                return None
            init = children[0]
            identity = base.namespace(init)
            if not identity or len(base.members(identity)) < 3:
                return None
            # A shell may exec the fixture directly. Check both fixture
            # processes rather than counting an optional intermediary.
            if sum(os.path.realpath(f'/proc/{pid}/exe') == str(fixture.resolve())
                   for pid in base.members(identity)) < 2:
                return None
            status = Path(f'/proc/{init}/status').read_text().splitlines()
            assert any(line.split()[-1] == '1' for line in status if line.startswith('NSpid:'))
            assert os.path.samefile(f'/proc/{init}/exe', ucode)
            return identity
        return base.wait_for(locate)

    with subprocess.Popen([binaries[0]], env=base.environment('hang', ready),
                          stdout=subprocess.PIPE) as reader:
        identity = tree(reader.pid)
        started = time.monotonic()
        assert reader.communicate(timeout=3)[0] == b''
        assert reader.returncode == 124
        base.wait_for(lambda: not base.members(identity))
        assert time.monotonic() - started < 3

    pidfile = work / 'reader.pid'
    with subprocess.Popen(['python3', '-c', '''
import subprocess, sys
from pathlib import Path
p = subprocess.Popen([sys.argv[1]], stdout=subprocess.DEVNULL)
path = Path(sys.argv[2])
tmp = path.with_suffix('.tmp')
tmp.write_text(str(p.pid))
tmp.replace(path)
p.wait()
''', binaries[1], pidfile], env=base.environment('hang', ready)) as launcher:
        reader = base.wait_for(lambda: int(pidfile.read_text()) if pidfile.is_file() else 0)
        identity = tree(reader)
        started = time.monotonic()
        launcher.kill()
        assert launcher.wait(timeout=3) == -signal.SIGKILL
        base.wait_for(lambda: not base.members(identity))
        assert time.monotonic() - started < 3
    print('PASS ucode PID 1: fixed argv, timeout and owner death remove the namespace')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix='fwlive-ucode-pidns-') as directory:
        verify(Path(directory))
