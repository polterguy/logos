
/*
 * LOGOS database. One database holds exactly one economy.
 *
 * Every amount is an integer count of the currency's smallest unit, and the total
 * supply is capped at 9223372036854775807, so no balance can overflow.
 */

create table economy (
  id text not null primary key,
  genesis text not null,
  name text not null,
  currency text not null,
  symbol text not null,
  precision integer not null,
  version text not null,
  epoch integer not null,
  sequence integer not null,
  ledger_hash text not null,
  supply integer not null check (supply > 0),
  membership_version integer not null,
  created timestamp not null default current_timestamp
);

create table wallets (
  key text not null primary key,
  balance integer not null default 0 check (balance >= 0),
  nonce integer not null default 0 check (nonce >= 0),
  created timestamp not null default current_timestamp
);

create table members (
  key text not null primary key references wallets(key),
  since integer not null,
  created timestamp not null default current_timestamp
);

create table ledger (
  sequence integer not null primary key,
  previous text not null,
  operation text not null unique,
  type text not null,
  algorithm text not null,
  payload text not null,
  signatures text not null,
  hash text not null unique,
  created timestamp not null default current_timestamp
);

create table proposals (
  id text not null primary key,
  type text not null,
  payload text not null,
  proposer text not null references wallets(key),
  signature text not null,
  membership_version integer not null,
  expires integer not null,
  status text not null default 'pending',
  created timestamp not null default current_timestamp
);

create index proposals_status_idx on proposals (status);

create table votes (
  proposal text not null references proposals(id),
  member text not null,
  vote text not null check (vote in ('yes', 'no')),
  signature text not null,
  created timestamp not null default current_timestamp,
  primary key (proposal, member)
);
