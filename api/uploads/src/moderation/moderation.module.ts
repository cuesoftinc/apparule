import { Module } from "@nestjs/common";
import { KafkaModule } from "../kafka/kafka.module";
import { StorageModule } from "../storage/storage.module";
import { GateService } from "./gate.service";
import { ModerationClient } from "./moderation.client";

@Module({
  imports: [KafkaModule, StorageModule],
  providers: [ModerationClient, GateService],
  exports: [GateService],
})
export class ModerationModule {}
