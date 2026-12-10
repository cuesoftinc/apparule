// Each read must stay a literal process.env.NEXT_PUBLIC_ member access; Next inlines only those at build time.
export const datadogBrowserEnv = {
  applicationId: process.env.NEXT_PUBLIC_DD_APPLICATION_ID?.trim() || undefined,
  clientToken: process.env.NEXT_PUBLIC_DD_CLIENT_TOKEN?.trim() || undefined,
  site: process.env.NEXT_PUBLIC_DD_SITE?.trim() || 'datadoghq.com',
  service: process.env.NEXT_PUBLIC_DD_SERVICE,
  env: process.env.NEXT_PUBLIC_DD_ENV?.trim() || undefined,
  version: process.env.NEXT_PUBLIC_DD_VERSION,
  logLevel: process.env.NEXT_PUBLIC_LOG_LEVEL?.trim() || undefined,
  sessionReplaySampleRate:
    Number(process.env.NEXT_PUBLIC_DD_SESSION_REPLAY_SAMPLE_RATE) || 0,
  traceApi: process.env.NEXT_PUBLIC_DD_TRACE_API === 'true',
  dropCspViolations: process.env.NEXT_PUBLIC_DD_DROP_CSP_VIOLATIONS === 'true',
  apiBaseUrl: process.env.NEXT_PUBLIC_API_URL?.trim() || undefined,
} as const;
