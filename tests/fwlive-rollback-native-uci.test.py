#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Opt-in comparison of replay/zone fixtures with a supplied native UCI CLI."""
import os
from pathlib import Path
import re
import shlex
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / 'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh'
CAPTURE = ROOT / 'tests/fwlive-rollback-trace-capture.sh'
NATIVE = os.environ.get('FWLIVE_NATIVE_UCI')
if not NATIVE:
    print('SKIP native rollback comparison: set FWLIVE_NATIVE_UCI to an absolute uci path')
    raise SystemExit(0)
if not Path(NATIVE).is_absolute() or not Path(NATIVE).is_file() or not os.access(NATIVE, os.X_OK):
    raise SystemExit('FWLIVE_NATIVE_UCI must be an absolute executable path')
# Stock libuci still searches its built-in delta path after -t changes the save directory.
if os.path.lexists('/tmp/.uci/firewall'):
    raise SystemExit('native rollback comparison requires a host without /tmp/.uci/firewall')


def run(args, *, env=None, input=None, check=True, guard_marker=None):
    result = subprocess.run(args, env=env, input=input, text=True, capture_output=True, check=False, timeout=30)
    if guard_marker is not None and os.path.lexists(guard_marker):
        raise RuntimeError('native UCI guard detected an ambient firewall delta')
    if check:
        result.check_returncode()
    return result


def make_guarded_uci(path, binary, ambient, marker):
    # Each CLI invocation checks before and after, even when the helper masks a
    # failing get. The private marker makes a masked failure fatal to the test.
    script = f"""#!/bin/sh
check_ambient() {{
    if [ -e {shlex.quote(str(ambient))} ] || [ -L {shlex.quote(str(ambient))} ]; then
        printf '%s\\n' ambient > {shlex.quote(str(marker))}
        exit 125
    fi
}}
check_ambient
{shlex.quote(str(binary))} "$@"
status=$?
check_ambient
exit "$status"
"""
    path.write_text(script)
    path.chmod(0o700)


def check_guard_controls(root):
    ambient = root / 'test-ambient'
    marker = root / 'test-guard-marker'
    called = root / 'test-called'
    fake = root / 'test-native'
    wrapper = root / 'test-wrapper'
    fake.write_text(f"#!/bin/sh\nprintf called > {shlex.quote(str(called))}\n")
    fake.chmod(0o700)
    make_guarded_uci(wrapper, fake, ambient, marker)
    ambient.write_text('scratch')
    assert run([str(wrapper)], check=False).returncode == 125
    assert marker.is_file() and not called.exists(), 'guard failed to refuse before invocation'
    ambient.unlink()
    marker.unlink()
    fake.write_text(f"#!/bin/sh\nprintf changed > {shlex.quote(str(ambient))}\n")
    assert run([str(wrapper)], check=False).returncode == 125
    assert marker.is_file(), 'guard failed to detect a newly appearing delta'
    try:
        run([str(wrapper)], guard_marker=marker)
    except RuntimeError:
        pass
    else:
        raise AssertionError('guard diagnostic lost to nonzero subprocess status')
    # Production can deliberately mask an unsuccessful get; the outer test
    # must still fail if the wrapper recorded an isolation violation.
    try:
        run(['sh', '-c', '"$1" || true', 'test', str(wrapper)], guard_marker=marker)
    except RuntimeError:
        pass
    else:
        raise AssertionError('masked UCI failure escaped the outer guard')
    ambient.unlink()
    marker.unlink()


def output(proc, native_id=None):
    text = proc.stdout.strip()
    if native_id:
        text = text.replace(native_id, 'cfgabc123')
    return proc.returncode, text


def compare_initial(root, initial, guarded_native, guard_marker):
    case = root / initial
    native = case / 'native'
    for name in ('config', 'overrides', 'delta', 'state'):
        (native / name).mkdir(parents=True, mode=0o700)
    extra = " option log '0'\n" if initial == '0' else ''
    (native / 'config/firewall').write_text("config zone\n option name 'wan'\n list network 'wan'\n" + extra)
    fixture = case / 'fixture'
    run([str(CAPTURE), str(HELPER), 'success', str(fixture), 'enable', initial])
    source = (fixture / 'runner.sh').read_text()
    try:
        assert '\njson_escape()' in source, 'replay provider end marker missing'
        provider = 'uci() {\n' + source.split('uci() {\n', 1)[1].split('\njson_escape()', 1)[0]
    except IndexError as exc:
        raise AssertionError('replay provider layout changed') from exc
    canonical_case = "'-q get firewall.@zone[0].log'|'-q get firewall.cfgabc123.log')"
    assert canonical_case in provider, 'replay canonical log handler missing'
    stale = provider.replace(canonical_case, "'-q get firewall.@zone[0].log')", 1)
    native_cmd = [guarded_native, '-c', str(native / 'config'), '-C', str(native / 'overrides'), '-t', str(native / 'delta')]
    def nu(*args):
        return run([*native_cmd, *args], check=False, guard_marker=guard_marker)
    env = dict(os.environ, PILOT_CURRENT=str(fixture / 'current'), PILOT_STAGE=str(fixture / 'staged'),
               PILOT_FOREIGN_STAGE=str(fixture / 'foreign-stage'), PILOT_COMMIT_COUNT=str(fixture / 'commit-count'),
               PILOT_TRACE=str(fixture / 'probe-trace'), PILOT_SCENARIO='probe', PILOT_ROLE='probe',
               PILOT_CALLER_PID='1', PILOT_INTENT='enable', PILOT_FAIL_STAGE='0', PILOT_FAIL_COMMIT='0',
               FWLIVE_WAN_LOG_GENERATION_FILE=str(fixture / 'run/generation'))
    header = '''value() { if [ -f "$PILOT_CURRENT" ]; then cat "$PILOT_CURRENT"; else printf unset; fi; }
 generation() { if [ -f "$FWLIVE_WAN_LOG_GENERATION_FILE" ]; then cat "$FWLIVE_WAN_LOG_GENERATION_FILE"; else printf 0; fi; }
'''
    def fu(script, *args):
        return run(['sh', '-c', header + script + '\nuci "$@"', 'fixture', *args], env=env, check=False)
    native_show = output(nu('-q', 'show', 'firewall'))
    fake_show = output(fu(provider, '-q', 'show', 'firewall'))
    assert native_show[0] == fake_show[0] == 0
    native_identity = [re.sub(r'firewall\.cfg[0-9a-f]+', 'firewall.@zone[0]', line)
                       for line in native_show[1].splitlines() if '.log=' not in line]
    assert native_identity == fake_show[1].splitlines(), (native_identity, fake_show)
    shown = nu('-q', '-X', 'show', 'firewall.@zone[0]')
    match = re.match(r'firewall\.(cfg[0-9a-f]+)=zone', shown.stdout)
    assert shown.returncode == 0 and match, shown.stdout
    cfg = match.group(1)
    checks = [(['-q', 'get', 'firewall.@zone[0].log'], ['-q', 'get', 'firewall.@zone[0].log']),
              (['-q', 'get', f'firewall.{cfg}.log'], ['-q', 'get', 'firewall.cfgabc123.log']),
              (['-q', 'show', f'firewall.{cfg}'], ['-q', 'show', 'firewall.cfgabc123']),
              (['-q', '-X', 'show', 'firewall.@zone[0]'], ['-q', '-X', 'show', 'firewall.@zone[0]'])]
    for real_args, fake_args in checks:
        actual, modeled = output(nu(*real_args), cfg), output(fu(provider, *fake_args))
        # The helper consumes only the first -X show line to pin the ID.
        if '-X' in real_args:
            actual = actual[0], actual[1].splitlines()[0]
        assert actual == modeled, (initial, real_args, actual, modeled)
    if initial == '0':
        assert output(nu(*checks[1][0]), cfg) != output(fu(stale, *checks[1][1])), 'stale canonical fixture was not detected'
    assert nu('set', 'firewall.@zone[0].log=2').returncode == 0
    assert fu(provider, 'set', 'firewall.@zone[0].log=2').returncode == 0
    actual = output(nu('-q', 'changes', 'firewall'), cfg)
    modeled = output(fu(provider, '-q', 'changes', 'firewall'))
    # Native libuci reports the canonical ID for this staged delta.
    actual = actual[0], actual[1].replace('cfgabc123', '@zone[0]')
    assert actual == modeled, (initial, actual, modeled)
    assert nu('-q', 'revert', 'firewall.@zone[0].log').returncode == 0
    assert fu(provider, '-q', 'revert', 'firewall.@zone[0].log').returncode == 0
    actual = output(nu('-q', 'changes', 'firewall'), cfg)
    modeled = output(fu(provider, '-q', 'changes', 'firewall'))
    assert actual == modeled, (initial, actual, modeled)
    assert output(nu('-q', 'get', f'firewall.{cfg}.log'), cfg) == output(fu(provider, '-q', 'get', 'firewall.cfgabc123.log'))
    native_toggle = r"""
. "$HELPER"
uci() { "$NATIVE" -c "$CASE_DIR/config" -C "$CASE_DIR/overrides" -t "$CASE_DIR/delta" "$@"; }
compute_nf_log_state() { NF_LOG_IPV4_READY=true; NF_LOG_IPV6_READY=true; }
logger() { :; }
reload_firewall() {
    [ "$(uci -q get 'firewall.@zone[0].log')" = 1 ] || exit 20
    [ -z "$(uci -q changes firewall)" ] || exit 21
    return 1
}
enable_wan_logging >"$CASE_DIR/result"
"""
    toggle_env = dict(os.environ, HELPER=str(HELPER), NATIVE=guarded_native, CASE_DIR=str(native),
                      FWLIVE_WAN_LOG_LOCK_FILE=str(native / 'state/lock'),
                      FWLIVE_WAN_LOG_BASELINE_FILE=str(native / 'state/baseline'),
                      FWLIVE_WAN_LOG_GENERATION_FILE=str(native / 'state/generation'))
    run(['dash', '-e'], env=toggle_env, input=native_toggle, guard_marker=guard_marker)
    expected_value = (1, '') if initial == 'unset' else (0, '0')
    native_value = output(nu('-q', 'get', 'firewall.@zone[0].log'))
    fixture_value = output(fu(provider, '-q', 'get', 'firewall.@zone[0].log'))
    assert native_value == expected_value and fixture_value == expected_value, (initial, native_value, fixture_value)
    native_pending = output(nu('-q', 'changes', 'firewall'))
    fixture_pending = output(fu(provider, '-q', 'changes', 'firewall'))
    assert native_pending == (0, '') and fixture_pending == (0, ''), (native_pending, fixture_pending)
    native_response = (native / 'result').read_text()
    fixture_response = (fixture / 'primary-enable.json').read_text()
    assert native_response == fixture_response and 'firewall_reload_failed' in native_response
    print(f'native/replay provider comparison passed: {initial}')


try:
    with tempfile.TemporaryDirectory(prefix='fwlive-uci-compare-') as tmp:
        root = Path(tmp)
        check_guard_controls(root)
        guard_marker = root / 'native-guard-marker'
        wrapper = root / 'guarded-uci'
        make_guarded_uci(wrapper, NATIVE, '/tmp/.uci/firewall', guard_marker)
        guarded_native = str(wrapper)
        for initial in ('unset', '0'):
            compare_initial(root, initial, guarded_native, guard_marker)

        # Compare the existing zone mock's production toggle and native libuci
        # across a committed reorder during the stubbed failing reload.
        zone_source = (ROOT / 'tests/fwlive-logging-zone-baseline.test.sh').read_text()
        prefix = zone_source.split('# Exercise production toggles across the unlocked reload interval.', 1)
        assert len(prefix) == 2, 'zone fixture layout changed'
        root_line = 'ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"'
        assert root_line in prefix[0], 'zone fixture root declaration changed'
        prefix = prefix[0].replace(root_line, 'ROOT="$TEST_ROOT"', 1)
        fixture_driver = prefix + r'''
    reset_anonymous 'lan wan'
    ZONE_LOG[wan]=2
    ZONE_LOG[lan]=3
    logger() { printf '%s\n' "$*" >>"$WORK/diagnostic"; }
    reload_firewall() { [ "${ZONE_LOG[wan]}" = 3 ] || exit 22; printf 'wan lan\n' >"$ORDER_FILE"; return 1; }
    enable_wan_logging >"$WORK/result"
    if grep -q 'reverted UCI WAN log' "$WORK/diagnostic"; then exit 1; fi
    printf '%s|%s|%s|%s|%s|%s\n' "$(uci -q get 'firewall.@zone[0].name')" "$(uci -q get 'firewall.@zone[0].log')" "$(uci -q get 'firewall.@zone[1].name')" "$(uci -q get 'firewall.@zone[1].log')" "$(uci -q changes firewall)" "$(cat "$WORK/result")"
    '''
        zone_env = dict(os.environ, TEST_ROOT=str(ROOT))
        fixture_result = run(['bash'], env=zone_env, input=fixture_driver).stdout.strip()
        native = root / 'reorder'
        for name in ('config', 'overrides', 'delta', 'state'):
            (native / name).mkdir(parents=True, mode=0o700)
        (native / 'config/firewall').write_text("config zone\n option name 'lan'\n list network 'lan'\n option log '3'\nconfig zone\n option name 'wan'\n list network 'wan'\n option log '2'\n")
        native_driver = r'''
    . "$HELPER"
    uci() { "$NATIVE" -c "$CASE_DIR/config" -C "$CASE_DIR/overrides" -t "$CASE_DIR/delta" "$@"; }
    compute_nf_log_state() { NF_LOG_IPV4_READY=true; NF_LOG_IPV6_READY=true; }
    logger() { printf '%s\n' "$*" >>"$CASE_DIR/diagnostic"; }
    reload_firewall() {
        [ "$(uci -q get 'firewall.@zone[1].log')" = 3 ] || exit 22
        uci reorder 'firewall.@zone[1]=0' || exit 23
        uci commit firewall || exit 24
        [ "$(uci -q get 'firewall.@zone[0].name')" = wan ] || exit 25
        [ "$(uci -q get 'firewall.@zone[1].name')" = lan ] || exit 26
        return 1
    }
    enable_wan_logging >"$CASE_DIR/result"
    [ "$(uci -q get 'firewall.@zone[0].name')" = wan ] || exit 27
    [ "$(uci -q get 'firewall.@zone[1].name')" = lan ] || exit 28
    if grep -q 'reverted UCI WAN log' "$CASE_DIR/diagnostic"; then exit 1; fi
    printf '%s|%s|%s|%s|%s|%s\n' "$(uci -q get 'firewall.@zone[0].name')" "$(uci -q get 'firewall.@zone[0].log')" "$(uci -q get 'firewall.@zone[1].name')" "$(uci -q get 'firewall.@zone[1].log')" "$(uci -q changes firewall)" "$(cat "$CASE_DIR/result")"
    '''
        env = dict(os.environ, HELPER=str(HELPER), NATIVE=guarded_native, CASE_DIR=str(native),
                   FWLIVE_WAN_LOG_LOCK_FILE=str(native / 'state/lock'),
                   FWLIVE_WAN_LOG_BASELINE_FILE=str(native / 'state/baseline'),
                   FWLIVE_WAN_LOG_GENERATION_FILE=str(native / 'state/generation'))
        actual = run(['dash', '-e'], env=env, input=native_driver, guard_marker=guard_marker).stdout.strip()
        assert actual == fixture_result, (actual, fixture_result)
        assert actual.startswith('wan|3|lan|3||') and 'firewall_reload_failed' in actual, actual
        print('native/zone fixture failed-reload reorder comparison passed')
finally:
    if os.path.lexists('/tmp/.uci/firewall'):
        raise SystemExit('native rollback comparison found /tmp/.uci/firewall at exit')
