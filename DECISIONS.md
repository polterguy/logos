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

9. **Proposals are rejected early.** When enough members voted no that the majority is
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

17. **Votes cannot be changed.** A member's first vote on a proposal is final.

18. **Checkpoints are not ledger entries.** They are certificates about the ledger, kept
    in their own table, so proposing or ratifying one never changes the ledger hash.

19. **Checkpoints are always of the head.** The server proposes the state it has right
    now, under the write lock, so the snapshot is exact without reconstructing past states.

20. **Checkpoint signers come from the snapshot, squash signers from the present.** A
    checkpoint is a statement about one sequence, so the members at that sequence vouch
    for it. Deleting shared history affects everybody now, so the current members decide.

21. **Members sign checkpoints with their main key or a delegate.** See 30 to 33.

22. **Squashing keeps genesis, membership and migration entries forever.** They are few,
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

26. **A squashed backup authenticates its checkpoint from genesis.** The kept membership
    entries let a restore recompute, from the founder alone, who the members were at the
    checkpoint, so a server cannot invent a membership that signs a fake snapshot.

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

32. **One delegate per wallet, one wallet per delegate.** A delegate shared by two members
    would let one signature count twice.

33. **Delegation nonces survive restores.** A backup carries every wallet's latest signed
    delegation or revocation, so a restored server cannot be made to accept an old,
    revoked delegation again.

34. **An archive is a backup that stops at a checkpoint.** It reuses the backup format and
    the restore that verifies it, plus a check of its target checkpoint, so there is one
    verification path to get right, not two.

35. **The server does not keep archives.** Squashing exists to delete data from the server.
    Members, or anybody, download the archive before a squash and keep it themselves;
    the server only answers for checkpoints it has not squashed yet.

36. **Archives start where the last squash ended.** An archive after a squash cannot hold
    the deleted entries, so it starts from that squash's checkpoint, authenticated as a
    backup's is. Keeping every archive therefore keeps the whole history.

37. **A migration certificate is a proposal.** Moving the economy is the members' decision,
    so it uses the same majority vote and the same ledger entry as minting or membership,
    and replays and verifies like them. No new kind of signature was needed.

38. **The old server freezes itself.** Once the migration executes, it rejects every write
    but keeps answering reads, so the new server, replicas and members can still fetch the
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
    would break every restore after a member rotates their key. The limit is stated in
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
