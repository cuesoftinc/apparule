export type Fields = Record<string, unknown>;

/** One JSON line per event, in Cloud Logging's shape. A ticket or URL is never logged. */
export interface Logger {
  info(message: string, fields?: Fields): void;
  warn(message: string, fields?: Fields): void;
  error(message: string, fields?: Fields): void;
}

const write = (severity: string, message: string, fields?: Fields) => {
  process.stdout.write(
    JSON.stringify({ severity, message, service: "realtime", ...fields }) +
      "\n",
  );
};

export const jsonLogger: Logger = {
  info: (m, f) => write("INFO", m, f),
  warn: (m, f) => write("WARNING", m, f),
  error: (m, f) => write("ERROR", m, f),
};

export const silentLogger: Logger = {
  info: () => undefined,
  warn: () => undefined,
  error: () => undefined,
};
