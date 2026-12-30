-- ============================================================
-- Upgrade: two disputes reject a life event
-- Run once in the Supabase SQL Editor for an existing project. Safe at any time:
-- the site and the iMessage app call the same function and already show rejected events.
-- Fresh projects get the same function from stocks.sql.
--
-- Before this, disputes were saved but never rejected anything, and an admin who
-- disputed an event applied it.
-- ============================================================

begin;

create or replace function public.confirm_event(p_event_id uuid, p_vote integer)
returns text
language plpgsql security definer
as $$
declare
  v_user_id uuid := auth.uid();
  v_status text; v_confirms integer; v_disputes integer; v_is_admin boolean;
begin
  select status into v_status from public.stock_events where id = p_event_id for update;
  if not found then raise exception 'Event not found'; end if;
  if v_status <> 'pending' then return v_status; end if;

  insert into public.stock_event_confirmations (event_id, user_id, vote)
  values (p_event_id, v_user_id, case when p_vote < 0 then -1 else 1 end)
  on conflict (event_id, user_id) do update set vote = excluded.vote;

  select is_admin into v_is_admin from public.profiles where id = v_user_id;

  select count(*) filter (where vote = 1), count(*) filter (where vote = -1)
    into v_confirms, v_disputes
    from public.stock_event_confirmations
   where event_id = p_event_id;

  if v_confirms >= 2 or (v_is_admin and p_vote > 0) then
    perform public._apply_stock_event(p_event_id);
    return 'applied';
  end if;

  if v_disputes >= 2 or (v_is_admin and p_vote < 0) then
    update public.stock_events set status = 'rejected' where id = p_event_id;
    return 'rejected';
  end if;

  return 'pending';
end;
$$;

-- Close events that already have two disputes.
update public.stock_events e
   set status = 'rejected'
 where status = 'pending'
   and (select count(*) from public.stock_event_confirmations c where c.event_id = e.id and c.vote = -1) >= 2;

commit;

-- Every event by status. Nothing with two disputes should still be pending.
select status, count(*) from public.stock_events group by status order by status;
