import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_page_routes.dart';
import 'package:xmu_rollcall/app/app_toast.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/browser/campus_website.dart';

import 'notice_models.dart';
import 'notice_providers.dart';
import 'notice_sources.dart';

const _splitPaneBreakpoint = 860.0;

enum _NoticeScopeFilter { all, university, college }

/// Public university & college notice aggregator with adaptive split-pane
/// reading on desktop (>=860px) and detail page navigation on mobile/narrow.
class NoticesPage extends ConsumerStatefulWidget {
  const NoticesPage({super.key, this.initialQuery = '', this.embedded = false});

  final String initialQuery;
  final bool embedded;

  @override
  ConsumerState<NoticesPage> createState() => _NoticesPageState();
}

class _NoticesPageState extends ConsumerState<NoticesPage> {
  late final TextEditingController _searchController;
  _NoticeScopeFilter _scope = _NoticeScopeFilter.all;
  String? _selectedNoticeId;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.initialQuery);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _handleRefresh() async {
    final outcome = await ref
        .read(campusNoticesProvider.notifier)
        .refresh(manual: true);
    if (!mounted) return;
    switch (outcome) {
      case NoticeRefreshOutcome.updated:
        AppToast.show(context, '校内通知已更新');
      case NoticeRefreshOutcome.throttled:
        AppToast.show(context, '刚刚刷新过，请稍后再试');
      case NoticeRefreshOutcome.partialFailure:
        AppToast.show(context, '部分通知源暂不可达，已显示其余内容');
      case NoticeRefreshOutcome.failed:
        AppToast.show(context, '通知获取失败，请检查网络连接');
    }
  }

  Future<void> _openSourceManager() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => const _NoticeSourceManagerDialog(),
    );
  }

  List<CampusNoticeItem> _filterItems(List<CampusNoticeItem> all) {
    final query = _searchController.text.trim().toLowerCase();
    return all
        .where((item) {
          if (_scope != _NoticeScopeFilter.all) {
            final source = noticeSourceById(item.sourceId);
            final expected = _scope == _NoticeScopeFilter.university
                ? NoticeSourceCategory.university
                : NoticeSourceCategory.college;
            if (source?.category != expected) return false;
          }
          if (query.isEmpty) return true;
          if (item.title.toLowerCase().contains(query)) return true;
          if (item.sourceTitle.toLowerCase().contains(query)) return true;
          return item.tags.any((t) => t.toLowerCase().contains(query));
        })
        .toList(growable: false);
  }

  void _openNotice(CampusNoticeItem item, {required bool wide}) {
    if (wide) {
      setState(() => _selectedNoticeId = item.id);
      return;
    }
    AppPageRoutes.push(context, NoticeDetailPage(notice: item));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(campusNoticesProvider);
    final subscribedIds = ref.watch(noticeSubscribedSourcesProvider);
    final filtered = _filterItems(state.items);
    final p = AppPalette.of(context);

    final actions = [
      AppIconButton(
        tooltip: '订阅源管理',
        icon: const Icon(AppIcons.filter),
        onPressed: _openSourceManager,
      ),
      AppIconButton(
        tooltip: '刷新通知',
        icon: const Icon(AppIcons.refresh),
        onPressed: state.refreshing ? null : _handleRefresh,
      ),
    ];

    final body = AppPageViewport(
        maxWidth: AppLayout.workspaceMaxWidth,
        builder: (context, insets) => LayoutBuilder(
          builder: (context, bounds) {
            final wide = bounds.maxWidth >= _splitPaneBreakpoint;
            final padX = AppSpace.pageXOf(context);
            final outerPadding = EdgeInsets.fromLTRB(
              insets.left + padX,
              AppSpace.md,
              insets.right + padX,
              insets.bottom + AppSpace.md,
            );

            CampusNoticeItem? selected;
            if (wide && filtered.isNotEmpty) {
              selected = filtered.firstWhere(
                (e) => e.id == _selectedNoticeId,
                orElse: () => filtered.first,
              );
            }

            final filterBar = _buildFilterBar(wide: wide);
            final errorBanner = state.sourceErrors.isEmpty
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: AppSpace.sm),
                    child: Panel(
                      inset: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.sm,
                        vertical: AppSpace.xs,
                      ),
                      child: Row(
                        children: [
                          Icon(AppIcons.info, size: 16, color: p.warning),
                          const SizedBox(width: AppSpace.xs),
                          Expanded(
                            child: Text(
                              '部分官网暂不可达：${state.sourceErrors.values.join('，')}',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: p.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );

            if (wide) {
              return Padding(
                padding: outerPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.embedded)
                      Row(
                        children: [
                          Expanded(child: filterBar),
                          const SizedBox(width: AppSpace.xs),
                          ...actions,
                        ],
                      )
                    else
                      filterBar,
                    ?errorBanner,
                    const SizedBox(height: AppSpace.md),
                    Expanded(
                      child: _buildWideBody(
                        state: state,
                        filtered: filtered,
                        selected: selected,
                        subscribedCount: subscribedIds.length,
                      ),
                    ),
                  ],
                ),
              );
            }

            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    outerPadding.left,
                    outerPadding.top,
                    outerPadding.right,
                    AppSpace.sm,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildFilterBar(
                          wide: false,
                          embeddedActions: widget.embedded ? actions : null,
                        ),
                        ?errorBanner,
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    outerPadding.left,
                    0,
                    outerPadding.right,
                    outerPadding.bottom,
                  ),
                  sliver: _buildNarrowSliver(
                    state: state,
                    filtered: filtered,
                    subscribedCount: subscribedIds.length,
                  ),
                ),
              ],
            );
          },
        ),
      );
    if (widget.embedded) return body;
    return SubpageScaffold(
      title: '校内通知',
      actions: actions,
      body: body,
    );
  }

  Widget _buildFilterBar({
    required bool wide,
    List<Widget>? embeddedActions,
  }) {
    final searchField = AppSearchField(
      key: const ValueKey('notices-search-field'),
      hintText: '搜索通知标题、来源或关键词',
      controller: _searchController,
      compact: wide,
      onChanged: (_) => setState(() {}),
    );

    final segment = AppSegmentedControl<_NoticeScopeFilter>(
      key: const ValueKey('notices-scope-segment'),
      value: _scope,
      expanded: !wide,
      compact: wide,
      trackOnTouch: true,
      onChanged: (next) => setState(() => _scope = next),
      segments: const [
        AppSegment(value: _NoticeScopeFilter.all, label: '全部'),
        AppSegment(value: _NoticeScopeFilter.university, label: '校级'),
        AppSegment(value: _NoticeScopeFilter.college, label: '学院'),
      ],
    );

    if (wide) {
      return Row(
        children: [
          Expanded(child: searchField),
          const SizedBox(width: AppSpace.sm),
          segment,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (embeddedActions != null)
          Row(
            children: [
              Expanded(child: searchField),
              const SizedBox(width: AppSpace.xs),
              ...embeddedActions,
            ],
          )
        else
          searchField,
        const SizedBox(height: AppSpace.sm),
        segment,
      ],
    );
  }

  Widget _buildWideBody({
    required CampusNoticesState state,
    required List<CampusNoticeItem> filtered,
    required CampusNoticeItem? selected,
    required int subscribedCount,
  }) {
    if (state.loading && state.items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (filtered.isEmpty) {
      return Panel(
        outlined: true,
        child: _buildEmptyState(
          hasQuery:
              _searchController.text.trim().isNotEmpty ||
              _scope != _NoticeScopeFilter.all,
          subscribedCount: subscribedCount,
        ),
      );
    }

    final p = AppPalette.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 5,
          child: Panel(
            outlined: true,
            padding: EdgeInsets.zero,
            child: ListView.separated(
              itemCount: filtered.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, thickness: 1, color: p.divider),
              itemBuilder: (context, index) {
                final item = filtered[index];
                return _NoticeListRow(
                  item: item,
                  selected: selected?.id == item.id,
                  onTap: () => _openNotice(item, wide: true),
                );
              },
            ),
          ),
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          flex: 6,
          child: Panel(
            key: const ValueKey('notices-reader-pane'),
            outlined: true,
            padding: EdgeInsets.zero,
            child: selected == null
                ? const EmptyHint(icon: AppIcons.document, title: '选择一条通知查看正文')
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpace.lg),
                    child: _NoticeReaderPane(notice: selected),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildNarrowSliver({
    required CampusNoticesState state,
    required List<CampusNoticeItem> filtered,
    required int subscribedCount,
  }) {
    if (state.loading && state.items.isEmpty) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (filtered.isEmpty) {
      return SliverToBoxAdapter(
        child: Panel(
          outlined: true,
          child: _buildEmptyState(
            hasQuery:
                _searchController.text.trim().isNotEmpty ||
                _scope != _NoticeScopeFilter.all,
            subscribedCount: subscribedCount,
          ),
        ),
      );
    }

    final p = AppPalette.of(context);
    return SliverToBoxAdapter(
      child: Panel(
        outlined: true,
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < filtered.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: p.divider),
              _NoticeListRow(
                item: filtered[i],
                selected: false,
                showChevron: true,
                onTap: () => _openNotice(filtered[i], wide: false),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState({
    required bool hasQuery,
    required int subscribedCount,
  }) {
    if (hasQuery) {
      return EmptyHint(
        icon: AppIcons.search,
        title: '没有匹配的通知',
        detail: '试试更换关键词，或切换回全部分类查看',
        action: AppButton(
          label: '重置筛选',
          kind: AppButtonKind.secondary,
          compact: true,
          onPressed: () {
            _searchController.clear();
            setState(() => _scope = _NoticeScopeFilter.all);
          },
        ),
      );
    }
    return EmptyHint(
      icon: AppIcons.notification,
      title: '暂无可显示的通知',
      detail: '当前已关注 $subscribedCount 个公开通知源，可尝试刷新或调整订阅源',
      action: AppButton(
        label: '立即刷新',
        kind: AppButtonKind.primary,
        compact: true,
        onPressed: _handleRefresh,
      ),
    );
  }
}

/// Mobile / narrow-screen notice reading page.
class NoticeDetailPage extends StatelessWidget {
  const NoticeDetailPage({super.key, required this.notice});

  final CampusNoticeItem notice;

  @override
  Widget build(BuildContext context) {
    return SubpageScaffold(
      title: '通知详情',
      body: AppPageViewport(
        maxWidth: AppLayout.contentMaxWidth,
        builder: (context, insets) {
          final padX = AppSpace.pageXOf(context);
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              insets.left + padX,
              AppSpace.md,
              insets.right + padX,
              insets.bottom + AppSpace.xl,
            ),
            child: Panel(
              outlined: true,
              padding: const EdgeInsets.all(AppSpace.lg),
              child: _NoticeReaderPane(notice: notice),
            ),
          );
        },
      ),
    );
  }
}

class _NoticeListRow extends StatefulWidget {
  const _NoticeListRow({
    required this.item,
    required this.selected,
    required this.onTap,
    this.showChevron = false,
  });

  final CampusNoticeItem item;
  final bool selected;
  final VoidCallback onTap;
  final bool showChevron;

  @override
  State<_NoticeListRow> createState() => _NoticeListRowState();
}

class _NoticeListRowState extends State<_NoticeListRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final item = widget.item;
    final bg = widget.selected
        ? p.selected
        : _hovered
        ? p.hover
        : Colors.transparent;

    return Focus(
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: AppMotion.instant,
            curve: AppMotion.instantCurve,
            decoration: BoxDecoration(
              color: bg,
              border: _focused ? Border.all(color: p.focus, width: 1.5) : null,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppTruncatedText(
                        item.title,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: widget.selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: p.ink,
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      Wrap(
                        spacing: AppSpace.xs,
                        runSpacing: AppSpace.xxs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          AppStatusBadge(
                            item.sourceTitle,
                            tone: AppStatusTone.neutral,
                          ),
                          if (item.formattedDate.isNotEmpty)
                            Text(
                              item.formattedDate,
                              style: Theme.of(
                                context,
                              ).textTheme.bodySmall?.copyWith(color: p.muted),
                            ),
                          for (final tag in item.tags.take(3))
                            AppStatusBadge(
                              tag,
                              tone: tag == '截止'
                                  ? AppStatusTone.warning
                                  : AppStatusTone.accent,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (widget.showChevron) ...[
                  const SizedBox(width: AppSpace.xs),
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(AppIcons.right, size: 16, color: p.subtle),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NoticeReaderPane extends ConsumerWidget {
  const _NoticeReaderPane({required this.notice});

  final CampusNoticeItem notice;

  Future<void> _openOriginal(BuildContext context) async {
    final uri = notice.uri;
    if (uri == null) {
      AppToast.show(context, '通知链接无效');
      return;
    }
    await openCampusWebsite(context, title: notice.title, url: uri);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = AppPalette.of(context);
    final bodyAsync = ref.watch(noticeBodyProvider(notice.url));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          notice.title,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            height: 1.35,
            color: p.ink,
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        Wrap(
          spacing: AppSpace.xs,
          runSpacing: AppSpace.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppStatusBadge(notice.sourceTitle, tone: AppStatusTone.neutral),
            if (notice.formattedDate.isNotEmpty)
              Text(
                notice.formattedDate,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: p.muted),
              ),
            for (final tag in notice.tags)
              AppStatusBadge(
                tag,
                tone: tag == '截止'
                    ? AppStatusTone.warning
                    : AppStatusTone.accent,
              ),
            if (notice.suggestedAction != null)
              AppStatusBadge(
                notice.suggestedAction!,
                tone: AppStatusTone.success,
              ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        AppButton(
          label: '查看原文',
          icon: AppIcons.externalLink,
          kind: AppButtonKind.primary,
          compact: true,
          onPressed: () => _openOriginal(context),
        ),
        const SizedBox(height: AppSpace.md),
        Divider(height: 1, thickness: 1, color: p.divider),
        const SizedBox(height: AppSpace.md),
        bodyAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpace.xl),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => EmptyHint(
            icon: AppIcons.error,
            title: '正文暂无法直接提取',
            detail: '官网可能包含附件或特殊排版，可直接打开原文页面查看',
            action: AppButton(
              label: '重试读取',
              kind: AppButtonKind.secondary,
              compact: true,
              onPressed: () => ref.invalidate(noticeBodyProvider(notice.url)),
            ),
          ),
          data: (body) {
            if (body.trim().isEmpty) {
              return const EmptyHint(
                icon: AppIcons.document,
                title: '正文内容为空',
                detail: '该通知可能仅包含图片或附件，请点击上方按钮查看原文',
              );
            }
            return SelectableText(
              body,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                height: 1.65,
                color: p.inkBody,
              ),
            );
          },
        ),
      ],
    );
  }
}

class _NoticeSourceManagerDialog extends ConsumerWidget {
  const _NoticeSourceManagerDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = AppPalette.of(context);
    final subscribed = ref.watch(noticeSubscribedSourcesProvider);
    final controller = ref.read(noticeSubscribedSourcesProvider.notifier);

    final universitySources = campusNoticeSources
        .where((s) => s.category == NoticeSourceCategory.university)
        .toList();
    final collegeSources = campusNoticeSources
        .where((s) => s.category == NoticeSourceCategory.college)
        .toList();

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(AppSpace.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 620),
        child: Panel(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '订阅源管理',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: p.ink,
                      ),
                    ),
                  ),
                  AppSheetCloseButton(
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.xs),
              Text(
                '选择关注的校级与学院公开通知官网，至少保留一个来源。',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: p.muted),
              ),
              const SizedBox(height: AppSpace.md),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingsSection(
                        header: '校级官网',
                        padTop: false,
                        hasLeading: false,
                        children: [
                          for (final source in universitySources)
                            SettingsRow(
                              title: source.title,
                              subtitle: Uri.parse(source.baseUrl).host,
                              trailing: Switch.adaptive(
                                value: subscribed.contains(source.id),
                                onChanged: (_) =>
                                    controller.toggleSource(source.id),
                              ),
                              onTap: () => controller.toggleSource(source.id),
                            ),
                        ],
                      ),
                      SettingsSection(
                        header: '学院官网',
                        hasLeading: false,
                        children: [
                          for (final source in collegeSources)
                            SettingsRow(
                              title: source.title,
                              subtitle: Uri.parse(source.baseUrl).host,
                              trailing: Switch.adaptive(
                                value: subscribed.contains(source.id),
                                onChanged: (_) =>
                                    controller.toggleSource(source.id),
                              ),
                              onTap: () => controller.toggleSource(source.id),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.md),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  AppButton(
                    label: '恢复默认',
                    kind: AppButtonKind.quiet,
                    compact: true,
                    onPressed: () => controller.resetToDefault(),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  AppButton(
                    label: '完成',
                    kind: AppButtonKind.primary,
                    compact: true,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
