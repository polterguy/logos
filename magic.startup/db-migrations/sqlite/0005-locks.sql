
/*
 * Locks, the conditional transfers of native foreign exchange, see SPEC.md 2.6. A lock holds
 * [amount] taken from [sender]'s balance until somebody reveals the [secret] whose SHA-256 is
 * [hashlock] before [expires], which pays [recipient], or until [expires] has passed, which pays
 * [sender] back. [counter_economy], [counter_server] and [counter_amount] are the sender's signed
 * pointer to the other half of the exchange. [id] is the operation id of the exchange.lock entry.
 * [status] is "locked", "claimed" or "refunded", and only "locked" locks are part of the state.
 * [secret] is the secret that claimed the lock. Runs on every start, so every statement must be
 * safe to repeat.
 */
create table if not exists locks (
  id text not null primary key,
  sender text not null references wallets(key),
  recipient text not null references wallets(key),
  amount integer not null check (amount > 0),
  hashlock text not null,
  expires integer not null,
  counter_economy text not null,
  counter_server text not null,
  counter_amount integer not null check (counter_amount > 0),
  status text not null default 'locked' check (status in ('locked', 'claimed', 'refunded')),
  secret text
);

create index if not exists locks_status_idx on locks (status);
create index if not exists locks_hashlock_idx on locks (hashlock);
