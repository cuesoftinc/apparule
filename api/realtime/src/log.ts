import { createLogger, type LogMeta } from "@cuesoftinc/observability-node";

export type Fields = Record<string, unknown>;

/** One contract record per event on stdout. A ticket or URL is never logged. */
export interface Logger {
  info(message: string, fields?: Fields): void;
  warn(message: string, fields?: Fields): void;
  error(message: string, fields?: Fields): void;
}

/**
 * `error` is the exception's own text and `errorKind` its type: both become
 * exception.message and exception.type, which Datadog Error Tracking groups on.
 * Every other field stays a queryable attribute.
 */
export const metaOf = (fields: Fields = {}): LogMeta => {
  const { error, errorKind, ...rest } = fields;
  const meta: LogMeta = {};
  if (typeof error === "string" && error.length > 0)
    meta.exceptionMessage = error;
  if (typeof errorKind === "string" && errorKind.length > 0)
    meta.exceptionType = errorKind;
  if (Object.keys(rest).length > 0) meta.attributes = rest;
  return meta;
};

type Sink = ReturnType<typeof createLogger>;

export const contractLogger = (sink: Sink = createLogger()): Logger => ({
  info: (m, f) => sink.info(m, metaOf(f)),
  warn: (m, f) => sink.warn(m, metaOf(f)),
  error: (m, f) => sink.error(m, metaOf(f)),
});

export const jsonLogger: Logger = contractLogger();

export const silentLogger: Logger = {
  info: () => undefined,
  warn: () => undefined,
  error: () => undefined,
};
