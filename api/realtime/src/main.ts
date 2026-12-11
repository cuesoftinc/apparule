import "./tracer";
import { audienceFor } from "./audience";
import { RedisBus } from "./bus";
import { loadConfig } from "./config";
import { jsonLogger as log } from "./log";
import { createGateway } from "./server";

const cfg = loadConfig();
const bus = new RedisBus(cfg.redis, log);
const gateway = createGateway({
  cfg,
  bus,
  audience: audienceFor(cfg, log),
  log,
});

gateway.server.listen(cfg.port, () =>
  log.info("realtime listening", { port: cfg.port }),
);
void bus.start();

let stopping = false;
const stop = (signal: string) => {
  if (stopping) return;
  stopping = true;
  log.info("stopping", { signal });
  gateway.drain();
  gateway.server.close();
  // Cloud Run gives a stopping instance 10 seconds.
  setTimeout(() => {
    void bus.close().finally(() => process.exit(0));
  }, 1_000).unref();
};
process.on("SIGTERM", () => stop("SIGTERM"));
process.on("SIGINT", () => stop("SIGINT"));
