import assert from "node:assert/strict";
import test from "node:test";
import {
  appendOrderStarter,
  MAX_PLAYER_ORDER_LENGTH,
  ORDER_INTENTS,
} from "./order-intents.ts";

test("provides guidance and an editable natural-language starter for each order intent", () => {
  assert.deepEqual(
    ORDER_INTENTS.map(({ id }) => id),
    ["political", "diplomacy", "military", "movement", "waiting"],
  );
  for (const intent of ORDER_INTENTS) {
    assert.ok(intent.guidance.trim().length > 0);
    assert.ok(intent.starter.trim().length > 0);
    assert.match(intent.starter, /\[[^\]]+\]/);
  }
});

test("appends a starter without replacing an existing order and handles blank drafts", () => {
  const starter = ORDER_INTENTS[0].starter;
  assert.equal(appendOrderStarter("", starter), starter);
  assert.equal(appendOrderStarter("  ", starter), starter);
  assert.equal(
    appendOrderStarter("I will wait.  ", starter),
    `I will wait.\n\n${starter}`,
  );
});

test("does not create a draft beyond the turn endpoint's character limit", () => {
  assert.throws(
    () => appendOrderStarter("a".repeat(MAX_PLAYER_ORDER_LENGTH - 1), "starter"),
    RangeError,
  );
  assert.equal(MAX_PLAYER_ORDER_LENGTH, 6000);
});
