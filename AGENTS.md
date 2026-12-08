# AGENTS.md

Guidance for AI coding agents working on this repository, or building a LOGOS client
from [SPEC.md](SPEC.md).

## Building a client

- SPEC.md is the contract. [`test-vectors/v1.json`](test-vectors/v1.json) holds
  byte-exact payloads, hashes and signatures; a client is correct when it reproduces
  every one of them.
- Build every payload from the client's own data, with keys sorted and every value a
  string. Never sign a payload, or any bytes, received from a server.
- Generate keys on the device and never send a private key anywhere. Store keys only in
  the platform's protected key storage, and offer an encrypted backup.
- Verify what the server returns: hash links, operation ids, signatures, and state
  transitions. On any mismatch, stop and show a clear warning, never retry silently.
- Send writes only to the server the latest migration names (`GET migrations`, SPEC.md
  8.1), or the genesis server if there is none, and warn when talking to another one.
- Before signing a squash, download and verify the checkpoint's archive (SPEC.md 6.1) and
  keep it; after the squash, the server no longer has those entries.
- A client that signs checkpoints automatically generates a separate delegate key for it
  (SPEC.md 5.1), and still signs only after computing the same state and ledger hashes
  itself. Never use the delegate key for anything else, and revoke it if the device is lost.
- Signatures are DER encoded. Web Crypto produces 64-byte signatures, which must be
  converted to DER before sending.

## Working on the server

- Pure Hyperlambda; no C#. The repository root is the Magic module: it installs into
  `/modules/logos/` and `magic.startup/` runs at install and at every start.
- The module creates no slots. Logic lives in executable Hyperlambda files in `lib/`,
  invoked with `[execute-file]`. Their names have no HTTP verb, so they can never be
  reached over HTTP. Endpoints in `v1/` only declare arguments, take the
  `[semaphore:logos]` lock, open `[sqlite.connect:logos]`, and execute one `lib/` file.
- A file's leading comment is its description; Magic exposes it as meta information
  and over MCP. Never add `[.description]`.
- Every executable file declares `[.arguments]`, empty if it takes none. `[execute-file]`
  rejects any argument a file does not declare, so a file taking arbitrary data declares
  one container argument typed `*`, as `lib/canonical.hl` does with `[fields]`.
- Migrations are named `0001-name.sql`, `0002-name.sql`, and so on.
- Use `sqlite.*` slots, never the generic `data.*` ones, so the module works whatever
  the server's default database is.
- Money is `decimal` while computing, `long` when stored. Never `double`.
- Schema changes go in `magic.startup/db-migrations/sqlite/` and must be safe to run on
  every start. `logos.sqlite.sql` only runs when the database does not exist yet.
- Never store data inside the module folder. Upgrades delete and replace it.
- Checkpoint signatures in backups and archives are verified by `lib/checkpoint-verify.hl`,
  and exported by `lib/checkpoint-export.hl`; keep one copy of each rule.
- Checkpoint and squash signatures are verified by `lib/signer.hl`, which accepts the
  member's own key or its current delegate. Votes, transfers and proposals use
  `lib/verify.hl` with the main key only, and must stay that way.
- Write endpoints execute `lib/writable.hl` first, so a replica rejects them. A new
  write endpoint does the same.
- A new proposal type must be added to `lib/proposal-create.hl`, `lib/execute-proposal.hl`
  and `lib/replay-proposal.hl`, and to the kept-entry loop of `lib/restore.hl`: squashing
  keeps every executed proposal, so a restore knows which ones executed and none can run
  twice.
- Public endpoints start with `[execution.throttle]` and the limit that fits: `logos.export`,
  `logos.read`, `logos.write`, `logos.wallets` or `logos.proposals`. A new public endpoint
  does the same; every limit is declared in `magic.startup/throttles.hl`. Administrator
  endpoints are not limited.
- A new operation type must also be replayable: add it to `lib/replay-entry.hl`, which
  replays through the same `lib/` file a client request runs through, and to the tests
  in `tests/backups.test.hl`. A backup containing a type the replay does not know fails.
- Scratch databases are always named `logos_*` and created with `lib/database-create.hl`;
  nothing but `lib/database-replace.hl`, after a verified restore, replaces `logos` itself.
- Run the tests as root from the Dashboard's Hyperlambda evaluator:
  `io.file.execute:/modules/logos/tests/run.hl`. They use a separate `logos_test`
  database.
