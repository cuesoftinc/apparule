// Run by docker/entrypoint.sh before the server on Cloud Run: refuses to start without the address settings
// or when common rejects the secret; a check that cannot be made is only a warning.
// Node strips the types of the two .ts imports, so the image carries these three files and no build step.
import { pathToFileURL } from "node:url";

import { addressSigningProblems, serverEnv } from "../config/env.ts";
import { checkSigningWithCommon } from "../lib/client-address.ts";

const line = (severity, message) => {
  process.stdout.write(`${JSON.stringify({ severity, message })}\n`);
};

/** Resolves to the problems that stop the start; logs each, and every warning. */
export async function bootGuard({
  settings = serverEnv(),
  check = checkSigningWithCommon,
  write = line,
} = {}) {
  const problems = addressSigningProblems(settings);
  for (const problem of problems) write("ERROR", problem);
  if (problems.length > 0) return [`refusing to start: ${problems.join("; ")}`];
  if (!settings.originProofSecret)
    write(
      "WARNING",
      "ORIGIN_PROOF_SECRET is unset: no request is proven to come through Cloudflare, so every web caller from a Cloudflare edge is not attributed and shares this server's one sign-in source (a warning a minute says how many)",
    );
  switch (await check(settings.apiUrl, settings.clientAddressSecret)) {
    case "rejected":
      return [
        "refusing to start: common does not accept CLIENT_ADDRESS_SECRET; it must equal common's and the two clocks must agree within 2 minutes",
      ];
    case "unknown":
      write(
        "WARNING",
        "common did not say whether it accepts CLIENT_ADDRESS_SECRET; start went ahead and common logs 'client address not verified' if it does not",
      );
  }
  return [];
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  const refusals = await bootGuard();
  for (const refusal of refusals) line("ERROR", refusal);
  process.exit(refusals.length > 0 ? 1 : 0);
}
