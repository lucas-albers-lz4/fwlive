#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Assemble the filtered WAN layout in a new, private copy of a C1 lab pair."""

import argparse
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile

from candidate import install_candidate

HERE = Path(__file__).resolve().parent
SOURCE = "4d10c09529a51e6971467d1fcbb2e3dafeafda27"


def install_study(app, *, integrated=False, reserve=True):
    """Apply the reviewed fixes to this private copy before specializing recovery."""
    wave = runpy.run_path(str(HERE / "test-wave3.py"))
    recovery = runpy.run_path(str(HERE / "test-recovery.py"))
    root = app / "root"
    if not integrated:
        wave["overlay"](root)
    wave["install"](root, recovery["specialize"], reserve=reserve)
    if not integrated:
        for path in (
            "htdocs/luci-static/resources/fwlive/logging.js",
            "po/templates/luci-app-fwlive.pot",
        ):
            target = app / path
            blob = wave["SOURCE"] + ":openwrt-feed/luci-app-fwlive/" + path
            target.write_bytes(subprocess.check_output(["git", "cat-file", "blob", blob], cwd=HERE))
    # Retain the experiment-only notice for a failure before dispatch.
    wave["replace"](
        app / "htdocs/luci-static/resources/fwlive/logging.js",
        "case 'wan_logging_outcome_unknown':",
        """case 'wan_logging_unavailable':
			return _('The router could not start the WAN logging change.');
		case 'wan_logging_outcome_unknown':""",
    )


WAIT_NOTICE = "Still waiting for the router to confirm the WAN logging change."


def install_notices(app):
    # Private browser trial. Stop the timer as soon as the write settles,
    # including when only the subsequent status read is slow.
    replace = runpy.run_path(str(HERE / "test-native-only.py"))["replace"]
    view = app / "htdocs/luci-static/resources/view/status/fwlive.js"
    replace(
        view,
        "const res = await opts.call();",
        """const timer = setTimeout(() => {
				if (this.viewDisposed) return;
				this.loggingWaiting = _('""" + WAIT_NOTICE + """');
				this.updateLoggingToolbarUi();
			}, 8000);
			let res;
			try {
				res = await opts.call();
			} finally {
				clearTimeout(timer);
				if (this.loggingWaiting) {
					this.loggingWaiting = '';
					if (!this.viewDisposed) this.updateLoggingToolbarUi();
				}
			}""",
    )
    replace(
        view,
        "loggingBusy: this.loggingBusy,",
        "loggingBusy: this.loggingBusy,\n\t\t\tloggingWaiting: this.loggingWaiting,",
    )
    replace(
        view,
        "this.loggingNotice || '',",
        "this.loggingWaiting || '',\n\t\t\tthis.loggingNotice || '',",
    )
    logging = app / "htdocs/luci-static/resources/fwlive/logging.js"
    replace(
        logging,
        "setLiveText(live, state.loggingNotice || '');",
        "setLiveText(live, state.loggingWaiting || state.loggingNotice || '');",
    )
    replace(
        logging,
        "The router could not start the WAN logging change.",
        "The router could not start this request. An earlier WAN logging change may still be in progress.",
    )


SIZE_NOTICE = "To enable logging, keep firewall settings and pending edits within 256 KiB."


def install_recovery_notice(app):
    replace = runpy.run_path(str(HERE / "test-native-only.py"))["replace"]
    lib = app / "root/usr/libexec"
    worker = lib / "fwlive-logging-status-worker.uc"
    replace(
        lib / "fwlive-logging-status.uc",
        "return sprintf('%J', [!!overlay, fileStamp(base), delta ? fileStamp(delta) : null]);",
        """return {
		stamp: sprintf('%J', [!!overlay, fileStamp(base), delta ? fileStamp(delta) : null]),
		bytes: base.size + (delta?.size ?? 0)
	};""",
    )
    replace(worker, "before != firewallInputStamp()", "before.stamp !== firewallInputStamp()?.stamp")
    replace(
        worker,
        "const result = loggingStatus(loaded ? config : null);",
        """const result = loggingStatus(loaded ? config : null);
// A readable recovery file can exceed Enable's combined input budget.
// Keep the active zone visible so the operator can still reach Disable.
if (loaded && result.wan_zone != null && !result.wan_log &&
    before.bytes > 256 * 1024)
	push(result.blockers, 'wan_enable_size_limit');""",
    )
    logging = app / "htdocs/luci-static/resources/fwlive/logging.js"
    replace(
        logging,
        "if (blockers.indexOf('no_wan_zone')",
        """if (blockers.indexOf('wan_enable_size_limit') >= 0) return 'wan_enable_size_limit';
	if (blockers.indexOf('no_wan_zone')""",
    )
    replace(
        logging,
        "function wanLookupNotice(blocker) {",
        """function wanLookupNotice(blocker) {
	if (blocker === 'wan_enable_size_limit')
		return _('""" + SIZE_NOTICE + """');""",
    )


def install_pending_stop(app):
    replace = runpy.run_path(str(HERE / "test-native-only.py"))["replace"]
    lib = app / "root/usr/libexec"
    wan = lib / "fwlive-wan-native"
    shutil.copyfile(HERE / "pending-stop.uc", wan / "pending-stop.uc")
    status = lib / "fwlive-logging-status.uc"
    replace(status, "const PROC_PATHS = {",
            """import { pendingStop } from './fwlive-wan-native/pending-stop.uc';

const PROC_PATHS = {""")
    replace(status, "if (!ipv4)\n\t\tpush(blockers,",
            """if (selection.section && !wanLog && pendingStop(selection.section))
		push(blockers, 'wan_disable_unconfirmed');
	if (!ipv4)
		push(blockers,""")
    logging = app / "htdocs/luci-static/resources/fwlive/logging.js"
    replace(logging, "if (blockers.indexOf('wan_enable_size_limit')",
            """if (blockers.indexOf('wan_disable_unconfirmed') >= 0) return 'wan_disable_unconfirmed';
	if (blockers.indexOf('wan_enable_size_limit')""")
    replace(logging, "function wanLookupNotice(blocker) {",
            """function wanLookupNotice(blocker) {
	if (blocker === 'wan_disable_unconfirmed')
		return _('WAN logging is set to off. The firewall reload is unconfirmed.');""")
    replace(logging, "if (blocker === 'wan_status_unavailable') return;",
            """if (blocker === 'wan_disable_unconfirmed') {
		placeToolbarNode(host, live, E('button', {
			'class': 'cbi-button',
			'type': 'button',
			'data-fwlive-logging-action': 'disable',
			'disabled': state.loggingBusy ? true : null,
			'click': () => callbacks.onDisable()
		}, [state.loggingBusy ? _('Disabling…') : _('Retry Disable')]));
		return;
	}
	if (blocker === 'wan_status_unavailable') return;""")
    replace(wan / "lifecycle.uc", "const generation = bumpGeneration(state);\n\tconst rollback =",
            """// An unrelated operator edit can expand the file during reload.
	// Keep the existing evidence if compensation no longer fits.
	const view = inspectUci(uci);
	if (view.error || view.identity !== plan.identity || view.previous !== plan.target ||
\t    length(view.original) > 512 * 1024 || projectedSize(view, plan.previous) > 512 * 1024 ||
\t    !snapshotMatches(uci, view))
		return false;
	const generation = bumpGeneration(state);
	const rollback =""")
    replace(wan / "lifecycle.uc",
            "writeUci(uci, plan.target, plan.previous, plan.identity, hooks);",
            "writeUci(uci, plan.target, plan.previous, plan.identity, hooks, view.original);")


def install_forecast(root, *, recovery=False):
    """Only the private comparison tree gets the pre-write prediction."""
    replace = runpy.run_path(str(HERE / "test-native-only.py"))["replace"]
    wan = root / "usr/libexec/fwlive-wan-native"
    actions = "action === 'enable'"
    limit = "256 * 1024"
    if recovery:
        actions = "(action === 'enable' || action === 'disable')"
        limit = "(action === 'disable' ? 512 : 256) * 1024"
    shutil.copyfile(HERE / "projected-size.uc", wan / "projected-size.uc")
    replace(
        wan / "lifecycle.uc",
        "function begin(uci, state, action, hooks, expected) {",
        """import { snapshotMatches } from './direct.uc';
import { projectedSize } from './projected-size.uc';
function begin(uci, state, action, hooks, expected) {""",
    )
    replace(
        wan / "lifecycle.uc",
        "const changed = previous !== target;",
        f"""const changed = previous !== target;
	if (changed && {actions}) {{
		const count = projectedSize(view, target);
		if (!snapshotMatches(uci, view))
			return {{ error: 'firewall_commit_raced' }};
		if (count > {limit})
			return {{ error: 'forecast_limit' }};
	}}""",
    )
    replace(
        wan / "native-owner.uc",
        "const mapped = installedReply(action, result, capture.zone);",
        """if (result.error === 'forecast_limit')
			return { kind: 'failure', phase: 'capture' };
		const mapped = installedReply(action, result, capture.zone);""",
    )
    replace(
        wan / "direct.uc",
        "export function writeUci(uci, expected, target, identity, hooks) {",
        """export function snapshotMatches(uci, view) {
	return configBytes(uci) === view.original;
};

export function writeUci(uci, expected, target, identity, hooks, forecastInput) {""",
    )
    replace(
        wan / "direct.uc",
        "if (view.previous !== expected || view.identity !== identity)",
        """if (forecastInput !== null && view.original !== forecastInput)
		return { error: 'firewall_commit_raced' };
	if (view.previous !== expected || view.identity !== identity)""",
    )
    replace(
        wan / "lifecycle.uc",
        "writeUci(uci, previous, target, identity, hooks);",
        f"writeUci(uci, previous, target, identity, hooks, {actions} ? view.original : null);",
    )


def prepare(source, destination, study=False, owner=False, stop=False, bounded=False,
            integration=False, forecast=False, recovery=False):
    if recovery:
        forecast = True
    if forecast:
        integration = True
    if integration:
        bounded = True
    if bounded:
        stop = True
    if not __debug__:
        raise RuntimeError("fixture transformations require assertions")
    source = source.resolve(strict=True)
    revision = SOURCE
    if bounded:
        revision = runpy.run_path(str(HERE / "test-wave3.py"))["SOURCE"]
        scanner = Path(os.environ["FWLIVE_I18N_SCAN"]).resolve(strict=True)
    if (source / "LOCAL-ONLY").read_text().strip() != (
        "Local build fixture only. Do not deploy or publish. Source " + revision
    ):
        raise ValueError("expected the private simplified C1 export")
    if destination.exists() or destination.is_symlink():
        raise FileExistsError(destination)
    if destination.resolve().is_relative_to(source):
        raise ValueError("destination must be outside the source")
    if any(p.is_symlink() for p in source.rglob("*")):
        raise ValueError("use an unpacked tree without symlinks")
    scan = runpy.run_path(str(HERE / "test-zone-scan.py"))
    native = scan["native"]
    # Keep a failed assembly out of the requested output directory.
    with tempfile.TemporaryDirectory(dir=destination.parent) as tmp:
        pair = Path(tmp) / "pair"
        shutil.copytree(source, pair)
        app = pair / "applications/luci-app-fwlive"
        root = app / "root"
        native["replace"](app / "Makefile", " fwlive-poll/wan.sh", "")
        if study or owner or stop:
            install_study(app, integrated=bounded, reserve=recovery or not integration)
            if owner or stop:
                worker = runpy.run_path(str(HERE / "test-owner-pipe.py"))
                worker["install"](root)
                if stop:
                    worker["allow_explicit_stop"](root)
                if bounded:
                    admission = runpy.run_path(str(HERE / "test-reload-admission.py"))
                    admission["install"](root)
                    if integration:
                        install_notices(app)
                    if recovery:
                        install_recovery_notice(app)
                        install_pending_stop(app)
                    if forecast:
                        install_forecast(root, recovery=recovery)
                    # The local export already has upstream-shaped paths.
                    # Rescan after the experiment-only UI notice is added.
                    catalog = subprocess.check_output(
                        [scanner, "applications/luci-app-fwlive"], cwd=pair
                    )
                    notice = WAIT_NOTICE if integration else "The router could not start the WAN logging change."
                    if recovery and SIZE_NOTICE.encode() not in catalog:
                        raise ValueError("missing Enable size notice in catalog")
                    if notice.encode() not in catalog:
                        raise ValueError("missing private WAN notice in catalog")
                    (app / "po/templates/luci-app-fwlive.pot").write_bytes(catalog)
                    # The SDK preserves source permissions for shared paths.
                    # A group-writable checkout must not grant package writes.
                    for tree in (root, app / "htdocs"):
                        for path in (tree, *tree.rglob("*")):
                            path.chmod(path.stat().st_mode & 0o755)
        else:
            install_candidate(root)
            native["install"](root)
            scan["narrow"](root)
            scan["boundary"]["reserve_disable_capacity"](root)
            subprocess.run(
                ["patch", "--batch", "--fuzz=0", "-p1", "-i", HERE / "logging-notice.patch"],
                cwd=app / "htdocs/luci-static/resources/fwlive",
                check=True,
            )
        shutil.copytree(pair, destination)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument(
        "--study", action="store_true", help="include WAN fixes and baseline-only commit"
    )
    parser.add_argument(
        "--owner", action="store_true", help="run study toggles in a separate ucode worker"
    )
    parser.add_argument(
        "--stop",
        action="store_true",
        help="also test explicit Disable for empty binding entries on the owner layout",
    )
    parser.add_argument(
        "--bounded",
        action="store_true",
        help="use a reviewed WAN-stack export and one live owner per action",
    )
    parser.add_argument(
        "--integration",
        action="store_true",
        help="try bounded owners with shipped input limits and delayed reply notices",
    )
    parser.add_argument(
        "--forecast", action="store_true",
        help="compare the integration pair with a locked Enable size check",
    )
    parser.add_argument(
        "--recovery", action="store_true",
        help="forecast both writes and allow 512 KiB for Disable and status",
    )
    args = parser.parse_args()
    prepare(args.source, args.destination, args.study, args.owner, args.stop, args.bounded,
            args.integration, args.forecast, args.recovery)
