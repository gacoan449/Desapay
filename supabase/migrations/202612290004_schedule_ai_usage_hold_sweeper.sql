-- Release AI balance holds older than 15 minutes, every 10 minutes.
create extension if not exists pg_cron;
select cron.schedule('sweep-stale-ai-usage-holds', '*/10 * * * *', $$select public.sweep_stale_ai_usage_holds(15, 100);$$);
