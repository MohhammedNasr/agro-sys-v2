begin;

-- These read-only, security-invoker functions have parsed BEGIN ATOMIC bodies.
-- Their object references are bound at creation. With no per-call settings,
-- PostgreSQL can plan the caller's LIMIT, ORDER BY and count against the tables.
alter function public.search_companies(text) reset search_path;
alter function public.search_employees(uuid,text,text,boolean,date,date) reset search_path;
alter function public.search_contract_goals(uuid,uuid,text,date,date) reset search_path;
alter function public.search_contract_history(uuid,uuid,text,date,date) reset search_path;

commit;
