import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_settings_glyph.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/browser/campus_website.dart';
import 'student_affairs_providers.dart';

enum _StudentAffairsTab { applications, todos, services }

String _formatTime(String? source) {
  if (source == null || source.trim().isEmpty) return '';
  final raw = source.trim();
  final normalized = raw.replaceFirstMapped(
    RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?=[ T])'),
    (m) => '${m[1]}-${m[2]!.padLeft(2, '0')}-${m[3]!.padLeft(2, '0')}',
  );
  final parsed = DateTime.tryParse(normalized);
  if (parsed == null) return raw;
  final mm = parsed.month.toString().padLeft(2, '0');
  final dd = parsed.day.toString().padLeft(2, '0');
  final hh = parsed.hour.toString().padLeft(2, '0');
  final min = parsed.minute.toString().padLeft(2, '0');
  return '${parsed.year}-$mm-$dd $hh:$min';
}

AppStatusTone _processTone(XmuxgProcessInstance item) {
  if (item.isRunning) return AppStatusTone.accent;
  if (item.isRejected) return AppStatusTone.danger;
  if (item.isApproved) return AppStatusTone.success;
  return AppStatusTone.neutral;
}

AppSettingsGlyphKind _menuGlyph(XmuxgMenuItem item) {
  final code = item.code.toUpperCase();
  if (code.contains('MESSAGE')) return AppSettingsGlyphKind.bell;
  if (code.contains('SIGN')) return AppSettingsGlyphKind.shieldCheck;
  if (code.contains('MENTAL')) return AppSettingsGlyphKind.user;
  if (code.contains('WORK') || code.contains('STUDY')) {
    return AppSettingsGlyphKind.fileText;
  }
  return AppSettingsGlyphKind.globe;
}

class StudentAffairsPage extends ConsumerStatefulWidget {
  const StudentAffairsPage({super.key, this.embedded = false});

  final bool embedded;

  @override
  ConsumerState<StudentAffairsPage> createState() => _StudentAffairsPageState();
}

class _StudentAffairsPageState extends ConsumerState<StudentAffairsPage> {
  final _searchController = TextEditingController();
  _StudentAffairsTab _tab = _StudentAffairsTab.applications;
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openPortal(String title, Uri url) =>
      openCampusWebsite(context, title: title, url: url);

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(studentAffairsProvider);
    final notifier = ref.read(studentAffairsProvider.notifier);
    final snapshot = state.valueOrNull;

    final messageMenu = snapshot?.findMenuByCode('MESSAGE_BOX');
    final messageUri =
        messageMenu?.resolveUri(StudentAffairsClient.origin) ??
        StudentAffairsClient.messageBoxUrl;

    final actionControls = [
      AppButton(
        label: '消息盒子',
        icon: AppIcons.notification,
        kind: AppButtonKind.quiet,
        compact: true,
        onPressed: () => _openPortal('消息盒子', messageUri),
      ),
      AppButton(
        label: '学工平台',
        icon: AppIcons.externalLink,
        kind: AppButtonKind.quiet,
        compact: true,
        onPressed: () => _openPortal('学工平台', StudentAffairsClient.origin),
      ),
      AppRefreshButton(
        busy: notifier.updating,
        onRefresh: () => notifier.refresh(),
      ),
    ];

    final searchHint = switch (_tab) {
      _StudentAffairsTab.applications => '搜索申请名称、节点或状态',
      _StudentAffairsTab.todos => '搜索待办事项或环节',
      _StudentAffairsTab.services => '搜索学工服务名称',
    };

    final body = AppPageViewport(
      maxWidth: AppLayout.workspaceMaxWidth,
      builder: (context, insets) => LayoutBuilder(
        builder: (context, bounds) {
          final wide = bounds.maxWidth >= 720;
          return ListView(
            padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
            children: [
              if (widget.embedded) ...[
                Wrap(
                  spacing: AppSpace.xs,
                  runSpacing: AppSpace.xs,
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actionControls,
                ),
                const SizedBox(height: AppSpace.sm),
              ],
              if (wide)
                Row(
                  children: [
                    AppSegmentedControl<_StudentAffairsTab>(
                      value: _tab,
                      expanded: false,
                      onChanged: (next) => setState(() => _tab = next),
                      segments: const [
                        AppSegment(
                          value: _StudentAffairsTab.applications,
                          label: '我的申请',
                        ),
                        AppSegment(
                          value: _StudentAffairsTab.todos,
                          label: '待办事项',
                        ),
                        AppSegment(
                          value: _StudentAffairsTab.services,
                          label: '快捷服务',
                        ),
                      ],
                    ),
                    const SizedBox(width: AppSpace.md),
                    Expanded(
                      child: AppSearchField(
                        controller: _searchController,
                        hintText: searchHint,
                        onChanged: (value) =>
                            setState(() => _query = value.trim()),
                      ),
                    ),
                  ],
                )
              else ...[
                AppSegmentedControl<_StudentAffairsTab>(
                  value: _tab,
                  expanded: true,
                  trackOnTouch: true,
                  onChanged: (next) => setState(() => _tab = next),
                  segments: const [
                    AppSegment(
                      value: _StudentAffairsTab.applications,
                      label: '我的申请',
                    ),
                    AppSegment(
                      value: _StudentAffairsTab.todos,
                      label: '待办事项',
                    ),
                    AppSegment(
                      value: _StudentAffairsTab.services,
                      label: '快捷服务',
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.sm),
                AppSearchField(
                  controller: _searchController,
                  hintText: searchHint,
                  onChanged: (value) => setState(() => _query = value.trim()),
                ),
              ],
              const SizedBox(height: AppSpace.md),
              if (notifier.warning != null) ...[
                AppPartialWarningBanner(
                  message: notifier.warning!,
                  onRetry: () => notifier.refresh(),
                ),
                const SizedBox(height: AppSpace.md),
              ],
              state.when(
                skipLoadingOnReload: state.hasValue,
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpace.xl),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (error, _) => Panel(
                  outlined: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        error is FormatException
                            ? error.message
                            : '暂时无法获取学工办事数据',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: AppSpace.md),
                      Wrap(
                        spacing: AppSpace.sm,
                        runSpacing: AppSpace.sm,
                        children: [
                          AppButton(
                            label: '重试',
                            compact: true,
                            onPressed: () => notifier.refresh(),
                          ),
                          AppButton(
                            label: '打开学工平台',
                            kind: AppButtonKind.secondary,
                            compact: true,
                            onPressed: () => _openPortal(
                              '学工平台',
                              StudentAffairsClient.origin,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                data: (data) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (data.partialWarnings.isNotEmpty) ...[
                      AppPartialWarningBanner(
                        message: data.partialWarnings.join('；'),
                      ),
                      const SizedBox(height: AppSpace.md),
                    ],
                    switch (_tab) {
                      _StudentAffairsTab.applications => _buildApplications(
                        context,
                        data,
                      ),
                      _StudentAffairsTab.todos => _buildTodos(context, data),
                      _StudentAffairsTab.services => _buildServices(
                        context,
                        data,
                      ),
                    },
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );

    if (widget.embedded) return body;

    return SubpageScaffold(
      title: '学工办事',
      actions: actionControls,
      body: body,
    );
  }

  Widget _buildApplications(
    BuildContext context,
    StudentAffairsSnapshot data,
  ) {
    final palette = AppPalette.of(context);
    final q = _query.toLowerCase();
    final items = q.isEmpty
        ? data.processes
        : data.processes
              .where((item) {
                final haystack = [
                  item.displayTitle,
                  item.businessName,
                  item.currentNodeName ?? '',
                  item.statusLabel,
                  item.lastMessage ?? '',
                ].join(' ').toLowerCase();
                return haystack.contains(q);
              })
              .toList(growable: false);

    if (items.isEmpty) {
      return Panel(
        outlined: true,
        child: Text(
          q.isEmpty ? '暂无申请记录' : '未找到匹配的申请记录',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: palette.muted),
        ),
      );
    }

    return SettingsSection(
      header: q.isEmpty
          ? '我的申请（共 ${data.processTotal} 条）'
          : '匹配结果（${items.length} 条）',
      padTop: false,
      children: [
        for (final item in items) _buildProcessRow(context, item),
      ],
    );
  }

  Widget _buildProcessRow(BuildContext context, XmuxgProcessInstance item) {
    final palette = AppPalette.of(context);
    final timeText = _formatTime(item.updateTime ?? item.createTime);
    final nodeText = item.currentNodeName?.trim();
    final msgText = item.lastMessage?.trim();

    return SettingsRow(
      leading: AppSettingsGlyph(
        item.isRunning
            ? AppSettingsGlyphKind.clock
            : AppSettingsGlyphKind.fileText,
      ),
      title: item.displayTitle,
      truncateTitle: true,
      trailing: AppStatusBadge(
        item.statusLabel,
        tone: _processTone(item),
      ),
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (nodeText != null && nodeText.isNotEmpty)
            AppTruncatedText(
              '当前节点：$nodeText',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: palette.muted),
            ),
          if (msgText != null && msgText.isNotEmpty)
            AppTruncatedText(
              msgText,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: palette.muted),
            ),
          if (timeText.isNotEmpty)
            Text(
              timeText,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: palette.muted),
            ),
        ],
      ),
      onTap: () => _openPortal(item.displayTitle, StudentAffairsClient.origin),
    );
  }

  Widget _buildTodos(BuildContext context, StudentAffairsSnapshot data) {
    final palette = AppPalette.of(context);
    final q = _query.toLowerCase();
    final items = q.isEmpty
        ? data.todos
        : data.todos
              .where((item) {
                final haystack = [
                  item.displayTitle,
                  item.businessName,
                  item.taskName ?? '',
                  item.nodeName ?? '',
                  item.applicantName ?? '',
                ].join(' ').toLowerCase();
                return haystack.contains(q);
              })
              .toList(growable: false);

    if (items.isEmpty) {
      return Panel(
        outlined: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              q.isEmpty ? '当前没有待办事项' : '未找到匹配的待办事项',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: palette.muted),
            ),
            if (q.isEmpty) ...[
              const SizedBox(height: AppSpace.sm),
              AppButton(
                label: '打开学工平台',
                kind: AppButtonKind.secondary,
                compact: true,
                onPressed: () =>
                    _openPortal('学工平台', StudentAffairsClient.origin),
              ),
            ],
          ],
        ),
      );
    }

    return SettingsSection(
      header: q.isEmpty
          ? '待办事项（共 ${data.todoTotal} 条）'
          : '匹配结果（${items.length} 条）',
      padTop: false,
      children: [
        for (final item in items)
          SettingsRow(
            leading: const AppSettingsGlyph(AppSettingsGlyphKind.bell),
            title: item.displayTitle,
            truncateTitle: true,
            trailing: const AppStatusBadge(
              '待处理',
              tone: AppStatusTone.warning,
            ),
            subtitleWidget: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if ((item.nodeName ?? item.taskName)?.trim().isNotEmpty == true)
                  AppTruncatedText(
                    (item.nodeName ?? item.taskName)!.trim(),
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: palette.muted),
                  ),
                if (_formatTime(item.createTime).isNotEmpty)
                  Text(
                    _formatTime(item.createTime),
                    style: Theme.of(
                      context,
                    ).textTheme.labelSmall?.copyWith(color: palette.muted),
                  ),
              ],
            ),
            onTap: () {
              final rawUrl = item.url?.trim();
              final uri = (rawUrl != null && rawUrl.isNotEmpty)
                  ? StudentAffairsClient.origin.resolve(rawUrl)
                  : StudentAffairsClient.origin;
              _openPortal(item.displayTitle, uri);
            },
          ),
      ],
    );
  }

  Widget _buildServices(BuildContext context, StudentAffairsSnapshot data) {
    final palette = AppPalette.of(context);
    final q = _query.toLowerCase();

    if (q.isNotEmpty) {
      final flat = <XmuxgMenuItem>[
        for (final menu in data.menus) ...menu.flattenOpenable(),
      ];
      final matched = flat
          .where(
            (item) =>
                item.name.toLowerCase().contains(q) ||
                item.code.toLowerCase().contains(q),
          )
          .toList(growable: false);
      if (matched.isEmpty) {
        return Panel(
          outlined: true,
          child: Text(
            '未找到匹配的学工服务',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: palette.muted),
          ),
        );
      }
      return SettingsSection(
        header: '匹配服务（${matched.length} 项）',
        padTop: false,
        children: [
          for (final item in matched) _buildMenuRow(item),
        ],
      );
    }

    final sections = <Widget>[];
    final standalone = <XmuxgMenuItem>[];
    final grouped = <({String header, List<XmuxgMenuItem> items})>[];

    for (final menu in data.menus) {
      final children = menu.flattenOpenable();
      if (menu.subMenus.isNotEmpty && children.isNotEmpty) {
        grouped.add((
          header: menu.name.isEmpty ? '学工服务' : menu.name,
          items: children,
        ));
      } else if (menu.isOpenable) {
        standalone.add(menu);
      }
    }

    if (standalone.isNotEmpty) {
      sections.add(
        SettingsSection(
          header: '常用服务',
          padTop: false,
          children: [
            for (final item in standalone) _buildMenuRow(item),
          ],
        ),
      );
    }

    for (final group in grouped) {
      sections.add(
        SettingsSection(
          header: group.header,
          padTop: sections.isNotEmpty,
          children: [
            for (final child in group.items) _buildMenuRow(child),
          ],
        ),
      );
    }

    if (sections.isEmpty) {
      return Panel(
        outlined: true,
        child: Text(
          '暂无可用快捷服务',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: palette.muted),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: sections,
    );
  }

  Widget _buildMenuRow(XmuxgMenuItem item) {
    final uri = item.resolveUri(StudentAffairsClient.origin);
    return SettingsRow(
      leading: AppSettingsGlyph(_menuGlyph(item)),
      title: item.name.isEmpty ? item.code : item.name,
      truncateTitle: true,
      trailing: const Icon(AppIcons.externalLink, size: 16),
      onTap: uri == null ? null : () => _openPortal(item.name, uri),
    );
  }
}
