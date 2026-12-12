#!/usr/bin/env python3
"""The feature index checked against a raw grep of the skins' own files (harness.md § Harness checks).

  scripts/aimp_index_grepcheck.py <dump dir> <features.tsv>

<dump dir> is `AIMP_DUMP_FILES` output over the same skins (one folder per skin file, its forms and
scripts decoded to text); <features.tsv> is `aimp_feature_index.sh`'s. Prints, per skin, the
`ac…`/`prv…`/`pm…` names its forms, scripts and texts have and the index lacks (a walker gap, or a name only in a place
the engine never reads), then how many skins differ. Forms the index lists as never opened are left
out: names only in them are not uses. Exits 1 when any skin differs.
"""
import os
import re
import sys
from collections import defaultdict

NAME = re.compile(r'(?<![A-Za-z0-9_])((?:ac|prv|pm)[A-Z][A-Za-z0-9_]*)')
# The forms, scripts and texts a dump decodes; pictures and fonts hold byte noise that reads as names.
TEXT = {'.xml', '.fsxml', '.script', '.txt', '.lng', '.ini'}
# A language or INI file is UTF-16 as AIMP writes it (`INIFile+AIMP`): little-endian unless marked.
UTF16 = {'.lng', '.ini'}


def decode(data, ext):
    if ext in UTF16:
        # As `INIFile+AIMP`: a byte-order mark decides, else little-endian, whatever the first character.
        if data[:2] in (b'\xff\xfe', b'\xfe\xff'): return data.decode('utf-16', errors='replace')
        return data.decode('utf-16-le', errors='replace')
    return data.decode('utf-8', errors='replace')


def unescape(name):
    # The TSV's skin field escapes a backslash, tab and newline (AIMPStaticDemandTests); the dump folder keeps the name.
    return re.sub(r'\\(.)', lambda m: {'t': '\t', 'n': '\n'}.get(m.group(1), m.group(1)), name)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    dump, features = sys.argv[1], sys.argv[2]
    indexed, unopened = defaultdict(set), defaultdict(set)
    with open(features, encoding='utf-8') as f:
        next(f)
        for line in f:
            skin, _sha, _ms, kind, feature, implemented, _count = line.rstrip('\n').split('\t')
            skin = unescape(skin)
            if kind in ('action', 'provider', 'menu'):
                indexed[skin].add(feature.split('.')[0])
            if kind == 'form' and implemented == 'no':
                unopened[skin].add(feature.lower())
    differing = 0
    for skin in sorted(os.listdir(dump)):
        folder = os.path.join(dump, skin)
        if not os.path.isdir(folder):
            continue
        found = set()
        for root, _dirs, files in os.walk(folder):
            for name in files:
                stem, ext = os.path.splitext(name)
                if ext.lower() not in TEXT or stem.lower() in unopened[skin]:
                    continue
                with open(os.path.join(root, name), 'rb') as f:
                    found.update(NAME.findall(decode(f.read(), ext.lower())))
        missing = sorted(found - indexed[skin])
        if missing:
            differing += 1
            print(f'{skin}\t{" ".join(missing)}')
    print(f'{differing} skins with names the index lacks', file=sys.stderr)
    sys.exit(1 if differing else 0)


if __name__ == '__main__':
    main()
