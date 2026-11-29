#!/usr/bin/env python3
"""Sanitize agent config before it is committed.

  sanitize.py json FILE...   replace secret values in JSON files, in place
  sanitize.py toml FILE...   same for TOML files (key = "value" lines and inline tables)
  sanitize.py scan [FILE...] value scan; reads NUL-separated paths from stdin when no FILE is given.
                             Exit 1 on any hit. Prints file, line and pattern name, never the value.
"""

import json
import re
import sys

PLACEHOLDER = "PLACEHOLDER"

SENSITIVE_KEY = re.compile(
    r"""(
        .*_(token|api_key|app_key|password|secret|pat)
      | .*api[_-]?key
      | .*(access|refresh|id|auth|bearer)[_-]?token
      | authorization | token | password | secret | client_secret | private_key
    )$""",
    re.IGNORECASE | re.VERBOSE,
)

ENV_REF = re.compile(r"^\$\{?[A-Za-z_][A-Za-z0-9_]*\}?$")

SECRET_PATTERNS = [
    ("gitlab-token", r"glpat-[A-Za-z0-9_-]{15,}"),
    ("context7-key", r"ctx7sk-[A-Za-z0-9-]{15,}"),
    ("github-token", r"\bgh[pousr]_[A-Za-z0-9]{20,}"),
    ("github-pat", r"github_pat_[A-Za-z0-9_]{20,}"),
    ("slack-token", r"\bxox[abposr]-[A-Za-z0-9-]{15,}"),
    ("anthropic-key", r"sk-ant-[A-Za-z0-9_-]{20,}"),
    ("openai-key", r"\bsk-(?=[A-Za-z0-9_-]*\d)[A-Za-z0-9_-]{20,}"),
    ("stripe-key", r"\b[rsp]k_(?:live|test)_[A-Za-z0-9]{12,}"),
    ("google-api-key", r"AIza[A-Za-z0-9_-]{30,}"),
    ("aws-access-key", r"\bAKIA[A-Z0-9]{16}\b"),
    ("private-key", r"-----BEGIN [A-Z ]*PRIVATE KEY-----"),
    ("bearer-token", r"Bearer\s+(?=[A-Za-z0-9._~+/=-]*\d)[A-Za-z0-9._~+/=-]{20,}"),
    ("db-url-password", r"(?:postgres(?:ql)?|mysql|mongodb(?:\+srv)?|redis|amqp)://[^:@/\s\"']+:[^@/\s\"'$<{]+@"),
    ("token-assignment",
     r"(?i)\b(?:access_token|refresh_token|id_token|auth_?token|api_key|apikey|client_secret)[\"']?\s*[:=]\s*[\"']?"
     r"(?=[A-Za-z0-9._-]*\d)[A-Za-z0-9._-]{16,}"),
]
SECRET_RES = [(name, re.compile(rx)) for name, rx in SECRET_PATTERNS]
ALLOWED = re.compile(r"(?i)placeholder|x{6,}|your[_-]|example|redacted|\*{4,}")

TEXT_RULES = [
    (re.compile(r"(Bearer\s+)(?!PLACEHOLDER)[A-Za-z0-9._~+/=-]{12,}"), r"\1" + PLACEHOLDER),
    (re.compile(r"((?:postgres(?:ql)?|mysql|mongodb(?:\+srv)?|redis|amqp)://[^:@/\s\"']+:)(?!PLACEHOLDER@)[^@/\s\"']+@"),
     r"\1" + PLACEHOLDER + "@"),
    (re.compile(r"([?&](?:token|key|api_key|apikey|access_token|refresh_token)=)(?!PLACEHOLDER)[^&\s\"']+"),
     r"\1" + PLACEHOLDER),
] + [(rx, PLACEHOLDER) for name, rx in SECRET_RES if name not in ("bearer-token", "db-url-password", "token-assignment")]

TOML_PAIR = re.compile(
    r"""(?P<key>"[^"\n]*"|'[^'\n]*'|[A-Za-z0-9_.-]+)(?P<eq>\s*=\s*)(?P<q>["'])(?P<val>(?:\\.|[^\\\n])*?)(?P=q)"""
)

changes = 0


def mask(value):
    global changes
    body = value[7:] if value.startswith("Bearer ") else value
    if not body.strip() or body == PLACEHOLDER or ENV_REF.match(body):
        return value
    changes += 1
    return value[: len(value) - len(body)] + PLACEHOLDER


def scrub(text):
    global changes
    for rx, repl in TEXT_RULES:
        text, n = rx.subn(repl, text)
        changes += n
    return text


def walk(node):
    if isinstance(node, dict):
        return {k: mask(v) if isinstance(v, str) and SENSITIVE_KEY.match(k) else walk(v) for k, v in node.items()}
    if isinstance(node, list):
        return [walk(v) for v in node]
    if isinstance(node, str):
        return scrub(node)
    return node


def toml_pair(m):
    key = m.group("key")
    key = key[1:-1] if key[0] in "\"'" else key.split(".")[-1]
    if not SENSITIVE_KEY.match(key):
        return m.group(0)
    return m.group("key") + m.group("eq") + m.group("q") + mask(m.group("val")) + m.group("q")


def sanitize_json(text):
    return json.dumps(walk(json.loads(text)), indent=2, ensure_ascii=False) + "\n"


def sanitize_toml(text):
    return "".join(scrub(TOML_PAIR.sub(toml_pair, line)) for line in text.splitlines(keepends=True))


def sanitize(kind, paths):
    global changes
    failed = False
    for path in paths:
        changes = 0
        try:
            with open(path, encoding="utf-8") as f:
                text = f.read()
            out = sanitize_json(text) if kind == "json" else sanitize_toml(text)
        except (OSError, ValueError) as e:
            print(f"  ERROR {path}: {type(e).__name__}: {e}", file=sys.stderr)
            failed = True
            continue
        if changes:
            with open(path, "w", encoding="utf-8") as f:
                f.write(out)
            print(f"  sanitized {path} ({changes} value(s))")
    return 1 if failed else 0


def scan(paths):
    hits = 0
    for path in paths:
        try:
            with open(path, "rb") as f:
                lines = f.read().decode("utf-8", errors="replace").splitlines()
        except (IsADirectoryError, FileNotFoundError):
            continue
        for lineno, line in enumerate(lines, 1):
            for name, rx in SECRET_RES:
                if any(not ALLOWED.search(m.group(0)) for m in rx.finditer(line)):
                    print(f"  SECRET {path}:{lineno} ({name})")
                    hits += 1
    print(f"  {len(paths)} file(s) scanned, {hits} secret value(s) found")
    return 1 if hits else 0


def main(argv):
    if len(argv) < 1 or argv[0] not in ("json", "toml", "scan"):
        print(__doc__, file=sys.stderr)
        return 2
    kind, paths = argv[0], argv[1:]
    if kind == "scan":
        if not paths:
            paths = [p for p in sys.stdin.buffer.read().decode("utf-8", errors="surrogateescape").split("\0") if p]
        return scan(paths)
    return sanitize(kind, paths)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
