"""Run this file in PyCharm. Change the prices to try different offers."""

from datetime import datetime, timedelta, timezone
from decimal import Decimal

from agent.orchestrator import evaluate_offer
from agent.schemas import NegotiationInput


def main():
    # Synthetic example only. Both parties' limits are visible for this first version.
    offer = NegotiationInput(
        negotiation_id="DEMO-001",
        offer_id="OFFER-001",
        turn=1,
        seller_min=Decimal("700.00"),
        buyer_max=Decimal("900.00"),
        offer_price=Decimal("850.00"),
        currency="CAD",
        offer_currency="CAD",
        expiry=datetime.now(timezone.utc) + timedelta(hours=1),
    )

    decision = evaluate_offer(offer)
    print(decision.model_dump_json(indent=2))


if __name__ == "__main__":
    main()
