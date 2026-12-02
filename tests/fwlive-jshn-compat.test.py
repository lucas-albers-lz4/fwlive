#!/usr/bin/env python3
"""Exercise production RPC paths with real, matched libubox jshn pairs."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PREFIX = Path(os.environ.get('FWLIVE_JSHN_PREFIX', Path.home() / '.cache/fwlive-jshn'))
RPC = ROOT / 'openwrt-feed/luci-app-fwlive/root/usr/libexec/rpcd/fwlive'
RELEASES = ('23.05', '24.10', '25.12')


def main():
    busybox = shutil.which('busybox')
    assert busybox, 'busybox required'
    source = Path(os.environ.get('FWLIVE_RPCD_TEST_SOURCE', RPC)).read_text()
    assert 'FWLIVE_JSHN_SH' in source, 'library path must be overridable without rewriting production source'
    assert '/usr/share/libubox/jshn.sh' in source
    for release in RELEASES:
        pair = PREFIX / release
        assert (pair / 'bin/jshn').is_file(), f'Install real jshn: scripts/install-host-jshn.sh --all ({release} missing)'
        assert (pair / 'share/jshn.sh').is_file(), f'{release}: missing matched helper'
        with tempfile.TemporaryDirectory(prefix='fwlive-compat-') as tmp:
            work = Path(tmp)
            libexec = work / 'libexec'
            shutil.copytree(RPC.parent.parent, libexec)
            plugin = libexec / 'rpcd/fwlive'
            # Host BusyBox may prefer its nslookup applet over PATH fixtures.
            # Override only in this harness using the host external env.
            # BusyBox ash also prefers its logger applet over PATH; intercept
            # it so poll-cap causes are observable without rewriting jshn.sh.
            text = (
                'nslookup() { /usr/bin/env nslookup "$@"; }\n'
                'logger() { printf "%s\\n" "$*" >> "$LOGGER_LOG"; }\n'
                + source
            )
            plugin.write_text(text)
            bindir = work / 'bin'
            bindir.mkdir()
            # Only OS services are stubbed; JSON binary and shell library are real.
            lookup_log = work / 'lookups'
            logger_log = work / 'logger'
            stubs = {
                'nslookup': '''#!/bin/sh
printf "%s\\n" "$*" >> "$LOOKUP_LOG"
case "$1" in
    192.0.2.3) printf "Server:\\t\\t127.0.0.1\\nAddress:\\t127.0.0.1:53\\n\\nNon-authoritative answer:\\n37.191.152.204.in-addr.arpa\\tcanonical name = 37.32-27.191.152.204.in-addr.arpa\\n37.32-27.191.152.204.in-addr.arpa\\tname = zeus-pub2.kernel.org\\n" ;;
    192.0.2.1) printf "1.2.0.192.in-addr.arpa name = v4.example.\\nAddress: 192.0.2.1\\n" ;;
    2001:db8::1) printf "Server: 2001:db8::53\\nAddress: 2001:db8::53#53\\n\\n1.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.8.b.d.0.1.0.0.2.ip6.arpa name = v6-bind.example.\\n" ;;
    2001:db8::2) printf "Server:\\t\\t2001:db8::53\\nAddress:\\t2001:db8::53#53\\n\\nAddress 1: 2001:db8::2 v6-busybox.example.\\n" ;;
    *) printf "1.2.0.192.in-addr.arpa name = host.example.\\nAddress: %s\\n" "$1" ;;
esac
''',
                # Production passes native `-t 5` before the call, so the JSON
                # argument is now $6. The dedicated rpcd test pins full argv.
                'ubus': '#!/bin/sh\nprintf "%s" "$6" > "$POLL_REQUEST"\nexit 1\n',
                # This fixture exercises jshn after authorization.
                'ucode': '#!/bin/sh\nexec /bin/cat\n',
                'logger': '#!/bin/sh\nprintf "%s\\n" "$*" >> "$LOGGER_LOG"\n',
            }
            for name, body in stubs.items():
                path = bindir / name
                path.write_text(body)
                path.chmod(0o755)
            env = dict(os.environ, PATH=f'{bindir}:{pair / "bin"}:/usr/bin:/bin',
                       LOOKUP_LOG=str(lookup_log), POLL_REQUEST=str(work / 'poll'),
                       LOGGER_LOG=str(logger_log),
                       FWLIVE_JSHN_SH=str(pair / 'share/jshn.sh'),
                       FWLIVE_ADAPTIVE='1',
                       FWLIVE_ADAPTIVE_STATE_FILE=str(work / 'adaptive-state.json'),
                       FWLIVE_ADAPTIVE_OFF_FILE=str(work / 'adaptive-off-absent'))

            def run(method, data, plugin=plugin, env=env, release=release):
                result = subprocess.run([busybox, 'sh', '-eu', str(plugin), 'call', method],
                                        input=data, text=True, capture_output=True, env=env, timeout=15)
                assert result.returncode == 0, (release, method, data, result.stderr)
                return json.loads(result.stdout)

            for data in ('not-json{{{', '{', ''):
                assert run('resolve', data) == {'names': {}, 'error': 'invalid_input'}, (release, data)
            for data in ('{}', '{"addresses":[]}', '{"addresses":null}', '{"addresses":"bad"}'):
                assert run('resolve', data) == {'names': {}}, (release, data)
            resolved = run('resolve', '{"addresses":["192.0.2.1"]}')
            assert resolved == {'names': {'192.0.2.1': 'v4.example'}}, (release, resolved, lookup_log.read_text() if lookup_log.exists() else 'no lookup')
            # Exercise IPv4 and both IPv6 nslookup response formats through
            # the complete production resolve path. Distinct names catch a
            # result-key mix-up; logged argv pins the queried addresses.
            lookup_log.unlink(missing_ok=True)
            address_pair = ['192.0.2.1', '2001:db8::1', '2001:db8::2']
            correlated = run('resolve', json.dumps({'addresses': address_pair}))
            assert correlated == {'names': {
                '192.0.2.1': 'v4.example',
                '2001:db8::1': 'v6-bind.example',
                '2001:db8::2': 'v6-busybox.example',
            }}, (release, correlated)
            assert lookup_log.read_text().splitlines() == address_pair, (
                release, lookup_log.read_text())
            rfc2317 = run('resolve', json.dumps({'addresses': ['192.0.2.3']}))
            assert rfc2317 == {'names': {'192.0.2.3': 'zeus-pub2.kernel.org'}}, (release, rfc2317)
            # G4 / RESOLVE_MAX=32: 33 successful addresses must return 32 names.
            assert 'RESOLVE_MAX=32' in source, (release, 'rpcd resolve cap drifted')
            many_addresses = [f'192.0.2.{index}' for index in range(1, 34)]
            capped = run('resolve', json.dumps({'addresses': many_addresses}))
            assert len(capped.get('names', {})) == 32, (release, capped)
            assert '192.0.2.33' not in capped.get('names', {}), (release, capped)
            assert capped.get('truncated') is True, (release, capped)
            # Repeats must not consume a lookup slot (#772 / #828).
            lookup_log.unlink(missing_ok=True)
            dups = run('resolve', json.dumps({'addresses': ['192.0.2.1'] * 33}))
            assert dups == {'names': {'192.0.2.1': 'v4.example'}}, (release, dups)
            hits = lookup_log.read_text().count('192.0.2.1') if lookup_log.exists() else 0
            assert hits == 1, (release, hits)

            # Force the wall-clock guard after the first lookup. Redefine
            # fwlive_adaptive_clock_cs after it is sourced so an NTP-style
            # date shim cannot hide a missing budget check.
            budget_plugin = libexec / 'rpcd/fwlive-budget'
            clock_stub = (
                'fwlive_adaptive_clock_cs() {\n'
                '  if [ -f "$CLOCK_STATE" ]; then IFS= read -r CLOCK_CALLS < "$CLOCK_STATE" || CLOCK_CALLS=0; else CLOCK_CALLS=0; fi\n'
                '  CLOCK_CALLS=$((CLOCK_CALLS + 1))\n'
                '  printf "%s\\n" "$CLOCK_CALLS" > "$CLOCK_STATE"\n'
                '  case "$CLOCK_CALLS" in 1|2) printf "10000\\n";; *) printf "10600\\n";; esac\n'
                '}\n'
            )
            marker = '. "$ADAPTIVE_SH"\n'
            assert text.count(marker) == 1, (release, 'adaptive source marker drifted')
            budget_plugin.write_text(text.replace(marker, marker + clock_stub, 1))
            budget_plugin.chmod(0o755)
            env['CLOCK_STATE'] = str(work / 'clock-calls')
            budgeted = run(
                'resolve',
                json.dumps({'addresses': ['192.0.2.1', '192.0.2.2']}),
                plugin=budget_plugin,
            )
            assert budgeted == {'names': {'192.0.2.1': 'v4.example'}, 'truncated': True}, (release, budgeted)

            assert run('resolve', json.dumps({'addresses': ['bad', '192.0.2.1', '2001:db8::1']})) == {
                'names': {'192.0.2.1': 'v4.example', '2001:db8::1': 'v6-bind.example'}}
            # Non-string elements must be skipped; later valid IPs still resolve
            # and skipped types do not set truncated (#501).
            mixed = run('resolve', json.dumps({
                'addresses': ['192.0.2.1', 5, None, True, '198.51.100.2']}))
            assert mixed == {
                'names': {'192.0.2.1': 'v4.example', '198.51.100.2': 'host.example'}
            }, (release, mixed)
            lookup_log.unlink()
            assert run('resolve', json.dumps({'addresses': ['192.0.2.1\n192.0.2.2']})) == {'names': {}}
            assert not lookup_log.exists(), 'newline must not become two valid addresses'
            named_causes = ('jshn_missing', 'jshn_lib_missing', 'invalid_input')
            for data, expected in [('not-json{{{', 50), ('{}', 50), ('{"addresses":[]}', 50),
                                   ('{"addresses":["500"]}', 500), ('{"addresses":["0"]}', 50), ('{"addresses":["0005"]}', 5), ('{"addresses":["999999999999999999999"]}', 2000)]:
                logger_log.write_text('')
                got = run('poll', data)
                assert got.get('log') == [] and got.get('error') == 'log_read_failed', (release, data, got)
                assert got.get('error') not in named_causes, (release, data, got)
                assert got.get('adaptive') == 1, (release, got)
                assert got.get('messages_received') == 0, (release, got)
                assert json.loads((work / 'poll').read_text())['lines'] == expected
                logged = logger_log.read_text() if logger_log.exists() else ''
                if data == 'not-json{{{':
                    assert 'invalid_input' in logged, (release, data, logged)
                else:
                    for cause in named_causes:
                        assert cause not in logged, (release, data, logged)
            logger_log.write_text('')
            missing_lib = subprocess.run(
                [busybox, 'sh', str(plugin), '__poll_lines', '{"addresses":["500"]}'],
                env=dict(env, FWLIVE_JSHN_SH='/no/such/fwlive-jshn.sh'),
                capture_output=True, text=True, timeout=15)
            assert missing_lib.returncode == 0 and missing_lib.stdout.strip() == '50', (
                release, missing_lib.stdout, missing_lib.stderr)
            assert 'jshn_lib_missing' in (logger_log.read_text() if logger_log.exists() else ''), (
                release, logger_log.read_text() if logger_log.exists() else '')
            logger_log.write_text('')
            missing_bin = subprocess.run(
                [busybox, 'sh', str(plugin), '__poll_lines', '{"addresses":["500"]}'],
                env=dict(env, PATH=f'{bindir}:/usr/bin:/bin'),
                capture_output=True, text=True, timeout=15)
            assert missing_bin.returncode == 0 and missing_bin.stdout.strip() == '50', (
                release, missing_bin.stdout, missing_bin.stderr)
            assert 'jshn_missing' in (logger_log.read_text() if logger_log.exists() else ''), (
                release, logger_log.read_text() if logger_log.exists() else '')
            # Source only function definitions; verify functions return before
            # checking flags, so an unrelated abort cannot masquerade as proof.
            definitions = libexec / 'rpcd/definitions'
            dispatch = 'case "${1:-}" in\n\t__selftest)'
            assert text.count(dispatch) == 1, 'production dispatch boundary changed'
            definitions.write_text(text.split(dispatch)[0])
            for function in ('poll_lines_from_input', 'resolve_addresses'):
                for data in ('{}', 'not-json{{{', '{"addresses":["192.0.2.1"]}'):
                    check = '. "$1"; ' + function + ' "$2" >/dev/null; case "$-" in *e*u*|*u*e*) echo restored;; *) exit 7;; esac'
                    result = subprocess.run([busybox, 'sh', '-eu', '-c', check, str(plugin), str(definitions), data],
                                            env=env, capture_output=True, text=True, timeout=15)
                    assert result.returncode == 0 and result.stdout.strip() == 'restored', (release, function, data, result.stderr)
            result = subprocess.run([busybox, 'sh', str(plugin), '__selftest'], env=env, capture_output=True, text=True, timeout=30)
            output = f"{result.stdout or ''}\n{result.stderr or ''}"
            assert result.returncode == 0, (release, result.stderr)
            assert 'skip:' not in output, (release, output)
        print(f'jshn compat: {release} poll, resolve, invalid input, boundaries, strict mode, selftest PASS')


if __name__ == '__main__':
    main()
