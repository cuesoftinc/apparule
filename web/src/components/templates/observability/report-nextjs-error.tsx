'use client';

import { addNextjsError } from '@datadog/browser-rum-nextjs';
import { useEffect } from 'react';

export default function ReportNextjsError({
  error,
}: {
  error: Error & { digest?: string };
}) {
  useEffect(() => {
    addNextjsError(error);
  }, [error]);

  return null;
}
