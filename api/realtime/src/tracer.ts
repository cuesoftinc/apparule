import { initObservability } from "@cuesoftinc/observability-node";

// flushInterval 0 sends each finished trace at once: on request-based CPU the default 2 s timer never fires before the instance sleeps.
initObservability({
  service: "apparule-api-realtime",
  tracer: { flushInterval: 0 },
});
