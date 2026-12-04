#!/usr/bin/env python3
"""Set KEY=value in a .env file, uncommenting the key if it is commented out.

Used by setup.sh so the script does not depend on GNU sed specifics and keeps
Laravel's and Symfony's existing .env comments intact.

    python3 bench/tools/envset.py path/to/.env APP_ENV production
"""

import re
import sys


def main() -> int:
    if len(sys.argv) != 4:
        print(__doc__.strip(), file=sys.stderr)
        return 2

    path, key, value = sys.argv[1], sys.argv[2], sys.argv[3]
    try:
        with open(path, encoding="utf-8") as fh:
            lines = fh.read().splitlines()
    except FileNotFoundError:
        lines = []

    pattern = re.compile(rf"^#?\s*{re.escape(key)}=")
    out, found = [], False
    for line in lines:
        if pattern.match(line):
            out.append(f"{key}={value}")
            found = True
        else:
            out.append(line)
    if not found:
        out.append(f"{key}={value}")

    with open(path, "w", encoding="utf-8") as fh:
        fh.write("\n".join(out) + "\n")

    return 0


if __name__ == "__main__":
    sys.exit(main())
