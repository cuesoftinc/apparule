// Network half of the emailed one-time code: the API answers every address
// the same way, and a verified code returns the same session token as SSO.
// Each address gets a random binding, sent with the request for its code and
// again with the code: the API lets only that binding try the code, so nobody
// else can guess it or use up its attempts.
import { apiFetch } from "@/lib/api";
import type { HumanProof } from "./types";

export interface EmailCodeSent {
  expires_in: number;
  resend_after: number;
}

const BINDING_KEY_PREFIX = "apparule.email-binding:";
const PHONE_BINDING_KEY_PREFIX = "apparule.phone-binding:";
const bindings = new Map<string, string>();

function bindingKey(email: string): string {
  const id = email.trim().toLowerCase();
  return (
    (id.startsWith("+") ? PHONE_BINDING_KEY_PREFIX : BINDING_KEY_PREFIX) + id
  );
}

function newBinding(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  let raw = "";
  for (const byte of bytes) raw += String.fromCharCode(byte);
  return btoa(raw).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function readBinding(email: string): string {
  const key = bindingKey(email);
  const held = bindings.get(key);
  if (held) return held;
  try {
    return window.sessionStorage.getItem(key) ?? "";
  } catch {
    return "";
  }
}

function keepBinding(email: string, binding: string): void {
  const key = bindingKey(email);
  bindings.set(key, binding);
  try {
    window.sessionStorage.setItem(key, binding);
  } catch {
    // the tab still holds it in memory
  }
}

function dropBinding(email: string): void {
  const key = bindingKey(email);
  bindings.delete(key);
  try {
    window.sessionStorage.removeItem(key);
  } catch {
    // nothing stored to drop
  }
}

/** Asks for a code. A resend for the same address keeps its binding, so an earlier email still works. */
export function postEmailCode(
  email: string,
  proof?: HumanProof,
): Promise<EmailCodeSent> {
  const binding = readBinding(email) || newBinding();
  keepBinding(email, binding);
  return apiFetch<EmailCodeSent>("/v1/auth/email/code", {
    method: "POST",
    json: proof ? { email, binding, proof } : { email, binding },
    credentials: "include",
  });
}

export async function postEmailVerify(
  email: string,
  code: string,
): Promise<string> {
  // With no binding the API answers as for a wrong code: the page was reopened
  // before it asked, so the person asks again.
  const binding = readBinding(email);
  const response = await apiFetch<{ access_token?: string }>(
    "/v1/auth/email/verify",
    { method: "POST", json: { email, code, binding }, credentials: "include" },
  );
  if (!response?.access_token) {
    throw new Error("Sign-in did not return a session token.");
  }
  dropBinding(email);
  return response.access_token;
}

/** Six digits, as the API issues them. */
export const EMAIL_CODE_PATTERN = /^\d{6}$/;

/** Same loose shape check the API applies before it sends anything. */
export function looksLikeEmail(value: string): boolean {
  const v = value.trim();
  return v.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v);
}

/** Asks for a texted code. A resend for the same number keeps its binding. */
export function postPhoneCode(
  phone: string,
  proof?: HumanProof,
): Promise<EmailCodeSent> {
  const binding = readBinding(phone) || newBinding();
  keepBinding(phone, binding);
  return apiFetch<EmailCodeSent>("/v1/auth/phone/code", {
    method: "POST",
    json: proof ? { phone, binding, proof } : { phone, binding },
    credentials: "include",
  });
}

export async function postPhoneVerify(
  phone: string,
  code: string,
): Promise<string> {
  const binding = readBinding(phone);
  const response = await apiFetch<{ access_token?: string }>(
    "/v1/auth/phone/verify",
    { method: "POST", json: { phone, code, binding }, credentials: "include" },
  );
  if (!response?.access_token) {
    throw new Error("Sign-in did not return a session token.");
  }
  dropBinding(phone);
  return response.access_token;
}

/** A number with its country code, as the API accepts it. */
export function looksLikePhone(value: string): boolean {
  return /^\+[1-9][\d\s().-]{7,20}$/.test(value.trim());
}
