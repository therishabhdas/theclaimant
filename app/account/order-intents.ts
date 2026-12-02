export const MAX_PLAYER_ORDER_LENGTH = 6000;

export const ORDER_INTENTS = [
  {
    id: "political",
    label: "Political action",
    guidance:
      "Describe the claim, office, person, or place involved, your character's grounds, and the result sought. Claims, appointments, challenges, delegations, seizures, imprisonment, defiance, and betrayal are attempts whose effects depend on resolution.",
    starter:
      "I seek [political outcome] concerning [person, title, office, or place]. My character's grounds are [reason], and the result I want is [intended outcome].",
  },
  {
    id: "diplomacy",
    label: "Diplomacy and relationships",
    guidance:
      "Name the house or existing agreement, what terms your character proposes or wants to change, and what they offer or seek. You may also declare war against a house or join an existing war. A proposal is not an accepted agreement.",
    starter:
      "I want to [propose terms to a house / respond to or change an existing agreement]. The terms are [offer or change], because my character seeks [intended outcome].",
  },
  {
    id: "military",
    label: "Military operations",
    guidance:
      "State the military objective and the formation, target, location, troop strength, or supplies if known. Muster, movement, combat, siege, and supply actions depend on recorded forces, routes, resources, and circumstances.",
    starter:
      "I direct [a muster / a formation I command] to pursue [military objective] at [location or target]. The known force or supplies involved are [details], and the result I seek is [intended outcome].",
  },
  {
    id: "movement",
    label: "Movement and travel",
    guidance:
      "Name the destination, whether your character travels on foot or mounted, and the party size if known. Travel must use an existing valid route and may take multiple turns.",
    starter:
      "I want my character and [party] to travel from their recorded location to [destination] on [foot / horseback]. The party size is [number, if known].",
  },
  {
    id: "waiting",
    label: "Waiting or personal decision",
    guidance:
      "Waiting is a supported order. There is no separate personal-action mechanic; describe the reason to wait or a personal decision for the resolver to interpret.",
    starter:
      "My character waits this turn because [reason]. During the pause, they intend to [personal decision or observation].",
  },
] as const;

export type OrderIntent = (typeof ORDER_INTENTS)[number]["id"];

export function appendOrderStarter(currentOrder: string, starter: string) {
  const existingOrder = currentOrder.trimEnd();
  const nextOrder = existingOrder
    ? `${existingOrder}\n\n${starter}`
    : starter;
  if (nextOrder.length > MAX_PLAYER_ORDER_LENGTH) {
    throw new RangeError("Shorten the current order before adding this prompt.");
  }
  return nextOrder;
}
