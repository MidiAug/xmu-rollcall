import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Injectable clock for cache freshness, throttling, and backoff calculations.
final cacheClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Canonical cache domains across the application.
///
/// Every new remote platform capability must register a domain here so disk
/// cleanup, telemetry, and cross-domain invalidation stay centralized.
enum CacheDomain {
  campusCard,
  electricity,
  logistics,
  classrooms,
  lectures,
  lectureRequirement,
  homework,
  taGrading,
  courses,
  schedule,
  grades,
  exams,
  academicProgress,
  lifeService,
  studyResources,
  announcements,
  campusNotices,
  courseware,
  finance,
  studentAffairs,
  subpageSession,
}

/// Metadata describing a registered cache domain and its persisted key prefixes.
class CacheDomainDescriptor {
  const CacheDomainDescriptor({
    required this.domain,
    required this.id,
    required this.label,
    this.diskKeyPrefixes = const [],
    this.clearDiskOnExplicitReset = true,
  });

  final CacheDomain domain;
  final String id;
  final String label;
  final List<String> diskKeyPrefixes;
  final bool clearDiskOnExplicitReset;
}

/// Central registry of all remote cache domains and their disk key prefixes.
abstract final class CacheRegistry {
  static const List<CacheDomainDescriptor> domains = [
    CacheDomainDescriptor(
      domain: CacheDomain.logistics,
      id: 'logistics',
      label: '智慧后勤',
      diskKeyPrefixes: ['logistics_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.campusCard,
      id: 'campus_card',
      label: '校园卡',
      diskKeyPrefixes: ['campus_card_v1_', 'campus_card_rooms_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.electricity,
      id: 'electricity',
      label: '宿舍电费',
      diskKeyPrefixes: ['campus_electricity_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.classrooms,
      id: 'classrooms',
      label: '厦大教室',
      // User shortcut preferences (`classrooms_prefs_v1_`) are intentionally excluded.
      diskKeyPrefixes: ['classrooms_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.lectures,
      id: 'lectures',
      label: '学术讲座',
      diskKeyPrefixes: ['lectures_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.lectureRequirement,
      id: 'lecture_requirement',
      label: '讲座要求',
      diskKeyPrefixes: ['lecture_requirement_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.lifeService,
      id: 'life_service',
      label: '生活服务摘要',
      diskKeyPrefixes: ['life_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.studyResources,
      id: 'study_resources',
      label: '学习资料',
      // User favorites and mirror preferences (`study_resources_prefs_v1_`) are excluded.
      diskKeyPrefixes: ['study_resources_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.announcements,
      id: 'announcements',
      label: '应用公告',
      // Dismissed announcement revisions (`announcements_prefs_v1_`) are excluded.
      diskKeyPrefixes: ['announcements_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.campusNotices,
      id: 'campus_notices',
      label: '校内通知',
      // User subscription preferences (`campus_notices_prefs_v1_`) are excluded.
      diskKeyPrefixes: ['campus_notices_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.courseware,
      id: 'courseware',
      label: '畅课课件与公告',
      diskKeyPrefixes: ['courseware_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.finance,
      id: 'finance',
      label: '财务缴费',
      diskKeyPrefixes: ['finance_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.studentAffairs,
      id: 'student_affairs',
      label: '学工办事',
      diskKeyPrefixes: ['student_affairs_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.schedule,
      id: 'schedule',
      label: '课表与学期同步',
      diskKeyPrefixes: [
        'academic_schedule_v1_',
        'academic_attempt_',
        'academic_failure_',
        'academic_calendar_missing_',
      ],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.grades,
      id: 'grades',
      label: '成绩单',
      diskKeyPrefixes: ['grades_v1_', 'grade_attempt_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.exams,
      id: 'exams',
      label: '本科考试',
      diskKeyPrefixes: ['exams_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.academicProgress,
      id: 'academic_progress',
      label: '培养进度',
      diskKeyPrefixes: ['academic_progress_v1_'],
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.homework,
      id: 'homework',
      label: '学生作业',
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.taGrading,
      id: 'ta_grading',
      label: '助教批改',
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.courses,
      id: 'courses',
      label: '课程与签到记录',
    ),
    CacheDomainDescriptor(
      domain: CacheDomain.subpageSession,
      id: 'subpage_session',
      label: '二级页面会话缓存',
      clearDiskOnExplicitReset: false,
    ),
  ];

  static final Map<CacheDomain, CacheDomainDescriptor> _byDomain = {
    for (final entry in domains) entry.domain: entry,
  };

  /// Returns the descriptor for [domain].
  static CacheDomainDescriptor descriptorOf(CacheDomain domain) =>
      _byDomain[domain]!;

  /// Returns every disk key prefix owned by remote caches that should be purged
  /// on an explicit "clear cache" action.
  static List<String> get allRemoteDiskPrefixes => [
    for (final entry in domains)
      if (entry.clearDiskOnExplicitReset) ...entry.diskKeyPrefixes,
  ];
}

/// Immutable per-domain cache observability counters (in-memory only, zero PII).
class CacheDomainStats {
  const CacheDomainStats({
    required this.domain,
    this.cacheHits = 0,
    this.staleHits = 0,
    this.networkSuccesses = 0,
    this.networkUnchanged = 0,
    this.networkFailures = 0,
    this.coalescedHits = 0,
    this.throttledSkips = 0,
    this.backoffSkips = 0,
    this.lastCheckedAt,
    this.lastErrorAt,
    this.backoffUntil,
    this.lastLatencyMs,
  });

  final CacheDomain domain;
  final int cacheHits;
  final int staleHits;
  final int networkSuccesses;
  final int networkUnchanged;
  final int networkFailures;
  final int coalescedHits;
  final int throttledSkips;
  final int backoffSkips;
  final DateTime? lastCheckedAt;
  final DateTime? lastErrorAt;
  final DateTime? backoffUntil;
  final int? lastLatencyMs;

  CacheDomainStats copyWith({
    int? cacheHits,
    int? staleHits,
    int? networkSuccesses,
    int? networkUnchanged,
    int? networkFailures,
    int? coalescedHits,
    int? throttledSkips,
    int? backoffSkips,
    DateTime? lastCheckedAt,
    DateTime? lastErrorAt,
    DateTime? backoffUntil,
    bool clearBackoff = false,
    int? lastLatencyMs,
  }) => CacheDomainStats(
    domain: domain,
    cacheHits: cacheHits ?? this.cacheHits,
    staleHits: staleHits ?? this.staleHits,
    networkSuccesses: networkSuccesses ?? this.networkSuccesses,
    networkUnchanged: networkUnchanged ?? this.networkUnchanged,
    networkFailures: networkFailures ?? this.networkFailures,
    coalescedHits: coalescedHits ?? this.coalescedHits,
    throttledSkips: throttledSkips ?? this.throttledSkips,
    backoffSkips: backoffSkips ?? this.backoffSkips,
    lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
    lastErrorAt: lastErrorAt ?? this.lastErrorAt,
    backoffUntil: clearBackoff ? null : (backoffUntil ?? this.backoffUntil),
    lastLatencyMs: lastLatencyMs ?? this.lastLatencyMs,
  );
}

/// Mutable per-session, per-identity runtime state that survives provider
/// rebuilds/invalidation within the same app session.
class CacheRuntimeState {
  DateTime? backoffUntil;
  int consecutiveAutoFailures = 0;
  int unchangedStreak = 0;
  String? lastContentHash;
  DateTime? lastMutationAt;

  void resetBackoffAndStreak() {
    backoffUntil = null;
    consecutiveAutoFailures = 0;
    unchangedStreak = 0;
  }
}

/// Lightweight in-memory telemetry collector for cache hit rates, coalescing,
/// throttling, and failure backoff.
class CacheTelemetry {
  final Map<CacheDomain, CacheDomainStats> _stats = {};
  final Map<(CacheDomain, int?, int?), CacheRuntimeState> _runtimeStates = {};

  CacheRuntimeState runtimeStateFor(
    CacheDomain domain, {
    required int? ownerId,
    required int? userId,
  }) => _runtimeStates.putIfAbsent(
    (domain, ownerId, userId),
    CacheRuntimeState.new,
  );

  void clearRuntimeStateFor(CacheDomain domain) {
    _runtimeStates.removeWhere((key, _) => key.$1 == domain);
  }

  CacheDomainStats _ensure(CacheDomain domain) =>
      _stats.putIfAbsent(domain, () => CacheDomainStats(domain: domain));

  void recordHit(CacheDomain domain) {
    final s = _ensure(domain);
    _stats[domain] = s.copyWith(cacheHits: s.cacheHits + 1);
  }

  void recordStaleHit(CacheDomain domain) {
    final s = _ensure(domain);
    _stats[domain] = s.copyWith(staleHits: s.staleHits + 1);
  }

  void recordCoalesced(CacheDomain domain) {
    final s = _ensure(domain);
    _stats[domain] = s.copyWith(coalescedHits: s.coalescedHits + 1);
  }

  void recordThrottled(CacheDomain domain) {
    final s = _ensure(domain);
    _stats[domain] = s.copyWith(throttledSkips: s.throttledSkips + 1);
  }

  void recordBackoffSkip(CacheDomain domain) {
    final s = _ensure(domain);
    _stats[domain] = s.copyWith(backoffSkips: s.backoffSkips + 1);
  }

  void recordFetchSuccess(
    CacheDomain domain, {
    required DateTime at,
    required int latencyMs,
    bool unchanged = false,
  }) {
    final s = _ensure(domain);
    _stats[domain] = s.copyWith(
      networkSuccesses: s.networkSuccesses + 1,
      networkUnchanged: s.networkUnchanged + (unchanged ? 1 : 0),
      lastCheckedAt: at,
      lastLatencyMs: latencyMs,
      clearBackoff: true,
    );
  }

  void recordFetchFailure(
    CacheDomain domain, {
    required DateTime at,
    DateTime? backoffUntil,
  }) {
    final s = _ensure(domain);
    _stats[domain] = s.copyWith(
      networkFailures: s.networkFailures + 1,
      lastErrorAt: at,
      backoffUntil: backoffUntil,
    );
  }

  CacheDomainStats statsFor(CacheDomain domain) =>
      _stats[domain] ?? CacheDomainStats(domain: domain);

  Map<CacheDomain, CacheDomainStats> snapshot() => Map.unmodifiable(_stats);

  void reset() {
    _stats.clear();
    _runtimeStates.clear();
  }
}

final cacheTelemetryProvider = Provider<CacheTelemetry>((ref) {
  return CacheTelemetry();
});
