-- =============================================================================
-- AI Negotiation Agent: MVP database schema
-- Database: Neon Postgres (Postgres 16)
-- Owner:    Duy (backend)
-- =============================================================================
--
-- WHAT THIS FILE DOES
--   Creates the tables the backend needs for the rule-based v1 agent.
--   Run it once on an empty database:
--       psql "$DATABASE_URL" -f schema_mvp.sql
--
-- HOW THE TABLES CONNECT
--
--   users (made by Auth.js)
--     └─< negotiations        one user starts many negotiations
--           └─< offers        one negotiation receives many offers
--                 └─o agent_decisions   one offer gets at most one decision
--
--   "└─<" means one-to-many; "└─o" means zero or one.
--
-- WHERE DANIEL'S JSON GOES
--   IN  : negotiation_id, min_price, max_price, currency, expires_at -> negotiations
--         side (the AGENT's side, agreed with Daniel)                -> negotiations.user_side
--         offer_id, turn, offer_price                                -> offers
--   OUT : act, price, reason, rule_fired, full in/out JSON            -> agent_decisions
--   Per negotiation: deal or no deal, final price                    -> negotiations
--
-- CONVENTIONS USED BELOW
--   * Money      -> NUMERIC(12,2): exact decimals (never FLOAT, which can turn
--                   0.1 + 0.2 into 0.30000000000000004). Up to 9,999,999,999.99.
--   * Currency   -> CHAR(3): a 3-letter ISO code such as 'CAD' or 'USD'.
--   * Times      -> TIMESTAMPTZ: stored in UTC, shown in the reader's time zone,
--                   so expiry and logs are correct wherever the user or server is.
--   * Fixed sets -> TEXT + CHECK (...IN (...)) instead of ENUM types, because a
--                   CHECK is easy to extend later with one ALTER TABLE.
--   * Ids        -> UUID for our own tables (hard to guess, safe to show in URLs);
--                   the offer id comes from the JSON, so it is TEXT.
--
-- WHAT IS NOT HERE YET (added after the MVP, as new tables/columns only)
--   target price, walk-away, preferred terms, authority level, item info,
--   a participants table, an append-only event log, payment statuses.
--
-- Everything runs inside one transaction (BEGIN ... COMMIT): if any statement
-- fails, nothing is created, so the database is never left half-built.
-- =============================================================================

BEGIN;

-- pgcrypto gives us gen_random_uuid(), used below to create ids automatically.
-- Neon has it available; IF NOT EXISTS makes this safe to run more than once.
CREATE EXTENSION IF NOT EXISTS pgcrypto;


-- -----------------------------------------------------------------------------
-- TABLE 1: users  (owned by Auth.js, NOT by us)
-- -----------------------------------------------------------------------------
-- Auth.js (the login library) creates this table itself, together with its
-- accounts, sessions and verification_token tables. We only need it so that
-- negotiations.user_id can point at a real user.
--
-- IF NOT EXISTS: on a fresh database this creates a matching table so the
-- schema works on its own; if Auth.js already created it, this line is skipped.
-- The column names (including the quoted "emailVerified") match Auth.js's
-- Postgres adapter exactly, so don't rename them.
CREATE TABLE IF NOT EXISTS users (
    id              SERIAL PRIMARY KEY,    -- auto-numbered 1, 2, 3, ...
    name            VARCHAR(255),
    email           VARCHAR(255) UNIQUE,   -- no two accounts share an email
    "emailVerified" TIMESTAMPTZ,           -- set by Auth.js after email sign-in
    image           TEXT                   -- profile picture URL
);


-- -----------------------------------------------------------------------------
-- TABLE 2: negotiations  (one row = one negotiation a user starts)
-- -----------------------------------------------------------------------------
-- Created when the user submits the limits form. Holds the user's limits, the
-- expiry, the current status, and, at the end, the outcome.
--
-- PRIVACY: min_price and max_price are the user's private limits. The API must
-- never send them back to the frontend or to the other side after the form is
-- submitted; only the backend and Daniel's agent module read them.
CREATE TABLE negotiations (
    -- Unique id for this negotiation; generated automatically.
    -- This is the "negotiation_id" in Daniel's JSON.
    id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    -- Who started it. Points at users.id (a foreign key).
    -- ON DELETE CASCADE: if a user deletes their account, their negotiations
    -- (and, through the cascades below, their offers and decisions) go too.
    user_id      INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,

    -- Is our user buying or selling? This is the "side" in Daniel's IN JSON:
    -- the side the AGENT negotiates for (agreed with Daniel, Dec 2026).
    -- Decides how the limits are read: a buyer accepts offers at or below
    -- max_price, a seller accepts offers at or above min_price.
    user_side    TEXT NOT NULL CHECK (user_side IN ('buyer', 'seller')),

    -- Where the negotiation stands. Every new negotiation starts as
    -- 'negotiating'. The backend moves it to exactly one end state:
    --   deal_reached : the agent accepted an offer (final_price is then required)
    --   no_deal      : it ended without a deal. A reject does NOT set this:
    --                  a reject only refuses the current offer and the
    --                  negotiation stays open (agreed with Daniel).
    --   expired      : expires_at passed before a deal
    status       TEXT NOT NULL DEFAULT 'negotiating'
                 CHECK (status IN ('negotiating', 'deal_reached', 'no_deal', 'expired')),

    -- The user's own hard limits (two of the four inputs the v1 agent needs).
    -- Both belong to OUR user, not one per side (agreed with Daniel), so the
    -- min_le_max rule below applies.
    -- CHECK (>= 0): prices can't be negative.
    min_price    NUMERIC(12,2) NOT NULL CHECK (min_price >= 0),
    max_price    NUMERIC(12,2) NOT NULL CHECK (max_price >= 0),

    -- Currency for every price in this negotiation, e.g. 'CAD'.
    -- The regular expression ^[A-Z]{3}$ means "exactly three capital letters",
    -- so 'cad', 'CA' or 'CADX' are refused.
    currency     CHAR(3) NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),

    -- When the negotiation stops accepting offers (entered by the user).
    -- The BACKEND enforces this before calling the agent (agreed with Daniel).
    expires_at   TIMESTAMPTZ NOT NULL,

    -- The agreed price. Empty (NULL) until a deal is reached.
    final_price  NUMERIC(12,2) CHECK (final_price >= 0),

    -- Filled in automatically when the row is created (logging).
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- When it ended (deal, no deal or expired). Empty while still negotiating.
    -- With created_at it gives how long a negotiation took.
    closed_at    TIMESTAMPTZ,

    -- RULE: the minimum can't be above the maximum (e.g. min 95, max 90).
    CONSTRAINT min_le_max CHECK (min_price <= max_price),

    -- RULE: a negotiation can't be marked as a deal without a final price.
    -- Read it as: "either the status is not deal_reached, or final_price is set".
    CONSTRAINT deal_has_price CHECK (status <> 'deal_reached' OR final_price IS NOT NULL)
);

-- INDEX: makes "show me this user's negotiations" (optionally by status) fast,
-- e.g. the dashboard query WHERE user_id = $1 AND status = 'negotiating'.
-- Without it, Postgres would scan the whole table on every page load.
CREATE INDEX negotiations_user_idx ON negotiations (user_id, status);


-- -----------------------------------------------------------------------------
-- TABLE 3: offers  (one row = one offer that arrives in a negotiation)
-- -----------------------------------------------------------------------------
-- Saved by the backend as soon as an offer comes in, BEFORE the agent is called.
CREATE TABLE offers (
    -- The "offer_id" from Daniel's JSON, used directly as the primary key.
    -- Because a primary key must be unique, the database refuses the same offer
    -- twice: this is the duplicate protection Daniel asked for. If a request is
    -- retried, the backend returns the stored decision instead of asking again.
    id              TEXT PRIMARY KEY,

    -- Which negotiation this offer belongs to (foreign key).
    -- ON DELETE CASCADE: deleting a negotiation deletes its offers.
    negotiation_id  UUID NOT NULL REFERENCES negotiations(id) ON DELETE CASCADE,

    -- Which side MADE the offer: always the counterpart, i.e. the opposite of
    -- negotiations.user_side. Note this is NOT the "side" in Daniel's JSON,
    -- which is the agent's side (negotiations.user_side).
    side            TEXT NOT NULL CHECK (side IN ('buyer', 'seller')),

    -- Turn number in the negotiation: 1, 2, 3, ... (assigned by the backend).
    turn            INTEGER NOT NULL CHECK (turn >= 1),

    -- The offered amount ("offer_price" in the JSON) and its currency.
    -- The backend checks the currency matches negotiations.currency.
    price           NUMERIC(12,2) NOT NULL CHECK (price >= 0),
    currency        CHAR(3) NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),

    -- When the offer arrived (logging; set automatically).
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- RULE: in one negotiation, each side makes at most one offer per turn.
    -- Stops two different offer ids being saved for the same turn by mistake.
    UNIQUE (negotiation_id, turn, side)
);

-- INDEX: makes "all offers of this negotiation, in turn order" fast
-- (used to show the message thread and to build the history for the agent).
CREATE INDEX offers_negotiation_idx ON offers (negotiation_id, turn);


-- -----------------------------------------------------------------------------
-- TABLE 4: agent_decisions  (one row = the agent's answer to one offer)
-- -----------------------------------------------------------------------------
-- Saved right after Daniel's module returns. This table is also the per-turn
-- log Daniel asked for: in-JSON, out-JSON, timestamp and which rule fired.
CREATE TABLE agent_decisions (
    -- Unique id for the decision; generated automatically.
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    -- The offer this decision answers (foreign key to offers.id).
    -- UNIQUE: each offer gets at most one decision, so a retried request can
    -- never create a second, possibly different, answer to the same offer.
    -- ON DELETE CASCADE: deleting the offer deletes its decision.
    offer_id    TEXT NOT NULL UNIQUE REFERENCES offers(id) ON DELETE CASCADE,

    -- What the agent decided ("act" in the OUT JSON).
    -- v1 only accepts or rejects (agreed with Daniel). Counteroffers come
    -- later: add 'counter' to this list with one ALTER TABLE when they do.
    act         TEXT NOT NULL CHECK (act IN ('accept', 'reject')),

    -- The price for an accept ("price" in the OUT JSON).
    -- Empty for a reject.
    price       NUMERIC(12,2) CHECK (price >= 0),

    -- Short human-readable explanation, e.g. 'Offer within limits'.
    reason      TEXT,

    -- Which rule produced the decision ("rule_fired" in the OUT JSON).
    -- Fixed list agreed with Daniel, so the agent and the backend use the same
    -- names and the logs can be counted by rule:
    --   accept_within_limits     : offer is inside the user's limit
    --   reject_above_max         : buyer side, offer above max_price
    --   reject_below_min         : seller side, offer below min_price
    --   reject_expired           : the negotiation has expired
    --   reject_currency_mismatch : offer currency differs from the negotiation's
    -- A new rule means adding its name here with one ALTER TABLE.
    rule_fired  TEXT NOT NULL CHECK (rule_fired IN (
                    'accept_within_limits',
                    'reject_above_max',
                    'reject_below_min',
                    'reject_expired',
                    'reject_currency_mismatch')),

    -- The exact JSON sent to the agent and the exact JSON it returned.
    -- JSONB stores JSON in a binary form Postgres can search inside.
    -- Kept so any decision can be explained or replayed later, and as data
    -- for the research and training stages.
    in_json     JSONB NOT NULL,
    out_json    JSONB NOT NULL,

    -- When the decision was made (logging; set automatically).
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- RULE: an accept must say at what price.
    -- Read it as: "either the act is reject, or a price is given".
    CONSTRAINT price_needed CHECK (act = 'reject' OR price IS NOT NULL)
);
-- No extra index needed: UNIQUE on offer_id already creates one, so looking up
-- "the decision for this offer" is fast.


-- -----------------------------------------------------------------------------
-- BUILT-IN DOCUMENTATION
-- -----------------------------------------------------------------------------
-- COMMENT ON stores a description inside the database itself, so anyone who
-- opens the tables in the Neon console or with psql (\d+ negotiations) can
-- read what each table and key column is for, without this file.
COMMENT ON TABLE negotiations IS
    'One negotiation started by a user. Holds private limits, expiry, status and outcome.';
COMMENT ON COLUMN negotiations.min_price IS
    'Private hard limit. Never returned to the frontend or the counterpart.';
COMMENT ON COLUMN negotiations.max_price IS
    'Private hard limit. Never returned to the frontend or the counterpart.';
COMMENT ON COLUMN negotiations.expires_at IS
    'Enforced by the backend before the agent is called.';
COMMENT ON COLUMN negotiations.final_price IS
    'Agreed price; required when status = deal_reached.';

COMMENT ON TABLE offers IS
    'One incoming offer. id is the offer_id from the agent JSON, so duplicates are refused.';
COMMENT ON COLUMN offers.turn IS
    'Turn number within the negotiation, assigned by the backend, starting at 1.';

COMMENT ON TABLE agent_decisions IS
    'The agent''s answer to one offer, with the full in/out JSON for logging and replay.';
COMMENT ON COLUMN agent_decisions.rule_fired IS
    'Rule that produced the decision; one of the fixed names agreed with the agent.';

COMMIT;