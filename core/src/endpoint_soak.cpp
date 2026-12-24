#include "tandem/endpoint.hpp"

// What a long session must not keep (docs/architecture/sim.md, "Soak"): the
// records an endpoint holds per NPC, world vehicle or player are let go
// with them. This names those that outlived theirs, for the simulated
// games' soak check: a word in flight is stale for a moment (it outran its
// spawn, its owner's "gone" is on its way), one that stays stale is kept
// for good, one more for every NPC that streams out.

namespace tandem {
std::vector<Endpoint::Stale> Endpoint::StaleRecords() const {
  std::vector<Stale> out;
  // An NPC the session has: shared now, or a body still lying there.
  const auto npcKnown = [&](proto::NpcId npc) {
    return m_npcs.contains(npc) || m_corpses.contains(npc) || m_corpseOwner.contains(npc);
  };
  const auto carKnown = [&](proto::TrafficId car) { return m_traffic.contains(car); };
  const auto playerKnown = [&](proto::PlayerId player) { return m_players.contains(player); };
  const auto check = [&](std::string_view what, const auto &records, const auto &known) {
    for (const auto &record : records) {
      std::uint64_t key{};
      if constexpr (requires { record.first; })
        key = static_cast<std::uint64_t>(record.first);
      else
        key = static_cast<std::uint64_t>(record);
      if (!known(static_cast<std::uint32_t>(key)))
        out.push_back({what, key});
    }
  };
  // ---- per NPC ----
  check("NPC health", m_npcHealth, npcKnown);
  check("NPC holds", m_npcHolds, npcKnown);
  check("NPC animations", m_npcAnims, npcKnown);
  check("NPC seats", m_npcSeats, npcKnown);
  check("NPC poise", m_npcPoise, npcKnown);
  check("NPC scales", m_npcScale, npcKnown);
  check("boss states", m_bossStates, npcKnown);
  check("NPC attitudes", m_npcAttitudes, npcKnown);
  check("NPC rarities", m_npcRarities, npcKnown);
  check("NPC levels", m_npcLevels, npcKnown);
  check("NPC vendors", m_npcVendors, npcKnown);
  check("placed NPCs", m_npcPlaced, npcKnown);
  check("vendors down", m_downVendors, npcKnown);
  check("placed NPCs down", m_downPlaced, npcKnown);
  check("NPC owners", m_npcOwner, npcKnown);
  check("pinned NPCs", m_pinned, npcKnown);
  check("NPC hand-overs refused", m_refusedUntilUs, npcKnown);
  check("NPC hand-overs", m_handovers, npcKnown);
  check("NPC gives unanswered", m_npcUnanswered, npcKnown);
  check("NPCs inherited", m_inheritedFrom, npcKnown);
  check("NPCs given", m_given, npcKnown);
  check("NPCs taken", m_took, npcKnown);
  check("NPCs accepted", m_npcAccepted, npcKnown);
  check("NPC askers", m_askers, npcKnown);
  check("NPCs shot at", m_shotAt, npcKnown);
  check("actor encoders", m_actorEncoders, npcKnown);
  check("actor decoders", m_actorDecoders, npcKnown);
  check("listen encoders", m_listenEncoders, npcKnown);
  // (Said before its spawn: a few wait for it; one whose spawn never comes
  // stays.)
  check("early NPC scales", m_npcScaleEarly, npcKnown);
  check("early NPC poise", m_npcPoiseEarly, npcKnown);
  check("early NPC levels", m_npcLevelsEarly, npcKnown);
  check("early NPC vendors", m_npcVendorsEarly, npcKnown);
  check("early placed NPCs", m_npcPlacedEarly, npcKnown);
  // ---- per world vehicle ----
  check("vehicle statuses", m_trafficStatus, carKnown);
  check("vehicle owners", m_trafficOwner, carKnown);
  check("vehicle hand-overs", m_trafficHandoffs, carKnown);
  check("vehicle hand-overs refused", m_trafficRefusedUntilUs, carKnown);
  check("vehicles given", m_trafficGiven, carKnown);
  check("vehicles taken", m_trafficTook, carKnown);
  check("chases", m_chases, carKnown);
  // ---- per player ----
  check("pose decoders", m_poseDecoders, playerKnown);
  check("relay encoders", m_relayEncoders, playerKnown);
  check("positions", m_positions, playerKnown);
  check("appearances", m_appearances, playerKnown);
  check("held items", m_held, playerKnown);
  check("seats", m_seats, playerKnown);
  check("radios", m_radios, playerKnown);
  check("time effects", m_timeEffects, playerKnown);
  check("elsewheres", m_elsewheres, playerKnown);
  check("activities", m_activities, playerKnown);
  check("stealth", m_stealth, playerKnown);
  check("presences", m_presences, playerKnown);
  check("status visuals", m_statusVisuals, playerKnown);
  check("transits", m_transits, playerKnown);
  check("heat", m_heat, playerKnown);
  check("seat combat", m_seatCombat, playerKnown);
  check("lives", m_lives, playerKnown);
  check("links", m_commsLinks, playerKnown);
  check("waypoints", m_waypoints, playerKnown);
  check("levels", m_levels, playerKnown);
  check("car lending", m_lends, playerKnown);
  check("car paints", m_paints, playerKnown);
  check("summoned cars", m_ownCars, playerKnown);
  check("degradations", m_degraded, playerKnown);
  check("paused", m_paused, playerKnown);
  check("epochs seen", m_seenHost, playerKnown);
  check("guest epochs", m_guestEpoch, playerKnown);
  check("resync times", m_resyncAtUs, playerKnown);
  check("resyncs owed", m_resyncOwed, playerKnown);
  check("guests that settle trades", m_tradesSettledBy, playerKnown);
  check("device records owed", m_deviceSetOwed, playerKnown);
  check("mods", m_theirMods, playerKnown);
  check("area owners", m_areaOwners, playerKnown);
  return out;
}
} // namespace tandem
