import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_page_routes.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';

import 'agenda_models.dart';
import 'agenda_page.dart';
import 'agenda_providers.dart';

/// Restrained R25 capsule nudge bar for imminent deadlines and alerts.
/// Returns [SizedBox.shrink] when there are no urgent items.
class AgendaNudgeBar extends ConsumerWidget {
  const AgendaNudgeBar({
    super.key,
    this.onTap,
    this.padding = EdgeInsets.zero,
  });

  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nudges = ref.watch(agendaNudgesProvider);
    if (nudges.isEmpty) return const SizedBox.shrink();

    final primary = nudges.first;
    final extraCount = nudges.length - 1;
    final p = AppPalette.of(context);
    final radius = BorderRadius.circular(25);
    final accent = primary.urgent ? p.danger : p.primary;
    final badgeSurface = primary.urgent ? p.dangerSoft : p.accentSoft;
    final icon = switch (primary.kind) {
      AgendaItemKind.homeworkDue => AppIcons.homework,
      AgendaItemKind.exam => AppIcons.serviceExams,
      AgendaItemKind.alert => AppIcons.battery,
      AgendaItemKind.lecture => AppIcons.serviceLectures,
      AgendaItemKind.classSession => AppIcons.calendar,
    };

    void handleTap() {
      if (onTap != null) {
        onTap!();
        return;
      }
      AppPageRoutes.push(context, const AgendaPage());
    }

    return Padding(
      padding: padding,
      child: AppGlassSurface(
        blur: 0,
        opacity: 1,
        cacheShadows: !kIsWeb && defaultTargetPlatform == TargetPlatform.windows,
        borderRadius: radius,
        child: AppHoverSurface(
          outlined: false,
          backgroundColor: Colors.transparent,
          borderRadius: radius,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          onTap: handleTap,
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: badgeSurface,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 15, color: accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: AppTruncatedText(
                        primary.title,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                        ),
                      ),
                    ),
                    if (primary.detail.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        primary.detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: primary.urgent ? p.danger : p.muted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (extraCount > 0) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.pillMuted,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '+$extraCount',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: p.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              Icon(AppIcons.right, size: 16, color: p.muted),
            ],
          ),
        ),
      ),
    );
  }
}
