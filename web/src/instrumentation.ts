import { addressSigningProblems, env, serverEnv } from "./config/env";

const floors = { debug: 0, info: 1, warn: 2, error: 3 } as const;

type Level = keyof typeof floors;

const methods = [
  ["debug", "debug", "DEBUG"],
  ["log", "info", "INFO"],
  ["info", "info", "INFO"],
  ["warn", "warn", "WARNING"],
  ["error", "error", "ERROR"],
] as const;

// On Cloud Run every server console call becomes one JSON line on stdout with
// a Cloud Logging severity, filtered at LOG_LEVEL (info when unset).
export async function register(): Promise<void> {
  if (process.env.NEXT_RUNTIME === "nodejs" && process.env.K_SERVICE) {
    const { format } = await import("node:util");
    const floor = floors[level(process.env.LOG_LEVEL)];
    for (const [method, name, severity] of methods) {
      console[method] =
        floors[name] < floor
          ? () => undefined
          : (...args: unknown[]) => {
              process.stdout.write(
                `${JSON.stringify({ severity, message: format(...args) })}\n`,
              );
            };
    }
    await requireAddressSigning();
  }
}

// On Cloud Run the web app refuses to start without the settings that let
// common tell its callers apart, or when common does not accept its secret:
// with either wrong, every web caller shares this server's one sign-in source
// and the per-source limits become one limit for the whole site. Common not
// answering is not a reason to stop (the two release on their own), so a check
// that cannot be made is a warning.
async function requireAddressSigning(): Promise<void> {
  if (env.testMode) return;
  const problems = addressSigningProblems();
  for (const problem of problems) console.error(problem);
  if (problems.length > 0)
    throw new Error(`refusing to start: ${problems.join("; ")}`);
  const { apiUrl, clientAddressSecret, originProofSecret } = serverEnv();
  if (!originProofSecret)
    console.warn(
      "ORIGIN_PROOF_SECRET is unset: no request is proven to come through Cloudflare, so every web caller from a Cloudflare edge is not attributed and shares this server's one sign-in source (a warning a minute says how many)",
    );
  const { checkSigningWithCommon } = await import("./lib/client-address");
  switch (await checkSigningWithCommon(apiUrl, clientAddressSecret)) {
    case "rejected":
      throw new Error(
        "refusing to start: common does not accept CLIENT_ADDRESS_SECRET; it must equal common's and the two clocks must agree within 2 minutes",
      );
    case "unknown":
      console.warn(
        "common did not say whether it accepts CLIENT_ADDRESS_SECRET; start went ahead and common logs 'client address not verified' if it does not",
      );
  }
}

function level(value = ""): Level {
  const name = value.trim().toLowerCase();
  if (name === "warning") return "warn";
  return Object.hasOwn(floors, name) ? (name as Level) : "info";
}
