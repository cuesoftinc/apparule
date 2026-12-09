// The caller's 3D body — GET /api/v1/me/body (api.md §2).
export type BodyModel =
  | {
      status: "ready";
      model_url: string;
      key: string;
      session_id: string;
      measured_at: string;
    }
  | { status: "no_measurements" };
