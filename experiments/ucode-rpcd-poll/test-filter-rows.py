#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check installed Poll worker wire bytes with an independent encoder."""

import json
import subprocess
import sys

LIMIT = 4 * 1024 * 1024
MESSAGE = 'fw4: DROP IN=wan SRC=192.0.2.1 DST=198.51.100.1 '
FIELDS = dict(id=0, priority=4294967295, source=1, time=9223372036854775807)


def encode(value):
    return json.dumps(value, ensure_ascii=False, separators=(',', ':')).encode()


def expected(rows, summary):
    count = len(rows)
    reply = dict(log=rows, messages_received=count)
    if summary:
        reply['summary'] = dict(
            scope='top of shown sample',
            top_talkers=[dict(value='192.0.2.1', count=count)],
            top_drops=[dict(value='drop', count=count)],
            top_rules=[dict(value='fw4', count=count)],
        )
    return encode(reply)


def check(rows, summary, output=None):
    raw = encode(dict(log=rows))
    assert len(raw) < LIMIT
    result = subprocess.run([*sys.argv[1:], '2000', str(summary)], input=raw,
                            capture_output=True, timeout=30)
    assert result.stderr == b'', result.stderr[:200]
    assert result.returncode == (1 if output is None else 0), result.returncode
    assert result.stdout == (output or b''), (summary, len(rows), len(result.stdout))


def shapes(summary):
    rows = []
    inputs = []
    for mask in range(16):
        row = dict(msg=MESSAGE + '"é/字"\t\r\n\b\f\x01\\' + str(mask))
        for bit, key in enumerate(FIELDS):
            if mask & (1 << bit):
                row[key] = FIELDS[key]
        rows.append(row)
        inputs.append(dict(reversed(list(row.items())), extra={'msg': 'ignored'}))
    check(inputs, summary, expected(rows, summary))

    # Invalid metadata on an unrelated message must reject the entire window.
    for key, value in [('id', 2**32), ('priority', -1), ('source', True), ('time', '1')]:
        check([rows[-1], dict(FIELDS, msg='dnsmasq: unrelated', **{key: value})], summary)


def boundary(summary):
    rows = [dict(msg=MESSAGE, **FIELDS) for _ in range(2000)]
    width, extra = divmod(LIMIT - len(expected(rows, summary)), len(rows))
    for i, row in enumerate(rows):
        row['msg'] += 'x' * (width + (i < extra))
    reply = expected(rows, summary)
    assert len(reply) == LIMIT
    check(rows, summary, reply)
    rows[-1]['msg'] += 'x'
    check(rows, summary)


for mode in (0, 1):
    shapes(mode)
    boundary(mode)
