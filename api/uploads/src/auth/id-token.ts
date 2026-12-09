const METADATA_IDENTITY =
  "http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/identity";

/** The service account's ID token for a service's URL, which Cloud Run checks. */
export const googleIdToken = async (audience: string): Promise<string> => {
  const res = await fetch(
    `${METADATA_IDENTITY}?audience=${encodeURIComponent(audience)}`,
    {
      headers: { "Metadata-Flavor": "Google" },
      signal: AbortSignal.timeout(5_000),
    },
  );
  if (!res.ok) throw new Error(`id token: status ${res.status}`);
  return (await res.text()).trim();
};
