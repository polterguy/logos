# LOGOS protocol, version 1

**Status:** draft. Sections marked *(planned)* are not implemented yet.

LOGOS is a protocol for creating independent currencies. Each economy has one server
that orders operations, and clients that hold the keys. The server never holds a
private key and cannot spend, mint or change membership by itself.

The key words MUST, MUST NOT, SHOULD and MAY are to be read as described in RFC 2119.

This document is the contract between a server and its clients. Anybody may implement
a client from it. Byte-exact examples are in [`test-vectors/`](test-vectors/).

## 1. Conventions

### 1.1 Keys and signatures

- Keys are ECDSA **P-256** keys.
- A public key is the base64 (standard alphabet, padded) encoding of its DER
  **SubjectPublicKeyInfo**. It is always 124 characters, starts with
  `MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE`, and ends with `==`.
- A wallet is identified by its public key.
- A signature is ECDSA with SHA-256 over the UTF-8 bytes of the canonical payload,
  encoded as **DER** (`ECDSA-Sig-Value`), then base64. This is the default output of
  iOS CryptoKit's `derRepresentation`, Android Keystore, OpenSSL and BouncyCastle.
- The algorithm identifier for this combination is `ES256`. It is stored with every
  ledger entry so later versions can add others.
- Private keys MUST be generated on the client and MUST NOT be sent to the server.

### 1.2 Canonical payloads

Every signed or hashed structure is a flat JSON object, serialised canonically:

1. Every value is a **string**. There are no numbers, booleans, nulls, arrays or
   nested objects in a payload.
2. Every value only uses the characters `A-Z a-z 0-9`, space, and `+ / = . _ : -`.
3. Keys are sorted in ascending byte order.
4. Compact JSON: `{"key":"value","key2":"value2"}`, with no whitespace anywhere.

With these restrictions no character ever needs escaping, so the output is identical
to RFC 8785 (JSON Canonicalization Scheme), and any JSON library produces it.

The server never accepts a payload string from a client. It receives the fields,
validates each one, rebuilds the canonical payload itself, and verifies the
signature over the bytes it built. A client MUST likewise build every payload it
signs from its own data, and MUST NOT sign a payload supplied by a server.

### 1.3 Field formats

| Field | Format |
|---|---|
| public key | see 1.1 |
| amount | decimal digits, no leading zero, `1` to `9223372036854775807` |
| nonce (transfer) | decimal digits, no leading zero |
| nonce (genesis, proposal) | 16 to 64 characters of `A-Z a-z 0-9 _ -`, unique |
| hash, id | 64 lowercase hexadecimal characters (SHA-256) |
| expires | unix time in seconds, as decimal digits |
| membership_version | decimal digits, no leading zero |

Amounts are integers counting the currency's smallest unit. With `precision` 2, the
amount `150` means `1.50`. The total supply can never exceed `9223372036854775807`,
so no balance can overflow a signed 64-bit integer.

### 1.4 Hashes and identifiers

- `sha256(x)` is the lowercase hexadecimal SHA-256 of the UTF-8 bytes of `x`.
- An **operation id** is `sha256(payload)`, the hash of the canonical payload. It
  never depends on signature bytes, so a re-encoded signature cannot create a
  second id for the same operation.
- The **economy id** is the operation id of the genesis payload.

## 2. Operations

Every payload includes `type`, and every payload except genesis includes `economy`.
A signature for one operation can therefore never authorise another operation type,
or the same operation in another economy.

### 2.1 genesis

Creates the economy. Signed by the founder, who receives the initial supply and
becomes the only voting member.

```json
{"currency":"Village Coin","founder":"<public key>","initial_supply":"100000000","name":"Village Economy","nonce":"<unique>","precision":"2","symbol":"VIL","type":"genesis","version":"1"}
```

- `name`: 1–64 characters of `A-Z a-z 0-9`, space, `. _ -`.
- `currency`: 1–32 characters, same alphabet.
- `symbol`: 1–8 characters of `A-Z 0-9`.
- `precision`: one digit, `0` to `8`.

A server hosts exactly one economy. Only the server's administrator can submit the
genesis, but the founder's signature is what authorises the supply.

### 2.2 wallet.create

Registers a wallet with balance 0 and nonce 0. Signed by the wallet's own key, which
proves the key is valid and held by the caller.

```json
{"economy":"<economy id>","key":"<public key>","type":"wallet.create"}
```

Tokens can only be sent to registered wallets, so a mistyped key fails instead of
losing tokens.

### 2.3 transfer

Moves tokens. Signed by the sender.

```json
{"amount":"1000","economy":"<economy id>","nonce":"1","recipient":"<public key>","sender":"<public key>","type":"transfer"}
```

The server accepts it only if:

- the signature verifies with `sender`;
- both wallets are registered, and they are different;
- `nonce` equals the sender's current nonce plus one (a wallet's first transfer uses `1`);
- the sender's balance is at least `amount`.

It then subtracts `amount` from the sender, adds it to the recipient, and sets the
sender's nonce to `nonce`. The total supply does not change.

### 2.4 Proposals: mint, member.add, member.remove, server.migrate

Any registered wallet can propose. The proposer signs the proposal, which proves who
proposed it, but the proposal's authority comes only from votes.

```json
{"amount":"1000","economy":"<id>","expires":"1798000000","membership_version":"3","nonce":"<unique>","proposer":"<public key>","reason":"<sha256 or empty>","recipient":"<public key>","type":"mint"}
{"economy":"<id>","expires":"1798000000","member":"<public key>","membership_version":"3","nonce":"<unique>","proposer":"<public key>","type":"member.add"}
{"economy":"<id>","expires":"1798000000","member":"<public key>","membership_version":"3","nonce":"<unique>","proposer":"<public key>","type":"member.remove"}
{"economy":"<id>","expires":"1798000000","membership_version":"3","nonce":"<unique>","proposer":"<public key>","server":"https://example.com/magic/modules/logos/v1","type":"server.migrate"}
```

- The **proposal id** is `sha256(payload)`.
- `membership_version` MUST equal the economy's current membership version.
- `expires` MUST be in the future and at most 30 days ahead.
- `reason` is the SHA-256 of a description kept outside the ledger, or the empty
  string. Personal information never goes into a payload.
- `member.add`: the candidate must be a registered wallet and not already a member.
- `member.remove`: the member must be a member, and the final member cannot be removed.
- `mint`: the recipient must be registered, and the new supply must not exceed
  `9223372036854775807`.
- `server.migrate`: `server` is the new server's API base URL: `https`, a host name whose
  top-level domain starts with a letter, so never an IP address, and never `localhost` or a
  `.localhost`, `.local` or `.internal` name, an optional port and path, at most 200
  characters, without a trailing slash. Replicas follow migrations to it (section 8), so it
  must not point into a server's own network. See section 8.1.

### 2.5 vote

A voting member's decision on a proposal. Signed by the member.

```json
{"economy":"<id>","member":"<public key>","proposal":"<proposal id>","type":"vote","vote":"yes"}
```

`vote` is `yes` or `no`. Each member votes once per proposal. Votes are accepted only
while the proposal is pending, unexpired, and its membership version is current.

- The required number of yes votes is `floor(members / 2) + 1`, strictly more than half.
  Abstentions do not lower it.
- When the yes votes reach it, the proposal executes at once and is appended to the
  ledger. It can never execute again.
- When so many members voted no that the majority is unreachable, it is rejected.
- Executing `member.add` or `member.remove` increases the membership version by one
  and invalidates every other pending proposal. They must be proposed again against
  the new membership.
- Removing a member never changes their balance.

## 3. Ledger

The ledger is the ordered list of every accepted operation: genesis at sequence 0,
then one entry per `wallet.create`, `transfer` and executed proposal.

Each entry holds:

| Field | Content |
|---|---|
| `sequence` | 0, 1, 2, … |
| `previous` | the previous entry's `hash`; 64 zeros for genesis |
| `operation` | the operation id, `sha256(payload)` |
| `type` | the payload's `type` |
| `algorithm` | `ES256` |
| `payload` | the canonical payload |
| `signatures` | canonical JSON array of `{"key":"…","signature":"…"}` objects |
| `hash` | the entry hash, below |

For genesis, `wallet.create` and `transfer`, `signatures` holds the one signer's
signature over `payload`. For an executed proposal it holds the **yes votes**, sorted
by key: each one is that member's signature over the vote payload
`{"economy":…,"member":<key>,"proposal":<operation>,"type":"vote","vote":"yes"}`.

The entry hash commits to the history and to the signatures:

```text
hash = sha256(canonical({
  "economy":    economy id,
  "operation":  operation id,
  "previous":   previous hash,
  "sequence":   sequence as decimal digits,
  "signatures": sha256(signatures)
}))
```

A client verifies the ledger by replaying it from a state it trusts: every `previous`
links to the prior `hash`, every `operation` is the hash of its `payload`, every `hash`
recomputes, every signature verifies, every vote comes from a member of the membership
at that point, and every state change follows section 2.

## 4. State

The state is the JSON object below. Every scalar is a string, `members` is sorted, and
`wallets` is sorted by `key` in byte order.

```json
{"economy":"…","epoch":"1","ledger_hash":"…","members":["…"],"membership_version":"1","sequence":"2","supply":"1000","version":"1","wallets":[{"balance":"900","key":"…","nonce":"1"}]}
```

`state_hash = sha256(state)`. Two parties that accepted the same ledger compute the
same state hash, whatever history they kept. `epoch` starts at 1 and increases by one
with every server migration (section 8.1).

## 5. Checkpoints

A checkpoint is a majority-signed statement of the state at one ledger sequence. It
lets a client trust a state without replaying all history, and it is what squashing
deletes history against.

The administrator proposes a checkpoint of the state at the current ledger head. The
server stores that state as the checkpoint's **snapshot** (section 4, without
`state_hash`), and members sign the checkpoint payload:

```json
{"economy":"…","epoch":"1","ledger_hash":"…","membership_version":"2","previous":"<checkpoint id or 64 zeros>","sequence":"5","state_hash":"…","supply":"1000","type":"ledger.checkpoint"}
```

- The **checkpoint id** is `sha256(payload)`.
- `previous` is the id of the latest ratified checkpoint, so ratified checkpoints form a
  chain. A client MUST refuse a checkpoint that does not extend the chain it accepted.
- Only the members in the checkpoint's own snapshot can sign it, the membership at that
  sequence. It is **ratified** once strictly more than half of them signed.
- A new proposal supersedes a checkpoint that is still pending. There is at most one
  live checkpoint per sequence.
- A member MUST only sign after computing the state at `sequence` independently and
  getting the same `state_hash` and `ledger_hash`. A client MUST NOT accept a
  membership list from a checkpoint as proof of that checkpoint's authority; it
  authenticates the signers from the membership it already trusts.

A client that replayed the ledger to `sequence` verifies a checkpoint by comparing
hashes. A client that did not, for example after being offline across a squash,
verifies the snapshot against `state_hash` and the signatures against the membership
it trusts, then continues from the snapshot. That trusts the majority's signatures; it
is not an independent replay from genesis, and a client MUST present it as such.

### 5.1 Delegated checkpoint keys

A wallet can authorise a second key, its **delegate**, to sign checkpoints and squashes
for it, so a client can sign them automatically without touching the wallet's main key.
A delegate can do nothing else: it cannot transfer, propose or vote.

The wallet signs, with its main key, either a delegation or a revocation:

```json
{"delegate":"<key>","economy":"…","member":"<wallet key>","nonce":"1","type":"checkpoint.delegate"}
{"economy":"…","member":"<wallet key>","nonce":"2","type":"checkpoint.revoke"}
```

- `nonce` MUST be the wallet's previous delegation nonce plus one, starting at 1, so a
  delegation or revocation is accepted once and can never be submitted again.
- A new delegation replaces the current delegate. A revocation removes it at once.
- A delegate MUST NOT be the wallet's own key, and MUST NOT be another wallet's delegate.
- To sign with a delegate, a client adds `delegate` to `POST checkpoint-signatures` or
  `POST squash-signatures`, and the delegate signs the payload. It counts as the member's
  signature only if `delegate` is the member's current delegate at that moment.
- The server keeps the delegation that authorised each delegate signature with the
  signature, and `GET checkpoint` returns it as `delegations`, so anybody can verify a
  delegate signature later: the member signed the delegation, and the delegate signed
  the checkpoint. A later revocation does not invalidate signatures made before it.

A stolen delegate key can only sign checkpoint and squash payloads the server proposes.
A member who suspects one revokes it with the main key.

## 6. Squashing

Squashing deletes history covered by a ratified checkpoint from the server. It
changes no balance, nonce, membership, ledger head or state hash.

1. The administrator requests the squash of a ratified checkpoint whose sequence is
   above every earlier squash.
2. Current voting members sign the squash payload:

   ```json
   {"checkpoint":"<checkpoint id>","economy":"…","type":"ledger.squash"}
   ```

3. Once strictly more than half of the **current** members signed, the server deletes,
   in one transaction, every `wallet.create` and `transfer` entry with a sequence up to
   the checkpoint's.

Genesis and every executed proposal (`mint`, membership and `server.migrate` entries) are
never deleted, so the membership that authorises future checkpoints, the epoch and the
supply can always be authenticated from genesis, and a restore knows every proposal that
executed, so none can execute twice. The ledger keeps every
remaining entry's `previous` and `hash`; entries after the checkpoint link to the
unchanged history. Replay protection lives in the state (nonces) and in the proposals
table, neither of which squashing touches.

Members who want the history SHOULD download its archive (section 6.1) before signing.

### 6.1 Archives

`GET archive?checkpoint=<id>` returns the history archive of a ratified checkpoint whose
entries are not squashed yet. It is the backup of section 7 as of that checkpoint, with the
checkpoint itself as its target:

| Field | Content |
|---|---|
| `format` | `logos-archive/1` |
| `economy`, `compacted_to`, `checkpoint` | as in a backup: where the archive starts, genesis or the latest squash's checkpoint |
| `entries` | every ledger entry the server holds up to the target's sequence |
| `state`, `state_hash` | the target's snapshot and state hash |
| `target` | the checkpoint: `id`, `sequence`, `payload`, `signatures` as in a backup |

An archive is verified without the server. A verifier restores it as section 7
describes, which replays every entry up to the target and checks the result against
`state_hash`, and then checks the target:

- its `id` MUST be the SHA-256 of its `payload`,
- every field of the payload except `previous` and `type` MUST equal the replayed state
  (economy, epoch, ledger hash, membership version, sequence, supply, state hash),
- it MUST be signed by strictly more than half of the replayed members, each by the
  member or by a delegate with the member's signed delegation (section 5.1).

The target's `previous` is not checked, because the checkpoint it names may not be in the
archive. Archives of consecutive squashes chain: each one starts at the checkpoint the
previous one ends at, so a member who keeps all of them can replay the economy from genesis.

Once a squash of the checkpoint is done, the server no longer has its entries, and
`GET archive` for it returns 409.

| Method and path | Purpose |
|---|---|
| `GET archive?checkpoint=` | the archive |
| `POST archive-verify` | verify an archive in a scratch database, change nothing; administrator only |

## 7. Backups and restores

`GET backup` returns a portable recovery backup, a JSON object:

| Field | Content |
|---|---|
| `format` | `logos-backup/1` |
| `economy` | the economy id |
| `compacted_to` | the sequence of the latest squash, or -1 |
| `entries` | every ledger entry the server still holds, in order, as `GET ledger` returns them |
| `checkpoint` | only if squashed: that squash's checkpoint, with `id`, `sequence`, `payload`, `snapshot` and its checkpoint `signatures` (`member`, `signature`, and for a delegate signature the `delegation`: `delegate`, `nonce`, the member's `signature`) |
| `delegates` | every wallet's latest delegation or revocation (section 5.1): `member`, `delegate` (null if revoked), `nonce`, `signature` |
| `state` | the state of section 4, as canonical JSON |
| `state_hash` | the state hash |

A backup holds no private key, because the server never has one, and nothing in it is
trusted. A restore rebuilds the economy in an empty database and verifies everything:

1. Genesis is verified and replayed.
2. If `compacted_to` is not -1, the kept proposal entries (`mint`, membership and
   migration) up to it are verified in order. Starting from the founder, each MUST carry yes votes, over its vote payload
   (section 2.5), from strictly more than half of the membership before it, and MUST
   reference that membership's version. The checkpoint MUST be at `compacted_to`, MUST be
   signed by strictly more than half of the membership this produces, each by the member
   or by a delegate with the member's signed delegation, its epoch MUST be 1 plus the
   number of kept migrations, its supply MUST be genesis' supply plus the kept mints, its
   snapshot MUST hash to its `state_hash`, and the snapshot's members MUST be exactly that
   membership. The snapshot's wallets, members and ledger head are then installed, and every
   kept proposal is recorded as executed.
3. Every later entry is replayed: its `sequence` and `previous` MUST extend the head, its
   `operation` MUST be the SHA-256 of its canonical `payload`, its `hash` MUST be the entry
   hash of section 3, and the operation MUST pass every check of section 2, signatures
   included. A mint or membership entry's signatures MUST be yes votes of strictly more
   than half of the members at that point, and its proposal MUST NOT have executed
   before. A proposal's expiry is not checked again.
4. If the economy migrated, its latest migration becomes `arrived`: the restored server
   is the economy's home (section 8.1).
5. Every delegation and revocation in `delegates` MUST be signed by its wallet, which
   MUST exist. They are restored, so delegation nonces continue where they were and no
   old delegation can be submitted again.
6. The resulting state hash MUST equal the backup's `state_hash`.

A backup only proves what its signatures prove: a server can withhold its newest entries,
but it cannot forge, change or reorder any.

| Method and path | Purpose |
|---|---|
| `GET backup` | the backup |
| `POST verify` | verify a backup in a scratch database, change nothing; administrator only |
| `POST restore` | verify a backup and install it; the server MUST NOT have an economy yet; administrator only |

## 8. Replicas and migration

A replica is a LOGOS server that keeps a verified copy of another server's economy. It
can answer every read, and it is a ready restore if the source is lost.

- `POST replica` with `source`, the source's API base URL such as
  `https://example.com/magic/modules/logos/v1`, fetches the source's backup, restores it
  as section 7 describes, and records the source. The server MUST NOT have an economy.
- `POST replica-sync` fetches `GET ledger?after=<head>` from the source, at most 1000
  entries, and replays each one as step 3 of section 7 does. The first entry that fails
  stops the sync; the entries before it stay applied. Both fetch from the source with a
  timeout and before taking the server's write lock, so a slow source never holds up
  writes. The administrator schedules it,
  for example as a Magic task.
- `GET replica` returns the `source`, the `status` of the latest sync, `ok` or `error`,
  the `error`, and when it `synced`.

A replica rejects every client write with 409. If the source squashes entries the replica
has not fetched yet, the sync fails, and the replica is created again from a new backup.
When a sync replays a migration, the replica follows the economy to its new server.

### 8.1 Server migration and epochs

An economy moves to another server only when a majority of its members approve it. The
**migration certificate** is a `server.migrate` proposal (section 2.4) with the yes votes
of strictly more than half of the voting members, executed like any proposal: it is a
ledger entry, with the votes as its signatures.

1. A member proposes `server.migrate` with the new server's API base URL, and the members
   vote on it on the current server.
2. When it executes, the economy's `epoch` increases by one, every other pending proposal
   becomes invalid, and the current server records the migration as `departed`. From then
   on it rejects every client write with 409, naming the new server. It keeps answering
   reads, so anybody can still fetch its ledger and backup.
3. The new server's administrator restores the old server's backup (section 7). The
   restore verifies the migration entry like every other, and records the migration as
   `arrived`: the new server is the economy's home, and continues its ledger.

`GET migrations` lists every migration: `sequence`, `epoch`, `server` and `status`.

A client MUST send writes only to the server named by the latest migration, or to the
genesis server if there is none, and SHOULD warn when a server it talks to is not that
one. The epoch is part of the state and of every checkpoint payload, so a checkpoint
always states which server's term it belongs to, and an entry's epoch is the number of
migrations before it plus 1.

An administrator can restore any backup, including the old server's own. That does not
give the old server authority back: clients follow the latest majority-approved migration,
and only a new `server.migrate` proposal, voted where the economy lives, can move it again.

## 9. REST API

All endpoints are under `/magic/modules/logos/v1/`. Arguments of POST endpoints are a
JSON object of strings. Errors return a JSON body with `message` and an HTTP status:
400 for invalid input or signatures, 403 for non-members voting, 404 for unknown
wallets or proposals, 409 for conflicts (wrong nonce, duplicates, outdated proposals,
writes to a replica or to a server the economy moved away from), and 429 when a caller
exceeds a rate limit (section 10.1).

| Method and path | Purpose |
|---|---|
| `GET economy` | economy id, currency, genesis payload, ledger head, counts, and `compacted_to`, the highest squashed sequence or -1 |
| `GET state` | the state (section 4) plus `state_hash` |
| `GET wallet?key=` | one wallet's balance, nonce, and whether it is a member |
| `POST wallets` | `wallet.create`: `key`, `signature` |
| `POST transfers` | `transfer`: `sender`, `recipient`, `amount`, `nonce`, `signature` |
| `GET members` | voting members and the sequence each joined at |
| `GET proposals?status=&offset=&limit=` | proposals, newest first |
| `GET proposal?id=` | one proposal, its votes, and the yes votes required |
| `POST proposals` | a proposal's fields plus `signature` |
| `POST votes` | `proposal`, `member`, `vote`, `signature` |
| `GET ledger?after=&limit=` | entries with sequence greater than `after` (default -1), at most 1000 |
| `POST genesis` | genesis fields plus `signature`; administrator only |
| `POST checkpoints` | propose a checkpoint at the head; administrator only |
| `GET checkpoints?status=&offset=&limit=` | checkpoints, newest first |
| `GET checkpoint?id=` | one checkpoint, its snapshot, and its signatures |
| `POST checkpoint-signatures` | `checkpoint`, `member`, `signature`, and `delegate` when a delegate signed |
| `POST squashes` | request the squash of a ratified `checkpoint`; administrator only |
| `POST squash-signatures` | `checkpoint`, `member`, `signature`, and `delegate` when a delegate signed |
| `POST delegates` | `member`, `delegate` (left out to revoke), `nonce`, `signature`; section 5.1 |
| `GET delegate?member=` | the member's current `delegate` and its `nonce` |
| `GET archive`, `POST archive-verify` | archives, section 6.1 |
| `GET backup`, `POST verify`, `POST restore` | backups, section 7 |
| `POST replica`, `POST replica-sync`, `GET replica` | replicas, section 8 |
| `GET migrations` | server migrations, section 8.1 |

HTTP authentication never authorises spending, minting or governance. Only signatures
do. There is no endpoint that changes a balance directly.

## 10. Trust model

The server orders operations and can censor them, and it can show different valid
histories to different clients. It cannot forge a signature, so it cannot spend a
wallet's tokens, mint, or change membership. Clients that retain the ledger hash and
state hash they accepted can detect a rewritten history. This version assumes a
trusted community and a generally honest server. It makes no Bitcoin-like settlement
guarantees. Replicas (section 8) make a lost server recoverable, and let anybody check
that the history a server shows is one the members signed. A server operator cannot keep
an economy hostage: a majority can move it (section 8.1), and if the server disappears,
any replica or backup can be restored on a new server, after which members approve its
move there.

A checkpoint signature by a delegate (section 5.1) stays valid after the delegation is
revoked or replaced, because the checkpoints it signed while it was current must keep
verifying. Revoking a delegate stops it signing anything new on a server, but whoever holds
the delegate keys of more than half of the members, revoked ones included, can sign a
checkpoint that a backup or archive restore accepts, with any balances in its snapshot.
Members MUST keep delegate keys as safe as main keys, and SHOULD restore only backups and
archives from a server or replica they trust, and compare the state hash with one they
accepted.

### 10.1 Rate limits

Every public endpoint is rate limited per authenticated user, otherwise per client IP, and
answers 429 once a caller exceeds its limit: `GET backup` and `GET archive` 6 per minute,
other reads 120 per minute, other signed writes 60 per minute, new wallets and new proposals
30 per hour each. The limits are declared in `magic.startup/throttles.hl`. Behind a proxy, the client IP comes
from the proxy, so the server's administrator configures which forwarded header Magic
trusts. Administrator endpoints are not limited.

### 10.2 Storage

The server keeps the economy in the SQLite database `logos` in write-ahead logging mode, so
a long read, such as a backup, never blocks a write, and a write never blocks a read. It
sets the mode at startup and on every database a restore moves into place, and deletes the
old database's `-wal` and `-shm` files with it. While the server runs, a copy of the
database file alone can miss the latest writes: copy `logos.db` with its `-wal` and `-shm`
files, or use `GET backup`. The database belongs on a local file system, since write-ahead
logging needs shared memory.

## 11. Planned

Nothing is planned beyond this version. Proposals for the protocol are welcome.
