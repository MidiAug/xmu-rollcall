import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:xmu_rollcall/app/app_service_symbol.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';

import 'study_resource_models.dart';

IconData _iconForCategory(StudyResourceCategory category) => switch (category) {
  StudyResourceCategory.csAndSe => AppIcons.code,
  StudyResourceCategory.campusGeneral => AppIcons.serviceGuides,
  StudyResourceCategory.otherMajors => AppIcons.serviceStudyResources,
  StudyResourceCategory.templates => AppIcons.document,
  StudyResourceCategory.crossUniversity => AppIcons.bookmark,
  StudyResourceCategory.all ||
  StudyResourceCategory.favorites => AppIcons.serviceStudyResources,
};

/// R25-aligned open-source study repository card with semantic domain symbol,
/// neutral content tags, cached GitHub metadata, and direct tree/mirror actions.
class StudyResourceCard extends StatelessWidget {
  const StudyResourceCard({
    super.key,
    required this.item,
    required this.isFavorite,
    required this.matchesDepartment,
    required this.onToggleFavorite,
    required this.onBrowseTree,
    required this.onOpenAccelerated,
    this.meta,
  });

  final StudyResourceItem item;
  final StudyRepoMeta? meta;
  final bool isFavorite;
  final bool matchesDepartment;
  final VoidCallback onToggleFavorite;
  final VoidCallback onBrowseTree;
  final VoidCallback onOpenAccelerated;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final radius = BorderRadius.circular(AppRadii.service);
    final stars = meta?.stars ?? item.fallbackStars;
    final updatedLabel = formatStudyUpdatedAge(meta?.pushedAt);

    return AppGlassSurface(
      blur: 0,
      opacity: 1,
      cacheShadows: !kIsWeb && defaultTargetPlatform == TargetPlatform.windows,
      borderRadius: radius,
      child: AppHoverSurface(
        outlined: false,
        backgroundColor: Colors.transparent,
        borderRadius: radius,
        padding: const EdgeInsets.all(AppSpace.md),
        onTap: onBrowseTree,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppServiceSymbol(
                  icon: _iconForCategory(item.category),
                  size: 40,
                  tone: item.category.tone,
                ),
                const SizedBox(width: AppSpace.sm + 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppTruncatedText(
                        item.title,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontSize: 15,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: p.ink,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: AppSpace.xs + 2,
                        runSpacing: AppSpace.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            item.departmentLabel,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(fontSize: 12, color: p.muted),
                          ),
                          if (matchesDepartment)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: p.accentSoft,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '本院相关',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: p.primary,
                                    ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                AppIconButton(
                  tooltip: isFavorite ? '取消收藏' : '收藏资料库',
                  icon: Icon(
                    isFavorite ? AppIcons.starFill : AppIcons.star,
                    size: 18,
                    color: isFavorite ? p.warning : p.muted,
                  ),
                  onPressed: onToggleFavorite,
                ),
              ],
            ),
            const SizedBox(height: AppSpace.sm + 4),
            Text(
              item.summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontSize: 13,
                height: 1.45,
                color: p.inkBody,
              ),
            ),
            const SizedBox(height: AppSpace.sm + 2),
            Wrap(
              spacing: AppSpace.xs + 2,
              runSpacing: AppSpace.xs + 2,
              children: [
                for (final tag in item.contentTags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: p.pillMuted,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      tag,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: p.muted,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpace.md),
            Divider(height: 1, thickness: 1, color: p.divider),
            const SizedBox(height: AppSpace.sm + 2),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppTruncatedText(
                        item.fullName,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          color: p.subtle,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Wrap(
                        spacing: AppSpace.sm + 4,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (stars != null)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  AppIcons.starFill,
                                  size: 12,
                                  color: p.subtle,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  formatStudyStarCount(stars),
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        fontSize: 12,
                                        color: p.muted,
                                      ),
                                ),
                              ],
                            ),
                          Text(
                            updatedLabel,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(fontSize: 12, color: p.subtle),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                AppButton(
                  label: '浏览目录',
                  kind: AppButtonKind.secondary,
                  compact: true,
                  onPressed: onBrowseTree,
                ),
                const SizedBox(width: AppSpace.xs),
                AppIconButton(
                  tooltip: '加速打开网页',
                  icon: const Icon(AppIcons.externalLink, size: 17),
                  onPressed: onOpenAccelerated,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
