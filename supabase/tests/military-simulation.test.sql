begin;

do $$
declare
  world public.world_state%rowtype;
  actor_ids integer[];
  next_turn integer;
  house_id bigint;
  opposing_house_id bigint;
  region_id smallint;
  v_origin_location_id smallint;
  v_destination_location_id smallint;
  siege_location_id smallint;
  route_id bigint;
  muster_id bigint;
  muster_formation_id bigint;
  contested_formation_id bigint;
  v_besieger_formation_id bigint;
  defender_formation_id bigint;
  v_attacker_formation_id bigint;
  battle_defender_id bigint;
  shortage_formation_id bigint;
  contextual_attacker_id bigint;
  contextual_defender_id bigint;
  contextual_battle_id bigint;
  contextual_attacker_losses integer;
  contextual_defender_losses integer;
  v_intercept_target_id bigint;
  engagement_id bigint;
  reinforcement_engagement_id bigint;
  split_source_id bigint;
  split_new_formation_id bigint;
  control_house_id bigint;
  current_control_house_id bigint;
begin
  if to_regclass('public.military_formations') is null
    or to_regclass('public.military_action_outcomes') is null
    or to_regclass('public.military_sieges') is null then
    raise exception
      'Run supabase/military-simulation.sql before this regression test.';
  end if;

  select * into world from public.world_state where id = 1;
  if not found then
    raise exception 'A world_state row with id 1 is required.';
  end if;
  next_turn := world.turn_number + 1;

  select array_agg(actor.id order by actor.id)
  into actor_ids
  from (
    select character.id
    from public.playable_characters as character
    where character.is_playable is true
      and not exists (
        select 1
        from public.user_character_assignments as assignment
        where assignment.character_id = character.id
      )
    order by character.id
    limit 6
  ) as actor;
  if coalesce(array_length(actor_ids, 1), 0) <> 6 then
    raise exception 'Six unassigned playable characters are required for military regression.';
  end if;

  select min(house.id), max(house.id)
  into house_id, opposing_house_id
  from public.houses as house;
  if house_id is null or opposing_house_id is null or house_id = opposing_house_id then
    raise exception 'Two canonical houses are required for military regression.';
  end if;
  select region.id into region_id
  from public.world_regions as region
  order by region.id
  limit 1;
  if region_id is null then
    raise exception 'A canonical world region is required for military regression.';
  end if;

  select route.id, route.origin_location_id, route.destination_location_id
  into route_id, v_origin_location_id, v_destination_location_id
  from public.travel_route_options as route
  where route.catalog_status = 'available'
    and route.large_army_days > 7
    and route.origin_location_id <> route.destination_location_id
    and not exists (
      select 1
      from public.travel_route_option_legs as leg
      join public.travel_route_edges as edge on edge.id = leg.route_edge_id
      where leg.route_option_id = route.id
        and (
          edge.availability_status not in ('open', 'unknown')
          or edge.is_blockaded is true
          or edge.is_destroyed is true
          or edge.seasonal_status = 'closed'
        )
    )
  order by route.id
  limit 1;
  if route_id is null then
    raise exception 'An available large-army route longer than one turn is required for military regression.';
  end if;
  update public.travel_route_edges as edge
  set availability_status = 'open'
  from public.travel_route_option_legs as leg
  where leg.route_option_id = route_id
    and leg.route_edge_id = edge.id
    and edge.availability_status = 'unknown';

  select control.location_id, control.house_id
  into siege_location_id, control_house_id
  from public.house_location_relations as control
  where control.relation_type = 'current_control'
    and (
      select count(*) from public.house_location_relations as same_location
      where same_location.location_id = control.location_id
        and same_location.relation_type = 'current_control'
    ) = 1
    and not exists (
      select 1 from public.military_sieges as siege
      where siege.location_id = control.location_id
        and siege.status = 'invested'
    )
  order by control.location_id
  limit 1;
  if siege_location_id is null or control_house_id is null then
    raise exception 'A location with recorded current control is required for military regression.';
  end if;
  select house.id into opposing_house_id
  from public.houses as house
  where house.id <> control_house_id
  order by house.id
  limit 1;
  if opposing_house_id is null then
    raise exception 'A house opposing the recorded territorial controller is required.';
  end if;

  insert into public.game_muster_orders (
    world_state_id, house_id, region_id, assembly_location_id,
    requested_by_character_id, force_size, required_days, elapsed_days,
    status, created_turn
  )
  values (
    1, house_id, region_id, v_origin_location_id, actor_ids[1],
    1200, 7, 7, 'ready', greatest(next_turn, 1)
  )
  returning id into muster_id;
  select formation.id into muster_formation_id
  from public.military_formations as formation
  where formation.source_muster_order_id = muster_id;
  if muster_formation_id is null then
    raise exception 'A completed muster did not create exactly one persistent formation.';
  end if;
  update public.military_formations as formation
  set supply_units = 28
  where formation.id = muster_formation_id;

  insert into public.military_formations (
    world_state_id, formation_name, formation_type, house_id,
    allegiance_house_id, region_id, location_id, troop_strength,
    composition_status, readiness_status, status, created_turn, updated_turn
  )
  values
    (1, 'Military regression contested unit', 'standing_troops', house_id,
      house_id, region_id, v_origin_location_id, 1000, 'unknown', 'unknown',
      'available', next_turn, next_turn),
    (1, 'Military regression besieger', 'standing_troops', opposing_house_id,
      opposing_house_id, region_id, siege_location_id, 1000, 'unknown', 'unknown',
      'available', next_turn, next_turn),
    (1, 'Military regression defender', 'garrison', control_house_id,
      control_house_id, region_id, siege_location_id, 500, 'unknown', 'unknown',
      'available', next_turn, next_turn);

  insert into public.military_formations (
    world_state_id, formation_name, formation_type, house_id,
    allegiance_house_id, region_id, location_id, troop_strength,
    composition_status, readiness_status, status, supply_units,
    created_turn, updated_turn
  )
  values (
    1, 'Military regression shortage attrition', 'standing_troops',
    house_id, house_id, region_id, v_origin_location_id, 1000,
    'unknown', 'ready', 'available', 0, next_turn, next_turn
  )
  returning id into shortage_formation_id;

  insert into public.military_formations (
    world_state_id, formation_name, formation_type, house_id,
    allegiance_house_id, region_id, location_id, troop_strength,
    composition_status, readiness_status, status, supply_units,
    created_turn, updated_turn
  )
  values (
    1, 'Military regression formation lifecycle', 'standing_troops',
    house_id, house_id, region_id, v_origin_location_id, 2000,
    'unknown', 'unknown', 'available', 28, next_turn, next_turn
  )
  returning id into split_source_id;

  select formation.id into contested_formation_id
  from public.military_formations as formation
  where formation.formation_name = 'Military regression contested unit'
    and formation.created_turn = next_turn
  order by formation.id desc
  limit 1;

  select formation.id into v_besieger_formation_id
  from public.military_formations as formation
  where formation.formation_name = 'Military regression besieger'
    and formation.created_turn = next_turn
  order by formation.id desc
  limit 1;
  select formation.id into defender_formation_id
  from public.military_formations as formation
  where formation.formation_name = 'Military regression defender'
    and formation.created_turn = next_turn
  order by formation.id desc
  limit 1;
  select relation.house_id into current_control_house_id
  from public.house_location_relations as relation
  where relation.location_id = siege_location_id
    and relation.relation_type = 'current_control'
  order by relation.id
  limit 1;
  if current_control_house_id is distinct from control_house_id then
    raise exception 'The regression siege location has ambiguous current control.';
  end if;
  update public.houses
  set treasury_amount = 100, treasury_is_estimate = false
  where id = control_house_id;

  insert into public.gameplay_npc_orders (
    world_state_id, turn_number, character_id, action_data,
    resolution_status, military_outcome
  )
  values
    (1, next_turn, actor_ids[1],
      jsonb_build_array(jsonb_build_object(
        'type', 'military_action', 'actorCharacterId', actor_ids[1],
        'operation', 'march', 'formationId', muster_formation_id,
        'targetFormationId', null, 'targetCharacterId', null, 'targetHouseId', null,
        'targetLocationId', v_destination_location_id, 'routeOptionId', route_id,
        'troopStrength', null, 'supplyUnits', null, 'details', 'Regression march.',
        'isPublic', false
      )),
      'accepted',
      jsonb_build_object(
        'actorCharacterId', actor_ids[1], 'result', 'executed',
        'consequence', 'The formation began its recorded march.',
        'effects', jsonb_build_array(jsonb_build_object(
          'type', 'formation', 'formationId', muster_formation_id,
          'troopStrength', 1200, 'morale', null, 'readinessStatus', 'committed',
          'allegianceHouseId', house_id, 'commanderCharacterId', null,
          'status', 'marching', 'supplyUnits', null, 'provisionsDays', null
        ))
      )),
    (1, next_turn, actor_ids[2],
      jsonb_build_array(jsonb_build_object(
        'type', 'military_action', 'actorCharacterId', actor_ids[2],
        'operation', 'appoint_commander', 'formationId', contested_formation_id,
        'targetFormationId', null, 'targetCharacterId', actor_ids[1],
        'targetHouseId', null, 'targetLocationId', null, 'routeOptionId', null,
        'troopStrength', null, 'supplyUnits', null, 'details', 'First command attempt.',
        'isPublic', false
      )),
      'accepted',
      jsonb_build_object(
        'actorCharacterId', actor_ids[2], 'result', 'executed',
        'consequence', 'The first command attempt was proposed.',
        'effects', jsonb_build_array(jsonb_build_object(
          'type', 'formation', 'formationId', contested_formation_id,
          'troopStrength', 1000, 'morale', null, 'readinessStatus', 'unknown',
          'allegianceHouseId', house_id, 'commanderCharacterId', actor_ids[1],
          'status', 'available', 'supplyUnits', null, 'provisionsDays', null
        ))
      )),
    (1, next_turn, actor_ids[3],
      jsonb_build_array(jsonb_build_object(
        'type', 'military_action', 'actorCharacterId', actor_ids[3],
        'operation', 'appoint_commander', 'formationId', contested_formation_id,
        'targetFormationId', null, 'targetCharacterId', actor_ids[4],
        'targetHouseId', null, 'targetLocationId', null, 'routeOptionId', null,
        'troopStrength', null, 'supplyUnits', null, 'details', 'Conflicting command attempt.',
        'isPublic', false
      )),
      'accepted',
      jsonb_build_object(
        'actorCharacterId', actor_ids[3], 'result', 'executed',
        'consequence', 'The competing command attempt was proposed.',
        'effects', jsonb_build_array(jsonb_build_object(
          'type', 'formation', 'formationId', contested_formation_id,
          'troopStrength', 1000, 'morale', null, 'readinessStatus', 'unknown',
          'allegianceHouseId', house_id, 'commanderCharacterId', actor_ids[4],
          'status', 'available', 'supplyUnits', null, 'provisionsDays', null
        ))
      )),
    (1, next_turn, actor_ids[4],
      jsonb_build_array(jsonb_build_object(
        'type', 'military_action', 'actorCharacterId', actor_ids[4],
        'operation', 'invest_siege', 'formationId', v_besieger_formation_id,
        'targetFormationId', null, 'targetCharacterId', null, 'targetHouseId', null,
        'targetLocationId', siege_location_id, 'routeOptionId', null,
        'troopStrength', null, 'supplyUnits', null, 'details', 'Invest the recorded castle.',
        'isPublic', false
      )),
      'accepted',
      jsonb_build_object(
        'actorCharacterId', actor_ids[4], 'result', 'executed',
        'consequence', 'The siege was invested.',
        'effects', jsonb_build_array(jsonb_build_object(
          'type', 'formation', 'formationId', v_besieger_formation_id,
          'troopStrength', 1000, 'morale', null, 'readinessStatus', 'committed',
          'allegianceHouseId', opposing_house_id, 'commanderCharacterId', null,
          'status', 'besieging', 'supplyUnits', null, 'provisionsDays', null
        ))
        )),
    (1, next_turn, actor_ids[5],
        jsonb_build_array(jsonb_build_object(
          'type', 'military_action', 'actorCharacterId', actor_ids[5],
          'operation', 'procure_supplies', 'formationId', null,
          'targetFormationId', null, 'targetCharacterId', null,
          'targetHouseId', control_house_id, 'targetLocationId', siege_location_id,
          'routeOptionId', null, 'troopStrength', null, 'supplyUnits', 20,
          'supplyDepotId', null, 'details', 'Regression depot procurement.',
          'isPublic', false
        )),
        'accepted',
        jsonb_build_object(
          'actorCharacterId', actor_ids[5], 'result', 'executed',
          'consequence', 'The recorded treasury funds the provisions.',
          'effects', '[]'::jsonb
        )),
    (1, next_turn, actor_ids[6],
      jsonb_build_array(jsonb_build_object(
        'type', 'military_action', 'actorCharacterId', actor_ids[6],
        'operation', 'split', 'formationId', split_source_id,
        'targetFormationId', null, 'targetCharacterId', null,
        'targetHouseId', null, 'targetLocationId', null, 'routeOptionId', null,
        'troopStrength', 1000, 'supplyUnits', 7, 'supplyDepotId', null,
        'details', 'Military regression division.', 'isPublic', false
      )),
      'accepted',
      jsonb_build_object(
        'actorCharacterId', actor_ids[6], 'result', 'executed',
        'consequence', 'The formation was divided from recorded forces.',
        'effects', '[]'::jsonb
      ))
  on conflict (world_state_id, turn_number, character_id)
  do update set
    action_data = excluded.action_data,
    resolution_status = excluded.resolution_status,
    military_outcome = excluded.military_outcome;

  update public.world_state set turn_number = next_turn where id = 1;

  if (
    select formation.supply_units
    from public.military_formations as formation
    where formation.id = muster_formation_id
  ) <> 14 or (
    select formation.supply_status
    from public.military_formations as formation
    where formation.id = muster_formation_id
  ) <> 'supplied' then
    raise exception 'A supplied formation did not consume the correct provisions for one seven-day turn.';
  end if;

  if not exists (
    select 1
    from public.military_logistics_events as event
    where event.world_state_id = 1
      and event.turn_number = next_turn
      and event.formation_id = shortage_formation_id
      and event.supply_consumed = 0
      and event.shortage_days = 7
      and event.casualties = 70
  ) or (
    select formation.troop_strength
    from public.military_formations as formation
    where formation.id = shortage_formation_id
  ) <> 930 then
    raise exception 'A seven-day provisions shortage did not persist its calculated attrition.';
  end if;

  select formation.id into split_new_formation_id
  from public.military_formations as formation
  where formation.formation_name = 'Military regression division.'
    and formation.created_turn = next_turn
  order by formation.id desc
  limit 1;
  if split_new_formation_id is null or (
    select formation.troop_strength
    from public.military_formations as formation
    where formation.id = split_source_id
  ) is distinct from 1000 or (
    select formation.troop_strength
    from public.military_formations as formation
    where formation.id = split_new_formation_id
  ) is distinct from 1000 or (
    select sum(formation.supply_units)
    from public.military_formations as formation
    where formation.id in (split_source_id, split_new_formation_id)
  ) is distinct from 14 or (
    select formation.supply_units
    from public.military_formations as formation
    where formation.id = split_source_id
  ) is distinct from 7 or (
    select formation.supply_units
    from public.military_formations as formation
    where formation.id = split_new_formation_id
  ) is distinct from 7 then
    raise exception 'Formation splitting did not preserve total troops and known provisions.';
  end if;

  if not exists (
    select 1
    from public.military_supply_depots as depot
    where depot.house_id = control_house_id
      and depot.location_id = siege_location_id
      and depot.supply_units = 20
  ) or (
    select house.treasury_amount
    from public.houses as house
    where house.id = control_house_id
  ) <> 80 then
    raise exception 'Supply procurement did not debit treasury and create a stocked depot atomically.';
  end if;

  if not exists (
    select 1 from public.military_movements as movement
    where movement.formation_id = muster_formation_id
      and movement.origin_location_id = v_origin_location_id
      and movement.destination_location_id = v_destination_location_id
      and movement.status = 'in_progress'
  ) or (
    select formation.location_id from public.military_formations as formation
    where formation.id = muster_formation_id
  ) is distinct from v_origin_location_id then
    raise exception 'A march did not persist its route or moved the formation before arrival.';
  end if;

  if (
    select formation.commander_character_id
    from public.military_formations as formation
    where formation.id = contested_formation_id
  ) is not null
    or (
      select count(*) from public.military_action_outcomes as outcome
      where outcome.world_state_id = 1
        and outcome.turn_number = next_turn
        and outcome.actor_character_id = any(actor_ids[2:3])
        and outcome.execution_status = 'resisted'
    ) <> 2 then
    raise exception 'Conflicting formation orders were not withheld together.';
  end if;

  if not exists (
    select 1 from public.military_sieges as siege
    where siege.location_id = siege_location_id
      and siege.besieger_formation_id = v_besieger_formation_id
      and siege.status = 'invested'
  ) or (
    select relation.house_id from public.house_location_relations as relation
    where relation.location_id = siege_location_id
      and relation.relation_type = 'current_control'
    order by relation.id
    limit 1
  ) is distinct from control_house_id then
    raise exception 'Siege investment changed territorial control or was not persisted.';
  end if;

  next_turn := next_turn + 1;
  insert into public.gameplay_npc_orders (
    world_state_id, turn_number, character_id, action_data,
    resolution_status, military_outcome
  )
  values (
    1, next_turn, actor_ids[5],
    jsonb_build_array(jsonb_build_object(
      'type', 'military_action', 'actorCharacterId', actor_ids[5],
      'operation', 'surrender', 'formationId', defender_formation_id,
      'targetFormationId', v_besieger_formation_id, 'targetCharacterId', null,
      'targetHouseId', null, 'targetLocationId', siege_location_id,
      'routeOptionId', null, 'troopStrength', null, 'supplyUnits', null,
      'details', 'Regression surrender.', 'isPublic', false
    )),
    'accepted',
    jsonb_build_object(
      'actorCharacterId', actor_ids[5], 'result', 'executed',
      'consequence', 'The defenders surrendered to the recorded besieger.',
      'effects', jsonb_build_array(jsonb_build_object(
        'type', 'formation', 'formationId', defender_formation_id,
        'troopStrength', 500, 'morale', null, 'readinessStatus', 'committed',
        'allegianceHouseId', control_house_id, 'commanderCharacterId', null,
        'status', 'surrendered', 'supplyUnits', null, 'provisionsDays', null
      ))
    )
  ),
  (
    1, next_turn, actor_ids[6],
    jsonb_build_array(jsonb_build_object(
      'type', 'military_action', 'actorCharacterId', actor_ids[6],
      'operation', 'merge', 'formationId', split_source_id,
      'targetFormationId', split_new_formation_id, 'targetCharacterId', null,
      'targetHouseId', null, 'targetLocationId', null, 'routeOptionId', null,
      'troopStrength', null, 'supplyUnits', null, 'supplyDepotId', null,
      'details', 'Military regression consolidation.', 'isPublic', false
    )),
    'accepted',
    jsonb_build_object(
      'actorCharacterId', actor_ids[6], 'result', 'executed',
      'consequence', 'The co-located formations were consolidated.',
      'effects', '[]'::jsonb
    )
  );
  update public.world_state set turn_number = next_turn where id = 1;

  if (
    select formation.troop_strength
    from public.military_formations as formation
    where formation.id = split_source_id
  ) <> 0 or (
    select formation.status
    from public.military_formations as formation
    where formation.id = split_source_id
  ) <> 'disbanded' or (
    select formation.troop_strength
    from public.military_formations as formation
    where formation.id = split_new_formation_id
  ) is distinct from 2000 or (
    select formation.supply_units
    from public.military_formations as formation
    where formation.id = split_new_formation_id
  ) is distinct from 0 then
    raise exception 'Formation merging duplicated or discarded known troop and supply totals.';
  end if;

  if not exists (
    select 1 from public.political_territorial_control_history as history
    where history.world_state_id = 1
      and history.turn_number = next_turn
      and history.location_id = siege_location_id
      and history.previous_house_id = control_house_id
      and history.new_house_id = opposing_house_id
  ) or (
    select relation.house_id from public.house_location_relations as relation
    where relation.location_id = siege_location_id
      and relation.relation_type = 'current_control'
    order by relation.id
    limit 1
  ) is distinct from opposing_house_id then
    raise exception 'A validated surrender did not record its territorial consequence.';
  end if;

  next_turn := next_turn + 1;
  insert into public.military_formations (
    world_state_id, formation_name, formation_type, house_id,
    allegiance_house_id, region_id, location_id, troop_strength,
    composition_status, readiness_status, status, created_turn, updated_turn
  )
  values
    (1, 'Military regression attacker', 'standing_troops', house_id,
      house_id, region_id, v_destination_location_id, 1000, 'unknown', 'unknown',
      'available', next_turn, next_turn),
    (1, 'Military regression battle defender', 'standing_troops', opposing_house_id,
      opposing_house_id, region_id, v_destination_location_id, 800, 'unknown', 'unknown',
      'available', next_turn, next_turn);
  select formation.id into v_attacker_formation_id
  from public.military_formations as formation
  where formation.formation_name = 'Military regression attacker'
    and formation.created_turn = next_turn
  order by formation.id desc limit 1;
  select formation.id into battle_defender_id
  from public.military_formations as formation
  where formation.formation_name = 'Military regression battle defender'
    and formation.created_turn = next_turn
  order by formation.id desc limit 1;
  insert into public.military_formations (
    world_state_id, formation_name, formation_type, house_id,
    allegiance_house_id, region_id, location_id, troop_strength,
    composition_status, morale, readiness_status, status, supply_units,
    created_turn, updated_turn
  )
  values
    (1, 'Military regression contextual attacker', 'standing_troops',
      control_house_id, control_house_id, region_id, siege_location_id, 1000,
      'unknown', 60, 'ready', 'available', 14, next_turn, next_turn),
    (1, 'Military regression contextual defender', 'standing_troops',
      opposing_house_id, opposing_house_id, region_id, siege_location_id, 800,
      'unknown', 50, 'committed', 'available', 14, next_turn, next_turn);
  select formation.id into contextual_attacker_id
  from public.military_formations as formation
  where formation.formation_name = 'Military regression contextual attacker'
    and formation.created_turn = next_turn
  order by formation.id desc limit 1;
  select formation.id into contextual_defender_id
  from public.military_formations as formation
  where formation.formation_name = 'Military regression contextual defender'
    and formation.created_turn = next_turn
  order by formation.id desc limit 1;

  insert into public.gameplay_npc_orders (
    world_state_id, turn_number, character_id, action_data,
    resolution_status, military_outcome
  )
  values (
    1, next_turn, actor_ids[5],
    jsonb_build_array(jsonb_build_object(
      'type', 'military_action',       'actorCharacterId', actor_ids[5],
      'operation', 'attack', 'formationId', v_attacker_formation_id,
      'targetFormationId', battle_defender_id, 'targetCharacterId', null,
      'targetHouseId', null, 'targetLocationId', v_destination_location_id,
      'routeOptionId', null, 'troopStrength', null, 'supplyUnits', null,
      'details', 'Regression casualty-bound test.', 'isPublic', false
    )),
    'accepted',
    jsonb_build_object(
      'actorCharacterId', actor_ids[5], 'result', 'executed',
      'consequence', 'Proposed losses exceed the actual attacking force.',
      'effects', jsonb_build_array(
        jsonb_build_object(
          'type', 'formation', 'formationId', v_attacker_formation_id,
          'troopStrength', 1001, 'morale', null, 'readinessStatus', 'available',
          'allegianceHouseId', house_id, 'commanderCharacterId', null,
          'status', 'available', 'supplyUnits', null, 'provisionsDays', null
        ),
        jsonb_build_object(
          'type', 'formation', 'formationId', battle_defender_id,
          'troopStrength', 800, 'morale', null, 'readinessStatus', 'available',
          'allegianceHouseId', opposing_house_id, 'commanderCharacterId', null,
          'status', 'available', 'supplyUnits', null, 'provisionsDays', null
        )
      )
    )
  ),
  (
    1, next_turn, actor_ids[6],
    jsonb_build_array(jsonb_build_object(
      'type', 'military_action', 'actorCharacterId', actor_ids[6],
      'operation', 'attack', 'formationId', contextual_attacker_id,
      'targetFormationId', contextual_defender_id, 'targetCharacterId', null,
      'targetHouseId', null, 'targetLocationId', siege_location_id,
      'routeOptionId', null, 'troopStrength', null, 'supplyUnits', null,
      'supplyDepotId', null, 'details', 'Contextual combat regression.',
      'isPublic', false
    )),
    'accepted',
    jsonb_build_object(
      'actorCharacterId', actor_ids[6], 'result', 'executed',
      'consequence', 'The database evaluates the recorded force condition.',
      'effects', '[]'::jsonb
    )
  );
  update public.world_state set turn_number = next_turn where id = 1;

  if exists (
    select 1 from public.military_battles as battle
    where battle.world_state_id = 1
      and battle.turn_number = next_turn
      and battle.attacker_formation_id = v_attacker_formation_id
  ) or not exists (
    select 1 from public.military_action_outcomes as outcome
    where outcome.world_state_id = 1
      and outcome.turn_number = next_turn
      and outcome.actor_character_id = actor_ids[5]
      and outcome.execution_status = 'failed'
      and jsonb_array_length(outcome.state_changes) = 0
  ) then
    raise exception 'Combat committed casualty effects exceeding actual troop strength.';
  end if;

  select battle.id, battle.attacker_losses, battle.defender_losses
  into contextual_battle_id, contextual_attacker_losses, contextual_defender_losses
  from public.military_battles as battle
  where battle.world_state_id = 1
    and battle.turn_number = next_turn
    and battle.attacker_formation_id = contextual_attacker_id
    and battle.defender_formation_id = contextual_defender_id
    and battle.attacker_power is not null
    and battle.defender_power is not null
    and battle.combat_context -> 'unsupportedFactors' ? 'terrain';
  if contextual_battle_id is null
    or contextual_attacker_losses is null
    or contextual_attacker_losses < 0
    or contextual_attacker_losses > 1000
    or contextual_defender_losses is null
    or contextual_defender_losses < 0
    or contextual_defender_losses > 800
    or (
    select formation.troop_strength
    from public.military_formations as formation
    where formation.id = contextual_attacker_id
  ) is distinct from 1000 - contextual_attacker_losses or (
    select formation.troop_strength
    from public.military_formations as formation
    where formation.id = contextual_defender_id
  ) is distinct from 800 - contextual_defender_losses or (
    select relation.house_id
    from public.house_location_relations as relation
    where relation.location_id = siege_location_id
      and relation.relation_type = 'current_control'
    order by relation.id
    limit 1
  ) is distinct from opposing_house_id then
    raise exception 'Contextual combat did not calculate and persist bounded casualties without changing territory.';
  end if;

  insert into public.military_formations (
    world_state_id, formation_name, formation_type, house_id,
    allegiance_house_id, region_id, location_id, troop_strength,
    composition_status, readiness_status, status, supply_units,
    created_turn, updated_turn
  )
  values (
    1, 'Military regression interception target', 'standing_troops',
    house_id, house_id, region_id, v_origin_location_id, 1000,
    'unknown', 'ready', 'marching', 14, next_turn, next_turn
  )
  returning id into v_intercept_target_id;
  insert into public.military_movements (
    world_state_id, formation_id, route_option_id,
    origin_location_id, destination_location_id, duration_days,
    elapsed_days, departure_turn, status
  )
  select
    1, v_intercept_target_id, route.id,
    v_origin_location_id, v_destination_location_id, route.large_army_days,
    0, next_turn, 'in_progress'
  from public.travel_route_options as route
  where route.id = route_id;
  update public.military_formations as formation
  set location_id = v_origin_location_id,
      status = 'available'
  where formation.id = v_besieger_formation_id;
  update public.military_formations as formation
  set location_id = v_origin_location_id,
      status = 'available'
  where formation.id in (contextual_attacker_id, contextual_defender_id);
  if not exists (
    select 1
    from public.military_formations as reinforcing_force
    join public.military_formations as target_force
      on target_force.id = contextual_defender_id
    where reinforcing_force.id = contextual_attacker_id
      and reinforcing_force.location_id = v_origin_location_id
      and target_force.location_id = v_origin_location_id
      and reinforcing_force.location_id = target_force.location_id
  ) then
    raise exception 'The reinforcement regression requires both formations at the requested location.';
  end if;
  if not exists (
    select 1
    from public.military_movements as movement
    where movement.formation_id = v_intercept_target_id
      and movement.route_option_id = route_id
      and movement.origin_location_id = v_origin_location_id
      and movement.destination_location_id = v_destination_location_id
      and movement.status = 'in_progress'
      and movement.elapsed_days + 7 < movement.duration_days
      and movement.departure_turn < next_turn + 1
  ) then
    raise exception 'The interception regression requires a real movement still in transit on the next turn.';
  end if;

  insert into public.gameplay_npc_orders (
    world_state_id, turn_number, character_id, action_data,
    resolution_status, military_outcome
  )
  values (
    1, next_turn + 1, actor_ids[1],
    jsonb_build_array(jsonb_build_object(
      'type', 'military_action', 'actorCharacterId', actor_ids[1],
      'operation', 'intercept', 'formationId', v_besieger_formation_id,
      'targetFormationId', v_intercept_target_id, 'targetCharacterId', null,
      'targetHouseId', null, 'targetLocationId', v_destination_location_id,
      'routeOptionId', route_id, 'troopStrength', null, 'supplyUnits', null,
      'supplyDepotId', null, 'details', 'Real-path interception regression.',
      'isPublic', false
    )),
    'accepted',
    jsonb_build_object(
      'actorCharacterId', actor_ids[1], 'result', 'executed',
      'consequence', 'The real interception attempt is recorded.',
      'effects', '[]'::jsonb
    )
  )
  on conflict do nothing;
  insert into public.gameplay_npc_orders (
    world_state_id, turn_number, character_id, action_data,
    resolution_status, military_outcome
  )
  values (
    1, next_turn + 1, actor_ids[2],
    jsonb_build_array(jsonb_build_object(
      'type', 'military_action', 'actorCharacterId', actor_ids[2],
      'operation', 'reinforce', 'formationId', contextual_attacker_id,
      'targetFormationId', contextual_defender_id, 'targetCharacterId', null,
      'targetHouseId', null, 'targetLocationId', v_origin_location_id,
      'routeOptionId', null, 'troopStrength', null, 'supplyUnits', null,
      'supplyDepotId', null, 'details', 'Real-path reinforcement regression.',
      'isPublic', false
    )),
    'accepted',
    jsonb_build_object(
      'actorCharacterId', actor_ids[2], 'result', 'executed',
      'consequence', 'The real reinforcement attempt is recorded.',
      'effects', '[]'::jsonb
    )
  )
  on conflict do nothing;

  update public.world_state set turn_number = next_turn + 1 where id = 1;

  select engagement.id into engagement_id
  from public.military_engagements as engagement
  where engagement.world_state_id = 1
    and engagement.turn_number = next_turn + 1
    and engagement.engagement_type = 'interception'
  order by engagement.id desc
  limit 1;

  if engagement_id is null then
    raise exception 'A real intercept order did not create a pending engagement.';
  end if;

  select engagement.id into reinforcement_engagement_id
  from public.military_engagements as engagement
  join public.military_engagement_participants as participant
    on participant.engagement_id = engagement.id
  where engagement.world_state_id = 1
    and engagement.turn_number = next_turn + 1
    and engagement.engagement_type = 'reinforcement'
    and participant.formation_id = contextual_attacker_id
    and participant.side = 'opposing'
  order by engagement.id desc
  limit 1;

  if reinforcement_engagement_id is null or not exists (
    select 1
    from public.military_action_outcomes as outcome
    where outcome.world_state_id = 1
      and outcome.turn_number = next_turn + 1
      and outcome.actor_character_id = actor_ids[2]
      and outcome.operation = 'reinforce'
      and outcome.execution_status = 'executed'
  ) or not exists (
    select 1
    from public.military_engagement_participants as participant
    where participant.engagement_id = reinforcement_engagement_id
      and participant.formation_id = contextual_attacker_id
      and participant.side = 'opposing'
      and participant.joined_turn = next_turn + 1
  ) then
    raise exception 'A co-located real reinforcement order did not execute and persist its participant with the correct joined turn.';
  end if;

  update public.world_state set turn_number = next_turn + 1 where id = 1;
  if (
    select count(*)
    from public.military_engagement_participants as participant
    where participant.engagement_id = reinforcement_engagement_id
      and participant.formation_id = contextual_attacker_id
  ) <> 1 then
    raise exception 'Retrying the completed turn duplicated reinforcement participation.';
  end if;

  update public.world_state set turn_number = next_turn + 2 where id = 1;

  if not exists (
    select 1
    from public.military_engagements as engagement
    where engagement.id = engagement_id
      and engagement.resolved = true
      and engagement.battle_id is not null
  ) or not exists (
    select 1
    from public.military_battles as battle
    where battle.world_state_id = 1
      and battle.location_id = (
        select engagement.location_id
        from public.military_engagements as engagement
        where engagement.id = engagement_id
      )
      and battle.attacker_formation_id = v_besieger_formation_id
      and battle.defender_formation_id = v_intercept_target_id
  ) then
    raise exception 'Interception did not resolve into a persisted authoritative battle.';
  end if;
end
$$;

rollback;
