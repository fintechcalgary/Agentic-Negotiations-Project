# MVP database skeleton

Files: `schema_mvp.sql` (the tables, fully commented), `test_schema_mvp.sql` (smoke tests), this README.

Three tables for the rule-based v1 agent, on Neon Postgres:

```
users (Auth.js) ──< negotiations ──< offers ──< agent_decisions (at most 1 per offer)
```

| Table | One row = | Key columns |
|---|---|---|
| `negotiations` | One negotiation | `user_side`, `status`, `min_price`, `max_price`, `currency`, `expires_at`, `final_price` |
| `offers` | One incoming offer | `id` (= `offer_id`), `side`, `turn`, `price`, `currency` |
| `agent_decisions` | The agent's answer to one offer | `act`, `price`, `reason`, `rule_fired`, `in_json`, `out_json` |

## Run it

```bash
# On Neon: copy the connection string from the Neon dashboard
psql "$DATABASE_URL" -f schema_mvp.sql
```

The `users` table uses `CREATE TABLE IF NOT EXISTS`, so it is skipped if the Auth.js adapter already created it.

## Test it (scratch database only)

```bash
psql "$SCRATCH_DATABASE_URL" -f schema_mvp.sql
psql "$SCRATCH_DATABASE_URL" -f test_schema_mvp.sql
```

Expected: one deal at 82.00, then 8 numbered errors (the database refusing bad data), then 0 offers and 0 decisions left after the cleanup delete.

## Rules the database enforces

- min price ≤ max price
- an offer id can be saved only once (duplicate protection)
- at most one decision per offer
- an accept or counter must have a price; a deal must have a final price
- status is one of `negotiating`, `deal_reached`, `no_deal`, `expired`
- currency is a 3-letter uppercase code; prices are never negative

## Decided

- Expiry is enforced by the backend before calling the agent (agreed with Daniel).

## Open questions (do not block the skeleton)

- How min and max apply per side (buyer accepts ≤ max, seller ≥ min?)
- Does v1 ever counter? If not, `counter` can be removed from `act`.
- A fixed list of `rule_fired` names with Daniel.

## Added after the MVP

Other form fields (target, walk-away, terms, authority, item info), a participants table, an append-only event log, payment statuses. Each is a new table or column; nothing here has to change.
