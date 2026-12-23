"""Check the offer and the strategy's proposed decision independently."""

from datetime import datetime, timezone

from .schemas import NegotiationDecision, NegotiationInput


def check_limits(state: NegotiationInput, proposed: NegotiationDecision) -> str:
    if state.currency != state.offer_currency:
        return "CURRENCY_MISMATCH"
    if datetime.now(timezone.utc) >= state.expiry:
        return "EXPIRED"
    if state.seller_min > state.buyer_max:
        return "NO_OVERLAP"
    if state.offer_price < state.seller_min:
        return "BELOW_MIN"
    if state.offer_price > state.buyer_max:
        return "ABOVE_MAX"

    # The strategy cannot accept a different offer, price, or currency.
    if (
        proposed.negotiation_id != state.negotiation_id
        or proposed.offer_id != state.offer_id
        or proposed.turn != state.turn
        or proposed.currency != state.offer_currency
    ):
        return "UNSAFE_DECISION"
    if proposed.act == "reject":
        return "STRATEGY_REJECT"
    if proposed.price != state.offer_price:
        return "UNSAFE_DECISION"

    return "WITHIN_LIMITS"
