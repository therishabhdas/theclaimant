import assert from "node:assert/strict";
import test from "node:test";
import {
  assertCampaignCharacterAssignment,
  projectCharacterCampaignIntelligence,
  readProjectionRows,
} from "./account-intelligence-projection.ts";

function fixture() {
  return {
    positions: [
      {
        id: 11,
        entity_id: 1,
        character_id: 1,
        position_name: "Warden",
        responsibilities: "Defend the border",
        scope_region_id: 4,
        scope_location_id: 9,
        appointment_basis: "appointment",
        position_status: "active",
        recognition_status: "recognized",
        is_disputed: false,
        is_public: false,
        recognized_by: "The Crown",
        valid_from_turn: 1,
        valid_through_turn: null,
      },
      {
        id: 12,
        entity_id: 2,
        character_id: 2,
        position_name: "Lord",
        responsibilities: null,
        scope_region_id: null,
        scope_location_id: null,
        appointment_basis: "succession",
        position_status: "active",
        recognition_status: "recognized",
        is_disputed: false,
        is_public: false,
        recognized_by: null,
        valid_from_turn: 1,
        valid_through_turn: null,
      },
      {
        id: 13,
        entity_id: 2,
        character_id: 1,
        position_name: "Claim to the North",
        responsibilities: null,
        scope_region_id: null,
        scope_location_id: null,
        appointment_basis: "claim",
        position_status: "contested",
        recognition_status: "unrecognized",
        is_disputed: true,
        is_public: true,
        recognized_by: null,
        valid_from_turn: 1,
        valid_through_turn: null,
      },
      {
        id: 14,
        entity_id: 1,
        character_id: 1,
        position_name: "Unverified appointment",
        responsibilities: null,
        scope_region_id: null,
        scope_location_id: null,
        appointment_basis: "unknown",
        position_status: "active",
        recognition_status: "unknown",
        is_disputed: false,
        is_public: false,
        recognized_by: null,
        valid_from_turn: 6,
        valid_through_turn: null,
      },
    ],
    delegations: [
      {
        id: 21,
        authority_position_id: 11,
        delegator_character_id: 2,
        delegate_character_id: 1,
        responsibilities: "Oversee the garrison",
        scope_region_id: 4,
        scope_location_id: 9,
        status: "active",
        recognition_status: "recognized",
        is_public: false,
        starts_turn: 2,
        ends_turn: null,
      },
      {
        id: 22,
        authority_position_id: 12,
        delegator_character_id: 1,
        delegate_character_id: 2,
        responsibilities: "Manage the household",
        scope_region_id: null,
        scope_location_id: null,
        status: "contested",
        recognition_status: "contested",
        is_public: true,
        starts_turn: 3,
        ends_turn: 3,
      },
      {
        id: 23,
        authority_position_id: 12,
        delegator_character_id: 2,
        delegate_character_id: 3,
        responsibilities: "Unrelated private delegation",
        scope_region_id: null,
        scope_location_id: null,
        status: "active",
        recognition_status: "recognized",
        is_public: false,
        starts_turn: 1,
        ends_turn: null,
      },
      {
        id: 24,
        authority_position_id: 11,
        delegator_character_id: 2,
        delegate_character_id: 1,
        responsibilities: "Expired authority record",
        scope_region_id: null,
        scope_location_id: null,
        status: "active",
        recognition_status: "recognized",
        is_public: false,
        starts_turn: 2,
        ends_turn: 4,
      },
    ],
    recognitions: [
      {
        id: 31,
        authority_position_id: 11,
        recognized_by_character_id: 2,
        recognition_status: "recognized",
        is_public: true,
        turn_number: 4,
      },
      {
        id: 32,
        authority_position_id: 11,
        recognized_by_character_id: 1,
        recognition_status: "disputed",
        is_public: false,
        turn_number: 5,
      },
      {
        id: 33,
        authority_position_id: 12,
        recognized_by_character_id: 3,
        recognition_status: "recognized",
        is_public: false,
        turn_number: 5,
      },
    ],
    authorityHistory: [
      {
        id: 41,
        authority_position_id: 11,
        changed_by_character_id: 1,
        turn_number: 4,
        change_type: "appointment",
        source_event_id: null,
      },
      {
        id: 42,
        authority_position_id: 11,
        changed_by_character_id: 2,
        turn_number: 5,
        change_type: "recognized",
        source_event_id: 51,
      },
      {
        id: 43,
        authority_position_id: 11,
        changed_by_character_id: 2,
        turn_number: 6,
        change_type: "private_change",
        source_event_id: 52,
      },
      {
        id: 44,
        authority_position_id: 12,
        changed_by_character_id: 3,
        turn_number: 6,
        change_type: "unrelated_change",
        source_event_id: null,
      },
    ],
    publicEvents: [
      { id: 51, public_summary: "The Crown confirmed the office." },
      { id: 52, public_summary: null },
    ],
    entities: [{ id: 1, name: "The North" }, { id: 2, name: "House Stark" }],
    characters: [
      { id: 1, display_name: "Arya Stark" },
      { id: 2, display_name: "Sansa Stark" },
      { id: 3, display_name: "Robb Stark" },
    ],
    houses: [{ id: 7, name: "House Stark" }, { id: 8, name: "House Lannister" }],
    regions: [{ id: 4, name: "The North" }],
    locations: [
      { id: 9, name: "Winterfell" },
      { id: 10, name: "Moat Cailin" },
      { id: 11, name: "King's Landing" },
    ],
    journeyParticipants: [
      { journey_id: 61, character_id: 1, participation_status: "travelling" },
      { journey_id: 62, character_id: 2, participation_status: "travelling" },
    ],
    journeys: [
      {
        id: 61,
        origin_location_id: 9,
        destination_location_id: 10,
        status: "in_progress",
        party_type: "foot_party",
        party_size: null,
        current_leg_sequence: 1,
        current_transit_node_id: 71,
        distance_travelled_miles: 12,
        elapsed_days: 2,
        estimated_duration_days: null,
        estimated_arrival_at: null,
        delay_days: 1,
        delay_reason: "Road closed",
      },
      {
        id: 62,
        origin_location_id: 9,
        destination_location_id: 11,
        status: "planned",
        party_type: "mounted_party",
        party_size: 4,
        current_leg_sequence: null,
        current_transit_node_id: null,
        distance_travelled_miles: 0,
        elapsed_days: 0,
        estimated_duration_days: 5,
        estimated_arrival_at: null,
        delay_days: 0,
        delay_reason: null,
      },
    ],
    journeyLegs: [
      {
        journey_id: 61,
        sequence_number: 1,
        route_option_leg_id: 81,
        status: "in_progress",
        estimated_days: 3,
        delay_days: 1,
      },
    ],
    routeOptionLegs: [
      { id: 81, from_location_id: 9, to_location_id: 10 },
    ],
    transitNodes: [{ id: 71, node_name: "The kingsroad" }],
    formations: [
      {
        id: 91,
        source_muster_order_id: 101,
        formation_name: "Winterfell Guard",
        formation_type: "standing_troops",
        house_id: 7,
        allegiance_house_id: 7,
        commander_character_id: 1,
        region_id: 4,
        location_id: 9,
        troop_strength: 400,
        composition_status: "known",
        morale: null,
        readiness_status: "ready",
        status: "available",
        supply_units: null,
        supply_capacity_units: 20,
        supply_status: "unknown",
        supply_shortage_days: 0,
        provisions_days: null,
        is_public: false,
      },
      {
        id: 92,
        source_muster_order_id: 102,
        formation_name: "Private Stark Garrison",
        formation_type: "garrison",
        house_id: 7,
        allegiance_house_id: 7,
        commander_character_id: 2,
        region_id: null,
        location_id: 11,
        troop_strength: 900,
        composition_status: "known",
        morale: 80,
        readiness_status: "ready",
        status: "available",
        supply_units: 9,
        supply_capacity_units: 9,
        supply_status: "supplied",
        supply_shortage_days: 0,
        provisions_days: 9,
        is_public: false,
      },
      {
        id: 93,
        source_muster_order_id: 103,
        formation_name: "Public City Watch",
        formation_type: "garrison",
        house_id: 8,
        allegiance_house_id: 8,
        commander_character_id: 3,
        region_id: null,
        location_id: 11,
        troop_strength: 120,
        composition_status: "estimated",
        morale: 50,
        readiness_status: "unknown",
        status: "available",
        supply_units: 3,
        supply_capacity_units: 5,
        supply_status: "short",
        supply_shortage_days: 2,
        provisions_days: 1,
        is_public: true,
      },
    ],
    militaryMovements: [
      {
        formation_id: 91,
        origin_location_id: 9,
        destination_location_id: 10,
        duration_days: 4,
        elapsed_days: 2,
        status: "in_progress",
      },
      {
        formation_id: 92,
        origin_location_id: 9,
        destination_location_id: 11,
        duration_days: 2,
        elapsed_days: 1,
        status: "in_progress",
      },
      {
        formation_id: 93,
        origin_location_id: 9,
        destination_location_id: 11,
        duration_days: 2,
        elapsed_days: 1,
        status: "in_progress",
      },
    ],
    musterOrders: [
      {
        id: 101,
        requested_by_character_id: 1,
        force_size: 500,
        region_id: 4,
        assembly_location_id: 9,
        status: "ready",
        required_days: 7,
        elapsed_days: 7,
      },
      {
        id: 102,
        requested_by_character_id: 2,
        force_size: 900,
        region_id: 4,
        assembly_location_id: 11,
        status: "mustering",
        required_days: 14,
        elapsed_days: 2,
      },
      {
        id: 103,
        requested_by_character_id: 3,
        force_size: 120,
        region_id: 4,
        assembly_location_id: 11,
        status: "ready",
        required_days: 7,
        elapsed_days: 7,
      },
      {
        id: 104,
        requested_by_character_id: 1,
        force_size: 200,
        region_id: 4,
        assembly_location_id: 9,
        status: "mustering",
        required_days: 7,
        elapsed_days: 3,
      },
    ],
    createdMusterOrderIds: [101, 102, 103],
    publicDepots: [
      { id: 111, house_id: 7, location_id: 9, supply_units: 8, is_public: true },
      { id: 112, house_id: 7, location_id: 9, supply_units: 200, is_public: false },
    ],
    currentTurn: 5,
  };
}

test("projects own positions and direct delegations without treating claims as authority", () => {
  const result = projectCharacterCampaignIntelligence(1, fixture());

  assert.deepEqual(result.authorityPositions.map(({ id }) => id), [11, 13, 14]);
  assert.equal(result.authorityPositions[0].current, true);
  assert.equal(result.authorityPositions[1].current, false);
  assert.equal(result.authorityPositions[2].current, false);
  assert.deepEqual(result.delegations.map(({ id }) => id), [21, 22, 24]);
  assert.equal(result.delegations[0].direction, "received");
  assert.equal(result.delegations[0].current, true);
  assert.equal(result.delegations[1].direction, "granted");
  assert.equal(result.delegations[1].current, false);
  assert.equal(result.delegations[2].current, false);
});

test("shows only the character's recognitions and public authority changes", () => {
  const result = projectCharacterCampaignIntelligence(1, fixture());

  assert.deepEqual(result.recognitions.map(({ id }) => id), [31, 32]);
  assert.deepEqual(result.authorityChanges.map(({ id }) => id), [41, 42]);
  assert.equal(result.authorityChanges[1].publicSummary, "The Crown confirmed the office.");
});

test("limits journeys, formations, movements, musters, and depots to explicit access", () => {
  const result = projectCharacterCampaignIntelligence(1, fixture());

  assert.deepEqual(result.journeys.map(({ id }) => id), [61]);
  assert.equal(result.journeys[0].partySize, null);
  assert.equal(result.journeys[0].currentLeg.from, "Winterfell");
  assert.equal(result.journeys[0].estimatedArrivalAt, null);
  assert.deepEqual(result.formations.map(({ id }) => id), [91, 93]);
  assert.equal(result.formations.find(({ id }) => id === 91).underYourCommand, true);
  assert.equal(result.formations.find(({ id }) => id === 93).underYourCommand, false);
  assert.equal(result.formations.find(({ id }) => id === 91).movement.elapsedDays, 2);
  assert.equal(result.formations.find(({ id }) => id === 93).movement, null);
  assert.deepEqual(result.musters.map(({ id }) => id), [101, 104]);
  assert.equal(result.musters[0].formationCreated, true);
  assert.equal(result.musters[1].status, "mustering");
  assert.equal(result.musters[1].formationCreated, false);
  assert.deepEqual(result.publicDepots.map(({ id }) => id), [111]);
});

test("keeps projections distinct for two characters and rejects another account's assignment", () => {
  const firstCharacter = projectCharacterCampaignIntelligence(1, fixture());
  const secondCharacter = projectCharacterCampaignIntelligence(2, fixture());

  assert.deepEqual(firstCharacter.journeys.map(({ id }) => id), [61]);
  assert.deepEqual(secondCharacter.journeys.map(({ id }) => id), [62]);
  assert.deepEqual(firstCharacter.formations.map(({ id }) => id), [91, 93]);
  assert.deepEqual(secondCharacter.formations.map(({ id }) => id), [92, 93]);
  assert.deepEqual(secondCharacter.musters.map(({ id }) => id), [102]);

  assert.doesNotThrow(() =>
    assertCampaignCharacterAssignment(
      { user_id: "player-one", character_id: 1 },
      "player-one",
      1,
    ),
  );
  assert.throws(
    () =>
      assertCampaignCharacterAssignment(
        { user_id: "player-one", character_id: 1 },
        "player-two",
        1,
      ),
    /not assigned to this account/,
  );
  assert.throws(
    () =>
      assertCampaignCharacterAssignment(
        { user_id: "player-one", character_id: 1 },
        "player-one",
        2,
      ),
    /not assigned to this account/,
  );
});

test("preserves unknown data and returns honest empty states", () => {
  const input = fixture();
  input.positions[0].scope_region_id = null;
  input.journeys[0].party_size = null;
  input.formations[0].supply_units = null;
  input.formations[0].source_muster_order_id = null;
  input.createdMusterOrderIds = [];
  const result = projectCharacterCampaignIntelligence(1, input);

  assert.equal(result.authorityPositions[0].scopeRegion, null);
  assert.equal(result.journeys[0].partySize, null);
  assert.equal(result.formations[0].supplyUnits, null);
  assert.equal(result.musters[0].formationCreated, false);

  const empty = projectCharacterCampaignIntelligence(77, {
    ...fixture(),
    positions: [],
    delegations: [],
    recognitions: [],
    authorityHistory: [],
    journeyParticipants: [],
    journeys: [],
    formations: [],
    militaryMovements: [],
    musterOrders: [],
    publicDepots: [],
  });
  assert.deepEqual(empty.authorityPositions, []);
  assert.deepEqual(empty.journeys, []);
  assert.deepEqual(empty.formations, []);
  assert.deepEqual(empty.musters, []);
});

test("fails explicitly for failed or missing projection query results", () => {
  assert.deepEqual(readProjectionRows({ data: [], error: null }, "records"), []);
  assert.throws(
    () => readProjectionRows({ data: null, error: { message: "permission denied" } }, "records"),
    /Unable to load records: permission denied/,
  );
  assert.throws(
    () => readProjectionRows({ data: null, error: null }, "records"),
    /query returned no data/,
  );
});
