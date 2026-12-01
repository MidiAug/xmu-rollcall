import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';

import 'announcement_models.dart';
import 'announcement_service.dart';

/// User dismissed state — excluded from remote cache clearing.
const announcementPrefsPrefix = 'announcements_prefs_v1_';
const _dismissedKey = '${announcementPrefsPrefix}dismissed';

/// Remote check metadata — registered under [CacheDomain.announcements].
const announcementCachePrefix = 'announcements_v1_';
const _etagKey = '${announcementCachePrefix}etag';
const _lastCheckKey = '${announcementCachePrefix}last_check';

final announcementServiceProvider = Provider<AnnouncementService>(
  (ref) => AnnouncementService(),
);

final announcementAppVersionProvider = FutureProvider<String>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return info.version;
  } catch (_) {
    return '0.0.0';
  }
});

@immutable
class AnnouncementState {
  const AnnouncementState({this.pending, this.checking = false});

  final AppAnnouncement? pending;
  final bool checking;

  AnnouncementState copyWith({
    AppAnnouncement? pending,
    bool clearPending = false,
    bool? checking,
  }) => AnnouncementState(
    pending: clearPending ? null : (pending ?? this.pending),
    checking: checking ?? this.checking,
  );
}

final announcementControllerProvider =
    StateNotifierProvider<AnnouncementController, AnnouncementState>(
      (ref) => AnnouncementController(ref),
    );

class AnnouncementController extends StateNotifier<AnnouncementState> {
  AnnouncementController(this._ref) : super(const AnnouncementState());

  final Ref _ref;

  String get _currentPlatform {
    if (kIsWeb) return 'web';
    if (Platform.isWindows) return 'windows';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isLinux) return 'linux';
    return 'unknown';
  }

  /// Checks for new unread announcements respecting the cooldown window.
  Future<AppAnnouncement?> check({bool force = false}) async {
    if (state.checking) return state.pending;
    final clock = _ref.read(cacheClockProvider);
    final now = clock();
    final prefs = await SharedPreferences.getInstance();

    if (!force) {
      final lastRaw = prefs.getString(_lastCheckKey);
      final last = DateTime.tryParse(lastRaw ?? '');
      if (last != null &&
          now.difference(last) < CachePolicy.announcementCheckInterval) {
        return state.pending;
      }
    }

    state = state.copyWith(checking: true);
    try {
      final etag = force ? null : prefs.getString(_etagKey);
      final result = await _ref
          .read(announcementServiceProvider)
          .fetchLatest(etag: etag);
      await prefs.setString(_lastCheckKey, now.toIso8601String());
      if (result == null || result.notModified) {
        return state.pending;
      }
      if (result.etag != null && result.etag!.isNotEmpty) {
        await prefs.setString(_etagKey, result.etag!);
      }
      final dismissed = _readDismissed(prefs);
      final version = await _ref.read(announcementAppVersionProvider.future);
      AppAnnouncement? candidate;
      for (final item in result.items) {
        if (!item.matches(
          platform: _currentPlatform,
          appVersion: version,
          now: now,
        )) {
          continue;
        }
        final seenRev = dismissed[item.id] ?? 0;
        if (item.revision > seenRev) {
          candidate = item;
          break;
        }
      }
      if (mounted) {
        state = state.copyWith(
          pending: candidate,
          clearPending: candidate == null,
        );
      }
      return candidate;
    } finally {
      if (mounted) {
        state = state.copyWith(checking: false);
      }
    }
  }

  Future<void> markDismissed(AppAnnouncement item) async {
    final prefs = await SharedPreferences.getInstance();
    final dismissed = _readDismissed(prefs);
    dismissed[item.id] = item.revision;
    await prefs.setString(_dismissedKey, jsonEncode(dismissed));
    if (mounted && state.pending?.id == item.id) {
      state = state.copyWith(clearPending: true);
    }
  }

  Map<String, int> _readDismissed(SharedPreferences prefs) {
    final raw = prefs.getString(_dismissedKey);
    if (raw == null || raw.isEmpty) return <String, int>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return <String, int>{
          for (final entry in decoded.entries)
            if (entry.key is String && entry.value is num)
              entry.key as String: (entry.value as num).toInt(),
        };
      }
    } catch (_) {}
    return <String, int>{};
  }
}
