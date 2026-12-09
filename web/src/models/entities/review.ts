// REVIEW — a verified shopper's rating of one delivered order (R48); the
// designer replies once. api.md: POST /requests/{id}/review, GET
// /profiles/{username}/reviews, GET /posts/{id}/reviews.

export interface ReviewPhoto {
  id: string;
  url: string;
  width: number;
  height: number;
}

export interface Review {
  id: string;
  order_id: string | null;
  /** 1 to 5. */
  rating: number;
  body: string;
  photos: ReviewPhoto[];
  reviewer: { username: string; avatar_url: string | null };
  reply: { body: string; created_at: string } | null;
  post_id: string | null;
  created_at: string;
  /** The viewer wrote it. */
  mine: boolean;
  /** The viewer is the designer and has not replied yet. */
  can_reply: boolean;
}

/** Average to one decimal, the count, and how many gave 1 to 5 stars. */
export interface RatingSummary {
  average: number;
  count: number;
  stars: [number, number, number, number, number];
}

export interface ReviewPage {
  summary: RatingSummary;
  items: Review[];
  next_cursor: string | null;
}

export const REVIEW_MAX_PHOTOS = 3;
export const REVIEW_MAX_CHARS = 1000;

export const EMPTY_RATING: RatingSummary = {
  average: 0,
  count: 0,
  stars: [0, 0, 0, 0, 0],
};
