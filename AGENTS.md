# AGENTS.md

Guidance for AI coding agents working on this repository, or building a LOGOS client
from [SPEC.md](SPEC.md).

## Building a client

- SPEC.md is the contract. [`test-vectors/v1.json`](test-vectors/v1.json) and
  [`test-vectors/exchange-v1.json`](test-vectors/exchange-v1.json) hold byte-exact
  payloads, hashes and signatures; a client is correct when it reproduces every one of them.
- Build every payload from the client's own data, with keys sorted and every value a
  string. Never sign a payload, or any bytes, received from a server.
- Generate keys on the device and never send a private key anywhere. Store keys only in
  the platform's protected key storage, and offer an encrypted backup.
- Verify what the server returns: hash links, operation ids, signatures, and state
  transitions. On any mismatch, stop and show a clear warning, never retry silently.
- Send writes only to the economy's home: the server the latest migration names
  (`GET migrations`, SPEC.md 8.1), or the genesis `server` if there is none (SPEC.md 2.1),
  and warn when talking to another one. A copy of an economy on another server has the same
  id; only the home counts.
- A genesis includes `server`, the API base URL of the server it is submitted to.
- Before signing a squash, download and verify the checkpoint's archive (SPEC.md 6.1) and
  keep it; after the squash, the server no longer has those entries.
- A client that signs checkpoints automatically generates a separate delegate key for it
  (SPEC.md 5.1), and still signs only after computing the same state and ledger hashes
  itself. Never use the delegate key for anything else, and revoke it if the device is lost.
- Signatures are DER encoded. Web Crypto produces 64-byte signatures, which must be
  converted to DER before sending.

## Foreign exchange in a client

SPEC.md 2.6 to 2.8 is the protocol. The server checks one lock at a time; everything that
connects the two economies is the client's job.

- Agree on the exchange privately: both economy ids, both amounts in each currency's
  smallest unit, the receiving wallets, and both expiries. Take economy ids from a trusted
  source, never from a currency name, symbol or URL. There is no order book in the protocol.
- The party who claims first creates the secret: 32 bytes from a cryptographically secure
  generator (`crypto.getRandomValues`), written as 64 lowercase hex characters, never reused
  and never derived from a password. The hashlock is the SHA-256 of those 64 characters.
  Store the secret durably before locking; without it, both locks can only be refunded.
- Every lock names the other half: `counter_economy` (the other economy's id),
  `counter_server` (its API base URL) and `counter_amount` (what you expect there). Before
  locking second, and before claiming first, check that the other lock's counter fields
  name the economy you lock in, its server and your amount, and refuse otherwise. Never lock while the other economy has a pending
  mint proposal.
- Lock first only as the party who holds the secret, with the later expiry. The other party
  locks second, with an expiry at least an hour earlier, and only after reading the first
  lock from `GET locks` on its own economy's server and checking amount, recipient,
  hashlock, expiry and status, on the economy's home, never on a replica or another copy.
  For larger amounts, wait until the lock is in a ratified
  checkpoint's snapshot.
- Reveal the secret only by claiming, and only after checking the other lock the same way,
  with enough time left before it expires. Never put it in a URL, a log or an error report.
- Watch for the claim: as soon as `GET locks?hashlock=` on the other economy shows the lock
  claimed, read its `secret` and claim your own lock. Claims and refunds need no key, so a
  relay or another device can do it, and the money still only goes to the lock's recipient.
- After expiry, refund with `POST refunds`; anybody may, so a relay can do it too.
- For rates and spreads, pair claimed locks: follow a lock's `counter_server`, check
  `GET economy` returns `counter_economy` and that the server is its home (follow
  `GET migrations` if it moved), and find
  the lock with the same hashlock. Use medians and distinct wallets, since anyone can trade
  with themselves. Show `GET stats` next to an economy before a user trades with it, and
  show whether its link answers, moved with a signed migration, or is unreachable.
- Show the exchange as complete only when both locks are claimed. If one is claimed and the
  other refunded or expired, say plainly that it is settled on one side only, and keep the
  secret, both lock ids and both ledger entries as evidence.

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
  elder's own key or its current delegate. Votes, transfers, locks and proposals use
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
  replays through the same `lib/` file a client request runs through, and to a test that
  restores a backup containing it, as `tests/backups.test.hl` and `tests/exchange.test.hl`
  do. A backup containing a type the replay does not know fails.
- Locks live in `lib/lock.hl`, claims and refunds in `lib/unlock.hl`. Nothing in a replay
  may depend on the current time: a lock's expiry window is checked only when `live` is true,
  and a claim or refund uses the `time` its entry recorded. An outstanding lock's amount is in
  the `locks` table and not in any wallet, so `lib/state.hl` and the supply check in
  `lib/restore.hl` count both.
- Scratch databases are always named `logos_*` and created with `lib/database-create.hl`;
  nothing but `lib/database-replace.hl`, after a verified restore, replaces `logos` itself.
- Run the tests as root from the Dashboard's Hyperlambda evaluator:
  `io.file.execute:/modules/logos/tests/run.hl`. They use a separate `logos_test`
  database.
