// Network half of the emailed one-time code: the API answers every address
// the same way, and a verified code returns the same session token as SSO.
import { apiFetch } from "@/lib/api";

export interface EmailCodeSent {
  expires_in: number;
  resend_after: number;
}

export function postEmailCode(email: string): Promise<EmailCodeSent> {
  return apiFetch<EmailCodeSent>("/v1/auth/email/code", {
    method: "POST",
    json: { email },
    credentials: "include",
  });
}

export async function postEmailVerify(
  email: string,
  code: string,
): Promise<string> {
  const response = await apiFetch<{ access_token?: string }>(
    "/v1/auth/email/verify",
    { method: "POST", json: { email, code }, credentials: "include" },
  );
  if (!response?.access_token) {
    throw new Error("Sign-in did not return a session token.");
  }
  return response.access_token;
}

/** Six digits, as the API issues them. */
export const EMAIL_CODE_PATTERN = /^\d{6}$/;

/** Same loose shape check the API applies before it sends anything. */
export function looksLikeEmail(value: string): boolean {
  const v = value.trim();
  return v.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v);
}
