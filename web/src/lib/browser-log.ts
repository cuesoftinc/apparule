import { createBrowserLogger } from "@cuesoftinc/observability-react/nextjs";

import { datadogBrowserEnv as dd } from "@/config/observability";

/** The browser's log into Datadog in the shared log contract (the message is the event, the fields sit under Attributes); it sends nothing until instrumentation-client has started the logs, which it never does in TEST_MODE. */
export const browserLog = createBrowserLogger({
  service: dd.service ?? "",
  env: dd.env ?? "",
  version: dd.version,
  level: dd.logLevel,
});
