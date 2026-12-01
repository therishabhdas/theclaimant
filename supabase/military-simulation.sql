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
  supply_capacity_units integer not null default 0
    check (supply_capacity_units >= 0),
  supply_status text not null default 'unknown'
    check (supply_status in ('supplied', 'short', 'unknown')),
  supply_shortage_days integer not null default 0
    check (supply_shortage_days >= 0),
  provisions_days numeric(12, 2)
    check (provisions_days is null or provisions_days >= 0),
  is_public boolean not null default false,
  source_event_id bigint references public.game_events(id) on delete set null,
  created_turn integer not null default 0 check (created_turn >= 0),
  updated_turn integer not null default 0 check (updated_turn >= created_turn),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.military_formations
  add column if not exists supply_capacity_units integer not null default 0
    check (supply_capacity_units >= 0),
  add column if not exists supply_status text not null default 'unknown'
    check (supply_status in ('supplied', 'short', 'unknown')),
  add column if not exists supply_shortage_days integer not null default 0
    check (supply_shortage_days >= 0);

alter table public.military_formations
  alter column provisions_days type numeric(12, 2);

alter table public.military_formations
  drop constraint if exists military_formations_provisions_days_check;
alter table public.military_formations
  add constraint military_formations_provisions_days_check
  check (provisions_days is null or provisions_days >= 0);

create table if not exists public.military_logistics_rules (
  world_state_id smallint primary key
    references public.world_state(id) on delete restrict,
  supply_units_per_thousand_troops_per_day numeric(8, 4) not null
    check (supply_units_per_thousand_troops_per_day > 0),
  carrying_capacity_days smallint not null
    check (carrying_capacity_days > 0),
  treasury_units_per_supply_unit numeric(12, 4) not null
    check (treasury_units_per_supply_unit > 0),
  shortage_attrition_per_day numeric(6, 5) not null
    check (shortage_attrition_per_day between 0 and 1),
  shortage_morale_loss_per_day numeric(5, 2) not null
    check (shortage_morale_loss_per_day between 0 and 100),
  source_note text not null,
  updated_at timestamptz not null default now()
);

insert into public.military_logistics_rules (
  world_state_id, supply_units_per_thousand_troops_per_day,
  carrying_capacity_days, treasury_units_per_supply_unit,
  shortage_attrition_per_day, shortage_morale_loss_per_day, source_note
)
values (
  1, 1, 14, 1, 0.01, 5,
  'Gameplay assumptions, not canonical facts. One supply unit provisions one thousand troops for one day; procurement spends one recorded house-treasury unit per supply unit.'
)
on conflict (world_state_id) do nothing;

create table if not exists public.military_combat_rules (
  world_state_id smallint primary key
    references public.world_state(id) on delete restrict,
  commander_factor numeric(5, 3) not null check (commander_factor >= 1),
  controlled_location_defense_factor numeric(5, 3) not null
    check (controlled_location_defense_factor >= 1),
  ready_factor numeric(5, 3) not null check (ready_factor > 0),
  exhausted_factor numeric(5, 3) not null check (exhausted_factor > 0),
  shortage_factor numeric(5, 3) not null check (shortage_factor > 0),
  victory_margin numeric(5, 3) not null check (victory_margin > 1),
  base_casualty_fraction numeric(6, 5) not null
    check (base_casualty_fraction between 0 and 1),
  differential_casualty_fraction numeric(6, 5) not null
    check (differential_casualty_fraction between 0 and 1),
  maximum_casualty_fraction numeric(6, 5) not null
    check (maximum_casualty_fraction between 0 and 1),
  winner_morale_loss numeric(5, 2) not null check (winner_morale_loss between 0 and 100),
  loser_morale_loss numeric(5, 2) not null check (loser_morale_loss between 0 and 100),
  stalemate_morale_loss numeric(5, 2) not null check (stalemate_morale_loss between 0 and 100),
  source_note text not null,
  updated_at timestamptz not null default now()
);

insert into public.military_combat_rules (
  world_state_id, commander_factor, controlled_location_defense_factor,
  ready_factor, exhausted_factor, shortage_factor, victory_margin,
  base_casualty_fraction, differential_casualty_fraction,
  maximum_casualty_fraction, winner_morale_loss, loser_morale_loss,
  stalemate_morale_loss, source_note
)
values (
  1, 1.1, 1.15, 1.1, 0.7, 0.65, 1.15,
  0.02, 0.12, 0.2, 5, 15, 8,
  'Gameplay assumptions, not canonical facts. Terrain, weather, equipment, tactical skill, and unit-type effects remain unknown unless separately recorded.'
)
on conflict (world_state_id) do nothing;

create table if not exists public.military_supply_depots (
  id bigint generated always as identity primary key,
  world_state_id smallint not null default 1
    references public.world_state(id) on delete restrict,
  house_id bigint not null references public.houses(id) on delete restrict,
  location_id smallint not null
    references public.playable_locations(id) on delete restrict,
  supply_units integer not null default 0 check (supply_units >= 0),
  is_public boolean not null default false,
  source_note text not null,
  updated_turn integer not null default 0 check (updated_turn >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (world_state_id, house_id, location_id)
);

create table if not exists public.military_supply_transactions (
  id bigint generated always as identity primary key,
  world_state_id smallint not null default 1
    references public.world_state(id) on delete restrict,
  turn_number integer not null check (turn_number >= 0),
  actor_character_id integer
    references public.playable_characters(id) on delete set null,
  transaction_type text not null check (
    transaction_type in (
      'procurement', 'depot_to_formation', 'formation_to_formation',
      'formation_to_depot'
    )
  ),
  source_depot_id bigint
    references public.military_supply_depots(id) on delete restrict,
  source_formation_id bigint
    references public.military_formations(id) on delete restrict,
  target_depot_id bigint
    references public.military_supply_depots(id) on delete restrict,
  target_formation_id bigint
    references public.military_formations(id) on delete restrict,
  supply_units integer not null check (supply_units > 0),
  treasury_cost numeric(18, 4),
  previous_state jsonb not null check (jsonb_typeof(previous_state) = 'array'),
  resulting_state jsonb not null check (jsonb_typeof(resulting_state) = 'array'),
  created_at timestamptz not null default now()
);

create table if not exists public.military_logistics_events (
  id bigint generated always as identity primary key,
  world_state_id smallint not null default 1
    references public.world_state(id) on delete restrict,
  turn_number integer not null check (turn_number > 0),
  formation_id bigint not null
    references public.military_formations(id) on delete restrict,
  supply_consumed numeric(12, 4) check (supply_consumed is null or supply_consumed >= 0),
  shortage_days smallint check (shortage_days is null or shortage_days between 0 and 7),
  supply_status text not null check (supply_status in ('supplied', 'short', 'unknown')),
  casualties integer not null check (casualties >= 0),
  previous_state jsonb not null check (jsonb_typeof(previous_state) = 'object'),
  resulting_state jsonb not null check (jsonb_typeof(resulting_state) = 'object'),
  created_at timestamptz not null default now(),
  unique (world_state_id, turn_number, formation_id)
);

update public.military_formations as formation
set supply_capacity_units = greatest(
  coalesce(formation.supply_units, 0),
  ceil(formation.troop_strength::numeric / 1000) * rules.carrying_capacity_days
)
from public.military_logistics_rules as rules
where formation.world_state_id = rules.world_state_id
  and formation.supply_capacity_units = 0
  and formation.troop_strength > 0;

update public.military_formations as formation
set provisions_days = case
  when formation.supply_units is null or formation.troop_strength = 0 then null
  else round(
    formation.supply_units::numeric
      / (
        ceil(formation.troop_strength::numeric / 1000)
        * rules.supply_units_per_thousand_troops_per_day
      ),
    2
  )
end
from public.military_logistics_rules as rules
where formation.world_state_id = rules.world_state_id;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'military_formations_supply_capacity_check'
      and conrelid = 'public.military_formations'::regclass
  ) then
    alter table public.military_formations
      add constraint military_formations_supply_capacity_check
      check (supply_units is null or supply_units <= supply_capacity_units);
  end if;
end
$$;

create index if not exists military_formations_house_status_idx
  on public.military_formations (allegiance_house_id, status);
create index if not exists military_formations_location_status_idx
  on public.military_formations (location_id, status);
create index if not exists military_supply_depots_location_idx
  on public.military_supply_depots (location_id, house_id);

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
    check (status in (
      'in_progress', 'delayed', 'arrived', 'intercepted', 'abandoned', 'cancelled'
    )),
  state_note text,
  source_event_id bigint references public.game_events(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (origin_location_id <> destination_location_id),
  check (arrival_turn is null or arrival_turn >= departure_turn)
);

alter table public.military_movements
  drop constraint if exists military_movements_status_check;
alter table public.military_movements
  add constraint military_movements_status_check
  check (status in (
    'in_progress', 'delayed', 'arrived', 'intercepted', 'abandoned', 'cancelled'
  ));

drop index if exists public.military_movements_one_active_per_formation_uidx;
create unique index military_movements_one_active_per_formation_uidx
  on public.military_movements (formation_id)
  where status in ('in_progress', 'delayed');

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
    check (outcome in (
      'attacker_victory', 'defender_victory', 'stalemate',
      'attacker_retreat', 'defender_retreat', 'mutual_retreat',
      'surrender', 'inconclusive'
    )),
  attacker_losses integer not null check (attacker_losses >= 0),
  defender_losses integer not null check (defender_losses >= 0),
  attacker_power numeric(18, 4) check (attacker_power is null or attacker_power >= 0),
  defender_power numeric(18, 4) check (defender_power is null or defender_power >= 0),
  combat_context jsonb not null default '{}'::jsonb
    check (jsonb_typeof(combat_context) = 'object'),
  state_changes jsonb not null default '[]'::jsonb
    check (jsonb_typeof(state_changes) = 'array'),
  source_event_id bigint references public.game_events(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (world_state_id, turn_number, attacker_formation_id, defender_formation_id),
  check (attacker_formation_id <> defender_formation_id)
);

alter table public.military_battles
  add column if not exists attacker_power numeric(18, 4)
    check (attacker_power is null or attacker_power >= 0),
  add column if not exists defender_power numeric(18, 4)
    check (defender_power is null or defender_power >= 0),
  add column if not exists combat_context jsonb not null default '{}'::jsonb
    check (jsonb_typeof(combat_context) = 'object');
alter table public.military_battles
  drop constraint if exists military_battles_outcome_check;
alter table public.military_battles
  add constraint military_battles_outcome_check
  check (outcome in (
    'attacker_victory', 'defender_victory', 'stalemate',
    'attacker_retreat', 'defender_retreat', 'mutual_retreat',
    'surrender', 'inconclusive'
  ));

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

alter table public.military_sieges
  add column if not exists defender_supply_units integer
    check (defender_supply_units is null or defender_supply_units >= 0),
  add column if not exists defender_supply_status text not null default 'unknown'
    check (defender_supply_status in ('supplied', 'short', 'cut_off', 'unknown')),
  add column if not exists breach_status text not null default 'unknown'
    check (breach_status in ('none', 'breach', 'unknown')),
  add column if not exists relief_formation_id bigint
    references public.military_formations(id) on delete set null,
  add column if not exists defense_morale numeric(5, 2)
    check (defense_morale is null or defense_morale between 0 and 100);

create table if not exists public.military_engagements (
  id bigint generated always as identity primary key,
  world_state_id smallint not null default 1
    references public.world_state(id) on delete restrict,
  turn_number integer not null check (turn_number > 0),
  engagement_type text not null
    check (engagement_type in ('interception', 'reinforcement', 'assault')),
  location_id smallint not null
    references public.playable_locations(id) on delete restrict,
  first_formation_id bigint not null
    references public.military_formations(id) on delete restrict,
  second_formation_id bigint references public.military_formations(id) on delete restrict,
  outcome text not null,
  state_changes jsonb not null default '[]'::jsonb
    check (jsonb_typeof(state_changes) = 'array'),
  source_event_id bigint references public.game_events(id) on delete set null,
  created_at timestamptz not null default now()
);

alter table public.military_engagements
  add column if not exists primary_formation_id bigint
    references public.military_formations(id) on delete restrict,
  add column if not exists opposing_formation_id bigint
    references public.military_formations(id) on delete restrict,
  add column if not exists battle_id bigint
    references public.military_battles(id) on delete restrict,
  add column if not exists resolved boolean not null default false;

create table if not exists public.military_engagement_participants (
  id bigint generated always as identity primary key,
  engagement_id bigint not null
    references public.military_engagements(id) on delete cascade,
  formation_id bigint not null
    references public.military_formations(id) on delete restrict,
  side text not null check (side in ('primary', 'opposing')),
  joined_turn integer not null check (joined_turn > 0),
  created_at timestamptz not null default now(),
  unique (engagement_id, formation_id)
);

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
  capacity_units integer;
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
  select ceil(new.force_size::numeric / 1000) * rules.carrying_capacity_days
  into capacity_units
  from public.military_logistics_rules as rules
  where rules.world_state_id = new.world_state_id;
  if capacity_units is null then
    raise exception 'MILITARY_LOGISTICS_RULE_MISSING: No logistics rule exists for this world.';
  end if;
  insert into public.military_formations (
    world_state_id, source_muster_order_id, formation_name, formation_type,
    house_id, allegiance_house_id, region_id, location_id, troop_strength,
    composition, composition_status, morale, readiness_status, status,
    supply_units, supply_capacity_units, supply_status, provisions_days,
    is_public, created_turn, updated_turn
  )
  values (
    new.world_state_id, new.id, 'Mustered force ' || new.id, 'levy',
    new.house_id, new.house_id, new.region_id, new.assembly_location_id,
    new.force_size, '{}'::jsonb, 'unknown', null, 'unknown', 'available',
    0, capacity_units, 'short', 0, false, new.created_turn, new.created_turn + 1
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
  supply_units, supply_capacity_units, supply_status, provisions_days,
  is_public, created_turn, updated_turn
)
select
  muster.world_state_id, muster.id, 'Mustered force ' || muster.id, 'levy',
  muster.house_id, muster.house_id, muster.region_id, muster.assembly_location_id,
  muster.force_size, '{}'::jsonb, 'unknown', null, 'unknown', 'available',
  0, ceil(muster.force_size::numeric / 1000) * rules.carrying_capacity_days,
  'short', 0, false, muster.created_turn, world.turn_number
from public.game_muster_orders as muster
join public.world_state as world on world.id = muster.world_state_id
join public.military_logistics_rules as rules
  on rules.world_state_id = muster.world_state_id
where muster.status = 'ready'
on conflict (source_muster_order_id) do nothing;

create or replace function public.sync_military_supply_projection()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  logistics_rules public.military_logistics_rules%rowtype;
  daily_need numeric;
begin
  select * into logistics_rules
  from public.military_logistics_rules as rules
  where rules.world_state_id = new.world_state_id;
  if not found then
    raise exception 'MILITARY_LOGISTICS_RULE_MISSING: No logistics rule exists for this world.';
  end if;
  if new.supply_capacity_units = 0 and new.troop_strength > 0 then
    new.supply_capacity_units :=
      ceil(new.troop_strength::numeric / 1000)
      * logistics_rules.carrying_capacity_days;
  end if;
  if new.supply_units is null or new.troop_strength = 0 then
    new.provisions_days := null;
    if new.supply_units is null then
      new.supply_status := 'unknown';
    end if;
  else
    daily_need :=
      ceil(new.troop_strength::numeric / 1000)
      * logistics_rules.supply_units_per_thousand_troops_per_day;
    new.provisions_days := round(new.supply_units::numeric / daily_need, 2);
    new.supply_status := case
      when new.supply_units::numeric >= ceil(daily_need * 7) then 'supplied'
      else 'short'
    end;
  end if;
  if new.supply_units is not null
    and new.supply_units > new.supply_capacity_units then
    raise exception 'MILITARY_SUPPLY_CAPACITY_EXCEEDED: Formation % exceeds its carrying capacity.',
      new.id;
  end if;
  return new;
end
$$;

drop trigger if exists sync_military_supply_projection_trigger
  on public.military_formations;
create trigger sync_military_supply_projection_trigger
before insert or update on public.military_formations
for each row execute function public.sync_military_supply_projection();

create or replace function public.military_composition_matches_strength(
  p_composition jsonb,
  p_strength integer
)
returns boolean
language sql
immutable
set search_path = pg_catalog, public
as $$
  select jsonb_typeof(p_composition) = 'object'
    and p_composition <> '{}'::jsonb
    and coalesce((
      select bool_and(item.value ~ '^[0-9]+$')
        and sum(case
          when item.value ~ '^[0-9]+$' then item.value::numeric
          else null
        end) = p_strength
      from jsonb_each_text(p_composition) as item(key, value)
    ), false)
$$;

create or replace function public.military_split_composition(
  p_composition jsonb,
  p_split_strength integer,
  p_total_strength integer,
  p_part text
)
returns jsonb
language sql
immutable
set search_path = pg_catalog, public
as $$
  with components as (
    select item.key,
      item.value::integer as amount,
      floor(item.value::numeric * p_split_strength / p_total_strength)::integer
        as base_split,
      row_number() over (order by item.key) as component_number
    from jsonb_each_text(p_composition) as item(key, value)
  ),
  allocations as (
    select component.*,
      sum(component.base_split) over () as base_total
    from components as component
  )
  select coalesce(jsonb_object_agg(
    allocation.key,
    case when p_part = 'split' then
      allocation.base_split
        + case when allocation.component_number = 1
          then p_split_strength - allocation.base_total else 0 end
    else
      allocation.amount - allocation.base_split
        - case when allocation.component_number = 1
          then p_split_strength - allocation.base_total else 0 end
    end
  ), '{}'::jsonb)
  from allocations as allocation
  where p_part in ('split', 'remaining')
$$;

create or replace function public.military_merge_composition(
  p_left jsonb,
  p_right jsonb
)
returns jsonb
language sql
immutable
set search_path = pg_catalog, public
as $$
  select coalesce(jsonb_object_agg(component.key, component.amount), '{}'::jsonb)
  from (
    select items.key, sum(items.value::integer)::integer as amount
    from (
      select key, value from jsonb_each_text(p_left)
      union all
      select key, value from jsonb_each_text(p_right)
    ) as items(key, value)
    group by items.key
  ) as component
$$;

create or replace function public.resolve_military_actions_for_turn()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  order_row record;
  movement_row record;
  engagement_row record;
  participant_row record;
  actor_house_id bigint;
  formation public.military_formations%rowtype;
  target_formation public.military_formations%rowtype;
  supply_depot public.military_supply_depots%rowtype;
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
  logistics_rules public.military_logistics_rules%rowtype;
  combat_rules public.military_combat_rules%rowtype;
  logistics_force public.military_formations%rowtype;
  daily_supply_need numeric;
  weekly_supply_need numeric;
  consumed_supply numeric;
  shortage_days integer;
  shortage_casualties integer;
  logistics_previous_state jsonb;
  logistics_resulting_state jsonb;
  treasury_before numeric;
  new_formation_id bigint;
  split_supply_units integer;
  merged_morale numeric;
  merged_readiness text;
  merged_composition jsonb;
  merged_composition_status text;
  attacker_power numeric;
  defender_power numeric;
  attacker_loss_fraction numeric;
  defender_loss_fraction numeric;
  attacker_result_strength integer;
  defender_result_strength integer;
  attacker_result_morale numeric;
  defender_result_morale numeric;
  combat_factors jsonb;
  attacker_defends_location boolean;
  defender_defends_location boolean;
  engagement_battle_id bigint;
  engagement_primary_strength integer;
  engagement_opposing_strength integer;
  engagement_primary_losses integer;
  engagement_opposing_losses integer;
  engagement_primary_power numeric;
  engagement_opposing_power numeric;
  engagement_outcome text;
  engagement_loss_fraction numeric;
  engagement_participant_loss integer;
begin
  if new.turn_number <= old.turn_number then
    return new;
  end if;
  perform set_config('app.military_actor_id', '', true);
  select * into logistics_rules
  from public.military_logistics_rules as rules
  where rules.world_state_id = new.id;
  if not found then
    raise exception 'MILITARY_LOGISTICS_RULE_MISSING: No logistics rule exists for this world.';
  end if;
  select * into combat_rules
  from public.military_combat_rules as rules
  where rules.world_state_id = new.id;
  if not found then
    raise exception 'MILITARY_COMBAT_RULE_MISSING: No combat rule exists for this world.';
  end if;

  for logistics_force in
    select force.*
    from public.military_formations as force
    where force.world_state_id = new.id
      and force.troop_strength > 0
      and force.status not in ('surrendered', 'disbanded', 'destroyed')
    order by force.id
    for update
  loop
    logistics_previous_state := to_jsonb(logistics_force);
    if logistics_force.supply_units is null then
      consumed_supply := null;
      shortage_days := null;
      shortage_casualties := 0;
      update public.military_formations as force
      set supply_status = 'unknown',
          supply_shortage_days = 0,
          provisions_days = null,
          updated_turn = new.turn_number,
          updated_at = now()
      where force.id = logistics_force.id;
      update public.military_movements as movement
      set status = 'delayed',
          state_note = 'Movement is delayed because provisions are unknown.',
          updated_at = now()
      where movement.formation_id = logistics_force.id
        and movement.status = 'in_progress';
      update public.military_sieges as siege
      set supply_status = 'unknown', updated_at = now()
      where siege.besieger_formation_id = logistics_force.id
        and siege.status = 'invested';
    else
      daily_supply_need :=
        ceil(logistics_force.troop_strength::numeric / 1000)
        * logistics_rules.supply_units_per_thousand_troops_per_day;
      weekly_supply_need := ceil(daily_supply_need * 7);
      if logistics_force.supply_units::numeric >= weekly_supply_need then
        consumed_supply := weekly_supply_need;
        shortage_days := 0;
        shortage_casualties := 0;
        update public.military_formations as force
        set supply_units = (logistics_force.supply_units - weekly_supply_need)::integer,
            supply_status = case
              when logistics_force.supply_units::numeric - weekly_supply_need
                >= weekly_supply_need then 'supplied'
              else 'short'
            end,
            supply_shortage_days = 0,
            readiness_status = case
              when force.status = 'available' then 'ready'
              else force.readiness_status
            end,
            updated_turn = new.turn_number,
            updated_at = now()
        where force.id = logistics_force.id;
        update public.military_movements as movement
        set status = 'in_progress',
            state_note = null,
            updated_at = now()
        where movement.formation_id = logistics_force.id
          and movement.status = 'delayed';
        update public.military_sieges as siege
        set supply_status = 'supplied', updated_at = now()
        where siege.besieger_formation_id = logistics_force.id
          and siege.status = 'invested';
      else
        shortage_days := greatest(
          0,
          least(
            7,
            7 - floor(logistics_force.supply_units::numeric / daily_supply_need)::integer
          )
        );
        consumed_supply := logistics_force.supply_units;
        shortage_casualties := least(
          logistics_force.troop_strength,
          ceil(
            logistics_force.troop_strength::numeric
            * logistics_rules.shortage_attrition_per_day
            * shortage_days
          )::integer
        );
        update public.military_formations as force
        set supply_units = 0,
            supply_status = 'short',
            supply_shortage_days = shortage_days,
            morale = case
              when force.morale is null then null
              else greatest(
                0,
                force.morale
                  - logistics_rules.shortage_morale_loss_per_day * shortage_days
              )
            end,
            troop_strength = force.troop_strength - shortage_casualties,
            readiness_status = 'exhausted',
            status = case
              when force.troop_strength - shortage_casualties = 0 then 'destroyed'
              else force.status
            end,
            updated_turn = new.turn_number,
            updated_at = now()
        where force.id = logistics_force.id;
        update public.military_movements as movement
        set status = case
              when logistics_force.troop_strength - shortage_casualties = 0
                then 'abandoned'
              else 'delayed'
            end,
            state_note = case
              when logistics_force.troop_strength - shortage_casualties = 0
                then 'Movement ended because the formation was destroyed by attrition.'
              else 'Movement is delayed by a provisions shortage.'
            end,
            updated_at = now()
        where movement.formation_id = logistics_force.id
          and movement.status = 'in_progress';
        update public.military_sieges as siege
        set supply_status = 'short', updated_at = now()
        where siege.besieger_formation_id = logistics_force.id
          and siege.status = 'invested';
      end if;
    end if;
    select to_jsonb(force) into logistics_resulting_state
    from public.military_formations as force
    where force.id = logistics_force.id;
    insert into public.military_logistics_events (
      world_state_id, turn_number, formation_id, supply_consumed,
      shortage_days, supply_status, casualties, previous_state, resulting_state
    )
    values (
      new.id, new.turn_number, logistics_force.id, consumed_supply,
      shortage_days,
      case
        when logistics_force.supply_units is null then 'unknown'
        when shortage_days > 0 then 'short'
        else 'supplied'
      end,
      shortage_casualties, logistics_previous_state, logistics_resulting_state
    )
    on conflict (world_state_id, turn_number, formation_id) do nothing;
  end loop;
  update public.military_sieges as siege
  set turns_invested = siege.turns_invested + 1,
      supply_status = case
        when force.supply_units is null then 'unknown'
        when force.supply_status = 'short' then 'short'
        else 'supplied'
      end,
      defender_supply_units = case
        when siege.defender_supply_units is null then null
        else greatest(0, siege.defender_supply_units - 7)
      end,
      defender_supply_status = case
        when siege.defender_supply_units is null then 'unknown'
        when siege.defender_supply_units <= 7 then 'cut_off'
        when siege.defender_supply_units <= 14 then 'short'
        else 'supplied'
      end,
      defense_morale = case
        when siege.defender_supply_units is null then siege.defense_morale
        when siege.defender_supply_units <= 7 and siege.defense_morale is not null
          then greatest(0, siege.defense_morale - 5)
        else siege.defense_morale
      end,
      status = case when force.status = 'destroyed' then 'lifted' else siege.status end,
      ended_turn = case when force.status = 'destroyed'
        then new.turn_number else siege.ended_turn end,
      updated_at = now()
  from public.military_formations as force
  where siege.world_state_id = new.id
    and siege.besieger_formation_id = force.id
    and siege.status = 'invested'
    and siege.started_turn < new.turn_number;

  for engagement_row in
    select engagement.*
    from public.military_engagements as engagement
    where engagement.world_state_id = new.id
      and engagement.resolved = false
    order by engagement.id
    for update
  loop
    engagement_primary_strength := 0;
    engagement_opposing_strength := 0;
    engagement_primary_power := 0;
    engagement_opposing_power := 0;

    for participant_row in
      select participant.*, force.*
      from public.military_engagement_participants as participant
      join public.military_formations as force
        on force.id = participant.formation_id
      where participant.engagement_id = engagement_row.id
        and participant.joined_turn <= new.turn_number
        and force.status not in ('surrendered', 'disbanded', 'destroyed')
        and force.troop_strength > 0
      order by participant.id
      for update of force
    loop
      if participant_row.side = 'primary' then
        engagement_primary_strength := engagement_primary_strength
          + participant_row.troop_strength;
        engagement_primary_power := engagement_primary_power
          + participant_row.troop_strength
          * case when participant_row.morale is null then 1
            else 0.5 + participant_row.morale / 100 end
          * case participant_row.readiness_status
            when 'ready' then combat_rules.ready_factor
            when 'exhausted' then combat_rules.exhausted_factor
            else 1 end
          * case participant_row.supply_status
            when 'short' then combat_rules.shortage_factor
            else 1 end
          * case when participant_row.commander_character_id is null then 1
            else combat_rules.commander_factor end;
      else
        engagement_opposing_strength := engagement_opposing_strength
          + participant_row.troop_strength;
        engagement_opposing_power := engagement_opposing_power
          + participant_row.troop_strength
          * case when participant_row.morale is null then 1
            else 0.5 + participant_row.morale / 100 end
          * case participant_row.readiness_status
            when 'ready' then combat_rules.ready_factor
            when 'exhausted' then combat_rules.exhausted_factor
            else 1 end
          * case participant_row.supply_status
            when 'short' then combat_rules.shortage_factor
            else 1 end
          * case when participant_row.commander_character_id is null then 1
            else combat_rules.commander_factor end;
      end if;
    end loop;

    if engagement_primary_strength > 0
      and engagement_opposing_strength > 0 then
      engagement_outcome := case
        when engagement_primary_power >= engagement_opposing_power
          * combat_rules.victory_margin then 'attacker_victory'
        when engagement_opposing_power >= engagement_primary_power
          * combat_rules.victory_margin then 'defender_victory'
        else 'stalemate'
      end;

      for participant_row in
        select participant.*, force.*
        from public.military_engagement_participants as participant
        join public.military_formations as force
          on force.id = participant.formation_id
        where participant.engagement_id = engagement_row.id
          and participant.joined_turn <= new.turn_number
          and force.troop_strength > 0
        order by participant.id
        for update of force
      loop
        engagement_loss_fraction := case
          when engagement_outcome = 'stalemate' then
            combat_rules.base_casualty_fraction
          when participant_row.side = 'primary'
            and engagement_outcome = 'attacker_victory' then
            combat_rules.base_casualty_fraction
          when participant_row.side = 'opposing'
            and engagement_outcome = 'defender_victory' then
            combat_rules.base_casualty_fraction
          else least(
            combat_rules.maximum_casualty_fraction,
            combat_rules.base_casualty_fraction
              + combat_rules.differential_casualty_fraction
                * greatest(
                  0,
                  case when participant_row.side = 'primary'
                    then engagement_opposing_power
                      / nullif(engagement_primary_power, 0) - 1
                    else engagement_primary_power
                      / nullif(engagement_opposing_power, 0) - 1
                  end
                )
          )
        end;
        engagement_participant_loss := floor(
          participant_row.troop_strength::numeric
            * engagement_loss_fraction
        )::integer;
        update public.military_formations as force
        set troop_strength = greatest(
              0, force.troop_strength - engagement_participant_loss
            ),
            morale = case
              when force.morale is null then null
              when engagement_outcome = 'stalemate'
                then greatest(0, force.morale - combat_rules.stalemate_morale_loss)
              when participant_row.side = 'primary'
                and engagement_outcome = 'attacker_victory'
                then greatest(0, force.morale - combat_rules.winner_morale_loss)
              when participant_row.side = 'opposing'
                and engagement_outcome = 'defender_victory'
                then greatest(0, force.morale - combat_rules.winner_morale_loss)
              else greatest(0, force.morale - combat_rules.loser_morale_loss)
            end,
            status = case
              when force.troop_strength - engagement_participant_loss = 0
                then 'destroyed'
              else 'available'
            end,
            readiness_status = 'exhausted',
            updated_turn = new.turn_number,
            updated_at = now()
        where force.id = participant_row.formation_id;
      end loop;

      engagement_primary_losses := greatest(
        0,
        engagement_primary_strength - (
          select coalesce(sum(force.troop_strength), 0)
          from public.military_engagement_participants as participant
          join public.military_formations as force
            on force.id = participant.formation_id
          where participant.engagement_id = engagement_row.id
            and participant.joined_turn <= new.turn_number
            and participant.side = 'primary'
        )
      );
      engagement_opposing_losses := greatest(
        0,
        engagement_opposing_strength - (
          select coalesce(sum(force.troop_strength), 0)
          from public.military_engagement_participants as participant
          join public.military_formations as force
            on force.id = participant.formation_id
          where participant.engagement_id = engagement_row.id
            and participant.joined_turn <= new.turn_number
            and participant.side = 'opposing'
        )
      );
      insert into public.military_battles (
        world_state_id, turn_number, location_id,
        attacker_formation_id, defender_formation_id, battle_type,
        outcome, attacker_losses, defender_losses, attacker_power,
        defender_power, combat_context, state_changes
      )
      values (
        new.id, new.turn_number, engagement_row.location_id,
        engagement_row.primary_formation_id,
        engagement_row.opposing_formation_id,
        'field', engagement_outcome,
        engagement_primary_losses, engagement_opposing_losses,
        engagement_primary_power, engagement_opposing_power,
        jsonb_build_object(
          'participantSides',
          (select jsonb_object_agg(
            participant.formation_id::text,
            participant.side
          ) from public.military_engagement_participants as participant
           where participant.engagement_id = engagement_row.id),
          'reinforcementAware', true,
          'joinedTurnAware', true,
          'unsupportedFactors', jsonb_build_array(
            'terrain', 'weather', 'equipment', 'tactics',
            'intelligence', 'commanderCapability'
          )
        ),
        '[]'::jsonb
      )
      returning id into engagement_battle_id;
      update public.military_engagements as engagement
      set resolved = true,
          battle_id = engagement_battle_id,
          outcome = engagement_outcome
      where engagement.id = engagement_row.id;

      if engagement_row.engagement_type = 'reinforcement'
        and engagement_row.outcome = 'pending'
        and engagement_row.location_id is not null then
        if engagement_outcome = 'attacker_victory' then
          update public.military_sieges as siege
          set status = 'relieved',
              ended_turn = new.turn_number,
              relief_formation_id = (
                select participant.formation_id
                from public.military_engagement_participants as participant
                where participant.engagement_id = engagement_row.id
                  and participant.side = 'primary'
                order by participant.id
                limit 1
              ),
              updated_at = now()
          where siege.location_id = engagement_row.location_id
            and siege.besieger_formation_id = engagement_row.opposing_formation_id
            and siege.status = 'invested';
        elsif engagement_outcome = 'defender_victory' then
          update public.military_sieges as siege
          set progress = least(
                100,
                coalesce(siege.progress, 0) + 10
              ),
              breach_status = case
                when coalesce(siege.progress, 0) + 10 >= 100
                  then 'breach'
                else siege.breach_status
              end,
              updated_at = now()
          where siege.location_id = engagement_row.location_id
            and siege.besieger_formation_id = engagement_row.opposing_formation_id
            and siege.status = 'invested';
        end if;
      end if;
    end if;
  end loop;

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
            peer.peer_action ->> 'operation' in ('invest_siege', 'end_siege', 'relieve_siege', 'assault')
            and order_row.action ->> 'operation' in ('invest_siege', 'end_siege', 'relieve_siege', 'assault')
            and peer.peer_action ->> 'targetLocationId' =
              order_row.action ->> 'targetLocationId'
          )
          or (
            peer.peer_action ->> 'operation' in ('resupply', 'procure_supplies')
            and order_row.action ->> 'operation' in ('resupply', 'procure_supplies')
            and peer.peer_action ->> 'supplyDepotId' is not null
            and peer.peer_action ->> 'supplyDepotId' =
              order_row.action ->> 'supplyDepotId'
          )
          or (
            peer.peer_action ->> 'operation' = 'procure_supplies'
            and order_row.action ->> 'operation' = 'procure_supplies'
            and peer.peer_action ->> 'targetHouseId' =
              order_row.action ->> 'targetHouseId'
          )
          or (
            peer.peer_action ->> 'operation' = 'procure_supplies'
            and order_row.action ->> 'operation' = 'resupply'
            and peer.peer_action ->> 'targetHouseId' =
              (select depot.house_id::text
                from public.military_supply_depots as depot
                where depot.id =
                  (order_row.action ->> 'supplyDepotId')::bigint)
            and peer.peer_action ->> 'targetLocationId' =
              (select depot.location_id::text
                from public.military_supply_depots as depot
                where depot.id =
                  (order_row.action ->> 'supplyDepotId')::bigint)
          )
          or (
            peer.peer_action ->> 'operation' = 'resupply'
            and order_row.action ->> 'operation' = 'procure_supplies'
            and order_row.action ->> 'targetHouseId' =
              (select depot.house_id::text
                from public.military_supply_depots as depot
                where depot.id =
                  (peer.peer_action ->> 'supplyDepotId')::bigint)
            and order_row.action ->> 'targetLocationId' =
              (select depot.location_id::text
                from public.military_supply_depots as depot
                where depot.id =
                  (peer.peer_action ->> 'supplyDepotId')::bigint)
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
      when order_row.action ->> 'operation' = 'procure_supplies' then
        if effects_count = 0
          and order_row.action ->> 'targetHouseId' is not null
          and order_row.action ->> 'targetLocationId' is not null
          and order_row.action ->> 'supplyUnits' is not null
          and (order_row.action ->> 'supplyUnits')::integer > 0
          and exists (
            select 1
            from public.houses as house
            where house.id = (order_row.action ->> 'targetHouseId')::bigint
              and house.treasury_amount is not null
              and house.treasury_is_estimate = false
              and house.treasury_amount >=
                (order_row.action ->> 'supplyUnits')::integer
                * logistics_rules.treasury_units_per_supply_unit
          )
          and exists (
            select 1
            from public.house_location_relations as relation
            where relation.house_id = (order_row.action ->> 'targetHouseId')::bigint
              and relation.location_id =
                (order_row.action ->> 'targetLocationId')::bigint
              and relation.relation_type in ('seat', 'current_control')
          ) then
          select to_jsonb(depot) into effect_value
          from public.military_supply_depots as depot
          where depot.world_state_id = new.id
            and depot.house_id = (order_row.action ->> 'targetHouseId')::bigint
            and depot.location_id = (order_row.action ->> 'targetLocationId')::smallint
            and (
              order_row.action ->> 'supplyDepotId' is null
              or depot.id = (order_row.action ->> 'supplyDepotId')::bigint
            )
          for update;
          if not found and order_row.action ->> 'supplyDepotId' is not null then
            effect_value := null;
          end if;
          if order_row.action ->> 'supplyDepotId' is null or effect_value is not null then
            select house.treasury_amount into treasury_before
            from public.houses as house
            where house.id = (order_row.action ->> 'targetHouseId')::bigint
            for update;
            previous_state := jsonb_build_array(
              jsonb_build_object(
                'houseId', (order_row.action ->> 'targetHouseId')::bigint,
                'treasuryAmount', treasury_before
              ),
              jsonb_build_object(
                'depot', effect_value
              )
            );
            update public.houses as house
            set treasury_amount = house.treasury_amount
              - (order_row.action ->> 'supplyUnits')::integer
                * logistics_rules.treasury_units_per_supply_unit,
                updated_at = now()
            where house.id = (order_row.action ->> 'targetHouseId')::bigint;
            if effect_value is null then
              insert into public.military_supply_depots as depot (
                world_state_id, house_id, location_id, supply_units,
                source_note, updated_turn
              )
              values (
                new.id,
                (order_row.action ->> 'targetHouseId')::bigint,
                (order_row.action ->> 'targetLocationId')::smallint,
                (order_row.action ->> 'supplyUnits')::integer,
                'Procured from a recorded, non-estimated house treasury.',
                new.turn_number
              )
              returning to_jsonb(depot) into effect_value;
            else
              update public.military_supply_depots as depot
              set supply_units = depot.supply_units
                  + (order_row.action ->> 'supplyUnits')::integer,
                  updated_turn = new.turn_number,
                  updated_at = now()
              where depot.id = (effect_value ->> 'id')::bigint
              returning to_jsonb(depot) into effect_value;
            end if;
            resulting_state := jsonb_build_array(
              jsonb_build_object(
                'houseId', (order_row.action ->> 'targetHouseId')::bigint,
                'treasuryAmount', (
                  select house.treasury_amount
                  from public.houses as house
                  where house.id = (order_row.action ->> 'targetHouseId')::bigint
                )
              ),
              jsonb_build_object('depot', effect_value)
            );
            insert into public.military_supply_transactions (
              world_state_id, turn_number, actor_character_id,
              transaction_type, target_depot_id, supply_units, treasury_cost,
              previous_state, resulting_state
            )
            values (
              new.id, new.turn_number, actor_id, 'procurement',
              (effect_value ->> 'id')::bigint,
              (order_row.action ->> 'supplyUnits')::integer,
              (order_row.action ->> 'supplyUnits')::integer
                * logistics_rules.treasury_units_per_supply_unit,
              previous_state, resulting_state
            );
            v_state_changes := jsonb_build_array(jsonb_build_object(
              'type', 'supply_procurement',
              'houseId', (order_row.action ->> 'targetHouseId')::bigint,
              'locationId', (order_row.action ->> 'targetLocationId')::smallint,
              'supplyUnits', (order_row.action ->> 'supplyUnits')::integer,
              'treasuryCost', (order_row.action ->> 'supplyUnits')::integer
                * logistics_rules.treasury_units_per_supply_unit,
              'previousState', previous_state,
              'resultingState', resulting_state
            ));
            v_execution_status := 'executed';
            v_consequence := 'Provisions were purchased by debiting the recorded house treasury and stored at the recorded location.';
          end if;
        end if;

      when order_row.action ->> 'operation' in ('march', 'retreat') then
        if formation.id is not null
          and formation.status = 'available'
          and formation.readiness_status <> 'exhausted'
          and formation.supply_status = 'supplied'
          and formation.supply_units is not null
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
          and (
            formation.supply_units is null
            or formation.supply_units = 0
            or (
              formation.house_id is not null
              and formation.location_id is not null
            )
          )
          and effects_count = 1 then
          select item.value into effect_value
          from jsonb_array_elements(resolution_plan -> 'effects') as item(value)
          where item.value ->> 'type' = 'formation'
            and (item.value ->> 'formationId')::bigint = formation.id
            and (item.value ->> 'troopStrength')::integer = 0
            and item.value ->> 'status' = 'disbanded';
          if found then
            previous_state := to_jsonb(formation);
            if formation.supply_units is not null and formation.supply_units > 0
              and formation.house_id is not null
              and formation.location_id is not null then
              select to_jsonb(depot) into effect_value
              from public.military_supply_depots as depot
              where depot.world_state_id = new.id
                and depot.house_id = formation.house_id
                and depot.location_id = formation.location_id
              for update;
              if effect_value is null then
                insert into public.military_supply_depots as depot (
                  world_state_id, house_id, location_id, supply_units,
                  source_note, updated_turn
                )
                values (
                  new.id, formation.house_id, formation.location_id,
                  formation.supply_units,
                  'Recovered from a disbanded formation.',
                  new.turn_number
                )
                returning to_jsonb(depot) into effect_value;
              else
                update public.military_supply_depots as depot
                set supply_units = depot.supply_units + formation.supply_units,
                    updated_turn = new.turn_number,
                    updated_at = now()
                where depot.id = (effect_value ->> 'id')::bigint
                returning to_jsonb(depot) into effect_value;
              end if;
            end if;
            update public.military_formations as force
            set troop_strength = 0, status = 'disbanded',
                readiness_status = 'unknown',
                supply_units = case
                  when formation.supply_units is null then null else 0
                end,
                supply_capacity_units = 0,
                supply_status = 'unknown',
                updated_turn = new.turn_number, updated_at = now()
            where force.id = formation.id;
            if formation.supply_units is not null and formation.supply_units > 0
              and formation.house_id is not null
              and formation.location_id is not null then
              insert into public.military_supply_transactions (
                world_state_id, turn_number, actor_character_id,
                transaction_type, source_formation_id, target_depot_id,
                supply_units, previous_state, resulting_state
              )
              values (
                new.id, new.turn_number, actor_id, 'formation_to_depot',
                formation.id, (effect_value ->> 'id')::bigint,
                formation.supply_units,
                jsonb_build_array(jsonb_build_object(
                  'formation', to_jsonb(formation)
                )),
                jsonb_build_array(
                  jsonb_build_object(
                    'formation', (
                      select to_jsonb(force)
                      from public.military_formations as force
                      where force.id = formation.id
                    )
                  ),
                  jsonb_build_object('depot', effect_value)
                )
              );
            end if;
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
          and effects_count = 0
          and (
            (formation.composition_status = 'unknown'
              and formation.composition = '{}'::jsonb)
            or (
              formation.composition_status in ('known', 'estimated')
              and public.military_composition_matches_strength(
                formation.composition, formation.troop_strength
              )
            )
          )
          and (
            (formation.supply_units is null
              and order_row.action ->> 'supplyUnits' is null)
            or (
              formation.supply_units is not null
              and coalesce((order_row.action ->> 'supplyUnits')::integer, 0)
                between 0 and formation.supply_units
            )
          ) then
            split_supply_units := case
              when formation.supply_units is null then null
              else coalesce((order_row.action ->> 'supplyUnits')::integer, 0)
            end;
            if split_supply_units is null
              or (
                split_supply_units <= ceil(
                  (order_row.action ->> 'troopStrength')::numeric / 1000
                ) * logistics_rules.carrying_capacity_days
                and formation.supply_units - split_supply_units
                  <= ceil(
                    (
                      formation.troop_strength
                      - (order_row.action ->> 'troopStrength')::integer
                    )::numeric / 1000
                  ) * logistics_rules.carrying_capacity_days
              ) then
            previous_state := to_jsonb(formation);
            if formation.composition_status in ('known', 'estimated') then
              merged_composition := public.military_split_composition(
                formation.composition,
                (order_row.action ->> 'troopStrength')::integer,
                formation.troop_strength,
                'split'
              );
              effect_value := public.military_split_composition(
                formation.composition,
                (order_row.action ->> 'troopStrength')::integer,
                formation.troop_strength,
                'remaining'
              );
            else
              merged_composition := '{}'::jsonb;
              effect_value := '{}'::jsonb;
            end if;
            update public.military_formations as force
            set troop_strength = formation.troop_strength
                  - (order_row.action ->> 'troopStrength')::integer,
                composition = effect_value,
                supply_units = case
                  when formation.supply_units is null then null
                  else formation.supply_units - split_supply_units
                end,
                supply_capacity_units = ceil(
                  (
                    formation.troop_strength
                    - (order_row.action ->> 'troopStrength')::integer
                  )::numeric / 1000
                ) * logistics_rules.carrying_capacity_days,
                updated_turn = new.turn_number, updated_at = now()
            where force.id = formation.id;
            insert into public.military_formations (
              world_state_id, formation_name, formation_type, house_id,
              allegiance_house_id, region_id, location_id, troop_strength,
              composition, composition_status, morale, readiness_status, status,
              supply_units, supply_capacity_units, supply_status, provisions_days,
              is_public, created_turn, updated_turn
            )
            values (
              formation.world_state_id,
              coalesce(nullif(order_row.action ->> 'details', ''),
                formation.formation_name || ' division'),
              formation.formation_type, formation.house_id,
              formation.allegiance_house_id, formation.region_id,
              formation.location_id,
              (order_row.action ->> 'troopStrength')::integer,
              merged_composition, formation.composition_status, formation.morale,
              formation.readiness_status, 'available',
              split_supply_units,
              ceil((order_row.action ->> 'troopStrength')::numeric / 1000)
                * logistics_rules.carrying_capacity_days,
              case when split_supply_units is null then 'unknown'
                when split_supply_units >= ceil(
                  (order_row.action ->> 'troopStrength')::numeric / 1000
                ) * logistics_rules.supply_units_per_thousand_troops_per_day * 7
                  then 'supplied' else 'short' end,
              null, formation.is_public, new.turn_number, new.turn_number
            )
            returning id into new_formation_id;
            select to_jsonb(force) into resulting_state
            from public.military_formations as force
            where force.id = formation.id;
            v_state_changes := jsonb_build_array(jsonb_build_object(
              'type', 'formation_split',
              'sourceFormationId', formation.id,
              'newFormationId', new_formation_id,
              'previousState', to_jsonb(formation),
              'sourceResultingState', resulting_state,
              'newFormationState', (
                select to_jsonb(force)
                from public.military_formations as force
                where force.id = new_formation_id
              )
            ));
            v_execution_status := 'executed';
            v_consequence := 'The formation was divided without duplicating troops or known provisions; compatible known composition, morale, readiness, and source command were preserved.';
            end if;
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
          and effects_count = 0
          and (
            (formation.composition_status = 'unknown'
              and target_formation.composition_status = 'unknown'
              and formation.composition = '{}'::jsonb
              and target_formation.composition = '{}'::jsonb)
            or (
              formation.composition_status in ('known', 'estimated')
              and target_formation.composition_status in ('known', 'estimated')
              and public.military_composition_matches_strength(
                formation.composition, formation.troop_strength
              )
              and public.military_composition_matches_strength(
                target_formation.composition, target_formation.troop_strength
              )
            )
          )
          and (
            (formation.morale is null and target_formation.morale is null)
            or (formation.morale is not null and target_formation.morale is not null)
          )
          and (
            (formation.supply_units is null and target_formation.supply_units is null)
            or (formation.supply_units is not null and target_formation.supply_units is not null)
          )
          and coalesce(formation.supply_units, 0)
            + coalesce(target_formation.supply_units, 0)
            <= formation.supply_capacity_units + target_formation.supply_capacity_units then
            previous_state := jsonb_build_array(
              jsonb_build_object('formationId', formation.id, 'state', to_jsonb(formation)),
              jsonb_build_object('formationId', target_formation.id, 'state', to_jsonb(target_formation))
            );
            if formation.composition_status = 'unknown' then
              merged_composition := '{}'::jsonb;
              merged_composition_status := 'unknown';
            else
              merged_composition := public.military_merge_composition(
                formation.composition, target_formation.composition
              );
              merged_composition_status := case
                when formation.composition_status = 'known'
                  and target_formation.composition_status = 'known' then 'known'
                else 'estimated'
              end;
            end if;
            if formation.morale is null then
              merged_morale := null;
            else
              merged_morale := (
                formation.morale * formation.troop_strength
                + target_formation.morale * target_formation.troop_strength
              ) / nullif(formation.troop_strength + target_formation.troop_strength, 0);
            end if;
            merged_readiness := case
              when formation.readiness_status = 'unknown'
                or target_formation.readiness_status = 'unknown' then 'unknown'
              when formation.readiness_status = 'exhausted'
                or target_formation.readiness_status = 'exhausted' then 'exhausted'
              when formation.readiness_status = 'committed'
                or target_formation.readiness_status = 'committed' then 'committed'
              else 'ready'
            end;
            update public.military_formations as force
            set troop_strength = formation.troop_strength + target_formation.troop_strength,
                morale = merged_morale,
                composition = merged_composition,
                composition_status = merged_composition_status,
                supply_units = case
                  when force.supply_units is null or formation.supply_units is null then null
                  else force.supply_units + formation.supply_units
                end,
                supply_capacity_units =
                  force.supply_capacity_units + formation.supply_capacity_units,
                readiness_status = merged_readiness,
                commander_character_id = coalesce(
                  target_formation.commander_character_id,
                  formation.commander_character_id
                ),
                updated_turn = new.turn_number, updated_at = now()
            where force.id = target_formation.id;
            update public.military_formations as force
            set troop_strength = 0,
                status = 'disbanded',
                composition = '{}'::jsonb,
                composition_status = 'unknown',
                morale = null,
                readiness_status = 'unknown',
                commander_character_id = null,
                supply_units = case when formation.supply_units is null then null else 0 end,
                supply_capacity_units = 0,
                supply_status = 'unknown',
                updated_turn = new.turn_number, updated_at = now()
            where force.id = formation.id;
            if formation.supply_units is not null and formation.supply_units > 0 then
              insert into public.military_supply_transactions (
                world_state_id, turn_number, actor_character_id,
                transaction_type, source_formation_id, target_formation_id,
                supply_units, previous_state, resulting_state
              )
              values (
                new.id, new.turn_number, actor_id, 'formation_to_formation',
                formation.id, target_formation.id, formation.supply_units,
                previous_state, jsonb_build_array(
                  jsonb_build_object(
                    'formationId', formation.id,
                    'state', (select to_jsonb(force)
                      from public.military_formations as force
                      where force.id = formation.id)
                  ),
                  jsonb_build_object(
                    'formationId', target_formation.id,
                    'state', (select to_jsonb(force)
                      from public.military_formations as force
                      where force.id = target_formation.id)
                  )
                )
              );
            end if;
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
            v_consequence := 'The co-located formations merged without duplicating troops or known supplies; compatible composition and morale were retained, and one commander was retained.';
        end if;

      when order_row.action ->> 'operation' in ('attack', 'assault') then
        if formation.id is not null and target_formation.id is not null
          and formation.id <> target_formation.id
          and formation.location_id is not null
          and formation.location_id = target_formation.location_id
          and formation.status = 'available'
          and target_formation.status = 'available'
          and formation.troop_strength > 0
          and target_formation.troop_strength > 0
          and formation.allegiance_house_id is distinct from
            target_formation.allegiance_house_id
          and (order_row.action ->> 'operation' <> 'assault'
            or exists (
              select 1 from public.military_sieges as siege
              where siege.location_id = formation.location_id
                and siege.besieger_formation_id = formation.id
                and siege.status = 'invested'
            ))
          and effects_count = 0 then
            select exists (
              select 1 from public.house_location_relations as control
              where control.location_id = formation.location_id
                and control.relation_type = 'current_control'
                and control.house_id = formation.allegiance_house_id
            ) into attacker_defends_location;
            select exists (
              select 1 from public.house_location_relations as control
              where control.location_id = target_formation.location_id
                and control.relation_type = 'current_control'
                and control.house_id = target_formation.allegiance_house_id
            ) into defender_defends_location;
            attacker_power := formation.troop_strength
              * case when formation.morale is null then 1
                else 0.5 + formation.morale / 100 end
              * case formation.readiness_status
                when 'ready' then combat_rules.ready_factor
                when 'exhausted' then combat_rules.exhausted_factor
                else 1 end
              * case formation.supply_status
                when 'short' then combat_rules.shortage_factor
                else 1 end
              * case when formation.commander_character_id is null then 1
                else combat_rules.commander_factor end
              * case when attacker_defends_location
                then combat_rules.controlled_location_defense_factor
                else 1 end;
            defender_power := target_formation.troop_strength
              * case when target_formation.morale is null then 1
                else 0.5 + target_formation.morale / 100 end
              * case target_formation.readiness_status
                when 'ready' then combat_rules.ready_factor
                when 'exhausted' then combat_rules.exhausted_factor
                else 1 end
              * case target_formation.supply_status
                when 'short' then combat_rules.shortage_factor
                else 1 end
              * case when target_formation.commander_character_id is null then 1
                else combat_rules.commander_factor end
              * case when defender_defends_location
                then combat_rules.controlled_location_defense_factor
                else 1 end;
            battle_outcome := case
              when attacker_power >= defender_power * combat_rules.victory_margin
                then 'attacker_victory'
              when defender_power >= attacker_power * combat_rules.victory_margin
                then 'defender_victory'
              else 'stalemate'
            end;
            attacker_loss_fraction := case
              when battle_outcome = 'stalemate'
                or battle_outcome = 'attacker_victory'
                then combat_rules.base_casualty_fraction
              else least(
                combat_rules.maximum_casualty_fraction,
                combat_rules.base_casualty_fraction
                  + combat_rules.differential_casualty_fraction
                    * greatest(0, defender_power / attacker_power - 1)
              )
            end;
            defender_loss_fraction := case
              when battle_outcome = 'stalemate'
                or battle_outcome = 'defender_victory'
                then combat_rules.base_casualty_fraction
              else least(
                combat_rules.maximum_casualty_fraction,
                combat_rules.base_casualty_fraction
                  + combat_rules.differential_casualty_fraction
                    * greatest(0, attacker_power / defender_power - 1)
              )
            end;
            attacker_losses := floor(
              formation.troop_strength::numeric * attacker_loss_fraction
            )::integer;
            defender_losses := floor(
              target_formation.troop_strength::numeric * defender_loss_fraction
            )::integer;
            attacker_result_strength := formation.troop_strength - attacker_losses;
            defender_result_strength := target_formation.troop_strength - defender_losses;
            attacker_result_morale := case
              when formation.morale is null then null
              else greatest(0, formation.morale - case
                when battle_outcome = 'attacker_victory'
                  then combat_rules.winner_morale_loss
                when battle_outcome = 'defender_victory'
                  then combat_rules.loser_morale_loss
                else combat_rules.stalemate_morale_loss
              end)
            end;
            defender_result_morale := case
              when target_formation.morale is null then null
              else greatest(0, target_formation.morale - case
                when battle_outcome = 'defender_victory'
                  then combat_rules.winner_morale_loss
                when battle_outcome = 'attacker_victory'
                  then combat_rules.loser_morale_loss
                else combat_rules.stalemate_morale_loss
              end)
            end;
            combat_factors := jsonb_build_object(
              'attacker', jsonb_build_object(
                'morale', formation.morale,
                'readiness', formation.readiness_status,
                'supplyStatus', formation.supply_status,
                'commanderPresent', formation.commander_character_id is not null,
                'controlsLocation', attacker_defends_location,
                'compositionStatus', formation.composition_status,
                'composition', case when formation.composition_status = 'known'
                  then formation.composition else '{}'::jsonb end
              ),
              'defender', jsonb_build_object(
                'morale', target_formation.morale,
                'readiness', target_formation.readiness_status,
                'supplyStatus', target_formation.supply_status,
                'commanderPresent', target_formation.commander_character_id is not null,
                'controlsLocation', defender_defends_location,
                'compositionStatus', target_formation.composition_status,
                'composition', case when target_formation.composition_status = 'known'
                  then target_formation.composition else '{}'::jsonb end
              ),
              'unsupportedFactors', jsonb_build_array(
                'terrain', 'weather', 'equipment', 'tactics', 'intelligence',
                'reinforcements', 'commanderCapability'
              )
            );
            previous_state := jsonb_build_array(
              jsonb_build_object('formationId', formation.id, 'state', to_jsonb(formation)),
              jsonb_build_object('formationId', target_formation.id, 'state', to_jsonb(target_formation))
            );
            update public.military_formations as force
            set troop_strength = attacker_result_strength,
                morale = attacker_result_morale,
                readiness_status = case
                  when battle_outcome = 'attacker_victory' then 'committed'
                  else 'exhausted'
                end,
                status = case
                  when attacker_result_strength = 0 then 'destroyed'
                  else 'available'
                end,
                updated_turn = new.turn_number, updated_at = now()
            where force.id = formation.id;
            update public.military_formations as force
            set troop_strength = defender_result_strength,
                morale = defender_result_morale,
                readiness_status = case
                  when battle_outcome = 'defender_victory' then 'committed'
                  else 'exhausted'
                end,
                status = case
                  when defender_result_strength = 0 then 'destroyed'
                  else 'available'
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
              outcome, attacker_losses, defender_losses, attacker_power,
              defender_power, combat_context, state_changes
            )
            values (
              new.id, new.turn_number, formation.location_id,
              formation.id, target_formation.id,
              case when order_row.action ->> 'operation' = 'assault'
                then 'assault' else 'field' end,
              battle_outcome, attacker_losses, defender_losses,
              attacker_power, defender_power, combat_factors,
              jsonb_build_array(jsonb_build_object(
                'previousState', previous_state,
                'resultingState', resulting_state
              ))
            )
            returning id into battle_id;
            if order_row.action ->> 'operation' = 'assault' then
              update public.military_sieges as siege
              set progress = least(
                    100,
                    coalesce(siege.progress, 0)
                      + case
                          when battle_outcome = 'attacker_victory' then 15
                          when battle_outcome = 'stalemate' then 5
                          else 0
                        end
                  ),
                  breach_status = case
                    when coalesce(siege.progress, 0)
                      + case
                          when battle_outcome = 'attacker_victory' then 15
                          when battle_outcome = 'stalemate' then 5
                          else 0
                        end >= 100
                      then 'breach'
                    else siege.breach_status
                  end,
                  updated_at = now()
              where siege.location_id = formation.location_id
                and siege.besieger_formation_id = formation.id
                and siege.status = 'invested';
            end if;
            v_state_changes := jsonb_build_array(jsonb_build_object(
              'type', 'battle',
              'id', battle_id,
              'outcome', battle_outcome,
              'attackerLosses', attacker_losses,
              'defenderLosses', defender_losses,
              'attackerPower', attacker_power,
              'defenderPower', defender_power,
              'context', combat_factors,
              'formations', resulting_state
            ));
            v_execution_status := 'executed';
            v_consequence := case battle_outcome
              when 'attacker_victory' then 'The attacker prevailed after combat factors were applied; casualties and morale were calculated by the database, and territorial control remains unchanged.'
              when 'defender_victory' then 'The defender prevailed after combat factors were applied; casualties and morale were calculated by the database, and territorial control remains unchanged.'
              else 'The battle ended in a stalemate; casualties and morale were calculated by the database, and territorial control remains unchanged.'
            end;
        end if;

      when order_row.action ->> 'operation' = 'intercept' then
        if formation.id is not null
          and target_formation.id is not null
          and formation.id <> target_formation.id
          and formation.status = 'available'
          and target_formation.status = 'marching'
          and order_row.action ->> 'targetLocationId' is not null
          and formation.location_id is not null
          and target_formation.location_id is not null
          and formation.location_id = target_formation.location_id
          and exists (
            select 1
            from public.military_movements as movement
            where movement.formation_id = target_formation.id
              and movement.status = 'in_progress'
              and movement.destination_location_id =
                (order_row.action ->> 'targetLocationId')::smallint
              and movement.origin_location_id = formation.location_id
              and movement.origin_location_id = target_formation.location_id
              and movement.elapsed_days < movement.duration_days
              and movement.departure_turn < new.turn_number
          )
          and effects_count = 0 then
          update public.military_movements as movement
          set status = 'intercepted',
              state_note = 'The movement was intercepted before arrival.',
              updated_at = now()
          where movement.formation_id = target_formation.id
            and movement.status = 'in_progress';
          update public.military_formations as force
          set status = 'engaged',
              readiness_status = 'committed',
              updated_turn = new.turn_number,
              updated_at = now()
          where force.id in (formation.id, target_formation.id);
          insert into public.military_engagements (
            world_state_id, turn_number, engagement_type, location_id,
            first_formation_id, second_formation_id, outcome, state_changes
            , primary_formation_id, opposing_formation_id
          )
          values (
            new.id, new.turn_number, 'interception',
            formation.location_id,
            formation.id, target_formation.id, 'pending',
            jsonb_build_array(
              jsonb_build_object(
                'type', 'interception',
                'firstFormationId', formation.id,
                'secondFormationId', target_formation.id,
                'destinationLocationId',
                  (order_row.action ->> 'targetLocationId')::smallint
              )
            ),
            formation.id, target_formation.id
          )
          returning id into engagement_battle_id;
          insert into public.military_engagement_participants (
            engagement_id, formation_id, side, joined_turn
          )
          values
            (engagement_battle_id, formation.id, 'primary', new.turn_number),
            (engagement_battle_id, target_formation.id, 'opposing', new.turn_number)
          on conflict (engagement_id, formation_id)
          do update set joined_turn =
            least(military_engagement_participants.joined_turn, excluded.joined_turn);
          on conflict (engagement_id, formation_id)
          do update set joined_turn =
            least(military_engagement_participants.joined_turn, excluded.joined_turn);
          v_state_changes := jsonb_build_array(jsonb_build_object(
            'type', 'interception',
            'firstFormationId', formation.id,
            'secondFormationId', target_formation.id,
            'locationId', formation.location_id,
            'result', 'The moving formation was intercepted and both forces are engaged.'
          ));
          v_execution_status := 'executed';
          v_consequence := 'The interception engaged the moving formation at their shared recorded current location; no unconfirmed route-point position was assumed.';
        end if;

      when order_row.action ->> 'operation' = 'reinforce' then
        if formation.id is not null
          and target_formation.id is not null
          and formation.id <> target_formation.id
          and formation.status = 'available'
          and formation.location_id is not null
          and formation.location_id = target_formation.location_id
          and target_formation.location_id =
            (order_row.action ->> 'targetLocationId')::smallint
          and effects_count = 0 then
          update public.military_formations as force
          set status = 'engaged',
              readiness_status = 'committed',
              updated_turn = new.turn_number,
              updated_at = now()
          where force.id = formation.id;
          select engagement.id into engagement_battle_id
          from public.military_engagements as engagement
          where engagement.world_state_id = new.id
              and engagement.location_id = formation.location_id
              and engagement.resolved = false
              and exists (
                select 1
                from public.military_engagement_participants as participant
                where participant.engagement_id = engagement.id
                  and participant.formation_id = target_formation.id
              )
          order by engagement.id
          limit 1
          for update;
          if engagement_battle_id is null then
              insert into public.military_engagements (
                world_state_id, turn_number, engagement_type, location_id,
                first_formation_id, second_formation_id, outcome, state_changes,
                primary_formation_id, opposing_formation_id
              )
              values (
                new.id, new.turn_number, 'reinforcement', formation.location_id,
                formation.id, target_formation.id, 'pending',
                jsonb_build_array(jsonb_build_object(
                  'type', 'reinforcement',
                  'formationId', formation.id,
                  'targetFormationId', target_formation.id
                )),
                target_formation.id,
                formation.id
              )
              returning id into engagement_battle_id;
              insert into public.military_engagement_participants (
                engagement_id, formation_id, side, joined_turn
              )
              values (
                engagement_battle_id, target_formation.id,
                'primary', new.turn_number
              )
              on conflict do nothing;
          end;
          insert into public.military_engagement_participants (
            engagement_id, formation_id, side, joined_turn
          )
          values (
              engagement_battle_id, formation.id,
              case
                when formation.allegiance_house_id =
                  target_formation.allegiance_house_id
                  then 'primary'
                else 'opposing'
              end,
              new.turn_number
          )
          on conflict (engagement_id, formation_id)
          do update set joined_turn =
            least(military_engagement_participants.joined_turn, excluded.joined_turn);
          v_state_changes := jsonb_build_array(jsonb_build_object(
            'type', 'reinforcement',
            'formationId', formation.id,
            'targetFormationId', target_formation.id,
            'locationId', formation.location_id
          ));
          v_execution_status := 'executed';
          v_consequence := 'The recorded formation joined the co-located fighting force; reinforcement timing is persisted.';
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
              progress, started_turn, defender_supply_units,
              defender_supply_status, breach_status, defense_morale
            )
            select new.id, location.id, formation.id, control.house_id,
              'invested', 0, 'unknown', null, new.turn_number,
              null, 'unknown', 'unknown', null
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

      when order_row.action ->> 'operation' = 'relieve_siege' then
        if formation.id is not null
          and target_formation.id is not null
          and formation.id <> target_formation.id
          and formation.status = 'available'
          and formation.location_id is not null
          and formation.location_id =
            (order_row.action ->> 'targetLocationId')::smallint
          and exists (
            select 1
            from public.military_sieges as siege
            where siege.location_id = formation.location_id
              and siege.besieger_formation_id = target_formation.id
              and siege.status = 'invested'
          )
          and effects_count = 0 then
          insert into public.military_engagements (
            world_state_id, turn_number, engagement_type, location_id,
            first_formation_id, second_formation_id, outcome, state_changes,
            primary_formation_id, opposing_formation_id
          )
          values (
            new.id, new.turn_number, 'reinforcement', formation.location_id,
            formation.id, target_formation.id, 'pending',
            jsonb_build_array(jsonb_build_object(
              'type', 'siege_relief',
              'reliefFormationId', formation.id,
              'besiegerFormationId', target_formation.id
            )),
            formation.id, target_formation.id
          )
          returning id into engagement_battle_id;
          insert into public.military_engagement_participants (
            engagement_id, formation_id, side, joined_turn
          )
          values
            (engagement_battle_id, formation.id, 'primary', new.turn_number),
            (engagement_battle_id, target_formation.id, 'opposing', new.turn_number)
          update public.military_sieges as siege
          set relief_formation_id = formation.id,
              updated_at = now()
          where siege.location_id = formation.location_id
            and siege.besieger_formation_id = target_formation.id
            and siege.status = 'invested';
          update public.military_formations as force
          set status = 'engaged',
              readiness_status = 'committed',
              updated_turn = new.turn_number,
              updated_at = now()
          where force.id in (formation.id, target_formation.id);
          v_state_changes := jsonb_build_array(jsonb_build_object(
            'type', 'siege',
            'locationId', formation.location_id,
            'status', 'relief_battle_pending',
            'reliefFormationId', formation.id,
            'besiegerFormationId', target_formation.id
          ));
          v_execution_status := 'executed';
          v_consequence := 'The relief formation reached the siege and engaged the besieger. The siege remains invested until the relief battle produces an authoritative result.';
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
        if effects_count = 0
          and formation.id is not null
          and formation.location_id is not null
          and formation.status in ('available', 'marching', 'retreating', 'besieging')
          and order_row.action ->> 'supplyUnits' is not null
          and (order_row.action ->> 'supplyUnits')::integer > 0
          and (
            (order_row.action ->> 'supplyDepotId' is not null
              and target_formation.id is null)
            or (
              order_row.action ->> 'supplyDepotId' is null
              and target_formation.id is not null
              and target_formation.id <> formation.id
              and target_formation.location_id = formation.location_id
              and target_formation.status in (
                'available', 'marching', 'retreating', 'besieging'
              )
              and formation.supply_units is not null
              and target_formation.supply_units is not null
              and target_formation.supply_units
                + (order_row.action ->> 'supplyUnits')::integer
                <= target_formation.supply_capacity_units
              and (order_row.action ->> 'supplyUnits')::integer
                <= formation.supply_units
            )
          ) then
          if order_row.action ->> 'supplyDepotId' is not null then
            select * into supply_depot
            from public.military_supply_depots as depot
            where depot.id = (order_row.action ->> 'supplyDepotId')::bigint
              and depot.location_id = formation.location_id
            for update;
            if found and formation.supply_units is not null
              and supply_depot.supply_units
                >= (order_row.action ->> 'supplyUnits')::integer
              and formation.supply_units
                + (order_row.action ->> 'supplyUnits')::integer
                <= formation.supply_capacity_units then
              previous_state := jsonb_build_array(
                jsonb_build_object('depot', to_jsonb(supply_depot)),
                jsonb_build_object('formation', to_jsonb(formation))
              );
              update public.military_supply_depots as depot
              set supply_units = depot.supply_units
                  - (order_row.action ->> 'supplyUnits')::integer,
                  updated_turn = new.turn_number,
                  updated_at = now()
              where depot.id = supply_depot.id;
              update public.military_formations as force
              set supply_units = force.supply_units
                  + (order_row.action ->> 'supplyUnits')::integer,
                  supply_shortage_days = 0,
                  updated_turn = new.turn_number,
                  updated_at = now()
              where force.id = formation.id;
              resulting_state := jsonb_build_array(
                jsonb_build_object(
                  'depot', (
                    select to_jsonb(depot) from public.military_supply_depots as depot
                    where depot.id = supply_depot.id
                  )
                ),
                jsonb_build_object(
                  'formation', (
                    select to_jsonb(force) from public.military_formations as force
                    where force.id = formation.id
                  )
                )
              );
              insert into public.military_supply_transactions (
                world_state_id, turn_number, actor_character_id,
                transaction_type, source_depot_id, target_formation_id,
                supply_units, previous_state, resulting_state
              )
              values (
                new.id, new.turn_number, actor_id, 'depot_to_formation',
                supply_depot.id, formation.id,
                (order_row.action ->> 'supplyUnits')::integer,
                previous_state, resulting_state
              );
              v_state_changes := jsonb_build_array(jsonb_build_object(
                'type', 'supply_transfer',
                'sourceDepotId', supply_depot.id,
                'targetFormationId', formation.id,
                'supplyUnits', (order_row.action ->> 'supplyUnits')::integer,
                'previousState', previous_state,
                'resultingState', resulting_state
              ));
              v_execution_status := 'executed';
              v_consequence := 'Existing provisions were transferred from a co-located depot; the receiving formation remains subject to its recorded capacity.';
            end if;
          else
            previous_state := jsonb_build_array(
              jsonb_build_object('formationId', formation.id, 'state', to_jsonb(formation)),
              jsonb_build_object('formationId', target_formation.id, 'state', to_jsonb(target_formation))
            );
            update public.military_formations as force
            set supply_units = force.supply_units
                - (order_row.action ->> 'supplyUnits')::integer,
                updated_turn = new.turn_number, updated_at = now()
            where force.id = formation.id;
            update public.military_formations as force
            set supply_units = force.supply_units
                + (order_row.action ->> 'supplyUnits')::integer,
                supply_shortage_days = 0,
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
            insert into public.military_supply_transactions (
              world_state_id, turn_number, actor_character_id,
              transaction_type, source_formation_id, target_formation_id,
              supply_units, previous_state, resulting_state
            )
            values (
              new.id, new.turn_number, actor_id, 'formation_to_formation',
              formation.id, target_formation.id,
              (order_row.action ->> 'supplyUnits')::integer,
              previous_state, resulting_state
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
            v_consequence := 'Known supply units were transferred between co-located formations without creating or duplicating provisions.';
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
alter table public.military_engagements enable row level security;
alter table public.military_engagement_participants enable row level security;
alter table public.military_logistics_rules enable row level security;
alter table public.military_combat_rules enable row level security;
alter table public.military_supply_depots enable row level security;
alter table public.military_supply_transactions enable row level security;
alter table public.military_logistics_events enable row level security;

revoke all on public.military_formations, public.military_movements,
  public.military_battles, public.military_sieges,
  public.military_formation_history, public.military_action_outcomes,
  public.military_logistics_rules, public.military_combat_rules,
  public.military_supply_depots,
  public.military_supply_transactions, public.military_logistics_events,
  public.military_engagements, public.military_engagement_participants
  from public, anon, authenticated;
grant select, insert, update, delete on public.military_formations,
  public.military_movements, public.military_battles, public.military_sieges,
  public.military_formation_history, public.military_action_outcomes,
  public.military_logistics_rules, public.military_combat_rules,
  public.military_supply_depots,
  public.military_supply_transactions, public.military_logistics_events,
  public.military_engagements, public.military_engagement_participants
  to service_role;
grant usage, select on sequence public.military_formations_id_seq,
  public.military_movements_id_seq, public.military_battles_id_seq,
  public.military_sieges_id_seq, public.military_formation_history_id_seq,
  public.military_action_outcomes_id_seq,
  public.military_supply_depots_id_seq,
  public.military_supply_transactions_id_seq,
  public.military_logistics_events_id_seq,
  public.military_engagements_id_seq,
  public.military_engagement_participants_id_seq to service_role;
revoke all on function public.record_military_formation_history()
  from public, anon, authenticated;
revoke all on function public.create_formation_from_ready_muster()
  from public, anon, authenticated;
revoke all on function public.resolve_military_actions_for_turn()
  from public, anon, authenticated;
revoke all on function public.attach_military_action_event()
  from public, anon, authenticated;
revoke all on function public.sync_military_supply_projection()
  from public, anon, authenticated;
revoke all on function public.military_composition_matches_strength(jsonb, integer)
  from public, anon, authenticated;
revoke all on function public.military_split_composition(jsonb, integer, integer, text)
  from public, anon, authenticated;
revoke all on function public.military_merge_composition(jsonb, jsonb)
  from public, anon, authenticated;

commit;
