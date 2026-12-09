# LOGOS protocol, version 1

**Status:** draft. Sections marked *(planned)* are not implemented yet.

LOGOS is a protocol for creating independent currencies. Each economy has one server
that orders operations, and clients that hold the keys. The server never holds a
private key and cannot spend, mint or change eldership by itself.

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
| amount, counter_amount | decimal digits, no leading zero, `1` to `9223372036854775807` |
| nonce (transfer, exchange.lock) | decimal digits, no leading zero |
| nonce (genesis, proposal) | 16 to 64 characters of `A-Z a-z 0-9 _ -`, unique |
| hash, id, counter_economy | 64 lowercase hexadecimal characters (SHA-256) |
| server, counter_server | an API base URL, as `server.migrate` requires (section 2.4) |
| expires, time | unix time in seconds, as decimal digits |
| secret | 64 lowercase hexadecimal characters (32 bytes) |
| elders_version | decimal digits, no leading zero |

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
becomes the only elder.

```json
{"currency":"Village Coin","founder":"<public key>","initial_supply":"100000000","name":"Village Economy","nonce":"<unique>","precision":"2","server":"https://example.com/magic/modules/logos/v1","symbol":"VIL","type":"genesis","version":"1"}
```

- `name`: 1–64 characters of `A-Z a-z 0-9`, space, `. _ -`.
- `currency`: 1–32 characters, same alphabet.
- `symbol`: 1–8 characters of `A-Z 0-9`.
- `precision`: one digit, `0` to `8`.
- `server`: the API base URL of the economy's first **home**, the server it lives on, in
  the format of section 2.4.

Because the founder signs `server`, the economy id commits to where the economy lives.
Anybody can install a copy of an economy, with the same genesis and the same id, on
another server, as a replica or a restore does, but the copy's genesis still names the
original home. An economy's home is the server its latest migration names (section 8.1),
or its genesis `server` if it never migrated.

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

### 2.4 Proposals: mint, elder.add, elder.remove, server.migrate

Any registered wallet can propose. The proposer signs the proposal, which proves who
proposed it, but the proposal's authority comes only from votes.

```json
{"amount":"1000","economy":"<id>","elders_version":"3","expires":"1798000000","nonce":"<unique>","proposer":"<public key>","reason":"<sha256 or empty>","recipient":"<public key>","type":"mint"}
{"economy":"<id>","elder":"<public key>","elders_version":"3","expires":"1798000000","nonce":"<unique>","proposer":"<public key>","type":"elder.add"}
{"economy":"<id>","elder":"<public key>","elders_version":"3","expires":"1798000000","nonce":"<unique>","proposer":"<public key>","type":"elder.remove"}
{"economy":"<id>","elders_version":"3","expires":"1798000000","nonce":"<unique>","proposer":"<public key>","server":"https://example.com/magic/modules/logos/v1","type":"server.migrate"}
```

- The **proposal id** is `sha256(payload)`.
- `elders_version` MUST equal the economy's current elders version.
- `expires` MUST be in the future and at most 30 days ahead.
- `reason` is the SHA-256 of a description kept outside the ledger, or the empty
  string. Personal information never goes into a payload.
- `elder.add`: the candidate must be a registered wallet and not already an elder.
- `elder.remove`: the elder must be an elder, and the final elder cannot be removed.
- `mint`: the recipient must be registered, and the new supply must not exceed
  `9223372036854775807`.
- `server.migrate`: `server` is the new server's API base URL: `https`, a host name whose
  top-level domain starts with a letter, so never an IP address, and never `localhost` or a
  `.localhost`, `.local` or `.internal` name, an optional port and path, at most 200
  characters, without a trailing slash. Replicas follow migrations to it (section 8), so it
  must not point into a server's own network. See section 8.1.

### 2.5 vote

An elder's decision on a proposal. Signed by the elder.

```json
{"economy":"<id>","elder":"<public key>","proposal":"<proposal id>","type":"vote","vote":"yes"}
```

`vote` is `yes` or `no`. Each elder votes once per proposal. Votes are accepted only
while the proposal is pending, unexpired, and its elders version is current.

- The required number of yes votes is `floor(elders / 2) + 1`, strictly more than half.
  Abstentions do not lower it.
- When the yes votes reach it, the proposal executes at once and is appended to the
  ledger. It can never execute again.
- When so many elders voted no that the majority is unreachable, it is rejected.
- Executing `elder.add` or `elder.remove` increases the elders version by one
  and invalidates every other pending proposal. They must be proposed again against
  the new eldership.
- Removing an elder never changes their balance.

### 2.6 exchange.lock

The first half of native foreign exchange: a transfer that stops halfway. Signed by
the sender.

```json
{"amount":"100","counter_amount":"500","counter_economy":"<other economy id>","counter_server":"https://beta.example.com/magic/modules/logos/v1","economy":"<economy id>","expires":"1790003600","hashlock":"<hash>","nonce":"2","recipient":"<public key>","sender":"<public key>","type":"exchange.lock"}
```

The sender also signs the other half of the exchange: `counter_economy`, the id of the
economy the other lock is in, `counter_server`, the base URL of that economy's API, in
the format section 2.4 requires of a migration's server, and `counter_amount`, the
amount the sender expects there. They are required. The economy id identifies the other
economy, and `counter_server` MUST be its home (section 2.1) when the lock is made. A client
checks that with the other server's `GET economy`, which returns the genesis, and
`GET migrations`. The server validates their format, stores and publishes them, and never
contacts the other server.

The server accepts it only if everything section 2.3 requires of a transfer holds,
with the same nonce sequence, and `hashlock` is a hash (section 1.3). For a client's
request, `expires` MUST also be later than the server's current time and at most
86400 seconds (24 hours) after it. A replay does not check this, so replaying the
ledger never depends on the current time.

It subtracts `amount` from the sender, sets the sender's nonce, and records a
**lock** whose id is the entry's operation id. The amount is in the lock, not in
any wallet, until a claim or a refund ends it, so the supply does not change, and
locked tokens cannot be transferred or locked again. Nothing about a lock can change
after it is created.

The `hashlock` is the SHA-256 (section 1.4) of a **secret**: 32 random bytes written
as 64 lowercase hexadecimal characters. Hashlocks need not be unique: anybody can see a
hashlock, so a server that refused a second lock under one would let a stranger block
an exchange.

### 2.7 exchange.claim and exchange.refund

End a lock. Nobody signs them, and anybody can submit them, because the lock alone
decides who is paid: a claim can only pay the lock's `recipient`, a refund only its
`sender`. The server builds the payload, with `time`, the unix time it accepts the
operation at:

```json
{"economy":"<economy id>","lock":"<lock id>","secret":"<64 hex characters>","time":"1790000000","type":"exchange.claim"}
{"economy":"<economy id>","lock":"<lock id>","time":"1790000000","type":"exchange.refund"}
```

- A claim requires a lock that has neither been claimed nor refunded, `sha256(secret)`
  equal to its `hashlock`, and `time < expires`. It adds the amount to the recipient.
- A refund requires such a lock and `time >= expires`. It adds the amount to the sender.
- A lock is claimed or refunded at most once, and never both.
- A replayed claim or refund is checked against its recorded `time`, which MUST NOT be
  later than the replaying server's current time.

A claim publishes the secret: it is in the ledger entry and in `GET locks`.

### 2.8 Foreign exchange

Two economies exchange currencies with one lock in each, under the same hashlock. The
protocol has no exchange agreement, order book or rate: the two parties agree on the
amounts, wallets and expiries among themselves. Alice has ALPHA and wants BETA; Bob
has BETA and wants ALPHA, and each has a wallet in both economies.

1. Alice creates a secret and its hashlock.
2. Alice locks ALPHA for Bob's ALPHA wallet, expiring at T1.
3. Bob verifies Alice's lock (below), then locks BETA for Alice's BETA wallet under the
   same hashlock, expiring at T2, well before T1.
4. Alice verifies Bob's lock, then claims it on BETA, which publishes the secret.
5. Anybody, Bob or a relay, reads the secret from BETA and claims Alice's lock on ALPHA
   before T1.

If Bob never locks, Alice refunds after T1. If Alice never claims, Bob refunds after
T2 and Alice after T1. Neither server checks or contacts the other economy; only the
clients connect the two locks. Before Bob locks, and before Alice claims, each MUST check
the other party's lock, on the economy it does not lock in:

- the economy id is the one it expects, from a source it trusts, not from a name or a URL;
- the server it reads the lock from is that economy's home (section 2.1). A copy of an
  economy on another server has the same id, but its locks are worthless, because the
  economy's members do not accept it;
- the lock exists in `GET locks`, has not been claimed or refunded, and has the agreed
  `amount`, `recipient`, `hashlock` and `expires`;
- for the party who claims first, the other party's lock expires early enough that it
  can still claim, and for the other party, its own lock expires late enough after the
  first claim to claim in turn. The second lock SHOULD expire at least an hour before
  the first;
- the lock's `counter_economy`, `counter_server` and `counter_amount` name the economy the
  checking client locks in, that economy's home, and the amount the client locks or
  locked there, as agreed. A client MUST NOT lock against, or claim a lock paired with, a
  lock whose counter fields do not match the deal, and MUST put the matching counter
  fields in its own lock;
- the other economy has no pending `mint` proposal (`GET proposals?status=pending`) that
  could change the currency's value while the locks are open.

For more assurance, a client waits until the lock is in a checkpoint ratified by a
majority of that economy's elders (section 5), and checks the lock in its snapshot.

**Pairing.** Because each lock names the other half, anybody can rebuild a whole
exchange from either side: read the lock, follow `counter_server`, check that it serves
`counter_economy` and is its home, or was when the lock was made, and find the lock with
the same `hashlock` there. Two claimed locks
whose counter fields name each other are a completed trade whose rate both parties
signed, published by two independent servers. Neither server alone shows the rate's
other side. Exchange rates, spreads and volumes are computed by clients and indexers
from such pairs, never by a server. A pair proves a trade happened, not that its rate
was a market price: one person can trade with themselves at any rate, so estimates
SHOULD use medians and count distinct wallets.

## 3. Ledger

The ledger is the ordered list of every accepted operation: genesis at sequence 0,
then one entry per `wallet.create`, `transfer`, `exchange.lock`, `exchange.claim`,
`exchange.refund` and executed proposal.

A client that meets an entry `type` it does not know MUST stop verifying and report the
ledger as unsupported, never skip the entry. Foreign exchange (sections 2.6 to 2.8) and
the genesis `server` (section 2.1) are part of the protocol from module version 1.2.0. A
genesis without `server`, from an earlier version, does not replay on a 1.2.0 server.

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

For genesis, `wallet.create`, `transfer` and `exchange.lock`, `signatures` holds the one
signer's signature over `payload`. For `exchange.claim` and `exchange.refund` it is `[]`.
For an executed proposal it holds the **yes votes**, sorted by key: each one is that
elder's signature over the vote payload
`{"economy":…,"elder":<key>,"proposal":<operation>,"type":"vote","vote":"yes"}`.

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
recomputes, every signature verifies, every vote comes from an elder of the elders
at that point, and every state change follows section 2.

## 4. State

The state is the JSON object below. Every scalar is a string, `elders` is sorted, and
`wallets` is sorted by `key` in byte order.

```json
{"economy":"…","elders":["…"],"elders_version":"1","epoch":"1","ledger_hash":"…","sequence":"2","supply":"1000","version":"1","wallets":[{"balance":"900","key":"…","nonce":"1"}]}
```

When locks are outstanding, the state also holds `locks`, between `ledger_hash` and
`sequence`: every lock not yet claimed or refunded, sorted by `id` in byte order, each

```json
{"amount":"…","counter_amount":"…","counter_economy":"…","counter_server":"…","expires":"…","hashlock":"…","id":"…","recipient":"…","sender":"…"}
```

Without outstanding locks the key is left out, so states from before locks existed hash
as they did. The wallet balances plus the outstanding locks always equal `supply`.

`state_hash = sha256(state)`. Two parties that accepted the same ledger compute the
same state hash, whatever history they kept. `epoch` starts at 1 and increases by one
with every server migration (section 8.1).

## 5. Checkpoints

A checkpoint is a majority-signed statement of the state at one ledger sequence. It
lets a client trust a state without replaying all history, and it is what squashing
deletes history against.

The administrator proposes a checkpoint of the state at the current ledger head. The
server stores that state as the checkpoint's **snapshot** (section 4, without
`state_hash`), and elders sign the checkpoint payload:

```json
{"economy":"…","elders_version":"2","epoch":"1","ledger_hash":"…","previous":"<checkpoint id or 64 zeros>","sequence":"5","state_hash":"…","supply":"1000","type":"ledger.checkpoint"}
```

- The **checkpoint id** is `sha256(payload)`.
- `previous` is the id of the latest ratified checkpoint, so ratified checkpoints form a
  chain. A client MUST refuse a checkpoint that does not extend the chain it accepted.
- Only the elders in the checkpoint's own snapshot can sign it, the elders at that
  sequence. It is **ratified** once strictly more than half of them signed.
- A new proposal supersedes a checkpoint that is still pending. There is at most one
  live checkpoint per sequence.
- An elder MUST only sign after computing the state at `sequence` independently and
  getting the same `state_hash` and `ledger_hash`. A client MUST NOT accept a
  eldership list from a checkpoint as proof of that checkpoint's authority; it
  authenticates the signers from the elders it already trusts.

A client that replayed the ledger to `sequence` verifies a checkpoint by comparing
hashes. A client that did not, for example after being offline across a squash,
verifies the snapshot against `state_hash` and the signatures against the elders
it trusts, then continues from the snapshot. That trusts the majority's signatures; it
is not an independent replay from genesis, and a client MUST present it as such.

### 5.1 Delegated checkpoint keys

A wallet can authorise a second key, its **delegate**, to sign checkpoints and squashes
for it, so a client can sign them automatically without touching the wallet's main key.
A delegate can do nothing else: it cannot transfer, propose or vote.

The wallet signs, with its main key, either a delegation or a revocation:

```json
{"delegate":"<key>","economy":"…","nonce":"1","type":"checkpoint.delegate","wallet":"<wallet key>"}
{"economy":"…","nonce":"2","type":"checkpoint.revoke","wallet":"<wallet key>"}
```

- `nonce` MUST be the wallet's previous delegation nonce plus one, starting at 1, so a
  delegation or revocation is accepted once and can never be submitted again.
- A new delegation replaces the current delegate. A revocation removes it at once.
- A delegate MUST NOT be the wallet's own key, and MUST NOT be another wallet's delegate.
- To sign with a delegate, a client adds `delegate` to `POST checkpoint-signatures` or
  `POST squash-signatures`, and the delegate signs the payload. It counts as the elder's
  signature only if `delegate` is the elder's current delegate at that moment.
- The server keeps the delegation that authorised each delegate signature with the
  signature, and `GET checkpoint` returns it as `delegations`, so anybody can verify a
  delegate signature later: the elder signed the delegation, and the delegate signed
  the checkpoint. A later revocation does not invalidate signatures made before it.

A stolen delegate key can only sign checkpoint and squash payloads the server proposes.
An elder who suspects one revokes it with the main key.

## 6. Squashing

Squashing deletes history covered by a ratified checkpoint from the server. It
changes no balance, nonce, eldership, ledger head or state hash.

1. The administrator requests the squash of a ratified checkpoint whose sequence is
   above every earlier squash.
2. Current elders sign the squash payload:

   ```json
   {"checkpoint":"<checkpoint id>","economy":"…","type":"ledger.squash"}
   ```

3. Once strictly more than half of the **current** elders signed, the server deletes,
   in one transaction, every `wallet.create`, `transfer`, `exchange.lock`, `exchange.claim`
   and `exchange.refund` entry with a sequence up to the checkpoint's. Locks still
   outstanding are in the checkpoint's state, so they survive.

Genesis and every executed proposal (`mint`, eldership and `server.migrate` entries) are
never deleted, so the elders that authorises future checkpoints, the epoch and the
supply can always be authenticated from genesis, and a restore knows every proposal that
executed, so none can execute twice. The ledger keeps every
remaining entry's `previous` and `hash`; entries after the checkpoint link to the
unchanged history. Replay protection lives in the state (nonces and outstanding locks)
and in the proposals table, none of which squashing touches: a lock is replay protected by
its sender's nonce, and a claim or refund needs an outstanding lock. Secrets revealed by
claims up to the checkpoint go with the deleted entries, so the other party of an exchange
SHOULD read the secret as soon as it is revealed.

Elders who want the history SHOULD download its archive (section 6.1) before signing.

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
  (economy, epoch, ledger hash, elders version, sequence, supply, state hash),
- it MUST be signed by strictly more than half of the replayed elders, each by the
  elder or by a delegate with the elder's signed delegation (section 5.1).

The target's `previous` is not checked, because the checkpoint it names may not be in the
archive. Archives of consecutive squashes chain: each one starts at the checkpoint the
previous one ends at, so an elder who keeps all of them can replay the economy from genesis.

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
| `checkpoint` | only if squashed: that squash's checkpoint, with `id`, `sequence`, `payload`, `snapshot` and its checkpoint `signatures` (`elder`, `signature`, and for a delegate signature the `delegation`: `delegate`, `nonce`, the elder's `signature`) |
| `delegates` | every wallet's latest delegation or revocation (section 5.1): `wallet`, `delegate` (null if revoked), `nonce`, `signature` |
| `state` | the state of section 4, as canonical JSON |
| `state_hash` | the state hash |

A backup holds no private key, because the server never has one, and nothing in it is
trusted. A restore rebuilds the economy in an empty database and verifies everything:

1. Genesis is verified and replayed.
2. If `compacted_to` is not -1, the kept proposal entries (`mint`, eldership and
   migration) up to it are verified in order. Starting from the founder, each MUST carry yes votes, over its vote payload
   (section 2.5), from strictly more than half of the elders before it, and MUST
   reference that eldership's version. The checkpoint MUST be at `compacted_to`, MUST be
   signed by strictly more than half of the elders this produces, each by the elder
   or by a delegate with the elder's signed delegation, its epoch MUST be 1 plus the
   number of kept migrations, its supply MUST be genesis' supply plus the kept mints, its
   snapshot MUST hash to its `state_hash`, and the snapshot's elders MUST be exactly that
   eldership. The snapshot's wallets, outstanding locks, elders and ledger head are then
   installed, and every kept proposal is recorded as executed.
3. Every later entry is replayed: its `sequence` and `previous` MUST extend the head, its
   `operation` MUST be the SHA-256 of its canonical `payload`, its `hash` MUST be the entry
   hash of section 3, and the operation MUST pass every check of section 2, signatures
   included. A mint or eldership entry's signatures MUST be yes votes of strictly more
   than half of the elders at that point, and its proposal MUST NOT have executed
   before. A proposal's expiry is not checked again.
4. If the economy migrated, its latest migration becomes `arrived`: the restored server
   is the economy's home (section 8.1).
5. Every delegation and revocation in `delegates` MUST be signed by its wallet, which
   MUST exist. They are restored, so delegation nonces continue where they were and no
   old delegation can be submitted again.
6. The wallet balances plus the outstanding locks MUST equal the supply.
7. The resulting state hash MUST equal the backup's `state_hash`.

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

An economy moves to another server only when a majority of its elders approve it. The
**migration certificate** is a `server.migrate` proposal (section 2.4) with the yes votes
of strictly more than half of the elders, executed like any proposal: it is a
ledger entry, with the votes as its signatures.

1. A wallet proposes `server.migrate` with the new server's API base URL, and the elders
   vote on it on the current server.
2. When it executes, the economy's `epoch` increases by one, every other pending proposal
   becomes invalid, and the current server records the migration as `departed`. From then
   on it rejects every client write with 409, naming the new server. It keeps answering
   reads, so anybody can still fetch its ledger and backup.
3. The new server's administrator restores the old server's backup (section 7). The
   restore verifies the migration entry like every other, and records the migration as
   `arrived`: the new server is the economy's home, and continues its ledger.

`GET migrations` lists every migration: `sequence`, `epoch`, `server` and `status`.

A client MUST send writes only to the economy's home: the server named by the latest
migration, or the genesis `server` if there is none (section 2.1). It SHOULD warn when a
server it talks to is not that one, and MUST NOT treat what a server that is not the home
accepts as part of the economy. The epoch is part of the state and of every checkpoint payload, so a checkpoint
always states which server's term it belongs to, and an entry's epoch is the number of
migrations before it plus 1.

An administrator can restore any backup, including the old server's own. That does not
give the old server authority back: clients follow the latest majority-approved migration,
and only a new `server.migrate` proposal, voted where the economy lives, can move it again.

## 9. REST API

All endpoints are under `/magic/modules/logos/v1/`. Arguments of POST endpoints are a
JSON object of strings. Errors return a JSON body with `message` and an HTTP status:
400 for invalid input, signatures or secrets, 403 for non-elders voting, 404 for unknown
wallets, proposals or locks, 409 for conflicts (wrong nonce, duplicates, outdated
proposals, a lock already claimed or refunded, a claim after expiry or a refund before it,
writes to a replica or to a server the economy moved away from), and 429 when a caller
exceeds a rate limit (section 10.1).

| Method and path | Purpose |
|---|---|
| `GET economy` | economy id, currency, genesis payload, ledger head, counts, and `compacted_to`, the highest squashed sequence or -1 |
| `GET state` | the state (section 4) plus `state_hash` |
| `GET wallet?key=` | one wallet's balance, nonce, whether it is an elder, and `reserved`, its outstanding locks as sender |
| `POST wallets` | `wallet.create`: `key`, `signature` |
| `POST transfers` | `transfer`: `sender`, `recipient`, `amount`, `nonce`, `signature` |
| `POST locks` | `exchange.lock`: `sender`, `recipient`, `amount`, `counter_economy`, `counter_server`, `counter_amount`, `hashlock`, `expires`, `nonce`, `signature` |
| `POST claims` | `exchange.claim`: `lock`, `secret`; anybody |
| `POST refunds` | `exchange.refund`: `lock`; anybody |
| `GET locks?id=&hashlock=&wallet=&status=&offset=&limit=` | locks, newest first, with their counter fields, `status` (`locked`, `claimed`, `refunded`) and, once claimed, the `secret` |
| `GET stats` | activity statistics, section 9.1 |
| `GET elders` | elders and the sequence each joined at |
| `GET proposals?status=&offset=&limit=` | proposals, newest first |
| `GET proposal?id=` | one proposal, its votes, and the yes votes required |
| `POST proposals` | a proposal's fields plus `signature` |
| `POST votes` | `proposal`, `elder`, `vote`, `signature` |
| `GET ledger?after=&limit=` | entries with sequence greater than `after` (default -1), at most 1000 |
| `POST genesis` | genesis fields plus `signature`; administrator only |
| `POST checkpoints` | propose a checkpoint at the head; administrator only |
| `GET checkpoints?status=&offset=&limit=` | checkpoints, newest first |
| `GET checkpoint?id=` | one checkpoint, its snapshot, and its signatures |
| `POST checkpoint-signatures` | `checkpoint`, `elder`, `signature`, and `delegate` when a delegate signed |
| `POST squashes` | request the squash of a ratified `checkpoint`; administrator only |
| `POST squash-signatures` | `checkpoint`, `elder`, `signature`, and `delegate` when a delegate signed |
| `POST delegates` | `wallet`, `delegate` (left out to revoke), `nonce`, `signature`; section 5.1 |
| `GET delegate?wallet=` | the wallet's current `delegate` and its `nonce` |
| `GET archive`, `POST archive-verify` | archives, section 6.1 |
| `GET backup`, `POST verify`, `POST restore` | backups, section 7 |
| `POST replica`, `POST replica-sync`, `GET replica` | replicas, section 8 |
| `GET migrations` | server migrations, section 8.1 |

HTTP authentication never authorises spending, minting or governance. Only signatures
do. There is no endpoint that changes a balance directly.

### 9.1 Activity statistics

`GET stats` returns the `supply`, the number of `wallets`, the outstanding locks
(`locks_outstanding`) and the tokens in them (`locked_amount`), and over the last 7 or 30
days: `transfers_7d`, `transfers_30d`, `active_wallets_30d` (distinct wallets that sent a
transfer or a lock), `claims_30d` and `refunds_30d`. The windows use the time the server
stored each entry, which nobody signs; a squash removes old entries and a restore stores
every entry at the time of the restore. The numbers are a signal of how much an economy
is used, cheap to read before trading with it, not verified history: a client that needs
proof replays the ledger.

## 10. Trust model

The server orders operations and can censor them, and it can show different valid
histories to different clients. It cannot forge a signature, so it cannot spend a
wallet's tokens, mint, or change eldership. Clients that retain the ledger hash and
state hash they accepted can detect a rewritten history. This version assumes a
trusted community and a generally honest server. It makes no Bitcoin-like settlement
guarantees. Replicas (section 8) make a lost server recoverable, and let anybody check
that the history a server shows is one the elders signed. A server operator cannot keep
an economy hostage: a majority can move it (section 8.1), and if the server disappears,
any replica or backup can be restored on a new server, after which elders approve its
move there.

A checkpoint signature by a delegate (section 5.1) stays valid after the delegation is
revoked or replaced, because the checkpoints it signed while it was current must keep
verifying. Revoking a delegate stops it signing anything new on a server, but whoever holds
the delegate keys of more than half of the elders, revoked ones included, can sign a
checkpoint that a backup or archive restore accepts, with any balances in its snapshot.
Elders MUST keep delegate keys as safe as main keys, and SHOULD restore only backups and
archives from a server or replica they trust, and compare the state hash with one they
accepted.

A server does not check that a genesis names the server itself, because behind proxies
a server cannot reliably know its own public URL. Anybody can run a copy of an economy, with
its id, on another server and accept writes there, signed by keys that also sign on the
real home, so a wallet could spend the same tokens on both. Clients prevent that by
following the home (section 2.1).

Foreign exchange (section 2.8) adds server trust on both sides, and the protocol does not
remove it:

- A lock's expiry is enforced with the server's clock, and the `time` of a claim or refund
  is the server's word. A dishonest server can claim or refund at the wrong time.
- The server of the lock claimed first sees the secret and can refuse or delay the claim,
  while the other party uses the secret to claim the other lock. The party who claims first
  trusts that server; it SHOULD claim early, so a refusal leaves time to act.
- A server can censor a claim until its lock expires, or disappear while locks are
  outstanding. Backups, replicas and migration (sections 7 and 8) preserve the locks, but
  not the time lost.
- A party can lock and then walk away when the rate moves, which leaves the other party's
  tokens locked until expiry.

If one lock is claimed and the other expires, the exchange is settled on one side only.
The protocol never reverses a claim or mints replacement tokens; any remedy is an ordinary
transfer or mint decided by the people involved.

### 10.1 Rate limits

Every public endpoint is rate limited per authenticated user, otherwise per client IP, and
answers 429 once a caller exceeds its limit: `GET backup` and `GET archive` 6 per minute,
other reads 120 per minute, other writes (locks, claims and refunds included) 60 per minute,
new wallets and new proposals 30 per hour each. The limits are declared in
`magic.startup/throttles.hl`. Behind a proxy, the client IP comes from the proxy, so the server's administrator configures which forwarded header Magic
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
