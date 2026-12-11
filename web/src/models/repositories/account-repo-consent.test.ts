// The approval token never rides in a URL: the page posts it in the body, so
// no request log (the web host's, the load balancer's or the API's) holds it.
import { afterEach, describe, expect, it, vi } from "vitest";
import { accountRepo } from "./account-repo";

afterEach(() => vi.unstubAllGlobals());

const TOKEN = "pc-secret-token-that-approves-a-child";

