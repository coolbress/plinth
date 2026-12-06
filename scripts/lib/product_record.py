"""Read a project's docs/agents/product.md, what it gives people (#1473).

The format is coolbress/plinth-template#409's (decided 2026-12-05): list
items `- <key>: <value>` under the first heading, the keys `gives`,
`goes to` and `for`; under `## Open decisions`, items
`- <name>: open | decided | not needed | not recorded`. A reader splits at
the first `: `, ignores every line that is not a list item, reads a missing
line as `not recorded`, and reports a key or a state it does not know
without guessing.

Usage: product_record.py <file>. Prints tab-separated lines:
`read\tyes` then `gives\t…`, `goes to\t…`, `for\t…` and one `unknown\t…`
for each item it does not know; or `read\tno` and `reason\t…` when the file
cannot be read or parsed. Exit 0 either way; 2 on a usage error.
"""

import sys

KEYS = ("gives", "goes to", "for")
STATES = ("open", "decided", "not needed", "not recorded")


def read(path):
    """(None, values, unknown) when read; (reason, None, None) otherwise."""
    try:
        with open(path, "rb") as f:
            data = f.read()
    except OSError as e:
        return (e.strerror or str(e)).lower(), None, None
    if b"\0" in data:
        return "it holds a NUL byte, so it is not text", None, None
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        return "it is not UTF-8 text", None, None
    values, unknown, section, fence = {}, [], "top", False
    for raw in text.lstrip("\ufeff").splitlines():
        line = raw.strip()
        # A code block's lines are an example, not the record's items.
        if line.startswith(("```", "~~~")):
            fence = not fence
            continue
        if fence:
            continue
        if line.startswith("## "):
            section = "decisions" if line[3:].strip() == "Open decisions" else "other"
            continue
        # A list item, in any of Markdown's three bullets.
        if line[:2] not in ("- ", "* ", "+ "):
            continue
        item = line[2:]
        key, sep, value = item.partition(": ")
        key, value = key.strip(), value.strip()
        if section == "top" and sep and key in KEYS:
            if key in values:
                return f"`{key}` is given twice", None, None
            values[key] = value or "not recorded"
        elif section == "decisions" and sep and value in STATES:
            continue
        else:
            unknown.append(item)
    for key in KEYS:
        values.setdefault(key, "not recorded")
    return None, values, unknown


def main(argv):
    if len(argv) != 2:
        print("usage: product_record.py <file>", file=sys.stderr)
        return 2
    reason, values, unknown = read(argv[1])
    if reason is not None:
        print("read\tno")
        print("reason\t" + " ".join(reason.split()))
        return 0
    print("read\tyes")
    for key in KEYS:
        print(f"{key}\t{' '.join(values[key].split())}")
    for item in unknown:
        print("unknown\t" + " ".join(item.split()))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
