-- Sessions can be measured by the corrected two-outline formulas (mediapipe_2d_v3, api/segmentation). Accepted here before api/segmentation
-- answers with it, so no result is refused while a release rolls out or goes back.
-- The ALTER waits at most 10 s for a lock: a revision that cannot get it fails to start and the running one keeps serving.
SET LOCAL lock_timeout = '10s';
ALTER TABLE measurement_session DROP CONSTRAINT IF EXISTS measurement_session_method_check;
ALTER TABLE measurement_session ADD CONSTRAINT measurement_session_method_check
  CHECK (method IN ('mediapipe_2d', 'mediapipe_2d_v2', 'mediapipe_2d_v3', 'anny_fit_v1', 'smpl_v1', 'manual'));
