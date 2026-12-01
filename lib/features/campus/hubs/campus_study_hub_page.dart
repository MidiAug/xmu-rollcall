import 'package:flutter/material.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/features/courseware/courseware_models.dart';
import 'package:xmu_rollcall/features/courseware/courseware_page.dart';
import 'package:xmu_rollcall/features/study_resources/study_resources_page.dart';

enum StudyHubTab { courseware, openResources }

/// Unified course & study materials hub combining TronClass courseware
/// and community open-source study repositories.
class CampusStudyHubPage extends StatefulWidget {
  const CampusStudyHubPage({
    super.key,
    this.initialTab = StudyHubTab.courseware,
  });

  final StudyHubTab initialTab;

  @override
  State<CampusStudyHubPage> createState() => _CampusStudyHubPageState();
}

class _CampusStudyHubPageState extends State<CampusStudyHubPage> {
  late StudyHubTab _tab;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
  }

  @override
  Widget build(BuildContext context) {
    return SubpageScaffold(
      title: '课程与资料',
      parentLabel: '工具',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppHubSectionTabs<StudyHubTab>(
            value: _tab,
            onChanged: (next) => setState(() => _tab = next),
            segments: const [
              AppSegment(value: StudyHubTab.courseware, label: '畅课课件'),
              AppSegment(value: StudyHubTab.openResources, label: '开源资料'),
            ],
          ),
          Expanded(
            child: AppAnimatedIndexedStack(
              index: _tab.index,
              children: const [
                CoursewarePage(
                  embedded: true,
                  initialTab: CoursewareTab.materials,
                  showTabControl: false,
                ),
                StudyResourcesPage(embedded: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
