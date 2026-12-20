#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Join direct Poll guard launches to extracted ucode argument shapes."""

import argparse
from collections import Counter
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[3]
GUARD = ROOT / 'openwrt-feed/fwlive-poll-runtime/src/guard.c'
WORKERS = {
    'usr/libexec/fwlive-poll-runtime/guarded-reply.uc': (('lines',), (0, 0)),
    'usr/libexec/fwlive-poll-runtime/poll-filter-worker.uc': (('lines', 'argv[4]'), (0, 0, 1)),
}


def nodes(node):
    yield node
    for child in node.get('inner', ()):
        yield from nodes(child)


def unwrap(node):
    while node['kind'] in ('ImplicitCastExpr', 'CStyleCastExpr', 'ParenExpr'):
        node, = node['inner']
    return node


def literal(node):
    node = unwrap(node)
    if node['kind'] == 'StringLiteral':
        return json.loads(node['value'])
    if node['kind'] == 'IntegerLiteral':
        return int(node['value'])
    return None


def declaration_name(node, kind):
    node = unwrap(node)
    declaration = node.get('referencedDecl', {})
    if node['kind'] == 'DeclRefExpr' and declaration.get('kind') == kind:
        return declaration['name']
    return None


def argument(node):
    node = unwrap(node)
    if node['kind'] == 'ArraySubscriptExpr':
        base, index = node['inner']
        value = literal(index)
        if declaration_name(base, 'ParmVarDecl') == 'argv' and type(value) is int:
            return f'argv[{value}]'
    return declaration_name(node, 'VarDecl')


def launches(clang, source):
    result = subprocess.run(
        [clang, '-std=c11', '-DCOMPANION="/usr/libexec/fwlive-poll/fwlive.sh"', '-fsyntax-only', '-Xclang', '-ast-dump=json', '-x', 'c', '-'],
        input=source, stdout=subprocess.PIPE, check=True,
    )
    arguments = Counter()
    for node in nodes(json.loads(result.stdout)):
        if node.get('kind') != 'CallExpr':
            continue
        callee, *args = node['inner']
        if declaration_name(callee, 'FunctionDecl') != 'execl' or literal(args[0]) != '/usr/bin/ucode':
            continue
        prefix = tuple(map(literal, args[:4]))
        end = args[-1]
        if (len(args) < 5 or prefix[1:3] != ('ucode', '-S') or
                not isinstance(prefix[3], str) or not prefix[3].startswith('/') or
                end['type']['qualType'] != 'char *' or literal(end) != 0):
            raise ValueError('Unexpected direct ucode launcher shape')
        path = prefix[3][1:]
        arguments[path, tuple(map(argument, args[4:-1]))] += 1
    return arguments


def check(clang, source, rows):
    actual = launches(clang, source)
    expected = Counter((path, argv) for path, (argv, _) in WORKERS.items())
    if actual != expected:
        raise ValueError(f'Guard exec arguments differ: {actual - expected}; missing {expected - actual}')
    expected = Counter()
    for path, (argv, indexes) in WORKERS.items():
        expected[path, 'arity', str(len(argv))] += 1
        expected.update((path, 'index', str(index)) for index in indexes)
    actual = Counter((path, kind, value) for path, kind, value, _, _ in rows)
    if actual != expected:
        raise ValueError(f'Ucode argument shapes differ: {actual - expected}; missing {expected - actual}')
    return len(WORKERS), sum(actual.values())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('query_results', type=Path, help='PollArgv.ql JSON from codeql bqrs decode')
    parser.add_argument('--clang', default='clang')
    parser.add_argument('--guard', type=Path, default=GUARD, help='C source for the guard profile')
    args = parser.parse_args()
    rows = json.loads(args.query_results.read_text())['#select']['tuples']
    launch_count, shape_count = check(args.clang, args.guard.read_bytes(), rows)
    print(f'Passed {launch_count} direct guard launches and {shape_count} worker argument sites')


if __name__ == '__main__':
    main()
