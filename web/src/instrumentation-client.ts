import { initLogs, initRum } from '@cuesoftinc/observability-react/nextjs';
import { onRouterTransitionStart } from '@datadog/browser-rum-nextjs';

import { datadogBrowserEnv as dd } from '@/config/observability';

// A recording keeps the page's whole address, and these pages carry their link's secret in it: they are never recorded.
const opensByLink = /^\/(client-copy|client-consent|parent-consent)(\/|$)/.test(
  window.location.pathname,
);

if (dd.applicationId && dd.clientToken && dd.service) {
  initRum({
    applicationId: dd.applicationId,
    clientToken: dd.clientToken,
    service: dd.service,
    site: dd.site,
    env: dd.env,
    version: dd.version,
    sessionSampleRate: 100,
    sessionReplaySampleRate:
      dd.env === 'production' && !opensByLink
        ? dd.sessionReplaySampleRate
        : 0,
    allowedTracingUrls: dd.traceApi && dd.apiBaseUrl ? [dd.apiBaseUrl] : [],
    dropForeignCspViolations: dd.dropCspViolations,
  });
  initLogs({
    clientToken: dd.clientToken,
    service: dd.service,
    site: dd.site,
    env: dd.env,
    version: dd.version,
    level: dd.logLevel,
    dropForeignCspViolations: dd.dropCspViolations,
  });
}

export { onRouterTransitionStart };
