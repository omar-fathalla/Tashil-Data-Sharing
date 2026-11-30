#!/usr/bin/env python3
"""Value-preserving spacing codemod for the Tashil design system (adoption plan 0.2).

Usage: python3 scripts/tashil_spacing_codemod.py FILE [FILE ...]

Rewrites, without changing a single pixel:
  * legacy `M3Spacing` members to the `TashilSpacing` / `TashilInsets` /
    `TashilGap` member with the same dp value (see TashilSpacing.legacyRename);
  * literal 4/8/12/16/24/32 in `SizedBox` gaps, `EdgeInsets*` arguments and
    Wrap `spacing` / `runSpacing`;
  * FontWeight w800/w900 -> w700 and w600 -> w500 when `--weights` is given
    (the guide caps weight at w700, so this one is a visible change).

It adds the tokens import when needed and drops the `m3_spacing.dart` import
when no `M3Spacing` reference is left. Review the diff and run the tests.
"""
import re
import sys

SCALE = {4: 'xs', 8: 'sm', 12: 'md', 16: 'lg', 24: 'xl', 32: 'xxl'}

M3_MEMBERS = {
    'M3Spacing.xxs': 'TashilSpacing.xs',
    'M3Spacing.xs': 'TashilSpacing.sm',
    'M3Spacing.s12': 'TashilSpacing.md',
    'M3Spacing.sm': 'TashilSpacing.lg',
    'M3Spacing.md': 'TashilSpacing.xl',
    'M3Spacing.lg': 'TashilSpacing.xxl',
    'M3Spacing.pXs': 'TashilInsets.allSm',
    'M3Spacing.pSm': 'TashilInsets.allLg',
    'M3Spacing.pMd': 'TashilInsets.allXl',
    'M3Spacing.pLg': 'TashilInsets.allXxl',
    'M3Spacing.pHSm': 'TashilInsets.hLg',
    'M3Spacing.pHMd': 'TashilInsets.hXl',
    'M3Spacing.pHLg': 'TashilInsets.hXxl',
    'M3Spacing.pVSm': 'TashilInsets.vLg',
    'M3Spacing.pVMd': 'TashilInsets.vXl',
    'M3Spacing.gapXXS': 'TashilGap.xs',
    'M3Spacing.gapXS': 'TashilGap.sm',
    'M3Spacing.gapSM': 'TashilGap.lg',
    'M3Spacing.gapMD': 'TashilGap.xl',
    'M3Spacing.gapLG': 'TashilGap.xxl',
    'M3Spacing.hGapXS': 'TashilGap.hSm',
    'M3Spacing.hGapSM': 'TashilGap.hLg',
    'M3Spacing.hGapMD': 'TashilGap.hXl',
}

TOKENS_IMPORT = "import 'package:tashil_web/core/design/tokens.dart';\n"
M3_IMPORT_RE = re.compile(r"^import '[^']*core/theme/m3_spacing\.dart';\n", re.M)
M3_IMPORT_RE2 = re.compile(r"^import '(\.\./)+theme/m3_spacing\.dart';\n", re.M)
M3_IMPORT_RE3 = re.compile(r"^import '(\.\./)*[^']*m3_spacing\.dart';\n", re.M)


def lit(n):
    return 'TashilSpacing.' + SCALE[int(float(n))]


def rewrite_literals(s):
    num = r'(4|8|12|16|24|32)(?:\.0)?'

    def sub_arg(m):
        return f"{m.group(1)}{lit(m.group(2))}"

    # SizedBox(height: N) / SizedBox(width: N) with nothing else in the call.
    s = re.sub(r'(SizedBox\((?:height|width): )' + num + r'(?=\))', sub_arg, s)
    # Wrap spacing.
    s = re.sub(r'(\b(?:spacing|runSpacing): )' + num + r'(?=[,)\s])', sub_arg, s)
    # EdgeInsets*(...) argument lists.
    def edge(m):
        head, body = m.group(1), m.group(2)
        body = re.sub(
            r'(\b(?:all|horizontal|vertical|top|bottom|left|right|start|end): )'
            + num + r'(?=[,)\s])',
            sub_arg, body)
        # EdgeInsets.all(16) positional form.
        body = re.sub(r'^' + num + r'$', lambda mm: lit(mm.group(1)), body.strip()) \
            if re.fullmatch(num, body.strip()) else body
        return f"{head}{body})"
    s = re.sub(r'(EdgeInsets(?:Directional)?\.(?:all|symmetric|only|fromSTEB|fromLTRB)\()([^()]*)\)', edge, s)
    return s


def process(path, weights):
    src = open(path, encoding='utf-8').read()
    s = src
    for old in sorted(M3_MEMBERS, key=len, reverse=True):
        s = re.sub(re.escape(old) + r'\b', M3_MEMBERS[old], s)
    s = rewrite_literals(s)
    if weights:
        s = s.replace('FontWeight.w800', 'FontWeight.w700')
        s = s.replace('FontWeight.w900', 'FontWeight.w700')
        s = s.replace('FontWeight.w600', 'FontWeight.w500')
    if s == src:
        return False
    uses_tokens = bool(re.search(r'\bTashil(Spacing|Insets|Gap)\.', s))
    if uses_tokens and 'core/design/tokens.dart' not in s and 'design/tokens.dart' not in s:
        m = re.search(r"^import '[^']+';\n", s, re.M)
        last = None
        for last in re.finditer(r"^import '[^']+';\n", s, re.M):
            pass
        pos = last.end() if last else 0
        s = s[:pos] + TOKENS_IMPORT + s[pos:]
    if 'M3Spacing' not in s:
        s = M3_IMPORT_RE3.sub('', s)
    open(path, 'w', encoding='utf-8').write(s)
    return True


def main(argv):
    weights = '--weights' in argv
    files = [a for a in argv if not a.startswith('--')]
    if not files:
        print(__doc__)
        return 2
    for f in files:
        print(('changed  ' if process(f, weights) else 'unchanged'), f)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
