#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright 2026 Lucas Albers <lucas.b.albers@gmail.com>
#
# Source-contract / static wiring checks for the installed-session ACL smoke
# helper (syntax, ShellCheck, --help, grep pins on helper source). The guest
# HTTP/rpcd ACL run remains manual/lab evidence; this test must not be read
# as proof that rpcd enforced the ACL over HTTP.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/qemu-acl-session-smoke.sh"

[[ -x "$SCRIPT" ]] || { echo "ACL session helper is not executable" >&2; exit 1; }
bash -n "$SCRIPT"
shellcheck --severity=warning "$SCRIPT"
"$SCRIPT" --help >/dev/null

grep -Fq 'http://${HOST}:${HTTP_PORT}/ubus' "$SCRIPT" \
	|| { echo "helper must exercise the HTTP ubus endpoint" >&2; exit 1; }
grep -Fq 'luci-app-fwlive' "$SCRIPT" \
	|| { echo "helper must assign the shipped ACL group" >&2; exit 1; }
grep -Fq 'assert_denied' "$SCRIPT" \
	|| { echo "helper must assert the no-grant session" >&2; exit 1; }
for method in logging_status rules poll resolve enable_wan_logging disable_wan_logging; do
	grep -Fq "$method" "$SCRIPT" \
		|| { echo "helper must cover fwlive.$method" >&2; exit 1; }
done
grep -Fq 'call_object "$GRANT_SID" log read' "$SCRIPT" \
	|| { echo "helper must prove the granted session cannot call log.read" >&2; exit 1; }
grep -Fq 'luci-base' "$SCRIPT" \
	|| { echo "helper must grant luci-base on the deny session" >&2; exit 1; }
grep -Fq 'file list' "$SCRIPT" \
	|| { echo "helper must exercise the deny session luci-base grant" >&2; exit 1; }
grep -Fq -- '-32002' "$SCRIPT" \
	|| { echo "helper must pin the JSON-RPC Access denied code" >&2; exit 1; }
grep -Fq 'cleanup_guest' "$SCRIPT" \
	|| { echo "helper must restore the guest rpcd config" >&2; exit 1; }
for pin in \
	'SYSTEM_STAGED_CHANGES="$(ssh_guest' \
	'cannot check guest system staged changes' \
	'status="$(cgi_log "$sid")" || die' \
	'expected 403' \
	'grep -Fq "$denial" "$WORK_CGI"' \
	'assert_cgi_denied "$GRANT_SID"' \
	'assert_cgi_denied "$PARTIAL_FILE_SID"' \
	'assert_cgi_denied "$PARTIAL_CGI_SID"'; do
	grep -Fq "$pin" "$SCRIPT" || { echo "helper missing failure-specific CGI contract: $pin" >&2; exit 1; }
done

# Pin the stock-role matrix and the actual poll assertions. These are source
# contracts for the opt-in guest run, not evidence of HTTP enforcement.
for pin in \
	"uci add_list rpcd.\$section.read='luci-mod-status-logs'" \
	'add_login "${GRANT_USER}-stock" stock-both' \
	'add_login "${GRANT_USER}-stock-logs" stock-logs' \
	'add_login "${GRANT_USER}-partial-file" partial-file' \
	'add_login "${GRANT_USER}-partial-cgi" partial-cgi' \
	'POLL_DENIAL="$(call_fwlive "$GRANT_SID" poll)"' \
	"fwlive-only session must receive an empty poll denial" \
	'assert_denied "stock logs only: fwlive.poll" "$(call_fwlive "$STOCK_LOG_SID" poll)"' \
	'for partial_sid in "$PARTIAL_FILE_SID" "$PARTIAL_CGI_SID"; do' \
	'partial_poll="$(call_fwlive "$partial_sid" poll)"' \
	'partial stock capability must not authorize polling' \
	'error:"poll_access_denied"' \
	'result="$(call_fwlive "$STOCK_SID" poll)"' \
	'stock poll did not return authorized marker' \
	'stock poll returned unauthorized source marker' \
	'check_stock_poll "$LIVE_MARK"' \
	'check_stock_poll "$FILE_MARK" "$LIVE_MARK"'; do
	grep -Fq "$pin" "$SCRIPT" || { echo "helper missing stock-role contract: $pin" >&2; exit 1; }
done
for pin in \
	'SYSTEM_STAGED_CHANGES="$(ssh_guest '\''uci -q changes system'\'')" || die' \
	'assert_cgi_denied "$GRANT_SID" '\''Exec permission denied'\''' \
	'assert_cgi_denied "$PARTIAL_FILE_SID" '\''Exec permission denied'\''' \
	'assert_cgi_denied "$PARTIAL_CGI_SID" '\''Access to command denied by ACL'\''' \
	'expected 403'; do
	grep -Fq "$pin" "$SCRIPT" || { echo "helper missing fail-closed session contract: $pin" >&2; exit 1; }
done

echo "qemu ACL session helper source-contract checks passed"

# Exercise the exact guest trace body with a stand-in interpreter. No QEMU
# or pexpect dependency in the source-contract lane. Only fixed labels may
# reach the trace, even for a request whose payload names a worker.
guest="$ROOT/scripts/lib/installed-native-guest.sh"
sh -n "$guest"
shellcheck "$guest"
python3 -c 'import ast, pathlib, sys; ast.parse(pathlib.Path(sys.argv[1]).read_text())' \
	"$ROOT/scripts/qemu-installed-native-smoke.py"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export work
printf '%s\n' 'work=${work:?}' > "$work/trace"
sed -n "/cat <<'TRACE'/,/^TRACE$/ { /cat <<'TRACE'/d; /^TRACE$/d; p; }" "$guest" >> "$work/trace"
shellcheck -s sh "$work/trace"
printf '%s\n' '#!/bin/sh' 'printf "%s\\n" "$@"' > "$work/ucode"
chmod +x "$work/ucode"
trace() {
	local expected="$1"
	shift
	: > "$work/calls"
	sh "$work/trace" "$@" > "$work/actual"
	printf '%s\n' "$@" > "$work/expected"
	cmp "$work/expected" "$work/actual"
	[[ "$(cat "$work/calls")" == "$expected" ]]
}
runtime=/usr/libexec/fwlive-poll-runtime
wan=/usr/libexec/fwlive-wan-native/preflight-entry.uc
trace poll -S "$runtime/poll-owner.uc" 50
trace rules "$runtime/rules.uc" list ruleset
trace resolve -S "$runtime/resolve-stdin.uc"
trace logging_status -S /usr/libexec/fwlive-logging-status-worker.uc
trace enable_wan_logging -S "$wan" enable
trace disable_wan_logging -S "$wan" disable
trace '' -S -e 'request data' "$runtime/poll-owner.uc" 50
trace '' -S "$wan" unsupported
echo "installed guest trace labels and argument forwarding passed"

# Keep the authenticated controls and exact fixture manifest in CI even
# when the machine cannot boot the manual lab. This checks source only.
for pin in \
	'luci-mod-status-logs' 'denied "$app_only" log read' 'poll_access_denied' \
	'for sid in "$logs_only" "$neither"' 'for method in poll rules resolve logging_status' \
	'for sid in "$reader" "$app_only" "$logs_only" "$neither"' \
	'for method in enable_wan_logging disable_wan_logging' 'denied "$sid" fwlive "$method"' \
	'= -32002' 'request "$sid" log read' 'call "$reader" poll' \
	'index(row.msg, "SIX_NATIVE:' 'expected="stock-$2"' '"!fwlive-poll-runtime"' \
	'firewall_changes_pending'; do
	grep -Fq "$pin" "$guest" || { echo "installed guest missing control: $pin" >&2; exit 1; }
done
runner="$ROOT/scripts/qemu-installed-native-smoke.py"
grep -Fq 'if manifest != reference.read_text():' "$runner"
evidence="$ROOT/docs/evidence/issue-1623"
report="${evidence}-installed-rpc.md"
for arch in x86_64 aarch64_generic; do
	manifest="$evidence/$arch.sha256"
	[[ $(wc -l < "$manifest") == 8 ]]
	grep -Fxq "$(sha256sum "$guest" | cut -d ' ' -f1)  guest.sh" "$manifest"
	while read -r digest path; do
		case "$path" in guest.sh|versions) continue ;; esac
		grep -Fq "$digest" "$report"
	done < "$manifest"
done
echo "installed guest control and manifest source contracts passed"

# The submitted mandatory pair has separate pins and only the guest branch
# that requests the app without forbidding the runtime. No lab inputs needed.
pair="$ROOT/docs/evidence/issue-1662"
for target in x86 arm; do
	manifest="$pair/smoke-$target.sha256"
	[[ $(wc -l < "$manifest") == 8 ]]
	grep -Fxq "$(sha256sum "$guest" | cut -d ' ' -f1)  guest.sh" "$manifest"
	grep -Fxq "PAIR_KEY = \"$(awk '$2 == "fwlive-feed.rsa.pub" { print $1 }' "$manifest")\"" "$runner"
done
grep -Fq '("optional",) if args.issue_1662 else ("standalone", "optional")' "$runner"
poll="$ROOT/experiments/ucode-rpcd-poll/guest"
shellcheck "$poll/baseline-1662.sh" "$poll/reply-memory.sh" "$poll/mixed-peers.sh"
# Test the gate and procfs observer without booting a guest.
if [[ "$(uname -s)" == Linux ]] && command -v cc >/dev/null; then
	python3 -B "$poll/reply-memory-sampler-test.py"
else
	echo 'SKIP: Poll sampler tests require Linux and cc' >&2
fi
# A simulated missed two-client peak must end the matrix immediately.
# Only exercise the loop with stubs, never the guest service setup.
(
	set -eu
	cat > "$work/matrix" <<'EOF'
set -eu
work=$1
sample_raw() { : >"$work/$2"; }
verify_rows() { :; }
measure() {
	printf '%s %s %s\n' "$@" >>"$work/batches"
	peak=1
}
EOF
	sed -n '/^for planned in 50 500 2000; do/,$p' "$poll/reply-memory.sh" >> "$work/matrix"
	if sh "$work/matrix" "$work" >"$work/miss" 2>&1; then exit 1; fi
	grep -Fxq 'Expected concurrency was not observed' "$work/miss"
	printf '50 1 1\n50 2 1\n' | cmp - "$work/batches"
)
# Bad workloads must fail at argument validation, even without a sampler.
status=0
FWLIVE_PERF_WORKLOAD=unknown sh "$poll/reply-memory.sh" --disposable-qemu stock "$work/missing" || status=$?
[[ "$status" == 2 ]]
echo "submitted pair pins and poll workload validation passed"

# Exercise only the launcher with a synthetic runtime in the private workdir.
# rpcd discovery needs complete JSON even on refusal. Calls must stay silent.
(
	cd "$work"
	sed 's|^runtime=/usr/libexec/fwlive-poll-runtime$|runtime=./runtime|' \
		"$ROOT/experiments/ucode-rpcd/c1/fwlive" > launcher
	grep -qxF 'runtime=./runtime' launcher
	mkdir runtime
	printf '{}\n' > empty-schema
	for fault in missing-guard missing-abi linked-abi; do
		case "$fault" in
			missing-guard) touch runtime/abi-1 ;;
			missing-abi)
				mv runtime/abi-1 runtime/marker
				printf '#!/bin/sh\nexit 97\n' > runtime/guard
				chmod +x runtime/guard ;;
			linked-abi) ln -s marker runtime/abi-1 ;;
		esac
		rc=0
		sh launcher list > discovery || rc=$?
		[[ $rc == 125 ]]
		cmp empty-schema discovery
		rc=0
		sh launcher call rules </dev/null > call-output || rc=$?
		[[ $rc == 125 && ! -s call-output ]]
	done
)
echo "C1 refusal keeps discovery complete and calls silent"

# Assemble each C1 script without starting a guest or importing pexpect.
python3 - "$ROOT" "$work" <<'PY'
from contextlib import redirect_stdout
from io import StringIO
from uuid import UUID
from pathlib import Path
import csv
import runpy
import sys
from types import ModuleType

root, work = map(Path, sys.argv[1:])
sys.modules["pexpect"] = ModuleType("pexpect")
c1 = root / "experiments/ucode-rpcd/c1"
# Reproduce the stopped comparison. A complete prefix can report results
# but must never satisfy the full qualification gate.
controls = runpy.run_path(str(c1 / "compare-controls.py"))
records = root / "docs/evidence/issue-1667/rebuilt-controls.csv"
with records.open() as source:
    rows = list(csv.DictReader(source))
assert controls["validate"](rows) == ("short-128", "short-512")
assert controls["main"](records) == 1
assert controls["metrics"]([r for r in rows if r["profile"] == "short-512"
                            and r["build"] == "c1"])[-1] == 20.452962
for invalid in (rows[:-1], rows[::-1], [dict(rows[0], boot=rows[1]["boot"]), *rows[1:]],
                [dict(rows[0], loaded_1_ms="nan"), *rows[1:]]):
    try:
        controls["validate"](invalid)
    except ValueError:
        continue
    raise AssertionError("accepted invalid control records")

# Isolate the loaded p95 verdict from an incomplete plan. Keep synthetic
# records in scratch. Five outliers leave rank 95 at the inclusive ceiling.
def check_loaded(reference, ceiling, spikes, expected):
    target = work / "synthetic-controls.csv"
    with target.open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0])
        writer.writeheader()
        for i, (profile, pair, build) in enumerate(controls["expected_order"](controls["PROFILES"]), 1):
            row = dict.fromkeys(rows[0], 2)
            row.update(profile=profile, pair=pair, build=build, boot=UUID(int=i),
                       trace_sha256="0" * 64, log_sha256="1" * 64)
            if profile == "short-512":
                for j in range(1, 21):
                    value = reference if build == "submitted" else ceiling + int(pair == 1 and j <= spikes)
                    row[f"loaded_{j}_ms"] = value
            writer.writerow(row)
    out = StringIO()
    with redirect_stdout(out):
        result = controls["main"](target)
    lines = out.getvalue().splitlines()
    assert len(lines) == 19 and "HOLD" not in out.getvalue()
    assert result == int(expected == "OVER")
    value = ceiling + int(expected == "OVER")
    assert f"short-512 loaded_ms {reference} {value} {ceiling} {expected}" in lines
    assert sum(line.endswith("OVER") for line in lines) == result

for reference, ceiling in [(4.0, 14.0), (100.0, 115.0)]:
    check_loaded(reference, ceiling, 5, "PASS")
    check_loaded(reference, ceiling, 6, "OVER")

guest = runpy.run_path(str(c1 / "smoke.py"))["guest"]
installed = guest(installed=True)
rebuilt = guest(rebuilt=True)
for mode, script, source, snippet in [
    ("public", guest(public=True), guest(True).replace((c1 / "transport.inc").read_text(), ""), "feed-fallback.inc"),
    ("skew", guest(rebuilt=True, skew=True), rebuilt, "fingerprint.inc"),
]:
    probe = (c1 / snippet).read_text()
    assert script.count(probe) == 1 and script.replace(probe, "") == source
    assert script.index("PASS $mode Poll, Rules") < script.index(probe) < script.index('umount "$bin"')
    (work / mode).write_text(script)
for invalid in (dict(public=True, installed=True), dict(public=True, skew=True),
                dict(public=True, services=True), dict(submitted=True, skew=True), dict(skew=True)):
    try:
        guest(**invalid)
    except ValueError:
        continue
    raise AssertionError("accepted mismatched fallback profile")
rebuilt_probe = (c1 / "rebuilt.inc").read_text()
assert rebuilt.count(rebuilt_probe) == 1 and rebuilt.replace(rebuilt_probe, "") == installed
assert rebuilt.index(rebuilt_probe) < rebuilt.index("CHECK $part direct refusal")
assert "cp fwlive /usr/libexec/rpcd/fwlive" not in rebuilt
for other in ("submitted", "installed"):
    try:
        guest(rebuilt=True, **{other: True})
    except ValueError:
        continue
    raise AssertionError("accepted mixed rebuilt profile")

services = guest(installed=True, services=True)
probe = (c1 / "services.inc").read_text()
assert guest(rebuilt=True, services=True).replace(rebuilt_probe, "") == services
(work / "rebuilt").write_text(rebuilt)
(work / "rebuilt-services").write_text(guest(rebuilt=True, services=True))
assert services.count(probe) == 1 and services.replace(probe, "") == installed
assert services.index("PASS missing $part") < services.index(probe) < services.index("pkg del luci-app-fwlive")
for submitted in (True, False):
    try:
        guest(submitted, services=True)
    except ValueError:
        continue
    raise AssertionError("accepted service checks outside the installed profile")
for name, script in [("submitted", guest(True)), ("overlay", guest()), ("installed", installed), ("services", services)]:
    assert (probe in script) == (name == "services")
    assert ((c1 / "overlay.inc").read_text() in script) == (name == "overlay")
    assert ((c1 / "discovery.inc").read_text() in script) == (name == "overlay")
    if name == "overlay":
        assert script.index("PASS missing $part") < script.index("PASS discovery refusal")
    assert ((c1 / "installed.inc").read_text() in script) == (name in ("installed", "services"))
    assert ("revision luci-lib-fwlive" in script) == (name != "submitted")
    (work / name).write_text(script)
PY
for mode in submitted overlay installed services rebuilt rebuilt-services public skew; do
	sh -n "$work/$mode"
	shellcheck -s sh --severity=warning "$work/$mode"
done
evidence="$ROOT/docs/evidence/issue-1667"
head -n 7 "$evidence/poll-x86.sha256" | cmp - "$evidence/pair-x86.sha256"
for arch in arm x86; do
	manifest="$evidence/pair-$arch.sha256"
	[[ $(wc -l < "$manifest") == 7 ]]
	grep -Fxq "$(printf '0.1.67-r1\n1-r6\n' | sha256sum | cut -d ' ' -f1)  versions" "$manifest"
done
for arch in arm x86; do
	manifest="$evidence/rebuilt-$arch.sha256"
	[[ $(wc -l < "$manifest") == 7 ]]
	head -n 2 "$evidence/pair-$arch.sha256" | cmp - <(head -n 2 "$manifest")
	tail -n 1 "$evidence/pair-$arch.sha256" | cmp - <(tail -n 1 "$manifest")
	! cmp -s "$manifest" "$evidence/pair-$arch.sha256" || exit 1
done
echo "C1 guest assembly and installed pair pins passed"

# Run the actual login helper with stubbed ubus and HTTP. The captured
# stdout becomes a session ID in the guest, so diagnostics must use stderr.
for mode in submitted overlay installed public; do
	sed -n '/^login() {$/,/^}$/p' "$work/$mode" > "$work/$mode.login"
done
cmp "$work/submitted.login" "$work/overlay.login"
cmp "$work/submitted.login" "$work/installed.login"
cmp "$work/submitted.login" "$work/public.login"
sh -eu -s "$work/installed.login" > "$work/scenarios" <<'LOGIN'
. "$1"
password=test-only
token=11111111111111111111111111111111
ubus() {
	echo "ubus $*" >> "$work/events"
	echo 'probe output'
	[ "$scenario" != unavailable ]
}
request() {
	echo request >> "$work/events"
	[ "$scenario" = recover ] && [ "$attempt" = 2 ]
}
jsonfilter() { echo "$token"; }
sleep() { echo "sleep $1" >> "$work/events"; }
for scenario in unavailable recover exhausted; do
	: > "$work/events"
	rc=0
	result=$(login reader 2>"$work/errors") || rc=$?
	[ "$(head -1 "$work/events")" = 'ubus -t 3 wait_for session' ]
	case "$scenario" in
		unavailable)
			[ "$rc" = 1 ] && [ -z "$result" ] || exit 1
			[ "$(wc -l < "$work/events")" = 1 ]
			grep -q 'FAIL session registration' "$work/errors" ;;
		recover)
			[ "$rc" = 0 ] && [ "$result" = "$token" ] || exit 1
			[ "$(grep -c '^request$' "$work/events")" = 2 ]
			grep -q 'attempt 1 failed' "$work/errors" ;;
		exhausted)
			[ "$rc" = 1 ] && [ -z "$result" ] || exit 1
			[ "$(grep -c '^request$' "$work/events")" = 5 ]
			[ "$(sed -n 's/^sleep //p' "$work/events" | tr -d '\n')" = 12345 ]
			[ "$(grep -c 'HTTP login attempt' "$work/errors")" = 5 ] ;;
	esac
	if grep -Fq -e "$password" -e "$token" -e 'probe output' "$work/errors"; then exit 1; fi
	printf '%s\n' "$scenario"
done
LOGIN
# A shell that skips the heredoc can exit successfully after defining login.
printf '%s\n' unavailable recover exhausted | cmp - "$work/scenarios"
echo "C1 session readiness, retry and diagnostic checks passed"

# Check both WAN transition archives offline without QEMU or private APKs.
wan="$ROOT/experiments/wan-contract/c1-apk-guest.sh"
sh -n "$wan"
shellcheck "$wan"
if sh "$wan" --disposable-qemu x86_64 wrong-mode; then exit 1; fi
python3 - "$ROOT" "$work" <<'PY'
from pathlib import Path
import re
import runpy
import sys
from types import ModuleType, SimpleNamespace

root, work = map(Path, sys.argv[1:])
sys.modules["pexpect"] = ModuleType("pexpect")
driver = runpy.run_path(str(root / "experiments/wan-contract/c1-apk.py"))
for arch in driver["runner"]["IMAGES"]:
    stage = work / arch
    stage.mkdir()
    args = SimpleNamespace(arch=arch, base=stage / "base", older=stage / "old",
                           newer=stage / "new", image=stage / "mock.img", results=stage)
    inputs = driver["inputs"](args)
    pins = root / "docs/evidence/issue-1664" / f"{arch}.sha256"
    rows = [row.split("  ") for row in pins.read_text().splitlines()]
    assert len(rows) == 10 and [name for _, name in rows] == sorted(inputs)
    assert all(re.fullmatch("[0-9a-f]{64}", digest) for digest, _ in rows)
    assert len({digest for digest, _ in rows}) == 10
    for name, source in inputs.items():
        label, filename = name.split("/")
        folder = getattr(args, label)
        if label != "base" and filename != "fwlive-feed.rsa.pub":
            folder /= "25.12/all"
        assert source == folder / filename
        source.parent.mkdir(parents=True, exist_ok=True)
        source.write_bytes(b"synthetic")
    # Admit only a mock disk. The archive pins must independently stop staging.
    args.image.write_bytes(b"mock")
    driver["runner"]["IMAGES"][arch] = driver["digest"](args.image)
    try:
        driver["stage"](args, stage)
    except ValueError as error:
        assert "fixture differs" in str(error)
    else:
        raise AssertionError("accepted unpinned WAN inputs")
PY
echo "WAN transition input and guest mode checks passed"
