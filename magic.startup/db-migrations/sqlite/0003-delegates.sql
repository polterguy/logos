
/*
 * Delegated checkpoint keys, see SPEC.md 5.1. [delegates] holds each wallet's current delegation:
 * the [delegate] key that can sign checkpoints and squashes for it, null once revoked, the
 * delegation's [nonce], and the wallet's [signature] over its latest delegation or revocation.
 * [checkpoint_delegations] keeps, for every checkpoint or squash signature a delegate made,
 * the delegation that authorised it, so anybody can verify it later.
 * Runs on every start, so every statement must be safe to repeat.
 */
create table if not exists delegates (
  member text not null primary key,
  delegate text unique,
  nonce integer not null,
  signature text not null,
  created timestamp not null default current_timestamp
);

create table if not exists checkpoint_delegations (
  checkpoint text not null,
  kind text not null check (kind in ('checkpoint', 'squash')),
  member text not null,
  delegate text not null,
  nonce integer not null,
  signature text not null,
  primary key (checkpoint, kind, member)
);
