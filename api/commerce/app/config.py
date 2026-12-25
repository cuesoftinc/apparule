"""Typed environment config (CueLABS standard: fail fast on missing settings).

Variable names follow system-design.md §10.3. Nothing else in the service
reads os.environ.
"""

from functools import lru_cache
from typing import Literal

from pydantic import Field, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    # hide_input_in_errors: a failed validator must never echo the settings (keys included) into a start-up traceback.
    model_config = SettingsConfigDict(env_file=".env", extra="ignore", hide_input_in_errors=True)

    port: int = 8083
    log_level: str = "INFO"

    # Which message bus carries the work. kafka: compose, Helm and self-host (a consumer in this process, drained by
    # /internal/settle). pubsub: Google Pub/Sub on GCP (publisher only; Pub/Sub pushes work to POST /internal/pubsub).
    # Anything else fails at startup.
    bus_driver: Literal["kafka", "pubsub"] = "kafka"

    @field_validator("bus_driver", mode="before")
    @classmethod
    def _blank_driver_is_kafka(cls, value: object) -> object:
        """A blank BUS_DRIVER (set but empty) means the default, as in api/common and api/uploads."""
        return "kafka" if isinstance(value, str) and not value.strip() else value

    # Kafka: required only when bus_driver is kafka.
    kafka_brokers: str = ""
    kafka_username: str = ""
    kafka_password: str = ""
    kafka_ssl_ca: str = ""
    kafka_group: str = "apparule-commerce"

    # Pub/Sub: used only when bus_driver is pubsub. Topics are <prefix>-uploads|requests|results|payments|dead-letter. The project falls
    # back to GOOGLE_CLOUD_PROJECT. The push subscriptions' service account(s) (comma-separated) may call POST /internal/pubsub
    # with a Google ID token for INTERNAL_AUDIENCE. PUBSUB_EMULATOR_HOST is read by the Google client itself.
    pubsub_project: str = ""
    pubsub_topic_prefix: str = "apparule"
    pubsub_push_invokers: str = ""

    # K_SERVICE is set on Cloud Run, where CPU is allocated only while a
    # request runs (S-14): consumers then drain inside POST /internal/settle.
    k_service: str = ""
    # POST /internal/settle: a Google ID token for this audience (this
    # service's URL) from one of these comma-separated service accounts
    # (api/common's). Unset refuses every call.
    internal_audience: str = ""
    internal_invokers: str = ""

    storage_driver: Literal["gcs", "s3"] = "gcs"
    storage_bucket: str = Field(min_length=1)
    storage_prefix: str = Field(min_length=1, description="e.g. apparule/stg")
    storage_endpoint: str = ""
    storage_access_key: str = ""
    storage_secret_key: str = ""
    storage_use_ssl: bool = True

    # Money (S-6). Without a secret key commerce runs notify-only, the
    # self-host mode for deployments without Paystack (§10.2).
    paystack_secret_key: str = ""
    # A restricted key (rk_) carries every Paystack call once set; until then the secret key does.
    paystack_api_key: str = ""
    paystack_base_url: str = "https://api.paystack.co"
    # Stripe settles ad charges in the currencies Paystack does not take; the
    # base URL is only ever set to the local emulator.
    stripe_secret_key: str = ""
    stripe_base_url: str = "https://api.stripe.com"
    # A-1: the platform fee, in basis points of the quote.
    platform_fee_bps: int = 1000

    # Push (FCM HTTP v1 via ADC; the project that owns the apps).
    google_cloud_project: str = ""
    # Money emails (Brevo, §6.5).
    brevo_api_key: str = ""
    brevo_from_email: str = ""
    brevo_from_name: str = "Apparule"
    # Where the email buttons open (orders, ads, earnings): the web app of this deployment.
    web_url: str = "https://apparule.com"
    # Social pushes coalesce over this window (§6.5).
    social_window_seconds: int = 300

    contract_dir: str = "contract"

    # Which deployment this is (DD_ENV, else APP_ENV, else the project): outside production no live key is accepted.
    dd_env: str = ""
    app_env: str = ""

    @model_validator(mode="after")
    def _no_live_keys_outside_production(self) -> "Settings":
        """Staging once ran production's live shipping pair (22 Dec 2026); a live payment key outside production would move
        real money the same way. Names the setting, never its value. A self-hosted production sets APP_ENV=production."""
        from telemetry import resolve_env

        if resolve_env(self.dd_env or self.app_env, self.google_cloud_project) == "production":
            return self
        for name, value in (
            ("PAYSTACK_SECRET_KEY", self.paystack_secret_key),
            ("PAYSTACK_API_KEY", self.paystack_api_key),
            ("STRIPE_SECRET_KEY", self.stripe_secret_key),
        ):
            if value.strip().startswith(("sk_live_", "rk_live_", "pk_live_")):
                raise ValueError(f"{name} is a live key outside production; use the provider's test key, or set APP_ENV=production")
        return self

    @model_validator(mode="after")
    def _bus_settings(self) -> "Settings":
        if self.bus_driver == "kafka" and not self.kafka_broker_list:
            raise ValueError("KAFKA_BROKERS is required when BUS_DRIVER=kafka")
        if self.bus_driver == "pubsub":
            if not self.pubsub_project_id:
                raise ValueError("PUBSUB_PROJECT (or GOOGLE_CLOUD_PROJECT) is required when BUS_DRIVER=pubsub")
            if not self.pubsub_topic_prefix.strip():
                raise ValueError("PUBSUB_TOPIC_PREFIX must not be empty")
        return self

    @property
    def pubsub_project_id(self) -> str:
        return self.pubsub_project.strip() or self.google_cloud_project.strip()

    @property
    def pubsub_push_invoker_list(self) -> list[str]:
        return [i.strip() for i in self.pubsub_push_invokers.split(",") if i.strip()]

    @property
    def kafka_broker_list(self) -> list[str]:
        return [b.strip() for b in self.kafka_brokers.split(",") if b.strip()]

    @property
    def on_cloud_run(self) -> bool:
        return bool(self.k_service)

    @property
    def internal_invoker_list(self) -> list[str]:
        return [i.strip() for i in self.internal_invokers.split(",") if i.strip()]

    @property
    def payments_enabled(self) -> bool:
        return bool(self.paystack_key or self.stripe_secret_key)

    @property
    def paystack_key(self) -> str:
        """The key Paystack calls send: the restricted key, else the secret key."""
        return (self.paystack_api_key or self.paystack_secret_key).strip()


@lru_cache
def get_settings() -> Settings:
    return Settings()  # type: ignore[call-arg]  # values come from the environment
