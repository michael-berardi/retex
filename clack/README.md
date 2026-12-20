# Retex 1.11.0 — native Clack port

From the repository root, with Clack 0.3.0:

```sh
~/.local/bin/clack build --release clack -o clack/build/retex
clack/build/retex --help
bash clack/tests/test_retex_clack.sh
```

The test runner uses isolated temporary vaults, Python 3 for black-box assertions,
and `~/.ultraterm/bin/retex` as the Swift benchmark reference. It reports binary
bytes, median wall time including process launch, and peak RSS. Neither the CLI
nor MCP needs Python or Swift at runtime. The native target uses POSIX `umask`
and a directory `flock` around cooperating writers. These locks cannot serialize
external editors. Always work on a temporary vault clone first.

Specify `--vault DIR` explicitly. Default and `--lean` results are compact direct
JSON; `--json` and `--raw-json` use a canonical versioned envelope. Recall counts
the CLI envelope and newline against the byte cap. `--if-hash` takes the exact
source SHA-256 returned by `show` as `contentHash`. Identifiers are frontmatter
`id` or the relative Markdown path; `show` also accepts a scanned absolute path.

The Markdown reader handles Retex's flat YAML subset, tags and block scalars,
not arbitrary nested YAML. Metadata edits reserialize frontmatter, so comments
and formatting may change. Undo restores original bytes from this port's own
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
