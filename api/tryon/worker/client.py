"""aiokafka connection settings shared by the producer and the consumer."""

from aiokafka.helpers import create_ssl_context

from .config import Config


def ssl_context(ca: str):
    """KAFKA_SSL_CA is the CA certificate's PEM text, as in the Go and Node services; a file path also works. Empty = the system trust store."""
    if not ca:
        return create_ssl_context()
    if "-----BEGIN" in ca:
        return create_ssl_context(cadata=ca)
    return create_ssl_context(cafile=ca)


def connection_kwargs(config: Config) -> dict:
    kwargs: dict = {"bootstrap_servers": config.kafka_broker_list}
    if config.kafka_username:
        # SASL/SCRAM over TLS, one user per service.
        kwargs.update(
            security_protocol="SASL_SSL",
            sasl_mechanism="SCRAM-SHA-256",
            sasl_plain_username=config.kafka_username,
            sasl_plain_password=config.kafka_password,
            ssl_context=ssl_context(config.kafka_ssl_ca),
        )
    return kwargs
