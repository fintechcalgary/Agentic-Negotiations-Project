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

## Decided (with Daniel)

- Expiry is enforced by the backend before calling the agent.
- v1 only accepts or rejects; counteroffers come later. **To do in the schema:** remove `counter` from `act`.
- `rule_fired` uses a fixed list of names (agreed in principle).
- Acceptance rule: a buyer accepts at or below `max_price`, a seller at or above `min_price`, and an offer must satisfy both limits.

## Still open (do not block the skeleton)

- Are `min_price` and `max_price` both the user's own limits, or the seller's min and the buyer's max? If they belong to different sides, the `min ≤ max` rule is dropped.
- The exact `rule_fired` names. Proposed: `accept_within_limits`, `reject_above_max`, `reject_below_min`. Once agreed, the schema will only accept these names.

## Added after the MVP

Other form fields (target, walk-away, terms, authority, item info), a participants table, an append-only event log, payment statuses. Each is a new table or column; nothing here has to change.
