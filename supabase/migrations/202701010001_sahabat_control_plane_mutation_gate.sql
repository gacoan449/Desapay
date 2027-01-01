-- Additive server-side global mutation gate for Sahabat runtime.
-- Existing rows retain current provider-level behavior (true by default).
-- Rollback, if ever required after all code paths stop reading this field:
-- ALTER TABLE public.ai_control_plane_config DROP COLUMN allow_mutations;
ALTER TABLE public.ai_control_plane_config
  ADD COLUMN IF NOT EXISTS allow_mutations boolean NOT NULL DEFAULT true;
