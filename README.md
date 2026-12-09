# Introducing LOGOS

*"In the beginning was the Word."* John 1:1

**Today we release LOGOS, an open protocol and an open source server that let anybody
create an independent currency for a village, a community, a business or a project.**

A town can run its own time bank. A cooperative can issue credit its members trade among
themselves. A festival, a sports club or an open source project can have money of its own.
Each one runs its own economy on its own server, by its own members' rules, without asking
anybody's permission.

**Think globally. Shop locally. Trade voluntarily.**

## Why LOGOS

Community currencies are old. The tools for them are usually either a spreadsheet that
somebody has to be trusted with, or a blockchain that the community has to buy into. LOGOS
sits in between: an ordinary web server, run by the community, that cannot move anybody's
money.

- **Your keys, your money.** Every transfer is signed on the member's own device. The server
  never holds a private key, so neither it nor its administrator can spend a single token.
- **One elder, one vote.** New money, new elders and every change of rules need the signed
  votes of more than half of the elders. Wealth buys no votes.
- **Nothing hidden.** Every operation lands in a hash-chained ledger anybody can download,
  replay and verify. Two people who accepted the same ledger compute the same state hash,
  down to the last balance.
- **No lock-in.** The elders can move their economy to another server by majority vote.
  The old server stops accepting writes, the new one verifies the whole history and takes
  over. No server operator can keep an economy hostage.
- **Built to last.** Backups that anybody can verify, read-only replicas that follow the
  economy wherever it goes, and majority-signed checkpoints that let a community delete old
  history without losing the ability to prove its state.
- **Infrastructure, not an app.** LOGOS ships the server and a precise protocol. Anybody can
  build a wallet, a point-of-sale app or a bookkeeping integration on top of it.

## What is in it

Everything the protocol specifies is implemented and tested:

- **Economies:** genesis signed by a founder, with its own name, currency, symbol, precision
  and initial supply.
- **Wallets and transfers:** P-256 keys, signed transfers, replay protection by nonce, and
  integer arithmetic that can never overflow.
- **Governance:** signed proposals to mint, admit an elder or remove one, decided by a signed
  majority vote.
- **The ledger:** every operation hash-chained, with its signatures, so it can be replayed
  and verified by anybody.
- **Checkpoints:** majority-signed statements of the full state at a point in the ledger, which
  elders can sign with a separate, revocable **delegated key** that can sign nothing else.
- **Squashing and archives:** a majority can delete old transactions from the server. Before it
  does, anybody can download a **history archive** that verifies on its own, so the history
  is never lost to those who want it.
- **Backups and restores:** a backup holds no secrets, and a restore replays and verifies every
  entry and every signature before it installs anything. A tampered backup changes nothing.
- **Replicas:** a second server keeps a verified, read-only copy, follows the economy when it
  migrates, and is a ready restore if the first server is lost.
- **Server migration and epochs:** a majority-approved migration certificate moves the economy
  to a new server and starts a new epoch.
- **Foreign exchange (1.2):** any two LOGOS economies can exchange currencies peer to peer,
  with a hashed timelock in each, and no exchange operator, custodian or shared server, see below.

The test suite covers all of it, rejects every kind of tampering we could think of, and
replays [test vectors](test-vectors/) produced with OpenSSL outside Magic, so client authors
can check their implementation byte for byte.

## Foreign exchange

Alice holds 100 ALPHA and wants BETA. Bob holds 500 BETA and wants ALPHA. ALPHA and BETA are
separate economies on separate servers that know nothing of each other.

1. Alice picks a random secret and locks 100 ALPHA for Bob under its hash, for two hours.
2. Bob sees that lock on the ALPHA server, and locks 500 BETA for Alice under the same hash,
   for one hour.
3. Alice claims the 500 BETA with the secret, which publishes it.
4. Bob, or anybody, uses the published secret to claim the 100 ALPHA for Bob.

Each lock also names the other half of the exchange: the other economy, its server and the
amount expected there, signed by whoever locked. Anybody can follow that link from either
side and see the whole trade and its rate, signed by both parties and published by both
servers, so fair exchange rates come from evidence, not from anybody's say-so. Every
economy's genesis names its home server, signed by its founder, so a copy of an economy on
somebody else's server cannot pass for the real one. `GET stats` shows how busy an economy
is before you trade with it.

If either of them stops halfway, the locks expire and the money goes back. No new money is
made, neither economy's supply changes, the two agree the rate themselves, and nobody but
Alice and Bob ever holds the money. Each server is still trusted for its own clock and for
processing the claim; [SPEC.md](SPEC.md) 2.8 and 10 explain exactly what that means.

## What LOGOS is not

LOGOS assumes a community that broadly trusts the server it runs. The server orders
operations, so it can delay or refuse them, but it cannot forge a signature, so it cannot
spend, mint or change the elders. Elders who keep the hashes they accepted will notice
if history is rewritten. LOGOS makes no Bitcoin-style settlement guarantees, and it does not
try to. See [SPEC.md](SPEC.md), section 10.

## Get started

LOGOS is a module for [Magic Cloud](https://github.com/polterguy/magic), written entirely in
Hyperlambda. It requires Magic Cloud **v24.5.8** or later.

1. Install LOGOS from the Plugins page of your Magic Dashboard, or upload this repository as a
   ZIP file through the Dashboard's module upload. It creates its own database.
2. The founder generates a P-256 key pair on their own device and signs the genesis payload,
   which names the server's API URL as the economy's home (SPEC.md, 2.1).
3. The server's administrator submits it to `POST /magic/modules/logos/v1/genesis`.

From then on, everything is authorised by signatures, not by logins. All endpoints are under
`/magic/modules/logos/v1/`, and [SPEC.md](SPEC.md), section 9, lists them.

### Backups and replicas

`GET backup` returns a backup anybody can verify. To recover, install LOGOS on an empty
server and post the backup to `restore`.

To keep a live copy, install LOGOS on a second server and post the first server's API URL
to `replica` on it. Then schedule a Magic task that keeps it current:

```text
semaphore:logos
   sqlite.connect:logos
      execute-file:/modules/logos/lib/replica-sync.hl
```

Before elders sign a squash, they download `GET archive?checkpoint=<id>`, which holds every
entry the squash deletes. See [SPEC.md](SPEC.md), sections 6.1, 7 and 8.

### Moving to another server

Elders vote on a `server.migrate` proposal naming the new server. Once a majority approves
it, the old server stops accepting writes, and the new server's administrator restores the
old server's backup, which verifies everything and makes the new server the economy's home.
See [SPEC.md](SPEC.md), section 8.1.

## Build on it

- [SPEC.md](SPEC.md) is the protocol, precise enough to write a client from.
- [test-vectors/v1.json](test-vectors/v1.json) and
  [test-vectors/exchange-v1.json](test-vectors/exchange-v1.json) hold byte-exact payloads,
  hashes and signatures.
- [DECISIONS.md](DECISIONS.md) explains why every part of the design is the way it is.
- [AGENTS.md](AGENTS.md) is guidance for AI agents building clients or working on the server.

Wallets, shop terminals, accounting exports, bots: we would love to see what you build.

## Run the tests

Run as root from the Dashboard's Hyperlambda evaluator:

```text
io.file.execute:/modules/logos/tests/run.hl
```

Each test file runs against its own fresh database; your economy is never touched.

## Repository layout

| Path | Content |
|---|---|
| `manifest.hl` | module name and version |
| `magic.startup/` | database creation, run at install and at every start |
| `lib/` | all logic, as executable Hyperlambda files with no HTTP verb |
| `v1/` | REST endpoints |
| `tests/` | test runner and tests |
| `test-vectors/` | byte-exact examples for client implementers |
| `SPEC.md` | the protocol |
| `DECISIONS.md` | design decisions and their reasons |
| `AGENTS.md` | guidance for AI agents building clients or working on the server |

## Legal

LOGOS is software for community exchange systems and complementary currencies. It is not a
bank and issues no currency of its own. Whoever operates a LOGOS server is responsible for the
legal, tax and privacy obligations of what they do with it.

## License

MIT, see [LICENSE](LICENSE). Use it, change it, run it, sell services around it.
