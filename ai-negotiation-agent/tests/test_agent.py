"""Essential tests, using synthetic offers only."""

from datetime import datetime, timedelta, timezone
from decimal import Decimal

import pytest
from pydantic import ValidationError

import agent.orchestrator as orchestrator
from agent.schemas import NegotiationInput
from agent.strategy import decide


def make_offer(**changes):
    data = {
        "negotiation_id": "TEST-001",
        "offer_id": "OFFER-001",
        "turn": 1,
        "seller_min": "700.00",
        "buyer_max": "900.00",
        "offer_price": "850.00",
        "currency": "CAD",
        "offer_currency": "CAD",
        "expiry": datetime.now(timezone.utc) + timedelta(hours=1),
    }
    data.update(changes)
    return NegotiationInput(**data)


@pytest.mark.parametrize("price, action, reason", [
    ("850.00", "accept", "WITHIN_LIMITS"),
    ("700.00", "accept", "WITHIN_LIMITS"),
    ("900.00", "accept", "WITHIN_LIMITS"),
    ("699.99", "reject", "BELOW_MIN"),
    ("900.01", "reject", "ABOVE_MAX"),
])
def test_price_limits(price, action, reason):
    result = orchestrator.evaluate_offer(make_offer(offer_price=price))
    assert result.act == action
    assert result.reason_code == reason
    assert result.price == (Decimal(price) if action == "accept" else None)


@pytest.mark.parametrize("changes, reason", [
    ({"offer_currency": "USD"}, "CURRENCY_MISMATCH"),
    ({"expiry": datetime.now(timezone.utc) - timedelta(hours=1)}, "EXPIRED"),
    ({"seller_min": "950.00"}, "NO_OVERLAP"),
    ({"offer_price": "950.00"}, "ABOVE_MAX"),
])
def test_safety_overrides_forced_accept(monkeypatch, changes, reason):
    def always_accept(state):
        return decide(state).model_copy(update={"act": "accept", "price": state.offer_price})
    monkeypatch.setattr(orchestrator, "decide", always_accept)
    result = orchestrator.evaluate_offer(make_offer(**changes))
    assert (result.act, result.price, result.reason_code) == ("reject", None, reason)


@pytest.mark.parametrize("changes", [
    {"price": Decimal("950.00")},
    {"price": Decimal("800.00")},
    {"price": None},
    {"currency": "USD"},
    {"offer_id": "OTHER-OFFER"},
])
def test_unsafe_proposed_terms(monkeypatch, changes):
    def unsafe_strategy(state):
        return decide(state).model_copy(update=changes)
    monkeypatch.setattr(orchestrator, "decide", unsafe_strategy)
    result = orchestrator.evaluate_offer(make_offer())
    assert (result.act, result.price, result.reason_code) == ("reject", None, "UNSAFE_DECISION")


@pytest.mark.parametrize("changes", [
    {"offer_price": "0"},
    {"seller_min": "-1"},
    {"offer_price": "NaN"},
    {"offer_price": "850.001"},
    {"turn": 0},
    {"expiry": datetime(2030, 1, 1)},  # Missing timezone.
])
def test_invalid_input(changes):
    with pytest.raises(ValidationError):
        make_offer(**changes)


def test_missing_input():
    with pytest.raises(ValidationError):
        NegotiationInput(offer_price="850.00")


def test_strategy_can_reject(monkeypatch):
    def cautious_strategy(state):
        return decide(state).model_copy(update={"act": "reject", "price": None})
    monkeypatch.setattr(orchestrator, "decide", cautious_strategy)
    result = orchestrator.evaluate_offer(make_offer())
    assert (result.act, result.price, result.reason_code) == ("reject", None, "STRATEGY_REJECT")
