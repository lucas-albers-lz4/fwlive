"""Feed index and archive attestation checks with apk-tools JSON field names."""
from pathlib import Path
import json
import subprocess
import sys
import tempfile

VALIDATOR = Path(__file__).resolve().parents[1] / "scripts/lib/feed-apk-profile.py"
APP = "luci-app-fwlive"
RUNTIME = "fwlive-poll-runtime"
I18N = [f"luci-i18n-fwlive-{locale}" for locale in ("de", "ru", "zh-cn")]
SPEC = "${name}-${version}-${arch}.apk"


def package(name, architecture, **fields):
    return {"name": name, "version": "1-r1", "arch": architecture, "hashes": "acd1", **fields}


def check(packages, passes, *, spec=SPEC, wrong_filename=False, swap=False, wrong_digest=False,
          app_version="1-r1", runtime_version="1-r1", error=None):
    with tempfile.TemporaryDirectory() as directory:
        stage = Path(directory) / "stage"
        metadata = Path(directory) / "metadata"
        stage.mkdir()
        metadata.mkdir()
        for entry in packages:
            name, version, arch = entry["name"], entry["version"], entry["arch"]
            filename = f"{name}-{version}-{arch}.apk"
            if wrong_filename and name == APP:
                filename = f"{name}_unexpected.apk"
            (stage / filename).touch()
            archive = dict(entry)
            if swap and name == RUNTIME:
                archive["arch"] = "x86_64" if arch == "aarch64_generic" else "aarch64_generic"
            if wrong_digest and name == APP:
                archive["hashes"] = "bad0"
            (metadata / f"{filename}.json").write_text(json.dumps({"packages": [archive]}), encoding="utf-8")
        index = {"packages": packages, "pkgname-spec": spec}
        result = subprocess.run(
            [sys.executable, str(VALIDATOR), stage, metadata, app_version, runtime_version],
            input=json.dumps(index), text=True, capture_output=True, check=False,
        )
        assert (result.returncode == 0) == passes, (packages, result)
        if error is not None:
            assert error in result.stderr, result


translations = [package(name, "noarch") for name in I18N]
ordinary = [package(APP, "noarch"), *translations]
runtime = [
    package(RUNTIME, arch, **{"install-if": [f"{APP}=1-r1", "libc"]})
    for arch in ("x86_64", "aarch64_generic")
]
optional = ordinary + runtime
hard_dependency = [package(APP, "noarch", depends=[RUNTIME]), *translations]
check(optional, True)
check(optional, False, spec=None)
check(optional, False, wrong_filename=True)
check(optional, False, swap=True)
check(optional, False, wrong_digest=True)
check(optional, False, app_version="1-r2", error="app revision 1-r1 does not match expected 1-r2")
check(optional, False, runtime_version="1-r2", error="runtime revision 1-r1 does not match expected 1-r2")
check(optional[:-1], False)
check(optional + [runtime[0]], False)
check(hard_dependency + runtime, False)
check([*optional[:-1], dict(runtime[1], version="2-r1")], False)
check([*optional[:-1], {**runtime[1], "install-if": [APP, "libc"]}], False)
check([*optional[:-1], {**runtime[1], "install-if": [f"{APP}=1-r1"]}], False)
check([*optional[:-1], dict(runtime[1], arch="mips_24kc")], False)
print("APK feed profile and archive attestation passed")
