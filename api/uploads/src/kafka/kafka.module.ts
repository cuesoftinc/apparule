import { Module } from "@nestjs/common";
import { CONFIG, type Config } from "../config/config";
import { ContractService } from "../contract/contract.service";
import { StorageModule } from "../storage/storage.module";
import { StorageService } from "../storage/storage.service";
import { BUS_PRODUCER, type BusProducer } from "./bus-producer";
import { KafkaProducerService } from "./kafka-producer.service";
import { PubSubProducerService } from "./pubsub-producer.service";
import { WakeService } from "./wake.service";

/**
 * The bus for upload events, picked by BUS_DRIVER. Only the chosen driver is
 * constructed. WakeService is a no-op on pubsub (config leaves its URL empty).
 */
@Module({
  imports: [StorageModule],
  providers: [
    {
      provide: BUS_PRODUCER,
      inject: [CONFIG, ContractService, StorageService],
      useFactory: (
        config: Config,
        contract: ContractService,
        storage: StorageService,
      ): BusProducer =>
        config.bus.driver === "pubsub"
          ? new PubSubProducerService(config.bus, contract, storage)
          : new KafkaProducerService(config, contract, storage),
    },
    WakeService,
  ],
  exports: [BUS_PRODUCER, WakeService],
})
export class KafkaModule {}
