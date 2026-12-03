// TEST_MODE stand-in for the upload gate (docs/flows/upload-gate.md): the
// file name picks the outcome, so QA can walk every refusal without a model.
// "not-fashion", "unsure" and "unsafe" anywhere in the name; any other name
// is allowed. Messages match api/moderation's copy for a photo.
import { MockApiError } from "./http";

const MESSAGES = {
  refused_not_fashion:
    "This doesn't look like a fashion photo. Apparule is for clothes, shoes, bags, jewellery, fabrics, hair and makeup looks, sketches and shows. Try another photo.",
  refused_unsure:
    "We couldn't tell if this is a fashion photo. You can ask our team to take a look.",
  refused_unsafe:
    "This photo can't be shared on Apparule. It may show nudity, violence or hateful symbols.",
} as const;

type Refusal = keyof typeof MESSAGES;

const appeals = new Map<string, "available" | "in_review">();

function refusalFor(fileName: string): Refusal | null {
  const name = fileName.toLowerCase();
  if (name.includes("unsafe")) return "refused_unsafe";
  if (name.includes("not-fashion")) return "refused_not_fashion";
  if (name.includes("unsure")) return "refused_unsure";
  return null;
}

/** Throws the 422 the gateway answers with when the upload is refused. */
export function enforceGate(fileName: string): void {
  const outcome = refusalFor(fileName);
  if (!outcome) return;
  const details: Record<string, unknown> = {
    outcome,
    index: 0,
    decision_id: crypto.randomUUID(),
  };
  if (outcome === "refused_unsure") {
    const token = `mock-appeal-${crypto.randomUUID()}`;
    appeals.set(token, "available");
    details.appeal_token = token;
  }
  throw new MockApiError(outcome, MESSAGES[outcome], 422, details);
}

/** POST /media/appeals: a token can be sent for review once. */
export function fileAppeal(token: string): {
  batch_id: string;
  status: "in_review";
  message: string;
} {
  if (!appeals.has(token)) {
    throw new MockApiError(
      "appeal_not_found",
      "We couldn't find that upload. Try again in a moment.",
      404,
    );
  }
  appeals.set(token, "in_review");
  return {
    batch_id: crypto.randomUUID(),
    status: "in_review",
    message: "Thanks. Our team will take a look.",
  };
}
