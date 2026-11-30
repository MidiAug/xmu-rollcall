import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';

/// Cross-module cache invalidation event encoding dependency edges.
class CacheInvalidationEvent {
  const CacheInvalidationEvent({
    required this.domains,
    this.scopeKey,
    this.bypassThrottle = false,
    this.refreshActive = true,
    this.reason,
  });

  final Set<CacheDomain> domains;
  final String? scopeKey;
  final bool bypassThrottle;
  final bool refreshActive;
  final String? reason;

  /// Recharging electricity affects electricity balance, campus card balance,
  /// and life-service summary snapshots.
  factory CacheInvalidationEvent.electricityPaid() =>
      const CacheInvalidationEvent(
        domains: {
          CacheDomain.electricity,
          CacheDomain.campusCard,
          CacheDomain.lifeService,
        },
        bypassThrottle: true,
        reason: 'electricity_paid',
      );

  /// Changing or saving dorm room bindings invalidates electricity readings.
  factory CacheInvalidationEvent.dormRoomChanged() =>
      const CacheInvalidationEvent(
        domains: {CacheDomain.electricity},
        bypassThrottle: true,
        refreshActive: false,
        reason: 'dorm_room_changed',
      );

  /// Mutating campus card state updates dependent life-service summaries.
  factory CacheInvalidationEvent.campusCardMutated() =>
      const CacheInvalidationEvent(
        domains: {CacheDomain.campusCard, CacheDomain.lifeService},
        bypassThrottle: true,
        reason: 'campus_card_mutated',
      );

  factory CacheInvalidationEvent.logisticsMutated() =>
      const CacheInvalidationEvent(
        domains: {CacheDomain.logistics},
        bypassThrottle: true,
        reason: 'logistics_mutated',
      );

  factory CacheInvalidationEvent.classroomMutated() =>
      const CacheInvalidationEvent(
        domains: {CacheDomain.classrooms},
        bypassThrottle: true,
        reason: 'classroom_mutated',
      );

  factory CacheInvalidationEvent.lectureAuthorized() =>
      const CacheInvalidationEvent(
        domains: {CacheDomain.lectures},
        bypassThrottle: true,
        reason: 'lecture_authorized',
      );

  factory CacheInvalidationEvent.homeworkMutated({String? scopeKey}) =>
      CacheInvalidationEvent(
        domains: const {CacheDomain.homework},
        scopeKey: scopeKey,
        reason: 'homework_mutated',
      );

  factory CacheInvalidationEvent.taScoreSaved({String? scopeKey}) =>
      CacheInvalidationEvent(
        domains: const {CacheDomain.taGrading},
        scopeKey: scopeKey,
        bypassThrottle: true,
        reason: 'ta_score_saved',
      );

  /// Emitted on explicit "clear cache" actions; providers are invalidated
  /// rather than immediately re-fetched.
  factory CacheInvalidationEvent.explicitClearAll() => CacheInvalidationEvent(
    domains: CacheDomain.values.toSet(),
    bypassThrottle: true,
    refreshActive: false,
    reason: 'explicit_clear_all',
  );
}

/// Broadcast event bus for cross-platform cache invalidation.
class CacheInvalidationBus {
  final StreamController<CacheInvalidationEvent> _controller =
      StreamController<CacheInvalidationEvent>.broadcast();
  final Map<CacheDomain, int> _revisions = {};
  bool _disposed = false;

  void emit(CacheInvalidationEvent event) {
    if (_disposed) return;
    for (final domain in event.domains) {
      _revisions[domain] = (_revisions[domain] ?? 0) + 1;
    }
    if (!_controller.isClosed) {
      _controller.add(event);
    }
  }

  Stream<CacheInvalidationEvent> streamFor(CacheDomain domain) =>
      _controller.stream.where((event) => event.domains.contains(domain));

  int revisionFor(CacheDomain domain) => _revisions[domain] ?? 0;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _controller.close();
  }
}

final cacheInvalidationBusProvider = Provider<CacheInvalidationBus>((ref) {
  final bus = CacheInvalidationBus();
  ref.onDispose(bus.dispose);
  return bus;
});
