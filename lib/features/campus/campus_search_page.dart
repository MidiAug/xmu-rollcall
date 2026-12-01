import 'package:xmu_rollcall/app/app_service_symbol.dart';
import 'dart:async';
import 'package:xmu_rollcall/features/schedule/academic_schedule.dart';
import 'campus_search_index.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_page_routes.dart';
import 'package:xmu_rollcall/features/browser/campus_website.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/campus/campus_summary_providers.dart';
import 'package:xmu_rollcall/features/homework/homework_detail_page.dart';
import 'package:xmu_rollcall/features/rollcall/rollcall_account.dart';
import 'package:xmu_rollcall/features/settings/courses_page.dart';

/// A real local index and official guide directory. No external AI requests.
class CampusSearchPage extends ConsumerStatefulWidget {
  const CampusSearchPage({
    super.key,
    this.modal = false,
    this.hostContext,
  });

  final bool modal;
  final BuildContext? hostContext;

  @override
  ConsumerState<CampusSearchPage> createState() => _CampusSearchPageState();
}

class _CampusSearchPageState extends ConsumerState<CampusSearchPage> {
  final _query = TextEditingController();
  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _open(CampusSearchEntry entry, {bool help = false}) async {
    FocusScope.of(context).unfocus();
    final target = widget.modal ? (widget.hostContext ?? context) : context;
    if (widget.modal) {
      Navigator.of(context).pop();
    }
    if (!target.mounted) return;
    if (entry.url != null) {
      await openCampusWebsite(
        target,
        title: entry.title,
        url: Uri.parse(entry.url!),
      );
    } else if (entry.page != null) {
      unawaited(
        AppPageRoutes.push(
          target,
          help ? _FeatureHelpPage(entry: entry) : entry.page!(target),
        ),
      );
    }
  }

  void _openPersonal(Widget page, int? owner, int? scope) {
    if (ref.read(authControllerProvider).profile?.id != owner ||
        ref.read(selectedRollcallAccountProvider) != scope) {
      return;
    }
    FocusScope.of(context).unfocus();
    final target = widget.modal ? (widget.hostContext ?? context) : context;
    if (widget.modal) {
      Navigator.of(context).pop();
    }
    if (!target.mounted) return;
    AppPageRoutes.push(target, page);
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final android = Theme.of(context).platform == TargetPlatform.android;
    final scope = ref.watch(selectedRollcallAccountProvider);
    final owner = ref.watch(authControllerProvider).profile?.id;
    ref.listen(selectedRollcallAccountProvider, (before, after) {
      if (before != after) {
        _query.clear();
        setState(() {});
      }
    });
    ref.listen(authControllerProvider.select((a) => a.profile?.id), (
      before,
      after,
    ) {
      if (before != after) {
        _query.clear();
        setState(() {});
      }
    });
    final cached = ref.watch(campusCachedDataProvider);
    final data = cached.isLoading ? null : cached.valueOrNull;
    final q = _query.text.trim();
    final wantsHelp = q.contains(RegExp('怎么|如何|说明|帮助'));
    final features = campusSearchFeatures(scope);
    final guides = campusSearchGuides;
    final matchedFeatures = features
        .where(
          (e) => campusSearchMatches(
            q,
            '${e.title} ${e.description} ${e.keywords}',
          ),
        )
        .toList();
    final matchedGuides = guides
        .where((e) => campusSearchMatches(q, '${e.title} ${e.keywords}'))
        .toList();
    final homework = q.isEmpty
        ? []
        : (data?.homework ?? [])
              .where(
                (e) => campusSearchMatches(q, '${e.title} ${e.courseName}'),
              )
              .toList();
    final courses = q.isEmpty
        ? <String>[]
        : {
            for (final row in data?.schedule?.rows ?? <AcademicCourseRow>[])
              if (campusSearchMatches(q, '${row.courseName} ${row.room}'))
                row.courseName,
          }.where((s) => s.trim().isNotEmpty).toList();
    Widget section(String label, List<Widget> rows) => rows.isEmpty
        ? const SizedBox.shrink()
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(4, android ? 12 : 20, 4, 8),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.muted,
                  ),
                ),
              ),
              SettingsSection(padTop: false, dividerIndent: 62, children: rows),
            ],
          );
    Widget entry(CampusSearchEntry e) => SettingsRow(
      truncateTitle: true,
      leading: e.page != null
          ? AppServiceSymbol(
              icon: switch (e.title) {
                'GPA 计算器' => AppIcons.serviceGpa,
                '考试安排' => AppIcons.serviceExams,
                '学年校历' || '本学期课表' => AppIcons.serviceCalendar,
                '校园地图' => AppIcons.serviceMap,
                _ => e.icon,
              },
              size: 34,
            )
          : Icon(e.icon, color: p.muted),
      title: q.isEmpty && e.title == '本学期课表' ? '课表' : e.title,
      minHeight: 56,
      subtitle: q.isEmpty ? null : e.description,
      subtitleMaxLines: 2,
      trailing: const Icon(AppIcons.right, size: 18),
      onTap: () => _open(e, help: wantsHelp && e.help.isNotEmpty),
    );
    final searchField = AppSearchField(
      key: const ValueKey('campus-search-field'),
      controller: _query,
      autofocus: true,
      hintText: '搜索功能、课程与校园办事',
      onChanged: (_) => setState(() {}),
    );
    final resultsList = ListView(
      padding: android
          ? EdgeInsets.only(
              bottom: MediaQuery.viewPaddingOf(context).bottom,
            )
          : const EdgeInsets.only(bottom: 16),
      keyboardDismissBehavior: android
          ? ScrollViewKeyboardDismissBehavior.onDrag
          : ScrollViewKeyboardDismissBehavior.manual,
      children: [
        section(
          q.isEmpty
              ? '常用功能'
              : wantsHelp
              ? '使用帮助'
              : '功能',
          (q.isEmpty
                  ? [
                      for (final title in [
                        '本学期课表',
                        '学年校历',
                        '考试安排',
                        'GPA 计算器',
                        '培养完成情况',
                        '厦大指南',
                      ])
                        matchedFeatures.firstWhere(
                          (e) => e.title == title,
                        ),
                    ]
                  : matchedFeatures)
              .map(entry)
              .toList(),
        ),
        section('当前账号的作业', [
          for (final item in homework.take(20))
            SettingsRow(
              truncateTitle: true,
              leading: Icon(AppIcons.homework, color: p.muted),
              title: item.title,
              subtitle: item.courseName,
              subtitleMaxLines: 1,
              trailing: const Icon(AppIcons.right, size: 18),
              onTap: () => _openPersonal(
                HomeworkDetailPage(seed: item),
                owner,
                scope,
              ),
            ),
        ]),
        section('当前账号的课程', [
          for (final name in courses.take(20))
            SettingsRow(
              truncateTitle: true,
              leading: Icon(AppIcons.calendar, color: p.muted),
              title: name,
              subtitle: '在课表中查看',
              trailing: const Icon(AppIcons.right, size: 18),
              onTap: () => _openPersonal(
                CoursesPage(assistUserId: scope),
                owner,
                scope,
              ),
            ),
        ]),
        if (q.isNotEmpty)
          section('校园知识与办事', matchedGuides.map(entry).toList()),
        if (q.isNotEmpty &&
            matchedFeatures.isEmpty &&
            matchedGuides.isEmpty &&
            homework.isEmpty &&
            courses.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Text('没有找到结果，试试功能名称或关键词'),
          ),
        if (q.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              '个人内容按当前账号显示',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: p.muted,
              ),
            ),
          ),
      ],
    );
    if (widget.modal) {
      final touch = AppMobileUi.useTouchChrome(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
            child: Row(
              children: [
                Expanded(child: searchField),
                if (!touch) ...[
                  const SizedBox(width: 8),
                  AppIconButton(
                    tooltip: '关闭 (ESC)',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: p.divider),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: resultsList,
            ),
          ),
        ],
      );
    }
    return SubpageScaffold(
      title: '搜索',
      body: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          children: [
            searchField,
            Expanded(child: resultsList),
          ],
        ),
      ),
    );
  }
}

class _FeatureHelpPage extends StatelessWidget {
  const _FeatureHelpPage({required this.entry});
  final CampusSearchEntry entry;
  @override
  Widget build(BuildContext context) => SubpageScaffold(
    title: '${entry.title}使用说明',
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(entry.help, style: const TextStyle(fontSize: 15, height: 1.8)),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () => AppPageRoutes.push(context, entry.page!(context)),
          child: const Text('打开功能'),
        ),
      ],
    ),
  );
}
