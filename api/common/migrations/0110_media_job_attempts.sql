-- A transcode job is sent up to eight times, with a doubling wait, before it fails as provider_unavailable.
ALTER TABLE media_job DROP CONSTRAINT media_job_attempts_check;
ALTER TABLE media_job ADD CONSTRAINT media_job_attempts_check CHECK (attempts BETWEEN 0 AND 8);
