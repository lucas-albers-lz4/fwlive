#!/usr/bin/env python3
"""Run the actual inline poll authorization code with synthetic ubus grants.

FWLIVE_UCODE and FWLIVE_UCODE_LIB select a host ucode with the fs module.
The ubus and legacy modules are isolated test doubles, not installed RPC proof.
"""
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
RPCD = ROOT / 'openwrt-feed/luci-app-fwlive/root/usr/libexec/rpcd/fwlive'
UCODE = os.environ.get('FWLIVE_UCODE', 'ucode')
LIB = os.environ.get('FWLIVE_UCODE_LIB')
LIMIT = 128 * 1024
SID = '0123456789abcdef0123456789abcdef'


def main():
    text = RPCD.read_text()
    code = text.split("_poll_args=$(ucode -S -e '\n", 1)[1].split("\n\t' \"$LEGACY_POLL_SERIES\"", 1)[0]
    with tempfile.TemporaryDirectory(prefix='fwlive-request-budget-') as tmp:
        d = Path(tmp)
        (d / 'ubus.uc').write_text('''
import { open } from "fs";
export function connect() {
    if (getenv("TEST_CONNECT") == "fail") return null;
    return { call: (obj, method, args) => {
        const f = open(getenv("TEST_CALLS"), "a");
        f.write(sprintf("%J\\n", args)); f.close();
        if (getenv("TEST_GRANT") == "missing") return {};
        return { access: !(getenv("TEST_GRANT") == "deny-" + args.object) };
    } };
};
''')
        (d / 'legacy.uc').write_text('''
return { authorize: (conn, sid, series) => {
    if (sid != "0123456789abcdef0123456789abcdef") exit(1);
    return { kind: "fixture", series };
} };
''')
        cmd = [UCODE, '-L', str(d)]
        if LIB:
            cmd += ['-L', LIB]
        cmd += ['-S', '-e', code]
        env = dict(os.environ, TEST_CALLS=str(d / 'calls'))

        def run(data, grant='allow', series='', connect='ok'):
            (d / 'calls').write_text('')
            result = subprocess.run(cmd + [series, str(d / 'legacy.uc')], input=data,
                                    capture_output=True,
                                    env=dict(env, TEST_GRANT=grant, TEST_CONNECT=connect), timeout=5)
            calls = [json.loads(line) for line in (d / 'calls').read_text().splitlines()]
            return result, calls

        base = json.dumps({'ubus_rpc_session': SID, 'addresses': ['2000']}, separators=(',', ':')).encode()
        p, calls = run(base)
        assert p.returncode == 0 and json.loads(p.stdout) == {'addresses': ['2000']}, (p.returncode, p.stderr)
        assert [(c['object'], c['function'], c['ubus_rpc_session']) for c in calls] == [
            ('fwlive', 'poll', SID), ('log', 'read', SID)]
        for series in ('23.05', '24.10'):
            p, calls = run(base, 'deny-log', series)
            assert p.returncode == 3 and json.loads(p.stdout) == {
                'addresses': ['2000'], 'source': {'kind': 'fixture', 'series': series}}
            assert len(calls) == 2 and all(c['ubus_rpc_session'] == SID for c in calls)
        for grant, status, count in [('deny-fwlive', 2, 1), ('deny-log', 2, 2), ('missing', 1, 1)]:
            p, calls = run(base, grant)
            assert p.returncode == status and not p.stdout and len(calls) == count
        p, calls = run(base, connect='fail')
        assert p.returncode == 1 and not p.stdout and not calls
        p, calls = run(b'{')
        assert p.returncode != 0 and not p.stdout and not calls
        p, calls = run(b'{}')
        assert p.returncode == 2 and not p.stdout and not calls
        p, calls = run(base + b' ' * (LIMIT - len(base)))
        assert p.returncode == 0 and len(calls) == 2, (p.returncode, p.stderr)
        p, calls = run(base + b' ' * (LIMIT + 1 - len(base)))
        assert p.returncode == 1 and not p.stdout and not calls
        multibyte = json.dumps({'ubus_rpc_session': SID, 'addresses': ['é' * 80]}, ensure_ascii=False, separators=(',', ':')).encode()
        p, calls = run(multibyte + b' ' * (LIMIT - len(multibyte)))
        assert p.returncode == 0 and len(calls) == 2
        p, calls = run(multibyte + b' ' * (LIMIT + 1 - len(multibyte)))
        assert p.returncode == 1 and not calls
        print('PASS actual poll authorization: byte cap, grants, synthetic legacy branches')


if __name__ == '__main__':
    main()
