
/*
 * Server migrations, see SPEC.md 8.1. Every executed server.migrate entry adds a row: the
 * [sequence] of its ledger entry, the [epoch] it starts, the [server] it moves the economy to,
 * and its [status] on this server, "departed" until a restore makes this server the economy's
 * new home, then "arrived". A server whose latest migration departed accepts no client writes.
 * Runs on every start, so every statement must be safe to repeat.
 */
create table if not exists migrations (
  sequence integer not null primary key,
  epoch integer not null,
  server text not null,
  status text not null default 'departed' check (status in ('departed', 'arrived'))
);
