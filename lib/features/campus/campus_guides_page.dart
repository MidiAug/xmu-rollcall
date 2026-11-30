import 'package:flutter/material.dart';
import 'package:xmu_rollcall/app/app_page_routes.dart';
import 'package:xmu_rollcall/app/app_settings_glyph.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/app/app_service_tile.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/browser/campus_website.dart';
import 'campus_knowledge.dart';
import 'package:xmu_rollcall/features/academic/academic_progress_page.dart';
import 'campus_search_match.dart';

String campusGuideTopic(CampusGuide guide) {
  if (RegExp('学业|培养|学籍|毕业|学位|交流|科研|创新|就业').hasMatch(guide.category)) {
    return '学习与学业';
  }
  if (RegExp('网络|数字').hasMatch(guide.category)) return '账号与网络';
  if (RegExp('图书|学习空间').hasMatch(guide.category)) return '图书馆与自习';
  if (RegExp('交通|体育').hasMatch(guide.category)) return '交通与运动';
  if (RegExp('医疗|生活|住宿').hasMatch(guide.category)) return '住宿与生活';
  return '新生与校园资料';
}

const _topics = [
  (
    title: '学习与学业',
    preview: '转专业、学籍证明、交流与毕业',
    icon: AppIcons.document,
    glyph: AppSettingsGlyphKind.fileText,
  ),
  (
    title: '账号与网络',
    preview: '校园网、密码、邮箱与校外访问',
    icon: AppIcons.desktop,
    glyph: AppSettingsGlyphKind.globe,
  ),
  (
    title: '图书馆与自习',
    preview: '预约座位、研讨间与查找文献',
    icon: AppIcons.serviceGuides,
    glyph: AppSettingsGlyphKind.fileText,
  ),
  (
    title: '住宿与生活',
    preview: '校园卡、电费、报修与就医',
    icon: AppIcons.person,
    glyph: AppSettingsGlyphKind.user,
  ),
  (
    title: '交通与运动',
    preview: '校园班车、场馆与体育预约',
    icon: AppIcons.map,
    glyph: AppSettingsGlyphKind.mapPin,
  ),
  (
    title: '新生与校园资料',
    preview: '入学手册、常用网站与社区资料',
    icon: AppIcons.bookmark,
    glyph: AppSettingsGlyphKind.link,
  ),
];

const _guideRailWidth = 264.0;
const _guideRailMinWidth = 840.0;

AppSettingsGlyphKind _glyph(CampusGuide guide) =>
    _topics.firstWhere((e) => e.title == campusGuideTopic(guide)).glyph;

void _readGuide(BuildContext context, CampusGuide guide) =>
    AppPageRoutes.push(context, CampusGuidePage(guide: guide));

class CampusGuidesPage extends StatefulWidget {
  const CampusGuidesPage({super.key});
  @override
  State<CampusGuidesPage> createState() => _CampusGuidesPageState();
}

class _CampusGuidesPageState extends State<CampusGuidesPage> {
  final _query = TextEditingController();
  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.text.trim();
    final entries = campusGuides
        .where((e) => campusSearchMatches(query, e.searchText))
        .toList();
    return SubpageScaffold(
      title: '厦大指南',
      body: AppPageViewport(
        maxWidth: AppLayout.workspaceMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            AppSearchField(
              key: const ValueKey('guide-search-field'),
              controller: _query,
              hintText: '搜索问题，例如补办校园卡、申请学籍证明',
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpace.lg),
            if (query.isNotEmpty) ...[
              AppSectionHeading(child: Text('找到 ${entries.length} 个词条')),
              if (entries.isNotEmpty)
                _GuideEntries(entries: entries, showGlyph: true),
              if (entries.isEmpty)
                EmptyHint(
                  icon: AppIcons.search,
                  title: '没有找到相关词条',
                  detail: '试试校园卡、图书馆、证明等关键词',
                  action: AppButton(
                    label: '浏览全部主题',
                    kind: AppButtonKind.secondary,
                    onPressed: () => setState(_query.clear),
                  ),
                ),
            ] else ...[
              const AppSectionHeading(child: Text('常用查找')),
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.sm,
                children: [
                  for (final shortcut in const [
                    (id: 'card', title: '补办校园卡'),
                    (id: 'library-seat', title: '预约自习座位'),
                    (id: 'network', title: '连接校园网'),
                    (id: 'academic-student-certificates', title: '申请学籍证明'),
                  ])
                    AppButton(
                      label: shortcut.title,
                      kind: AppButtonKind.secondary,
                      compact: true,
                      onPressed: () => _readGuide(
                        context,
                        campusGuides.firstWhere((e) => e.id == shortcut.id),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpace.xl),
              const AppSectionHeading(child: Text('按主题浏览')),
              LayoutBuilder(
                builder: (context, bounds) {
                  final columns = bounds.maxWidth >= 600 ? 2 : 1;
                  final width =
                      (bounds.maxWidth - AppSpace.md * (columns - 1)) / columns;
                  return Wrap(
                    spacing: AppSpace.md,
                    runSpacing: AppSpace.md,
                    children: [
                      for (final topic in _topics)
                        SizedBox(
                          width: width,
                          child: AppServiceTile(
                            title: topic.title,
                            description: topic.preview,
                            icon: topic.icon,
                            compact: true,
                            onPressed: () => AppPageRoutes.push(
                              context,
                              CampusGuideTopicPage(topic: topic.title),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class CampusGuideTopicPage extends StatelessWidget {
  const CampusGuideTopicPage({super.key, required this.topic});
  final String topic;
  @override
  Widget build(BuildContext context) {
    final entries = campusGuides
        .where((e) => campusGuideTopic(e) == topic)
        .toList();
    return SubpageScaffold(
      title: topic,
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            for (final category in entries.map((e) => e.category).toSet()) ...[
              AppSectionHeading(child: Text(category)),
              _GuideEntries(
                entries: entries.where((e) => e.category == category).toList(),
                showGlyph: false,
              ),
              const SizedBox(height: AppSpace.lg),
            ],
          ],
        ),
      ),
    );
  }
}

class _GuideEntries extends StatelessWidget {
  const _GuideEntries({required this.entries, this.showGlyph = false});
  final List<CampusGuide> entries;
  final bool showGlyph;
  @override
  Widget build(BuildContext context) => SettingsSection(
    padTop: false,
    hasLeading: showGlyph,
    children: [
      for (final entry in entries)
        SettingsRow(
          leading: showGlyph ? AppSettingsGlyph(_glyph(entry)) : null,
          title: entry.title,
          truncateTitle: true,
          subtitle: entry.summary,
          subtitleMaxLines: 2,
          trailing: const Icon(AppIcons.right, size: 18),
          onTap: () => _readGuide(context, entry),
        ),
    ],
  );
}

class CampusGuidePage extends StatelessWidget {
  const CampusGuidePage({super.key, required this.guide});
  final CampusGuide guide;

  Future<void> _open(BuildContext context, String title, String url) =>
      openCampusWebsite(context, title: title, url: Uri.parse(url));

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final textTheme = Theme.of(context).textTheme;
    final touch = AppDensity.isTouch(context);
    final topic = campusGuideTopic(guide);
    final links = guide.links.where((e) => e.url != guide.serviceUrl).toList();
    final hasNativeProgress =
        guide.id == 'academic-progress' ||
        guide.id == 'academic-graduate-progress';
    final hasActions =
        hasNativeProgress || guide.serviceUrl != null || links.isNotEmpty;
    final related =
        (campusGuides
                .where(
                  (e) => e.id != guide.id && campusGuideTopic(e) == topic,
                )
                .toList()
              ..sort(
                (a, b) => (a.category == guide.category ? 0 : 1).compareTo(
                  b.category == guide.category ? 0 : 1,
                ),
              ))
            .take(3)
            .toList();

    Widget heading(String text, {bool first = false}) => Padding(
      padding: EdgeInsets.only(
        top: first ? AppSpace.lg : AppSpace.xl,
        bottom: AppSpace.md,
      ),
      child: Text(
        text,
        style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
    );

    Widget buildArticle({required bool hasRail}) {
      var firstSection = true;
      bool takeFirst() {
        final value = firstSection;
        firstSection = false;
        return value;
      }

      return Panel(
        padding: EdgeInsets.all(touch ? AppSpace.md : AppSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _GuideTopicCrumb(
                  topic: topic,
                  onTap: () => AppPageRoutes.push(
                    context,
                    CampusGuideTopicPage(topic: topic),
                  ),
                ),
                if (guide.community) const AppStatusBadge('社区资料'),
              ],
            ),
            const SizedBox(height: AppSpace.sm),
            Text(
              guide.summary,
              style: textTheme.bodyLarge?.copyWith(
                height: 1.65,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            Text(
              guide.audience,
              style: textTheme.bodySmall?.copyWith(color: p.muted, height: 1.5),
            ),
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.lg),
              child: Divider(height: 1, thickness: 1, color: p.divider),
            ),
            if (!hasRail && hasActions) ...[
              const SizedBox(height: AppSpace.lg),
              _GuideActionCard(
                guide: guide,
                links: links,
                hasNativeProgress: hasNativeProgress,
                fullWidthButtons: false,
                embedded: true,
                onOpen: _open,
              ),
            ],
            if (guide.facts.isNotEmpty) ...[
              heading(guide.factsTitle, first: takeFirst()),
              _GuideFactsStrip(facts: guide.facts),
            ],
            if (guide.steps.isNotEmpty) ...[
              heading(
                guide.stepsTitle ??
                    (guide.kind == CampusGuideKind.service ? '使用步骤' : '办理步骤'),
                first: takeFirst(),
              ),
              for (var index = 0; index < guide.steps.length; index++)
                Padding(
                  padding: EdgeInsets.only(top: index == 0 ? 0 : AppSpace.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: AppIconSurface(
                          size: 28,
                          child: Text(
                            '${index + 1}',
                            style: textTheme.labelMedium?.copyWith(
                              color: p.primary,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpace.md),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            guide.steps[index],
                            style: textTheme.bodyMedium?.copyWith(height: 1.7),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            for (final section in guide.sections) ...[
              heading(section.title, first: takeFirst()),
              for (var i = 0; i < section.paragraphs.length; i++)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 0 : AppSpace.sm),
                  child: Text(
                    section.paragraphs[i],
                    style: textTheme.bodyMedium?.copyWith(height: 1.7),
                  ),
                ),
            ],
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xl),
              child: Divider(height: 1, thickness: 1, color: p.divider),
            ),
            const SizedBox(height: AppSpace.sm),
            AppDisclosure(
              title: '来源与核对信息',
              headerKey: const ValueKey('guide-source-disclosure'),
              headerPadding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
              contentPadding: EdgeInsets.zero,
              children: [
                Text(
                  '来源 ${guide.source}',
                  style: textTheme.bodySmall?.copyWith(
                    color: p.muted,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                Text(
                  '核对日期 ${guide.checkedAt}',
                  style: textTheme.bodySmall?.copyWith(color: p.muted),
                ),
                const SizedBox(height: AppSpace.sm),
                Align(
                  alignment: Alignment.centerRight,
                  child: AppButton(
                    key: const ValueKey('guide-original-link'),
                    label: guide.community ? '查看社区原文' : '查看官方原文',
                    kind: AppButtonKind.quiet,
                    compact: true,
                    icon: AppIcons.externalLink,
                    onPressed: () =>
                        _open(context, guide.title, guide.sourceUrl),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return SubpageScaffold(
      title: guide.title,
      body: AppPageViewport(
        maxWidth: AppLayout.workspaceMaxWidth,
        builder: (context, insets) => LayoutBuilder(
          builder: (context, bounds) {
            final hasRail =
                !touch &&
                bounds.maxWidth - insets.horizontal >= _guideRailMinWidth &&
                MediaQuery.textScalerOf(context).scale(1) <= 1.2;
            final showRail = hasRail && (hasActions || related.isNotEmpty);
            final outerPadding = touch
                ? const EdgeInsets.symmetric(
                    horizontal: AppSpace.md,
                    vertical: AppSpace.md,
                  )
                : EdgeInsets.all(AppSpace.pageXOf(context));
            return ListView(
              padding: insets + outerPadding,
              children: [
                if (showRail)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: buildArticle(hasRail: true)),
                      const SizedBox(width: AppSpace.xl),
                      SizedBox(
                        width: _guideRailWidth,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (hasActions)
                              _GuideActionCard(
                                guide: guide,
                                links: links,
                                hasNativeProgress: hasNativeProgress,
                                fullWidthButtons: true,
                                embedded: false,
                                onOpen: _open,
                              ),
                            if (hasActions && related.isNotEmpty)
                              const SizedBox(height: AppSpace.lg),
                            if (related.isNotEmpty)
                              _GuideRelatedRail(entries: related),
                          ],
                        ),
                      ),
                    ],
                  )
                else ...[
                  buildArticle(hasRail: false),
                  if (related.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.xl),
                    const AppSectionHeading(child: Text('相关词条')),
                    _GuideEntries(entries: related, showGlyph: false),
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _GuideTopicCrumb extends StatelessWidget {
  const _GuideTopicCrumb({required this.topic, required this.onTap});
  final String topic;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final textTheme = Theme.of(context).textTheme;
    return AppHoverSurface(
      outlined: false,
      quiet: true,
      backgroundColor: Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadii.control),
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            topic,
            style: textTheme.labelLarge?.copyWith(
              color: p.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          Icon(AppIcons.right, size: 15, color: p.primary),
        ],
      ),
    );
  }
}

class _GuideFactsStrip extends StatelessWidget {
  const _GuideFactsStrip({required this.facts});
  final List<CampusGuideFact> facts;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final textTheme = Theme.of(context).textTheme;
    final allShort = facts.every((f) => f.value.length <= 26);
    return Container(
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: p.isDark ? p.controlSurface : p.insetSurface,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: p.divider),
      ),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final columns =
              facts.length == 3 && allShort && bounds.maxWidth >= 480
              ? 3
              : facts.length >= 2 && bounds.maxWidth >= 420
              ? 2
              : 1;
          final cellWidth =
              (bounds.maxWidth - AppSpace.md * (columns - 1)) / columns;
          return Wrap(
            spacing: AppSpace.md,
            runSpacing: AppSpace.md,
            children: [
              for (var i = 0; i < facts.length; i++)
                SizedBox(
                  width:
                      columns == 2 && facts.length.isOdd && i == facts.length - 1
                      ? bounds.maxWidth
                      : cellWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        facts[i].label,
                        style: textTheme.bodySmall?.copyWith(color: p.muted),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        facts[i].value,
                        style: textTheme.bodyMedium?.copyWith(
                          height: 1.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _GuideActionCard extends StatelessWidget {
  const _GuideActionCard({
    required this.guide,
    required this.links,
    required this.hasNativeProgress,
    required this.fullWidthButtons,
    required this.embedded,
    required this.onOpen,
  });

  final CampusGuide guide;
  final List<CampusGuideLink> links;
  final bool hasNativeProgress;
  final bool fullWidthButtons;
  final bool embedded;
  final Future<void> Function(BuildContext context, String title, String url)
  onOpen;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final textTheme = Theme.of(context).textTheme;
    final hasPrimaryButton = hasNativeProgress || guide.serviceUrl != null;
    final title = hasPrimaryButton ? '办理入口' : '快捷入口';

    Widget wrapButton(Widget child) => fullWidthButtons
        ? SizedBox(width: double.infinity, child: child)
        : child;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: (embedded ? textTheme.titleMedium : textTheme.labelLarge)
              ?.copyWith(
                color: embedded ? null : p.muted,
                fontWeight: FontWeight.w600,
              ),
        ),
        if (hasPrimaryButton) ...[
          const SizedBox(height: AppSpace.md),
          if (fullWidthButtons) ...[
            if (hasNativeProgress)
              wrapButton(
                AppButton(
                  label: '查看我的培养进度',
                  onPressed: () => AppPageRoutes.push(
                    context,
                    const AcademicProgressPage(),
                  ),
                ),
              ),
            if (hasNativeProgress && guide.serviceUrl != null)
              const SizedBox(height: AppSpace.sm),
            if (guide.serviceUrl != null)
              wrapButton(
                AppButton(
                  label: guide.serviceTitle ?? '进入平台',
                  icon: AppIcons.externalLink,
                  kind: hasNativeProgress
                      ? AppButtonKind.secondary
                      : AppButtonKind.primary,
                  onPressed: () => onOpen(
                    context,
                    guide.serviceTitle ?? guide.title,
                    guide.serviceUrl!,
                  ),
                ),
              ),
          ] else
            Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.sm,
              children: [
                if (hasNativeProgress)
                  AppButton(
                    label: '查看我的培养进度',
                    onPressed: () => AppPageRoutes.push(
                      context,
                      const AcademicProgressPage(),
                    ),
                  ),
                if (guide.serviceUrl != null)
                  AppButton(
                    label: guide.serviceTitle ?? '进入平台',
                    icon: AppIcons.externalLink,
                    kind: hasNativeProgress
                        ? AppButtonKind.secondary
                        : AppButtonKind.primary,
                    onPressed: () => onOpen(
                      context,
                      guide.serviceTitle ?? guide.title,
                      guide.serviceUrl!,
                    ),
                  ),
              ],
            ),
        ],
        if (links.isNotEmpty) ...[
          SizedBox(height: hasPrimaryButton ? AppSpace.md : AppSpace.sm),
          for (var i = 0; i < links.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpace.sm),
            _GuideActionLink(
              link: links[i],
              onTap: () => onOpen(context, links[i].title, links[i].url),
            ),
          ],
        ],
      ],
    );

    if (embedded) return content;
    return Panel(
      inset: true,
      padding: const EdgeInsets.all(AppSpace.md),
      child: content,
    );
  }
}

class _GuideActionLink extends StatelessWidget {
  const _GuideActionLink({required this.link, required this.onTap});
  final CampusGuideLink link;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final textTheme = Theme.of(context).textTheme;
    return AppHoverSurface(
      backgroundColor: p.isDark ? p.controlSurface : p.surface,
      borderRadius: BorderRadius.circular(AppRadii.control),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  link.title,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (link.detail.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    link.detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: p.muted,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Icon(AppIcons.externalLink, size: 16, color: p.muted),
        ],
      ),
    );
  }
}

class _GuideRelatedRail extends StatelessWidget {
  const _GuideRelatedRail({required this.entries});
  final List<CampusGuide> entries;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: AppSpace.xs,
            bottom: AppSpace.xs,
          ),
          child: Text(
            '也可以查',
            style: textTheme.labelLarge?.copyWith(
              color: p.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        for (final entry in entries)
          AppHoverSurface(
            outlined: false,
            quiet: true,
            backgroundColor: Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadii.control),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.xs,
              vertical: AppSpace.sm,
            ),
            onTap: () => _readGuide(context, entry),
            child: Row(
              children: [
                Expanded(
                  child: AppTruncatedText(
                    entry.title,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Icon(AppIcons.right, size: 16, color: p.muted),
              ],
            ),
          ),
      ],
    );
  }
}
