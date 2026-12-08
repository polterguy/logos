
/*
 * Checkpoints and squashing, see SPEC.md 5 and 6. Runs on every start, so every statement
 * must be safe to repeat.
 *
 * A checkpoint stores the state at one ledger sequence. It is "pending" until strictly more
 * than half of the members in its own snapshot signed it, then "ratified", or "superseded"
 * by a newer proposal. [squash] is "none", "requested" by the administrator, or "done" once
 * the current members authorised deleting the history it covers.
 */
create table if not exists checkpoints (
  id text not null primary key,
  sequence integer not null,
  payload text not null,
  snapshot text not null,
  previous text not null,
  status text not null default 'pending',
  squash text not null default 'none',
  created timestamp not null default current_timestamp
);

create index if not exists checkpoints_status_idx on checkpoints (status);

create table if not exists checkpoint_signatures (
  checkpoint text not null references checkpoints(id),
  kind text not null check (kind in ('checkpoint', 'squash')),
  member text not null,
  signature text not null,
  created timestamp not null default current_timestamp,
  primary key (checkpoint, kind, member)
);
