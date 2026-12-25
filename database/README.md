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

Expected: one deal at 82.00, then 10 numbered errors (the database refusing bad data), then a reject that leaves its negotiation open, then 0 offers and 0 decisions left after the cleanup delete.

## Rules the database enforces

- min price ≤ max price
- an offer id can be saved only once (duplicate protection)
- at most one decision per offer
- `act` is `accept` or `reject` (no `counter` in v1)
- `rule_fired` is one of the agreed names (see below)
- an accept must have a price; a deal must have a final price
- status is one of `negotiating`, `deal_reached`, `no_deal`, `expired`
- currency is a 3-letter uppercase code; prices are never negative

## Decided (with Daniel)

- Expiry is enforced by the backend before calling the agent.
- `side` in the agent's JSON is the agent's side, which is `negotiations.user_side`. `offers.side` is the side that made the offer (the counterpart).
- `min_price` and `max_price` are both the user's own limits, so the min ≤ max rule stays. A buyer accepts at or below `max_price`; a seller accepts at or above `min_price`.
- v1 only accepts or rejects. A reject refuses the current offer and the negotiation stays open; `no_deal` is a separate outcome when the negotiation ends.
- `rule_fired` names, shared by the agent and the backend:

| Name | When |
|---|---|
| `accept_within_limits` | The offer is inside the user's limit |
| `reject_above_max` | Buyer side: the offer is above `max_price` |
| `reject_below_min` | Seller side: the offer is below `min_price` |
| `reject_expired` | The negotiation has expired |
| `reject_currency_mismatch` | The offer's currency differs from the negotiation's |

## Still open

- What ends a negotiation as `no_deal` (the user stops it, a turn limit, or something else)? Decide with the team in January; the status already exists, so no schema change is needed.

## Added after the MVP

Other form fields (target, walk-away, terms, authority, item info), a participants table, an append-only event log, payment statuses. Each is a new table or column; nothing here has to change.