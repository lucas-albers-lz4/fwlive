#!/usr/bin/env bash
# Host regression for zone-bound uninstall baselines using the real helper.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER="$ROOT/openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

die() { echo "zone-baseline test FAIL: $*" >&2; exit 1; }
ok() { echo "zone-baseline test OK: $*"; }

mkdir -m 0700 "$WORK/generation"
export FWLIVE_WAN_LOG_BASELINE_FILE="$WORK/wan-log-baseline"
export FWLIVE_WAN_LOG_GENERATION_FILE="$WORK/generation/value"
ORDER_FILE="$WORK/order"
REORDER_TRIGGER="$WORK/reorder-on-canonical"
printf 'wan lan\n' >"$ORDER_FILE"

ANONYMOUS=1
declare -A ZONE_NAME=([wan]=wan [lan]=lan)
declare -A ZONE_NETWORK=([wan]=wan [lan]=lan)
declare -A ZONE_DEVICE=([wan]=ppp+ [lan]=br-lan)
declare -A ZONE_LOG=([wan]=2 [lan]=7)
declare -A ZONE_SECTION_ID=([wan]=wan [lan]=lan)
STAGED=0
STAGED_ZONE=''
STAGED_SECTION=''
STAGED_LOG=''
COMMIT_COUNT=0
RELOAD_COUNT=0
REPLACE_MARKER_ON_RELOAD=0
REORDER_AFTER_STAGE=0
FAIL_GET_OPTION=''
FAIL_SECTION_SHOW=0

. "$HELPER"

fixture_order() {
	cat "$ORDER_FILE"
}

fixture_index() {
	local target="$1"
	local index=0
	local logical
	for logical in $(fixture_order); do
		if [ "$logical" = "$target" ]; then
			printf '%s' "$index"
			return 0
		fi
		index=$((index + 1))
	done
	return 1
}

fixture_selector() {
	local logical="$1"
	local index
	if [ "$ANONYMOUS" = 1 ]; then
		index=$(fixture_index "$logical") || return 1
		printf '@zone[%s]' "$index"
	else
		printf '%s' "${ZONE_SECTION_ID[$logical]}"
	fi
}

fixture_cfg_id() {
	local logical="$1"
	local index="$2"
	# Native libuci keeps an anonymous id across option writes, but changes
	# its generated id when sections are reordered. Keep the stub's ids in
	# libuci's hexadecimal form so the fast section scanner is exercised.
	printf 'cfg%08x' "$((index + 1))"
}

fixture_resolve_section() {
	local section="$1"
	local logical
	local index=0
	local selector
	local cfg
	for logical in $(fixture_order); do
		if [ "$ANONYMOUS" = 1 ]; then
			selector="@zone[$index]"
			cfg=$(fixture_cfg_id "$logical" "$index")
			if [ "$section" = "$selector" ] || [ "$section" = "$cfg" ]; then
				printf '%s' "$logical"
				return 0
			fi
		else
			if [ "$section" = "${ZONE_SECTION_ID[$logical]}" ]; then
				printf '%s' "$logical"
				return 0
			fi
		fi
		index=$((index + 1))
	done
	return 1
}

fixture_emit_zone_show() {
	local logical
	local selector
	for logical in $(fixture_order); do
		selector=$(fixture_selector "$logical") || return 1
		printf 'firewall.%s=zone\n' "$selector"
		[ -z "${ZONE_NAME[$logical]}" ] || printf "firewall.%s.name='%s'\n" "$selector" "${ZONE_NAME[$logical]}"
		[ -z "${ZONE_NETWORK[$logical]}" ] || printf "firewall.%s.network='%s'\n" "$selector" "${ZONE_NETWORK[$logical]}"
		[ -z "${ZONE_DEVICE[$logical]}" ] || printf "firewall.%s.device='%s'\n" "$selector" "${ZONE_DEVICE[$logical]}"
	done
}

fixture_get_option() {
	local section="$1"
	local option="$2"
	local logical
	logical=$(fixture_resolve_section "$section") || return 1
	case "$option" in
		__type) printf 'zone\n' ;;
		name)
			[ -n "${ZONE_NAME[$logical]}" ] || return 1
			printf '%s\n' "${ZONE_NAME[$logical]}"
			;;
		network)
			[ -n "${ZONE_NETWORK[$logical]}" ] || return 1
			printf '%s\n' "${ZONE_NETWORK[$logical]}"
			;;
		device)
			[ -n "${ZONE_DEVICE[$logical]}" ] || return 1
			printf '%s\n' "${ZONE_DEVICE[$logical]}"
			;;
		log)
			[ -n "${ZONE_LOG[$logical]}" ] || return 1
			printf '%s\n' "${ZONE_LOG[$logical]}"
			;;
		*) return 1 ;;
	esac
}

fixture_stage_log() {
	local section="$1"
	local value="$2"
	local logical
	logical=$(fixture_resolve_section "$section") || return 1
	[ -z "${ACTION_FILE:-}" ] || : >"$ACTION_FILE"
	STAGED_ZONE="$logical"
	STAGED_SECTION="$section"
	STAGED_LOG="$value"
	STAGED=1
	if [ "$REORDER_AFTER_STAGE" = 1 ]; then
		printf 'lan wan\n' >"$ORDER_FILE"
	fi
}

uci() {
	local section path option logical index cfg
	case "$*" in
		'-q show firewall')
			fixture_emit_zone_show
			return 0
			;;
		'-q changes firewall')
			if [ "$STAGED" = 1 ]; then
				if [ "$STAGED_LOG" = __unset__ ]; then
					printf -- '-firewall.%s.log\n' "$STAGED_SECTION"
				else
					printf "firewall.%s.log='%s'\n" "$STAGED_SECTION" "$STAGED_LOG"
				fi
				if [ "${AMBIGUOUS_STAGE:-0}" = 1 ]; then
					printf "firewall.%s.log='9'\n" "$STAGED_SECTION"
				fi
			fi
			return 0
			;;
		'commit firewall')
			if [ "$STAGED" = 1 ]; then
				if [ "$STAGED_LOG" = __unset__ ]; then
					ZONE_LOG[$STAGED_ZONE]=''
				else
					ZONE_LOG[$STAGED_ZONE]="$STAGED_LOG"
				fi
				STAGED=0
				COMMIT_COUNT=$((COMMIT_COUNT + 1))
			fi
			return 0
			;;
		'-q -X show firewall.'*)
			section="${4#firewall.}"
			if [ -f "$REORDER_TRIGGER" ] && [ "$section" = '@zone[0]' ]; then
				printf 'lan wan\n' >"$ORDER_FILE"
				rm -f "$REORDER_TRIGGER"
			fi
			logical=$(fixture_resolve_section "$section") || return 1
			if [ "$ANONYMOUS" = 1 ]; then
				index=$(fixture_index "$logical") || return 1
				cfg=$(fixture_cfg_id "$logical" "$index")
			else
				cfg="${ZONE_SECTION_ID[$logical]}"
			fi
			printf 'firewall.%s=zone\n' "$cfg"
			return 0
			;;
		'-q show firewall.'*)
			[ "$FAIL_SECTION_SHOW" = 0 ] || return 1
			section="${3#firewall.}"
			logical=$(fixture_resolve_section "$section") || return 1
			if [ "$ANONYMOUS" = 1 ]; then
				case "$section" in @zone\[*\]) section=cfg123abc ;; esac
			fi
			printf 'firewall.%s=zone\n' "$section"
			[ -z "${ZONE_NAME[$logical]}" ] || printf "firewall.%s.name='%s'\n" "$section" "${ZONE_NAME[$logical]}"
			[ -z "${ZONE_NETWORK[$logical]}" ] || printf "firewall.%s.network='%s'\n" "$section" "${ZONE_NETWORK[$logical]}"
			[ -z "${ZONE_DEVICE[$logical]}" ] || printf "firewall.%s.device='%s'\n" "$section" "${ZONE_DEVICE[$logical]}"
			[ -z "${ZONE_LOG[$logical]}" ] || printf "firewall.%s.log='%s'\n" "$section" "${ZONE_LOG[$logical]}"
			return 0
			;;
		'-q get firewall.'*)
			path="${3#firewall.}"
			if [[ "$path" = *.* ]]; then
				section="${path%%.*}"
				option="${path#*.}"
			else
				section="$path"
				option=__type
			fi
			[ "$option" != "$FAIL_GET_OPTION" ] || return 1
			fixture_get_option "$section" "$option"
			return $?
			;;
		set\ firewall.*.log=*|'-q set firewall.'*.log=*)
			if [ "$1" = -q ]; then path="${3#firewall.}"; else path="${2#firewall.}"; fi
			fixture_stage_log "${path%%.*}" "${path#*=}"
			;;
		delete\ firewall.*.log|'-q delete firewall.'*.log)
			if [ "$1" = -q ]; then path="${3#firewall.}"; else path="${2#firewall.}"; fi
			fixture_stage_log "${path%%.*}" __unset__
			;;
		'-q revert firewall.'*.log)
			[ "$STAGED" = 1 ] && [ "$3" = "firewall.$STAGED_SECTION.log" ] || return 1
			STAGED=0
			return 0
			;;
		*) return 1 ;;
	esac
}

acquire_wan_log_lock() { return 0; }
release_wan_log_lock() { return 0; }
logger() { :; }
compute_nf_log_state() {
	NF_LOG_IPV4_READY=true
	NF_LOG_IPV6_READY=true
}
reload_firewall() {
	RELOAD_COUNT=$((RELOAD_COUNT + 1))
	if [ "$REPLACE_MARKER_ON_RELOAD" = 1 ]; then
		printf '%s\nwan\nwan\nppp+\n-\n0\n' \
			"$WAN_LOG_BASELINE_FORMAT" >"$WAN_LOG_BASELINE_FILE"
		REPLACE_MARKER_ON_RELOAD=0
	fi
	return 0
}

reset_anonymous() {
	printf '%s\n' "$1" >"$ORDER_FILE"
	rm -f "$WAN_LOG_BASELINE_FILE" "$WAN_LOG_LEGACY_BASELINE_FILE"
	ANONYMOUS=1
	ZONE_NAME[wan]="${2:-wan}"
	ZONE_NAME[lan]="${3:-lan}"
	ZONE_NETWORK[wan]="${4:-wan}"
	ZONE_NETWORK[lan]="${5:-lan}"
	ZONE_DEVICE[wan]="${6:-ppp+}"
	ZONE_DEVICE[lan]="${7:-br-lan}"
	ZONE_LOG[wan]="${8:-2}"
	ZONE_LOG[lan]="${9:-7}"
	ZONE_SECTION_ID[wan]=wan
	ZONE_SECTION_ID[lan]=lan
	STAGED=0
	STAGED_ZONE=''
	STAGED_SECTION=''
	STAGED_LOG=''
	COMMIT_COUNT=0
	RELOAD_COUNT=0
	REPLACE_MARKER_ON_RELOAD=0
	REORDER_AFTER_STAGE=0
	FAIL_GET_OPTION=''
	FAIL_SECTION_SHOW=0
	rm -f "$REORDER_TRIGGER"
}

seed_baseline() {
	local selector
	find_wan_zone_section_state
	selector="$WAN_ZONE_FOUND"
	[ -n "$selector" ] || die "test fixture has no WAN zone"
	maybe_snapshot_wan_log_baseline "$selector" "${ZONE_LOG[wan]}" || die "could not seed versioned baseline"
}

assert_no_wrong_zone_mutation() {
	[ "${ZONE_LOG[lan]}" = "$1" ] || die "$2: replacement-zone log changed to ${ZONE_LOG[lan]}"
	[ -f "$WAN_LOG_BASELINE_FILE" ] || die "$2: marker was discarded"
}

# Exercise production toggles across the unlocked reload interval. LAN's log
# equals the committed target, so a value-only ordinal check would rewrite it.
original_reload_function=$(declare -f reload_firewall)
original_logger_function=$(declare -f logger)
for toggle in enable disable; do
	for reorder in 0 1; do
		reset_anonymous 'lan wan'
		if [ "$toggle" = enable ]; then
			ZONE_LOG[wan]=2
			ZONE_LOG[lan]=3
		else
			ZONE_LOG[wan]=3
			ZONE_LOG[lan]=2
		fi
		: >"$WORK/rollback.log"
		logger() { printf '%s\n' "$*" >>"$WORK/rollback.log"; }
		reload_firewall() {
			[ "$reorder" = 0 ] || printf 'wan lan\n' >"$ORDER_FILE"
			return 1
		}
		if [ "$toggle" = enable ]; then
			enable_wan_logging >"$WORK/rollback.out"
		else
			disable_wan_logging >"$WORK/rollback.out"
		fi
		case "$(cat "$WORK/rollback.out")" in
			*'"error":"firewall_reload_failed"'*) ;;
			*) die "$toggle reorder=$reorder did not report failed reload" ;;
		esac
		if [ "$toggle" = enable ]; then
			[ "${ZONE_LOG[lan]}" = 3 ] || die "enable rollback changed LAN"
			if [ "$reorder" = 0 ]; then expected=2; else expected=3; fi
		else
			[ "${ZONE_LOG[lan]}" = 2 ] || die "disable rollback changed LAN"
			if [ "$reorder" = 0 ]; then expected=3; else expected=2; fi
		fi
		[ "${ZONE_LOG[wan]}" = "$expected" ] || die "$toggle reorder=$reorder wrong WAN value: ${ZONE_LOG[wan]}, $(cat "$WORK/rollback.log")"
		if [ "$reorder" = 0 ]; then
			grep -q 'reverted UCI WAN log' "$WORK/rollback.log" || die "successful rollback missing log"
		else
			if grep -q 'reverted UCI WAN log' "$WORK/rollback.log"; then die "skipped rollback claimed success"; fi
		fi
	done
done
# A known identity mismatch at the final pre-stage read must abort before
# either staging or committing the forward mutation. Give both zones the
# same mask so a value-only check cannot detect the reorder.
reset_anonymous 'wan lan'
ZONE_LOG[wan]=2
ZONE_LOG[lan]=2
original_commit_before_stage=$(declare -f commit_wan_log_change)
eval "${original_commit_before_stage/commit_wan_log_change/commit_after_test_reorder}"
commit_wan_log_change() {
	printf 'lan wan\n' >"$ORDER_FILE"
	commit_after_test_reorder "$@"
}
enable_wan_logging >"$WORK/rollback.out"
eval "$original_commit_before_stage"
unset -f commit_after_test_reorder
case "$(cat "$WORK/rollback.out")" in
	*'"error":"wan_zone_identity_changed"'*) ;;
	*) die "pre-stage identity race did not abort" ;;
esac
[ "$STAGED" = 0 ] && [ "$COMMIT_COUNT" = 0 ] || die "pre-stage identity race wrote UCI"
[ "${ZONE_LOG[wan]}" = 2 ] && [ "${ZONE_LOG[lan]}" = 2 ] || die "pre-stage identity race changed a zone"

# A known identity mismatch after staging must not commit even when the
# ordinary staged-option guard would otherwise accept its exact delta.
reset_anonymous 'wan lan'
ZONE_LOG[wan]=2
ZONE_LOG[lan]=3
REORDER_AFTER_STAGE=1
: >"$WORK/rollback.log"
logger() { printf '%s\n' "$*" >>"$WORK/rollback.log"; }
reload_firewall() { printf 'wan lan\n' >"$ORDER_FILE"; return 1; }
enable_wan_logging >"$WORK/rollback.out"
case "$(cat "$WORK/rollback.out")" in
	*'"error":"wan_zone_identity_changed"'*) ;;
	*) die "post-stage identity race did not abort" ;;
esac
[ "${ZONE_LOG[wan]}" = 2 ] && [ "${ZONE_LOG[lan]}" = 3 ] || die "forward identity race changed a zone"
[ "$COMMIT_COUNT" = 0 ] || die "post-stage identity race must not commit"
[ "$STAGED" = 1 ] || die "post-stage identity race discarded the single exact staged delta"
[ "$STAGED_SECTION" = "$(fixture_cfg_id wan 0)" ] && [ "$STAGED_LOG" = 3 ] \
	|| die "post-stage identity race changed staged data"
grep -q 'inspect firewall staged changes' "$WORK/rollback.log" || die "preserved stage lacks review diagnostic"
if grep -q 'reverted UCI WAN log' "$WORK/rollback.log"; then die "forward identity race claimed rollback"; fi

# An ambiguous competing same-option delta must survive the identity abort.
reset_anonymous 'wan lan'
ZONE_LOG[wan]=2
ZONE_LOG[lan]=3
REORDER_AFTER_STAGE=1
AMBIGUOUS_STAGE=1
enable_wan_logging >"$WORK/rollback.out"
unset AMBIGUOUS_STAGE
case "$(cat "$WORK/rollback.out")" in
	*'"error":"wan_zone_identity_changed"'*) ;;
	*) die "ambiguous post-stage identity race did not abort" ;;
esac
[ "$COMMIT_COUNT" = 0 ] && [ "$STAGED" = 1 ] || die "ambiguous stage was committed or discarded"

# Losing rollback identity after staging leaves even an exact matching delta
# untouched: the runtime ID may now refer to a different section.
original_rollback_id=$(declare -f wan_log_operation_rollback_id)
for ambiguous in 0 1; do
	reset_anonymous 'wan lan'
	ZONE_LOG[wan]=3
	printf '0\n' >"$WORK/rollback-id-count"
	wan_log_operation_rollback_id() {
		_id_count=$(cat "$WORK/rollback-id-count")
		printf '%s\n' "$((_id_count + 1))" >"$WORK/rollback-id-count"
		[ "$_id_count" = 0 ] || return 1
		printf '%s' "$rollback_id"
	}
	rollback_id=$(fixture_cfg_id wan 0)
	AMBIGUOUS_STAGE="$ambiguous"
	: >"$WORK/rollback.log"
	if restore_wan_zone_log "$rollback_id" 2 1; then die "identity loss reported rollback success"; fi
	[ "$COMMIT_COUNT" = 0 ] && [ "$STAGED" = 1 ] || die "identity loss committed or discarded rollback stage"
	[ "$STAGED_SECTION" = "$rollback_id" ] && [ "$STAGED_LOG" = 2 ] || die "identity loss changed staged data"
	grep -q 'inspect firewall staged changes' "$WORK/rollback.log" || die "rollback identity loss lacks diagnostic"
done
unset AMBIGUOUS_STAGE
eval "$original_rollback_id"

# Disable does not own an uninstall marker. An unrelated stale marker must
# never supply or override the identity used for rollback.
reset_anonymous 'lan wan'
ZONE_LOG[wan]=3
ZONE_LOG[lan]=2
printf '%s\nother\nother\neth9\n-\n6\n' "$WAN_LOG_BASELINE_FORMAT" >"$WAN_LOG_BASELINE_FILE"
: >"$WORK/rollback.log"
logger() { printf '%s\n' "$*" >>"$WORK/rollback.log"; }
reload_firewall() { printf 'wan lan\n' >"$ORDER_FILE"; return 1; }
disable_wan_logging >"$WORK/rollback.out"
[ "${ZONE_LOG[wan]}" = 2 ] && [ "${ZONE_LOG[lan]}" = 2 ] || die "stale marker authorized wrong rollback"
[ -f "$WAN_LOG_BASELINE_FILE" ] || die "stale marker was removed"
if grep -q 'reverted UCI WAN log' "$WORK/rollback.log"; then die "stale marker rollback claimed success"; fi

# Another eligible section may take the old ordinal before capture. A fresh
# selection by ordinal alone would still match the original request.
eval "$original_reload_function"
reset_anonymous 'wan lan' wan internet wan wan6
ZONE_LOG[wan]=3
ZONE_LOG[lan]=7
acquire_wan_log_lock() { printf 'lan wan\n' >"$ORDER_FILE"; }
disable_wan_logging >"$WORK/reorder.out"
acquire_wan_log_lock() { return 0; }
grep -q '"error":"wan_zone_identity_changed"' "$WORK/reorder.out" || die "Disable followed another WAN"
[ "$COMMIT_COUNT" = 0 ] && [ "$STAGED" = 0 ] && [ "$RELOAD_COUNT" = 0 ] || die "Disable changed another WAN"

# An unreadable configured identity cannot authorize a forward Disable.
reset_anonymous 'lan wan'
ZONE_LOG[wan]=3
ZONE_LOG[lan]=7
FAIL_GET_OPTION=device
: >"$WORK/rollback.log"
reload_firewall() { return 1; }
disable_wan_logging >"$WORK/rollback.out"
grep -q '"error":"wan_zone_identity_changed"' "$WORK/rollback.out" || die "Disable accepted unreadable identity"
[ "${ZONE_LOG[wan]}" = 3 ] && [ "${ZONE_LOG[lan]}" = 7 ] || die "unavailable operation identity changed masks"
[ "$COMMIT_COUNT" = 0 ] && [ "$STAGED" = 0 ] || die "unavailable identity changed UCI"
if grep -q 'reverted UCI WAN log' "$WORK/rollback.log"; then die "unavailable identity claimed rollback"; fi

# A configured identity field that becomes unreadable is not an absent field.
reset_anonymous 'lan wan'
ZONE_LOG[wan]=2
ZONE_LOG[lan]=7
: >"$WORK/rollback.log"
reload_firewall() { FAIL_GET_OPTION=device; return 1; }
enable_wan_logging >"$WORK/rollback.out"
[ "${ZONE_LOG[wan]}" = 3 ] && [ "${ZONE_LOG[lan]}" = 7 ] || die "unreadable identity allowed rollback"
if grep -q 'reverted UCI WAN log' "$WORK/rollback.log"; then die "unreadable identity claimed success"; fi

eval "$original_reload_function"
eval "$original_logger_function"
ok "toggle rollback refuses displaced same-value LAN and keeps no-reorder controls"

# A direct UCI edit committed after the first read must be reflected by the
# fresh snapshot read, both when creating and when reusing a matching marker.
original_read_function=$(declare -f wan_zone_log_value)
for marker_state in absent present; do
	reset_anonymous 'wan lan'
	if [ "$marker_state" = present ]; then seed_baseline; fi
	printf '0\n' >"$WORK/log-read-count"
	wan_zone_log_value() {
		read_count=$(cat "$WORK/log-read-count")
		printf '%s\n' "$((read_count + 1))" >"$WORK/log-read-count"
		if [ "$read_count" = 0 ]; then printf '0'; else uci -q get "firewall.$1.log" || true; fi
	}
	enable_wan_logging >"$WORK/enable.out"
	case "$(cat "$WORK/enable.out")" in
		*'"ok":true,"changed":true'*) ;;
		*) die "fresh snapshot read failed ($marker_state): $(cat "$WORK/enable.out")" ;;
	esac
	[ "${ZONE_LOG[wan]}" = 3 ] || die "fresh committed log=2 lost on enable ($marker_state)"
	wan_log_baseline_read "$WAN_LOG_BASELINE_FILE" || die "fresh baseline unreadable"
	[ "$WAN_LOG_BASELINE_VALUE" = 2 ] || die "fresh baseline did not preserve log=2 ($marker_state)"
	eval "$original_read_function"
done
ok "enable preserves direct committed mask changes at snapshot read"

# A failed fresh get must not be treated as an absent option or change UCI.
for marker_state in absent present; do
	reset_anonymous 'wan lan'
	if [ "$marker_state" = present ]; then
		ZONE_LOG[wan]=0
		seed_baseline
	fi
	ZONE_LOG[wan]=2
	# Force both the coherent section read and conservative log get to fail.
	FAIL_SECTION_SHOW=1
	printf '0\n' >"$WORK/log-read-count"
	wan_zone_log_value() {
		read_count=$(cat "$WORK/log-read-count")
		printf '%s\n' "$((read_count + 1))" >"$WORK/log-read-count"
		if [ "$read_count" = 0 ]; then printf '2'; fi
	}
	enable_wan_logging >"$WORK/enable.out"
	case "$(cat "$WORK/enable.out")" in
		*'"error":"baseline_snapshot_failed"'*) ;;
		*) die "failed fresh get must refuse enable ($marker_state): $(cat "$WORK/enable.out")" ;;
	esac
	[ "${ZONE_LOG[wan]}" = 2 ] && [ "$COMMIT_COUNT" = 0 ] || die "failed fresh get changed UCI ($marker_state)"
	if [ "$marker_state" = present ]; then
		[ -f "$WAN_LOG_BASELINE_FILE" ] || die "failed fresh get discarded marker"
	else
		[ ! -f "$WAN_LOG_BASELINE_FILE" ] || die "failed fresh get created marker"
	fi
	eval "$original_read_function"
done
ok "enable refuses failed fresh reads for absent and existing markers"

# Failed log reads cannot be mistaken for an already-disabled option.
reset_anonymous 'wan lan'
ZONE_LOG[wan]=2
seed_baseline
ZONE_LOG[wan]=3
FAIL_GET_OPTION=log
FAIL_SECTION_SHOW=1
before_generation=$(cat "$FWLIVE_WAN_LOG_GENERATION_FILE" 2>/dev/null || true)
disable_wan_logging >"$WORK/disable.out"
case "$(cat "$WORK/disable.out")" in
	*'"error":"wan_zone_identity_changed"'*) ;;
	*) die "unreadable disable did not report verification failure: $(cat "$WORK/disable.out")" ;;
esac
[ "${ZONE_LOG[wan]}" = 3 ] && [ "$COMMIT_COUNT" = 0 ] && [ "$RELOAD_COUNT" = 0 ] \
	&& [ -f "$WAN_LOG_BASELINE_FILE" ] || die "unreadable disable changed state"
[ "$(cat "$FWLIVE_WAN_LOG_GENERATION_FILE" 2>/dev/null || true)" = "$before_generation" ] || die "unreadable disable advanced generation"
# A failed initial get is recoverable when both pinned section views agree.
reset_anonymous 'wan lan'
ZONE_LOG[wan]=2
seed_baseline
ZONE_LOG[wan]=3
printf '0\n' >"$WORK/disable-read-count"
wan_zone_log_value() {
	read_count=$(cat "$WORK/disable-read-count")
	printf '%s\n' "$((read_count + 1))" >"$WORK/disable-read-count"
	[ "$read_count" -eq 0 ] || uci -q get "firewall.$1.log" || true
}
disable_wan_logging >"$WORK/disable.out"
eval "$original_read_function"
case "$(cat "$WORK/disable.out")" in
	*'"ok":true,"changed":true'*) ;;
	*) die "coherent section read failed to recover disable: $(cat "$WORK/disable.out")" ;;
esac
[ "${ZONE_LOG[wan]}" = 2 ] && [ "$COMMIT_COUNT" = 1 ] && [ ! -f "$WAN_LOG_BASELINE_FILE" ] \
	|| die "alternate read did not disable and retire baseline"
reset_anonymous 'wan lan'
ZONE_LOG[wan]=''
disable_wan_logging >"$WORK/disable.out"
case "$(cat "$WORK/disable.out")" in
	*'"ok":true,"changed":false'*) ;;
	*) die "verified unset disable failed: $(cat "$WORK/disable.out")" ;;
esac
ok "disable rejects unreadable log, uses coherent alternate read and accepts verified unset"

# An omitted expected mask cannot silently disable the commit gate.
reset_anonymous 'wan lan'
find_wan_zone_section_state
zone="$WAN_ZONE_FOUND"
before_generation=$(cat "$FWLIVE_WAN_LOG_GENERATION_FILE" 2>/dev/null || true)
if commit_wan_log_change "$zone" '"wan"' 3 >"$WORK/gate.out"; then
	die "commit gate accepted an omitted expected mask"
fi
[ "${ZONE_LOG[wan]}" = 2 ] && [ "$STAGED" = 0 ] && [ "$COMMIT_COUNT" = 0 ] \
	&& [ "$(cat "$FWLIVE_WAN_LOG_GENERATION_FILE" 2>/dev/null || true)" = "$before_generation" ] \
	|| die "omitted expected mask changed state"

# An independently committed mask immediately before the gate cannot be
# overwritten by a target computed from the earlier mask.
original_commit_function=$(declare -f commit_wan_log_change)
eval "$(declare -f commit_wan_log_change | sed '1s/commit_wan_log_change/original_commit_wan_log_change/')"
for action in enable disable; do
	reset_anonymous 'wan lan'
	if [ "$action" = disable ]; then
		ZONE_LOG[wan]=2
		seed_baseline
		ZONE_LOG[wan]=3
	else
		ZONE_LOG[wan]=2
	fi
	commit_wan_log_change() {
		ZONE_LOG[wan]=4
		original_commit_wan_log_change "$@"
	}
	"${action}_wan_logging" >"$WORK/gate.out"
	case "$(cat "$WORK/gate.out")" in
		*'"error":"wan_zone_identity_changed"'*) ;;
		*) die "$action accepted a changed pre-stage mask: $(cat "$WORK/gate.out")" ;;
	esac
	[ "${ZONE_LOG[wan]}" = 4 ] && [ "$COMMIT_COUNT" = 0 ] && [ "$RELOAD_COUNT" = 0 ] \
		&& [ -f "$WAN_LOG_BASELINE_FILE" ] || die "$action gate did not preserve state"
done
eval "$original_commit_function"
unset -f original_commit_wan_log_change
ok "toggle refuses a committed mask change before staging"

# Under errexit, unlink failure must not suppress the raced-commit JSON.
(
	set -e
	reload_firewall() { return 0; }
	drop_wan_log_baseline_after_disable() { return 1; }
	WAN_LOG_COMMIT_GENERATION=1
	report_wan_log_after_commit 2 '"wan"' '@zone[0]' 1 0 fail success 1
	printf '\ncompleted\n'
) >"$WORK/raced.out"
case "$(cat "$WORK/raced.out")" in
	*'"error":"firewall_commit_raced"'*completed*) ;;
	*) die "unlink failure suppressed raced commit response" ;;
esac
ok "raced commit reports JSON under errexit when marker cleanup fails"

# A successful disable must report a failed marker unlink and preserve recovery.
reset_anonymous 'wan lan'
seed_baseline
ZONE_LOG[wan]=3
FAIL_BASELINE_UNLINK=1
rm() {
	if [ "$FAIL_BASELINE_UNLINK" = 1 ] && [ "$#" = 2 ] && [ "$1" = -f ] && [ "$2" = "$WAN_LOG_BASELINE_FILE" ]; then
		return 1
	fi
	command rm "$@"
}
disable_wan_logging >"$WORK/disable.out"
case "$(cat "$WORK/disable.out")" in
	*'"ok":false,"changed":true'*'"error":"baseline_cleanup_failed"'*) ;;
	*) die "disable did not report applied change and failed marker cleanup" ;;
esac
[ "${ZONE_LOG[wan]}" = 2 ] && [ -f "$WAN_LOG_BASELINE_FILE" ] || die "disable did not retain marker after unlink failure"
# A retry with unchanged value reloads and retires the marker.
FAIL_BASELINE_UNLINK=0
before_reload=$RELOAD_COUNT
disable_wan_logging >"$WORK/disable.out"
[ "$RELOAD_COUNT" -gt "$before_reload" ] && [ ! -e "$WAN_LOG_BASELINE_FILE" ] || die "equal-value disable retry failed"
unset -f rm
ok "disable reports unlink failure and equal-value retry reloads"

# A privileged operator can turn logging back on while an already-off Disable
# waits for the retry reload. Keep the marker retirement (the new mask belongs
# to the operator), but report that the no-op response raced.
reset_anonymous 'wan lan'
ZONE_LOG[wan]=2
seed_baseline
reload_firewall() {
	RELOAD_COUNT=$((RELOAD_COUNT + 1))
	ZONE_LOG[wan]=3
	COMMIT_COUNT=$((COMMIT_COUNT + 1))
	return 0
}
disable_wan_logging >"$WORK/disable.out"
eval "$original_reload_function"
case "$(cat "$WORK/disable.out")" in
	*'"error":"firewall_commit_raced"'*) ;;
	*) die "already-off Disable hid a committed on-mask: $(cat "$WORK/disable.out")" ;;
esac
[ "${ZONE_LOG[wan]}" = 3 ] && [ "$RELOAD_COUNT" -eq 1 ] \
	&& [ "$COMMIT_COUNT" -eq 1 ] && [ "$STAGED" = 0 ] \
	&& [ ! -e "$WAN_LOG_BASELINE_FILE" ] \
	|| die "already-off race changed operator state or kept the stale marker"
ok "already-off Disable reports operator on-mask after retry reload"

# A cleanup failure must still allow the race read. Without a race, keep
# reporting the cleanup failure on the same already-off retry path.
rm() {
	if [ "$#" = 2 ] && [ "$1" = -f ] && [ "$2" = "$WAN_LOG_BASELINE_FILE" ]; then return 1; fi
	command rm "$@"
}
for retry_case in cleanup-only cleanup-and-race; do
	reset_anonymous 'wan lan'
	ZONE_LOG[wan]=2
	seed_baseline
	expected_error=baseline_cleanup_failed
	expected_mask=2
	expected_commits=0
	if [ "$retry_case" = cleanup-and-race ]; then
		expected_error=firewall_commit_raced
		expected_mask=3
		expected_commits=1
	fi
	reload_firewall() {
		RELOAD_COUNT=$((RELOAD_COUNT + 1))
		if [ "$retry_case" = cleanup-and-race ]; then
			ZONE_LOG[wan]=3
			COMMIT_COUNT=$((COMMIT_COUNT + 1))
		fi
		return 0
	}
	disable_wan_logging >"$WORK/disable.out"
	case "$(cat "$WORK/disable.out")" in
		*'"ok":false,"changed":false'*"\"error\":\"$expected_error\""*) ;;
		*) die "$retry_case: expected $expected_error: $(cat "$WORK/disable.out")" ;;
	esac
	[ "${ZONE_LOG[wan]}" = "$expected_mask" ] && [ "$RELOAD_COUNT" -eq 1 ] \
		&& [ "$COMMIT_COUNT" -eq "$expected_commits" ] && [ "$STAGED" = 0 ] \
		&& [ -f "$WAN_LOG_BASELINE_FILE" ] || die "$retry_case changed mask or lost marker"
	eval "$original_reload_function"
done
unset -f rm
ok "already-off Disable reports verified race even when marker unlink fails"

# If the old anonymous ordinal now names a logged LAN, it must not be
# mistaken for a WAN race. The WAN remains off after its reorder.
reset_anonymous 'wan lan'
ZONE_LOG[wan]=2
seed_baseline
reload_firewall() {
	RELOAD_COUNT=$((RELOAD_COUNT + 1))
	printf 'lan wan\n' >"$ORDER_FILE"
	return 0
}
disable_wan_logging >"$WORK/disable.out"
eval "$original_reload_function"
case "$(cat "$WORK/disable.out")" in
	*'"ok":true,"changed":false'*) ;;
	*) die "reordered LAN was reported as an on-mask WAN race: $(cat "$WORK/disable.out")" ;;
esac
[ "${ZONE_LOG[wan]}" = 2 ] && [ "${ZONE_LOG[lan]}" = 7 ] \
	&& [ "$RELOAD_COUNT" -eq 1 ] && [ "$COMMIT_COUNT" -eq 0 ] \
	|| die "already-off reorder changed a zone"
ok "already-off Disable ignores a logged replacement at the old ordinal"

# Unset and zero are the same mask even though the recovery record keeps its
# original raw spelling for the later uninstall restore.
reset_anonymous 'wan lan' wan lan wan lan ppp+ br-lan 0
seed_baseline
ZONE_LOG[wan]=1
rm() {
	if [ "$#" = 2 ] && [ "$1" = -f ] && [ "$2" = "$WAN_LOG_BASELINE_FILE" ]; then return 1; fi
	command rm "$@"
}
disable_wan_logging >"$WORK/disable.out"
unset -f rm
case "$(cat "$WORK/disable.out")" in
	*'"error":"baseline_cleanup_failed"'*) ;;
	*) die "zero baseline disable did not report unlink failure" ;;
esac
[ -z "${ZONE_LOG[wan]}" ] && [ -f "$WAN_LOG_BASELINE_FILE" ] || die "disable did not leave unset mask and marker"
enable_wan_logging >"$WORK/enable.out"
case "$(cat "$WORK/enable.out")" in
	*'"ok":true,"changed":true'*) ;;
	*) die "enable rejected equivalent unset and zero masks" ;;
esac
[ "${ZONE_LOG[wan]}" = 1 ] || die "equivalent zero mask enabled wrong value"
restore_wan_log_baseline || die "equivalent zero baseline did not restore"
[ "${ZONE_LOG[wan]}" = 0 ] || die "uninstall did not restore raw zero baseline"
ok "equivalent unset and zero masks permit enable and preserve raw baseline"

reset_anonymous 'wan lan'
seed_baseline
ZONE_LOG[wan]=002
enable_wan_logging >"$WORK/enable.out"
case "$(cat "$WORK/enable.out")" in
	*'"ok":true,"changed":true'*) ;;
	*) die "enable rejected equivalent decimal mask spelling" ;;
esac
[ "${ZONE_LOG[wan]}" = 3 ] || die "decimal equivalent enabled wrong mask"
ok "equivalent decimal masks permit enable"

reset_anonymous 'wan lan'
seed_baseline
ZONE_LOG[wan]=0
saved_record=$(cat "$WAN_LOG_BASELINE_FILE")
enable_wan_logging >"$WORK/enable.out"
case "$(cat "$WORK/enable.out")" in
	*'"error":"baseline_value_mismatch"'*) ;;
	*) die "enable reused stale off-mask baseline" ;;
esac
[ "$COMMIT_COUNT" = 0 ] && [ "${ZONE_LOG[wan]}" = 0 ] || die "stale baseline refusal wrote UCI"
if restore_wan_log_baseline; then die "uninstall restored a stale off-mask baseline"; fi
[ "${ZONE_LOG[wan]}" = 0 ] && [ "$(cat "$WAN_LOG_BASELINE_FILE")" = "$saved_record" ] || die "stale restore changed state"
ok "stale off-mask blocks enable and uninstall without writes"

reset_anonymous 'wan lan'
seed_baseline
rm() {
	if [ "$#" = 2 ] && [ "$1" = -f ] && [ "$2" = "$WAN_LOG_BASELINE_FILE" ]; then return 1; fi
	command rm "$@"
}
if restore_wan_log_baseline; then die "restore hid a failed marker unlink"; fi
[ -f "$WAN_LOG_BASELINE_FILE" ] || die "failed restore unlink lost marker"
unset -f rm
before_reload=$RELOAD_COUNT
restore_wan_log_baseline || die "equal baseline restore retry failed"
[ "$RELOAD_COUNT" -gt "$before_reload" ] && [ ! -e "$WAN_LOG_BASELINE_FILE" ] || die "equal baseline did not reload and retire marker"
ok "equal baseline uninstall retries reload"

# Equivalent off-mask spellings require no write, but reload must succeed
# and both the raw current value and raw marker must remain unchanged.
for pair in 'unset:unset' '0:unset' 'unset:0' '002:2' '2:002'; do
	reset_anonymous 'wan lan'
	baseline_value=${pair%%:*}
	current_value=${pair#*:}
	[ "$baseline_value" != unset ] || baseline_value=''
	[ "$current_value" != unset ] || current_value=''
	ZONE_LOG[wan]="$baseline_value"
	seed_baseline
	ZONE_LOG[wan]="$current_value"
	restore_wan_log_baseline || die "equivalent off-mask restore failed: $pair"
	[ "$COMMIT_COUNT" = 0 ] && [ "${ZONE_LOG[wan]}" = "$current_value" ] || die "equivalent restore rewrote UCI: $pair"
	[ "$RELOAD_COUNT" = 1 ] && [ ! -e "$WAN_LOG_BASELINE_FILE" ] || die "equivalent restore did not reload and retire: $pair"
done
ok "equivalent off masks reload without rewriting UCI"

# A later operator-owned on-mask must not be replaced by the older saved
# baseline. Only fwlive's filter-log bit is covered by the marker.
reset_anonymous 'wan lan'
ZONE_LOG[wan]=2
seed_baseline
saved_record=$(cat "$WAN_LOG_BASELINE_FILE")
ZONE_LOG[wan]=5
: >"$WORK/operator-restore.log"
logger() { printf '%s\n' "$*" >>"$WORK/operator-restore.log"; }
if restore_wan_log_baseline; then die "operator on-mask edit was overwritten"; fi
eval "$original_logger_function"
[ "${ZONE_LOG[wan]}" = 5 ] && [ "$COMMIT_COUNT" = 0 ] && [ "$RELOAD_COUNT" = 0 ] \
	&& [ "$(cat "$WAN_LOG_BASELINE_FILE")" = "$saved_record" ] \
	|| die "operator on-mask refusal changed UCI, reload, or marker"
grep -q 'enabled mask differs from saved baseline' "$WORK/operator-restore.log" \
	|| die "operator on-mask refusal lacked a diagnostic"
ok "uninstall keeps a later operator on-mask edit and recovery marker"

# Decimal spellings that describe the same non-filter bits still restore the
# original raw baseline, while an oversized marker fails before arithmetic.
reset_anonymous 'wan lan'
ZONE_LOG[wan]=002
seed_baseline
ZONE_LOG[wan]=3
restore_wan_log_baseline || die "equivalent decimal on-mask restore failed"
[ "${ZONE_LOG[wan]}" = 002 ] && [ "$COMMIT_COUNT" = 1 ] \
	&& [ ! -e "$WAN_LOG_BASELINE_FILE" ] \
	|| die "equivalent decimal on-mask did not restore raw baseline"
reset_anonymous 'wan lan'
ZONE_LOG[wan]=12345678901234567890
seed_baseline
ZONE_LOG[wan]=3
if restore_wan_log_baseline; then die "oversized baseline authorized restore"; fi
[ "${ZONE_LOG[wan]}" = 3 ] && [ "$COMMIT_COUNT" = 0 ] \
	&& [ "$RELOAD_COUNT" = 0 ] && [ -f "$WAN_LOG_BASELINE_FILE" ] \
	|| die "oversized baseline refusal changed state"
ok "on-mask guard accepts equivalent decimals and rejects oversized baseline"

original_reload=$(declare -f reload_firewall)
reset_anonymous 'wan lan'
ZONE_LOG[wan]=0
seed_baseline
ZONE_LOG[wan]=''
reload_firewall() { RELOAD_COUNT=$((RELOAD_COUNT + 1)); ZONE_LOG[wan]=0; return 0; }
if restore_wan_log_baseline; then die "changed raw current value was accepted after reload"; fi
[ "$COMMIT_COUNT" = 0 ] && [ -f "$WAN_LOG_BASELINE_FILE" ] || die "raw-value race discarded marker or wrote UCI"
eval "$original_reload"
ok "equivalent off-mask path rejects post-reload spelling changes"

# The marker must match its original raw identity and value after reload.
reset_anonymous 'wan lan'
ZONE_LOG[wan]=2
seed_baseline
ZONE_LOG[wan]=002
REPLACE_MARKER_ON_RELOAD=1
if restore_wan_log_baseline; then die "replacement marker was accepted for equivalent mask"; fi
[ "$COMMIT_COUNT" = 0 ] && [ -f "$WAN_LOG_BASELINE_FILE" ] || die "replacement marker was discarded"
wan_log_baseline_read "$WAN_LOG_BASELINE_FILE" || die "replacement marker is unreadable"
[ "$WAN_LOG_BASELINE_VALUE" = 0 ] || die "replacement marker was changed"
ok "equivalent off-mask path retains a replaced marker"

# A race during the final read must retain the marker even if its numeric mask
# still matches; the original current spelling is the ownership checkpoint.
reset_anonymous 'wan lan'
ZONE_LOG[wan]=2
seed_baseline
ZONE_LOG[wan]=002
original_readback=$(declare -f wan_log_baseline_read_current_value)
eval "$(declare -f wan_log_baseline_read_current_value | sed '1s/wan_log_baseline_read_current_value/original_baseline_read_current_value/')"
readback_count=0
wan_log_baseline_read_current_value() {
	readback_count=$((readback_count + 1))
	[ "$readback_count" != 3 ] || ZONE_LOG[wan]=2
	original_baseline_read_current_value
}
if restore_wan_log_baseline; then die "final-read spelling race was accepted"; fi
eval "$original_readback"
unset -f original_baseline_read_current_value
[ "$COMMIT_COUNT" = 0 ] && [ -f "$WAN_LOG_BASELINE_FILE" ] || die "final-read race discarded marker or wrote UCI"
ok "equivalent off-mask path rejects final-read spelling changes"

for baseline_value in '' 0; do
	reset_anonymous 'wan lan'
	ZONE_LOG[wan]="$baseline_value"
	seed_baseline
	ZONE_LOG[wan]=2
	FAIL_GET_OPTION=log
	if restore_wan_log_baseline; then die "failed log read was treated as absent"; fi
	[ "${ZONE_LOG[wan]}" = 2 ] && [ "$COMMIT_COUNT" = 0 ] && [ "$RELOAD_COUNT" = 0 ] \
		&& [ -f "$WAN_LOG_BASELINE_FILE" ] || die "failed log read changed state"
done
ok "equal and equivalent unset paths reject a failed read of a configured log option"

reset_anonymous 'wan lan'
ZONE_LOG[wan]=''
seed_baseline
reload_firewall() {
	RELOAD_COUNT=$((RELOAD_COUNT + 1))
	ZONE_LOG[wan]=2
	FAIL_GET_OPTION=log
}
if restore_wan_log_baseline; then die "failed post-reload read was treated as absent"; fi
eval "$original_reload"
[ "${ZONE_LOG[wan]}" = 2 ] && [ "$COMMIT_COUNT" = 0 ] && [ "$RELOAD_COUNT" = 1 ] \
	&& [ -f "$WAN_LOG_BASELINE_FILE" ] || die "failed post-reload read lost operator state"
ok "equal unset path retains baseline when a configured option fails read after reload"

for invalid in bad 12345678901234567890; do
	reset_anonymous 'wan lan'
	ZONE_LOG[wan]=0
	seed_baseline
	ZONE_LOG[wan]="$invalid"
	if restore_wan_log_baseline; then die "invalid current mask was accepted: $invalid"; fi
	[ "$COMMIT_COUNT" = 0 ] && [ -f "$WAN_LOG_BASELINE_FILE" ] || die "invalid mask changed state"
done
ok "invalid masks do not retire baseline"

reset_anonymous 'wan lan'
seed_baseline
ZONE_LOG[wan]=3
printf 'lan wan\n' >"$ORDER_FILE"
restore_wan_log_baseline || die "same anonymous zone did not restore after selector reorder"
[ "${ZONE_LOG[wan]}" = 2 ] || die "anonymous reorder restored the wrong WAN value"
[ "${ZONE_LOG[lan]}" = 7 ] || die "anonymous reorder changed LAN log"
[ ! -e "$WAN_LOG_BASELINE_FILE" ] || die "successful anonymous restore did not retire marker"
ok "anonymous WAN identity survives @zone index reorder"

reset_anonymous 'wan lan'
seed_baseline
ZONE_LOG[wan]=3
ZONE_NAME[wan]=internet
ZONE_NETWORK[wan]=lan
ZONE_DEVICE[wan]=br-oldwan
ZONE_NAME[lan]=wan
ZONE_NETWORK[lan]=wan
ZONE_DEVICE[lan]=eth1
ZONE_LOG[lan]=6
if restore_wan_log_baseline; then
	die "restore must refuse a different selected WAN zone"
fi
[ "${ZONE_LOG[wan]}" = 3 ] || die "mismatched restore changed the original zone"
[ "${ZONE_LOG[lan]}" = 6 ] || die "mismatched restore changed the replacement WAN zone"
[ -f "$WAN_LOG_BASELINE_FILE" ] || die "mismatched restore discarded the marker"
ok "restore refuses a different WAN zone and retains the marker"

COMMIT_COUNT=0
saved_record=$(cat "$WAN_LOG_BASELINE_FILE")
enable_wan_logging >"$WORK/enable.out"
out=$(cat "$WORK/enable.out")
case "$out" in
	*'"error":"baseline_identity_mismatch"'*) ;;
	*) die "Enable with a mismatched V2 marker should fail before UCI mutation: $out" ;;
esac
[ "${ZONE_LOG[lan]}" = 6 ] || die "Enable changed replacement WAN despite marker mismatch"
[ "$COMMIT_COUNT" -eq 0 ] || die "Enable committed with a mismatched V2 marker"
[ "$STAGED" = 0 ] || die "Enable left UCI staging with a mismatched V2 marker"
[ "$(cat "$WAN_LOG_BASELINE_FILE")" = "$saved_record" ] || die "Enable changed the mismatched V2 marker"
ok "Enable refuses a mismatched versioned marker before UCI mutation"

# A valid saved record alone is not proof of a mismatch if the current
# identity cannot be captured. Keep the generic error and do not stage UCI.
ZONE_NAME[wan]=wan
ZONE_LOG[wan]=6
enable_wan_logging >"$WORK/enable.out"
case "$(cat "$WORK/enable.out")" in
	*'"error":"baseline_snapshot_failed"'*) ;;
	*) die "unavailable identity must retain the generic snapshot error" ;;
esac
ZONE_NAME[wan]=internet
ZONE_LOG[wan]=1
[ "$COMMIT_COUNT" -eq 0 ] && [ "$STAGED" = 0 ] || die "unavailable identity changed UCI"
[ -f "$WAN_LOG_BASELINE_FILE" ] || die "unavailable identity discarded marker"
ok "unavailable identity retains the generic snapshot error"

# On hosts where chmod can deny this user access, exercise the actual open
# failure as well; privileged runners exercise it in the lifecycle fixture.
chmod 000 "$WAN_LOG_BASELINE_FILE"
if ! cat "$WAN_LOG_BASELINE_FILE" >/dev/null 2>&1; then
	enable_wan_logging >"$WORK/enable.out" 2>/dev/null
	case "$(cat "$WORK/enable.out")" in
		*'"error":"baseline_snapshot_failed"'*) ;;
		*) die "unreadable marker must retain the generic snapshot error" ;;
	esac
	[ "$COMMIT_COUNT" -eq 0 ] && [ "$STAGED" = 0 ] || die "unreadable marker changed UCI"
	ok "unreadable marker retains the generic snapshot error"
else
	echo "zone-baseline test SKIP: current user can read chmod 000 marker" >&2
fi
chmod 600 "$WAN_LOG_BASELINE_FILE"
[ "$(cat "$WAN_LOG_BASELINE_FILE")" = "$saved_record" ] || die "unreadable marker changed"

# Already-on Enable continues to ignore snapshot failures, including mismatch.
ZONE_LOG[lan]=7
enable_wan_logging >"$WORK/enable.out"
case "$(cat "$WORK/enable.out")" in
	*'"ok":true'*'"changed":false'*) ;;
	*) die "already-on Enable must remain a no-op with mismatched marker" ;;
esac
[ "$COMMIT_COUNT" -eq 0 ] && [ "$STAGED" = 0 ] || die "already-on Enable changed UCI"
[ "$(cat "$WAN_LOG_BASELINE_FILE")" = "$saved_record" ] || die "already-on Enable changed marker"
ZONE_LOG[lan]=6
ok "already-on Enable preserves the mismatched marker"

# A malformed record is not a confirmed identity mismatch either.
printf 'malformed\n' >"$WAN_LOG_BASELINE_FILE"
enable_wan_logging >"$WORK/enable.out"
case "$(cat "$WORK/enable.out")" in
	*'"error":"baseline_snapshot_failed"'*) ;;
	*) die "malformed marker must retain the generic snapshot error" ;;
esac
[ "$COMMIT_COUNT" -eq 0 ] && [ "$STAGED" = 0 ] || die "malformed marker changed UCI"
[ "$(cat "$WAN_LOG_BASELINE_FILE")" = malformed ] || die "malformed marker changed"
ok "malformed marker retains the generic snapshot error"

# Optional UCI gets may fail even when the option is configured. A failure
# is not evidence that the saved zone differs; section show confirms absence.
for mode in anonymous named; do
	for failed_option in name network device; do
		reset_anonymous 'wan lan'
		if [ "$mode" = named ]; then ANONYMOUS=0; fi
		# Named fallback differs from the recorded explicit name.
		if [ "$failed_option" = name ] && [ "$mode" = named ]; then
			ZONE_NAME[wan]=internet
		fi
		seed_baseline
		ZONE_LOG[wan]=0
		FAIL_GET_OPTION="$failed_option"
		ACTION_FILE="$WORK/action"
		rm -f "$ACTION_FILE"
		( enable_wan_logging ) >"$WORK/failed-option.out"
		case "$(cat "$WORK/failed-option.out")" in
			*'"error":"baseline_snapshot_failed"'*) ;;
			*) die "$mode $failed_option read failure must remain generic" ;;
		esac
		[ ! -e "$ACTION_FILE" ] || die "$mode $failed_option failure staged a UCI change"
		[ -f "$WAN_LOG_BASELINE_FILE" ] || die "$mode $failed_option failure discarded marker"
	done
done
ok "configured optional read failures stay generic for named and anonymous zones"

for mode in anonymous named; do
	reset_anonymous 'wan lan'
	if [ "$mode" = named ]; then ANONYMOUS=0; fi
	seed_baseline
	ZONE_LOG[wan]=0
	ZONE_DEVICE[wan]=''
	ACTION_FILE="$WORK/action"
	rm -f "$ACTION_FILE"
	( enable_wan_logging ) >"$WORK/absent-option.out"
	case "$(cat "$WORK/absent-option.out")" in
		*'"error":"baseline_identity_mismatch"'*) ;;
		*) die "$mode genuine absent device must report mismatch" ;;
	esac
	[ ! -e "$ACTION_FILE" ] || die "$mode absent device staged a UCI change"
	[ -f "$WAN_LOG_BASELINE_FILE" ] || die "$mode absent device discarded marker"
	FAIL_SECTION_SHOW=1
	( enable_wan_logging ) >"$WORK/failed-show.out"
	case "$(cat "$WORK/failed-show.out")" in
		*'"error":"baseline_snapshot_failed"'*) ;;
		*) die "$mode failed section show must remain generic" ;;
	esac
done
ok "genuinely absent fields report mismatch only after successful section show"

for absent_option in name network; do
	reset_anonymous 'wan lan'
	ANONYMOUS=0
	if [ "$absent_option" = name ]; then ZONE_NAME[wan]=internet; fi
	seed_baseline
	ZONE_LOG[wan]=0
	if [ "$absent_option" = name ]; then ZONE_NAME[wan]=''; else ZONE_NETWORK[wan]=''; fi
	ACTION_FILE="$WORK/action"
	rm -f "$ACTION_FILE"
	( enable_wan_logging ) >"$WORK/absent-option.out"
	case "$(cat "$WORK/absent-option.out")" in
		*'"error":"baseline_identity_mismatch"'*) ;;
		*) die "genuinely absent $absent_option must report mismatch" ;;
	esac
	[ ! -e "$ACTION_FILE" ] || die "absent $absent_option staged a UCI change"
	FAIL_SECTION_SHOW=1
	( enable_wan_logging ) >"$WORK/failed-show.out"
	case "$(cat "$WORK/failed-show.out")" in
		*'"error":"baseline_snapshot_failed"'*) ;;
		*) die "failed section show with absent $absent_option must remain generic" ;;
	esac
	[ ! -e "$ACTION_FILE" ] || die "failed section show with absent $absent_option staged a UCI change"
	[ -f "$WAN_LOG_BASELINE_FILE" ] || die "failed section show with absent $absent_option discarded marker"
done
ok "absent named-zone name and network are confirmed before mismatch"
ACTION_FILE=''

# Restore the valid marker for the subsequent disable test.
reset_anonymous 'wan lan'
seed_baseline
ZONE_NAME[wan]=internet
ZONE_NETWORK[wan]=lan
ZONE_DEVICE[wan]=br-oldwan
ZONE_NAME[lan]=wan
ZONE_NETWORK[lan]=wan
ZONE_DEVICE[lan]=eth1
ZONE_LOG[lan]=6

ZONE_LOG[lan]=7
disable_wan_logging >"$WORK/disable.out"
out=$(cat "$WORK/disable.out")
case "$out" in
	*'"ok":true'*'"changed":true'*) ;;
	*) die "Disable on replacement WAN should complete: $out" ;;
esac
[ "${ZONE_LOG[lan]}" = 6 ] || die "Disable did not update the selected replacement WAN"
[ -f "$WAN_LOG_BASELINE_FILE" ] || die "Disable on another zone discarded the old zone marker"
ok "Disable on a different selected zone retains the old zone marker"

reset_anonymous 'wan lan'
seed_baseline
ZONE_LOG[wan]=3
ZONE_NAME[lan]=wan
ZONE_NETWORK[lan]=lan
if restore_wan_log_baseline; then
	die "duplicate effective zone names must make restore fail closed"
fi
[ "${ZONE_LOG[wan]}" = 3 ] || die "duplicate name restore changed WAN log"
[ -f "$WAN_LOG_BASELINE_FILE" ] || die "duplicate name restore discarded marker"
ok "duplicate effective zone names fail closed"

reset_anonymous 'wan lan'
seed_baseline
ZONE_LOG[wan]=3
ZONE_DEVICE[wan]=eth1
if restore_wan_log_baseline; then
	die "device reassignment must make restore fail closed"
fi
[ "${ZONE_LOG[wan]}" = 3 ] || die "device reassignment restore changed WAN log"
[ -f "$WAN_LOG_BASELINE_FILE" ] || die "device reassignment restore discarded marker"
ok "device binding changes fail closed"

reset_anonymous 'wan lan'
seed_baseline
ZONE_LOG[wan]=3
ZONE_NETWORK[wan]=''
if restore_wan_log_baseline; then
	die "omitted network must differ from an explicit WAN network binding"
fi
[ "${ZONE_LOG[wan]}" = 3 ] || die "network binding change modified the WAN log"
[ -f "$WAN_LOG_BASELINE_FILE" ] || die "network binding change discarded the marker"
ok "an omitted network binding differs from a configured WAN network"

reset_anonymous 'wan lan'
seed_baseline
ZONE_LOG[wan]=3
: >"$REORDER_TRIGGER"
if restore_wan_log_baseline; then
	die "reorder between selector and cfg resolution must fail closed"
fi
[ "${ZONE_LOG[wan]}" = 3 ] || die "cfg identity race changed original WAN log"
[ "${ZONE_LOG[lan]}" = 7 ] || die "cfg identity race changed replacement zone log"
[ "$COMMIT_COUNT" -eq 0 ] || die "cfg identity race committed an update"
[ -f "$WAN_LOG_BASELINE_FILE" ] || die "cfg identity race discarded marker"
ok "canonical-section identity check blocks an index-reorder race"

reset_anonymous 'wan lan'
seed_baseline
ZONE_LOG[wan]=3
REORDER_AFTER_STAGE=1
if restore_wan_log_baseline >"$WORK/restore.out"; then
	die "reorder after staging must fail closed"
fi
[ "${ZONE_LOG[wan]}" = 3 ] || die "post-stage reorder changed original WAN log"
[ "${ZONE_LOG[lan]}" = 7 ] || die "post-stage reorder changed replacement zone log"
[ "$COMMIT_COUNT" -eq 0 ] || die "post-stage reorder committed an update"
[ "$STAGED" = 0 ] || die "post-stage reorder left the owned option staged"
[ -f "$WAN_LOG_BASELINE_FILE" ] || die "post-stage reorder discarded the marker"
ok "post-stage reorder reverts only the originally staged option"

reset_anonymous 'wan lan'
seed_baseline
ZONE_LOG[wan]=3
REPLACE_MARKER_ON_RELOAD=1
if restore_wan_log_baseline; then
	die "restore must keep a marker replaced during unlocked reload"
fi
[ -f "$WAN_LOG_BASELINE_FILE" ] || die "marker replacement during reload was discarded"
wan_log_baseline_read "$WAN_LOG_BASELINE_FILE" || die "replacement marker became malformed"
[ "$WAN_LOG_BASELINE_VALUE" = 0 ] || die "replacement marker value was not retained"
ok "restore keeps a replacement marker created during unlocked reload"

reset_anonymous 'wan lan'
printf '2' >"$WAN_LOG_LEGACY_BASELINE_FILE"
ZONE_LOG[wan]=1
if restore_wan_log_baseline; then
	die "unbound legacy value must not be applied to the selected zone"
fi
[ "${ZONE_LOG[wan]}" = 1 ] || die "legacy restore changed UCI"
[ "$(cat "$WAN_LOG_LEGACY_BASELINE_FILE")" = 2 ] || die "legacy restore discarded its marker"
ok "unbound legacy marker remains without an automatic UCI write"
enable_wan_logging >"$WORK/toggle-result"
case "$(cat "$WORK/toggle-result")" in
	*'"ok":true'*'"changed":false'*) ;;
	*) die "legacy marker must allow already-on Enable" ;;
esac
[ "$COMMIT_COUNT" = 0 ] || die "already-on Enable committed with a legacy marker"
[ ! -e "$WAN_LOG_BASELINE_FILE" ] || die "already-on Enable created a bound baseline beside a legacy marker"
disable_wan_logging >"$WORK/toggle-result"
case "$(cat "$WORK/toggle-result")" in
	*'"ok":true'*'"changed":true'*) ;;
	*) die "legacy marker must not prevent explicit Disable" ;;
esac
[ "$(cat "$WAN_LOG_LEGACY_BASELINE_FILE")" = 2 ] || die "Disable discarded an unbound legacy marker"
ok "explicit Disable changes logging and keeps the unbound legacy marker"
enable_wan_logging >"$WORK/toggle-result"
case "$(cat "$WORK/toggle-result")" in
	*'"ok":false'*'"error":"legacy_baseline_present"'*) ;;
	*) die "mutating Enable must report an unbound legacy marker" ;;
esac
[ -z "${ZONE_LOG[wan]}" ] || die "Enable changed UCI without a bound baseline"
[ "$COMMIT_COUNT" = 1 ] || die "Enable committed with a legacy marker"
[ "$STAGED" = 0 ] || die "Enable staged a change with a legacy marker"
[ "$(cat "$WAN_LOG_LEGACY_BASELINE_FILE")" = 2 ] || die "Enable discarded an unbound legacy marker"
[ ! -e "$WAN_LOG_BASELINE_FILE" ] || die "Enable created a bound record beside a legacy marker"
ok "mutating Enable refuses an unbound legacy marker"

reset_anonymous 'wan lan'
seed_baseline
[ ! -e "$WAN_LOG_LEGACY_BASELINE_FILE" ] || die "new record occupied the legacy filename"
saved_record=$(cat "$WAN_LOG_BASELINE_FILE")
printf '4' >"$WAN_LOG_LEGACY_BASELINE_FILE"
ZONE_LOG[wan]=3
if restore_wan_log_baseline; then
	die "restore must refuse conflicting legacy and versioned markers"
fi
[ "${ZONE_LOG[wan]}" = 3 ] || die "restore changed UCI with conflicting markers"
disable_wan_logging >"$WORK/toggle-result"
[ "$(cat "$WAN_LOG_BASELINE_FILE")" = "$saved_record" ] || die "Disable lost the versioned marker"
[ "$(cat "$WAN_LOG_LEGACY_BASELINE_FILE")" = 4 ] || die "Disable lost the legacy marker"
enable_wan_logging >"$WORK/toggle-result"
case "$(cat "$WORK/toggle-result")" in
	*'"ok":false'*'"error":"legacy_baseline_present"'*) ;;
	*) die "mutating Enable must report an unbound legacy marker beside a versioned marker" ;;
esac
[ "$COMMIT_COUNT" = 1 ] || die "Enable committed with both markers present"
[ "$STAGED" = 0 ] || die "Enable staged a change with both markers present"
[ "$(cat "$WAN_LOG_BASELINE_FILE")" = "$saved_record" ] || die "Enable changed the versioned marker"
[ "$(cat "$WAN_LOG_LEGACY_BASELINE_FILE")" = 4 ] || die "Enable changed the legacy marker"
ok "new records use a separate path and both markers survive a downgrade conflict"

reset_anonymous 'wan lan'
ANONYMOUS=0
ZONE_SECTION_ID[wan]=wan
ZONE_SECTION_ID[lan]=lan
seed_baseline
ZONE_LOG[wan]=3
restore_wan_log_baseline || die "same named zone did not restore"
[ "${ZONE_LOG[wan]}" = 2 ] || die "named zone restore wrote the wrong value"
[ "${ZONE_LOG[lan]}" = 7 ] || die "named zone restore changed LAN log"
ok "named UCI section restores when its identity is unchanged"

reset_anonymous 'wan lan'
ANONYMOUS=0
ZONE_SECTION_ID[wan]=wan
ZONE_SECTION_ID[lan]=lan
seed_baseline
ZONE_LOG[wan]=3
ZONE_SECTION_ID[wan]=wan2
if restore_wan_log_baseline; then
	die "renamed named section must fail closed"
fi
[ "${ZONE_LOG[wan]}" = 3 ] || die "named section rename changed WAN log"
[ -f "$WAN_LOG_BASELINE_FILE" ] || die "named section rename discarded marker"
ok "renamed named UCI section fails closed"

# Restore selection skips formatting in both the snapshot and fallback
# lookups. Appends through subshells still reach this marker.
for scan_mode in snapshot fallback; do
	(
		reset_anonymous 'lan wan'
		if [ "$scan_mode" = fallback ]; then
			# The fixture's UCI show quoting for this name rejects the scanner.
			ZONE_NAME[lan]="l'an"
		fi
		seed_baseline
		ZONE_LOG[wan]=3
		WAN_ZONE_DIAGNOSTIC_JSON='"stale"'
		json_escape() {
			# Restore still prepares the selected zone's own error context.
			payload=$(cat)
			if [ "$payload" != '@zone[1]' ]; then
				printf x >>"$WORK/restore-escapes-$scan_mode"
			fi
			printf '%s' "$payload"
		}
		restore_wan_log_baseline || die "$scan_mode restore did not complete"
		[ "${ZONE_LOG[wan]}" = 2 ] || die "$scan_mode restore did not recover the log value"
		[ ! -e "$WORK/restore-escapes-$scan_mode" ] || die "$scan_mode restore formatted diagnostics"
		[ -z "$WAN_ZONE_DIAGNOSTIC_JSON" ] || die "$scan_mode restore kept stale diagnostics"
	)
done
ok "restore skips per-zone diagnostic formatting on snapshot and fallback"

# Status and no-WAN callers still receive an escaped, ordered list after a
# selection-only caller used the same shell.
(
	reset_anonymous 'lan wan'
	ZONE_NAME[lan]='l"an'
	ZONE_NAME[wan]=outside
	ZONE_NETWORK[wan]=outside
	find_wan_zone_section_state
	[ -z "$WAN_ZONE_FOUND" ] || die "missing WAN was selected"
	[ "$(wan_zone_diagnostic_json)" = '["l\"an","outside"]' ] || die "default diagnostics lost escaping"
	find_wan_zone_section_state selection_only
	[ -z "$WAN_ZONE_FOUND" ] || die "selection-only lookup selected a missing WAN"
	[ "$(wan_zone_diagnostic_json)" = '[]' ] || die "selection-only lookup kept stale diagnostics"
	find_wan_zone_section_state
	[ "$(no_wan_zone_error_json)" = '{"ok":false,"changed":false,"wan_zone":null,"error":"no_wan_zone","wan_zone_candidates":["l\"an","outside"]}' ] \
		|| die "default lookup after selection-only lost the no-WAN candidate list"
)
ok "default lookup still produces ordered, escaped failure diagnostics"

# Selection can use an anonymous network binding, but recovery must never
# use a missing name's ordinal as a stable key. Exercise both read paths.
for scan_mode in snapshot fallback; do
	(
		reset_anonymous 'lan wan'
		if [ "$scan_mode" = fallback ]; then
			wan_log_scan_firewall() { return 1; }
		fi
		ZONE_NAME[lan]=''
		ZONE_NETWORK[lan]='wwan wan60'
		find_wan_zone_section_state selection_only
		[ "$WAN_ZONE_FOUND" = '@zone[1]' ] || die "$scan_mode matched a partial token"
		ZONE_NETWORK[lan]='lan wan6'
		find_wan_zone_section_state selection_only
		[ "$WAN_ZONE_FOUND" = '@zone[0]' ] || die "$scan_mode ignored an earlier wan6 binding"
		if wan_log_zone_name_unique '@zone[0]'; then
			die "$scan_mode counted an anonymous ordinal as a name"
		fi
		ANONYMOUS=0
		ZONE_SECTION_ID[lan]=uplink
		wan_log_zone_name_unique uplink || die "$scan_mode lost the named section default"
		ZONE_NAME[wan]=uplink
		if wan_log_zone_name_unique uplink; then
			die "$scan_mode accepted an explicit name colliding with a section default"
		fi
	)
done
ok "WAN selection and unique identity distinguish anonymous and named defaults"

(
	reset_anonymous 'lan wan'
	ANONYMOUS=0
	ZONE_SECTION_ID[wan]=wan6
	ZONE_NAME[wan]=''
	ZONE_NETWORK[wan]=''
	WAN_LOG_BASELINE_NAME=wan6
	WAN_LOG_BASELINE_NETWORK=''
	WAN_LOG_BASELINE_DEVICE='ppp+'
	WAN_LOG_BASELINE_SECTION=wan6
	wan_log_snapshot_fast_read wan6 || die "snapshot lost the named wan6 default"
	[ -z "$WAN_LOG_SECTION_NETWORK" ] || die "selection default replaced the absent binding"
	ZONE_NETWORK[wan]=wan6
	if wan_log_snapshot_fast_read wan6; then
		die "snapshot treated an explicit network as an absent binding"
	fi
	ZONE_NETWORK[wan]=''
	ZONE_NAME[lan]=wan6
	if wan_log_snapshot_fast_read wan6; then
		die "snapshot accepted a duplicate of the default name"
	fi
)
ok "snapshot keeps selection defaults separate from the original binding"

# Matching "selector:name" as one shell pattern used to confuse a nonempty
# name ending in ]: with the delimiter after an anonymous ordinal.
(
	reset_anonymous 'wan lan' 'outside]:'
	WAN_LOG_BASELINE_NAME='outside]:'
	WAN_LOG_BASELINE_NETWORK=wan
	WAN_LOG_BASELINE_DEVICE='ppp+'
	WAN_LOG_BASELINE_SECTION=''
	wan_log_zone_name_unique "$WAN_LOG_BASELINE_NAME" || die "punctuated name lost uniqueness"
	wan_log_snapshot_fast_current '@zone[0]' || die "snapshot misread punctuation as an ordinal"
	ZONE_NAME[lan]="$WAN_LOG_BASELINE_NAME"
	if wan_log_snapshot_fast_current '@zone[0]'; then
		die "snapshot accepted a duplicate punctuated name"
	fi
)
ok "anonymous snapshots compare the selector and name separately"

# A large ordinary configuration must not launch UCI for every zone when
# selecting WAN and checking name uniqueness. The counter is file-backed since
# the helper invokes UCI inside command substitutions.
CALL_FILE="$WORK/calls"
: >"$CALL_FILE"
uci() {
	printf '.\n' >>"$CALL_FILE"
	case "$*" in
		'-q show firewall')
			for ((i = 0; i < 24; i++)); do
				printf "firewall.@zone[%s]=zone\nfirewall.@zone[%s].name='lan%s'\n" "$i" "$i" "$i"
			done
			printf "firewall.@zone[24]=zone\nfirewall.@zone[24].name='internet'\nfirewall.@zone[24].network='wan' 'wan6'\n"
			;;
		'-q get firewall.@zone[24]') printf 'zone\n' ;;
		'-q get firewall.@zone[24].name') printf 'internet\n' ;;
		'-q get firewall.@zone[24].network') printf 'wan wan6\n' ;;
		*) return 1 ;;
	esac
}
find_wan_zone_section_state
[ "$WAN_ZONE_FOUND" = '@zone[24]' ] || die "large scan did not select the WAN zone"
wan_log_zone_name_unique internet || die "large scan rejected a unique name"
[ "$(wc -l <"$CALL_FILE")" -eq 5 ] || die "large scan exceeded five UCI calls"
# Native UCI escapes an apostrophe as a closed quote, a backslash and two
# quotes. Decode that exact sequence, including in otherwise unused options.
wan_log_scan_firewall "firewall.foo=zone
firewall.foo.name='a'\\''b'
firewall.foo.description='other'\\''s value'" || die "native apostrophe rejected"
[ "$WAN_LOG_SCAN" = "foo|a'b|" ] || die "native apostrophe decoded incorrectly"
if wan_log_scan_firewall "firewall.foo=zone
firewall.foo.name='a'\\'b'"; then die "non-native quote escape accepted"; fi
if wan_log_scan_firewall "firewall.foo=zone
firewall.foo.name='a
firewall.bar=zone
b'"; then
	die "scan accepted a line-spanning UCI value"
fi
if wan_log_scan_firewall "firewall.foo=zone
firewall.foo.name='a'
firewall.bar.name='wan'"; then die "orphan record accepted"; fi
ok "25-zone selection and uniqueness use five UCI calls; native quoting is framed"

# If a value cannot be framed, a large configuration fails closed before the
# per-zone resolver. This also bounds lock time for malformed UCI output.
: >"$CALL_FILE"
uci() {
	printf '.\n' >>"$CALL_FILE"
	case "$*" in
		'-q show firewall')
			printf "firewall.rule=rule\nfirewall.rule.name='unfinished\n"
			for ((i = 0; i < 32; i++)); do
				printf "firewall.@zone[%s]=zone\nfirewall.@zone[%s].name='lan%s'\n" "$i" "$i" "$i"
			done
			;;
		*) return 1 ;;
	esac
}
find_wan_zone_section_state selection_only
[ -z "$WAN_ZONE_FOUND" ] || die "unframed scan selected a zone"
if wan_log_zone_name_unique lan0; then die "unframed scan accepted uniqueness"; fi
[ "$(wc -l <"$CALL_FILE")" -eq 2 ] || die "unframed scan started per-zone UCI reads"
ok "unframed large scans fail closed after two UCI calls"

(
	: >"$CALL_FILE"
	acquire_wan_log_lock() { echo lock >>"$CALL_FILE"; return 1; }
	reload_firewall() { echo reload >>"$CALL_FILE"; return 1; }
	printf 'retained\n' >"$WAN_LOG_BASELINE_FILE"
	for method in enable_wan_logging disable_wan_logging; do
		reply=$("$method")
		[ "$reply" = '{"ok":false,"changed":false,"wan_zone":null,"error":"wan_zone_limit_exceeded","wan_zone_candidates":[]}' ] ||
			die "$method scan limit: $reply"
	done
	[ "$(wc -l <"$CALL_FILE")" -eq 2 ] || die "scan limit reached the lock, extra UCI calls or reload"
	[ "$(cat "$WAN_LOG_BASELINE_FILE")" = retained ] || die "scan limit altered the backup"
)
uci() { printf 'firewall.home=zone\n'; }
find_wan_zone_section_state
[ "$WAN_ZONE_LOOKUP_ERROR" = no_wan_zone ] || die "scan limit leaked into the next lookup"
ok "scan limits refuse both writes before locking or reloading and reset on the next lookup"

# The selector can move to a different zone between enumeration and the
# fresh candidate reads. A second enumeration must select the new ordinal.
SCAN_SHOW_FILE="$WORK/scan-show"
: >"$SCAN_SHOW_FILE"
uci() {
	case "$*" in
		'-q show firewall')
			if [ ! -s "$SCAN_SHOW_FILE" ]; then
				printf x >"$SCAN_SHOW_FILE"
				printf "firewall.@zone[0]=zone\nfirewall.@zone[0].name='wan'\nfirewall.@zone[0].network='wan'\n"
			else
				printf "firewall.@zone[0]=zone\nfirewall.@zone[0].name='lan'\nfirewall.@zone[0].network='lan'\nfirewall.@zone[1]=zone\nfirewall.@zone[1].name='wan'\nfirewall.@zone[1].network='wan'\n"
			fi ;;
		'-q get firewall.@zone[0]'|'-q get firewall.@zone[1]') printf 'zone\n' ;;
		'-q get firewall.@zone[0].name'|'-q get firewall.@zone[0].network') printf 'lan\n' ;;
		'-q get firewall.@zone[1].name'|'-q get firewall.@zone[1].network') printf 'wan\n' ;;
		*) return 1 ;;
	esac
}
find_wan_zone_section_state selection_only
[ "$WAN_ZONE_FOUND" = '@zone[1]' ] || die "stale selector returned after zone reorder: $WAN_ZONE_FOUND"
[ -z "$WAN_ZONE_DIAGNOSTIC_JSON" ] || die "stale-snapshot fallback formatted diagnostics"
ok "selection-only lookup re-enumerates after candidate identity changes"

# The built-in section parser accepts ordinary scalars/lists and rejects
# ambiguous encodings or records outside the requested section.
wan_log_scan_section '@zone[0]' "firewall.cfg123abc=zone
firewall.cfg123abc.name='wan'
firewall.cfg123abc.network='wan' 'wan6'
firewall.cfg123abc.device='ppp+'" || die "ordinary section rejected"
[ "$WAN_LOG_SECTION_NETWORK" = 'wan wan6' ] && [ "$WAN_LOG_SECTION_DEVICE" = 'ppp+' ] || die "section list decode differs"
if wan_log_scan_section wan "firewall.wan=zone
firewall.other.name='wan'"; then die "foreign section accepted"; fi
if wan_log_scan_section wan "firewall.wan=zone
firewall.wan.name='wan'
firewall.wan.name='lan'"; then die "duplicate option accepted"; fi
wan_log_scan_section wan "firewall.wan=zone
firewall.wan.name='a'\\''b'
firewall.wan.description='other'\\''s value'" || die "native section quote rejected"
[ "$WAN_LOG_SECTION_NAME" = "a'b" ] || die "native section quote decoded incorrectly"
if wan_log_scan_section wan "firewall.wan=zone
firewall.wan.name='a'\\'b'"; then die "non-native section quote accepted"; fi
ok "section parser validates identity, lists and native quoting"

# Exercise the two coherent reads directly, including changes between them.
WAN_LOG_BASELINE_NAME=wan
WAN_LOG_BASELINE_NETWORK=wan
WAN_LOG_BASELINE_DEVICE='ppp+'
WAN_LOG_BASELINE_SECTION=''
FAST_MODE=stable
FAST_COUNT="$WORK/fast-section-count"
uci() {
	case "$*" in
		'-q show firewall')
			printf "firewall.@zone[0]=zone\nfirewall.@zone[0].name='wan'\nfirewall.@zone[0].network='wan'\n"
			[ "$FAST_MODE" != duplicate ] || printf "firewall.@zone[1]=zone\nfirewall.@zone[1].name='wan'\n"
			;;
		'-q show firewall.@zone[0]')
			count=$(cat "$FAST_COUNT")
			count=$((count + 1))
			printf '%s' "$count" >"$FAST_COUNT"
			[ "$FAST_MODE" != failed ] || return 1
			if [ "$FAST_MODE" = partial ]; then
				printf "firewall.cfg123abc=zone\nfirewall.cfg123abc.name='wan'\n"
				return 1
			fi
			id=cfg123abc
			[ "$FAST_MODE" != rebind ] || [ "$count" -ne 2 ] || id=cfg456abc
			device='ppp+'
			[ "$FAST_MODE" != identity ] || [ "$count" -ne 2 ] || device='eth0'
			printf "firewall.%s=zone\nfirewall.%s.name='wan'\nfirewall.%s.network='wan'\nfirewall.%s.device='%s'\n" "$id" "$id" "$id" "$id" "$device"
			if [ "$FAST_MODE" = raw ]; then
				if [ "$count" -eq 1 ]; then value=2; else value=002; fi
				printf "firewall.%s.log='%s'\n" "$id" "$value"
			fi
			[ "$FAST_MODE" != changed ] || [ "$count" -ne 2 ] || printf "firewall.%s.log='2'\n" "$id"
			[ "$FAST_MODE" != empty ] || printf "firewall.%s.log=''\n" "$id"
			;;
		*) return 1 ;;
	esac
}
printf 0 >"$FAST_COUNT"
wan_log_snapshot_fast_current '@zone[0]' || die "stable coherent snapshots rejected"
[ "$WAN_LOG_BASELINE_CURRENT_WRITE_ID" = cfg123abc ] && [ -z "$WAN_LOG_BASELINE_CURRENT_VALUE" ] || die "coherent snapshot lost unset value"
for FAST_MODE in changed raw rebind identity duplicate failed partial empty; do
	printf 0 >"$FAST_COUNT"
	if wan_log_snapshot_fast_current '@zone[0]'; then die "coherent snapshots accepted $FAST_MODE"; fi
done
ok "coherent snapshots reject value and identity drift, rebinds, duplicates, failed reads and configured empty values"

echo 'fwlive-logging zone-baseline tests passed'
