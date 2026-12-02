export type AuthorityPositionRow = {
  id: number;
  entity_id: number;
  character_id: number | null;
  position_name: string;
  responsibilities: string | null;
  scope_region_id: number | null;
  scope_location_id: number | null;
  appointment_basis: string;
  position_status: string;
  recognition_status: string;
  is_disputed: boolean;
  is_public: boolean;
  recognized_by: string | null;
  valid_from_turn: number;
  valid_through_turn: number | null;
};

export type DelegationRow = {
  id: number;
  authority_position_id: number;
  delegator_character_id: number;
  delegate_character_id: number;
  responsibilities: string;
  scope_region_id: number | null;
  scope_location_id: number | null;
  status: string;
  recognition_status: string;
  is_public: boolean;
  starts_turn: number;
  ends_turn: number | null;
};

export type CharacterCampaignIntelligence = {
  authorityPositions: {
    id: number;
    name: string;
    entity: string | null;
    responsibilities: string | null;
    scopeRegion: string | null;
    scopeLocation: string | null;
    appointmentBasis: string;
    positionStatus: string;
    recognitionStatus: string;
    disputed: boolean;
    public: boolean;
    recognizedBy: string | null;
    current: boolean;
  }[];
  delegations: {
    id: number;
    direction: "granted" | "received";
    positionName: string | null;
    otherCharacter: string | null;
    responsibilities: string;
    scopeRegion: string | null;
    scopeLocation: string | null;
    status: string;
    recognitionStatus: string;
    public: boolean;
    current: boolean;
  }[];
  recognitions: {
    id: number;
    positionName: string | null;
    recognizedBy: string | null;
    status: string;
    public: boolean;
    turn: number;
  }[];
  authorityChanges: {
    id: number;
    turn: number;
    change: string;
    publicSummary: string | null;
  }[];
  journeys: {
    id: number;
    origin: string | null;
    destination: string | null;
    status: string;
    participationStatus: string;
    partyType: string;
    partySize: number | null;
    elapsedDays: number;
    estimatedDurationDays: number | null;
    distanceTravelledMiles: number;
    estimatedArrivalAt: string | null;
    delayDays: number;
    delayReason: string | null;
    currentTransitNode: string | null;
    currentLeg: {
      status: string;
      from: string | null;
      to: string | null;
      estimatedDays: number | null;
      delayDays: number;
    } | null;
  }[];
  formations: {
    id: number;
    name: string;
    type: string;
    strength: number;
    compositionStatus: string;
    house: string | null;
    allegiance: string | null;
    commander: string | null;
    underYourCommand: boolean;
    region: string | null;
    location: string | null;
    status: string;
    readiness: string;
    morale: number | null;
    supplyUnits: number | null;
    supplyCapacityUnits: number;
    supplyStatus: string;
    shortageDays: number;
    provisionsDays: number | null;
    public: boolean;
    movement: {
      status: string;
      origin: string | null;
      destination: string | null;
      elapsedDays: number;
      durationDays: number;
    } | null;
  }[];
  musters: {
    id: number;
    requester: string | null;
    forceSize: number;
    region: string | null;
    assemblyLocation: string | null;
    status: string;
    requiredDays: number;
    elapsedDays: number;
    formationCreated: boolean;
  }[];
  publicDepots: {
    id: number;
    house: string | null;
    location: string | null;
    supplyUnits: number;
  }[];
};

export type CampaignIntelligenceProjectionInput = {
  positions: AuthorityPositionRow[];
  delegations: DelegationRow[];
  recognitions: {
    id: number;
    authority_position_id: number;
    recognized_by_character_id: number;
    recognition_status: string;
    is_public: boolean;
    turn_number: number;
  }[];
  authorityHistory: {
    id: number;
    authority_position_id: number | null;
    changed_by_character_id: number | null;
    turn_number: number;
    change_type: string;
    source_event_id: number | null;
  }[];
  publicEvents: { id: number; public_summary: string | null }[];
  entities: { id: number; name: string }[];
  characters: { id: number; display_name: string }[];
  houses: { id: number; name: string }[];
  regions: { id: number; name: string }[];
  locations: { id: number; name: string }[];
  journeyParticipants: {
    journey_id: number;
    character_id: number | null;
    participation_status: string;
  }[];
  journeys: {
    id: number;
    origin_location_id: number;
    destination_location_id: number;
    status: string;
    party_type: string;
    party_size: number | null;
    current_leg_sequence: number | null;
    current_transit_node_id: number | null;
    distance_travelled_miles: number;
    elapsed_days: number;
    estimated_duration_days: number | null;
    estimated_arrival_at: string | null;
    delay_days: number;
    delay_reason: string | null;
  }[];
  journeyLegs: {
    journey_id: number;
    sequence_number: number;
    route_option_leg_id: number | null;
    status: string;
    estimated_days: number | null;
    delay_days: number;
  }[];
  routeOptionLegs: {
    id: number;
    from_location_id: number;
    to_location_id: number;
  }[];
  transitNodes: { id: number; node_name: string }[];
  formations: {
    id: number;
    source_muster_order_id: number | null;
    formation_name: string;
    formation_type: string;
    house_id: number | null;
    allegiance_house_id: number | null;
    commander_character_id: number | null;
    region_id: number | null;
    location_id: number | null;
    troop_strength: number;
    composition_status: string;
    morale: number | null;
    readiness_status: string;
    status: string;
    supply_units: number | null;
    supply_capacity_units: number;
    supply_status: string;
    supply_shortage_days: number;
    provisions_days: number | null;
    is_public: boolean;
  }[];
  militaryMovements: {
    formation_id: number;
    origin_location_id: number;
    destination_location_id: number;
    duration_days: number;
    elapsed_days: number;
    status: string;
  }[];
  musterOrders: {
    id: number;
    requested_by_character_id: number;
    force_size: number;
    region_id: number;
    assembly_location_id: number | null;
    status: string;
    required_days: number;
    elapsed_days: number;
  }[];
  createdMusterOrderIds: number[];
  publicDepots: {
    id: number;
    house_id: number;
    location_id: number;
    supply_units: number;
    is_public: boolean;
  }[];
  currentTurn: number;
};

export function assertCampaignCharacterAssignment<
  T extends { user_id: string; character_id: number },
>(
  assignment: T | null,
  userId: string,
  characterId: number,
): asserts assignment is T {
  if (
    !assignment ||
    assignment.user_id !== userId ||
    assignment.character_id !== characterId
  ) {
    throw new Error("The requested character is not assigned to this account.");
  }
}

export function readProjectionRows<T>(
  result: { data: T[] | null; error: { message: string } | null },
  context: string,
): T[] {
  if (result.error) {
    throw new Error(`Unable to load ${context}: ${result.error.message}`);
  }
  if (result.data === null) {
    throw new Error(`Unable to load ${context}: the query returned no data.`);
  }
  return result.data;
}

export function projectCharacterCampaignIntelligence(
  characterId: number,
  input: CampaignIntelligenceProjectionInput,
): CharacterCampaignIntelligence {
  const characterNames = new Map(input.characters.map((row) => [row.id, row.display_name]));
  const houseNames = new Map(input.houses.map((row) => [row.id, row.name]));
  const regionNames = new Map(input.regions.map((row) => [row.id, row.name]));
  const locationNames = new Map(input.locations.map((row) => [row.id, row.name]));
  const entityNames = new Map(input.entities.map((row) => [row.id, row.name]));
  const positionById = new Map(input.positions.map((row) => [row.id, row]));
  const ownPositions = input.positions.filter((row) => row.character_id === characterId);
  const relevantDelegations = input.delegations.filter(
    (row) =>
      row.delegator_character_id === characterId ||
      row.delegate_character_id === characterId,
  );
  const relevantPositionIds = new Set([
    ...ownPositions.map((row) => row.id),
    ...relevantDelegations.map((row) => row.authority_position_id),
    ...input.recognitions
      .filter((row) => row.recognized_by_character_id === characterId)
      .map((row) => row.authority_position_id),
  ]);
  const publicEventById = new Map(
    input.publicEvents
      .filter((row) => row.public_summary !== null)
      .map((row) => [row.id, row.public_summary as string]),
  );
  const currentPosition = (row: AuthorityPositionRow) =>
    row.position_status === "active" &&
    row.recognition_status === "recognized" &&
    !row.is_disputed &&
    row.valid_from_turn <= input.currentTurn &&
    (row.valid_through_turn === null || row.valid_through_turn >= input.currentTurn);
  const currentDelegation = (row: DelegationRow) =>
    row.status === "active" &&
    row.recognition_status === "recognized" &&
    row.starts_turn <= input.currentTurn &&
    (row.ends_turn === null || row.ends_turn >= input.currentTurn);

  const authorityPositions = ownPositions.map((row) => ({
    id: row.id,
    name: row.position_name,
    entity: entityNames.get(row.entity_id) ?? null,
    responsibilities: row.responsibilities,
    scopeRegion: row.scope_region_id === null ? null : regionNames.get(row.scope_region_id) ?? null,
    scopeLocation: row.scope_location_id === null ? null : locationNames.get(row.scope_location_id) ?? null,
    appointmentBasis: row.appointment_basis,
    positionStatus: row.position_status,
    recognitionStatus: row.recognition_status,
    disputed: row.is_disputed,
    public: row.is_public,
    recognizedBy: row.recognized_by,
    current: currentPosition(row),
  }));
  const delegations = relevantDelegations
    .filter((row) => ["active", "contested", "unknown"].includes(row.status))
    .map((row) => ({
      id: row.id,
      direction: row.delegator_character_id === characterId ? "granted" as const : "received" as const,
      positionName: positionById.get(row.authority_position_id)?.position_name ?? null,
      otherCharacter: characterNames.get(
        row.delegator_character_id === characterId
          ? row.delegate_character_id
          : row.delegator_character_id,
      ) ?? null,
      responsibilities: row.responsibilities,
      scopeRegion: row.scope_region_id === null ? null : regionNames.get(row.scope_region_id) ?? null,
      scopeLocation: row.scope_location_id === null ? null : locationNames.get(row.scope_location_id) ?? null,
      status: row.status,
      recognitionStatus: row.recognition_status,
      public: row.is_public,
      current: currentDelegation(row),
    }));
  const recognitions = input.recognitions
    .filter(
      (row) =>
        relevantPositionIds.has(row.authority_position_id) &&
        (row.is_public || row.recognized_by_character_id === characterId),
    )
    .map((row) => ({
      id: row.id,
      positionName: positionById.get(row.authority_position_id)?.position_name ?? null,
      recognizedBy: characterNames.get(row.recognized_by_character_id) ?? null,
      status: row.recognition_status,
      public: row.is_public,
      turn: row.turn_number,
    }));
  const authorityChanges = input.authorityHistory
    .filter((row) => {
      if (row.authority_position_id === null || !relevantPositionIds.has(row.authority_position_id)) {
        return false;
      }
      return (
        row.changed_by_character_id === characterId ||
        (row.source_event_id !== null && publicEventById.has(row.source_event_id))
      );
    })
    .map((row) => ({
      id: row.id,
      turn: row.turn_number,
      change: row.change_type,
      publicSummary: row.source_event_id === null
        ? null
        : publicEventById.get(row.source_event_id) ?? null,
    }));

  const journeyParticipantById = new Map(
    input.journeyParticipants
      .filter((row) => row.character_id === characterId)
      .map((row) => [row.journey_id, row.participation_status]),
  );
  const journeys = input.journeys
    .filter((row) => journeyParticipantById.has(row.id))
    .map((row) => {
      const currentLeg = row.current_leg_sequence === null
        ? null
        : input.journeyLegs.find(
            (leg) =>
              leg.journey_id === row.id &&
              leg.sequence_number === row.current_leg_sequence,
          ) ?? null;
      const routeLeg = currentLeg?.route_option_leg_id === null || currentLeg === null
        ? null
        : input.routeOptionLegs.find((leg) => leg.id === currentLeg.route_option_leg_id) ?? null;
      return {
        id: row.id,
        origin: locationNames.get(row.origin_location_id) ?? null,
        destination: locationNames.get(row.destination_location_id) ?? null,
        status: row.status,
        participationStatus: journeyParticipantById.get(row.id) ?? "unknown",
        partyType: row.party_type,
        partySize: row.party_size,
        elapsedDays: row.elapsed_days,
        estimatedDurationDays: row.estimated_duration_days,
        distanceTravelledMiles: row.distance_travelled_miles,
        estimatedArrivalAt: row.estimated_arrival_at,
        delayDays: row.delay_days,
        delayReason: row.delay_reason,
        currentTransitNode: row.current_transit_node_id === null
          ? null
          : input.transitNodes.find((node) => node.id === row.current_transit_node_id)?.node_name ?? null,
        currentLeg: currentLeg
          ? {
              status: currentLeg.status,
              from: routeLeg ? locationNames.get(routeLeg.from_location_id) ?? null : null,
              to: routeLeg ? locationNames.get(routeLeg.to_location_id) ?? null : null,
              estimatedDays: currentLeg.estimated_days,
              delayDays: currentLeg.delay_days,
            }
          : null,
      };
    });

  const formations = input.formations
    .filter((row) => row.is_public || row.commander_character_id === characterId)
    .map((row) => {
      const movement = input.militaryMovements.find(
        (candidate) =>
          candidate.formation_id === row.id &&
          row.commander_character_id === characterId &&
          ["in_progress", "delayed"].includes(candidate.status),
      );
      return {
        id: row.id,
        name: row.formation_name,
        type: row.formation_type,
        strength: row.troop_strength,
        compositionStatus: row.composition_status,
        house: row.house_id === null ? null : houseNames.get(row.house_id) ?? null,
        allegiance: row.allegiance_house_id === null
          ? null
          : houseNames.get(row.allegiance_house_id) ?? null,
        commander: row.commander_character_id === null
          ? null
          : characterNames.get(row.commander_character_id) ?? null,
        underYourCommand: row.commander_character_id === characterId,
        region: row.region_id === null ? null : regionNames.get(row.region_id) ?? null,
        location: row.location_id === null ? null : locationNames.get(row.location_id) ?? null,
        status: row.status,
        readiness: row.readiness_status,
        morale: row.morale,
        supplyUnits: row.supply_units,
        supplyCapacityUnits: row.supply_capacity_units,
        supplyStatus: row.supply_status,
        shortageDays: row.supply_shortage_days,
        provisionsDays: row.provisions_days,
        public: row.is_public,
        movement: movement
          ? {
              status: movement.status,
              origin: locationNames.get(movement.origin_location_id) ?? null,
              destination: locationNames.get(movement.destination_location_id) ?? null,
              elapsedDays: movement.elapsed_days,
              durationDays: movement.duration_days,
            }
          : null,
      };
    });
  const commandedMusterIds = new Set(
    input.formations
      .filter((row) => row.commander_character_id === characterId)
      .map((row) => row.source_muster_order_id)
      .filter((id): id is number => id !== null),
  );
  const createdMusterIds = new Set(input.createdMusterOrderIds);
  const musters = input.musterOrders
    .filter(
      (row) =>
        row.requested_by_character_id === characterId ||
        commandedMusterIds.has(row.id),
    )
    .map((row) => ({
      id: row.id,
      requester: characterNames.get(row.requested_by_character_id) ?? null,
      forceSize: row.force_size,
      region: regionNames.get(row.region_id) ?? null,
      assemblyLocation: row.assembly_location_id === null
        ? null
        : locationNames.get(row.assembly_location_id) ?? null,
      status: row.status,
      requiredDays: row.required_days,
      elapsedDays: row.elapsed_days,
      formationCreated: createdMusterIds.has(row.id) || commandedMusterIds.has(row.id),
    }));
  const publicDepots = input.publicDepots
    .filter((row) => row.is_public)
    .map((row) => ({
      id: row.id,
      house: houseNames.get(row.house_id) ?? null,
      location: locationNames.get(row.location_id) ?? null,
      supplyUnits: row.supply_units,
    }));

  return {
    authorityPositions,
    delegations,
    recognitions,
    authorityChanges,
    journeys,
    formations,
    musters,
    publicDepots,
  };
}
