#!/usr/bin/env bash
# Install luci-app-fwlive on a QEMU guest from a published GitHub Pages feed URL.
#
#   FWLIVE_FEED_BASE_URL=https://lucas-albers-lz4.github.io/fwlive-packages \
#     ./scripts/qemu-install-from-feed.sh --version 24.10
#
# Prereqs: QEMU guest up (run-openwrt-x86-qemu.sh), SSH on port 2222.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/sdk-matrix.sh
source "${ROOT}/scripts/lib/sdk-matrix.sh"
# shellcheck source=lib/feed-publish.sh
source "${ROOT}/scripts/lib/feed-publish.sh"
# shellcheck source=lib/feed-index-version.sh
source "${ROOT}/scripts/lib/feed-index-version.sh"

OPENWRT_HOST="${OPENWRT_HOST:-127.0.0.1}"
OPENWRT_SSH_PORT="${OPENWRT_SSH_PORT:-2222}"
OPENWRT_USER="${OPENWRT_USER:-root}"
FWLIVE_FEED_BASE_URL="${FWLIVE_FEED_BASE_URL:?set FWLIVE_FEED_BASE_URL (GitHub Pages base, no trailing slash)}"
VERSION="${OWRT_FWLIVE_VERSION:-24.10}"
EXPECT_VERSION="${FWLIVE_EXPECT_PKG_VERSION:-}"
RUN_SMOKE=1
EXPECT_OPTIONAL=0

SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)

usage() {
	cat <<EOF
Usage: qemu-install-from-feed.sh [options]

Options:
  --version VERSION   23.05 | 24.10 | 25.12 (default: 24.10)
  --expect-version V  require the app index Version for this cell (23.05: V, 24.10/25.12: V-r1); locales must be present
  --expect-optional-profile  require the checked-out recipe revision and native runtime on 25.12
  --no-smoke          skip qemu-smoke-fwlive.sh after install
  -h, --help

Environment:
  FWLIVE_FEED_BASE_URL   e.g. https://lucas-albers-lz4.github.io/fwlive-packages
  FWLIVE_EXPECT_PKG_VERSION  same as --expect-version (release smoke)
  OPKG_FEED_PUBLIC_KEY_URL  override opkg public key URL (default: \${BASE}/public.key)
  APK_FEED_PUBLIC_KEY_URL   override apk public key URL (default: \${BASE}/fwlive-feed.rsa.pub)
EOF
}

while [[ $# -gt 0 ]]; do
	case "$1" in
		--version) VERSION="${2:?}"; shift 2 ;;
		--expect-version) EXPECT_VERSION="${2:?}"; shift 2 ;;
		--expect-optional-profile) EXPECT_OPTIONAL=1; shift ;;
		--no-smoke) RUN_SMOKE=0; shift ;;
		-h | --help) usage; exit 0 ;;
		*) echo "unknown arg: $1" >&2; usage >&2; exit 1 ;;
	esac
done

# URLs are interpolated into a remote shell; reject anything that is not
# http(s)/file plus a conservative charset (#840 / C14).
qemu_feed_assert_url() {
	local u="$1"
	local safe='^[A-Za-z0-9._~:/?&=+%-]+$'
	if [[ -z "$u" || ! "$u" =~ $safe ]]; then
		echo "qemu-install-from-feed: refused unsafe URL '$u'" >&2
		return 1
	fi
	case "$u" in
		https://* | http://* | file://*) ;;
		*)
			echo "qemu-install-from-feed: URL must be http(s) or file '$u'" >&2
			return 1
			;;
	esac
}

sdk_matrix_validate_version "$VERSION"
feed_dir="$(feed_publish_feed_dir "$VERSION")"
RECIPE_REVISION=
if [[ "$EXPECT_OPTIONAL" == 1 ]]; then
	[[ "$(sdk_matrix_package_format "$VERSION")" == apk ]] || {
		echo "The optional runtime check requires the APK feed" >&2
		exit 1
	}
	[[ "$(feed_publish_apk_recipe_profile "$ROOT")" == optional-install-if-v1 ]] || {
		echo "Expected the optional APK recipe profile in the release checkout" >&2
		exit 1
	}
	RECIPE_REVISION="$(feed_publish_apk_recipe_version "$ROOT/openwrt-feed/luci-app-fwlive/Makefile")"
	[[ "${RECIPE_REVISION%-r*}" == "$EXPECT_VERSION" ]] || {
		echo "Expected app version must match the selected release recipe" >&2
		exit 1
	}
fi
base="${FWLIVE_FEED_BASE_URL%/}"
qemu_feed_assert_url "$base"
opkg_key_url="${OPKG_FEED_PUBLIC_KEY_URL:-${base}/public.key}"
apk_key_url="${APK_FEED_PUBLIC_KEY_URL:-${base}/fwlive-feed.rsa.pub}"
qemu_feed_assert_url "$opkg_key_url"
qemu_feed_assert_url "$apk_key_url"

ssh_run() {
	ssh -p "$OPENWRT_SSH_PORT" "${SSH_OPTS[@]}" "${OPENWRT_USER}@${OPENWRT_HOST}" "$@"
}

# Pass values as remote env so they are not interpolated into the guest shell (#815).
ssh_run_env() {
	local -a env_pairs=()
	while [[ $# -gt 0 ]]; do
		case "$1" in
			--)
				shift
				break
				;;
			*=*)
				env_pairs+=("$1")
				shift
				;;
			*)
				echo "qemu-install-from-feed: ssh_run_env expected VAR=value or --" >&2
				return 1
				;;
		esac
	done
	[[ ${#env_pairs[@]} -ge 1 ]] || {
		echo "qemu-install-from-feed: ssh_run_env needs at least one VAR=value" >&2
		return 1
	}
	# Quote values for the remote shell so & / ? in a URL cannot split `env`.
	# Run the command under `sh -c` so `$VAR` expands after env sets it,
	# not in the remote login shell that parses the ssh command line.
	local -a quoted_pairs=()
	local pair name val script
	for pair in "${env_pairs[@]}"; do
		name="${pair%%=*}"
		val="${pair#*=}"
		quoted_pairs+=("${name}='${val}'")
	done
	script="$*"
	if [[ "$script" == *"'"* ]]; then
		echo "qemu-install-from-feed: ssh_run_env command cannot contain '" >&2
		return 1
	fi
	ssh_run env "${quoted_pairs[@]}" sh -c "'${script}'"
}

guest_uses_apk() {
	ssh_run 'command -v apk >/dev/null 2>&1'
}

install_opkg() {
	local feed_url="${base}/${feed_dir}"
	qemu_feed_assert_url "$feed_url"
	echo "→ opkg feed ${feed_url}" >&2
	ssh_run_env FWLIVE_OPKG_KEY_URL="$opkg_key_url" -- \
		'wget -O /tmp/fwlive-feed.key "$FWLIVE_OPKG_KEY_URL"'
	ssh_run 'opkg-key add /tmp/fwlive-feed.key'
	# Rewrite, do not append-if-absent: a changed base/dir must not leave a stale src/gz fwlive (#840).
	ssh_run_env FWLIVE_FEED_URL="$feed_url" -- \
		'touch /etc/opkg/customfeeds.conf && { grep -v "^src/gz fwlive " /etc/opkg/customfeeds.conf || true; } > /etc/opkg/customfeeds.conf.tmp && mv /etc/opkg/customfeeds.conf.tmp /etc/opkg/customfeeds.conf && printf "src/gz fwlive %s\n" "$FWLIVE_FEED_URL" >> /etc/opkg/customfeeds.conf'
	ssh_run 'opkg update'
	ssh_run 'opkg install luci-app-fwlive'
}

install_apk() {
	local index_url="${base}/${feed_dir}/all/packages.adb"
	qemu_feed_assert_url "$index_url"
	echo "→ apk index ${index_url}" >&2
	ssh_run_env FWLIVE_APK_KEY_URL="$apk_key_url" -- \
		'wget -O /tmp/fwlive-feed.rsa.pub "$FWLIVE_APK_KEY_URL"'
	ssh_run 'mkdir -p /etc/apk/keys'
	ssh_run 'cp /tmp/fwlive-feed.rsa.pub /etc/apk/keys/fwlive-feed.rsa.pub'
	ssh_run_env FWLIVE_INDEX_URL="$index_url" -- \
		'mkdir -p /etc/apk/repositories.d && printf "%s\n" "$FWLIVE_INDEX_URL" > /etc/apk/repositories.d/fwlive.list'
	ssh_run 'apk update'
	ssh_run 'apk add luci-app-fwlive'
}

# Fetch Packages.gz / packages.adb from the same cell URL the guest uses
# (https feed or a local file:// index).
fetch_feed_index() {
	local dest="$1" url="$2"
	echo "→ fetch index ${url}" >&2
	curl -fsSL --connect-timeout 15 --max-time 60 -o "$dest" -- "$url" || {
		echo "feed-index: failed to fetch $url" >&2
		return 1
	}
	[[ -s "$dest" ]] || {
		echo "feed-index: empty index at $url" >&2
		return 1
	}
}

expected_app_version() {
	if [[ -n "$RECIPE_REVISION" && "$feed_dir" != 23.05 ]]; then
		printf '%s\n' "$RECIPE_REVISION"
	else
		feed_index_expected_app_version "$EXPECT_VERSION" "$VERSION"
	fi
}

assert_opkg_cell() {
	local tmp="$1" want raw got release_want
	fetch_feed_index "$tmp/Packages.gz" "${base}/${feed_dir}/Packages.gz" || return 1
	want="$(feed_index_opkg_version "$tmp/Packages.gz")" || return 1
	if [[ -n "$EXPECT_VERSION" ]]; then
		release_want="$(expected_app_version)" || return 1
		feed_index_versions_match "$want" "$release_want" || return 1
		feed_index_assert_i18n_present "$tmp/Packages.gz" ipk || return 1
	fi
	raw="$(ssh_run "$FEED_INDEX_GUEST_OPKG_CMD")" || return 1
	printf '%s\n' "$raw" >"$tmp/opkg-info" || return 1
	got="$(feed_index_guest_opkg_version "$tmp/opkg-info")" || return 1
	feed_index_versions_match "$got" "$want"
}

assert_apk_cell() {
	local tmp="$1" want raw got release_want
	fetch_feed_index "$tmp/packages.adb" "${base}/${feed_dir}/all/packages.adb" || return 1
	want="$(feed_index_apk_pkgver "$tmp/packages.adb")" || return 1
	if [[ -n "$EXPECT_VERSION" ]]; then
		release_want="$(expected_app_version)" || return 1
		feed_index_versions_match "$want" "$release_want" || return 1
		feed_index_assert_i18n_present "$tmp/packages.adb" apk || return 1
	fi
	raw="$(ssh_run "$FEED_INDEX_GUEST_APK_CMD")" || return 1
	printf '%s\n' "$raw" >"$tmp/apk-query.json" || return 1
	got="$(feed_index_guest_apk_query_pkgver "$tmp/apk-query.json")" || return 1
	feed_index_versions_match "$got" "$want"
}

# A supported guest must auto-select the exact native runtime when only the
# noarch app was requested. Check installed metadata and the guarded payload.
assert_optional_runtime() {
	local tmp="$1" want arch raw got
	want="$(feed_publish_apk_recipe_version "$ROOT/openwrt-feed/fwlive-poll-runtime/Makefile")" || return 1
	arch="$(ssh_run 'apk --print-arch')" || return 1
	case "$arch" in
		aarch64) arch=aarch64_generic ;;
		x86_64 | aarch64_generic) ;;
		*) echo "Unexpected optional APK smoke guest architecture: $arch" >&2; return 1 ;;
	esac
	raw="$(ssh_run 'apk query --installed --format json --fields name,version,arch fwlive-poll-runtime')" || return 1
	printf '%s\n' "$raw" > "$tmp/runtime-query.json" || return 1
	got="$(feed_index_guest_apk_query_pkgver "$tmp/runtime-query.json" fwlive-poll-runtime "$arch")" || return 1
	feed_index_versions_match "$got" "$want" || return 1
	ssh_run 'test -x /usr/libexec/fwlive-poll-runtime/guard && test -f /usr/libexec/fwlive-poll-runtime/abi-1' || return 1
	if ! ssh_run 'apk info -e ucode-mod-resolv && ucode -S -e "require(\"resolv\");"'; then
		echo "Optional APK runtime requires a loadable ucode resolver module" >&2
		return 1
	fi
	printf 'Optional APK runtime %s installed for %s\n' "$got" "$arch" >&2
}

# Fail the smoke when the guest version does not match this cell's index.
assert_installed_matches_index() {
	local tmp rc=0 fmt
	tmp="$(mktemp -d)"
	fmt="$(sdk_matrix_package_format "$VERSION")" || rc=$?
	if [[ "$rc" -eq 0 ]]; then
		case "$fmt" in
			ipk)
				echo "→ assert opkg info vs ${base}/${feed_dir}/Packages.gz" >&2
				assert_opkg_cell "$tmp" || rc=$?
				;;
			apk)
				echo "→ assert apk query vs ${base}/${feed_dir}/all/packages.adb" >&2
				assert_apk_cell "$tmp" || rc=$?
				if [[ "$rc" -eq 0 && "$EXPECT_OPTIONAL" == 1 ]]; then
					assert_optional_runtime "$tmp" || rc=$?
				fi
				;;
			*)
				echo "feed-index: unknown package format '$fmt'" >&2
				rc=1
				;;
		esac
	fi
	rm -rf "$tmp"
	return "$rc"
}

echo "Installing luci-app-fwlive from ${base} (OpenWrt ${VERSION})..." >&2

if guest_uses_apk; then
	install_apk
else
	install_opkg
fi

assert_installed_matches_index

if [[ "$RUN_SMOKE" -eq 1 ]]; then
	"${ROOT}/scripts/qemu-smoke-fwlive.sh" --require-log-pipeline
fi

echo "Feed install complete." >&2
