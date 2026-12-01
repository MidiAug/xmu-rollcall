import 'dart:async';

import 'package:file_selector/file_selector.dart' as file_selector;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:xmu_rollcall/app/app_page_routes.dart';
import 'package:xmu_rollcall/app/app_toast.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/cache/course_catalog_store.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/browser/campus_website.dart';
import 'package:xmu_rollcall/features/rollcall/rollcall_account.dart';
import 'package:xmu_rollcall/platform/platform_hooks.dart';

import 'courseware_models.dart';
import 'courseware_providers.dart';

const _splitPaneBreakpoint = 860.0;

/// Native TronClass courseware materials & course bulletins center.
class CoursewarePage extends ConsumerStatefulWidget {
  const CoursewarePage({
    super.key,
    this.initialCourseId,
    this.initialTab = CoursewareTab.materials,
    this.embedded = false,
    this.showTabControl = true,
  });

  final int? initialCourseId;
  final CoursewareTab initialTab;
  final bool embedded;
  final bool showTabControl;

  @override
  ConsumerState<CoursewarePage> createState() => _CoursewarePageState();
}

class _CoursewarePageState extends ConsumerState<CoursewarePage> {
  late CoursewareTab _tab;
  late final TextEditingController _searchController;
  int? _selectedBulletinId;
  final Map<int, double?> _downloadProgress = {};

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _searchController = TextEditingController();
    if (widget.initialCourseId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(selectedCoursewareCourseIdProvider.notifier).state =
            widget.initialCourseId;
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  int? _resolveSelectedCourseId(List<_CourseOption> options) {
    if (options.isEmpty) return null;
    final stored = ref.watch(selectedCoursewareCourseIdProvider);
    if (stored != null && options.any((o) => o.id == stored)) {
      return stored;
    }
    if (widget.initialCourseId != null &&
        options.any((o) => o.id == widget.initialCourseId)) {
      return widget.initialCourseId;
    }
    return options.first.id;
  }

  Future<void> _handleRefresh(int? courseId) async {
    if (courseId == null) return;
    final outcome = await ref
        .read(coursewareContentProvider(courseId).notifier)
        .refresh(manual: true);
    if (!mounted) return;
    switch (outcome) {
      case CoursewareRefreshOutcome.updated:
        AppToast.show(context, '课件与公告已更新');
      case CoursewareRefreshOutcome.throttled:
        AppToast.show(context, '刚刚刷新过，请稍后再试');
      case CoursewareRefreshOutcome.failed:
        AppToast.show(context, '刷新失败，已保留本地缓存', error: true);
      case CoursewareRefreshOutcome.signedOut:
        AppToast.show(context, '请先登录畅课账号');
    }
  }

  Future<void> _openUploadInWeb(CourseUploadFile upload) async {
    await openCampusWebsite(
      context,
      title: upload.name.isEmpty ? '课件预览' : upload.name,
      url: upload.blobUrl,
    );
  }

  Future<void> _copyUploadLink(CourseUploadFile upload) async {
    await Clipboard.setData(ClipboardData(text: upload.blobUrl.toString()));
    if (!mounted) return;
    AppToast.show(context, '已复制文件链接');
  }

  Future<void> _downloadUpload(CourseUploadFile upload) async {
    if (!upload.allowDownload || upload.deleted) {
      AppToast.show(context, '该文件仅支持在线查看');
      return;
    }
    if (_downloadProgress.containsKey(upload.id)) return;

    final fileName = _safeFileName(upload.name, fallbackId: upload.id);
    final ext = upload.extension;
    final repo = ref.read(coursewareRepositoryProvider);

    try {
      String? savePath;
      var shareAfter = false;

      if (PlatformHooks.isDesktop) {
        final location = await file_selector.getSaveLocation(
          suggestedName: fileName,
          acceptedTypeGroups: [
            if (ext.isNotEmpty)
              file_selector.XTypeGroup(
                label: upload.typeBadgeLabel,
                extensions: [ext],
              ),
          ],
        );
        if (location == null) {
          if (mounted) AppToast.show(context, '已取消保存');
          return;
        }
        savePath = location.path;
      } else {
        final dir = await getTemporaryDirectory();
        savePath = '${dir.path}/$fileName';
        shareAfter = true;
      }

      if (!mounted) return;
      setState(() => _downloadProgress[upload.id] = 0);

      await repo.downloadUpload(
        upload,
        savePath: savePath,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _downloadProgress[upload.id] = total > 0
                ? (received / total).clamp(0.0, 1.0)
                : null;
          });
        },
      );

      if (!mounted) return;
      if (shareAfter) {
        await SharePlus.instance.share(
          ShareParams(files: [XFile(savePath)], title: fileName),
        );
        if (mounted) AppToast.show(context, '已下载并交给系统打开');
      } else {
        AppToast.show(context, '已保存 $fileName');
      }
    } catch (_) {
      if (mounted) {
        AppToast.show(context, '下载失败，请稍后重试或改用网页打开', error: true);
      }
    } finally {
      if (mounted) {
        setState(() => _downloadProgress.remove(upload.id));
      }
    }
  }

  void _openBulletin(CourseBulletin bulletin, {required bool wide}) {
    if (wide) {
      setState(() => _selectedBulletinId = bulletin.id);
      return;
    }
    AppPageRoutes.push(
      context,
      CourseBulletinDetailPage(
        bulletin: bulletin,
        onOpenUpload: _openUploadInWeb,
        onCopyUpload: _copyUploadLink,
        onDownloadUpload: _downloadUpload,
        downloadProgressOf: (id) => _downloadProgress[id],
        isDownloading: (id) => _downloadProgress.containsKey(id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(selectedRollcallAccountProvider, (_, _) {
      if (!mounted) return;
      setState(() => _selectedBulletinId = null);
    });

    final auth = ref.watch(authControllerProvider);
    final coursesAsync = ref.watch(coursewareCoursesProvider);
    final courses = coursesAsync.valueOrNull ?? const <CatalogCourse>[];
    final options = [
      for (final c in courses)
        if ((int.tryParse(c.id) ?? 0) > 0)
          _CourseOption(id: int.parse(c.id), title: c.title),
    ];
    final selectedCourseId = _resolveSelectedCourseId(options);
    final contentState = selectedCourseId == null
        ? const CoursewareContentState()
        : ref.watch(coursewareContentProvider(selectedCourseId));

    final refreshAction = AppIconButton(
      tooltip: '刷新课件与公告',
      icon: const Icon(AppIcons.refresh),
      onPressed:
          !auth.isSignedIn ||
              selectedCourseId == null ||
              contentState.refreshing
          ? null
          : () => _handleRefresh(selectedCourseId),
    );
    final body = AppPageViewport(
        maxWidth: AppLayout.workspaceMaxWidth,
        builder: (context, insets) {
          final padX = AppSpace.pageXOf(context);
          final outerPadding = EdgeInsets.fromLTRB(
            insets.left + padX,
            AppSpace.md,
            insets.right + padX,
            insets.bottom + AppSpace.md,
          );

          if (!auth.isSignedIn) {
            return Padding(
              padding: outerPadding,
              child: const Panel(
                outlined: true,
                child: EmptyHint(
                  icon: AppIcons.login,
                  title: '请先登录畅课账号',
                  detail: '登录后可按课程查看课件资料与课程公告',
                ),
              ),
            );
          }

          if (coursesAsync.isLoading && options.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }

          if (options.isEmpty) {
            return Padding(
              padding: outerPadding,
              child: const Panel(
                outlined: true,
                child: EmptyHint(
                  icon: AppIcons.folder,
                  title: '暂无可用课程',
                  detail: '完成课程目录同步后将自动显示本学期课程',
                ),
              ),
            );
          }

          return LayoutBuilder(
            builder: (context, bounds) {
              final wide = bounds.maxWidth >= _splitPaneBreakpoint;
              final topBar = _buildTopBar(
                wide: wide,
                options: options,
                selectedCourseId: selectedCourseId!,
              );
              final partialBanner = _buildPartialErrorBanner(
                context,
                contentState.snapshot?.partialErrors ?? const [],
              );

              if (_tab == CoursewareTab.bulletins && wide) {
                return Padding(
                  padding: outerPadding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      topBar,
                      ?partialBanner,
                      const SizedBox(height: AppSpace.md),
                      Expanded(
                        child: _buildWideBulletins(
                          contentState: contentState,
                          courseId: selectedCourseId,
                        ),
                      ),
                    ],
                  ),
                );
              }

              if (_tab == CoursewareTab.materials && wide) {
                return Padding(
                  padding: outerPadding,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 224,
                        child: _CourseRail(
                          options: options,
                          selectedCourseId: selectedCourseId,
                          onSelect: (nextId) {
                            if (nextId == selectedCourseId) return;
                            ref
                                    .read(
                                      selectedCoursewareCourseIdProvider
                                          .notifier,
                                    )
                                    .state =
                                nextId;
                            setState(() => _selectedBulletinId = null);
                          },
                        ),
                      ),
                      const SizedBox(width: AppSpace.md),
                      Expanded(
                        child: CustomScrollView(
                          slivers: [
                            SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildTopBar(
                                    wide: true,
                                    options: options,
                                    selectedCourseId: selectedCourseId,
                                    showCourseSelect: false,
                                  ),
                                  ?partialBanner,
                                  const SizedBox(height: AppSpace.md),
                                ],
                              ),
                            ),
                            _buildMaterialsSliver(
                              contentState: contentState,
                              courseId: selectedCourseId,
                            ),
                          ],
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
                      AppSpace.md,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [topBar, ?partialBanner],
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
                    sliver: _tab == CoursewareTab.materials
                        ? _buildMaterialsSliver(
                            contentState: contentState,
                            courseId: selectedCourseId,
                          )
                        : _buildNarrowBulletinsSliver(
                            contentState: contentState,
                            courseId: selectedCourseId,
                          ),
                  ),
                ],
              );
            },
          );
        },
      );
    if (widget.embedded) {
      return body;
    }
    return SubpageScaffold(
      title: '课件与公告',
      actions: [refreshAction],
      body: body,
    );
  }

  Widget _buildTopBar({
    required bool wide,
    required List<_CourseOption> options,
    required int selectedCourseId,
    bool showCourseSelect = true,
  }) {
    final optionById = {for (final o in options) o.id: o};
    final courseSelect = AppShellSelect<int>(
      key: const ValueKey('courseware-course-select'),
      value: selectedCourseId,
      items: [for (final o in options) o.id],
      labelOf: (id) => optionById[id]?.title ?? '课程 $id',
      menuLabelOf: (id) => optionById[id]?.title ?? '课程 $id',
      menuTitle: '选择课程',
      semanticLabel: '选择课程',
      compact: wide,
      width: wide ? 240 : double.infinity,
      menuWidth: wide ? 320 : null,
      onChanged: (nextId) {
        if (nextId == selectedCourseId) return;
        ref.read(selectedCoursewareCourseIdProvider.notifier).state = nextId;
        setState(() => _selectedBulletinId = null);
      },
    );

    final tabControl = AppSegmentedControl<CoursewareTab>(
      key: const ValueKey('courseware-tab-segment'),
      value: _tab,
      compact: wide,
      expanded: !wide,
      trackOnTouch: true,
      onChanged: (next) => setState(() => _tab = next),
      segments: const [
        AppSegment(
          value: CoursewareTab.materials,
          label: '课件资料',
          icon: AppIcons.folder,
        ),
        AppSegment(
          value: CoursewareTab.bulletins,
          label: '课程公告',
          icon: AppIcons.notification,
        ),
      ],
    );

    final searchField = AppSearchField(
      key: const ValueKey('courseware-search-field'),
      hintText: _tab == CoursewareTab.materials
          ? '搜索章节、活动或课件文件名'
          : '搜索公告标题、发布人或正文',
      controller: _searchController,
      compact: true,
      onChanged: (_) => setState(() {}),
    );

    if (wide) {
      return Row(
        children: [
          if (showCourseSelect) ...[
            courseSelect,
            const SizedBox(width: AppSpace.sm),
          ],
          if (widget.showTabControl) ...[
            tabControl,
            const SizedBox(width: AppSpace.sm),
          ],
          Expanded(child: searchField),
          if (widget.embedded) ...[
            const SizedBox(width: AppSpace.xs),
            AppIconButton(
              tooltip: '刷新课件与公告',
              icon: const Icon(AppIcons.refresh),
              onPressed: contentStateRefreshing(selectedCourseId)
                  ? null
                  : () => _handleRefresh(selectedCourseId),
            ),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.embedded)
          Row(
            children: [
              Expanded(child: courseSelect),
              const SizedBox(width: AppSpace.xs),
              AppIconButton(
                tooltip: '刷新课件与公告',
                icon: const Icon(AppIcons.refresh),
                onPressed: contentStateRefreshing(selectedCourseId)
                    ? null
                    : () => _handleRefresh(selectedCourseId),
              ),
            ],
          )
        else
          courseSelect,
        if (widget.showTabControl) ...[
          const SizedBox(height: AppSpace.sm),
          tabControl,
        ],
        const SizedBox(height: AppSpace.sm),
        searchField,
      ],
    );
  }

  bool contentStateRefreshing(int courseId) =>
      ref.read(coursewareContentProvider(courseId)).refreshing;

  Widget? _buildPartialErrorBanner(BuildContext context, List<String> errors) {
    if (errors.isEmpty) return null;
    final p = AppPalette.of(context);
    return Padding(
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
                '部分内容暂不可用：${errors.join('、')}',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: p.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMaterialsSliver({
    required CoursewareContentState contentState,
    required int courseId,
  }) {
    if (contentState.loading && contentState.snapshot == null) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final snapshot = contentState.snapshot;
    if (snapshot == null) {
      return SliverToBoxAdapter(
        child: Panel(
          outlined: true,
          child: EmptyHint(
            icon: AppIcons.error,
            title: '课件加载失败',
            detail: '请检查校园网连接或重新登录后重试',
            action: AppButton(
              label: '重试',
              onPressed: () => _handleRefresh(courseId),
            ),
          ),
        ),
      );
    }

    final query = _searchController.text.trim();
    final groups = snapshot.groupMaterials(query: query);
    if (groups.isEmpty) {
      return SliverToBoxAdapter(
        child: Panel(
          outlined: true,
          child: EmptyHint(
            icon: AppIcons.folder,
            title: query.isEmpty ? '当前课程暂无课件资料' : '没有匹配的课件资料',
            detail: query.isEmpty ? '教师上传课件后可在此查看或下载' : '可尝试更换关键词或清空搜索框',
          ),
        ),
      );
    }

    return SliverList.separated(
      itemCount: groups.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpace.md),
      itemBuilder: (context, index) {
        final group = groups[index];
        return _MaterialGroupSection(
          group: group,
          onOpenUpload: _openUploadInWeb,
          onCopyUpload: _copyUploadLink,
          onDownloadUpload: _downloadUpload,
          downloadProgressOf: (id) => _downloadProgress[id],
          isDownloading: (id) => _downloadProgress.containsKey(id),
        );
      },
    );
  }

  Widget _buildWideBulletins({
    required CoursewareContentState contentState,
    required int courseId,
  }) {
    if (contentState.loading && contentState.snapshot == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final snapshot = contentState.snapshot;
    if (snapshot == null) {
      return Panel(
        outlined: true,
        child: EmptyHint(
          icon: AppIcons.error,
          title: '课程公告加载失败',
          detail: '请检查校园网连接或稍后重试',
          action: AppButton(
            label: '重试',
            onPressed: () => _handleRefresh(courseId),
          ),
        ),
      );
    }

    final query = _searchController.text.trim();
    final bulletins = snapshot.filterBulletins(query: query);
    if (bulletins.isEmpty) {
      return Panel(
        outlined: true,
        child: EmptyHint(
          icon: AppIcons.notification,
          title: query.isEmpty ? '当前课程暂无公告' : '没有匹配的课程公告',
          detail: query.isEmpty ? '教师发布课程通知后会显示在这里' : '可尝试更换关键词或清空搜索框',
        ),
      );
    }

    final selected = bulletins.firstWhere(
      (b) => b.id == _selectedBulletinId,
      orElse: () => bulletins.first,
    );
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
              itemCount: bulletins.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, thickness: 1, color: p.divider),
              itemBuilder: (context, index) {
                final item = bulletins[index];
                return _BulletinListRow(
                  bulletin: item,
                  selected: selected.id == item.id,
                  onTap: () => _openBulletin(item, wide: true),
                );
              },
            ),
          ),
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          flex: 6,
          child: Panel(
            key: const ValueKey('courseware-bulletin-reader-pane'),
            outlined: true,
            padding: EdgeInsets.zero,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpace.lg),
              child: _BulletinReaderContent(
                bulletin: selected,
                onOpenUpload: _openUploadInWeb,
                onCopyUpload: _copyUploadLink,
                onDownloadUpload: _downloadUpload,
                downloadProgressOf: (id) => _downloadProgress[id],
                isDownloading: (id) => _downloadProgress.containsKey(id),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNarrowBulletinsSliver({
    required CoursewareContentState contentState,
    required int courseId,
  }) {
    if (contentState.loading && contentState.snapshot == null) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final snapshot = contentState.snapshot;
    if (snapshot == null) {
      return SliverToBoxAdapter(
        child: Panel(
          outlined: true,
          child: EmptyHint(
            icon: AppIcons.error,
            title: '课程公告加载失败',
            detail: '请检查校园网连接或稍后重试',
            action: AppButton(
              label: '重试',
              onPressed: () => _handleRefresh(courseId),
            ),
          ),
        ),
      );
    }

    final query = _searchController.text.trim();
    final bulletins = snapshot.filterBulletins(query: query);
    if (bulletins.isEmpty) {
      return SliverToBoxAdapter(
        child: Panel(
          outlined: true,
          child: EmptyHint(
            icon: AppIcons.notification,
            title: query.isEmpty ? '当前课程暂无公告' : '没有匹配的课程公告',
            detail: query.isEmpty ? '教师发布课程通知后会显示在这里' : '可尝试更换关键词或清空搜索框',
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
          children: [
            for (var i = 0; i < bulletins.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: p.divider),
              _BulletinListRow(
                bulletin: bulletins[i],
                selected: false,
                onTap: () => _openBulletin(bulletins[i], wide: false),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CourseOption {
  const _CourseOption({required this.id, required this.title});

  final int id;
  final String title;
}

class _MaterialGroupSection extends StatelessWidget {
  const _MaterialGroupSection({
    required this.group,
    required this.onOpenUpload,
    required this.onCopyUpload,
    required this.onDownloadUpload,
    required this.downloadProgressOf,
    required this.isDownloading,
  });

  final CourseMaterialGroup group;
  final Future<void> Function(CourseUploadFile) onOpenUpload;
  final Future<void> Function(CourseUploadFile) onCopyUpload;
  final Future<void> Function(CourseUploadFile) onDownloadUpload;
  final double? Function(int uploadId) downloadProgressOf;
  final bool Function(int uploadId) isDownloading;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (final activity in group.activities) {
      final uploads = activity.activeUploads;
      if (uploads.isEmpty) {
        rows.add(_MaterialActivityHeaderRow(activity: activity));
        continue;
      }
      for (final upload in uploads) {
        rows.add(
          _UploadFileRow(
            upload: upload,
            activityTitle: activity.title,
            onOpen: () => onOpenUpload(upload),
            onCopy: () => onCopyUpload(upload),
            onDownload: upload.allowDownload
                ? () => onDownloadUpload(upload)
                : null,
            downloading: isDownloading(upload.id),
            progress: downloadProgressOf(upload.id),
          ),
        );
      }
    }

    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: 2,
            right: 2,
            bottom: AppSpace.sectionGap,
          ),
          child: Row(
            children: [
              Expanded(
                child: AppTruncatedText(
                  group.title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: p.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              AppStatusBadge(
                '${group.uploadCount} 个文件',
                tone: AppStatusTone.neutral,
              ),
            ],
          ),
        ),
        SettingsSection(
          padTop: false,
          hasLeading: false,
          children: rows,
        ),
      ],
    );
  }
}

class _MaterialActivityHeaderRow extends StatelessWidget {
  const _MaterialActivityHeaderRow({required this.activity});

  final CourseMaterialActivity activity;

  @override
  Widget build(BuildContext context) {
    final desc = activity.plainDescription;
    return SettingsRow(
      title: activity.title.isEmpty ? '未命名资料' : activity.title,
      truncateTitle: true,
      subtitle: desc.isEmpty ? '暂无附件' : desc,
      subtitleMaxLines: 2,
      trailing: const AppStatusBadge('资料', tone: AppStatusTone.neutral),
    );
  }
}

class _UploadFileRow extends StatelessWidget {
  const _UploadFileRow({
    required this.upload,
    this.activityTitle,
    required this.onOpen,
    required this.onCopy,
    this.onDownload,
    this.downloading = false,
    this.progress,
  });

  final CourseUploadFile upload;
  final String? activityTitle;
  final VoidCallback onOpen;
  final VoidCallback onCopy;
  final VoidCallback? onDownload;
  final bool downloading;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final theme = Theme.of(context);
    final dateText = _formatDate(upload.displayDate);
    final showActivity =
        activityTitle != null &&
        activityTitle!.isNotEmpty &&
        activityTitle != upload.name;

    return AppHoverSurface(
      outlined: false,
      quiet: true,
      borderRadius: BorderRadius.zero,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      onTap: onOpen,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTruncatedText(
                  upload.name.isEmpty ? '未命名文件' : upload.name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppStatusBadge(
                      upload.typeBadgeLabel,
                      tone: _toneForType(upload.typeBadgeLabel),
                    ),
                    if (!upload.allowDownload)
                      const AppStatusBadge(
                        '仅在线查看',
                        tone: AppStatusTone.warning,
                      ),
                    Text(
                      upload.formattedSize,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: p.muted,
                      ),
                    ),
                    if (dateText != null)
                      Text(
                        dateText,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: p.muted,
                        ),
                      ),
                    if (showActivity)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: AppTruncatedText(
                          activityTitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: p.muted,
                          ),
                        ),
                      ),
                  ],
                ),
                if (downloading) ...[
                  const SizedBox(height: 6),
                  LinearProgressIndicator(value: progress, minHeight: 3),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onDownload != null)
                AppIconButton(
                  tooltip: '下载文件',
                  icon: const Icon(AppIcons.download),
                  onPressed: downloading ? null : onDownload,
                ),
              AppIconButton(
                tooltip: '复制链接',
                icon: const Icon(AppIcons.copy),
                onPressed: onCopy,
              ),
              AppIconButton(
                tooltip: '在网页打开',
                icon: const Icon(AppIcons.externalLink),
                onPressed: onOpen,
              ),
            ],
          ),
        ],
      ),
    );
  }

  AppStatusTone _toneForType(String label) {
    switch (label) {
      case 'PDF':
        return AppStatusTone.danger;
      case 'PPT':
        return AppStatusTone.warning;
      case 'DOCX':
      case '代码':
        return AppStatusTone.accent;
      case '表格':
        return AppStatusTone.success;
      default:
        return AppStatusTone.neutral;
    }
  }
}

class _BulletinListRow extends StatelessWidget {
  const _BulletinListRow({
    required this.bulletin,
    required this.selected,
    required this.onTap,
  });

  final CourseBulletin bulletin;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final theme = Theme.of(context);
    final dateText = _formatDate(bulletin.displayDate);
    final summary = bulletin.summary;
    final attachCount = bulletin.activeUploads.length;

    return AppHoverSurface(
      outlined: false,
      borderRadius: BorderRadius.zero,
      backgroundColor: selected ? p.accentSoft : Colors.transparent,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppTruncatedText(
            bulletin.title.isEmpty ? '无标题公告' : bulletin.title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? p.primary : p.ink,
            ),
          ),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
            ),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (bulletin.authorName.isNotEmpty)
                Text(
                  bulletin.authorName,
                  style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
                ),
              if (dateText != null)
                Text(
                  dateText,
                  style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
                ),
              if (attachCount > 0)
                AppStatusBadge(
                  '$attachCount 个附件',
                  tone: AppStatusTone.accent,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BulletinReaderContent extends StatelessWidget {
  const _BulletinReaderContent({
    required this.bulletin,
    required this.onOpenUpload,
    required this.onCopyUpload,
    required this.onDownloadUpload,
    required this.downloadProgressOf,
    required this.isDownloading,
  });

  final CourseBulletin bulletin;
  final Future<void> Function(CourseUploadFile) onOpenUpload;
  final Future<void> Function(CourseUploadFile) onCopyUpload;
  final Future<void> Function(CourseUploadFile) onDownloadUpload;
  final double? Function(int uploadId) downloadProgressOf;
  final bool Function(int uploadId) isDownloading;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final theme = Theme.of(context);
    final dateText = _formatDateTime(bulletin.displayDate);
    final body = bulletin.plainTextContent;
    final uploads = bulletin.activeUploads;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SelectableText(
          bulletin.title.isEmpty ? '无标题公告' : bulletin.title,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: p.ink,
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        Wrap(
          spacing: AppSpace.md,
          runSpacing: AppSpace.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (bulletin.authorName.isNotEmpty)
              AppStatusBadge(bulletin.authorName, tone: AppStatusTone.neutral),
            if (dateText != null)
              Text(
                dateText,
                style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
              ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        Divider(height: 1, thickness: 1, color: p.divider),
        const SizedBox(height: AppSpace.md),
        SelectableText(
          body.isEmpty ? '该公告暂无正文内容。' : body,
          style: theme.textTheme.bodyMedium?.copyWith(
            height: 1.65,
            color: p.ink,
          ),
        ),
        if (uploads.isNotEmpty) ...[
          const SizedBox(height: AppSpace.lg),
          Row(
            children: [
              Expanded(
                child: Text(
                  '公告附件',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: p.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              AppStatusBadge(
                '${uploads.length} 个文件',
                tone: AppStatusTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sectionGap),
          SettingsSection(
            padTop: false,
            hasLeading: false,
            children: [
              for (final upload in uploads)
                _UploadFileRow(
                  upload: upload,
                  onOpen: () => onOpenUpload(upload),
                  onCopy: () => onCopyUpload(upload),
                  onDownload: upload.allowDownload
                      ? () => onDownloadUpload(upload)
                      : null,
                  downloading: isDownloading(upload.id),
                  progress: downloadProgressOf(upload.id),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Mobile / narrow detail screen for a single course bulletin.
class CourseBulletinDetailPage extends StatelessWidget {
  const CourseBulletinDetailPage({
    super.key,
    required this.bulletin,
    required this.onOpenUpload,
    required this.onCopyUpload,
    required this.onDownloadUpload,
    required this.downloadProgressOf,
    required this.isDownloading,
  });

  final CourseBulletin bulletin;
  final Future<void> Function(CourseUploadFile) onOpenUpload;
  final Future<void> Function(CourseUploadFile) onCopyUpload;
  final Future<void> Function(CourseUploadFile) onDownloadUpload;
  final double? Function(int uploadId) downloadProgressOf;
  final bool Function(int uploadId) isDownloading;

  @override
  Widget build(BuildContext context) {
    return SubpageScaffold(
      title: '公告详情',
      body: AppPageViewport(
        maxWidth: AppLayout.contentMaxWidth,
        builder: (context, insets) {
          final padX = AppSpace.pageXOf(context);
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              insets.left + padX,
              AppSpace.md,
              insets.right + padX,
              insets.bottom + AppSpace.lg,
            ),
            child: Panel(
              outlined: true,
              padding: const EdgeInsets.all(AppSpace.lg),
              child: _BulletinReaderContent(
                bulletin: bulletin,
                onOpenUpload: onOpenUpload,
                onCopyUpload: onCopyUpload,
                onDownloadUpload: onDownloadUpload,
                downloadProgressOf: downloadProgressOf,
                isDownloading: isDownloading,
              ),
            ),
          );
        },
      ),
    );
  }
}

String? _formatDate(DateTime? dt) {
  if (dt == null) return null;
  final local = dt.toLocal();
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

String? _formatDateTime(DateTime? dt) {
  if (dt == null) return null;
  final local = dt.toLocal();
  final date = _formatDate(local)!;
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$date $hh:$mm';
}

String _safeFileName(String raw, {required int fallbackId}) {
  final cleaned = raw
      .trim()
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ');
  if (cleaned.isEmpty) return 'courseware_$fallbackId';
  return cleaned;
}

class _CourseRail extends StatelessWidget {
  const _CourseRail({
    required this.options,
    required this.selectedCourseId,
    required this.onSelect,
  });

  final List<_CourseOption> options;
  final int selectedCourseId;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Panel(
      outlined: true,
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Text(
              '本学期课程',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: p.muted,
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              itemCount: options.length,
              separatorBuilder: (_, _) => const SizedBox(height: 2),
              itemBuilder: (context, index) {
                final option = options[index];
                return _CourseRailRow(
                  title: option.title,
                  selected: option.id == selectedCourseId,
                  onTap: () => onSelect(option.id),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CourseRailRow extends StatefulWidget {
  const _CourseRailRow({
    required this.title,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_CourseRailRow> createState() => _CourseRailRowState();
}

class _CourseRailRowState extends State<_CourseRailRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final fill = widget.selected
        ? p.accentSoft
        : _hovered
        ? (p.isDark
              ? Colors.white.withValues(alpha: .05)
              : Colors.black.withValues(alpha: .035))
        : Colors.transparent;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : AppMotion.instant,
          curve: AppMotion.instantCurve,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: AppTruncatedText(
            widget.title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
              color: widget.selected ? p.primary : p.ink,
            ),
          ),
        ),
      ),
    );
  }
}
