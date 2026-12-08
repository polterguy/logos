
/*
 * Replica mode, see SPEC.md 8. A row in [replica] makes this server a passive replica of
 * [source]: it accepts no writes from clients, and only replays the source's ledger.
 * Runs on every start, so every statement must be safe to repeat.
 */
create table if not exists replica (
  source text not null primary key,
  status text not null default 'ok',
  error text,
  synced timestamp
);
