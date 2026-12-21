/**
 * What the upload and moderation flows need from the bus: hand over one
 * validated event and say whether the gateway can accept uploads. KafkaModule
 * builds the Kafka or the Pub/Sub implementation from BUS_DRIVER, and only
 * that one, so a Pub/Sub deployment never creates a Kafka client.
 */
export interface BusProducer {
  /** False while the bus is not usable; /ready reports it (Pub/Sub has no connection, so it is always true). */
  readonly isReady: boolean;
  /**
   * Validates `data`, writes the claim check, publishes the envelope and
   * resolves once the bus has acknowledged it. `key` is the Kafka key and the
   * Pub/Sub ordering key (per target, as today).
   */
  send(
    event: string,
    key: string,
    data: object,
    requestId?: string,
  ): Promise<void>;
}

export const BUS_PRODUCER = Symbol("BusProducer");
