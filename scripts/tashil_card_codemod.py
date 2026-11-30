#!/usr/bin/env python3
"""Rewrite `Card.outlined(child: Padding(padding: P, child: C))` to
`TashilCard.outlined(padding: P, child: C)`. Only the exact shape is touched;
anything with extra Card arguments is reported and left alone."""
import re
import sys


def scan(s, i, handler):
    """Walk s from i, skipping comments and strings; call handler(j, c) for code chars.
    handler returns True to stop."""
    j = i
    n = len(s)
    while j < n:
        c = s[j]
        if s.startswith('//', j):
            j = s.find('\n', j)
            if j < 0:
                return n
            continue
        if c in '\'"':
            quote = c
            j += 1
            while j < n and s[j] != quote:
                if s[j] == '\\':
                    j += 2
                    continue
                if s.startswith('${', j):
                    d = 0
                    while j < n:
                        if s[j] == '{':
                            d += 1
                        elif s[j] == '}':
                            d -= 1
                            if d == 0:
                                break
                        j += 1
                j += 1
            j += 1
            continue
        if handler(j, c):
            return j
        j += 1
    return n


def match_close(s, i):
    depth = [0]
    res = []

    def h(j, c):
        if c in '([{':
            depth[0] += 1
        elif c in ')]}':
            depth[0] -= 1
            if depth[0] == 0:
                res.append(j)
                return True
        return False

    scan(s, i, h)
    if not res:
        raise ValueError('unbalanced')
    return res[0]


def split_args(body):
    depth = [0]
    cuts = []

    def h(j, c):
        if c in '([{':
            depth[0] += 1
        elif c in ')]}':
            depth[0] -= 1
        elif c == ',' and depth[0] == 0:
            cuts.append(j)
        return False

    scan(body, 0, h)
    args, start = [], 0
    for k in cuts:
        args.append(body[start:k])
        start = k + 1
    if body[start:].strip():
        args.append(body[start:])
    return [a.strip() for a in args]


def process(path):
    s = open(path, encoding='utf-8').read()
    out, pos, n = [], 0, 0
    for m in re.finditer(r'(?<![A-Za-z])Card\.outlined\(', s):
        if m.start() < pos:
            continue
        op = m.end() - 1
        cl = match_close(s, op)
        args = split_args(s[op + 1:cl])
        key = None
        if args and args[0].startswith('key:'):
            key = args[0]
            args = args[1:]
        if len(args) != 1 or not args[0].startswith('child: Padding('):
            print('skip', path, s.count('\n', 0, m.start()) + 1)
            continue
        inner = args[0][len('child: Padding('):-1]
        pargs = [re.sub(r'^(\s*//[^\n]*\n)+\s*', '', a) for a in split_args(inner)]
        keys = {a.split(':', 1)[0].strip(): a.split(':', 1)[1].strip() for a in pargs}
        if set(keys) != {'padding', 'child'}:
            print('skip', path, s.count('\n', 0, m.start()) + 1)
            continue
        pad = keys['padding']
        pad = pad[len('const '):] if pad.startswith('const ') else pad
        new = 'TashilCard.outlined(%spadding: %s, child: %s)' % (key + ', ' if key else '', pad, keys['child'])
        out.append(s[pos:m.start()])
        out.append(new)
        pos = cl + 1
        n += 1
    out.append(s[pos:])
    t = ''.join(out)
    if n:
        imp = "import 'package:tashil_web/core/design/components/tashil_card.dart';\n"
        if imp not in t:
            last = None
            for last in re.finditer(r"^import '[^']+';\n", t, re.M):
                pass
            t = t[:last.end()] + imp + t[last.end():]
        open(path, 'w', encoding='utf-8').write(t)
    print('%d  %s' % (n, path))


for f in sys.argv[1:]:
    process(f)
