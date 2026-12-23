/// Which parties this install has paid the join ad for, this app run.
///
/// Deliberately in memory: leaving a party or restarting the app costs
/// another ad. While a pass is held, the per-episode unlock gate stays out of
/// the way for the party's episode, so a follower never has to sit through
/// an ad in the middle of a synced session.
class PartyPasses {
  PartyPasses._();

  static final Set<int> _ids = {};

  static bool has(int partyId) => _ids.contains(partyId);

  static void grant(int partyId) => _ids.add(partyId);

  static void revoke(int partyId) => _ids.remove(partyId);

  static void clear() => _ids.clear();
}
