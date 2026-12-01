import 'package:flutter/material.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/features/courseware/courseware_models.dart';
import 'package:xmu_rollcall/features/courseware/courseware_page.dart';
import 'package:xmu_rollcall/features/notices/notices_page.dart';

enum NoticesHubTab { university, coursewareBulletins }

/// Unified notices & announcements hub combining public university/college
/// notices and TronClass course bulletins.
class CampusNoticesHubPage extends StatefulWidget {
  const CampusNoticesHubPage({
    super.key,
    this.initialTab = NoticesHubTab.university,
  });

  final NoticesHubTab initialTab;

  @override
  State<CampusNoticesHubPage> createState() => _CampusNoticesHubPageState();
}

class _CampusNoticesHubPageState extends State<CampusNoticesHubPage> {
  late NoticesHubTab _tab;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
  }

  @override
  Widget build(BuildContext context) {
    return SubpageScaffold(
      title: '通知与公告',
      parentLabel: '工具',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppHubSectionTabs<NoticesHubTab>(
            value: _tab,
            onChanged: (next) => setState(() => _tab = next),
            segments: const [
              AppSegment(value: NoticesHubTab.university, label: '校院通知'),
              AppSegment(
                value: NoticesHubTab.coursewareBulletins,
                label: '课程公告',
              ),
            ],
          ),
          Expanded(
            child: AppAnimatedIndexedStack(
              index: _tab.index,
              children: const [
                NoticesPage(embedded: true),
                CoursewarePage(
                  embedded: true,
                  initialTab: CoursewareTab.bulletins,
                  showTabControl: false,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
