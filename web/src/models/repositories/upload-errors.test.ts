// Every error code the upload gateway (api/uploads) can answer has its own
// kind and sentence: a refusal shows the gate's reason with no retry, an
// outage says try again, and "offline" is only for a request that never left.
// The codes are read from the gateway's source, so a new one fails here.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { ApiError } from "@/lib/api";
import {
  UPLOAD_ERROR_KINDS,
  uploadFailure,
  type UploadFailureKind,
} from "./upload";

const SRC = join(process.cwd(), "../api/uploads/src");

const sources = (dir: string): string[] =>
  readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return sources(path);
    return name.endsWith(".ts") && !name.endsWith(".spec.ts") ? [path] : [];
  });

function gatewayCodes(): string[] {
  const codes = new Set<string>();
  for (const file of sources(SRC)) {
    const text = readFileSync(file, "utf8");
    // new ApiError(422, "video_too_long", ...) and its multi-line form.
    for (const m of text.matchAll(/new ApiError\(\s*[\w.]+,\s*"([a-z_]+)"/g))
      codes.add(m[1]!);
    // The gate's verdicts, the moderation codes passed through, the filter's fallbacks.
    for (const m of text.matchAll(/"(refused_[a-z_]+)"/g)) codes.add(m[1]!);
    const passed = /FILE_REFUSALS[^=]*=\s*\{([\s\S]*?)\};/.exec(text);
    for (const c of passed?.[1]?.matchAll(/"([a-z_]+)"/g) ?? [])
      codes.add(c[1]!);
    for (const m of text.matchAll(
      /code:\s*(?:status === 404 \? )?"([a-z_]+)"(?: : "([a-z_]+)")?/g,
    )) {
      codes.add(m[1]!);
      if (m[2]) codes.add(m[2]);
    }
  }
  return [...codes].sort();
}

const statusOf: Partial<Record<UploadFailureKind, number>> = {
  refused: 422,
  paused: 429,
  busy: 429,
  file: 422,
  capability: 503,
  unavailable: 503,
  ticket: 401,
};

describe("upload errors", () => {
  const codes = gatewayCodes();

  it("reads the gateway's codes", () => {
    expect(codes).toEqual(
      expect.arrayContaining([
        "refused_not_fashion",
        "service_unavailable",
        "file_too_large",
        "ticket_expired",
        "internal",
      ]),
    );
  });

  it.each(codes)("names %s", (code) => {
    expect(UPLOAD_ERROR_KINDS[code]).toBeDefined();
  });

  it.each(Object.entries(UPLOAD_ERROR_KINDS))(
    "%s reads as %s, never as offline",
    (code, kind) => {
      const failure = uploadFailure(
        new ApiError(code, `The gateway on ${code}`, statusOf[kind] ?? 400),
      );
      expect(failure.kind).toBe(
        code === "backend_unavailable" ? "starting" : kind,
      );
      const ownSentence = [
        "refused",
        "paused",
        "busy",
        "file",
        "capability",
      ].includes(kind);
      expect(failure.message === `The gateway on ${code}`).toBe(ownSentence);
      expect(failure.retry).toBe(!ownSentence);
      expect(failure.message).not.toMatch(/offline/);
    },
  );

  it("says offline only when the request never reached the server", () => {
    expect(uploadFailure(new TypeError("Failed to fetch")).kind).toBe(
      "offline",
    );
    expect(
      uploadFailure(
        new ApiError("service_unavailable", "x", 503, {
          reason: "moderation_unavailable",
        }),
      ).message,
    ).toMatch(/safety check/);
  });
});
