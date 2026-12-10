import { TraceLogger } from "@cuesoftinc/observability-node/nest";

/**
 * Contract records to stdout (JSON in staging and production, pretty locally).
 * The never-log list applies: no file names, file contents or tickets — ids and counts only (engineering.md §5).
 */
export function appLogger(stream?: { write(s: string): void }): TraceLogger {
  return new TraceLogger({ stream });
}
