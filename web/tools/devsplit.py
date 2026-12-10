#!/usr/bin/env python3
"""Split spellbench.html into parts that are comfortable to read and edit, and join them back.

    python3 devsplit.py split ../spellbench.html /tmp/sb     # writes 00-head.html, 10-style.css, ... into /tmp/sb
    python3 devsplit.py join  /tmp/sb ../spellbench.html     # puts them back together
    python3 devsplit.py check ../spellbench.html             # split + join gives the same bytes?

spellbench.html stays the one source file: the parts are a working copy, never committed.
The booster data (one very long line) goes into its own part so the rest can be opened normally.
"""
import os, sys

PARTS = ['00-head.html', '10-style.css', '20-body.html', '30-app-a.js', '40-booster-data.js', '50-app-b.js', '60-tail.html']
BIG = 20000  # a line longer than this is data, not code


def split_text(s):
    a = s.index('<style>') + len('<style>')
    b = s.index('</style>', a)
    c = s.rindex('<script>') + len('<script>')
    d = s.rindex('</script>')
    head, style, body, js, tail = s[:a], s[a:b], s[b:c], s[c:d], s[d:]
    lines = js.split('\n')
    big = [i for i, l in enumerate(lines) if len(l) > BIG]
    if big:
        i, j = big[0], big[-1] + 1
        ja, data, jb = '\n'.join(lines[:i]) + '\n', '\n'.join(lines[i:j]), '\n' + '\n'.join(lines[j:])
    else:
        ja, data, jb = js, '', ''
    return [head, style, body, ja, data, jb, tail]


def main():
    cmd = sys.argv[1]
    if cmd == 'split':
        s = open(sys.argv[2], encoding='utf-8', newline='').read()
        os.makedirs(sys.argv[3], exist_ok=True)
        for name, part in zip(PARTS, split_text(s)):
            open(os.path.join(sys.argv[3], name), 'w', encoding='utf-8', newline='').write(part)
        print('split into', sys.argv[3])
    elif cmd == 'join':
        s = ''.join(open(os.path.join(sys.argv[2], n), encoding='utf-8', newline='').read() for n in PARTS)
        open(sys.argv[3], 'w', encoding='utf-8', newline='').write(s)
        print('joined', len(s), 'characters ->', sys.argv[3])
    elif cmd == 'check':
        s = open(sys.argv[2], encoding='utf-8', newline='').read()
        ok = ''.join(split_text(s)) == s
        print('round trip', 'OK' if ok else 'DIFFERS')
        sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()
