import "server-only";

import { createClient as createSupabaseClient } from "@supabase/supabase-js";
import {
  assertCampaignCharacterAssignment,
  projectCharacterCampaignIntelligence,
  readProjectionRows,
  type CampaignIntelligenceProjectionInput,
  type CharacterCampaignIntelligence,
} from "./account-intelligence-projection";

export type { CharacterCampaignIntelligence } from "./account-intelligence-projection";

type CharacterCore = {
  id: number;
  birth_house: string | null;
  current_house_id: number | null;
  starting_house_id: number | null;
};

type CharacterTrait = {
  id: number;
  trait: string;
  details: string | null;
};

type CharacterAmbition = {
  id: number;
  ambition: string;
  status: string;
};

type CharacterLoyalty = {
  id: number;
  loyal_to_character_id: number | null;
  loyal_to_house_id: number | null;
  description: string;
  strength: number | null;
  loyalCharacter?: { display_name: string } | null;
  loyalHouse?: { name: string } | null;
};

type CharacterSecretKnowledge = {
  knowledge_status: "knows" | "suspects" | "misbelieves" | "learned" | "forgotten";
  details: string | null;
  secret: {
    canonical_summary: string;
    public_summary: string | null;
  };
};

type CharacterClaim = {
  id: number;
  target_title: string;
  claim_status: string;
  summary: string | null;
};

type CharacterHouse = {
  id: number;
  name: string;
  treasury_amount: number | null;
  treasury_is_estimate: boolean;
  treasury_source_note: string | null;
  army_size: number | null;
  liege_house_id: number | null;
};

export type CharacterAccountDetails = {
  birthHouse: string | null;
  currentHouse: CharacterHouse | null;
  liegeHouse: string | null;
  currentLocation: string | null;
  traits: CharacterTrait[];
  ambitions: CharacterAmbition[];
  loyalties: CharacterLoyalty[];
  knownSecrets: CharacterSecretKnowledge[];
  claims: CharacterClaim[];
  resources: Record<string, unknown>;
  personality: Record<string, unknown>;
};

export type RealmRegion = {
  id: number;
  name: string;
  houses: {
    id: number;
    name: string;
    treasuryAmount: number | null;
    treasuryIsEstimate: boolean;
    treasurySourceNote: string | null;
    debtAmount: number | null;
    debtSummary: string | null;
    armySize: number | null;
  }[];
  militaryEstimates: {
    id: number;
    forceName: string;
    forceType: string;
    minimumStrength: number | null;
    maximumStrength: number | null;
    strengthUnit: string;
    confidenceLevel: string;
    readinessStatus: string;
    summary: string | null;
    isGameplayAssumption: boolean;
  }[];
  locations: { id: number; name: string; locationType: string; house: string | null }[];
  recentEvents: { id: number; title: string; publicSummary: string | null }[];
};

export type RealmOverview = {
  dateDescription: string;
  season: string | null;
  currentSituation: string;
  regions: RealmRegion[];
  activeWars: { id: number; name: string; publicSummary: string | null }[];
  diplomacy: { type: string; status: string; parties: string; publicSummary: string | null }[];
  recentEvents: { id: number; occurredAt: string; title: string; publicSummary: string | null }[];
};

function getAdminClient() {
  const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY;

  if (!supabaseUrl) {
    throw new Error("Missing NEXT_PUBLIC_SUPABASE_URL.");
  }
  if (!serviceRoleKey) {
    throw new Error("Missing SUPABASE_SERVICE_ROLE_KEY.");
  }

  return createSupabaseClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
}

function throwOnError(error: { message: string } | null, context: string) {
  if (error) {
    throw new Error(`Unable to load ${context}: ${error.message}`);
  }
}

export async function getCharacterAccountDetails(
  userId: string,
  characterId: number,
): Promise<CharacterAccountDetails> {
  const supabase = getAdminClient();
  const { data: assignment, error: assignmentError } = await supabase
    .from("user_character_assignments")
    .select("character_id, current_location_id, resources, personality")
    .eq("user_id", userId)
    .eq("character_id", characterId)
    .maybeSingle();
  throwOnError(assignmentError, "the character assignment");

  if (!assignment) {
    throw new Error("The requested character is not assigned to this account.");
  }

  const [
    characterResult,
    traitsResult,
    ambitionsResult,
    loyaltiesResult,
    knowledgeResult,
    claimsResult,
  ] = await Promise.all([
    supabase
      .from("playable_characters")
      .select("id, birth_house, current_house_id, starting_house_id")
      .eq("id", characterId)
      .single(),
    supabase
      .from("character_traits")
      .select("id, trait, details")
      .eq("character_id", characterId)
      .order("trait"),
    supabase
      .from("character_ambitions")
      .select("id, ambition, status")
      .eq("character_id", characterId)
      .order("created_at"),
    supabase
      .from("character_loyalties")
      .select("id, loyal_to_character_id, loyal_to_house_id, description, strength")
      .eq("character_id", characterId),
    supabase
      .from("character_secret_knowledge")
      .select("knowledge_status, details, secret:character_secrets(canonical_summary, public_summary)")
      .eq("character_id", characterId)
      .in("knowledge_status", ["knows", "suspects", "learned"]),
    supabase
      .from("political_claims")
      .select("id, target_title, claim_status, summary")
      .eq("claimant_character_id", characterId),
  ]);

  throwOnError(characterResult.error, "character details");
  throwOnError(traitsResult.error, "character traits");
  throwOnError(ambitionsResult.error, "character ambitions");
  throwOnError(loyaltiesResult.error, "character loyalties");
  throwOnError(knowledgeResult.error, "character knowledge");
  throwOnError(claimsResult.error, "character claims");

  const character = characterResult.data as CharacterCore;
  const houseIds = [
    character.current_house_id,
    character.starting_house_id,
  ].filter((id): id is number => id !== null);
  const loyaltyCharacterIds = (loyaltiesResult.data ?? [])
    .map((loyalty) => loyalty.loyal_to_character_id)
    .filter((id): id is number => id !== null);
  const [housesResult, loyalCharactersResult] = await Promise.all([
    houseIds.length > 0
      ? supabase
          .from("houses")
          .select("id, name, treasury_amount, treasury_is_estimate, treasury_source_note, army_size, liege_house_id")
          .in("id", houseIds)
      : Promise.resolve({ data: [], error: null }),
    loyaltyCharacterIds.length > 0
      ? supabase.from("playable_characters").select("id, display_name").in("id", loyaltyCharacterIds)
      : Promise.resolve({ data: [], error: null }),
  ]);

  throwOnError(housesResult.error, "character houses");
  throwOnError(loyalCharactersResult.error, "character relationships");
  const relatedHouseIds = [
    ...new Set([
      ...(loyaltiesResult.data ?? [])
        .map((loyalty) => loyalty.loyal_to_house_id)
        .filter((id): id is number => id !== null),
      ...(housesResult.data ?? [])
        .map((house) => house.liege_house_id)
        .filter((id): id is number => id !== null),
    ]),
  ];
  const loyalHousesResult = relatedHouseIds.length > 0
    ? await supabase
        .from("houses")
        .select("id, name")
        .in("id", relatedHouseIds)
    : { data: [], error: null };
  throwOnError(loyalHousesResult.error, "character allegiance");

  const houses = new Map(
    (housesResult.data ?? []).map((house) => [house.id, house as CharacterHouse]),
  );
  const loyalCharacters = new Map(
    (loyalCharactersResult.data ?? []).map((loyalCharacter) => [
      loyalCharacter.id,
      loyalCharacter.display_name,
    ]),
  );
  const loyalHouses = new Map(
    (loyalHousesResult.data ?? []).map((house) => [house.id, house.name]),
  );

  const loyalties = ((loyaltiesResult.data ?? []) as Omit<
    CharacterLoyalty,
    "loyalCharacter" | "loyalHouse"
  >[]).map((loyalty) => ({
    ...loyalty,
    loyalCharacter: loyalty.loyal_to_character_id
      ? { display_name: loyalCharacters.get(loyalty.loyal_to_character_id) ?? "Unknown character" }
      : null,
    loyalHouse: loyalty.loyal_to_house_id
      ? { name: loyalHouses.get(loyalty.loyal_to_house_id) ?? "Unknown house" }
      : null,
  }));

  const knownSecrets = (knowledgeResult.data ?? []).flatMap((entry) => {
    const rawSecret = Array.isArray(entry.secret) ? entry.secret[0] : entry.secret;
    if (!rawSecret) return [];

    const secretKnowledge = entry as Omit<CharacterSecretKnowledge, "secret">;
    return [{
      ...secretKnowledge,
      secret: rawSecret as CharacterSecretKnowledge["secret"],
    }];
  });

  let currentLocation: string | null = null;
  if (assignment.current_location_id !== null) {
    const { data: location, error } = await supabase
      .from("playable_locations")
      .select("name")
      .eq("id", assignment.current_location_id)
      .maybeSingle();
    throwOnError(error, "the player's current location");
    currentLocation = location?.name ?? null;
  }

  const currentHouseId = character.current_house_id ?? character.starting_house_id;
  return {
    birthHouse: character.birth_house,
    currentHouse: currentHouseId
      ? houses.get(currentHouseId) ?? null
      : null,
    liegeHouse: currentHouseId
      ? (() => {
          const liegeHouseId = houses.get(currentHouseId)?.liege_house_id;
          return liegeHouseId ? loyalHouses.get(liegeHouseId) ?? null : null;
        })()
      : null,
    currentLocation,
    traits: (traitsResult.data ?? []) as CharacterTrait[],
    ambitions: (ambitionsResult.data ?? []) as CharacterAmbition[],
    loyalties,
    knownSecrets,
    claims: (claimsResult.data ?? []) as CharacterClaim[],
    resources: assignment.resources ?? {},
    personality: assignment.personality ?? {},
  };
}

export async function getCharacterCampaignIntelligence(
  userId: string,
  characterId: number,
): Promise<CharacterCampaignIntelligence> {
  const supabase = getAdminClient();
  const [assignmentResult, currentTurnResult] = await Promise.all([
    supabase
      .from("user_character_assignments")
      .select("user_id, character_id, current_location_id")
      .eq("user_id", userId)
      .eq("character_id", characterId)
      .maybeSingle(),
    supabase
      .from("world_state")
      .select("turn_number")
      .eq("id", 1)
      .maybeSingle(),
  ]);
  throwOnError(assignmentResult.error, "the character assignment");
  throwOnError(currentTurnResult.error, "the current world turn");
  const assignment = assignmentResult.data;
  assertCampaignCharacterAssignment(assignment, userId, characterId);
  if (!currentTurnResult.data) {
    throw new Error("The current world turn has not been initialized.");
  }

  const [
    ownPositionsResult,
    delegationsResult,
    journeyParticipantsResult,
    formationsResult,
    requestedMustersResult,
  ] = await Promise.all([
    supabase
      .from("political_authority_positions")
      .select("id, entity_id, character_id, position_name, responsibilities, scope_region_id, scope_location_id, appointment_basis, position_status, recognition_status, is_disputed, is_public, recognized_by, valid_from_turn, valid_through_turn")
      .eq("world_state_id", 1)
      .eq("character_id", characterId),
    supabase
      .from("political_delegations")
      .select("id, authority_position_id, delegator_character_id, delegate_character_id, responsibilities, scope_region_id, scope_location_id, status, recognition_status, is_public, starts_turn, ends_turn")
      .eq("world_state_id", 1)
      .or(`delegator_character_id.eq.${characterId},delegate_character_id.eq.${characterId}`)
      .in("status", ["active", "contested", "unknown"]),
    supabase
      .from("travel_journey_participants")
      .select("journey_id, character_id, participation_status")
      .eq("character_id", characterId),
    supabase
      .from("military_formations")
      .select("id, source_muster_order_id, formation_name, formation_type, house_id, allegiance_house_id, commander_character_id, region_id, location_id, troop_strength, composition_status, morale, readiness_status, status, supply_units, supply_capacity_units, supply_status, supply_shortage_days, provisions_days, is_public")
      .eq("world_state_id", 1)
      .or(`is_public.eq.true,commander_character_id.eq.${characterId}`),
    supabase
      .from("game_muster_orders")
      .select("id, requested_by_character_id, force_size, region_id, assembly_location_id, status, required_days, elapsed_days")
      .eq("world_state_id", 1)
      .eq("requested_by_character_id", characterId),
  ]);

  const ownPositions = readProjectionRows(
    ownPositionsResult,
    "the character's political positions",
  );
  const delegations = readProjectionRows(
    delegationsResult,
    "the character's political delegations",
  );
  const journeyParticipants = readProjectionRows(
    journeyParticipantsResult,
    "the character's travel participations",
  );
  const formations = readProjectionRows(
    formationsResult,
    "the character's authorized military formations",
  );
  const requestedMusters = readProjectionRows(
    requestedMustersResult,
    "the character's muster orders",
  );

  const ownPositionIds = new Set(ownPositions.map((row) => row.id));
  const relatedPositionIds = [
    ...new Set([
      ...ownPositions.map((row) => row.id),
      ...delegations.map((row) => row.authority_position_id),
    ]),
  ];
  const [publicRecognitionsResult, ownRecognitionsResult] = await Promise.all([
    relatedPositionIds.length > 0
      ? supabase
          .from("political_authority_recognitions")
          .select("id, authority_position_id, recognized_by_character_id, recognition_status, is_public, turn_number")
          .eq("world_state_id", 1)
          .in("authority_position_id", relatedPositionIds)
          .eq("is_public", true)
      : Promise.resolve({ data: [], error: null }),
    supabase
      .from("political_authority_recognitions")
      .select("id, authority_position_id, recognized_by_character_id, recognition_status, is_public, turn_number")
      .eq("world_state_id", 1)
      .eq("recognized_by_character_id", characterId),
  ]);
  const publicRecognitions = readProjectionRows(
    publicRecognitionsResult,
    "public authority recognitions",
  );
  const ownRecognitions = readProjectionRows(
    ownRecognitionsResult,
    "the character's authority recognitions",
  );
  const recognitionsById = new Map(
    [...publicRecognitions, ...ownRecognitions].map((row) => [row.id, row]),
  );
  const recognitions = [...recognitionsById.values()];
  const positionIds = [
    ...new Set([
      ...relatedPositionIds,
      ...ownRecognitions.map((row) => row.authority_position_id),
    ]),
  ];
  const referencePositionIds = positionIds.filter((id) => !ownPositionIds.has(id));
  const [referencedPositionsResult, historyResult] = await Promise.all([
    referencePositionIds.length > 0
      ? supabase
          .from("political_authority_positions")
          .select("id, entity_id, character_id, position_name, responsibilities, scope_region_id, scope_location_id, appointment_basis, position_status, recognition_status, is_disputed, is_public, recognized_by, valid_from_turn, valid_through_turn")
          .eq("world_state_id", 1)
          .in("id", referencePositionIds)
      : Promise.resolve({ data: [], error: null }),
    positionIds.length > 0
      ? supabase
          .from("political_authority_history")
          .select("id, authority_position_id, changed_by_character_id, turn_number, change_type, source_event_id")
          .in("authority_position_id", positionIds)
      : Promise.resolve({ data: [], error: null }),
  ]);
  const referencedPositions = readProjectionRows(
    referencedPositionsResult,
    "related political positions",
  );
  const authorityHistory = readProjectionRows(
    historyResult,
    "relevant public authority changes",
  );
  const positions = [...ownPositions, ...referencedPositions];
  const publicEventIds = [
    ...new Set(
      authorityHistory
        .map((row) => row.source_event_id)
        .filter((id): id is number => id !== null),
    ),
  ];

  const journeyIds = [
    ...new Set(journeyParticipants.map((row) => row.journey_id)),
  ];
  const [journeysResult, journeyLegsResult, militaryMovementsResult] =
    await Promise.all([
      journeyIds.length > 0
        ? supabase
            .from("travel_journeys")
            .select("id, origin_location_id, destination_location_id, status, party_type, party_size, current_leg_sequence, current_transit_node_id, distance_travelled_miles, elapsed_days, estimated_duration_days, estimated_arrival_at, delay_days, delay_reason")
            .eq("world_state_id", 1)
            .in("id", journeyIds)
        : Promise.resolve({ data: [], error: null }),
      journeyIds.length > 0
        ? supabase
            .from("travel_journey_legs")
            .select("journey_id, sequence_number, route_option_leg_id, status, estimated_days, delay_days")
            .in("journey_id", journeyIds)
        : Promise.resolve({ data: [], error: null }),
      formations.some((row) => row.commander_character_id === characterId)
        ? supabase
            .from("military_movements")
            .select("formation_id, origin_location_id, destination_location_id, duration_days, elapsed_days, status")
            .eq("world_state_id", 1)
            .in(
              "formation_id",
              formations
                .filter((row) => row.commander_character_id === characterId)
                .map((row) => row.id),
            )
            .in("status", ["in_progress", "delayed"])
        : Promise.resolve({ data: [], error: null }),
    ]);
  const journeys = readProjectionRows(journeysResult, "the character's journeys");
  const journeyLegs = readProjectionRows(
    journeyLegsResult,
    "the character's journey progress",
  );
  const militaryMovements = readProjectionRows(
    militaryMovementsResult,
    "movement of authorized formations",
  );
  const routeOptionLegIds = [
    ...new Set(
      journeyLegs
        .map((row) => row.route_option_leg_id)
        .filter((id): id is number => id !== null),
    ),
  ];
  const transitNodeIds = [
    ...new Set(
      journeys
        .map((row) => row.current_transit_node_id)
        .filter((id): id is number => id !== null),
    ),
  ];
  const directCommandMusterIds = [
    ...new Set(
      formations
        .filter((row) => row.commander_character_id === characterId)
        .map((row) => row.source_muster_order_id)
        .filter((id): id is number => id !== null),
    ),
  ];
  const requestedMusterIds = requestedMusters.map((row) => row.id);
  const linkedMusterIds = directCommandMusterIds.filter(
    (id) => !requestedMusterIds.includes(id),
  );
  const [routeOptionLegsResult, transitNodesResult, linkedMustersResult, createdMustersResult] =
    await Promise.all([
      routeOptionLegIds.length > 0
        ? supabase
            .from("travel_route_option_legs")
            .select("id, from_location_id, to_location_id")
            .in("id", routeOptionLegIds)
        : Promise.resolve({ data: [], error: null }),
      transitNodeIds.length > 0
        ? supabase
            .from("travel_transit_nodes")
            .select("id, node_name")
            .in("id", transitNodeIds)
        : Promise.resolve({ data: [], error: null }),
      linkedMusterIds.length > 0
        ? supabase
            .from("game_muster_orders")
            .select("id, requested_by_character_id, force_size, region_id, assembly_location_id, status, required_days, elapsed_days")
            .eq("world_state_id", 1)
            .in("id", linkedMusterIds)
        : Promise.resolve({ data: [], error: null }),
      requestedMusterIds.length > 0
        ? supabase
            .from("military_formations")
            .select("source_muster_order_id")
            .eq("world_state_id", 1)
            .in("source_muster_order_id", requestedMusterIds)
        : Promise.resolve({ data: [], error: null }),
    ]);
  const routeOptionLegs = readProjectionRows(
    routeOptionLegsResult,
    "the current journey route legs",
  );
  const transitNodes = readProjectionRows(
    transitNodesResult,
    "the character's recorded travel progress",
  );
  const linkedMusters = readProjectionRows(
    linkedMustersResult,
    "muster orders for commanded formations",
  );
  const createdMusters = readProjectionRows(
    createdMustersResult,
    "the character's completed muster records",
  );
  const musterOrders = [...requestedMusters, ...linkedMusters];

  const regionIds = [
    ...new Set([
      ...positions.map((row) => row.scope_region_id),
      ...delegations.map((row) => row.scope_region_id),
      ...formations.map((row) => row.region_id),
      ...musterOrders.map((row) => row.region_id),
    ].filter((id): id is number => id !== null)),
  ];
  const relevantLocationIds = [
    ...new Set([
      assignment.current_location_id,
      ...positions.map((row) => row.scope_location_id),
      ...delegations.map((row) => row.scope_location_id),
      ...journeys.flatMap((row) => [row.origin_location_id, row.destination_location_id]),
      ...routeOptionLegs.flatMap((row) => [row.from_location_id, row.to_location_id]),
      ...formations.map((row) => row.location_id),
      ...militaryMovements.flatMap((row) => [row.origin_location_id, row.destination_location_id]),
      ...musterOrders.map((row) => row.assembly_location_id),
    ].filter((id): id is number => id !== null)),
  ];
  const [regionsResult, locationsResult, publicEventsResult, entitiesResult, charactersResult] =
    await Promise.all([
      regionIds.length > 0
        ? supabase.from("world_regions").select("id, name").eq("world_state_id", 1).in("id", regionIds)
        : Promise.resolve({ data: [], error: null }),
      relevantLocationIds.length > 0
        ? supabase.from("playable_locations").select("id, name").in("id", relevantLocationIds)
        : Promise.resolve({ data: [], error: null }),
      publicEventIds.length > 0
        ? supabase.from("game_events").select("id, public_summary").in("id", publicEventIds).not("public_summary", "is", null)
        : Promise.resolve({ data: [], error: null }),
      positions.length > 0
        ? supabase.from("political_entities").select("id, name").in("id", [...new Set(positions.map((row) => row.entity_id))])
        : Promise.resolve({ data: [], error: null }),
      supabase
        .from("playable_characters")
        .select("id, display_name")
        .in("id", [...new Set([
          characterId,
          ...delegations.flatMap((row) => [
            row.delegator_character_id,
            row.delegate_character_id,
          ]),
          ...recognitions.map((row) => row.recognized_by_character_id),
          ...formations
            .map((row) => row.commander_character_id)
            .filter((id): id is number => id !== null),
          ...musterOrders.map((row) => row.requested_by_character_id),
        ])]),
    ]);
  const regions = readProjectionRows(regionsResult, "relevant political regions");
  const locations = readProjectionRows(locationsResult, "relevant locations");
  const publicEvents = readProjectionRows(publicEventsResult, "public authority event summaries");
  const entities = readProjectionRows(entitiesResult, "relevant political entities");
  const characters = readProjectionRows(charactersResult, "relevant character names");
  const relevantHouseIds = [
    ...new Set([
      ...formations.flatMap((row) => [
        row.house_id,
        row.allegiance_house_id,
      ]),
    ].filter((id): id is number => id !== null)),
  ];
  const [housesResult, publicDepotsResult] = await Promise.all([
    relevantHouseIds.length > 0
      ? supabase.from("houses").select("id, name").in("id", relevantHouseIds)
      : Promise.resolve({ data: [], error: null }),
    relevantLocationIds.length > 0
      ? supabase
          .from("military_supply_depots")
          .select("id, house_id, location_id, supply_units, is_public")
          .eq("world_state_id", 1)
          .eq("is_public", true)
          .in("location_id", relevantLocationIds)
      : Promise.resolve({ data: [], error: null }),
  ]);
  const houses = readProjectionRows(housesResult, "houses related to visible formations");
  const publicDepots = readProjectionRows(publicDepotsResult, "public supply depots");
  const depotHouseIds = [
    ...new Set(publicDepots.map((row) => row.house_id)),
  ].filter((id) => !relevantHouseIds.includes(id));
  const extraHousesResult = depotHouseIds.length > 0
    ? await supabase.from("houses").select("id, name").in("id", depotHouseIds)
    : { data: [], error: null };
  const allHouses = [
    ...houses,
    ...readProjectionRows(extraHousesResult, "houses named by public supply depots"),
  ];

  const input: CampaignIntelligenceProjectionInput = {
    positions: positions as CampaignIntelligenceProjectionInput["positions"],
    delegations: delegations as CampaignIntelligenceProjectionInput["delegations"],
    recognitions: recognitions as CampaignIntelligenceProjectionInput["recognitions"],
    authorityHistory: authorityHistory as CampaignIntelligenceProjectionInput["authorityHistory"],
    publicEvents: publicEvents as CampaignIntelligenceProjectionInput["publicEvents"],
    entities: entities as CampaignIntelligenceProjectionInput["entities"],
    characters: characters as CampaignIntelligenceProjectionInput["characters"],
    houses: allHouses as CampaignIntelligenceProjectionInput["houses"],
    regions: regions as CampaignIntelligenceProjectionInput["regions"],
    locations: locations as CampaignIntelligenceProjectionInput["locations"],
    journeyParticipants: journeyParticipants as CampaignIntelligenceProjectionInput["journeyParticipants"],
    journeys: journeys as CampaignIntelligenceProjectionInput["journeys"],
    journeyLegs: journeyLegs as CampaignIntelligenceProjectionInput["journeyLegs"],
    routeOptionLegs: routeOptionLegs as CampaignIntelligenceProjectionInput["routeOptionLegs"],
    transitNodes: transitNodes as CampaignIntelligenceProjectionInput["transitNodes"],
    formations: formations as CampaignIntelligenceProjectionInput["formations"],
    militaryMovements: militaryMovements as CampaignIntelligenceProjectionInput["militaryMovements"],
    musterOrders: musterOrders as CampaignIntelligenceProjectionInput["musterOrders"],
    createdMusterOrderIds: createdMusters
      .map((row) => row.source_muster_order_id)
      .filter((id): id is number => id !== null),
    publicDepots: publicDepots as CampaignIntelligenceProjectionInput["publicDepots"],
    currentTurn: currentTurnResult.data.turn_number,
  };
  return projectCharacterCampaignIntelligence(characterId, input);
}

export async function getRealmOverview(): Promise<RealmOverview> {
  const supabase = getAdminClient();
  const [
    stateResult,
    regionsResult,
    housesResult,
    militaryEstimatesResult,
    locationsResult,
    warsResult,
    diplomacyResult,
    eventsResult,
  ] = await Promise.all([
    supabase
      .from("world_state")
      .select("date_description, season, current_situation")
      .eq("id", 1)
      .single(),
    supabase.from("world_regions").select("id, name").order("id"),
    supabase
      .from("houses")
      .select("id, name, region_id, treasury_amount, treasury_is_estimate, treasury_source_note, debt_amount, debt_summary, army_size")
      .order("name"),
    supabase
      .from("regional_military_estimates")
      .select("id, region_id, force_name, force_type, minimum_strength, maximum_strength, strength_unit, confidence_level, readiness_status, summary, is_gameplay_assumption")
      .order("force_name"),
    supabase
      .from("playable_locations")
      .select("id, name, location_type, region, world_region_id, house")
      .order("name"),
    supabase
      .from("world_wars")
      .select("id, name, public_summary")
      .eq("status", "active")
      .eq("is_public", true)
      .order("name"),
    supabase
      .from("diplomacy_records")
      .select("relation_type, status, house_a_id, house_b_id, character_a_id, character_b_id, public_summary")
      .in("status", ["active", "proposed"])
      .eq("is_public", true)
      .order("relation_type"),
    supabase
      .from("game_events")
      .select("id, occurred_at, title, public_summary, location_id")
      .not("public_summary", "is", null)
      .order("occurred_at", { ascending: false })
      .order("id", { ascending: false })
      .limit(12),
  ]);

  throwOnError(stateResult.error, "the current world state");
  throwOnError(regionsResult.error, "the regions");
  throwOnError(housesResult.error, "regional houses");
  throwOnError(militaryEstimatesResult.error, "regional military estimates");
  throwOnError(locationsResult.error, "regional locations");
  throwOnError(warsResult.error, "current wars");
  throwOnError(diplomacyResult.error, "current diplomacy");
  throwOnError(eventsResult.error, "public event history");

  if (!stateResult.data) {
    throw new Error("The current world state record has not been initialized.");
  }

  const houses = housesResult.data ?? [];
  const locations = locationsResult.data ?? [];
  const regionIdByLocationId = new Map(
    locations.map((location) => [location.id, location.world_region_id]),
  );
  const houseNames = new Map(houses.map((house) => [house.id, house.name]));
  const charactersForDiplomacy = new Set(
    (diplomacyResult.data ?? [])
      .flatMap((record) => [record.character_a_id, record.character_b_id])
      .filter((id): id is number => id !== null),
  );
  let characterNames = new Map<number, string>();
  if (charactersForDiplomacy.size > 0) {
    const { data, error } = await supabase
      .from("playable_characters")
      .select("id, display_name")
      .in("id", [...charactersForDiplomacy]);
    throwOnError(error, "diplomacy participants");
    characterNames = new Map((data ?? []).map((character) => [
      character.id,
      character.display_name,
    ]));
  }

  return {
    dateDescription: stateResult.data.date_description,
    season: stateResult.data.season,
    currentSituation: stateResult.data.current_situation,
    regions: (regionsResult.data ?? []).map((region) => ({
      id: region.id,
      name: region.name,
      houses: houses
        .filter((house) => house.region_id === region.id)
        .map((house) => ({
          id: house.id,
          name: house.name,
          treasuryAmount: house.treasury_amount,
          treasuryIsEstimate: house.treasury_is_estimate,
          treasurySourceNote: house.treasury_source_note,
          debtAmount: house.debt_amount,
          debtSummary: house.debt_summary,
          armySize: house.army_size,
        })),
      militaryEstimates: (militaryEstimatesResult.data ?? [])
        .filter((estimate) => estimate.region_id === region.id)
        .map((estimate) => ({
          id: estimate.id,
          forceName: estimate.force_name,
          forceType: estimate.force_type,
          minimumStrength: estimate.minimum_strength,
          maximumStrength: estimate.maximum_strength,
          strengthUnit: estimate.strength_unit,
          confidenceLevel: estimate.confidence_level,
          readinessStatus: estimate.readiness_status,
          summary: estimate.summary,
          isGameplayAssumption: estimate.is_gameplay_assumption,
        })),
      locations: locations
        .filter((location) => location.world_region_id === region.id)
        .map((location) => ({
          id: location.id,
          name: location.name,
          locationType: location.location_type,
          house: location.house,
        })),
      recentEvents: (eventsResult.data ?? [])
        .filter(
          (event) =>
            event.location_id !== null &&
            regionIdByLocationId.get(event.location_id) === region.id,
        )
        .slice(0, 3)
        .map((event) => ({
          id: event.id,
          title: event.title,
          publicSummary: event.public_summary,
        })),
    })),
    activeWars: (warsResult.data ?? []).map((war) => ({
      id: war.id,
      name: war.name,
      publicSummary: war.public_summary,
    })),
    diplomacy: (diplomacyResult.data ?? []).map((record) => {
      const parties = [
        record.house_a_id ? houseNames.get(record.house_a_id) : null,
        record.house_b_id ? houseNames.get(record.house_b_id) : null,
        record.character_a_id ? characterNames.get(record.character_a_id) : null,
        record.character_b_id ? characterNames.get(record.character_b_id) : null,
      ].filter((name): name is string => Boolean(name));

      return {
        type: record.relation_type,
        status: record.status,
        parties: parties.join(" · "),
        publicSummary: record.public_summary,
      };
    }),
    recentEvents: (eventsResult.data ?? []).map((event) => ({
      id: event.id,
      occurredAt: event.occurred_at,
      title: event.title,
      publicSummary: event.public_summary,
    })),
  };
}
