"""Connect the strategy and safety check."""

from .guardrails import check_limits
from .schemas import NegotiationDecision, NegotiationInput
from .strategy import decide


def evaluate_offer(state: NegotiationInput) -> NegotiationDecision:
    proposed = decide(state)
    reason = check_limits(state, proposed)
    accepted = reason == "WITHIN_LIMITS"

    return NegotiationDecision(
        negotiation_id=state.negotiation_id,
        offer_id=state.offer_id,
        turn=state.turn,
        act="accept" if accepted else "reject",
        price=state.offer_price if accepted else None,
        currency=state.offer_currency,
        reason_code=reason,
    )
