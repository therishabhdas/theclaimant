import "server-only";

import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { createClient as createSupabaseClient } from "@supabase/supabase-js";
import {
  buildWorldTurnResolutionPrompt,
} from "../ai/prompt-template";
import {
  loadGroqCharacterPrompts,
  loadGroqGamePrompt as loadScopedGroqGamePrompt,
} from "./actor-prompts";

export const GAME_EVENT_TYPES = [
  "political",
  "military",
  "personal",
  "movement",
  "information",
  "assassination",
  "betrayal",
  "battle",
  "promise",
  "decision",
  "other",
] as const;

export type GameEventType = (typeof GAME_EVENT_TYPES)[number];
export type JsonValue =
  | string
  | number
  | boolean
  | null
  | JsonValue[]
  | { [key: string]: JsonValue };

export type GameEvent = {
  id: number;
  occurredAt: string;
  recordedAt: string;
  worldDateLabel: string | null;
  eventType: GameEventType;
  title: string;
  canonicalSummary: string;
  publicSummary: string | null;
  characterKnowledge: Record<string, string>;
  affectedCharacterIds: number[];
  affectedHouseIds: number[];
  locationId: number | null;
  location: string | null;
  stateChanges: JsonValue[];
};

export type GameStateChange = {
  changeType: string;
  description: string;
  target:
    | { type: "character"; id: number }
    | { type: "house"; id: number }
    | { type: "location"; id: number }
    | { type: "war"; id: number }
    | { type: "diplomacy"; id: number };
  structuredChange?: Record<string, JsonValue>;
};

export type NewGameEvent = Omit<
  GameEvent,
  "id" | "recordedAt" | "worldDateLabel" | "affectedHouseIds" | "locationId" | "stateChanges"
> & {
  recordedAt?: string;
  worldDateLabel?: string | null;
  affectedHouseIds?: number[];
  locationId?: number | null;
  stateChanges: GameStateChange[];
};

type GameEventRow = {
  id: number;
  occurred_at: string;
  recorded_at: string;
  world_date_label: string | null;
  event_type: GameEventType;
  title: string;
  canonical_summary: string;
  public_summary: string | null;
  character_knowledge: Record<string, string>;
  affected_character_ids: number[];
  affected_house_ids: number[];
  location_id: number | null;
  location: string | null;
  state_changes: JsonValue[];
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
    auth: {
      autoRefreshToken: false,
      persistSession: false,
    },
  });
}

type QueryResponse = {
  data: unknown[] | null;
  error: { message: string } | null;
};

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

async function readRows(
  query: PromiseLike<QueryResponse>,
  table: string,
): Promise<unknown[]> {
  const { data, error } = await query;

  if (error) {
    throw new Error(`Unable to load ${table}: ${error.message}`);
  }

  if (data === null) {
    throw new Error(`Supabase returned no data while loading ${table}.`);
  }

  return data;
}

function toGameEvent(row: GameEventRow): GameEvent {
  return {
    id: row.id,
    occurredAt: row.occurred_at,
    recordedAt: row.recorded_at,
    worldDateLabel: row.world_date_label,
    eventType: row.event_type,
    title: row.title,
    canonicalSummary: row.canonical_summary,
    publicSummary: row.public_summary,
    characterKnowledge: row.character_knowledge,
    affectedCharacterIds: row.affected_character_ids,
    affectedHouseIds: row.affected_house_ids,
    locationId: row.location_id,
    location: row.location,
    stateChanges: row.state_changes,
  };
}

export async function appendGameEvent(event: NewGameEvent): Promise<GameEvent> {
  const { data, error } = await getAdminClient()
    .from("game_events")
    .insert({
      occurred_at: event.occurredAt,
      recorded_at: event.recordedAt,
      world_date_label: event.worldDateLabel,
      event_type: event.eventType,
      title: event.title,
      canonical_summary: event.canonicalSummary,
      public_summary: event.publicSummary,
      character_knowledge: event.characterKnowledge,
      affected_character_ids: event.affectedCharacterIds,
      affected_house_ids: event.affectedHouseIds ?? [],
      location_id: event.locationId ?? null,
      location: event.location,
      state_changes: event.stateChanges,
    })
    .select("*")
    .single();

  if (error) {
    throw new Error(`Unable to append game event: ${error.message}`);
  }

  return toGameEvent(data as GameEventRow);
}

export async function getGameEvents(): Promise<GameEvent[]> {
  const { data, error } = await getAdminClient()
    .from("game_events")
    .select("*")
    .order("occurred_at", { ascending: true })
    .order("id", { ascending: true });

  if (error) {
    throw new Error(`Unable to load the game event log: ${error.message}`);
  }

  return (data as GameEventRow[]).map(toGameEvent);
}

export function buildWorldContext(
  startingReference: string,
  events: GameEvent[],
  campaignState: Record<string, unknown[]> = {},
): string {
  const eventLog = events.map((event) => ({
    id: event.id,
    occurredAt: event.occurredAt,
    worldDateLabel: event.worldDateLabel,
    eventType: event.eventType,
    title: event.title,
    canonicalSummary: event.canonicalSummary,
    publicSummary: event.publicSummary,
    characterKnowledge: event.characterKnowledge,
    affectedCharacterIds: event.affectedCharacterIds,
    affectedHouseIds: event.affectedHouseIds,
    locationId: event.locationId,
    location: event.location,
    stateChanges: event.stateChanges,
  })).sort((first, second) => {
    const timeDifference =
      Date.parse(first.occurredAt) - Date.parse(second.occurredAt);
    return timeDifference || first.id - second.id;
  });

  return [
    "WORLD REFERENCE",
    "The following reference is the authoritative opening world state. It includes confidential canonical information.",
    startingReference.trim(),
    "CHRONOLOGICAL EVENT LOG",
    "Events are ordered by in-world time. Canonical summaries are authoritative; public summaries and character knowledge describe who may know what.",
    JSON.stringify(eventLog, null, 2),
    "CONNECTED CURRENT CAMPAIGN STATE",
    "The relational records below describe the current world, houses, characters, diplomacy, wars, and event links. Null values and empty collections mean the fact has not been established.",
    JSON.stringify(campaignState, null, 2),
  ].join("\n\n");
}

export async function loadWorldContext(playerUserId?: string): Promise<string> {
  const supabase = getAdminClient();
  const playerState = playerUserId
    ? readRows(
        supabase
          .from("user_character_assignments")
          .select("user_id, character_id, current_location_id, resources, personality")
          .eq("user_id", playerUserId),
        "the requested player's state",
      )
    : Promise.resolve([]);

  const [
    startingReference,
    events,
    worldState,
    regions,
    houses,
    houseLocationRelations,
    locations,
    characters,
    traits,
    ambitions,
    loyalties,
    secrets,
    secretKnowledge,
    characterKnowledge,
    claims,
    militaryOrders,
    wars,
    warParticipants,
    regionalMilitaryEstimates,
    militaryMusterRules,
    largeArmyRoutes,
    worldFinancialRecords,
    diplomacy,
    eventCharacters,
    eventHouses,
    eventLocations,
    eventStateChanges,
    politicalEntities,
    politicalAuthorityPositions,
    politicalAuthorityRecognitions,
    politicalDelegations,
    politicalAuthorityHistory,
    politicalActionOutcomes,
    politicalDetentions,
    characterPoliticalInfluence,
    militaryFormations,
    militarySupplyDepots,
    militarySupplyTransactions,
    militaryLogisticsEvents,
    militaryLogisticsRules,
    militaryCombatRules,
    militaryMovements,
    militaryBattles,
    militarySieges,
    militaryFormationHistory,
    militaryActionOutcomes,
    player,
  ] = await Promise.all([
    readFile(join(process.cwd(), "theclaimant_starting_reference.txt"), "utf8"),
    getGameEvents(),
    readRows(supabase.from("world_state").select("*"), "world state"),
    readRows(supabase.from("world_regions").select("*"), "world regions"),
    readRows(supabase.from("houses").select("*"), "houses"),
    readRows(
      supabase.from("house_location_relations").select("*"),
      "house and location relationships",
    ),
    readRows(supabase.from("playable_locations").select("*"), "locations"),
    readRows(supabase.from("playable_characters").select("*"), "characters"),
    readRows(supabase.from("character_traits").select("*"), "character traits"),
    readRows(
      supabase.from("character_ambitions").select("*"),
      "character ambitions",
    ),
    readRows(
      supabase.from("character_loyalties").select("*"),
      "character loyalties",
    ),
    readRows(supabase.from("character_secrets").select("*"), "character secrets"),
    readRows(
      supabase.from("character_secret_knowledge").select("*"),
      "character secret knowledge",
    ),
    readRows(
      supabase.from("playable_character_knowledge").select("*"),
      "playable character knowledge",
    ),
    readRows(supabase.from("political_claims").select("*"), "political claims"),
    readRows(supabase.from("game_muster_orders").select("*"), "military orders"),
    readRows(supabase.from("world_wars").select("*"), "wars"),
    readRows(supabase.from("war_participants").select("*"), "war participants"),
    readRows(
      supabase.from("regional_military_estimates").select("*"),
      "regional military estimates",
    ),
    readRows(
      supabase.from("military_muster_rules").select("*"),
      "military muster rules",
    ),
    readRows(
      supabase.from("travel_route_options")
        .select(
          "id, origin_location_id, destination_location_id, catalog_status, " +
          "large_army_days, confidence_level, route_constraints, direction_note",
        )
        .not("large_army_days", "is", null),
      "large-army routes",
    ),
    readRows(
      supabase.from("world_financial_records").select("*"),
      "world financial records",
    ),
    readRows(
      supabase.from("diplomacy_records").select("*"),
      "diplomacy records",
    ),
    readRows(supabase.from("event_characters").select("*"), "event characters"),
    readRows(supabase.from("event_houses").select("*"), "event houses"),
    readRows(supabase.from("event_locations").select("*"), "event locations"),
    readRows(
      supabase.from("event_state_changes").select("*"),
      "event state changes",
    ),
    readRows(supabase.from("political_entities").select("*"), "political entities"),
    readRows(
      supabase.from("political_authority_positions").select("*"),
      "political authority positions",
    ),
    readRows(
      supabase.from("political_authority_recognitions").select("*"),
      "political authority recognitions",
    ),
    readRows(
      supabase.from("political_delegations").select("*"),
      "political delegations",
    ),
    readRows(
      supabase.from("political_authority_history").select("*"),
      "political authority history",
    ),
    readRows(
      supabase.from("political_action_outcomes").select("*"),
      "political action outcomes",
    ),
    readRows(
      supabase.from("political_detentions").select("*"),
      "political detentions",
    ),
    readRows(
      supabase.from("character_political_influence").select("*"),
      "character political influence",
    ),
    readRows(
      supabase.from("military_formations").select("*")
        .in("status", ["available", "marching", "engaged", "besieging", "retreating", "surrendered"]),
      "military formations",
    ),
    readRows(
      supabase.from("military_supply_depots").select("*"),
      "military supply depots",
    ),
    readRows(
      supabase.from("military_supply_transactions").select("*")
        .order("created_at", { ascending: false }).limit(100),
      "recent military supply transactions",
    ),
    readRows(
      supabase.from("military_logistics_events").select("*")
        .order("created_at", { ascending: false }).limit(100),
      "recent military logistics events",
    ),
    readRows(
      supabase.from("military_logistics_rules").select("*"),
      "military logistics rules",
    ),
    readRows(
      supabase.from("military_combat_rules").select("*"),
      "military combat rules",
    ),
    readRows(
      supabase.from("military_movements").select("*")
        .in("status", ["in_progress", "delayed"]),
      "military movements",
    ),
    readRows(
      supabase.from("military_battles").select("*")
        .order("created_at", { ascending: false }).limit(50),
      "recent military battles",
    ),
    readRows(
      supabase.from("military_sieges").select("*")
        .eq("status", "invested"),
      "active military sieges",
    ),
    readRows(
      supabase.from("military_formation_history").select("*")
        .order("created_at", { ascending: false }).limit(100),
      "recent military formation history",
    ),
    readRows(
      supabase.from("military_action_outcomes").select("*")
        .order("created_at", { ascending: false }).limit(100),
      "recent military action outcomes",
    ),
    playerState,
  ]);
  const largeArmyRouteRows = largeArmyRoutes.map((route) => {
    if (!isRecord(route)) {
      throw new Error("Supabase returned an invalid large-army route.");
    }
    return route;
  });
  const largeArmyRouteIds = largeArmyRouteRows.flatMap((route) =>
    typeof route.id === "number" && Number.isSafeInteger(route.id) ? [route.id] : [],
  );
  const routeLegRows = largeArmyRouteIds.length > 0
    ? await readRows(
        supabase.from("travel_route_option_legs").select(
          "route_option_id, sequence_number, route_edge_id, from_location_id, to_location_id",
        ).in("route_option_id", largeArmyRouteIds),
        "large-army route legs",
      )
    : [];
  const largeArmyRouteLegRows = routeLegRows.map((leg) => {
    if (!isRecord(leg)) {
      throw new Error("Supabase returned an invalid large-army route leg.");
    }
    return leg;
  });
  const largeArmyRouteEdgeIds = [...new Set(largeArmyRouteLegRows.flatMap((leg) =>
    typeof leg.route_edge_id === "number" && Number.isSafeInteger(leg.route_edge_id)
      ? [leg.route_edge_id]
      : [],
  ))];
  const routeEdgeRows = largeArmyRouteEdgeIds.length > 0
    ? await readRows(
        supabase.from("travel_route_edges").select(
          "id, mode, availability_status, seasonal_status, is_blockaded, is_destroyed, requires_permission",
        ).in("id", largeArmyRouteEdgeIds),
        "large-army route conditions",
      )
    : [];
  const largeArmyRouteEdgeRows = routeEdgeRows.map((edge) => {
    if (!isRecord(edge)) {
      throw new Error("Supabase returned an invalid large-army route condition.");
    }
    return edge;
  });

  return buildWorldContext(startingReference, events, {
    worldState,
    regions,
    houses,
    houseLocationRelations,
    locations,
    characters,
    traits,
    ambitions,
    loyalties,
    secrets,
    secretKnowledge,
    characterKnowledge,
    claims,
    militaryOrders,
    wars,
    warParticipants,
    regionalMilitaryEstimates,
    militaryMusterRules,
    largeArmyRoutes: largeArmyRouteRows.map((route) => ({
      ...route,
      legs: largeArmyRouteLegRows
        .filter((leg) => leg.route_option_id === route.id)
        .sort((left, right) =>
          Number(left.sequence_number) - Number(right.sequence_number),
        )
        .map((leg) => ({
          ...leg,
          conditions: largeArmyRouteEdgeRows.find((edge) =>
            edge.id === leg.route_edge_id,
          ) ?? null,
        })),
    })),
    worldFinancialRecords,
    diplomacy,
    eventCharacters,
    eventHouses,
    eventLocations,
    eventStateChanges,
    politicalEntities,
    politicalAuthorityPositions,
    politicalAuthorityRecognitions,
    politicalDelegations,
    politicalAuthorityHistory,
    politicalActionOutcomes,
    politicalDetentions,
    characterPoliticalInfluence,
    militaryFormations,
    militarySupplyDepots,
    militarySupplyTransactions,
    militaryLogisticsEvents,
    militaryLogisticsRules,
    militaryCombatRules,
    militaryMovements,
    militaryBattles,
    militarySieges,
    militaryFormationHistory,
    militaryActionOutcomes,
    playerState: player,
  });
}

export async function loadGroqGamePrompt(
  playerUserId: string,
  playerRequest: string,
) {
  return loadScopedGroqGamePrompt(playerUserId, playerRequest);
}

export async function loadGroqWorldTurnResolutionPrompt(input: {
  worldTurn: number;
  orders: Array<{ actorCharacterId: number; controller: "player" | "ai"; action: unknown }>;
}) {
  const authoritativeWorldContext = await loadWorldContext();
  return buildWorldTurnResolutionPrompt({
    worldTurn: input.worldTurn,
    authoritativeWorldContext,
    orders: JSON.stringify(input.orders),
  });
}

export { loadGroqCharacterPrompts };
