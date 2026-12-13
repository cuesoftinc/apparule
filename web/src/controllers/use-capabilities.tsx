"use client";

// Capabilities controller: reads GET /api/v1/capabilities once for the
// dashboard and tells every screen which optional parts are on. Unknown (still
// loading, or the API unreachable) reads as on, so nothing disappears on a
// flaky connection: the server's typed 503 capability_unavailable still guards
// the call, and a screen turns it into the same quiet message (see
// `isCapabilityUnavailable`).
import {
  createContext,
  useContext,
  useEffect,
  useMemo,
  useState,
  type ReactNode,
} from "react";
import { ApiError } from "@/lib/api";
import {
  ALL_CAPABILITIES,
  type Capabilities,
  type CapabilityName,
} from "@/models/entities/capabilities";
import { capabilitiesRepo } from "@/models/repositories/capabilities-repo";

const CapabilitiesContext = createContext<Capabilities>(ALL_CAPABILITIES);

export function CapabilitiesProvider({
  children,
  initial,
}: {
  children: ReactNode;
  /** A known answer (tests, pictures); without it the provider asks the API. */
  initial?: Capabilities;
}) {
  const [capabilities, setCapabilities] = useState<Capabilities>(
    initial ?? ALL_CAPABILITIES,
  );
  useEffect(() => {
    if (initial) return;
    let alive = true;
    capabilitiesRepo.get().then(
      (next) => alive && setCapabilities(next),
      () => undefined,
    );
    return () => {
      alive = false;
    };
  }, [initial]);
  const value = useMemo(() => capabilities, [capabilities]);
  return (
    <CapabilitiesContext.Provider value={value}>
      {children}
    </CapabilitiesContext.Provider>
  );
}

/** Every capability and whether it is on. */
export function useCapabilities(): Capabilities {
  return useContext(CapabilitiesContext);
}

/** One capability: true when the deployment runs it (or when that is not known). */
export function useCapability(name: CapabilityName): boolean {
  return useContext(CapabilitiesContext)[name];
}

/** The typed refusal of a part the deployment does not run: 503 capability_unavailable. */
export function isCapabilityUnavailable(
  error: unknown,
  name?: CapabilityName,
): boolean {
  return (
    error instanceof ApiError &&
    error.code === "capability_unavailable" &&
    (name === undefined || error.details?.capability === name)
  );
}
