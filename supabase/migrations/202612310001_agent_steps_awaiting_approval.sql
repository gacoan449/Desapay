-- P0-7: Allow 'awaiting_approval' status in agent_steps so approval cards stay
-- in sync after restarting the app or reloading a thread.
ALTER TABLE public.agent_steps
  DROP CONSTRAINT IF EXISTS agent_steps_status_check;

ALTER TABLE public.agent_steps
  ADD CONSTRAINT agent_steps_status_check
  CHECK (status IN ('running', 'done', 'error', 'skipped', 'awaiting_approval'));
