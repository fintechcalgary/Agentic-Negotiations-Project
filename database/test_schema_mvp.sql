-- Smoke tests for schema_mvp.sql. Run on a scratch database, never on production.
-- Expected: one deal at 82.00, then 10 numbered ERRORs, then an open negotiation
-- after a reject, then 0 rows left.
\set ON_ERROR_STOP 0
\set QUIET 1

INSERT INTO users (name, email) VALUES ('Test User', 'test@example.com');

-- Happy path: a buyer negotiation, one seller offer, the agent accepts it.
INSERT INTO negotiations (id, user_id, user_side, min_price, max_price, currency, expires_at)
VALUES ('11111111-1111-1111-1111-111111111111', 1, 'buyer', 60, 90, 'CAD', now() + interval '7 days');
INSERT INTO offers (id, negotiation_id, side, turn, price, currency)
VALUES ('o_1', '11111111-1111-1111-1111-111111111111', 'seller', 1, 82, 'CAD');
INSERT INTO agent_decisions (offer_id, act, price, reason, rule_fired, in_json, out_json)
VALUES ('o_1', 'accept', 82, 'Offer within limits', 'accept_within_limits',
        '{"offer_price": 82}', '{"act": "accept", "price": 82}');
UPDATE negotiations SET status = 'deal_reached', final_price = 82, closed_at = now()
WHERE id = '11111111-1111-1111-1111-111111111111';
\echo '--- happy path (expect deal_reached at 82.00):'
SELECT status, final_price FROM negotiations;

\echo '--- each test below should print an ERROR:'
\echo '1) min above max'
INSERT INTO negotiations (user_id, user_side, min_price, max_price, currency, expires_at)
VALUES (1, 'buyer', 95, 90, 'CAD', now());
\echo '2) duplicate offer id'
INSERT INTO offers (id, negotiation_id, side, turn, price, currency)
VALUES ('o_1', '11111111-1111-1111-1111-111111111111', 'seller', 2, 80, 'CAD');
\echo '3) second decision for the same offer'
INSERT INTO agent_decisions (offer_id, act, rule_fired, in_json, out_json)
VALUES ('o_1', 'reject', 'reject_above_max', '{}', '{}');
\echo '4) accept without a price'
INSERT INTO offers (id, negotiation_id, side, turn, price, currency)
VALUES ('o_2', '11111111-1111-1111-1111-111111111111', 'seller', 2, 80, 'CAD');
INSERT INTO agent_decisions (offer_id, act, rule_fired, in_json, out_json)
VALUES ('o_2', 'accept', 'accept_within_limits', '{}', '{}');
\echo '5) deal without a final price'
UPDATE negotiations SET final_price = NULL;
\echo '6) unknown status'
UPDATE negotiations SET status = 'maybe';
\echo '7) lowercase currency code'
UPDATE negotiations SET currency = 'cad';
\echo '8) negative offer price'
INSERT INTO offers (id, negotiation_id, side, turn, price, currency)
VALUES ('o_3', '11111111-1111-1111-1111-111111111111', 'seller', 3, -5, 'CAD');
\echo '9) counter is not allowed in v1'
INSERT INTO agent_decisions (offer_id, act, price, rule_fired, in_json, out_json)
VALUES ('o_2', 'counter', 85, 'accept_within_limits', '{}', '{}');
\echo '10) rule_fired name not on the agreed list'
INSERT INTO agent_decisions (offer_id, act, rule_fired, in_json, out_json)
VALUES ('o_2', 'reject', 'too_expensive', '{}', '{}');

\echo '--- a reject is saved and the negotiation stays open (expect reject_below_min, negotiating):'
INSERT INTO negotiations (id, user_id, user_side, min_price, max_price, currency, expires_at)
VALUES ('22222222-2222-2222-2222-222222222222', 1, 'seller', 60, 90, 'CAD', now() + interval '7 days');
INSERT INTO offers (id, negotiation_id, side, turn, price, currency)
VALUES ('o_4', '22222222-2222-2222-2222-222222222222', 'buyer', 1, 50, 'CAD');
INSERT INTO agent_decisions (offer_id, act, reason, rule_fired, in_json, out_json)
VALUES ('o_4', 'reject', 'Offer below minimum', 'reject_below_min', '{"side": "seller"}', '{"act": "reject"}');
SELECT d.rule_fired, n.status FROM agent_decisions d
JOIN offers o ON o.id = d.offer_id JOIN negotiations n ON n.id = o.negotiation_id
WHERE o.id = 'o_4';
DELETE FROM negotiations WHERE id = '22222222-2222-2222-2222-222222222222';

\echo '--- deleting the negotiation removes its offers and decisions (expect 0 and 0):'
DELETE FROM negotiations WHERE id = '11111111-1111-1111-1111-111111111111';
SELECT (SELECT count(*) FROM offers) AS offers_left, (SELECT count(*) FROM agent_decisions) AS decisions_left;