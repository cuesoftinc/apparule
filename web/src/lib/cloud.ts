// Apparule Cloud: where a signed-in person asks for a hosted instance, and the
// address Try Cloud sends a visitor to (sign in, then land on the request page).
export const CLOUD_PATH = "/dashboard/cloud";
export const INSTANCE_QUEUE_PATH = "/dashboard/admin/instance-requests";
export const TRY_CLOUD_HREF = `/signin?redirectTo=${encodeURIComponent(CLOUD_PATH)}`;
