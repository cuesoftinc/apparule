// Public profiles + social lists repository (pages.md B6; B2 designers
// section). api.md §5 carries no profile-read group yet — these mirror the
// mock's ahead-of-contract surface (stage-report deviation).
import { apiFetch, type Page } from "@/lib/api";
import type { Post } from "../entities/post";
import type { Reel } from "../entities/reel";
import type { PublicProfile, UserSummary } from "../entities/profile";

export const profilesRepo = {
  /** GET /api/v1/profiles/{username} — designer or regular-user profile. */
  get: (username: string) =>
    apiFetch<PublicProfile>(`/v1/profiles/${username}`),

  /** GET /api/v1/profiles/{username}/posts — the B6 grid. */
  posts: (username: string, cursor?: string) =>
    apiFetch<Page<Post>>(
      `/v1/profiles/${username}/posts${cursor ? `?cursor=${cursor}` : ""}`,
    ),

  /** GET /api/v1/profiles/{username}/reels — a designer's Reels grid. */
  reels: (username: string, cursor?: string) =>
    apiFetch<Page<Reel>>(
      `/v1/profiles/${username}/reels${cursor ? `?cursor=${cursor}` : ""}`,
    ),

  /** GET /api/v1/profiles/{username}/reposts — posts and Reels, newest repost first. */
  reposts: (username: string, cursor?: string) =>
    apiFetch<Page<Reel | Post>>(
      `/v1/profiles/${username}/reposts${cursor ? `?cursor=${cursor}` : ""}`,
    ),

  /** GET /api/v1/profiles/{username}/tagged — the looks this account is tagged in. */
  tagged: (username: string, cursor?: string) =>
    apiFetch<Page<Reel | Post>>(
      `/v1/profiles/${username}/tagged${cursor ? `?cursor=${cursor}` : ""}`,
    ),

  /** GET /api/v1/profiles/{username}/followers — UserRow sheet (MI-7). */
  followers: (username: string, cursor?: string) =>
    apiFetch<Page<UserSummary>>(
      `/v1/profiles/${username}/followers${cursor ? `?cursor=${encodeURIComponent(cursor)}` : ""}`,
    ),

  /** GET /api/v1/profiles/{username}/following */
  following: (username: string, cursor?: string) =>
    apiFetch<Page<UserSummary>>(
      `/v1/profiles/${username}/following${cursor ? `?cursor=${encodeURIComponent(cursor)}` : ""}`,
    ),

  /** GET /api/v1/me/saved — the viewer's saved looks (B6 saved tab). */
  saved: (cursor?: string) =>
    apiFetch<Page<Post>>(`/v1/me/saved${cursor ? `?cursor=${cursor}` : ""}`),
};
