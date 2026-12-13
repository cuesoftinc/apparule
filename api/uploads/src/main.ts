import "./tracer";
import "reflect-metadata";
import { Logger } from "@nestjs/common";
import { NestFactory } from "@nestjs/core";
import { AppModule } from "./app.module";
import { capabilityWarning } from "./capability/capability";
import { CONFIG, type Config } from "./config/config";
import { ErrorFilter } from "./errors/error.filter";
import { corsOptions } from "./telemetry/cors";
import { appLogger } from "./telemetry/logger";

async function bootstrap() {
  const app = await NestFactory.create(AppModule, {
    logger: appLogger(),
    bodyParser: false,
  });
  const config = app.get<Config>(CONFIG);

  app.enableCors(corsOptions(config.corsOrigins));
  app.useGlobalFilters(new ErrorFilter());
  app.enableShutdownHooks();

  const warning = capabilityWarning(config);
  if (warning) new Logger("capabilities").warn({ message: warning });

  await app.listen(config.port);
}

bootstrap();
