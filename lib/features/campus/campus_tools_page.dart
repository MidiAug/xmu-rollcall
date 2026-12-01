import 'package:xmu_rollcall/features/lectures/lecture_summary.dart';
import 'package:xmu_rollcall/features/lectures/lecture_page.dart';
import 'package:xmu_rollcall/features/classrooms/classroom_page.dart';
import 'package:flutter/material.dart';
import 'package:xmu_rollcall/features/logistics/logistics_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/features/browser/campus_website.dart';
import 'package:xmu_rollcall/app/app_service_symbol.dart';
import 'package:xmu_rollcall/app/app_service_tile.dart';
import 'campus_calendar_page.dart';
import 'campus_guides_page.dart';
import 'package:xmu_rollcall/features/academic/academic_progress_page.dart';
import 'package:xmu_rollcall/app/app_page_routes.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/app/destinations.dart';
import 'package:xmu_rollcall/app/shell_tab_scope.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/grades/gpa_page.dart';
import 'package:xmu_rollcall/features/exams/exam_page.dart';
import 'package:xmu_rollcall/features/homework/homework_providers.dart';
import 'package:xmu_rollcall/features/location/account_campus_atlas_page.dart';
import 'package:xmu_rollcall/features/agenda/agenda_nudge_bar.dart';
import 'package:xmu_rollcall/features/agenda/agenda_page.dart';
import 'package:xmu_rollcall/features/courseware/courseware_page.dart';
import 'package:xmu_rollcall/features/finance/finance_page.dart';
import 'package:xmu_rollcall/features/lifestyle/life_services_page.dart';
import 'package:xmu_rollcall/features/notices/notices_page.dart';
import 'package:xmu_rollcall/features/shuttle/shuttle_page.dart';
import 'package:xmu_rollcall/features/student_affairs/student_affairs_page.dart';
import 'package:xmu_rollcall/features/study_resources/study_resources_page.dart';
import 'package:xmu_rollcall/features/ta_grading/ta_grading_page.dart';
import 'package:xmu_rollcall/features/ta_grading/ta_widgets.dart';

/// Extensible semantic domains for the Campus Tools directory.
enum CampusToolGroup {
  academic('学业与教务'),
  campus('校园与生活'),
  teaching('研究生');

  const CampusToolGroup(this.label);
  final String label;
}

/// Built-in tool descriptors are the extension seam. No phantom future services.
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

  /// 列表条目右侧的摘要（如生活服务的上次余额）。
  final Widget? trailing;
}

// A getter lets hot reload pick up newly added built-in tools as well.
List<CampusTool> get campusTools => <CampusTool>[
  CampusTool(
    id: 'academic-progress',
    title: '培养完成情况',
    description: '本研要求学分与完成进度',
    icon: AppIcons.serviceProgress,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.primary,
    page: (_) => const AcademicProgressPage(),
    trailing: const AcademicProgressCreditsTrailing(),
  ),
  CampusTool(
    id: 'gpa',
    title: 'GPA 计算器',
    description: '成绩查询与绩点计算',
    icon: AppIcons.serviceGpa,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.indigo,
    page: (_) => const GpaPage(),
  ),
  CampusTool(
    id: 'exams',
    title: '考试安排',
    description: '本科考试时间与地点',
    icon: AppIcons.serviceExams,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.primary,
    page: (_) => const ExamPage(),
  ),
  CampusTool(
    id: 'lectures',
    title: '学术讲座',
    description: '讲座参加记录与培养要求',
    icon: AppIcons.serviceLectures,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.indigo,
    page: (_) => const LecturesPage(),
    trailing: const LectureProgressTrailing(),
  ),
  CampusTool(
    id: 'calendar',
    title: '学年校历',
    description: '学期安排与教学周',
    icon: AppIcons.serviceCalendar,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.teal,
    page: (_) => const CampusCalendarPage(),
  ),
  CampusTool(
    id: 'study-resources',
    title: '学习资料',
    description: '开源课程笔记、真题与模板',
    icon: AppIcons.serviceStudyResources,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.indigo,
    page: (_) => const StudyResourcesPage(),
  ),
  CampusTool(
    id: 'agenda',
    title: '日程与 DDL',
    description: '课表作业考试汇总与日历导出',
    icon: AppIcons.serviceAgenda,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.primary,
    page: (_) => const AgendaPage(),
  ),
  CampusTool(
    id: 'notices',
    title: '校内通知',
    description: '校院公开通知聚合与订阅',
    icon: AppIcons.serviceNotices,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.amber,
    page: (_) => const NoticesPage(),
  ),
  CampusTool(
    id: 'courseware',
    title: '课件与公告',
    description: '畅课课程资料、讲义与公告',
    icon: AppIcons.serviceCourseware,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.teal,
    page: (_) => const CoursewarePage(),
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
    id: 'classrooms',
    title: '厦大教室',
    description: '预约、自习、讲座与教室服务',
    icon: AppIcons.serviceClassrooms,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.teal,
    page: (_) => const ClassroomsPage(),
  ),
  CampusTool(
    id: 'logistics',
    title: '智慧后勤',
    description: '我的报修、处理进度与意见反馈',
    icon: AppIcons.serviceLogistics,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.amber,
    page: (_) => const LogisticsPage(),
  ),
  CampusTool(
    id: 'finance',
    title: '财务缴费',
    description: '学宿费待缴、已缴记录与交易流水',
    icon: AppIcons.serviceFinance,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.amber,
    page: (_) => const FinancePage(),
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
    id: 'campus-map',
    title: '校园地图',
    description: '三校区楼宇与地点',
    icon: AppIcons.serviceMap,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.emerald,
    page: (_) => const AccountCampusAtlasPage(),
  ),
  CampusTool(
    id: 'shuttle',
    title: '跨校区班车',
    description: '思明翔安路线与下一班倒计时',
    icon: AppIcons.serviceShuttle,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.teal,
    page: (_) => const ShuttlePage(),
  ),
  CampusTool(
    id: 'campus-guides',
    title: '厦大指南',
    description: '平台知识、办事与官方入口',
    icon: AppIcons.serviceGuides,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.indigo,
    page: (_) => const CampusGuidesPage(),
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
                    final gap = touch ? AppSpace.sm : AppSpace.sm;
                    final tileWidth =
                        (bounds.maxWidth - gap * (columns - 1)) / columns;
                    Widget group(String title, Iterable<CampusTool> entries) =>
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!touch || title == '助教')
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AppSpace.xs,
                                ),
                                child: Text(
                                  title,
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: p.muted,
                                      ),
                                ),
                              ),
                            Wrap(
                              spacing: gap,
                              runSpacing: gap,
                              children: [
                                for (final tool in entries)
                                  SizedBox(
                                    width: tileWidth,
                                    child: AppServiceTile(
                                      key: ValueKey('tool-${tool.id}'),
                                      title:
                                          tool.id == 'ta-grading' &&
                                              taIsMobile(context)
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
                                      showDescription:
                                          !touch && tool.description.isNotEmpty,
                                      onPressed: () => AppPageRoutes.push(
                                        context,
                                        tool.page(context),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const AgendaNudgeBar(),
                            // 生活服务余额摘要在触屏目录保留完整读数。
                            if (touch)
                              for (final tool in tools.where(
                                (t) => t.id == 'life-services',
                              ))
                                Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: AppSpace.sm,
                                  ),
                                  child: AppServiceTile(
                                    key: ValueKey('tool-${tool.id}'),
                                    title: tool.title,
                                    description: tool.description,
                                    icon: tool.icon,
                                    tone: tool.tone,
                                    trailing: tool.trailing,
                                    onPressed: () => AppPageRoutes.push(
                                      context,
                                      tool.page(context),
                                    ),
                                  ),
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
                                (t) =>
                                    t.group == CampusToolGroup.campus &&
                                    (!touch || t.id != 'life-services'),
                              ),
                            ),
                            if (hasTaCourses) ...[
                              const SizedBox(height: AppSpace.md),
                              group(
                                touch ? '助教' : CampusToolGroup.teaching.label,
                                tools.where(
                                  (t) => t.group == CampusToolGroup.teaching,
                                ),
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
