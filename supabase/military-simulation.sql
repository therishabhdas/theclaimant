-- Run after gameplay-engine.sql, global-turn-cycle.sql, and
-- political-authority.sql. Existing regional estimates remain potential only.

begin;

do $$
begin
  if to_regclass('public.gameplay_turn_orders') is null
    or to_regclass('public.gameplay_npc_orders') is null
    or to_regclass('public.game_muster_orders') is null
    or to_regclass('public.political_territorial_control_history') is null then
    raise exception
      'Run gameplay-engine.sql, global-turn-cycle.sql, and political-authority.sql before military-simulation.sql.';
  end if;
end
$$;

alter table public.game_muster_orders
  add column if not exists assembly_location_id smallint
    references public.playable_locations(id) on delete set null;

create table if not exists public.military_formations (
  id bigint generated always as identity primary key,
  world_state_id smallint not null default 1
    references public.world_state(id) on delete restrict,
  source_muster_order_id bigint unique
    references public.game_muster_orders(id) on delete set null,
  formation_name text not null check (length(trim(formation_name)) > 0),
  formation_type text not null
    check (formation_type in ('levy', 'standing_troops', 'garrison', 'independent', 'other')),
  house_id bigint references public.houses(id) on delete set null,
  allegiance_house_id bigint references public.houses(id) on delete set null,
  commander_character_id integer
    references public.playable_characters(id) on delete set null,
  region_id smallint references public.world_regions(id) on delete set null,
  location_id smallint references public.playable_locations(id) on delete set null,
  troop_strength integer not null check (troop_strength >= 0),
  composition jsonb not null default '{}'::jsonb
    check (jsonb_typeof(composition) = 'object'),
  composition_status text not null default 'unknown'
    check (composition_status in ('known', 'estimated', 'unknown')),
  morale numeric(5, 2) check (morale is null or morale between 0 and 100),
  readiness_status text not null default 'unknown'
    check (readiness_status in ('ready', 'committed', 'exhausted', 'unknown')),
  status text not null default 'available'
    check (status in (
      'available', 'marching', 'engaged', 'besieging', 'retreating',
      'surrendered', 'disbanded', 'destroyed'
    )),
  supply_units integer check (supply_units is null or supply_units >= 0),
  provisions_days numeric(7, 2)
    check (provisions_days is null or provisions_days between 0 and 365),
  is_public boolean not null default false,
  source_event_id bigint references public.game_events(id) on delete set null,
  created_turn integer not null default 0 check (created_turn >= 0),
  updated_turn integer not null default 0 check (updated_turn >= created_turn),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists military_formations_house_status_idx
  on public.military_formations (allegiance_house_id, status);
create index if not exists military_formations_location_status_idx
  on public.military_formations (location_id, status);

create table if not exists public.military_movements (
  id bigint generated always as identity primary key,
  world_state_id smallint not null default 1
    references public.world_state(id) on delete restrict,
  formation_id bigint not null
    references public.military_formations(id) on delete restrict,
  route_option_id bigint not null
    references public.travel_route_options(id) on delete restrict,
  origin_location_id smallint not null
    references public.playable_locations(id) on delete restrict,
  destination_location_id smallint not null
    references public.playable_locations(id) on delete restrict,
  duration_days integer not null check (duration_days > 0),
  elapsed_days integer not null default 0 check (elapsed_days >= 0),
  departure_turn integer not null check (departure_turn > 0),
  arrival_turn integer,
  status text not null default 'in_progress'
    check (status in ('in_progress', 'arrived', 'intercepted', 'abandoned', 'cancelled')),
  state_note text,
  source_event_id bigint references public.game_events(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (origin_location_id <> destination_location_id),
  check (arrival_turn is null or arrival_turn >= departure_turn)
);

create unique index if not exists military_movements_one_active_per_formation_uidx
  on public.military_movements (formation_id)
  where status = 'in_progress';

create table if not exists public.military_battles (
  id bigint generated always as identity primary key,
  world_state_id smallint not null default 1
    references public.world_state(id) on delete restrict,
  turn_number integer not null check (turn_number > 0),
  location_id smallint not null
    references public.playable_locations(id) on delete restrict,
  attacker_formation_id bigint not null
    references public.military_formations(id) on delete restrict,
  defender_formation_id bigint not null
    references public.military_formations(id) on delete restrict,
  battle_type text not null check (battle_type in ('field', 'assault')),
  outcome text not null
    check (outcome in ('attacker_broken', 'defender_broken', 'inconclusive')),
  attacker_losses integer not null check (attacker_losses >= 0),
  defender_losses integer not null check (defender_losses >= 0),
  state_changes jsonb not null default '[]'::jsonb
    check (jsonb_typeof(state_changes) = 'array'),
  source_event_id bigint references public.game_events(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (world_state_id, turn_number, attacker_formation_id, defender_formation_id),
  check (attacker_formation_id <> defender_formation_id)
);

create table if not exists public.military_sieges (
  id bigint generated always as identity primary key,
  world_state_id smallint not null default 1
    references public.world_state(id) on delete restrict,
  location_id smallint not null
    references public.playable_locations(id) on delete restrict,
  besieger_formation_id bigint not null
    references public.military_formations(id) on delete restrict,
  defender_house_id bigint references public.houses(id) on delete set null,
  status text not null default 'invested'
    check (status in ('invested', 'lifted', 'relieved', 'surrendered', 'captured', 'unknown')),
  turns_invested integer not null default 0 check (turns_invested >= 0),
  supply_status text not null default 'unknown'
    check (supply_status in ('supplied', 'short', 'cut_off', 'unknown')),
  progress numeric(5, 2)
    check (progress is null or progress between 0 and 100),
  started_turn integer not null check (started_turn > 0),
  ended_turn integer,
  source_event_id bigint references public.game_events(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ended_turn is null or ended_turn >= started_turn)
);

create unique index if not exists military_sieges_one_invested_per_formation_uidx
  on public.military_sieges (besieger_formation_id)
  where status = 'invested';
create unique index if not exists military_sieges_one_invested_per_location_uidx
  on public.military_sieges (location_id)
  where status = 'invested';

create table if not exists public.military_formation_history (
  id bigint generated always as identity primary key,
  formation_id bigint not null
    references public.military_formations(id) on delete restrict,
  world_state_id smallint not null default 1
    references public.world_state(id) on delete restrict,
  turn_number integer not null check (turn_number >= 0),
  changed_by_character_id integer
    references public.playable_characters(id) on delete set null,
  change_type text not null check (length(trim(change_type)) > 0),
  old_state jsonb,
  new_state jsonb,
  source_event_id bigint references public.game_events(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.military_action_outcomes (
  id bigint generated always as identity primary key,
  world_state_id smallint not null default 1
    references public.world_state(id) on delete restrict,
  turn_number integer not null check (turn_number > 0),
  actor_character_id integer not null
    references public.playable_characters(id) on delete restrict,
  operation text not null check (length(trim(operation)) > 0),
  action_data jsonb not null check (jsonb_typeof(action_data) = 'object'),
  resolution_plan jsonb not null check (jsonb_typeof(resolution_plan) = 'object'),
  order_accepted boolean not null,
  execution_status text not null
    check (execution_status in (
      'not_attempted', 'attempted', 'executed', 'partially_executed',
      'failed', 'resisted', 'delayed'
    )),
  consequence text not null,
  state_changes jsonb not null default '[]'::jsonb
    check (jsonb_typeof(state_changes) = 'array'),
  source_event_id bigint references public.game_events(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (world_state_id, turn_number, actor_character_id)
);

alter table public.gameplay_turn_orders
  add column if not exists military_outcome jsonb;
alter table public.gameplay_npc_orders
  add column if not exists military_outcome jsonb;

create or replace function public.record_military_formation_history()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  actor_id integer;
  turn_number integer;
begin
  actor_id := nullif(current_setting('app.military_actor_id', true), '')::integer;
  select world.turn_number into turn_number
  from public.world_state as world
  where world.id = new.world_state_id;
  insert into public.military_formation_history (
    formation_id, world_state_id, turn_number, changed_by_character_id,
    change_type, old_state, new_state
  )
  values (
    new.id, new.world_state_id, coalesce(turn_number, new.updated_turn),
    actor_id,
    case when tg_op = 'INSERT' then 'raised' else 'updated' end,
    case when tg_op = 'INSERT' then null else to_jsonb(old) end,
    to_jsonb(new)
  );
  return new;
end
$$;

drop trigger if exists record_military_formation_history_trigger
  on public.military_formations;
create trigger record_military_formation_history_trigger
after insert or update on public.military_formations
for each row execute function public.record_military_formation_history();

create or replace function public.create_formation_from_ready_muster()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  formation_id bigint;
begin
  if new.status <> 'ready' or (
    tg_op = 'UPDATE' and old.status = 'ready'
  ) then
    return new;
  end if;
  if exists (
    select 1 from public.military_formations as formation
    where formation.source_muster_order_id = new.id
  ) then
    return new;
  end if;
  perform set_config('app.military_actor_id', new.requested_by_character_id::text, true);
  insert into public.military_formations (
    world_state_id, source_muster_order_id, formation_name, formation_type,
    house_id, allegiance_house_id, region_id, location_id, troop_strength,
    composition, composition_status, morale, readiness_status, status,
    supply_units, provisions_days, is_public, created_turn, updated_turn
  )
  values (
    new.world_state_id, new.id, 'Mustered force ' || new.id, 'levy',
    new.house_id, new.house_id, new.region_id, new.assembly_location_id,
    new.force_size, '{}'::jsonb, 'unknown', null, 'unknown', 'available',
    null, null, false, new.created_turn, new.created_turn + 1
  )
  on conflict (source_muster_order_id) do nothing
  returning id into formation_id;
  return new;
end
$$;

drop trigger if exists create_formation_from_ready_muster_trigger
  on public.game_muster_orders;
create trigger create_formation_from_ready_muster_trigger
after insert or update of status on public.game_muster_orders
for each row execute function public.create_formation_from_ready_muster();

-- Existing completed muster orders are actual raised forces; potential estimates
-- and incomplete orders are deliberately excluded.
insert into public.military_formations (
  world_state_id, source_muster_order_id, formation_name, formation_type,
  house_id, allegiance_house_id, region_id, location_id, troop_strength,
  composition, composition_status, morale, readiness_status, status,
  supply_units, provisions_days, is_public, created_turn, updated_turn
)
select
  muster.world_state_id, muster.id, 'Mustered force ' || muster.id, 'levy',
  muster.house_id, muster.house_id, muster.region_id, muster.assembly_location_id,
  muster.force_size, '{}'::jsonb, 'unknown', null, 'unknown', 'available',
  null, null, false, muster.created_turn, world.turn_number
from public.game_muster_orders as muster
join public.world_state as world on world.id = muster.world_state_id
where muster.status = 'ready'
on conflict (source_muster_order_id) do nothing;

create or replace function public.resolve_military_actions_for_turn()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  order_row record;
  movement_row record;
  actor_house_id bigint;
  formation public.military_formations%rowtype;
  target_formation public.military_formations%rowtype;
  route public.travel_route_options%rowtype;
  effect_row record;
  attacker_effect jsonb;
  defender_effect jsonb;
  effect_value jsonb;
  resolution_plan jsonb;
  v_state_changes jsonb;
  previous_state jsonb;
  resulting_state jsonb;
  outcome_id bigint;
  movement_id bigint;
  battle_id bigint;
  siege_id bigint;
  planned_result text;
  v_execution_status text;
  v_consequence text;
  effects_count integer;
  attacker_losses integer;
  defender_losses integer;
  battle_outcome text;
  target_house_id bigint;
  location_id bigint;
  actor_id integer;
begin
  if new.turn_number <= old.turn_number then
    return new;
  end if;
  perform set_config('app.military_actor_id', '', true);

  -- Only movements that existed before this turn advance. A new march cannot
  -- arrive in the same resolution in which it was ordered.
  for movement_row in
    select movement.id, movement.formation_id, movement.destination_location_id,
      movement.duration_days, movement.elapsed_days
    from public.military_movements as movement
    where movement.world_state_id = new.id
      and movement.status = 'in_progress'
      and movement.departure_turn < new.turn_number
    for update
  loop
    update public.military_movements as movement
    set elapsed_days = movement.elapsed_days + 7,
        status = case
          when movement.elapsed_days + 7 >= movement.duration_days then 'arrived'
          else 'in_progress'
        end,
        arrival_turn = case
          when movement.elapsed_days + 7 >= movement.duration_days then new.turn_number
          else null
        end,
        updated_at = now()
    where movement.id = movement_row.id;
    if movement_row.elapsed_days + 7 >= movement_row.duration_days then
      update public.military_formations as force
      set location_id = movement_row.destination_location_id,
          region_id = location.world_region_id,
          status = 'available',
          readiness_status = case
            when force.readiness_status = 'unknown' then 'unknown'
            else 'exhausted'
          end,
          updated_turn = new.turn_number,
          updated_at = now()
      from public.playable_locations as location
      where force.id = movement_row.formation_id
        and location.id = movement_row.destination_location_id;
    end if;
  end loop;

  for order_row in
    select orders.character_id as actor_id,
      orders.action_data -> 0 as action,
      orders.resolution_status, orders.resolution_note,
      orders.military_outcome as resolution_outcome
    from public.gameplay_turn_orders as orders
    where orders.world_state_id = new.id
      and orders.turn_number = new.turn_number
      and orders.resolution_status in ('accepted', 'rejected')
    union all
    select orders.character_id as actor_id,
      orders.action_data -> 0 as action,
      orders.resolution_status, orders.resolution_note,
      orders.military_outcome as resolution_outcome
    from public.gameplay_npc_orders as orders
    where orders.world_state_id = new.id
      and orders.turn_number = new.turn_number
      and orders.resolution_status in ('accepted', 'rejected')
  loop
    if order_row.action is null
      or order_row.action ->> 'type' is distinct from 'military_action' then
      continue;
    end if;
    outcome_id := null;
    insert into public.military_action_outcomes (
      world_state_id, turn_number, actor_character_id, operation,
      action_data, resolution_plan, order_accepted, execution_status,
      consequence, state_changes
    )
    values (
      new.id, new.turn_number, order_row.actor_id,
      order_row.action ->> 'operation', order_row.action,
      coalesce(order_row.resolution_outcome, '{}'::jsonb),
      order_row.resolution_status = 'accepted',
      'attempted', 'The military order was attempted; its result is unresolved.',
      '[]'::jsonb
    )
    on conflict (world_state_id, turn_number, actor_character_id) do nothing
    returning id into outcome_id;
    if outcome_id is null then
      continue;
    end if;
    if order_row.resolution_status <> 'accepted' then
      update public.military_action_outcomes
      set execution_status = 'failed',
          consequence = 'The military order was not accepted; no military effect was applied.'
      where id = outcome_id;
      continue;
    end if;

    resolution_plan := order_row.resolution_outcome;
    planned_result := resolution_plan ->> 'result';
    if planned_result is null
      or planned_result not in (
        'executed', 'partially_executed', 'attempted', 'failed', 'resisted', 'delayed'
      )
      or nullif(trim(resolution_plan ->> 'consequence'), '') is null
      or jsonb_typeof(resolution_plan -> 'effects') is distinct from 'array' then
      update public.military_action_outcomes
      set execution_status = 'failed',
          consequence = 'The order had no valid contextual military resolution plan.'
      where id = outcome_id;
      continue;
    end if;
    if planned_result not in ('executed', 'partially_executed') then
      update public.military_action_outcomes
      set execution_status = planned_result,
          consequence = (resolution_plan ->> 'consequence')
            || ' No proposed military state change was committed.'
      where id = outcome_id;
      continue;
    end if;

    if exists (
      select 1
      from (
        select orders.character_id as peer_actor_id,
          orders.action_data -> 0 as peer_action
        from public.gameplay_turn_orders as orders
        where orders.world_state_id = new.id
          and orders.turn_number = new.turn_number
          and orders.resolution_status = 'accepted'
        union all
        select orders.character_id as peer_actor_id,
          orders.action_data -> 0 as peer_action
        from public.gameplay_npc_orders as orders
        where orders.world_state_id = new.id
          and orders.turn_number = new.turn_number
          and orders.resolution_status = 'accepted'
      ) as peer
      where peer.peer_actor_id <> order_row.actor_id
        and peer.peer_action ->> 'type' = 'military_action'
        and (
          (peer.peer_action ->> 'formationId' is not null
            and peer.peer_action ->> 'formationId' in (
              order_row.action ->> 'formationId',
              order_row.action ->> 'targetFormationId'
            ))
          or
          (peer.peer_action ->> 'targetFormationId' is not null
            and peer.peer_action ->> 'targetFormationId' in (
              order_row.action ->> 'formationId',
              order_row.action ->> 'targetFormationId'
            ))
          or (
            peer.peer_action ->> 'operation' in ('invest_siege', 'end_siege')
            and order_row.action ->> 'operation' in ('invest_siege', 'end_siege')
            and peer.peer_action ->> 'targetLocationId' =
              order_row.action ->> 'targetLocationId'
          )
        )
    ) then
      update public.military_action_outcomes
      set execution_status = 'resisted',
          consequence = 'A simultaneous order targets the same formation or siege; conflicting operations were withheld without order-list priority.'
      where id = outcome_id;
      continue;
    end if;

    v_state_changes := '[]'::jsonb;
    v_execution_status := 'failed';
    v_consequence := 'The military order could not be completed from the current formation state.';
    actor_id := order_row.actor_id;
    perform set_config('app.military_actor_id', actor_id::text, true);
    select coalesce(character.current_house_id, character.starting_house_id)
    into actor_house_id
    from public.playable_characters as character
    where character.id = actor_id;

    formation := null;
    target_formation := null;
    if order_row.action ->> 'formationId' is not null then
      select * into formation
      from public.military_formations as force
      where force.id = (order_row.action ->> 'formationId')::bigint
      for update;
    end if;
    if order_row.action ->> 'targetFormationId' is not null then
      select * into target_formation
      from public.military_formations as force
      where force.id = (order_row.action ->> 'targetFormationId')::bigint
      for update;
    end if;
    select count(*) into effects_count
    from jsonb_array_elements(resolution_plan -> 'effects');

    case
      when order_row.action ->> 'operation' in ('march', 'retreat') then
        if formation.id is not null
          and formation.status = 'available'
          and formation.location_id is not null
          and order_row.action ->> 'targetLocationId' is not null
          and order_row.action ->> 'routeOptionId' is not null then
          select * into route
          from public.travel_route_options as option
          where option.id = (order_row.action ->> 'routeOptionId')::bigint
            and option.catalog_status = 'available'
            and option.large_army_days is not null
            and not exists (
              select 1
              from public.travel_route_option_legs as leg
              join public.travel_route_edges as edge
                on edge.id = leg.route_edge_id
              where leg.route_option_id = option.id
                and (
                  edge.availability_status is distinct from 'open'
                  or edge.is_blockaded is true
                  or edge.is_destroyed is true
                  or edge.seasonal_status = 'closed'
                )
            )
            and option.origin_location_id = formation.location_id
            and option.destination_location_id =
              (order_row.action ->> 'targetLocationId')::smallint;
          if found and effects_count = 1 then
            select item.value into effect_value
            from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
            where item.value ->> 'type' = 'formation'
              and (item.value ->> 'formationId')::bigint = formation.id
              and item.value ->> 'status' = case
                when order_row.action ->> 'operation' = 'retreat' then 'retreating'
                else 'marching'
              end
              and (item.value ->> 'troopStrength')::integer = formation.troop_strength
              and item.value ->> 'allegianceHouseId' is not distinct from
                case when formation.allegiance_house_id is null
                  then 'null' else formation.allegiance_house_id::text end;
            if found then
              update public.military_formations as force
              set status = case when order_row.action ->> 'operation' = 'retreat'
                then 'retreating' else 'marching' end,
                readiness_status = 'committed',
                updated_turn = new.turn_number,
                updated_at = now()
              where force.id = formation.id;
              insert into public.military_movements (
                world_state_id, formation_id, route_option_id,
                origin_location_id, destination_location_id, duration_days,
                elapsed_days, departure_turn, status, state_note
              )
              values (
                new.id, formation.id, route.id, formation.location_id,
                (order_row.action ->> 'targetLocationId')::smallint,
                route.large_army_days, 0, new.turn_number,
                'in_progress', nullif(order_row.action ->> 'details', '')
              )
              returning id into movement_id;
              v_state_changes := jsonb_build_array(jsonb_build_object(
                'type', 'movement',
                'id', movement_id,
                'formationId', formation.id,
                'previousLocationId', formation.location_id,
                'destinationLocationId', (order_row.action ->> 'targetLocationId')::smallint,
                'durationDays', route.large_army_days,
                'status', 'in_progress'
              ));
              v_consequence := 'The formation began moving on the recorded large-army route; it remains at its origin until arrival.';
              v_execution_status := 'executed';
            end if;
          end if;
        end if;

      when order_row.action ->> 'operation' = 'appoint_commander' then
        if formation.id is not null
          and formation.status = 'available'
          and order_row.action ->> 'targetCharacterId' is not null
          and exists (
            select 1 from public.playable_characters as character
            where character.id = (order_row.action ->> 'targetCharacterId')::integer
          )
          and effects_count = 1 then
          select item.value into effect_value
          from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
          where item.value ->> 'type' = 'formation'
            and (item.value ->> 'formationId')::bigint = formation.id
            and item.value ->> 'commanderCharacterId' =
              order_row.action ->> 'targetCharacterId'
            and (item.value ->> 'troopStrength')::integer = formation.troop_strength
            and item.value ->> 'status' = formation.status;
          if found then
            previous_state := jsonb_build_object(
              'commanderCharacterId', formation.commander_character_id
            );
            update public.military_formations as force
            set commander_character_id =
                  (order_row.action ->> 'targetCharacterId')::integer,
                updated_turn = new.turn_number,
                updated_at = now()
            where force.id = formation.id;
            v_state_changes := jsonb_build_array(jsonb_build_object(
              'type', 'commander',
              'formationId', formation.id,
              'previousState', previous_state,
              'resultingState', jsonb_build_object(
                'commanderCharacterId', (order_row.action ->> 'targetCharacterId')::integer
              )
            ));
            v_execution_status := 'executed';
            v_consequence := 'The proposed commander was appointed to the formation.';
          end if;
        end if;

      when order_row.action ->> 'operation' = 'transfer_allegiance' then
        if formation.id is not null
          and formation.status = 'available'
          and order_row.action ->> 'targetHouseId' is not null
          and exists (
            select 1 from public.houses as house
            where house.id = (order_row.action ->> 'targetHouseId')::bigint
          )
          and effects_count = 1 then
          select item.value into effect_value
          from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
          where item.value ->> 'type' = 'formation'
            and (item.value ->> 'formationId')::bigint = formation.id
            and item.value ->> 'allegianceHouseId' =
              order_row.action ->> 'targetHouseId'
            and (item.value ->> 'troopStrength')::integer = formation.troop_strength
            and item.value ->> 'status' = formation.status;
          if found then
            previous_state := jsonb_build_object(
              'allegianceHouseId', formation.allegiance_house_id
            );
            update public.military_formations as force
            set allegiance_house_id = (order_row.action ->> 'targetHouseId')::bigint,
                updated_turn = new.turn_number,
                updated_at = now()
            where force.id = formation.id;
            v_state_changes := jsonb_build_array(jsonb_build_object(
              'type', 'allegiance',
              'formationId', formation.id,
              'previousState', previous_state,
              'resultingState', jsonb_build_object(
                'allegianceHouseId', (order_row.action ->> 'targetHouseId')::bigint
              )
            ));
            v_execution_status := 'executed';
            v_consequence := 'The formation allegiance changed as recorded; its original house ownership remains unchanged.';
          end if;
        end if;

      when order_row.action ->> 'operation' = 'disband' then
        if formation.id is not null
          and formation.status = 'available'
          and effects_count = 1 then
          select item.value into effect_value
          from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
          where item.value ->> 'type' = 'formation'
            and (item.value ->> 'formationId')::bigint = formation.id
            and (item.value ->> 'troopStrength')::integer = 0
            and item.value ->> 'status' = 'disbanded';
          if found then
            previous_state := to_jsonb(formation);
            update public.military_formations as force
            set troop_strength = 0, status = 'disbanded',
                readiness_status = 'unknown',
                updated_turn = new.turn_number, updated_at = now()
            where force.id = formation.id;
            v_state_changes := jsonb_build_array(jsonb_build_object(
              'type', 'formation',
              'id', formation.id,
              'previousState', previous_state,
              'resultingState', (select to_jsonb(force) from public.military_formations as force
                where force.id = formation.id)
            ));
            v_execution_status := 'executed';
            v_consequence := 'The formation was disbanded; its troops are no longer available as a military formation.';
          end if;
        end if;

      when order_row.action ->> 'operation' = 'split' then
        if formation.id is not null
          and formation.status = 'available'
          and order_row.action ->> 'troopStrength' is not null
          and (order_row.action ->> 'troopStrength')::integer < formation.troop_strength
          and (order_row.action ->> 'troopStrength')::integer > 0
          and effects_count = 1 then
          select item.value into effect_value
          from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
          where item.value ->> 'type' = 'formation'
            and (item.value ->> 'formationId')::bigint = formation.id
            and (item.value ->> 'troopStrength')::integer =
              formation.troop_strength - (order_row.action ->> 'troopStrength')::integer;
          if found then
            previous_state := to_jsonb(formation);
            update public.military_formations as force
            set troop_strength = (effect_value ->> 'troopStrength')::integer,
                composition = '{}'::jsonb,
                composition_status = 'unknown',
                updated_turn = new.turn_number, updated_at = now()
            where force.id = formation.id;
            insert into public.military_formations (
              world_state_id, formation_name, formation_type, house_id,
              allegiance_house_id, region_id, location_id, troop_strength,
              composition, composition_status, morale, readiness_status, status,
              supply_units, provisions_days, is_public, created_turn, updated_turn
            )
            values (
              formation.world_state_id,
              coalesce(nullif(order_row.action ->> 'details', ''),
                formation.formation_name || ' division'),
              formation.formation_type, formation.house_id,
              formation.allegiance_house_id, formation.region_id,
              formation.location_id,
              (order_row.action ->> 'troopStrength')::integer,
              '{}'::jsonb, 'unknown', null, 'unknown', 'available',
              null, null, formation.is_public, new.turn_number, new.turn_number
            )
            returning id into movement_id;
            v_state_changes := jsonb_build_array(jsonb_build_object(
              'type', 'formation_split',
              'sourceFormationId', formation.id,
              'newFormationId', movement_id,
              'previousStrength', formation.troop_strength,
              'remainingStrength', formation.troop_strength -
                (order_row.action ->> 'troopStrength')::integer,
              'dividedStrength', (order_row.action ->> 'troopStrength')::integer
            ));
            v_execution_status := 'executed';
            v_consequence := 'The formation was divided; the new unit has unknown composition, morale, command, and supplies.';
          end if;
        end if;

      when order_row.action ->> 'operation' = 'merge' then
        if formation.id is not null and target_formation.id is not null
          and formation.id <> target_formation.id
          and formation.status = 'available'
          and target_formation.status = 'available'
          and formation.allegiance_house_id = target_formation.allegiance_house_id
          and formation.location_id is not null
          and formation.location_id = target_formation.location_id
          and effects_count = 2 then
          select item.value into attacker_effect
          from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
          where (item.value ->> 'formationId')::bigint = formation.id
            and (item.value ->> 'troopStrength')::integer = 0
            and item.value ->> 'status' = 'disbanded';
          select item.value into defender_effect
          from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
          where (item.value ->> 'formationId')::bigint = target_formation.id
            and (item.value ->> 'troopStrength')::bigint =
              formation.troop_strength + target_formation.troop_strength;
          if attacker_effect is not null and defender_effect is not null then
            previous_state := jsonb_build_array(
              jsonb_build_object('formationId', formation.id, 'state', to_jsonb(formation)),
              jsonb_build_object('formationId', target_formation.id, 'state', to_jsonb(target_formation))
            );
            update public.military_formations as force
            set troop_strength = (defender_effect ->> 'troopStrength')::integer,
                morale = null,
                composition = '{}'::jsonb,
                composition_status = 'unknown',
                supply_units = case
                  when force.supply_units is null or formation.supply_units is null then null
                  else force.supply_units + formation.supply_units
                end,
                provisions_days = null,
                readiness_status = 'unknown',
                updated_turn = new.turn_number, updated_at = now()
            where force.id = target_formation.id;
            update public.military_formations as force
            set troop_strength = 0, status = 'disbanded',
                updated_turn = new.turn_number, updated_at = now()
            where force.id = formation.id;
            resulting_state := jsonb_build_array(
              jsonb_build_object('formationId', formation.id,
                'state', (select to_jsonb(force) from public.military_formations as force
                  where force.id = formation.id)),
              jsonb_build_object('formationId', target_formation.id,
                'state', (select to_jsonb(force) from public.military_formations as force
                  where force.id = target_formation.id))
            );
            v_state_changes := jsonb_build_array(jsonb_build_object(
              'type', 'formation_merge',
              'sourceFormationId', formation.id,
              'targetFormationId', target_formation.id,
              'previousState', previous_state,
              'resultingState', resulting_state
            ));
            v_execution_status := 'executed';
            v_consequence := 'The co-located formations merged without duplicating troops; composition, morale, and provisions are unknown.';
          end if;
        end if;

      when order_row.action ->> 'operation' in ('attack', 'assault') then
        if formation.id is not null and target_formation.id is not null
          and formation.id <> target_formation.id
          and formation.location_id is not null
          and formation.location_id = target_formation.location_id
          and formation.status = 'available'
          and target_formation.status = 'available'
          and formation.allegiance_house_id is distinct from
            target_formation.allegiance_house_id
          and (order_row.action ->> 'operation' <> 'assault'
            or exists (
              select 1 from public.military_sieges as siege
              where siege.location_id = formation.location_id
                and siege.besieger_formation_id = formation.id
                and siege.status = 'invested'
            ))
          and effects_count = 2 then
          select item.value into attacker_effect
          from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
          where item.value ->> 'type' = 'formation'
            and (item.value ->> 'formationId')::bigint = formation.id;
          select item.value into defender_effect
          from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
          where item.value ->> 'type' = 'formation'
            and (item.value ->> 'formationId')::bigint = target_formation.id;
          if attacker_effect is not null and defender_effect is not null
            and (attacker_effect ->> 'troopStrength')::integer <= formation.troop_strength
            and (defender_effect ->> 'troopStrength')::integer <= target_formation.troop_strength
            and (attacker_effect ->> 'troopStrength')::integer >= 0
            and (defender_effect ->> 'troopStrength')::integer >= 0
            and attacker_effect ->> 'status' = case
              when (attacker_effect ->> 'troopStrength')::integer = 0 then 'destroyed'
              else 'available'
            end
            and defender_effect ->> 'status' = case
              when (defender_effect ->> 'troopStrength')::integer = 0 then 'destroyed'
              else 'available'
            end
            and (attacker_effect ->> 'allegianceHouseId') is not distinct from
              case when formation.allegiance_house_id is null then 'null'
                else formation.allegiance_house_id::text end
            and (defender_effect ->> 'allegianceHouseId') is not distinct from
              case when target_formation.allegiance_house_id is null then 'null'
                else target_formation.allegiance_house_id::text end then
            attacker_losses := formation.troop_strength -
              (attacker_effect ->> 'troopStrength')::integer;
            defender_losses := target_formation.troop_strength -
              (defender_effect ->> 'troopStrength')::integer;
            battle_outcome := case
              when (attacker_effect ->> 'troopStrength')::integer = 0 then 'attacker_broken'
              when (defender_effect ->> 'troopStrength')::integer = 0 then 'defender_broken'
              else 'inconclusive'
            end;
            previous_state := jsonb_build_array(
              jsonb_build_object('formationId', formation.id, 'state', to_jsonb(formation)),
              jsonb_build_object('formationId', target_formation.id, 'state', to_jsonb(target_formation))
            );
            update public.military_formations as force
            set troop_strength = (attacker_effect ->> 'troopStrength')::integer,
                morale = (attacker_effect ->> 'morale')::numeric,
                readiness_status = attacker_effect ->> 'readinessStatus',
                status = case
                  when (attacker_effect ->> 'troopStrength')::integer = 0 then 'destroyed'
                  else attacker_effect ->> 'status'
                end,
                updated_turn = new.turn_number, updated_at = now()
            where force.id = formation.id;
            update public.military_formations as force
            set troop_strength = (defender_effect ->> 'troopStrength')::integer,
                morale = (defender_effect ->> 'morale')::numeric,
                readiness_status = defender_effect ->> 'readinessStatus',
                status = case
                  when (defender_effect ->> 'troopStrength')::integer = 0 then 'destroyed'
                  else defender_effect ->> 'status'
                end,
                updated_turn = new.turn_number, updated_at = now()
            where force.id = target_formation.id;
            resulting_state := jsonb_build_array(
              jsonb_build_object('formationId', formation.id,
                'state', (select to_jsonb(force) from public.military_formations as force
                  where force.id = formation.id)),
              jsonb_build_object('formationId', target_formation.id,
                'state', (select to_jsonb(force) from public.military_formations as force
                  where force.id = target_formation.id))
            );
            insert into public.military_battles (
              world_state_id, turn_number, location_id,
              attacker_formation_id, defender_formation_id, battle_type,
              outcome, attacker_losses, defender_losses, state_changes
            )
            values (
              new.id, new.turn_number, formation.location_id,
              formation.id, target_formation.id,
              case when order_row.action ->> 'operation' = 'assault'
                then 'assault' else 'field' end,
              battle_outcome, attacker_losses, defender_losses,
              jsonb_build_array(jsonb_build_object(
                'previousState', previous_state,
                'resultingState', resulting_state
              ))
            )
            returning id into battle_id;
            v_state_changes := jsonb_build_array(jsonb_build_object(
              'type', 'battle',
              'id', battle_id,
              'outcome', battle_outcome,
              'attackerLosses', attacker_losses,
              'defenderLosses', defender_losses,
              'formations', resulting_state
            ));
            v_execution_status := case
              when attacker_losses + defender_losses > 0 then 'executed'
              else 'attempted'
            end;
            v_consequence := case battle_outcome
              when 'attacker_broken' then 'The attacking formation was broken; the recorded combat state does not establish territorial control.'
              when 'defender_broken' then 'The defending formation was broken; territorial control remains unchanged pending surrender or a separately validated occupation.'
              else 'The formations engaged; the recorded casualties and morale changes do not establish territorial control.'
            end;
          end if;
        end if;

      when order_row.action ->> 'operation' = 'invest_siege' then
        if formation.id is not null
          and formation.status = 'available'
          and formation.location_id =
            (order_row.action ->> 'targetLocationId')::smallint
          and exists (
            select 1 from public.house_location_relations as control
            where control.location_id =
                (order_row.action ->> 'targetLocationId')::bigint
              and control.relation_type = 'current_control'
              and control.house_id is distinct from formation.allegiance_house_id
          )
          and not exists (
            select 1 from public.military_sieges as siege
            where siege.location_id =
                (order_row.action ->> 'targetLocationId')::smallint
              and siege.status = 'invested'
          )
          and effects_count = 1 then
          select item.value into effect_value
          from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
          where item.value ->> 'type' = 'formation'
            and (item.value ->> 'formationId')::bigint = formation.id
            and item.value ->> 'status' = 'besieging'
            and (item.value ->> 'troopStrength')::integer = formation.troop_strength;
          if found then
            previous_state := to_jsonb(formation);
            update public.military_formations as force
            set status = 'besieging', readiness_status = 'committed',
                updated_turn = new.turn_number, updated_at = now()
            where force.id = formation.id;
            insert into public.military_sieges (
              world_state_id, location_id, besieger_formation_id,
              defender_house_id, status, turns_invested, supply_status,
              progress, started_turn
            )
            select new.id, location.id, formation.id, control.house_id,
              'invested', 0, 'unknown', null, new.turn_number
            from public.playable_locations as location
            left join public.house_location_relations as control
              on control.location_id = location.id
              and control.relation_type = 'current_control'
            where location.id = (order_row.action ->> 'targetLocationId')::smallint
            on conflict do nothing
            returning id into siege_id;
            if siege_id is not null then
              resulting_state := (
                select to_jsonb(force) from public.military_formations as force
                where force.id = formation.id
              );
              v_state_changes := jsonb_build_array(jsonb_build_object(
                'type', 'siege',
                'id', siege_id,
                'locationId', formation.location_id,
                'status', 'invested',
                'supplyStatus', 'unknown',
                'progress', null,
                'previousFormationState', previous_state,
                'resultingFormationState', resulting_state
              ));
              v_execution_status := 'executed';
              v_consequence := 'The formation invested the location. Siege progress and defenders remain unknown until supported by recorded facts.';
            end if;
          end if;
        end if;

      when order_row.action ->> 'operation' = 'end_siege' then
        if formation.id is not null and formation.status = 'besieging'
          and formation.location_id =
            (order_row.action ->> 'targetLocationId')::smallint
          and effects_count = 1 then
          select item.value into effect_value
          from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
          where item.value ->> 'type' = 'formation'
            and (item.value ->> 'formationId')::bigint = formation.id
            and item.value ->> 'status' = 'available'
            and (item.value ->> 'troopStrength')::integer = formation.troop_strength
            and item.value ->> 'allegianceHouseId' is not distinct from
              case when formation.allegiance_house_id is null
                then 'null' else formation.allegiance_house_id::text end;
          if found then
            previous_state := jsonb_build_object(
              'formation', to_jsonb(formation),
              'siege', (
                select to_jsonb(siege) from public.military_sieges as siege
                where siege.location_id = formation.location_id
                  and siege.besieger_formation_id = formation.id
                  and siege.status = 'invested'
              )
            );
            update public.military_sieges as siege
            set status = 'lifted', ended_turn = new.turn_number, updated_at = now()
            where siege.location_id = formation.location_id
              and siege.besieger_formation_id = formation.id
              and siege.status = 'invested';
            if found then
              update public.military_formations as force
              set status = 'available', readiness_status = 'exhausted',
                  updated_turn = new.turn_number, updated_at = now()
              where force.id = formation.id;
              resulting_state := jsonb_build_object(
                'formation', (
                  select to_jsonb(force) from public.military_formations as force
                  where force.id = formation.id
                ),
                'siege', (
                  select to_jsonb(siege) from public.military_sieges as siege
                  where siege.location_id = formation.location_id
                    and siege.besieger_formation_id = formation.id
                )
              );
              v_state_changes := jsonb_build_array(jsonb_build_object(
                'type', 'siege',
                'locationId', formation.location_id,
                'status', 'lifted',
                'previousState', previous_state,
                'resultingState', resulting_state
              ));
              v_execution_status := 'executed';
              v_consequence := 'The siege was lifted; territorial control did not change.';
            end if;
          end if;
        end if;

      when order_row.action ->> 'operation' = 'surrender' then
        if formation.id is not null and target_formation.id is not null
          and formation.status in ('available', 'besieging', 'engaged')
          and target_formation.location_id = formation.location_id
          and target_formation.status in ('available', 'besieging')
          and effects_count = 1 then
          select item.value into effect_value
          from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
          where item.value ->> 'type' = 'formation'
            and (item.value ->> 'formationId')::bigint = formation.id
            and item.value ->> 'status' = 'surrendered'
            and (item.value ->> 'troopStrength')::integer = formation.troop_strength;
          if found and exists (
            select 1 from public.military_sieges as siege
            where siege.location_id = formation.location_id
              and siege.besieger_formation_id = target_formation.id
              and siege.status = 'invested'
          ) then
            previous_state := to_jsonb(formation);
            update public.military_formations as force
            set status = 'surrendered', readiness_status = 'committed',
                updated_turn = new.turn_number, updated_at = now()
            where force.id = formation.id;
            update public.military_sieges as siege
            set status = 'surrendered', ended_turn = new.turn_number, updated_at = now()
            where siege.location_id = formation.location_id
              and siege.besieger_formation_id = target_formation.id
              and siege.status = 'invested';
            target_house_id := target_formation.allegiance_house_id;
            select control.house_id into actor_house_id
            from public.house_location_relations as control
            where control.location_id = formation.location_id
              and control.relation_type = 'current_control'
            order by control.id
            limit 1
            for update;
            if target_house_id is not null
              and actor_house_id is distinct from target_house_id then
              delete from public.house_location_relations as control
              where control.location_id = formation.location_id
                and control.relation_type = 'current_control';
              insert into public.house_location_relations (
                house_id, location_id, relation_type
              )
              values (
                target_house_id, formation.location_id, 'current_control'
              );
              insert into public.political_territorial_control_history (
                world_state_id, location_id, previous_house_id, new_house_id,
                changed_by_character_id, turn_number
              )
              values (
                new.id, formation.location_id, actor_house_id, target_house_id,
                actor_id, new.turn_number
              );
              v_state_changes := v_state_changes || jsonb_build_array(jsonb_build_object(
                'type', 'territorial_control',
                'locationId', formation.location_id,
                'previousHouseId', actor_house_id,
                'resultingHouseId', target_house_id
              ));
            end if;
            v_state_changes := v_state_changes || jsonb_build_array(jsonb_build_object(
              'type', 'surrender',
              'formationId', formation.id,
              'previousState', previous_state,
              'resultingState', jsonb_build_object(
                'status', 'surrendered',
                'troopStrength', formation.troop_strength
              )
            ));
            v_execution_status := 'executed';
            v_consequence := case when target_house_id is not null
              then 'The defenders surrendered to the besieging formation; recorded territorial control changed.'
              else 'The defenders surrendered; territorial control remains unchanged because the besieger has no recorded allegiance.'
            end;
          end if;
        end if;

      when order_row.action ->> 'operation' = 'resupply' then
        if formation.id is not null and target_formation.id is not null
          and formation.id <> target_formation.id
          and formation.location_id is not null
          and formation.location_id = target_formation.location_id
          and formation.supply_units is not null
          and target_formation.supply_units is not null
          and order_row.action ->> 'supplyUnits' is not null
          and (order_row.action ->> 'supplyUnits')::integer > 0
          and (order_row.action ->> 'supplyUnits')::integer <= formation.supply_units
          and effects_count = 2 then
          select item.value into attacker_effect
          from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
          where (item.value ->> 'formationId')::bigint = formation.id
            and (item.value ->> 'supplyUnits')::integer =
              formation.supply_units - (order_row.action ->> 'supplyUnits')::integer;
          select item.value into defender_effect
          from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
          where (item.value ->> 'formationId')::bigint = target_formation.id
            and (item.value ->> 'supplyUnits')::integer =
              target_formation.supply_units + (order_row.action ->> 'supplyUnits')::integer;
          if attacker_effect is not null and defender_effect is not null then
            previous_state := jsonb_build_array(
              jsonb_build_object('formationId', formation.id, 'state', to_jsonb(formation)),
              jsonb_build_object('formationId', target_formation.id, 'state', to_jsonb(target_formation))
            );
            update public.military_formations as force
            set supply_units = (attacker_effect ->> 'supplyUnits')::integer,
                updated_turn = new.turn_number, updated_at = now()
            where force.id = formation.id;
            update public.military_formations as force
            set supply_units = (defender_effect ->> 'supplyUnits')::integer,
                updated_turn = new.turn_number, updated_at = now()
            where force.id = target_formation.id;
            resulting_state := jsonb_build_array(
              jsonb_build_object('formationId', formation.id,
                'state', (select to_jsonb(force) from public.military_formations as force
                  where force.id = formation.id)),
              jsonb_build_object('formationId', target_formation.id,
                'state', (select to_jsonb(force) from public.military_formations as force
                  where force.id = target_formation.id))
            );
            v_state_changes := jsonb_build_array(jsonb_build_object(
              'type', 'supply_transfer',
              'sourceFormationId', formation.id,
              'targetFormationId', target_formation.id,
              'supplyUnits', (order_row.action ->> 'supplyUnits')::integer,
              'previousState', previous_state,
              'resultingState', resulting_state
            ));
            v_execution_status := 'executed';
            v_consequence := 'Known supply units were transferred between co-located formations without creating new supplies.';
          end if;
        end if;

      else
        v_execution_status := 'failed';
        v_consequence := 'The military operation is not supported.';
    end case;

    if v_execution_status = 'executed'
      and planned_result = 'partially_executed' then
      v_execution_status := 'partially_executed';
    end if;
    update public.military_action_outcomes
    set execution_status = v_execution_status,
        consequence = v_consequence,
        state_changes = v_state_changes
    where id = outcome_id;
  end loop;

  perform set_config('app.military_actor_id', '', true);
  return new;
end
$$;

drop trigger if exists resolve_military_actions_after_world_turn
  on public.world_state;
create trigger resolve_military_actions_after_world_turn
after update of turn_number on public.world_state
for each row execute function public.resolve_military_actions_for_turn();

create or replace function public.attach_military_action_event()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  update public.military_action_outcomes as outcome
  set source_event_id = new.event_id
  where outcome.world_state_id = new.world_state_id
    and outcome.turn_number = new.turn_number
    and outcome.source_event_id is null;
  update public.military_movements as movement
  set source_event_id = new.event_id
  where movement.world_state_id = new.world_state_id
    and movement.departure_turn = new.turn_number
    and movement.source_event_id is null;
  update public.military_battles as battle
  set source_event_id = new.event_id
  where battle.world_state_id = new.world_state_id
    and battle.turn_number = new.turn_number
    and battle.source_event_id is null;
  update public.military_sieges as siege
  set source_event_id = new.event_id
  where siege.world_state_id = new.world_state_id
    and siege.started_turn = new.turn_number
    and siege.source_event_id is null;
  update public.political_territorial_control_history as history
  set source_event_id = new.event_id
  where history.world_state_id = new.world_state_id
    and history.turn_number = new.turn_number
    and history.source_event_id is null;
  update public.military_formation_history as history
  set source_event_id = new.event_id
  where history.world_state_id = new.world_state_id
    and history.turn_number = new.turn_number
    and history.source_event_id is null;
  return new;
end
$$;

drop trigger if exists attach_military_action_event_trigger
  on public.gameplay_turn_resolutions;
create trigger attach_military_action_event_trigger
after insert on public.gameplay_turn_resolutions
for each row execute function public.attach_military_action_event();

alter table public.military_formations enable row level security;
alter table public.military_movements enable row level security;
alter table public.military_battles enable row level security;
alter table public.military_sieges enable row level security;
alter table public.military_formation_history enable row level security;
alter table public.military_action_outcomes enable row level security;

revoke all on public.military_formations, public.military_movements,
  public.military_battles, public.military_sieges,
  public.military_formation_history, public.military_action_outcomes
  from public, anon, authenticated;
grant select, insert, update, delete on public.military_formations,
  public.military_movements, public.military_battles, public.military_sieges,
  public.military_formation_history, public.military_action_outcomes to service_role;
grant usage, select on sequence public.military_formations_id_seq,
  public.military_movements_id_seq, public.military_battles_id_seq,
  public.military_sieges_id_seq, public.military_formation_history_id_seq,
  public.military_action_outcomes_id_seq to service_role;
revoke all on function public.record_military_formation_history()
  from public, anon, authenticated;
revoke all on function public.create_formation_from_ready_muster()
  from public, anon, authenticated;
revoke all on function public.resolve_military_actions_for_turn()
  from public, anon, authenticated;
revoke all on function public.attach_military_action_event()
  from public, anon, authenticated;

commit;
