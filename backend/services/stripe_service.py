import os
import stripe
from typing import Any

stripe.api_key = os.getenv("STRIPE_SECRET_KEY")


def create_checkout_session(
    line_items: list[dict],
    pending_checkout_id: str,
    success_url: str,
    cancel_url: str,
) -> Any:
    """
    Create a Stripe Checkout session for the given line items.

    Only the pending_checkouts row ID goes into metadata. The webhook uses it
    to load the cart, with the prices that were fixed at checkout.

    success_url must contain {CHECKOUT_SESSION_ID} — Stripe substitutes the
    real session ID before redirecting, which the confirmation page uses to poll.
    """
    session = stripe.checkout.Session.create(
        # Card only. API versions from 2026-09-30 reject the older
        # payment_method_types parameter.
        allowed_payment_method_types=["card"],
        line_items=line_items,
        mode="payment",
        success_url=success_url,
        cancel_url=cancel_url,
        metadata={"pending_checkout_id": pending_checkout_id},
    )
    return session
