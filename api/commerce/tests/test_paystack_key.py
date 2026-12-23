import pytest

from app.config import Settings


def test_restricted_key_carries_calls_and_secret_key_is_the_fallback():
    assert Settings(paystack_secret_key="sk_test_a").paystack_key == "sk_test_a"
    assert Settings(paystack_secret_key="sk_test_a", paystack_api_key="rk_test_b").paystack_key == "rk_test_b"
    s = Settings(paystack_api_key="rk_test_b")
    assert s.paystack_key == "rk_test_b" and s.payments_enabled


def test_a_live_restricted_key_is_refused_outside_production():
    with pytest.raises(ValueError, match="PAYSTACK_API_KEY"):
        Settings(app_env="staging", paystack_api_key="rk_live_x")


def test_a_restricted_test_key_still_reaches_the_test_bank():
    from paystack import Paystack

    assert Paystack("rk_test_b").test_key and Paystack("sk_test_a").test_key
    assert not Paystack("rk_live_b").test_key and not Paystack("sk_live_a").test_key
