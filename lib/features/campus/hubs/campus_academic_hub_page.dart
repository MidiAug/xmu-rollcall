import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/features/academic/academic_progress_page.dart';
import 'package:xmu_rollcall/features/academic/academic_progress_provider.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/grades/gpa_page.dart';
import 'package:xmu_rollcall/features/lectures/lecture_page.dart';
import 'package:xmu_rollcall/features/lectures/lecture_provider.dart';
import 'package:xmu_rollcall/features/lectures/lecture_requirement_provider.dart';

enum AcademicHubTab { gpa, progress, lectures }

/// Unified academic archive hub combining GPA, credit progress, and lectures.
class CampusAcademicHubPage extends ConsumerStatefulWidget {
  const CampusAcademicHubPage({
    super.key,
    this.initialTab = AcademicHubTab.gpa,
  });

  final AcademicHubTab initialTab;

  @override
  ConsumerState<CampusAcademicHubPage> createState() =>
      _CampusAcademicHubPageState();
}

class _CampusAcademicHubPageState extends ConsumerState<CampusAcademicHubPage> {
  late AcademicHubTab _tab;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
  }

  List<Widget> _buildActions() {
    switch (_tab) {
      case AcademicHubTab.gpa:
        return const [];
      case AcademicHubTab.progress:
        final signedIn = ref.watch(authControllerProvider).isSignedIn;
        if (!signedIn) return const [];
        ref.watch(academicProgressProvider);
        final notifier = ref.read(academicProgressProvider.notifier);
        return [
          AppRefreshButton(
            tooltip: '核对教务结果',
            busy: notifier.updating,
            onRefresh: () async {
              try {
                await ref.read(academicProgressProvider.notifier).refresh();
              } catch (_) {
                /* Provider retains the old result and error. */
              }
            },
          ),
        ];
      case AcademicHubTab.lectures:
        ref.watch(lectureProvider);
        final notifier = ref.read(lectureProvider.notifier);
        return [
          AppRefreshButton(
            busy: notifier.updating,
            onRefresh: () async {
              await Future.wait([
                notifier.refresh(),
                ref.read(lectureRequirementProvider.notifier).refresh(),
              ]);
            },
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    return SubpageScaffold(
      title: '学业档案',
      parentLabel: '工具',
      actions: _buildActions(),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppHubSectionTabs<AcademicHubTab>(
            value: _tab,
            onChanged: (next) => setState(() => _tab = next),
            segments: const [
              AppSegment(value: AcademicHubTab.gpa, label: '成绩与 GPA'),
              AppSegment(value: AcademicHubTab.progress, label: '培养进度'),
              AppSegment(value: AcademicHubTab.lectures, label: '学术讲座'),
            ],
          ),
          Expanded(
            child: AppAnimatedIndexedStack(
              index: _tab.index,
              children: const [
                GpaPage(embedded: true),
                AcademicProgressPage(embedded: true),
                LecturesPage(embedded: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
