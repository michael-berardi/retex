# Retex 1.12.14 — native Clack port

From the repository root, with Clack 0.10.11:

```sh
~/.local/bin/clack build --release clack -o clack/build/retex
clack/build/retex --help
RETEX_REFERENCE=/path/to/last/retex bash clack/tests/test_retex_clack.sh
```

The test runner uses isolated temporary vaults and Python 3 for black-box assertions. `RETEX_REFERENCE` is
the program of the last release, which the new build is measured against. It reports binary
bytes, median wall time including process launch, and peak RSS. Neither the CLI
nor MCP needs Python at runtime. The native target uses POSIX `umask`
and a directory `flock` around cooperating writers. These locks cannot serialize
external editors. Always work on a temporary vault clone first.

Specify `--vault DIR` explicitly. `memory context` defaults to a Markdown pack;
its `--budget` limits the pack, not the surrounding JSON. Use `--heading`,
`--harness` and `--scope` to customize context. `memory recall --include-proposed`
also considers proposed records. `--lean` returns compact direct JSON; `--json` and `--raw-json` use a canonical versioned envelope. Recall counts
the CLI envelope and newline against the byte cap. `--if-hash` takes the exact
source SHA-256 returned by `show` as `contentHash`. Record `id` and `path` are both the absolute Markdown path. `show` also accepts
a vault-relative path or an unambiguous frontmatter ID. `doctor --strict` checks
config and journal integrity; ordinary wiki links and duplicate frontmatter IDs
are not integrity errors. Markdown symlink entries count toward `doctor` totals
but are never followed by the scanner.

The Markdown reader indexes top-level YAML properties, quoted values, flow and
block tags, and literal/folded text. Nested collections are retained as parent
text, not exposed as independent properties. This is not a full YAML processor;
metadata edits reserialize frontmatter and can change formatting, comments and
nested types. Undo restores original bytes from this port's own
`.retex/undo/clack/` snapshots, not Swift journals. Run `doctor --strict` before
and after writing a clone. The contracts verify numeric budget and limit bounds,
remaining capacity, and the path rejection decision over measured hazards;
actual filesystem resolution and symlink checks are runtime checks.

`memory init` prepares the `Memory/` tree. For example, on a temporary vault:

```sh
clack/build/retex memory propose --vault "$TEMP_VAULT" --op add --json \
  '{"key":"global/example","kind":"decision","title":"Check the clone","body":"Run strict doctor.","evidence":["operator:2026-11-01"]}'
clack/build/retex memory review --vault "$TEMP_VAULT"
clack/build/retex memory promote global/example --operator-approved --vault "$TEMP_VAULT"
```

`mcp --vault DIR` speaks line-delimited JSON-RPC on stdio. Only `--allow-write`
enables mutations; memory operator transitions are never MCP tools. The server
rescans the vault on every tool call. Only serve vaults the client may read.

On macOS CLI `query` and `recall` can reuse one previous result per command for
vaults of 128+ notes. The private `.retex/cache/` files contain plaintext results,
including excerpts. The key covers arguments, config and each file's path,
identity, size, mode and nanosecond timestamps. Set `RETEX_CACHE=0` to bypass
reads and writes (recommended for coarse timestamp or network filesystems).
Read-only vaults need no setup. MCP never consults the CLI cache.
