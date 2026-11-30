import 'dart:convert';
import 'package:xmu_rollcall/core/cache/cache_revisions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'lecture_provider.dart';
import 'lecture_requirement_provider.dart';

/// Directory summaries never log in or fan out to the lecture/academic servers.
final cachedLectureSummaryProvider =
    FutureProvider.autoDispose<({int? success, int? required})>((ref) async {
      ref.watch(lectureCacheRevisionProvider);
      final identity = ref.watch(browserIdentityProvider);
      if (identity.userId == null) return (success: null, required: null);
      final p = await SharedPreferences.getInstance();
      int? success, required;
      try {
        final raw = p.getString(lectureCacheKey(identity));
        if (raw != null) {
          final page = lectureMap(lectureMap(raw)['page']);
          success = LecturePage.fromCache(page).successCount;
        }
        final plan = p.getString(lectureRequirementKey(identity));
        if (plan != null) {
          required = LectureRequirement.fromJson(
            Map<String, dynamic>.from(jsonDecode(plan) as Map),
          ).minimum;
        }
      } on FormatException {
        /* Missing data stays unknown, never zero. */
      } on TypeError {
        /* Cache from an older app. */
      }
      return (success: success, required: required);
    });

class LectureProgressTrailing extends ConsumerWidget {
  const LectureProgressTrailing({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(cachedLectureSummaryProvider);
    final value = state.valueOrNull;
    final success = value?.success, required = value?.required;
    if (success == null) return const SizedBox.shrink();
    final p = AppPalette.of(context);
    final done = required != null && success >= required;
    final base = AppTypography.caption.copyWith(
      fontSize: 12.5,
      height: 1.25,
      color: p.muted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              '$success',
              style: base.copyWith(
                fontSize: 15.5,
                color: done ? p.success : p.ink,
                fontWeight: FontWeight.w600,
                height: 1.1,
              ),
            ),
            if (required != null)
              Text('/$required', style: base.copyWith(height: 1.1)),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          done ? '已达标' : '场次',
          style: base.copyWith(
            fontSize: 10.5,
            height: 1.15,
            color: done ? p.success : p.subtle,
          ),
        ),
      ],
    );
  }
}
