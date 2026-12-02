import type { CharacterCampaignIntelligence } from "../../lib/game/account-intelligence-projection";
import type { RealmOverview } from "../../lib/game/account-world";

function label(value: string | null | undefined) {
  return value ? value.replaceAll("_", " ") : "Not recorded";
}

function AuthoritySections({
  intelligence,
}: {
  intelligence: CharacterCampaignIntelligence;
}) {
  return (
    <section id="authority" className="account-intelligence-section" aria-labelledby="account-authority-heading">
      <p className="eyebrow">POLITICAL AUTHORITY</p>
      <h3 id="account-authority-heading">Offices, recognition &amp; delegations</h3>
      {intelligence.authorityPositions.length > 0 ? (
        <ul className="account-intelligence-list">
          {intelligence.authorityPositions.map((position) => (
            <li key={position.id}>
              <strong>{position.name}</strong>
              <span>
                {position.positionStatus.replaceAll("_", " ")} ·{" "}
                {position.recognitionStatus.replaceAll("_", " ")}
                {position.disputed ? " · disputed" : ""}
                {position.current ? " · recognized active authority" : ""}
              </span>
              <small>
                {position.entity ?? "Political entity not recorded"}
                {position.appointmentBasis !== "unknown"
                  ? ` · basis: ${label(position.appointmentBasis)}`
                  : " · basis unknown"}
                {position.recognizedBy ? ` · recognized by ${position.recognizedBy}` : ""}
                {position.public ? " · public record" : " · character-linked record"}
              </small>
              {position.responsibilities && <p>{position.responsibilities}</p>}
              <small>
                Scope: {position.scopeRegion ?? "region unknown"}
                {position.scopeLocation ? ` · ${position.scopeLocation}` : ""}
              </small>
            </li>
          ))}
        </ul>
      ) : (
        <p>No political positions are recorded for this character.</p>
      )}
      {intelligence.delegations.length > 0 ? (
        <>
          <h4>Delegated responsibilities</h4>
          <ul className="account-intelligence-list">
            {intelligence.delegations.map((delegation) => (
              <li key={delegation.id}>
                <strong>
                  {delegation.direction === "granted" ? "Granted to" : "Received from"}{" "}
                  {delegation.otherCharacter ?? "an unnamed character"}
                </strong>
                <span>
                  {delegation.positionName ?? "Position not recorded"} ·{" "}
                  {delegation.status.replaceAll("_", " ")} ·{" "}
                  {delegation.recognitionStatus.replaceAll("_", " ")}
                  {delegation.current ? " · currently recognized" : " · not established as current authority"}
                  {delegation.public ? " · public record" : ""}
                </span>
                <p>{delegation.responsibilities}</p>
                <small>
                  Scope: {delegation.scopeRegion ?? "region unknown"}
                  {delegation.scopeLocation ? ` · ${delegation.scopeLocation}` : ""}
                </small>
              </li>
            ))}
          </ul>
          <p className="account-intelligence-note">
            A delegation grants only its recorded responsibilities; it is not itself an office.
          </p>
        </>
      ) : (
        <p className="account-intelligence-empty">No active or contested delegations are recorded.</p>
      )}
      {intelligence.recognitions.length > 0 && (
        <>
          <h4>Recognitions known to this character</h4>
          <ul className="account-intelligence-list">
            {intelligence.recognitions.map((recognition) => (
              <li key={recognition.id}>
                <strong>{recognition.positionName ?? "Position not recorded"}</strong>
                <span>
                  {recognition.status.replaceAll("_", " ")} by{" "}
                  {recognition.recognizedBy ?? "an unknown character"} · turn {recognition.turn}
                  {recognition.public ? " · public" : " · your recorded recognition"}
                </span>
              </li>
            ))}
          </ul>
        </>
      )}
      {intelligence.authorityChanges.length > 0 && (
        <>
          <h4>Authority changes</h4>
          <ul className="account-intelligence-list">
            {intelligence.authorityChanges.map((change) => (
              <li key={change.id}>
                <strong>{label(change.change)} · turn {change.turn}</strong>
                {change.publicSummary && <p>{change.publicSummary}</p>}
              </li>
            ))}
          </ul>
        </>
      )}
      <p className="account-intelligence-note">
        Claims, contested positions, unrecognized appointments, and expired records are not presented as established authority.
      </p>
    </section>
  );
}

function JourneysSection({
  intelligence,
}: {
  intelligence: CharacterCampaignIntelligence;
}) {
  return (
    <section id="journeys" className="account-intelligence-section" aria-labelledby="account-journeys-heading">
      <p className="eyebrow">TRAVEL &amp; MOVEMENT</p>
      <h3 id="account-journeys-heading">Your recorded journeys</h3>
      {intelligence.journeys.length > 0 ? (
        <ul className="account-intelligence-list">
          {intelligence.journeys.map((journey) => (
            <li key={journey.id}>
              <strong>
                {journey.origin ?? "Origin unknown"} → {journey.destination ?? "Destination unknown"}
              </strong>
              <span>
                {journey.status.replaceAll("_", " ")} · {journey.participationStatus.replaceAll("_", " ")} ·{" "}
                {journey.partyType.replaceAll("_", " ")}
                {journey.partySize === null ? " · party size unknown" : ` · recorded party size ${journey.partySize}`}
              </span>
              <small>
                Recorded progress: {journey.elapsedDays} elapsed days
                {journey.estimatedDurationDays === null
                  ? " · duration unknown"
                  : ` of ${journey.estimatedDurationDays} estimated days`}
                {` · ${journey.distanceTravelledMiles.toLocaleString()} recorded miles travelled`}
              </small>
              {journey.currentTransitNode && (
                <small>Recorded transit point: {journey.currentTransitNode}</small>
              )}
              {journey.currentLeg && (
                <small>
                  Current route leg: {journey.currentLeg.from ?? "start unknown"} →{" "}
                  {journey.currentLeg.to ?? "end unknown"} · {journey.currentLeg.status.replaceAll("_", " ")}
                  {journey.currentLeg.estimatedDays === null
                    ? " · duration unknown"
                    : ` · ${journey.currentLeg.estimatedDays} estimated days`}
                </small>
              )}
              {journey.estimatedArrivalAt && (
                <small>
                  Estimated arrival recorded as{" "}
                  <time dateTime={journey.estimatedArrivalAt}>{journey.estimatedArrivalAt}</time>
                </small>
              )}
              {(journey.delayDays > 0 || journey.delayReason) && (
                <small>
                  Recorded delay: {journey.delayDays} days
                  {journey.delayReason ? ` · ${journey.delayReason}` : ""}
                </small>
              )}
            </li>
          ))}
        </ul>
      ) : (
        <p>No journeys involving this character are recorded.</p>
      )}
      <p className="account-intelligence-note">
        Locations and route legs reflect recorded journey data; no precise position is inferred between recorded points.
      </p>
    </section>
  );
}

function MilitarySections({
  intelligence,
  overview,
}: {
  intelligence: CharacterCampaignIntelligence;
  overview: RealmOverview | null;
}) {
  return (
    <>
      <section className="account-intelligence-section" aria-labelledby="account-formations-heading">
        <p className="eyebrow">COMMAND &amp; FORMATIONS</p>
        <h3 id="account-formations-heading">Raised forces known to you</h3>
        {intelligence.formations.length > 0 ? (
          <ul className="account-intelligence-list">
            {intelligence.formations.map((formation) => (
              <li key={formation.id}>
                <strong>{formation.name}</strong>
                <span>
                  {formation.commander === null
                    ? "Commander not recorded"
                    : `Commander: ${formation.commander}`}
                  {formation.underYourCommand ? " · Under your command" : ""}
                  {formation.public ? " · public formation" : " · private command record"}
                </span>
                <small>
                  {formation.type.replaceAll("_", " ")} · recorded strength{" "}
                  {formation.strength.toLocaleString()} · composition {label(formation.compositionStatus)}
                </small>
                <small>
                  {formation.house ?? "House unknown"} · allegiance {formation.allegiance ?? "unknown"} ·{" "}
                  {formation.location ?? "location unknown"}
                  {formation.region ? ` · ${formation.region}` : ""}
                </small>
                <small>
                  Status: {formation.status.replaceAll("_", " ")} · readiness:{" "}
                  {formation.readiness.replaceAll("_", " ")}
                  {formation.morale === null ? " · morale unknown" : ` · morale ${formation.morale}`}
                </small>
                <small>
                  Supplies: {formation.supplyStatus.replaceAll("_", " ")}
                  {formation.supplyUnits === null
                    ? " · units unknown"
                    : ` · ${formation.supplyUnits} of ${formation.supplyCapacityUnits} recorded units`}
                  {formation.provisionsDays === null
                    ? " · provisions duration unknown"
                    : ` · ${formation.provisionsDays} recorded provision days`}
                  {formation.shortageDays > 0 ? ` · ${formation.shortageDays} shortage days` : ""}
                </small>
                {formation.movement && (
                  <small>
                    Moving: {formation.movement.origin ?? "origin unknown"} →{" "}
                    {formation.movement.destination ?? "destination unknown"} ·{" "}
                    {formation.movement.status.replaceAll("_", " ")} · {formation.movement.elapsedDays}/
                    {formation.movement.durationDays} days recorded
                  </small>
                )}
              </li>
            ))}
          </ul>
        ) : (
          <p>No raised formations are recorded under your command or marked public.</p>
        )}
      </section>
      <section className="account-intelligence-section" aria-labelledby="account-musters-heading">
        <p className="eyebrow">MUSTER &amp; SUPPLIES</p>
        <h3 id="account-musters-heading">Forces assembling</h3>
        {intelligence.musters.length > 0 ? (
          <ul className="account-intelligence-list">
            {intelligence.musters.map((muster) => (
              <li key={muster.id}>
                <strong>Requested force of {muster.forceSize.toLocaleString()}</strong>
                <span>
                  {muster.status.replaceAll("_", " ")} · {muster.elapsedDays}/{muster.requiredDays} muster days
                </span>
                <small>
                  Requested by {muster.requester ?? "unknown character"} ·{" "}
                  {muster.region ?? "region unknown"} · assembly at{" "}
                  {muster.assemblyLocation ?? "location not recorded"}
                </small>
                <small>
                  {muster.formationCreated
                    ? "A resulting formation is recorded."
                    : "No resulting formation is recorded; this muster is not an active army."}
                </small>
              </li>
            ))}
          </ul>
        ) : (
          <p>No muster orders requested by you or linked to a formation under your command are recorded.</p>
        )}
        <h4>Public depots near your recorded activity</h4>
        {intelligence.publicDepots.length > 0 ? (
          <ul className="account-intelligence-list">
            {intelligence.publicDepots.map((depot) => (
              <li key={depot.id}>
                <strong>{depot.location ?? "Location unknown"}</strong>
                <span>{depot.house ?? "House unknown"} · {depot.supplyUnits} public supply units</span>
              </li>
            ))}
          </ul>
        ) : (
          <p>No public depots are recorded at locations relevant to your character.</p>
        )}
      </section>
      <details className="account-force-estimates">
        <summary>Regional force estimates · potential, not raised armies</summary>
        {overview ? (
          <div className="account-force-list">
            {overview.regions.flatMap((region) =>
              region.militaryEstimates.map((estimate) => {
                const strength = estimate.minimumStrength === null || estimate.maximumStrength === null
                  ? "Strength unknown"
                  : estimate.minimumStrength === estimate.maximumStrength
                    ? estimate.minimumStrength.toLocaleString()
                    : `${estimate.minimumStrength.toLocaleString()}–${estimate.maximumStrength.toLocaleString()}`;
                return (
                  <article key={estimate.id}>
                    <div>
                      <strong>{estimate.forceName}</strong>
                      <span>{region.name} · {estimate.readinessStatus.replaceAll("_", " ")}</span>
                    </div>
                    <p>
                      {strength} {estimate.strengthUnit} · {estimate.confidenceLevel.replaceAll("_", " ")} confidence
                      {estimate.isGameplayAssumption ? " · gameplay estimate" : ""}
                      {estimate.summary ? ` — ${estimate.summary}` : ""}
                    </p>
                  </article>
                );
              }),
            )}
            {overview.regions.every((region) => region.militaryEstimates.length === 0) && (
              <p>No regional force estimates are recorded.</p>
            )}
          </div>
        ) : (
          <p>Regional force estimates could not be loaded.</p>
        )}
      </details>
      <p className="account-intelligence-note">
        Regional estimates are potential, not raised armies. Movement details are shown only for formations under your command; private depots, procurement records, and unrelated formations are not shown.
      </p>
    </>
  );
}

export default function CampaignIntelligence({
  intelligence,
  error,
  overview,
}: {
  intelligence: CharacterCampaignIntelligence | null;
  error: string | null;
  overview: RealmOverview | null;
}) {
  return (
    <section id="military" className="account-military" aria-labelledby="account-military-heading">
      <header className="account-military-heading">
        <p className="eyebrow"><span />CAMPAIGN INTELLIGENCE</p>
        <h2 id="account-military-heading">What your character can establish.</h2>
        <p>
          These records reflect recognized authority, direct participation, explicit command, or public visibility—not house membership alone.
        </p>
      </header>
      {error ? (
        <p className="account-military-error" role="alert">{error}</p>
      ) : intelligence ? (
        <div className="account-intelligence-grid">
          <AuthoritySections intelligence={intelligence} />
          <JourneysSection intelligence={intelligence} />
          <MilitarySections intelligence={intelligence} overview={overview} />
        </div>
      ) : (
        <p className="account-military-error" role="status">
          Character-specific campaign records could not be loaded.
        </p>
      )}
    </section>
  );
}
