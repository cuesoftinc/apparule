import { datadogBrowserEnv as dd } from '@/config/observability';
import * as obs from '@cuesoftinc/observability-react/nextjs/instrumentation';

export function register(): void {
  obs.registerInstrumentation({
    service: dd.service,
    env: dd.env,
    version: dd.version,
    level: dd.logLevel,
  });
}
