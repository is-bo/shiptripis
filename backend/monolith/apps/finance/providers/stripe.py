"""Stripe adapter, written against Stripe's own HTTP contract.

There is no `stripe` SDK in this project's dependency set, so this adapter
speaks the documented REST API directly: form-encoded requests to
`https://api.stripe.com/v1`, an `Idempotency-Key` header on every mutation, and
manual `Stripe-Signature` verification exactly as Stripe documents it for
integrations that do not use an official library
(https://docs.stripe.com/webhooks#verify-manually):

1. split the header on ``,`` then ``=`` to recover ``t`` and every ``v1``
2. build ``signed_payload = f"{t}.{raw_body}"``
3. HMAC-SHA256 it with the endpoint's ``whsec_`` signing secret
4. compare in constant time, and reject a timestamp outside the tolerance

Only the ``v1`` scheme is honoured; ``v0`` is a test-only scheme and accepting
it would be a downgrade. Several ``v1`` signatures may be present while a
secret is being rolled, so any one match is sufficient.

Nothing in this module decides an amount, and nothing here writes to a model.
"""

from __future__ import annotations

import hashlib
import hmac
import logging
import time
from datetime import UTC, datetime
from urllib.parse import urlencode

import requests
from django.conf import settings

from .base import (
    CHECKOUT_CLOSED,
    CHECKOUT_COLLECTED,
    MODE_LIVE,
    MODE_NOT_CONFIGURED,
    MODE_TEST,
    MODE_UNKNOWN,
    AttemptSnapshot,
    CardPageSession,
    CheckoutRequest,
    CheckoutResult,
    ProviderCheckoutRejected,
    ProviderError,
    ProviderEvent,
    ProviderNotConfigured,
    ProviderSignatureError,
    ProviderUnavailable,
    RefundRequest,
    RefundResult,
)
from .http import log_provider_timing, provider_session, provider_timeout

logger = logging.getLogger(__name__)

#: Stripe rejects a request body larger than this long before we would; the cap
#: exists so a hostile webhook cannot make us hash an unbounded buffer.
MAX_WEBHOOK_BYTES = 512 * 1024

#: Stripe's own libraries default to five minutes.
DEFAULT_SIGNATURE_TOLERANCE_SECONDS = 300


#: A SHA-256 hex digest and nothing else.
_HEX_DIGITS = frozenset("0123456789abcdefABCDEF")


def _is_hex_signature(value: str) -> bool:
    return bool(value) and len(value) <= 128 and all(c in _HEX_DIGITS for c in value)


def _stripe_signature_payload(raw_body: bytes, timestamp: str) -> bytes:
    return timestamp.encode("utf-8") + b"." + raw_body


def verify_stripe_signature(
    *,
    raw_body: bytes,
    signature_header: str,
    secret: str,
    tolerance_seconds: int = DEFAULT_SIGNATURE_TOLERANCE_SECONDS,
    now: int | None = None,
) -> None:
    """Verify a `Stripe-Signature` header or raise `ProviderSignatureError`.

    Exposed separately from the gateway so tests can attack the verifier
    directly with tampered bodies, stale timestamps and downgraded schemes.
    """

    if not secret:
        raise ProviderNotConfigured("Stripe webhook secret is not configured.")
    if not signature_header:
        raise ProviderSignatureError("Missing Stripe-Signature header.")
    if len(raw_body) > MAX_WEBHOOK_BYTES:
        raise ProviderSignatureError("Webhook body exceeds the accepted size.")

    timestamp = ""
    candidates: list[str] = []
    for element in signature_header.split(","):
        prefix, _, value = element.strip().partition("=")
        if prefix == "t":
            timestamp = value
        elif prefix == "v1":
            # Only the v1 scheme is honoured. v0 is a test scheme and
            # accepting it would be a downgrade attack.
            #
            # A signature Stripe could have produced is lowercase hex.
            # Discarding anything else here is not cosmetic:
            # `hmac.compare_digest` raises TypeError on a non-ASCII string, so
            # an unauthenticated caller could otherwise turn a one-line header
            # into a 500 — and a 5xx makes a real provider retry forever.
            if _is_hex_signature(value):
                candidates.append(value)
    if not timestamp or not candidates:
        raise ProviderSignatureError("Malformed Stripe-Signature header.")

    try:
        signed_at = int(timestamp)
    except ValueError as exc:
        raise ProviderSignatureError("Stripe-Signature timestamp is not an integer.") from exc

    expected = hmac.new(
        secret.encode("utf-8"),
        _stripe_signature_payload(raw_body, timestamp),
        hashlib.sha256,
    ).hexdigest()
    if not any(hmac.compare_digest(expected, candidate) for candidate in candidates):
        raise ProviderSignatureError("No Stripe signature matched the payload.")

    # Signature first, replay window second: the timestamp is only meaningful
    # once we know it was signed by the endpoint secret.
    if tolerance_seconds > 0:
        current = int(time.time()) if now is None else now
        if abs(current - signed_at) > tolerance_seconds:
            raise ProviderSignatureError("Stripe-Signature timestamp is outside tolerance.")


def card_charge(body: dict) -> dict:
    """What the card was charged or repaid, when it was not our currency."""

    details = body.get("presentment_details")
    if not isinstance(details, dict):
        return {}
    amount = details.get("presentment_amount")
    currency = str(details.get("presentment_currency") or "").upper()
    if (
        not isinstance(amount, int)
        or isinstance(amount, bool)
        or amount <= 0
        or len(currency) != 3
        or currency == str(body.get("currency") or "").upper()
    ):
        return {}
    return {"charged_minor": amount, "charged_currency": currency}


def _refund_result(body: dict) -> RefundResult:
    """One Stripe refund object as the domain's RefundResult."""

    payment_intent = body.get("payment_intent") or ""
    if isinstance(payment_intent, dict):
        payment_intent = payment_intent.get("id", "")
    metadata = body.get("metadata")
    metadata_key = (
        str(metadata.get("shiptrip_refund") or "") if isinstance(metadata, dict) else ""
    )
    status = str(body.get("status") or "")
    amount = body.get("amount")
    return RefundResult(
        provider_refund_id=str(body.get("id") or ""),
        # `pending` is a real Stripe state for some methods; only `succeeded`
        # is treated as money returned.
        succeeded=status == "succeeded",
        status=status,
        amount_minor=(
            int(amount)
            if isinstance(amount, int) and not isinstance(amount, bool)
            else None
        ),
        currency=str(body.get("currency") or "").upper(),
        payment_intent=str(payment_intent or ""),
        metadata_key=metadata_key,
        raw=_scrub(body),
        **card_charge(body),
    )


#: Stripe serves FX Quotes only under a preview version.
FX_QUOTES_API_VERSION = "2026-09-30.preview"


class StripeGateway:
    """EUR-native customer checkout, refunds, and payout-capability lookup."""

    name = "stripe"
    supports_guest_payment = True
    payment_currency = "EUR"

    def __init__(
        self,
        *,
        secret_key: str | None = None,
        webhook_secret: str | None = None,
        publishable_key: str | None = None,
        api_base: str | None = None,
        api_version: str | None = None,
        timeout_seconds: int | None = None,
        session: requests.Session | None = None,
    ):
        self.secret_key = (
            secret_key
            if secret_key is not None
            else getattr(settings, "STRIPE_SECRET_KEY", "")
        )
        self.webhook_secret = (
            webhook_secret
            if webhook_secret is not None
            else getattr(settings, "STRIPE_WEBHOOK_SECRET", "")
        )
        self.publishable_key = (
            publishable_key
            if publishable_key is not None
            else getattr(settings, "STRIPE_PUBLISHABLE_KEY", "")
        )
        self.api_base = (
            api_base
            if api_base is not None
            else getattr(settings, "STRIPE_API_BASE", "https://api.stripe.com")
        ).rstrip("/")
        self.api_version = (
            api_version
            if api_version is not None
            else getattr(settings, "STRIPE_API_VERSION", "")
        )
        self.timeout = provider_timeout(timeout_seconds)
        self._session = session if session is not None else provider_session("stripe")

    # -- configuration ----------------------------------------------------

    def is_configured(self) -> bool:
        return bool(self.secret_key and self.webhook_secret)

    def credential_mode(self) -> str:
        """Whether the configured key points at Stripe test or live money.

        Read from the key's documented prefix only. Nothing here logs, returns
        or compares the key itself, so an operator (and this deployment's own
        health endpoint) can confirm which rail is armed without a secret ever
        leaving the settings object.
        """

        key = self.secret_key
        if not key:
            return MODE_NOT_CONFIGURED
        # Restricted keys carry the same test/live segment as secret keys.
        if key.startswith(("sk_test_", "rk_test_")):
            return MODE_TEST
        if key.startswith(("sk_live_", "rk_live_")):
            return MODE_LIVE
        return MODE_UNKNOWN

    def configuration_problem(self) -> str:
        """Why this Stripe configuration must not take a new checkout.

        Symmetric with Chargily on purpose. A key whose prefix this code does
        not recognise cannot be reported as test, and "we could not tell whether
        this is real money" is not a state to open a checkout in.
        """

        if not self.secret_key:
            return ""  # Not configured at all — a different, earlier answer.
        mode = self.credential_mode()
        if mode == MODE_UNKNOWN:
            return "stripe_credential_unidentified"
        from ..mode_safety import require_provider_mode
        from .base import ProviderConfigurationInvalid

        try:
            require_provider_mode(mode)
        except ProviderConfigurationInvalid:
            return "payment_environment_mismatch"
        if not self.publishable_key:
            return "stripe_publishable_key_missing"
        if not self.publishable_key.startswith(f"pk_{mode}_"):
            return "stripe_publishable_key_mismatch"
        return ""

    def _require_configured(self) -> None:
        from ..mode_safety import require_provider_mode

        require_provider_mode(self.credential_mode())
        if not self.secret_key:
            raise ProviderNotConfigured("STRIPE_SECRET_KEY is not configured.")
        if not self.webhook_secret:
            raise ProviderNotConfigured("STRIPE_WEBHOOK_SECRET is not configured.")

    # -- transport --------------------------------------------------------

    def _request(
        self,
        method: str,
        path: str,
        *,
        operation: str = "request",
        data: dict | None = None,
        idempotency_key: str = "",
        api_version: str = "",
    ) -> dict:
        self._require_configured()
        headers = {
            "Authorization": f"Bearer {self.secret_key}",
            "Content-Type": "application/x-www-form-urlencoded",
        }
        if api_version or self.api_version:
            headers["Stripe-Version"] = api_version or self.api_version
        if idempotency_key:
            headers["Idempotency-Key"] = idempotency_key
        url = f"{self.api_base}{path}"
        started = time.monotonic()
        outcome = "internal_error"
        try:
            try:
                response = self._session.request(
                    method,
                    url,
                    headers=headers,
                    data=urlencode(data or {}, doseq=True),
                    timeout=self.timeout,
                )
            except requests.RequestException as exc:
                outcome = "transport_error"
                # Never log the body, URL, identifiers or key.
                logger.warning("stripe transport failure operation=%s", operation)
                raise ProviderUnavailable(
                    f"Stripe request failed: {type(exc).__name__}"
                ) from exc

            try:
                body = response.json()
            except ValueError as exc:
                outcome = "invalid_response"
                raise ProviderUnavailable("Stripe returned a non-JSON response.") from exc
            if not isinstance(body, dict):
                outcome = "invalid_response"
                raise ProviderUnavailable("Stripe returned a non-object response.")

            if response.status_code >= 500:
                outcome = "provider_unavailable"
                raise ProviderUnavailable(
                    f"Stripe returned {response.status_code}.",
                    provider_code=str(response.status_code),
                )
            if response.status_code == 429:
                outcome = "rate_limited"
                raise ProviderUnavailable(
                    "Stripe rate limited the request.", provider_code="429"
                )
            raw_error = body.get("error")
            error = raw_error if isinstance(raw_error, dict) else {}
            if (
                response.status_code == 409
                or error.get("code") == "idempotency_key_in_use"
            ):
                # Another request with the same idempotency key is still being
                # processed. Stripe saves no answer for this one, so the same
                # request succeeds once that one finishes: retry, never a
                # refusal (G1).
                outcome = "conflict"
                raise ProviderUnavailable(
                    "Stripe is still processing a request with this key.",
                    provider_code="idempotency_key_in_use",
                )
            if response.status_code in (401, 403):
                outcome = "auth_rejected"
                logger.error(
                    "stripe auth rejected status=%s credential_mode=%s",
                    response.status_code,
                    self.credential_mode(),
                )
                raise ProviderNotConfigured(
                    "Stripe rejected this deployment's API credentials.",
                    provider_code=str(response.status_code),
                )
            if response.status_code >= 400:
                if not isinstance(raw_error, dict):
                    outcome = "invalid_response"
                    raise ProviderUnavailable(
                        "Stripe returned an unreadable error response.",
                        provider_code=str(response.status_code),
                    )
                outcome = "rejected"
                raise ProviderCheckoutRejected(
                    error.get("message", "Stripe rejected the request."),
                    provider_code=error.get("code", str(response.status_code)),
                )
            outcome = "success"
            return body
        finally:
            log_provider_timing(
                provider="stripe",
                operation=operation,
                started=started,
                outcome=outcome,
            )

    # -- exchange rates ---------------------------------------------------

    def euro_rates(self, currencies: list[str]) -> dict[str, dict]:
        """Stripe's current rates, in euros per unit of each currency.

        `lock_duration=none` reserves nothing and costs nothing.
        """

        body = self._request(
            "POST",
            "/v1/fx_quotes",
            data={
                "to_currency": "eur",
                "from_currencies[]": [code.lower() for code in currencies],
                "lock_duration": "none",
            },
            operation="fx_quote",
            api_version=FX_QUOTES_API_VERSION,
        )
        rates = body.get("rates")
        if not isinstance(rates, dict):
            raise ProviderError("Stripe did not return any exchange rate.")
        return {
            code: rates[code.lower()] for code in currencies if code.lower() in rates
        }

    # -- checkout ---------------------------------------------------------

    def create_checkout(self, request: CheckoutRequest) -> CheckoutResult:
        """Open a Checkout Session that Wassla's own card page shows."""

        if request.currency.upper() != "EUR":
            raise ProviderError(
                "Stripe checkout in this deployment is EUR-native only.",
                provider_code="unsupported_currency",
            )
        if not self.publishable_key:
            raise ProviderNotConfigured("STRIPE_PUBLISHABLE_KEY is not configured.")
        if not request.card_page_url:
            raise ProviderError("Stripe checkout requires a card page URL.")
        data = {
            "mode": "payment",
            "ui_mode": "elements",
            # Only a bank that takes the payer away sends them back here. The card
            # page then reads the session again: paid, or still to pay.
            "return_url": request.card_page_url,
            # Cards, with Google Pay and Apple Pay. Nothing else is offered.
            "payment_method_types[0]": "card",
            "client_reference_id": request.reference,
            "line_items[0][quantity]": 1,
            "line_items[0][price_data][currency]": request.currency.lower(),
            "line_items[0][price_data][unit_amount]": request.amount_minor,
            "line_items[0][price_data][product_data][name]": request.description,
            "payment_intent_data[description]": request.description,
            # Adaptive Pricing: Stripe shows the payer the total in their own
            # currency, converts it and bills them its fee, and settles the euro
            # amount above. Said on every session, because it is also a Dashboard
            # setting, and Stripe offers dinars to a payer in Algeria, where
            # Wassla charges euros (`local_currency`).
            "adaptive_pricing[enabled]": "true" if request.local_currency else "false",
        }
        if request.customer_email:
            data["customer_email"] = request.customer_email
        for key, value in request.metadata.items():
            data[f"metadata[{key}]"] = value
            data[f"payment_intent_data[metadata][{key}]"] = value

        body = self._request(
            "POST",
            "/v1/checkout/sessions",
            data=data,
            idempotency_key=request.idempotency_key,
            operation="checkout_create",
        )
        session_id = body.get("id", "")
        if not session_id:
            raise ProviderUnavailable("Stripe did not return a usable checkout session.")
        expires_at = body.get("expires_at")
        return CheckoutResult(
            provider_session_id=session_id,
            checkout_url=request.card_page_url,
            provider_status=body.get("status", "open"),
            # A session stops collecting at its own `expires_at` (a day by
            # default), whatever our attempt's lifetime says (G1).
            expires_at=(
                datetime.fromtimestamp(expires_at, tz=UTC)
                if isinstance(expires_at, int) and not isinstance(expires_at, bool)
                else None
            ),
            raw=_scrub(body),
        )

    def card_page_session(self, provider_session_id: str) -> CardPageSession:
        """The session as it is now, with the secret that lets its payer pay it."""

        if not provider_session_id:
            raise ProviderError("No Stripe session to load.")
        body = self._request(
            "GET",
            f"/v1/checkout/sessions/{provider_session_id}",
            operation="checkout_card_page",
        )
        session = CardPageSession(
            status=str(body.get("status") or ""),
            client_secret=str(body.get("client_secret") or ""),
        )
        if not session.status or (session.status == "open" and not session.client_secret):
            raise ProviderError("Stripe did not return a usable checkout session.")
        return session

    def close_checkout(self, *, provider_session_id: str) -> str:
        """Expire an open Checkout Session, or learn how it ended instead.

        Stripe expires only an `open` session, and atomically: a payer cannot
        complete it afterwards. Any other refusal is answered by reading the
        session, so an already expired or completed one is reported as such.
        """

        if not provider_session_id:
            raise ProviderError("No Stripe session to close.")
        path = f"/v1/checkout/sessions/{provider_session_id}"
        try:
            body = self._request("POST", f"{path}/expire", operation="checkout_expire")
        except ProviderUnavailable:
            raise
        except ProviderError:
            body = self._request("GET", path, operation="checkout_fetch")
            closed_here = False
        else:
            closed_here = True
        status = body.get("status", "")
        if status == "expired":
            return CHECKOUT_CLOSED if closed_here else "expired"
        if status == "complete":
            return CHECKOUT_COLLECTED
        raise ProviderError(
            "Stripe did not confirm the session closed.", provider_code="session_open"
        )

    def fetch_attempt(
        self, *, provider_session_id: str, provider_payment_id: str
    ) -> AttemptSnapshot:
        """Poll the provider for the true state of an attempt.

        The reconciliation safety net for a webhook that never arrived. A
        redirect never reaches this code path; only the provider's own answer
        does.
        """

        if not provider_session_id:
            raise ProviderError("No Stripe session to reconcile.")
        # The payment intent comes inline: a completed session that is still
        # unpaid is either a delayed payment settling or one that failed, and
        # only the intent tells the two apart (G1).
        body = self._request(
            "GET",
            f"/v1/checkout/sessions/{provider_session_id}?expand%5B%5D=payment_intent",
            operation="checkout_fetch",
        )
        payment_status = body.get("payment_status", "")
        session_status = body.get("status", "")
        payment_intent = body.get("payment_intent") or ""
        intent_status = ""
        if isinstance(payment_intent, dict):
            intent_status = str(payment_intent.get("status") or "")
            payment_intent = payment_intent.get("id", "")
        if payment_status == "paid":
            outcome = "succeeded"
        elif session_status == "expired":
            outcome = "expired"
        elif session_status == "complete" and payment_status == "unpaid":
            # A failed delayed payment sends its intent back to
            # `requires_payment_method`, and a completed session offers no
            # second try, so that payment is over.
            outcome = (
                "failed"
                if intent_status in _FAILED_INTENT_STATUSES
                else "processing"
            )
        elif session_status == "complete":
            outcome = "failed"
        else:
            outcome = "ignored"
        return AttemptSnapshot(
            outcome=outcome,
            provider_payment_id=payment_intent or provider_payment_id,
            amount_minor=body.get("amount_total"),
            currency=(body.get("currency") or "").upper(),
            raw=_scrub(body),
            **card_charge(body),
        )

    # -- refunds ----------------------------------------------------------

    def refund(self, request: RefundRequest) -> RefundResult:
        if not request.provider_payment_id:
            raise ProviderError("A Stripe refund needs the PaymentIntent id.")
        body = self._request(
            "POST",
            "/v1/refunds",
            data={
                "payment_intent": request.provider_payment_id,
                "amount": request.amount_minor,
                # Stored on the refund itself, so a create whose answer was
                # lost can be found again after Stripe forgets the key.
                "metadata[shiptrip_refund]": request.idempotency_key,
                "metadata[shiptrip_reason]": request.reason[:64],
            },
            idempotency_key=request.idempotency_key,
            operation="refund_create",
        )
        result = _refund_result(body)
        if not result.provider_refund_id:
            raise ProviderUnavailable("Stripe did not return a refund id.")
        return result

    def retrieve_refund(self, provider_refund_id: str) -> RefundResult:
        """Read one refund's current state. Never creates anything."""

        if not provider_refund_id:
            raise ProviderError("A Stripe refund id is required.")
        body = self._request(
            "GET", f"/v1/refunds/{provider_refund_id}", operation="refund_fetch"
        )
        result = _refund_result(body)
        if not result.provider_refund_id:
            raise ProviderError("Stripe did not return the refund.")
        return result

    def find_refund(
        self, *, provider_payment_id: str, idempotency_key: str
    ) -> RefundResult | None:
        """Find the refund this key created, or None if Stripe made none.

        A create request whose answer was lost leaves no stored id, and
        Stripe forgets the key after about a day. The refund itself still
        carries the key in its metadata, so the list by PaymentIntent is the
        one place that answers "did my create land?" beyond that window.
        """

        if not provider_payment_id or not idempotency_key:
            raise ProviderError("A Stripe refund search needs the PaymentIntent id.")
        body = self._request(
            "GET",
            f"/v1/refunds?payment_intent={provider_payment_id}&limit=100",
            operation="refund_find",
        )
        entries = body.get("data")
        if not isinstance(entries, list):
            raise ProviderError("Stripe returned a malformed refund list.")
        matches: list[RefundResult] = []
        for entry in entries:
            if not isinstance(entry, dict):
                continue
            result = _refund_result(entry)
            if result.metadata_key == idempotency_key:
                matches.append(result)
        if not matches:
            return None
        if len(matches) > 1:
            raise ProviderError(
                "Stripe reports more than one refund for this key.",
                provider_code="duplicate_refund",
            )
        return matches[0]

    # -- webhooks ---------------------------------------------------------

    def parse_webhook(self, *, raw_body: bytes, headers: dict[str, str]) -> ProviderEvent:
        verify_stripe_signature(
            raw_body=raw_body,
            signature_header=headers.get("stripe-signature", ""),
            secret=self.webhook_secret,
            tolerance_seconds=getattr(
                settings,
                "STRIPE_WEBHOOK_TOLERANCE_SECONDS",
                DEFAULT_SIGNATURE_TOLERANCE_SECONDS,
            ),
        )
        import json

        try:
            event = json.loads(raw_body.decode("utf-8"))
        except (UnicodeDecodeError, ValueError) as exc:
            raise ProviderSignatureError("Stripe webhook body is not valid JSON.") from exc
        if not isinstance(event, dict):
            raise ProviderSignatureError("Stripe webhook body is not an object.")

        event_id = str(event.get("id") or "")
        event_type = str(event.get("type") or "")
        if not event_id:
            raise ProviderSignatureError("Stripe webhook carries no event id.")

        obj = ((event.get("data") or {}).get("object") or {})
        if not isinstance(obj, dict):
            obj = {}

        outcome = "ignored"
        if event_type in {
            "checkout.session.completed",
            "checkout.session.async_payment_succeeded",
        }:
            payment_status = obj.get("payment_status")
            if payment_status == "paid":
                outcome = "succeeded"
            elif payment_status == "unpaid":
                # A delayed method (SEPA debit, bank transfer): the session
                # completed but the money has not settled. Stripe follows with
                # `async_payment_succeeded` or `async_payment_failed`. Reporting
                # this as `processing` keeps the attempt open and truthful
                # rather than pretending nothing happened.
                outcome = "processing"
        elif event_type == "checkout.session.expired":
            outcome = "expired"
        elif event_type == "checkout.session.async_payment_failed":
            outcome = "failed"
        # A declined card (`payment_intent.payment_failed`) ends nothing: the
        # payer may try again in the same session, which only its own
        # session's events end (G1).

        payment_intent = obj.get("payment_intent") or obj.get("id") or ""
        if isinstance(payment_intent, dict):
            payment_intent = payment_intent.get("id", "")
        session_id = obj.get("id", "") if str(obj.get("object", "")) == "checkout.session" else ""
        customer_details = obj.get("customer_details") or {}
        guest_email = ""
        if isinstance(customer_details, dict):
            guest_email = str(customer_details.get("email") or "")

        return ProviderEvent(
            provider=self.name,
            event_id=event_id,
            event_type=event_type,
            outcome=outcome,
            # Captured, never acted on here. A Connect event carries this and a
            # platform event does not, so the receiving view can tell the two
            # apart before any reconciliation runs.
            provider_account_id=str(event.get("account") or ""),
            provider_session_id=str(session_id or ""),
            provider_payment_id=str(payment_intent or ""),
            reference=str(obj.get("client_reference_id") or ""),
            amount_minor=obj.get("amount_total"),
            currency=str(obj.get("currency") or "").upper(),
            guest_email=guest_email,
            failure_code=str(
                ((obj.get("last_payment_error") or {}) or {}).get("code") or ""
            ),
            payload=_scrub(event),
            **card_charge(obj),
        )


#: Keys that must never be persisted from a provider payload.
#: A payment intent in one of these states will not settle the session it
#: belongs to.
_FAILED_INTENT_STATUSES = frozenset({"requires_payment_method", "canceled"})


_SENSITIVE_KEYS = frozenset(
    {
        "client_secret",
        "secret",
        "card",
        "payment_method_details",
        "source",
        "customer_details",
        "billing_details",
        "shipping_details",
        "receipt_email",
        "customer_email",
        "email",
        "phone",
        "address",
        "name",
        "url",
    }
)


def _scrub(value: object, *, depth: int = 0) -> dict:
    """Drop PII and secret-bearing keys before a payload is persisted."""

    if depth > 6 or not isinstance(value, dict):
        return {}
    cleaned: dict = {}
    for key, item in value.items():
        if key in _SENSITIVE_KEYS:
            cleaned[key] = "[redacted]"
            continue
        if isinstance(item, dict):
            cleaned[key] = _scrub(item, depth=depth + 1)
        elif isinstance(item, list):
            cleaned[key] = [
                _scrub(entry, depth=depth + 1) if isinstance(entry, dict) else entry
                for entry in item[:20]
            ]
        else:
            cleaned[key] = item
    return cleaned
