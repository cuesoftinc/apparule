// SsoAuthProvider: sign-in through the API's own flows. The API owns the
// Google and Apple round trips and the emailed code, and issues its session;
// this provider starts the redirect (or posts the code), keeps the bearer in
// memory and restores a reload from the HttpOnly session cookie via /me.
import { ApiError, setTokenSource } from "@/lib/api";
import { accountRepo } from "@/models/repositories/account-repo";
import {
  postEmailCode,
  postEmailVerify,
  postPhoneCode,
  postPhoneVerify,
} from "./email-code";
import { rateLimitedMessage } from "./rate-limit-copy";
import { startAppleSso, startGoogleSso } from "./sso";
import type {
  AuthProviderAdapter,
  AuthSession,
  EmailCodeRequestResult,
  HumanProof,
  SignInResult,
} from "./types";
import { N_ } from "@/i18n/marker";

export class SsoAuthProvider implements AuthProviderAdapter {
  readonly name = "sso" as const;
  private token: string | null = null;

  constructor() {
    setTokenSource(async () => this.token);
  }

  async signInWithGoogle(): Promise<SignInResult> {
    try {
      await startGoogleSso();
    } catch {
      return {
        ok: false,
        code: "sso_unavailable",
        message: N_("Google sign-in is unavailable in this browser."),
      };
    }
    // The page navigates away; the callback route finishes sign-in on return.
    return {
      ok: false,
      code: "redirecting",
      message: N_("Continuing to Google…"),
    };
  }

  async signInWithApple(): Promise<SignInResult> {
    try {
      await startAppleSso();
    } catch {
      return {
        ok: false,
        code: "sso_unavailable",
        message: N_("Apple sign-in is unavailable in this browser."),
      };
    }
    return {
      ok: false,
      code: "redirecting",
      message: N_("Continuing to Apple…"),
    };
  }

  async requestEmailCode(
    email: string,
    proof?: HumanProof,
  ): Promise<EmailCodeRequestResult> {
    try {
      const sent = await postEmailCode(email, proof);
      return {
        ok: true,
        expiresIn: sent.expires_in,
        resendAfter: sent.resend_after,
      };
    } catch (error) {
      if (error instanceof ApiError && error.status === 429) {
        return {
          ok: false,
          code: "rate_limited",
          message: rateLimitedMessage(error, "request"),
        };
      }
      if (error instanceof ApiError && error.code === "human_proof_required") {
        return {
          ok: false,
          code: "human_proof_required",
          message: error.message,
        };
      }
      if (
        error instanceof ApiError &&
        error.code === "human_proof_unavailable"
      ) {
        return {
          ok: false,
          code: "human_proof_unavailable",
          message: error.message,
        };
      }
      if (
        error instanceof ApiError &&
        (error.status === 400 || error.status === 422)
      ) {
        return { ok: false, code: "invalid_email", message: error.message };
      }
      return {
        ok: false,
        code: "network_failed",
        message: N_("Could not send the code. Please try again."),
      };
    }
  }

  async verifyEmailCode(email: string, code: string): Promise<SignInResult> {
    try {
      return this.completeSignIn(await postEmailVerify(email, code));
    } catch (error) {
      if (error instanceof ApiError) {
        if (error.code === "account_disabled") {
          return {
            ok: false,
            code: "account_disabled",
            message: error.message,
          };
        }
        if (error.status === 429) {
          return {
            ok: false,
            code: "rate_limited",
            message: rateLimitedMessage(error, "verify"),
          };
        }
        if ([400, 401, 422].includes(error.status)) {
          return {
            ok: false,
            code: "code_invalid",
            message: N_(
              "That code is wrong or has expired. Request a new one.",
            ),
          };
        }
      }
      return {
        ok: false,
        code: "network_failed",
        message: N_("Could not reach Apparule."),
      };
    }
  }

  async requestPhoneCode(
    phone: string,
    proof?: HumanProof,
  ): Promise<EmailCodeRequestResult> {
    try {
      const sent = await postPhoneCode(phone, proof);
      return {
        ok: true,
        expiresIn: sent.expires_in,
        resendAfter: sent.resend_after,
      };
    } catch (error) {
      if (error instanceof ApiError && error.status === 429) {
        return {
          ok: false,
          code: "rate_limited",
          message: rateLimitedMessage(error, "request"),
        };
      }
      if (error instanceof ApiError && error.code === "human_proof_required") {
        return {
          ok: false,
          code: "human_proof_required",
          message: error.message,
        };
      }
      if (
        error instanceof ApiError &&
        error.code === "human_proof_unavailable"
      ) {
        return {
          ok: false,
          code: "human_proof_unavailable",
          message: error.message,
        };
      }
      if (
        error instanceof ApiError &&
        (error.status === 400 || error.status === 422)
      ) {
        return { ok: false, code: "invalid_email", message: error.message };
      }
      return {
        ok: false,
        code: "network_failed",
        message: N_("Could not send the code. Please try again."),
      };
    }
  }

  async verifyPhoneCode(phone: string, code: string): Promise<SignInResult> {
    try {
      return this.completeSignIn(await postPhoneVerify(phone, code));
    } catch (error) {
      if (error instanceof ApiError) {
        if (error.code === "account_disabled") {
          return {
            ok: false,
            code: "account_disabled",
            message: error.message,
          };
        }
        if (error.status === 429) {
          return {
            ok: false,
            code: "rate_limited",
            message: rateLimitedMessage(error, "verify"),
          };
        }
        if ([400, 401, 422].includes(error.status)) {
          return {
            ok: false,
            code: "code_invalid",
            message: N_(
              "That code is wrong or has expired. Request a new one.",
            ),
          };
        }
      }
      return {
        ok: false,
        code: "network_failed",
        message: N_("Could not reach Apparule."),
      };
    }
  }

  async completeSignIn(token: string): Promise<SignInResult> {
    this.token = token;
    try {
      return { ok: true, session: { account: await accountRepo.me() } };
    } catch {
      this.token = null;
      return {
        ok: false,
        code: "network_failed",
        message: N_("Could not reach Apparule."),
      };
    }
  }

  async signOut(): Promise<void> {
    this.token = null;
    try {
      await fetch("/api/v1/auth/logout", {
        method: "POST",
        credentials: "include",
      });
    } catch {
      // the local session is already cleared
    }
  }

  /** flows/auth.md §2: any failure reads as signed out, never a throw. */
  async restore(): Promise<AuthSession | null> {
    try {
      return { account: await accountRepo.restore() };
    } catch {
      return null;
    }
  }
}
