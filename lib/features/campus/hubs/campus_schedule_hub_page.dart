import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/features/agenda/agenda_page.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/campus/campus_calendar_page.dart';
import 'package:xmu_rollcall/features/exams/exam_page.dart';
import 'package:xmu_rollcall/features/exams/exam_providers.dart';
import 'package:xmu_rollcall/features/rollcall/rollcall_account.dart';

enum ScheduleHubTab { agenda, exams, calendar }

/// Unified schedule & time hub combining Agenda/DDL, Exams, and Academic Calendar.
class CampusScheduleHubPage extends ConsumerStatefulWidget {
  const CampusScheduleHubPage({
    super.key,
    this.initialTab = ScheduleHubTab.agenda,
  });

  final ScheduleHubTab initialTab;

  @override
  ConsumerState<CampusScheduleHubPage> createState() =>
      _CampusScheduleHubPageState();
}

class _CampusScheduleHubPageState extends ConsumerState<CampusScheduleHubPage> {
  late ScheduleHubTab _tab;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
  }

  List<Widget> _buildActions() {
    if (_tab != ScheduleHubTab.exams) return const [];
    final auth = ref.watch(authControllerProvider);
    if (!auth.isSignedIn) return const [];
    final selected = ref.watch(selectedRollcallAccountProvider);
    final data = ref.watch(examSnapshotProvider);
    final updating =
        data.isLoading || ref.read(examSnapshotProvider.notifier).updating;
    return [
      AppRefreshButton(
        key: ValueKey('exams-refresh-${auth.profile?.id}-$selected'),
        tooltip: '更新考试安排',
        busy: updating,
        onRefresh: () async {
          try {
            await ref.read(examSnapshotProvider.notifier).refresh();
          } catch (_) {
            /* provider presents error */
          }
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return SubpageScaffold(
      title: '日程与时间',
      parentLabel: '工具',
      actions: _buildActions(),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppHubSectionTabs<ScheduleHubTab>(
            value: _tab,
            onChanged: (next) => setState(() => _tab = next),
            segments: const [
              AppSegment(value: ScheduleHubTab.agenda, label: '近期日程'),
              AppSegment(value: ScheduleHubTab.exams, label: '考试安排'),
              AppSegment(value: ScheduleHubTab.calendar, label: '学年校历'),
            ],
          ),
          Expanded(
            child: AppAnimatedIndexedStack(
              index: _tab.index,
              children: const [
                AgendaPage(embedded: true),
                ExamPage(embedded: true),
                CampusCalendarPage(embedded: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
