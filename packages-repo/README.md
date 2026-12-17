# fwlive-packages

This repository contains the signed **opkg** and **apk** feeds for [`luci-app-fwlive`](https://github.com/lucas-albers-lz4/fwlive).
The app adds **Firewall Live View** to LuCI on OpenWrt.

The live feed is at https://lucas-albers-lz4.github.io/fwlive-packages/

## Install

Use the recommended [binary feed](https://github.com/lucas-albers-lz4/fwlive/blob/master/docs/user/installation.md#1-binary-feed-recommended).
The commands select the signed feed for OpenWrt **23.05** or **24.10** (`opkg`), or **25.12** (`apk`).

Run these commands on the router.

```sh
BASE='https://lucas-albers-lz4.github.io/fwlive-packages'
. /etc/openwrt_release
feed="$(echo "$DISTRIB_RELEASE" | cut -d. -f1,2)"
case "$feed" in
  23.05|24.10)
    wget -O /tmp/fwlive.key "$BASE/public.key" || exit 1
    opkg-key add /tmp/fwlive.key || exit 1
    echo "src/gz fwlive $BASE/$feed" >> /etc/opkg/customfeeds.conf
    opkg update && opkg install luci-app-fwlive
    ;;
  25.12)
    wget -O /tmp/fwlive-feed.rsa.pub "$BASE/fwlive-feed.rsa.pub" || exit 1
    mkdir -p /etc/apk/keys /etc/apk/repositories.d
    cp /tmp/fwlive-feed.rsa.pub /etc/apk/keys/fwlive-feed.rsa.pub || exit 1
    printf '%s\n' "$BASE/$feed/all/packages.adb" > /etc/apk/repositories.d/fwlive.list
    apk update && apk add luci-app-fwlive
    ;;
  21.02|22.03)
    echo "OpenWrt $DISTRIB_RELEASE is unsupported; no published feed" >&2
    exit 1
    ;;
  *)
    echo "OpenWrt $DISTRIB_RELEASE is not a published fwlive feed (23.05/24.10 opkg, 25.12 apk)" >&2
    exit 1
    ;;
esac
```

On OpenWrt 25.12, `apk` automatically selects the matching runtime on `x86_64` and `aarch64_generic`.
In LuCI, open **Status → Firewall Live View**.

## About this repo

For each release tag, CI in the [fwlive](https://github.com/lucas-albers-lz4/fwlive) repository updates the **`gh-pages`** branch.
This branch contains signed package indexes, architecture-independent app packages, and runtime APKs for each supported 25.12 target.

- [Source and documentation](https://github.com/lucas-albers-lz4/fwlive)
- [Manual downloads](https://github.com/lucas-albers-lz4/fwlive/releases)
- [Release manifest](https://lucas-albers-lz4.github.io/fwlive-packages/manifest.json)

## License

CI builds the packages from [fwlive](https://github.com/lucas-albers-lz4/fwlive) (Apache-2.0).
The OpenWrt and LuCI components in the image keep their upstream licenses.
