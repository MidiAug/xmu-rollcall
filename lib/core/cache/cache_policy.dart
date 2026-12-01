/// TTLs, adaptive freshness, backoff, and refresh reasons for global caching.
abstract final class CachePolicy {
  /// Visible-page checks and the urgent task feed share the same freshness floor.
  static const homeworkActiveFreshFor = Duration(minutes: 5);
  static const homeworkStatusFailureBackoff = Duration(minutes: 5);

  /// Enter-SWR floor for todos / course homework / per-course rollcalls.
  static const enterSwrFreshFor = Duration(hours: 2);

  /// History can change repeatedly during one class, including after signing.
  static const activeClassHistoryFreshFor = Duration(minutes: 1);
  static const historyRequestGap = Duration(seconds: 15);

  /// Serial gap between course history fetches (KB-01).
  static const courseFetchGap = Duration(milliseconds: 250);

  /// Soft cap when cold-starting a full history scan (no successful fetch yet).
  static const updateAllMaxCourses = 80;

  /// Shared manual refresh throttle across platform providers.
  static const manualThrottle = Duration(seconds: 15);

  /// Exponential backoff for automatic background revalidation failures.
  /// Manual refreshes bypass this backoff and reset it upon success.
  static Duration autoFailureBackoff(int consecutiveFailures) {
    if (consecutiveFailures <= 0) return Duration.zero;
    if (consecutiveFailures == 1) return const Duration(minutes: 5);
    if (consecutiveFailures == 2) return const Duration(minutes: 15);
    return const Duration(minutes: 30);
  }

  /// Gently relaxes freshness up to [maxTtl] when consecutive checks observe
  /// identical content hashes (`unchangedStreak >= 2`).
  static Duration applyUnchangedBackoff(
    Duration base,
    int unchangedStreak, {
    Duration maxTtl = const Duration(hours: 2),
  }) {
    if (unchangedStreak < 2 || base >= maxTtl) return base;
    final doubled = base * 2;
    return doubled > maxTtl ? maxTtl : doubled;
  }

  /// Adaptive freshness for dorm electricity readings:
  /// - within 30m of a recharge/room mutation: 2m
  /// - low balance (<10 yuan) or low kWh (<15): 5m
  /// - normal surplus: 30m
  static Duration electricityFreshFor({
    double? minBalance,
    double? minKwh,
    DateTime? lastMutationAt,
    required DateTime now,
  }) {
    if (lastMutationAt != null &&
        now.difference(lastMutationAt) < const Duration(minutes: 30)) {
      return const Duration(minutes: 2);
    }
    if ((minBalance != null && minBalance < 10) ||
        (minKwh != null && minKwh < 15)) {
      return const Duration(minutes: 5);
    }
    return const Duration(minutes: 30);
  }

  /// Adaptive freshness for campus card balance/status:
  /// - within 15m of a mutation: 2m
  /// - dining peak windows (11:00-13:30, 17:00-19:30): 3m
  /// - off-peak normal: 15m
  static Duration campusCardFreshFor({
    DateTime? lastMutationAt,
    required DateTime now,
  }) {
    if (lastMutationAt != null &&
        now.difference(lastMutationAt) < const Duration(minutes: 15)) {
      return const Duration(minutes: 2);
    }
    final minutesOfDay = now.hour * 60 + now.minute;
    final inLunchPeak = minutesOfDay >= 11 * 60 && minutesOfDay <= 13 * 60 + 30;
    final inDinnerPeak = minutesOfDay >= 17 * 60 && minutesOfDay <= 19 * 60 + 30;
    if (inLunchPeak || inDinnerPeak) {
      return const Duration(minutes: 3);
    }
    return const Duration(minutes: 15);
  }

  /// Adaptive freshness for logistics repairs/messages:
  /// active repairs re-check every 5m; idle accounts relax to 20m.
  static Duration logisticsFreshFor({required bool hasActiveRepairs}) =>
      hasActiveRepairs
      ? const Duration(minutes: 5)
      : const Duration(minutes: 20);

  static const classroomsFreshFor = Duration(minutes: 5);
  static const lecturesFreshFor = Duration(minutes: 15);
  static const lectureRequirementFreshFor = Duration(days: 7);
  static const studyResourcesFreshFor = Duration(hours: 24);
  static const studyRepoTreeFreshFor = Duration(hours: 24);
  static const announcementCheckInterval = Duration(hours: 1);
  static const campusNoticesFreshFor = Duration(minutes: 30);
  static const coursewareFreshFor = Duration(minutes: 20);
  static const financeFreshFor = Duration(minutes: 30);

  /// Adaptive freshness for XMUXG student affairs processes and todos:
  /// active applications or pending todos re-check every 5m; idle accounts relax to 20m.
  static Duration studentAffairsFreshFor({required bool hasActiveItems}) =>
      hasActiveItems
      ? const Duration(minutes: 5)
      : const Duration(minutes: 20);
}

enum EnsureFreshReason { appear, pullToRefresh, manualCourse }
