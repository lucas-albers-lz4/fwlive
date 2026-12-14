#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Inside the pinned x86/64 SDK. See README for the /deps layout.
set -eu
export STAGING_DIR="$PWD/staging_dir"
set -- "$STAGING_DIR"/toolchain-*/bin/*-openwrt-linux-musl-gcc
[ "$#" -eq 1 ] && [ -x "$1" ] || exit 1
cc=$1
linkdir=$(mktemp -d)
trap 'rm -f "$linkdir/libubox.so.20260213" "$linkdir/libblobmsg_json.so.20260213" "$linkdir/libubus.so.20251202"; rmdir "$linkdir"' EXIT

# Build linkable copies with the stock SONAMEs. Only the two test executables
# are copied out. The guest loader uses the libraries from its own image.
cd /deps/include/libubox
"$cc" -std=gnu99 -Os -fPIC -shared -Wl,-soname,libubox.so.20260213 \
	avl.c avl-cmp.c blob.c blobmsg.c uloop.c usock.c ustream.c ustream-fd.c \
	vlist.c utils.c safe_list.c runqueue.c md5.c kvlist.c ulog.c base64.c \
	udebug.c udebug-remote.c -o "$linkdir/libubox.so.20260213"
"$cc" -std=gnu99 -Os -fPIC -shared -I"$STAGING_DIR/host/include/json-c" \
	-Wl,-soname,libblobmsg_json.so.20260213 blobmsg_json.c \
	-L"$linkdir" -l:libubox.so.20260213 -o "$linkdir/libblobmsg_json.so.20260213"
cd /deps/ubus
"$cc" -std=gnu99 -Os -fPIC -shared -I/deps/include \
	'-DUBUS_UNIX_SOCKET="/var/run/ubus/ubus.sock"' -DUBUS_MAX_MSGLEN=1048576 \
	-Wl,-soname,libubus.so.20251202 libubus.c libubus-io.c libubus-obj.c \
	libubus-sub.c libubus-req.c libubus-acl.c \
	-L"$linkdir" -l:libubox.so.20260213 -o "$linkdir/libubus.so.20251202"

build() {
	# The stock blobmsg JSON library resolves json-c on the guest. The
	# link-only copy intentionally leaves those transitive symbols open.
	"$cc" -std=gnu11 -Os -Wall -Wextra -Werror -s -I/deps/include -I/deps/ubus \
		-L"$linkdir" -Wl,--allow-shlib-undefined "$@" \
		-l:libblobmsg_json.so.20260213 -l:libubox.so.20260213
}
build /src/read-log.c /src/reply.c -l:libubus.so.20251202 -o /out/read-log
build /src/test-reply.c /src/reply.c -o /out/test-reply
