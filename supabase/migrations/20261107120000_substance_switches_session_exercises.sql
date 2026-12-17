-- Settings → Substances: show or hide Caffeine, Nicotine and Night out on
-- the Substances tab (all on by default), and one Daily supplement list
-- instead of AM and PM (off by default). The profile_history trigger keeps
-- their changes.
alter table public.profile
  add column show_caffeine boolean not null default true,
  add column show_nicotine boolean not null default true,
  add column show_night_out boolean not null default true,
  add column supplement_daily boolean not null default false;

-- Train: a workout's own exercises in order, once you change one (tap its
-- name) or add one during the workout. Null = the template's, as before.
alter table public.workout_sessions
  add column exercise_ids uuid[];

-- Daily list on: everything on PM moves to the end of AM (the Daily list;
-- an item already on AM stays once), so PM is empty. Off: nothing moves
-- (everything stays on AM). Logs are never touched. One transaction;
-- security invoker, RLS applies.
create function public.set_supplement_daily(p_daily boolean)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_last int;
begin
  if p_daily then
    -- Already on AM: the PM copy goes.
    delete from intake_routine_items pm
     where pm.routine = 'pm'
       and exists (
         select 1 from intake_routine_items am
          where am.routine = 'am'
            and am.user_id = pm.user_id
            and (am.product_id = pm.product_id or am.food_id = pm.food_id));

    select coalesce(max(position), -1) into v_last from intake_routine_items where routine = 'am';
    update intake_routine_items it
       set routine = 'am', position = v_last + o.n
      from (select id, row_number() over (order by position, created_at) as n
              from intake_routine_items where routine = 'pm') o
     where it.id = o.id;
  end if;

  insert into profile (user_id, supplement_daily, updated_at)
  values (v_user, p_daily, now())
  on conflict (user_id) do update set supplement_daily = excluded.supplement_daily, updated_at = excluded.updated_at;
end;
$$;
