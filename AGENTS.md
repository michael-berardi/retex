# Retex — Agent & Maintainer Rules

<!-- BEGIN:project-standing-rules -->
## Project Invariants
- **Clone-first verification**: Vaults hold live user data — always verify candidate builds and migrations against temporary vault clones before touching live vaults.
- **Strict integrity**: Keep `retex doctor --strict` and deterministic `--lean` JSON output green; zero telemetry.
- **Clean dependency surface**: Never reintroduce removed legacy compression dependencies (`ultracompact`).
<!-- END:project-standing-rules -->
