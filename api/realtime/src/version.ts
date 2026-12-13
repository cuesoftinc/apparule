export interface VersionInfo {
  service: string;
  version: string;
  commit: string;
  env: string;
}

export const SERVICE = "apparule-api-realtime";

/** The release identity CI stamps on the service as DD_VERSION, DD_GIT_COMMIT_SHA and DD_ENV. */
export const versionInfo = (
  env: NodeJS.ProcessEnv = process.env,
): VersionInfo => ({
  service: SERVICE,
  version: env.DD_VERSION?.trim() || "unknown",
  commit: env.DD_GIT_COMMIT_SHA?.trim() || "unknown",
  env: env.DD_ENV?.trim() || "unknown",
});
