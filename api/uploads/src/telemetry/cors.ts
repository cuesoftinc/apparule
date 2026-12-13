import { tracingCorsHeaders } from "@cuesoftinc/observability-node";

/**
 * CORS contract (engineering.md): exact allowlist, no credentials,
 * Upload-Ticket is the only auth header this service reads. The trace
 * propagation headers are added so a browser's RUM session joins the APM trace.
 */
export function corsOptions(origins: string[]) {
  const { allowedHeaders, exposedHeaders } = tracingCorsHeaders([
    "Content-Type",
    "Upload-Ticket",
  ]);
  return {
    origin: origins,
    credentials: false,
    methods: ["POST", "OPTIONS"],
    allowedHeaders,
    exposedHeaders,
    maxAge: 600,
  };
}
