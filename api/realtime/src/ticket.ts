import { createPublicKey, verify, type KeyObject } from "node:crypto";

/** A ws_ticket's claims (api.md §2.5; api/common/internal/ticket/socket.go). */
export interface SocketClaims {
  kid: string;
  jti: string;
  account_id: string;
  iat: number;
  exp: number;
}

export class TicketError extends Error {}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * Verifies `ws1.<claims>.<signature>`, signed by api/common with its upload
 * key. The prefix keeps it from ever passing as an upload ticket. Single use
 * is the caller's job (the jti is claimed in Redis).
 */
export class TicketVerifier {
  private readonly keys = new Map<string, KeyObject>();

  constructor(publicKeys: Map<string, Buffer>) {
    for (const [kid, raw] of publicKeys) {
      this.keys.set(
        kid,
        createPublicKey({
          key: { kty: "OKP", crv: "Ed25519", x: raw.toString("base64url") },
          format: "jwk",
        }),
      );
    }
  }

  verify(raw: string | undefined, now: number = Date.now() / 1000) {
    const parts = raw?.split(".") ?? [];
    if (parts.length !== 3 || parts[0] !== "ws1") {
      throw new TicketError("malformed");
    }
    let claims: SocketClaims;
    try {
      claims = JSON.parse(
        Buffer.from(parts[1], "base64url").toString("utf8"),
      ) as SocketClaims;
    } catch {
      throw new TicketError("malformed");
    }
    const key =
      typeof claims?.kid === "string" ? this.keys.get(claims.kid) : undefined;
    if (!key) throw new TicketError("unknown_key");
    const signature = Buffer.from(parts[2], "base64url");
    if (!verify(null, Buffer.from(`ws1.${parts[1]}`), key, signature)) {
      throw new TicketError("bad_signature");
    }
    if (
      typeof claims.jti !== "string" ||
      !UUID.test(claims.account_id ?? "") ||
      !Number.isFinite(claims.exp)
    ) {
      throw new TicketError("malformed");
    }
    if (claims.exp <= now) throw new TicketError("expired");
    return claims;
  }
}
