# Negotiation agent — first prototype

Start with `demo.py`. It contains one synthetic offer you can change and run.
The agent accepts when the offer is between the seller's minimum and the buyer's
maximum, including the endpoints. A separate safety check can reject the decision
if the offer has expired, the currencies differ, or the proposed terms are unsafe.

## Run

Open `\ai-negotiation-agent`.
Use the existing interpreter: `.venv\Scripts\python.exe`.
Right-click `demo.py` and choose **Run**.
Alternatively, run from the terminal

Try changing `offer_price` from `850.00` to `950.00` and run again.
It should change from accept to reject. Use Decimal strings for money.

## What each file does

- `demo.py`: one example to edit and run.
- `agent/schemas.py`: input and decision models.
- `agent/strategy.py`: the decision rule. Start here when improving the strategy.
- `agent/guardrails.py`: independently checks the proposed decision.
- `agent/orchestrator.py`: connects the strategy and check.
- `agent/__init__.py`: marks the agent folder as a Python package.
- `tests/test_agent.py`: essential tests.
- `requirements.txt`: Pydantic v2 and pytest.
- `.gitignore`: keeps local environment and IDE files out of Git.

To run tests, right-click the tests folder and run pytest, or use terminal:

```powershell
.\.venv\Scripts\python.exe -m pytest -q
```

## Assumptions for now

This is a deterministic starting point for the future AI agent. No AI model, server,
database, or live negotiation is connected. Inputs use positive Decimal amounts,
three-letter uppercase currency codes (no currency conversion), and timezone-aware
expiry. Invalid inputs raise a validation error. Expiry includes the exact deadline.

For this first version, we assume the agent sees both buyer maximum and seller
minimum. The team must agree on private-limit visibility and the final input/output
schema before integration. Duplicate offers and negotiation state are backend
responsibilities; repeated calls are evaluated again.

Use synthetic data only and stay within the approved tools and storage.
Live negotiation use needs separate approval.
