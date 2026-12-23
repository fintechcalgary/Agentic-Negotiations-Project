"""The information the agent receives and the decision it returns."""

from decimal import Decimal
from typing import Literal

from pydantic import AwareDatetime, BaseModel, ConfigDict, Field


class NegotiationInput(BaseModel):
    model_config = ConfigDict(extra="forbid", frozen=True)

    negotiation_id: str = Field(min_length=1)
    offer_id: str = Field(min_length=1)
    turn: int = Field(ge=1, strict=True)
    seller_min: Decimal = Field(gt=0, decimal_places=2, allow_inf_nan=False)
    buyer_max: Decimal = Field(gt=0, decimal_places=2, allow_inf_nan=False)
    offer_price: Decimal = Field(gt=0, decimal_places=2, allow_inf_nan=False)
    currency: str = Field(pattern=r"^[A-Z]{3}$")
    offer_currency: str = Field(pattern=r"^[A-Z]{3}$")
    expiry: AwareDatetime


class NegotiationDecision(BaseModel):
    negotiation_id: str
    offer_id: str
    turn: int
    act: Literal["accept", "reject"]
    price: Decimal | None
    currency: str
    reason_code: str
