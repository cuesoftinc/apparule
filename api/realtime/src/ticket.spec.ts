import { randomUUID } from "node:crypto";
import { parsePublicKeys } from "./config";
import { TicketError, TicketVerifier } from "./ticket";
import { keyPair, mintTicket } from "./testing/helpers";

describe("TicketVerifier", () => {
  const { privateKey, raw } = keyPair();
  const verifier = new TicketVerifier(new Map([["k1", raw]]));
  const reason = (fn: () => unknown) => {
    try {
      fn();
    } catch (e) {
      return e instanceof TicketError ? e.message : "other";
    }
    return "accepted";
  };

  it("accepts a ticket signed by the known key", () => {
    const { ticket, claims } = mintTicket(privateKey);
    expect(verifier.verify(ticket).account_id).toBe(claims.account_id);
  });

  it("refuses an expired ticket", () => {
    const { ticket } = mintTicket(privateKey, { exp: 10 });
    expect(reason(() => verifier.verify(ticket))).toBe("expired");
  });

  it("refuses the upload prefix, so an upload ticket never opens a socket", () => {
    const { ticket } = mintTicket(privateKey, {}, "v1");
    expect(reason(() => verifier.verify(ticket))).toBe("malformed");
  });

  it("refuses an unknown key id and a forged signature", () => {
    expect(
      reason(() =>
        verifier.verify(mintTicket(privateKey, { kid: "zz" }).ticket),
      ),
    ).toBe("unknown_key");
    const other = keyPair();
    expect(
      reason(() => verifier.verify(mintTicket(other.privateKey).ticket)),
    ).toBe("bad_signature");
  });

  it("refuses a tampered claim", () => {
    const { ticket } = mintTicket(privateKey);
    const [p, , s] = ticket.split(".");
    const forged = Buffer.from(
      JSON.stringify({
        kid: "k1",
        jti: randomUUID(),
        account_id: randomUUID(),
        exp: 9e9,
      }),
    ).toString("base64url");
    expect(reason(() => verifier.verify(`${p}.${forged}.${s}`))).toBe(
      "bad_signature",
    );
  });

  it("refuses garbage and a missing ticket", () => {
    expect(reason(() => verifier.verify(undefined))).toBe("malformed");
    expect(reason(() => verifier.verify("ws1.x.y"))).toBe("malformed");
  });

  it("parses the public key list and rejects a short key", () => {
    expect(parsePublicKeys(`a:${raw.toString("base64url")}`).get("a")).toEqual(
      raw,
    );
    expect(() => parsePublicKeys("a:AAAA")).toThrow(/32-byte/);
  });
});
