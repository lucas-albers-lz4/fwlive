#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Stage a split-reader trial in a new SDK source directory."""

import argparse
from pathlib import Path
from shutil import copy2, copytree


def rewrite(path, before, after):
    contents = path.read_text()
    if contents.count(before) != 1:
        raise ValueError(f"Unexpected recipe in {path}")
    path.write_text(contents.replace(before, after, 1))


def stage_runtime(root, runtime):
    workers = root / "experiments/ucode-rpcd"
    copy2(root / "experiments/ucode-rpcd-pidns/read-nft.c", runtime / "src/read-peer.c")
    for name in ("rules.uc", "resolve.uc", "resolve-stdin.uc"):
        copy2(workers / name, runtime / "files" / name)
    rewrite(
        runtime / "files/resolve-stdin.uc",
        "\t// Fixed silent listener in the disposable guest. Never read from the request.\n"
        "\tif (index(ARGV, '--lab-sink') >= 0)\n"
        "\t\toptions.nameserver = ['127.0.0.2'];\n",
        "",
    )
    rewrite(runtime / "files/resolve-stdin.uc", "ARGV[0] == '--hot'", "false")
    worker = runtime / "files/resolve-peer"
    worker.write_text(
        "#!/bin/sh\n# SPDX-License-Identifier: Apache-2.0\n"
        "exec /usr/bin/ucode -S /usr/libexec/fwlive-poll-runtime/resolve-stdin.uc\n"
    )
    worker.chmod(0o700)
    rewrite(
        runtime / "src/guard.c",
        'argc == 3 && !strcmp(argv[2], "poll") && !guard_parent(parent)',
        'argc == 3 && (!strcmp(argv[2], "poll") || !strcmp(argv[2], "rules") ||\n'
        '\t\t    !strcmp(argv[2], "resolve")) && !guard_parent(parent)',
    )
    recipe = runtime / "Makefile"
    runtime_dir = "/usr/libexec/fwlive-poll-runtime"
    compiler_lines = ""
    install_lines = ""
    for method, program, deadline, max_bytes in (
        ("rules", "rules.uc", 5000, 65536),
        ("resolve", "resolve-peer", 3000, 16384),
    ):
        compiler_lines += (
            "\t$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_CPPFLAGS) -std=c11 -Wall -Wextra -Werror \\\n"
            f"\t\t'-DNFT_PATH=\"{runtime_dir}/{program}\"' -DDEADLINE_MS={deadline} -DMAX_BYTES={max_bytes} \\\n"
            f"\t\t$(CURDIR)/src/read-peer.c -o $(PKG_BUILD_DIR)/reader-{method} $(TARGET_LDFLAGS)\n"
        )
        install_lines += f"\t$(INSTALL_BIN) $(PKG_BUILD_DIR)/reader-{method} $(1){runtime_dir}/\n"
    for name in ("rules.uc", "resolve-peer"):
        install_lines += f"\t$(INSTALL_BIN) ./files/{name} $(1){runtime_dir}/\n"
    for name in ("resolve.uc", "resolve-stdin.uc"):
        install_lines += f"\t$(INSTALL_DATA) ./files/{name} $(1){runtime_dir}/\n"
    install_lines += (
        f"\ttouch $(1){runtime_dir}/peers-1\n"
        f"\tchmod 0600 $(1){runtime_dir}/peers-1\n"
    )
    guard = "\t\t$(CURDIR)/src/guard.c -o $(PKG_BUILD_DIR)/guard $(TARGET_LDFLAGS)\n"
    rewrite(recipe, guard, guard + compiler_lines)
    marker = f"\ttouch $(1){runtime_dir}/abi-1\n"
    rewrite(recipe, marker, install_lines + marker)


def stage_app(app):
    current = app / 'current'
    copy2(Path(__file__).with_name('dispatch.sh'), current / 'peer-dispatch.sh')
    prepare = current / 'prepare.sh'
    admission = 'install -m 0600 ./current/admission.sh "$root/usr/libexec/fwlive-poll/admission.sh"\n'
    rewrite(prepare, admission, admission + admission.replace('admission.sh', 'peer-dispatch.sh'))
    dispatch = Path(__file__).with_name('dispatch.awk').read_text()
    rewrite(prepare, '\t { print }\n', dispatch + '\t { print }\n')
    rewrite(prepare, 'read != expected_reads || admission != 1',
            'read != expected_reads || admission != 1 || rules != 1 || resolve != 1')
    view = app / 'htdocs/luci-static/resources/view/status/fwlive.js'
    rewrite(view, "\tmethod: 'rules'\n", "\tmethod: 'rules',\n\treject: true\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--disposable-qemu', required=True, action='store_true')
    parser.add_argument('source', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    root = args.source.resolve(strict=True)
    output = args.output.absolute()
    if output.is_symlink() or output.resolve().is_relative_to(root):
        parser.error('Use a new output outside the checkout')
    output.mkdir(mode=0o700)
    for package in ('luci-app-fwlive', 'fwlive-poll-runtime'):
        copytree(root / 'openwrt-feed' / package, output / 'openwrt-feed' / package)
    for directory in ('experiments/ucode-rpcd-poll/package', 'scripts/lib'):
        copytree(root / directory, output / directory)
    stage_runtime(root, output / 'openwrt-feed/fwlive-poll-runtime')
    stage_app(output / 'openwrt-feed/luci-app-fwlive')


if __name__ == '__main__':
    main()
