import type { IncomingMessage, ServerResponse } from "node:http";

export type Handler = (req: IncomingMessage, res: ServerResponse) => void;

/** GET routes by exact path; the observability check reads the registrations. */
export class Router {
  private readonly gets = new Map<string, Handler>();

  get(path: string, handler: Handler): this {
    this.gets.set(path, handler);
    return this;
  }

  /** The handler for a GET of the path, if one is registered. */
  match(method: string | undefined, path: string): Handler | undefined {
    return method === "GET" ? this.gets.get(path) : undefined;
  }
}
