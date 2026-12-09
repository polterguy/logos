# Decisions

Where the original LOGOS design left a choice open, or where implementing it in pure
Hyperlambda on Magic needed one, this file records what was chosen and why. Each can be
overruled; SPEC.md is then updated with it.

1. **One economy per server.** One SQLite database, `logos`, holds one economy. Simpler
   than multi-tenant tables, and an economy then moves between servers as one file plus
   its ledger.

2. **DER signatures, not 64-byte P1363.** Native apps (CryptoKit, Android Keystore),
   OpenSSL and Magic's `crypto.ec.*` slots all produce DER by default. A browser client
   using Web Crypto would need to convert its 64-byte signatures to DER, which is a few
   lines of code.

3. **Restricted payloads instead of a full RFC 8785 implementation.** Every payload
   value is a string from a small alphabet, so sorted compact JSON needs no escaping and
   equals RFC 8785 output. Free text never enters a payload; `reason` is a hash.

4. **The server rebuilds every payload.** Clients send fields, never a payload string.
   The server validates each field, builds the canonical bytes, and verifies the
   signature over them. Alternative encodings of the same operation cannot exist.

5. **The ledger hash covers the signatures.** The entry hash includes the SHA-256 of the
   signatures array, so the authority of an entry survives in the hash chain even after
   history is compacted. Operation ids still exclude signatures.

6. **Wallet registration is a ledger operation.** A wallet's existence is part of the
   state, so a client replaying the ledger must see it. The key signs its own
   registration, which also proves the key is a valid P-256 key.

7. **Transfers only to registered wallets.** Public keys have no checksum, and there is
   no administrative way to recover tokens sent to a mistyped key.

8. **Proposal execution is automatic.** The vote that reaches the majority executes the
   proposal in the same transaction. No separate "execute" call, so no window where an
   approved proposal waits.

9. **Proposals are rejected early.** When enough elders voted no that the majority is
   unreachable, the proposal is marked rejected instead of waiting for expiry.

10. **Any wallet can propose, only votes authorise.** The proposer's signature is stored
    with the proposal but is not part of the ledger entry's authority; the yes votes are.

11. **Proposals expire within 30 days.** Long-lived proposals would block nothing but
    would clutter every client's view. The server's clock decides expiry; clients cannot
    check it, which the trust model accepts.

12. **Genesis needs the server administrator.** Whoever installs the server decides which
    economy it hosts, so `POST genesis` requires root. The founder's signature, not the
    root ticket, authorises the supply.

13. **Supply capped at 2^63 − 1.** No balance can then overflow a 64-bit integer.
    Arithmetic is done in `decimal`, which throws instead of wrapping around.

14. **One global write lock.** Every write runs inside `[semaphore:logos]` and one SQLite
    transaction. A single server needs nothing more, and transfers can never interleave.
    The wallet update also requires the old nonce, as a second guard.

15. **Precision 0 to 8.** Leaves room in a 64-bit supply for useful amounts.

16. **The epoch counts server migrations.** It starts at 1 and each majority-approved
    migration increases it, see 37 to 41.

17. **Votes cannot be changed.** An elder's first vote on a proposal is final.

18. **Checkpoints are not ledger entries.** They are certificates about the ledger, kept
    in their own table, so proposing or ratifying one never changes the ledger hash.

19. **Checkpoints are always of the head.** The server proposes the state it has right
    now, under the write lock, so the snapshot is exact without reconstructing past states.

20. **Checkpoint signers come from the snapshot, squash signers from the present.** A
    checkpoint is a statement about one sequence, so the elders at that sequence vouch
    for it. Deleting shared history affects everybody now, so the current elders decide.

21. **Elders sign checkpoints with their main key or a delegate.** See 30 to 33.

22. **Squashing keeps genesis, eldership and migration entries forever.** They are few,
    and they are what lets any client authenticate future checkpoints, and their epoch,
    from genesis.

23. **Squashing only moves forward.** A squash must be of a checkpoint above every
    earlier squash, so `compacted_to` only grows.

24. **A restore replays, it never copies.** Every entry after the starting point goes
    through the same files a client's request does, so a backup is held to exactly the
    rules the live server enforces, and the restore code has no rules of its own to drift.

25. **Restores go into a scratch database first.** Each operation commits its own
    transaction and SQLite cannot nest them, so a restore builds a separate database and
    only moves it into place once it verified completely. A failed restore changes nothing.

26. **A squashed backup authenticates its checkpoint from genesis.** The kept eldership
    entries let a restore recompute, from the founder alone, who the elders were at the
    checkpoint, so a server cannot invent a set of elders that signs a fake snapshot.

27. **A restore never replaces an economy.** It only runs on a server without one. Replacing
    a live economy is a decision for a person deleting a database, not for an endpoint.

28. **Replicas pull, sources do not push.** A source needs no knowledge of its replicas, and
    a replica verifies everything it receives, so anybody can run one without permission.

29. **Replicas copy the ledger, not checkpoints or proposals.** Pending proposals and
    unratified checkpoints are not part of the history yet; a replica rebuilds its state,
    and so its state hash, from the ledger alone.

30. **Delegates sign checkpoints and squashes, nothing else.** Checkpoints need regular,
    automatic signatures; money and governance need the main key. A stolen delegate can
    only sign what the server proposes for checkpointing, never move a token.

31. **Delegations are not ledger entries.** Like checkpoints, they change no balance and no
    state hash. Every delegate signature carries the signed delegation that authorised it,
    so it stays verifiable without the ledger.

32. **One delegate per wallet, one wallet per delegate.** A delegate shared by two elders
    would let one signature count twice.

33. **Delegation nonces survive restores.** A backup carries every wallet's latest signed
    delegation or revocation, so a restored server cannot be made to accept an old,
    revoked delegation again.

34. **An archive is a backup that stops at a checkpoint.** It reuses the backup format and
    the restore that verifies it, plus a check of its target checkpoint, so there is one
    verification path to get right, not two.

35. **The server does not keep archives.** Squashing exists to delete data from the server.
    Elders, or anybody, download the archive before a squash and keep it themselves;
    the server only answers for checkpoints it has not squashed yet.

36. **Archives start where the last squash ended.** An archive after a squash cannot hold
    the deleted entries, so it starts from that squash's checkpoint, authenticated as a
    backup's is. Keeping every archive therefore keeps the whole history.

37. **A migration certificate is a proposal.** Moving the economy is the elders' decision,
    so it uses the same majority vote and the same ledger entry as minting or eldership,
    and replays and verifies like them. No new kind of signature was needed.

38. **The old server freezes itself.** Once the migration executes, it rejects every write
    but keeps answering reads, so the new server, replicas and elders can still fetch the
    history it holds.

39. **The new server arrives by restoring.** It verifies the whole economy, migration
    included, before it accepts writes. There is no handshake between the servers, so a
    migration also works when the old server is uncooperative after the vote.

40. **Clients, not servers, decide where the economy lives.** A server cannot know its own
    public URL reliably. Clients follow the latest majority-approved migration, so a
    restored copy anywhere else has no authority, however it was made.

41. **Replicas follow migrations.** A migration is majority-approved and verified on replay,
    so a replica can switch to the new server without its administrator.

42. **Squashing keeps every executed proposal.** The proposals table is what stops a signed,
    voted proposal from executing twice, and a squashed restore rebuilds it from the kept
    entries. Mints are rare, so keeping them costs little, and the checkpoint's supply must
    equal genesis' plus the kept mints, so a backup cannot leave one out.

43. **Revoked delegate signatures still verify in old checkpoints.** A delegation is not a
    ledger entry, so nothing orders it against a checkpoint; rejecting superseded delegations
    would break every restore after an elder rotates their key. The limit is stated in
    SPEC.md 10 instead.

44. **Migration URLs are public https host names.** Replicas follow a migration without
    their administrator, so a majority could otherwise aim every replica at an internal
    address. The rule is a regular expression, because a canonical payload is checked
    without resolving names.

45. **Network calls happen outside the write lock.** Every write waits for `semaphore:logos`,
    so replicas fetch from their source first, with a timeout, and lock only to replay.

46. **Public endpoints are rate limited, not authenticated.** The ledger, backups and archives
    are public by design, and wallets are open to anybody, so Magic's throttles limit each
    caller instead of hiding the data behind a login.

47. **The database runs in write-ahead logging mode.** Writes are already serialised by
    `semaphore:logos`, but in SQLite's default mode a long public read, such as a backup,
    holds a lock that makes a concurrent write wait and then fail. Write-ahead logging lets
    readers and the writer run side by side, and SQLite's default full synchronisation
    keeps every committed entry on a power loss.

48. **Foreign exchange is three ledger operations.** `exchange.lock`, `exchange.claim` and
    `exchange.refund` are hashed timelocks: a lock is a transfer that stops halfway, with the
    same signature and nonce rules. Two economies exchange by locking under one hashlock, so
    no third party holds either currency and no server needs to contact or verify the other
    economy.

49. **The server sees one leg only, so the exchange agreement is the clients' business.** A
    server cannot authenticate another economy's id, signatures or locks, so it cannot check
    the other leg's amount or that the expiries are ordered safely. The party who locks second
    checks the first lock and the expiries; the server checks what it can, its own lock. No
    agreement, offer or order book is stored, and the hashlock identifies the exchange.

50. **Hashlocks are not unique.** They are public, so refusing a second lock under a hashlock
    would let anybody lock a token under it first and block the real exchange.

51. **The secret is hashed as text, like every other LOGOS hash.** A secret is 32 random bytes
    as 64 hexadecimal characters, and the hashlock is the SHA-256 of those characters, as
    section 1.4 defines for every hash, so a client needs no second hashing rule.

52. **Claims and refunds are unsigned and open to anybody.** The lock already fixes who is
    paid, so the secret, or the passing of the expiry, is the only authority needed. A
    recipient can be offline, and a relay can finish an exchange without any spending key.

53. **The server's clock is recorded in the payload.** A claim or refund payload carries the
    `time` the server accepted it at, so the ledger commits to it without changing the entry
    hash, and a replay checks expiry against that time, never against the current time. A
    lock's expiry window is only checked when a client submits it. The server can still lie
    about time; SPEC.md 10 says so.

54. **Outstanding locks are part of the state only when there are any.** A state without
    locks keeps its old canonical JSON, so every existing checkpoint, archive and backup
    still verifies, and no economy needs a migration.

55. **Squashing deletes exchange entries like transfers.** The checkpoint's state carries
    every outstanding lock, a lock's nonce stops it being replayed, and a claim or refund
    needs an outstanding lock, so nothing more is needed against replay. Revealed secrets
    are not kept past a squash: the other party reads the secret when it appears, and has
    until its own lock's expiry, at most a day, to do so.

56. **No offers, order book, scheduled refunds or exchange client in the module.** None is
    needed to settle an exchange, and each brings spam, storage or trust problems the
    protocol does not have to solve. Discovery happens between people, refunds are open to
    anybody, and coordination belongs in clients.

57. **Every lock signs the other half of its exchange.** `counter_economy`, `counter_server` and
    `counter_amount` are required, so every exchange can be rebuilt from either side and its
    rate is signed by both parties and published by two servers. Transparency is the
    protocol's defence against extractive arbitrage: it cannot forbid arbitrage, but it removes
    the information gaps most of it lives on. A lock is used for exchange only, so the fields
    cost nothing.

58. **The economy id identifies, the URL locates.** URLs change when an economy migrates, and a
    URL can be forged; the economy id is the hash of a signed genesis, so nobody can fake it.
    Clients follow migrations from the URL and check the id. A link that leads nowhere, with no
    signed migration, tells a client something about that economy; a signed migration does not.

59. **Servers never compute prices or follow counter links.** A server cannot verify the other
    half without calling another server inside its write lock (see 45), and a price a server
    states is only its word. Pairs of signed locks are evidence anybody can check; rates are
    derived from them by clients and indexers.

60. **Activity statistics are unsigned and say so.** `GET stats` counts by the time the server
    stored each entry, which is cheap and useful before trading with an economy. Internal
    activity is far harder to fake than exchange volume, which wash trades inflate for free.
    Anything that needs proof replays the ledger.

61. **The genesis names the economy's home server.** An economy id identifies a genesis, not a
    server: replicas and restores copy an economy with its id, and so can anybody else. Without
    a signed home, a copy could accept locks of tokens already spent where the economy lives,
    and pass a client's checks. With `server` in the genesis, the home follows from signed data
    alone: the genesis, then every majority-approved migration. It is required, so module
    version 1.2.0 does not replay a genesis from an earlier version; backward compatibility
    with those, if anybody needs it, is a later decision.

62. **The server does not check that a genesis names itself.** Behind proxies and load
    balancers a server cannot reliably know its public URL, and a check would only stop a
    founder's own mistake. Clients check the home, which is what protects them.
