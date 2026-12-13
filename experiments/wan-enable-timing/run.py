#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Compare isolated real-UCI shell Enable on three repository revisions."""
import argparse
import os
from pathlib import Path
import statistics
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
helper = 'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh'
revisions = [('before', '12053d7ee2'), ('after', 'fa93f4e352'), ('current', 'de35a1ccc4')]
parser = argparse.ArgumentParser()
parser.add_argument('--samples', type=int, default=10)
args = parser.parse_args()
if args.samples < 2:
    parser.error('at least two samples required')
uci = os.environ.get('FWLIVE_TEST_UCI_NATIVE', '')
if not os.path.isabs(uci) or not os.access(uci, os.X_OK):
    parser.error('FWLIVE_TEST_UCI_NATIVE must name an absolute executable')
with tempfile.TemporaryDirectory(prefix='fwlive-timing-') as tmp:
    paths = {}
    for label, rev in revisions:
        path = Path(tmp) / (label + '.sh')
        path.write_bytes(subprocess.check_output(['git', 'show', f'{rev}:{helper}'], cwd=root))
        paths[label] = path
    data = {(label, fixture): [] for label, _ in revisions for fixture in ('small', 'quoted')}
    # Rotate order by sample to reduce systematic cache and time drift.
    cases = list(data)
    for i in range(args.samples):
        for label, fixture in cases[i % len(cases):] + cases[:i % len(cases)]:
            out = subprocess.check_output([str(root / 'experiments/wan-enable-timing/sample.sh'),
                                           str(paths[label]), fixture], text=True)
            lock, operation, count = map(int, out.split())
            data[label, fixture].append((lock / 1e6, operation / 1e6, count))
    print('revision fixture samples lock_median_ms lock_max_ms enable_median_ms enable_max_ms locked_uci')
    for (label, fixture), samples in data.items():
        lock, whole, counts = zip(*samples)
        print(f'{label} {fixture} {len(samples)} {statistics.median(lock):.1f} {max(lock):.1f} '
              f'{statistics.median(whole):.1f} {max(whole):.1f} {min(counts)}-{max(counts)}')
