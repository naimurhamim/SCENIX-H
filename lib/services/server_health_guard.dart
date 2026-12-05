/// Tracks temporary BDIX server failures and enforces a cooldown circuit breaker
/// so unresponsive servers are skipped cleanly during searches and mirror checks.
class ServerHealthGuard {
  ServerHealthGuard({this.cooldown = const Duration(seconds: 60)});

  final Duration cooldown;
  final Map<String, DateTime> _failedAt = <String, DateTime>{};

  /// Returns `true` when [serverId] has not failed recently or its cooldown has expired.
  bool isAvailable(String serverId, {DateTime? now}) {
    final failed = _failedAt[serverId];
    if (failed == null) return true;
    final current = now ?? DateTime.now();
    if (current.difference(failed) >= cooldown) {
      _failedAt.remove(serverId);
      return true;
    }
    return false;
  }

  /// Marks [serverId] as temporarily unhealthy starting from [now].
  void recordFailure(String serverId, {DateTime? now}) {
    if (serverId.isEmpty) return;
    _failedAt[serverId] = now ?? DateTime.now();
  }

  /// Clears any active failure cooldown for [serverId].
  void recordSuccess(String serverId) {
    _failedAt.remove(serverId);
  }

  /// Clears all recorded server failure timestamps.
  void reset() {
    _failedAt.clear();
  }
}
