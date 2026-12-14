"""Feed index profile checks with real apk-tools JSON field names."""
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
    return {"name": name, "version": "1-r1", "arch": architecture, **fields}


def check(profile, packages, passes, *, spec=None, wrong_filename=False):
    optional = profile == "optional"
    with tempfile.TemporaryDirectory() as directory:
        for entry in packages:
            name, version, arch = entry["name"], entry["version"], entry["arch"]
            archive = f"{name}-{version}{'-' + arch if optional else ''}.apk"
            if wrong_filename and name == APP:
                archive = f"{name}_unexpected.apk"
            (Path(directory) / archive).touch()
        index = {"packages": packages}
        if spec is not None:
            index["pkgname-spec"] = spec
        result = subprocess.run(
            [sys.executable, str(VALIDATOR), directory, profile],
            input=json.dumps(index), text=True, capture_output=True, check=False,
        )
        assert (result.returncode == 0) == passes, (profile, packages, result)


translations = [package(name, "noarch") for name in I18N]
ordinary = [package(APP, "noarch"), *translations]
runtime = [
    package(RUNTIME, arch, **{"install-if": [f"{APP}=1-r1", "libc"]})
    for arch in ("x86_64", "aarch64_generic")
]
optional = ordinary + runtime
hard_dependency = [package(APP, "noarch", depends=[RUNTIME]), *translations]
check("ordinary", ordinary, True)
check("ordinary", hard_dependency, False)
check("ordinary", [package(APP, "noarch", depends=[f"{RUNTIME}>=1-r1"]), *translations], False)
check("ordinary", optional, False, spec=SPEC)
check("ordinary", ordinary, False, wrong_filename=True)
check("ordinary", [*ordinary[:-1], package(I18N[-1], "x86_64")], False)
check("optional", optional, True, spec=SPEC)
check("optional", optional, False)
check("optional", optional, False, spec=SPEC, wrong_filename=True)
check("optional", optional[:-1], False, spec=SPEC)
check("optional", optional + [runtime[0]], False, spec=SPEC)
check("optional", hard_dependency + runtime, False, spec=SPEC)
check("optional", [*optional[:-1], dict(runtime[1], version="2-r1")], False, spec=SPEC)
check("optional", [*optional[:-1], {**runtime[1], "install-if": [APP, "libc"]}], False, spec=SPEC)
check("optional", [*optional[:-1], {**runtime[1], "install-if": [f"{APP}=1-r1"]}], False, spec=SPEC)
check("optional", [*optional[:-1], dict(runtime[1], arch="mips_24kc")], False, spec=SPEC)
print("APK feed profiles passed")
