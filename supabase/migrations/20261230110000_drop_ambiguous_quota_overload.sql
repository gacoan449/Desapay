-- Remove the temporary two-argument overload so PostgREST resolves the existing quota RPC unambiguously.
drop function if exists public.consume_ai_chat_quota(text, integer);
