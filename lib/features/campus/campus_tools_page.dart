import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_page_routes.dart';
import 'package:xmu_rollcall/app/app_service_symbol.dart';
import 'package:xmu_rollcall/app/app_service_tile.dart';
import 'package:xmu_rollcall/app/app_settings_glyph.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/app/destinations.dart';
import 'package:xmu_rollcall/app/shell_tab_scope.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/academic/academic_progress_page.dart';
import 'package:xmu_rollcall/features/agenda/agenda_nudge_bar.dart';
import 'package:xmu_rollcall/features/browser/campus_website.dart';
import 'package:xmu_rollcall/features/classrooms/classroom_page.dart';
import 'package:xmu_rollcall/features/finance/finance_page.dart';
import 'package:xmu_rollcall/features/homework/homework_providers.dart';
import 'package:xmu_rollcall/features/lifestyle/life_services_page.dart';
import 'package:xmu_rollcall/features/location/account_campus_atlas_page.dart';
import 'package:xmu_rollcall/features/logistics/logistics_page.dart';
import 'package:xmu_rollcall/features/shuttle/shuttle_page.dart';
import 'package:xmu_rollcall/features/student_affairs/student_affairs_page.dart';
import 'package:xmu_rollcall/features/ta_grading/ta_grading_page.dart';
import 'package:xmu_rollcall/features/ta_grading/ta_widgets.dart';
import 'campus_guides_page.dart';
import 'hubs/campus_academic_hub_page.dart';
import 'hubs/campus_notices_hub_page.dart';
import 'hubs/campus_schedule_hub_page.dart';
import 'hubs/campus_study_hub_page.dart';

/// Extensible semantic domains for the Campus Tools directory.
enum CampusToolGroup {
  academic('学业与日程'),
  campus('生活与校园'),
  teaching('助教');

  const CampusToolGroup(this.label);
  final String label;
}

/// Built-in unified capability hub descriptors for the Campus Tools directory.
class CampusTool {
  const CampusTool({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.page,
    required this.group,
    this.tone = AppServiceTone.primary,
    this.trailing,
  });
  final String id, title, description;
  final IconData icon;
  final WidgetBuilder page;
  final CampusToolGroup group;
  final AppServiceTone tone;

  /// 列表条目右侧的摘要（如财务与生活的余额、学业档案的学分进度）。
  final Widget? trailing;
}

// A getter lets hot reload pick up newly added built-in tools as well.
List<CampusTool> get campusTools => <CampusTool>[
  CampusTool(
    id: 'schedule-hub',
    title: '日程与时间',
    description: '日程 DDL、考试安排与学年校历',
    icon: AppIcons.serviceAgenda,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.primary,
    page: (_) => const CampusScheduleHubPage(),
  ),
  CampusTool(
    id: 'academic-hub',
    title: '学业档案',
    description: '成绩 GPA、培养进度与学术讲座',
    icon: AppIcons.serviceProgress,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.indigo,
    page: (_) => const CampusAcademicHubPage(),
    trailing: const AcademicProgressCreditsTrailing(),
  ),
  CampusTool(
    id: 'study-hub',
    title: '课程与资料',
    description: '畅课课件讲义与开源学习资料',
    icon: AppIcons.serviceCourseware,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.teal,
    page: (_) => const CampusStudyHubPage(),
  ),
  CampusTool(
    id: 'notices-hub',
    title: '通知与公告',
    description: '校院公开通知与畅课课程公告',
    icon: AppIcons.serviceNotices,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.amber,
    page: (_) => const CampusNoticesHubPage(),
  ),
  CampusTool(
    id: 'life-services',
    title: '生活服务',
    description: '校园卡、账单与宿舍电费',
    icon: AppIcons.serviceCard,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.emerald,
    page: (_) => const LifeServicesPage(),
    trailing: const LifeServiceBalancesTrailing(),
  ),
  CampusTool(
    id: 'finance',
    title: '财务缴费',
    description: '学宿费待缴、已缴记录与银行流水',
    icon: AppIcons.serviceFinance,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.primary,
    page: (_) => const FinancePage(),
  ),
  CampusTool(
    id: 'classrooms',
    title: '厦大教室',
    description: '自习教室、座位预约与研讨室',
    icon: AppIcons.serviceClassrooms,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.teal,
    page: (_) => const ClassroomsPage(),
  ),
  CampusTool(
    id: 'shuttle',
    title: '跨校区班车',
    description: '思明与翔安校区班车时刻与倒计时',
    icon: AppIcons.serviceShuttle,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.indigo,
    page: (_) => const ShuttlePage(),
  ),
  CampusTool(
    id: 'campus-atlas',
    title: '校园地图',
    description: '三校区楼宇分布、搜索与导览',
    icon: AppIcons.serviceMap,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.emerald,
    page: (_) => const AccountCampusAtlasPage(),
  ),
  CampusTool(
    id: 'logistics',
    title: '智慧后勤',
    description: '宿舍报修、处理进度与意见反馈',
    icon: AppIcons.serviceLogistics,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.amber,
    page: (_) => const LogisticsPage(),
  ),
  CampusTool(
    id: 'student-affairs',
    title: '学工办事',
    description: '我的申请进度、待办与快捷服务',
    icon: AppIcons.serviceStudentAffairs,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.primary,
    page: (_) => const StudentAffairsPage(),
  ),
  CampusTool(
    id: 'ta-grading',
    title: '修改作业',
    description: '助教查看作业进度、打包下载与 CSV 批量评分',
    icon: AppIcons.serviceGrading,
    group: CampusToolGroup.teaching,
    tone: AppServiceTone.amber,
    page: (_) => const TaGradingPage(),
  ),
];

class CampusToolsPage extends ConsumerStatefulWidget {
  const CampusToolsPage({super.key});
  @override
  ConsumerState<CampusToolsPage> createState() => _CampusToolsPageState();
}

class _CampusToolsPageState extends ConsumerState<CampusToolsPage>
    with ShellTabAware<CampusToolsPage> {
  final _scroll = ScrollController();
  @override
  AppDestination get shellTab => AppDestination.campusTools;
  @override
  ScrollController get shellScrollController => _scroll;
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final tools = campusTools;
    final touch = AppMobileUi.useTouchChrome(context);
    final topPadding = touch ? AppSpace.md : 20.0;
    final hasTaCourses =
        ref.watch(currentTeachingCoursesProvider).valueOrNull?.isNotEmpty ??
        false;

    return PageScaffold(
      title: '工具',
      showHeader: false,
      child: ColoredBox(
        color: p.pageBackground(context),
        child: AppPageViewport(
          maxWidth: AppLayout.workspaceMaxWidth,
          builder: (context, contentInsets) => LayoutBuilder(
            builder: (context, viewport) => SingleChildScrollView(
              controller: _scroll,
              padding:
                  contentInsets +
                  EdgeInsets.fromLTRB(
                    AppSpace.pageXOf(context),
                    topPadding,
                    AppSpace.pageXOf(context),
                    32,
                  ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (viewport.maxHeight - topPadding - 32).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    final columns = !touch && bounds.maxWidth >= 760
                        ? 3
                        : touch || bounds.maxWidth >= 520
                        ? 2
                        : 1;
                    const gap = AppSpace.sm;
                    final tileWidth =
                        (bounds.maxWidth - gap * (columns - 1)) / columns;

                    Widget buildTile(CampusTool tool, {double? width}) {
                      final tile = AppServiceTile(
                        key: ValueKey('tool-${tool.id}'),
                        title:
                            tool.id == 'ta-grading' && taIsMobile(context)
                            ? '助教作业'
                            : tool.title,
                        description: tool.id == 'ta-grading'
                            ? taIsMobile(context)
                                  ? '提交情况与批改进度'
                                  : '作业打包下载与批量评分'
                            : tool.description,
                        icon: tool.icon,
                        tone: tool.tone,
                        trailing: tool.trailing,
                        compact: false,
                        showDescription: !touch && tool.description.isNotEmpty,
                        onPressed: () =>
                            AppPageRoutes.push(context, tool.page(context)),
                      );
                      return width == null
                          ? tile
                          : SizedBox(width: width, child: tile);
                    }

                    Widget group(
                      String title,
                      Iterable<CampusTool> entries, {
                      CampusTool? featuredFullWidth,
                    }) {
                      final remaining = featuredFullWidth == null
                          ? entries
                          : entries.where((t) => t.id != featuredFullWidth.id);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: AppSpace.xs),
                            child: Text(
                              title,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: p.muted,
                                  ),
                            ),
                          ),
                          if (featuredFullWidth != null) ...[
                            buildTile(featuredFullWidth),
                            const SizedBox(height: gap),
                          ],
                          Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              for (final tool in remaining)
                                buildTile(tool, width: tileWidth),
                            ],
                          ),
                        ],
                      );
                    }

                    final lifeServicesTool = tools
                        .where((t) => t.id == 'life-services')
                        .firstOrNull;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const AgendaNudgeBar(
                              padding: EdgeInsets.only(bottom: AppSpace.md),
                            ),
                            group(
                              CampusToolGroup.academic.label,
                              tools.where(
                                (t) => t.group == CampusToolGroup.academic,
                              ),
                            ),
                            const SizedBox(height: AppSpace.md),
                            group(
                              CampusToolGroup.campus.label,
                              tools.where(
                                (t) => t.group == CampusToolGroup.campus,
                              ),
                              featuredFullWidth: touch ? lifeServicesTool : null,
                            ),
                            if (hasTaCourses) ...[
                              const SizedBox(height: AppSpace.md),
                              group(
                                CampusToolGroup.teaching.label,
                                tools.where(
                                  (t) => t.group == CampusToolGroup.teaching,
                                ),
                              ),
                            ],
                            if (touch) ...[
                              const SizedBox(height: AppSpace.md),
                              SettingsSection(
                                padTop: false,
                                hasLeading: true,
                                children: [
                                  SettingsRow(
                                    key: const ValueKey('tool-campus-guides'),
                                    leading: const AppSettingsGlyph(
                                      AppSettingsGlyphKind.globe,
                                    ),
                                    title: '厦大指南',
                                    subtitle: '平台知识、办事与官方入口',
                                    trailing: const Icon(
                                      AppIcons.right,
                                      size: 14,
                                    ),
                                    onTap: () => AppPageRoutes.push(
                                      context,
                                      const CampusGuidesPage(),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                        if (!touch)
                          Padding(
                            padding: const EdgeInsets.only(top: 20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Divider(color: p.border, height: 1),
                                const SizedBox(height: 12),
                                SingleChildScrollView(
                                  key: const ValueKey('campus-websites-row'),
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      Text(
                                        '常用网站',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(color: p.muted),
                                      ),
                                      const SizedBox(width: 24),
                                      AppTextLink(
                                        '厦大指南',
                                        icon: null,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 6,
                                        ),
                                        textStyle: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(fontSize: 13),
                                        onPressed: () => AppPageRoutes.push(
                                          context,
                                          const CampusGuidesPage(),
                                        ),
                                      ),
                                      for (final link in const [
                                        ('信息门户', 'https://i.xmu.edu.cn/'),
                                        ('教务', 'https://jw.xmu.edu.cn/'),
                                        (
                                          '学工',
                                          'https://xmuxg.xmu.edu.cn/login',
                                        ),
                                        ('图书馆', 'https://library.xmu.edu.cn/'),
                                        ('邮箱', 'https://mail.stu.xmu.edu.cn/'),
                                      ]) ...[
                                        const SizedBox(width: 24),
                                        AppTextLink(
                                          link.$1,
                                          icon: null,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 6,
                                          ),
                                          textStyle: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(fontSize: 13),
                                          onPressed: () => openCampusWebsite(
                                            context,
                                            title: link.$1,
                                            url: Uri.parse(link.$2),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
