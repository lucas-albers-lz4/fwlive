#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Offline metadata-stage checks with inert package data and a fake apk tool."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
TOOL = ROOT / 'scripts/lib/repack-poll-runtime.py'
FAKE = r'''#!/usr/bin/env python3
import json, os, pathlib, sys
args=sys.argv[1:]
assert args.pop(0)=='--allow-untrusted'
cmd=args.pop(0)
if cmd=='adbdump':
 assert args[:2]==['--format','json']; print(pathlib.Path(args[2]).read_text())
elif cmd=='extract':
 assert args[0]=='--destination'; pathlib.Path(args[1],'data').write_text('inert')
elif cmd=='mkpkg':
 info={}; scripts={}; out=None
 while args:
  key=args.pop(0); value=args.pop(0)
  if key=='--info':
   name, data=value.split(':',1)
   info[name]=data.split() if name in ('depends','provides','install-if') else data
  elif key=='--script':
   name, path=value.split(':',1); scripts[name]=pathlib.Path(path).read_text()
  elif key=='--files': pass
  elif key=='--output': out=pathlib.Path(value)
  else: raise SystemExit(2)
 info['installed-size']=12; info['hashes']='newhash'
 paths=json.loads(os.environ['FAKE_PATHS'])
 if os.environ.get('FAKE_MUTATE')=='1': paths[0]['files'][0]['mtime']+=1
 if os.environ.get('FAKE_NONDETERMINISTIC')=='1': info['hashes']=str(out)
 out.write_text(json.dumps({'info':info,'paths':paths,'scripts':scripts},sort_keys=True))
else: raise SystemExit(2)
'''


def main():
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        apk = root / 'apk'
        apk.write_text(FAKE)
        apk.chmod(0o700)
        app = root / 'app.apk'
        runtime = root / 'runtime.apk'
        paths = [{'files': [{'name': 'data', 'mtime': 100, 'hash': 'abc'}]}]
        base_app = {'info': {'name': 'luci-app-fwlive', 'version': '0.1.61-r3', 'arch': 'noarch', 'depends': ['libc']}}
        base_runtime = {'info': {'name': 'fwlive-poll-runtime', 'version': '1-r1', 'arch': 'x86_64',
                                 'depends': ['libc'], 'installed-size': 12, 'hashes': 'oldhash'},
                        'paths': paths, 'scripts': {'post-install': '#!/bin/sh\nexit 0\n'}}

        def run(app_data=base_app, runtime_data=base_runtime, arch='x86_64', extra=None, existing=False):
            app.write_text(json.dumps(app_data))
            runtime.write_text(json.dumps(runtime_data))
            output = root / 'out.apk'
            if output.exists():
                output.unlink()
            if existing:
                output.write_text('preexisting')
            before = runtime.read_bytes()
            env = dict(os.environ, FAKE_PATHS=json.dumps(paths), **(extra or {}))
            result = subprocess.run(['python3', str(TOOL), str(apk), str(app), str(runtime), arch, str(output)],
                                    env=env, capture_output=True, text=True, timeout=10)
            assert runtime.read_bytes() == before
            return result, output

        result, output = run()
        assert result.returncode == 0, result.stderr
        assert sorted(json.loads(output.read_text())['info']['install-if']) == ['libc', 'luci-app-fwlive=0.1.61-r3']
        failures = [
            ({'info': {**base_app['info'], 'name': 'not-fwlive'}}, base_runtime, 'x86_64', None, False),
            (base_app, base_runtime, 'aarch64_generic', None, False),
            ({'info': {**base_app['info'], 'depends': ['fwlive-poll-runtime']}}, base_runtime, 'x86_64', None, False),
            ({'info': {**base_app['info'], 'depends': ['fwlive-poll-runtime-any>=1']}}, base_runtime, 'x86_64', None, False),
            (base_app, {**base_runtime, 'info': {**base_runtime['info'], 'install-if': ['libc']}}, 'x86_64', None, False),
            (base_app, {**base_runtime, 'paths': [{'files': [{'name': 'data'}]}]}, 'x86_64', None, False),
            (base_app, base_runtime, 'x86_64', {'FAKE_MUTATE': '1'}, False),
            (base_app, base_runtime, 'x86_64', {'FAKE_NONDETERMINISTIC': '1'}, False),
            (base_app, base_runtime, 'x86_64', None, True),
        ]
        for case in failures:
            result, output = run(*case)
            assert result.returncode != 0, case
            assert not output.exists() or (case[-1] and output.read_text() == 'preexisting'), case
        print('PASS deterministic runtime metadata and rejection checks')


if __name__ == '__main__':
    main()
