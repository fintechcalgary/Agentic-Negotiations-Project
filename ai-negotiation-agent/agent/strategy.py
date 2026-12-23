"""Our first strategy: accept an offer when its price is within both limits."""

from .schemas import NegotiationDecision, NegotiationInput


def decide(state: NegotiationInput) -> NegotiationDecision:
    within_limits = state.seller_min <= state.offer_price <= state.buyer_max

    return NegotiationDecision(
        negotiation_id=state.negotiation_id,
        offer_id=state.offer_id,
        turn=state.turn,
        act="accept" if within_limits else "reject",
        price=state.offer_price if within_limits else None,
        currency=state.offer_currency,
        reason_code="WITHIN_LIMITS" if within_limits else "STRATEGY_REJECT",
    )
