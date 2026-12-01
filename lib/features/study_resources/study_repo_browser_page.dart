import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_settings_glyph.dart';
import 'package:xmu_rollcall/app/app_toast.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/browser/campus_website.dart';

import 'study_resource_models.dart';
import 'study_resource_providers.dart';

/// Built-in GitHub repository directory tree browser with breadcrumb
/// navigation, collapsible README preview, and accelerated file opening.
class StudyRepoBrowserPage extends ConsumerStatefulWidget {
  const StudyRepoBrowserPage({
    super.key,
    required this.item,
    this.initialBranch,
  });

  final StudyResourceItem item;
  final String? initialBranch;

  @override
  ConsumerState<StudyRepoBrowserPage> createState() =>
      _StudyRepoBrowserPageState();
}

class _StudyRepoBrowserPageState extends ConsumerState<StudyRepoBrowserPage> {
  final List<String> _pathSegments = <String>[];
  late String _branch;
  StudyDirectoryState? _dirState;
  bool _loading = true;
  Object? _error;

  String? _readmeText;
  bool _readmeLoading = false;
  String? _readmeError;
  String _readmeLoadedForPath = '';

  String get _currentPath => _pathSegments.join('/');

  @override
  void initState() {
    super.initState();
    _branch = widget.initialBranch?.isNotEmpty == true
        ? widget.initialBranch!
        : widget.item.defaultBranch;
    unawaited(_loadDirectory());
  }

  Future<void> _loadDirectory({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
      _readmeText = null;
      _readmeError = null;
      _readmeLoading = false;
      _readmeLoadedForPath = '';
    });
    final targetPath = _currentPath;
    try {
      final result = await loadStudyDirectory(
        ref,
        StudyDirectoryRequest(
          item: widget.item,
          branch: _branch,
          path: targetPath,
        ),
        forceRefresh: forceRefresh,
      );
      if (!mounted || _currentPath != targetPath) return;
      setState(() {
        _dirState = result;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || _currentPath != targetPath) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _loadReadme(StudyRepoEntry entry) async {
    if (_readmeLoading || _readmeLoadedForPath == entry.path) return;
    final rawUrl = entry.downloadUrl;
    if (rawUrl == null || rawUrl.isEmpty) return;
    setState(() {
      _readmeLoading = true;
      _readmeError = null;
    });
    try {
      final prefs = ref.read(studyResourcePrefsProvider);
      final client = ref.read(studyResourceGithubClientProvider);
      final content = await client.fetchTextPreview(rawUrl, prefs: prefs);
      if (!mounted) return;
      setState(() {
        _readmeText = content;
        _readmeLoadedForPath = entry.path;
        _readmeLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _readmeError = '说明文档加载失败，可通过加速网页查看完整内容';
        _readmeLoading = false;
      });
    }
  }

  void _enterDirectory(String path) {
    final parts = path.split('/').where((s) => s.isNotEmpty).toList();
    setState(() {
      _pathSegments
        ..clear()
        ..addAll(parts);
    });
    unawaited(_loadDirectory());
  }

  void _navigateToDepth(int depth) {
    if (depth == _pathSegments.length) return;
    setState(() {
      _pathSegments.removeRange(depth, _pathSegments.length);
    });
    unawaited(_loadDirectory());
  }

  Future<void> _openCurrentFolderAccelerated() async {
    final prefs = ref.read(studyResourcePrefsProvider);
    final rawUrl = _currentPath.isEmpty
        ? widget.item.githubUrl
        : '${widget.item.githubUrl}/tree/$_branch/$_currentPath';
    await openCampusWebsite(
      context,
      title: widget.item.title,
      url: prefs.resolveWebUrl(rawUrl),
    );
  }

  Future<void> _showFileSheet(StudyRepoEntry entry) async {
    final prefs = ref.read(studyResourcePrefsProvider);
    final rawDownload = entry.downloadUrl;
    final fallbackHtml =
        entry.htmlUrl ?? '${widget.item.githubUrl}/blob/$_branch/${entry.path}';
    final targetUri = rawDownload != null && rawDownload.isNotEmpty
        ? prefs.resolveDownloadUrl(rawDownload)
        : prefs.resolveWebUrl(fallbackHtml);
    final originUri = Uri.parse(fallbackHtml);

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final p = AppPalette.of(dialogContext);
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.all(AppSpace.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Panel(
              padding: const EdgeInsets.all(AppSpace.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          entry.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(dialogContext).textTheme.titleMedium
                              ?.copyWith(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: p.ink,
                              ),
                        ),
                      ),
                      const SizedBox(width: AppSpace.sm),
                      AppSheetCloseButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    entry.path,
                    style: Theme.of(dialogContext).textTheme.bodySmall
                        ?.copyWith(fontSize: 12, color: p.subtle),
                  ),
                  if (entry.sizeBytes > 0) ...[
                    const SizedBox(height: AppSpace.sm),
                    Text(
                      '文件大小 ${formatStudyFileSize(entry.sizeBytes)}',
                      style: Theme.of(dialogContext).textTheme.bodySmall
                          ?.copyWith(fontSize: 13, color: p.muted),
                    ),
                  ],
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    '当前线路 ${prefs.mirrorMode.label}',
                    style: Theme.of(dialogContext).textTheme.bodySmall
                        ?.copyWith(fontSize: 12, color: p.muted),
                  ),
                  const SizedBox(height: AppSpace.lg),
                  SizedBox(
                    width: double.infinity,
                    child: AppButton(
                      label: prefs.mirrorMode == StudyMirrorMode.direct
                          ? '打开或下载文件'
                          : '加速打开或下载',
                      kind: AppButtonKind.primary,
                      onPressed: () async {
                        Navigator.of(dialogContext).pop();
                        await openCampusWebsite(
                          context,
                          title: entry.name,
                          url: targetUri,
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Row(
                    children: [
                      Expanded(
                        child: AppButton(
                          label: '复制加速链接',
                          kind: AppButtonKind.secondary,
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: targetUri.toString()),
                            );
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop();
                            }
                            if (mounted) {
                              AppToast.show(context, '已复制文件链接');
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: AppSpace.sm),
                      Expanded(
                        child: AppButton(
                          label: '查看原站页面',
                          kind: AppButtonKind.secondary,
                          onPressed: () async {
                            Navigator.of(dialogContext).pop();
                            await openCampusWebsite(
                              context,
                              title: entry.name,
                              url: originUri,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  AppSettingsGlyphKind _glyphForEntry(StudyRepoEntry entry) {
    if (entry.isDirectory) return AppSettingsGlyphKind.database;
    return switch (entry.extension) {
      'c' ||
      'cpp' ||
      'h' ||
      'hpp' ||
      'py' ||
      'java' ||
      'dart' ||
      'js' ||
      'ts' ||
      'tex' ||
      'typ' ||
      'sh' => AppSettingsGlyphKind.code,
      'zip' || 'rar' || '7z' || 'tar' || 'gz' => AppSettingsGlyphKind.trayDown,
      _ => AppSettingsGlyphKind.fileText,
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final prefs = ref.watch(studyResourcePrefsProvider);
    final listing = _dirState?.listing;
    final readme = listing?.readmeEntry;

    return SubpageScaffold(
      title: widget.item.title,
      actions: [
        AppIconButton(
          tooltip: '刷新当前目录',
          icon: const Icon(AppIcons.refresh, size: 18),
          onPressed: _loading ? null : () => _loadDirectory(forceRefresh: true),
        ),
        AppIconButton(
          tooltip: '加速打开网页',
          icon: const Icon(AppIcons.externalLink, size: 18),
          onPressed: _openCurrentFolderAccelerated,
        ),
      ],
      body: AppPageViewport(
        maxWidth: AppLayout.workspaceMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            _BreadcrumbBar(
              repoName: widget.item.fullName,
              segments: _pathSegments,
              mirrorLabel: prefs.mirrorMode.label,
              onSelectDepth: _navigateToDepth,
            ),
            const SizedBox(height: AppSpace.md),
            if (_dirState?.warning != null) ...[
              Panel(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.md,
                  vertical: AppSpace.sm + 2,
                ),
                child: Row(
                  children: [
                    Icon(AppIcons.info, size: 16, color: p.warning),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: Text(
                        _dirState!.warning!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 13,
                          color: p.inkBody,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    AppButton(
                      label: '网页浏览',
                      kind: AppButtonKind.secondary,
                      compact: true,
                      onPressed: _openCurrentFolderAccelerated,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.md),
            ],
            if (_loading) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpace.xl),
                child: Center(child: CircularProgressIndicator()),
              ),
            ] else if (_error != null && listing == null) ...[
              EmptyHint(
                icon: AppIcons.error,
                title: _error is StudyRateLimitException
                    ? 'GitHub 接口请求受限'
                    : '目录加载失败',
                detail: _error is StudyRateLimitException
                    ? '匿名接口配额已用完，可直接通过加速网页浏览完整文件。'
                    : '请检查网络连接，或直接使用加速网页访问仓库。',
                action: Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.sm,
                  alignment: WrapAlignment.center,
                  children: [
                    AppButton(
                      label: '加速打开网页',
                      kind: AppButtonKind.primary,
                      onPressed: _openCurrentFolderAccelerated,
                    ),
                    AppButton(
                      label: '重试',
                      kind: AppButtonKind.secondary,
                      onPressed: () => _loadDirectory(forceRefresh: true),
                    ),
                  ],
                ),
              ),
            ] else if (listing != null) ...[
              if (readme != null) ...[
                SettingsSection(
                  children: [
                    AppDisclosure(
                      title: '仓库说明（${readme.name}）',
                      subtitle: '展开查看当前目录介绍与使用提示',
                      children: [
                        _LazyReadmeBody(
                          key: ValueKey('readme-${readme.path}'),
                          onReveal: () => unawaited(_loadReadme(readme)),
                          loading: _readmeLoading,
                          error: _readmeError,
                          text: _readmeText,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
              ],
              if (listing.entries.isEmpty)
                const EmptyHint(
                  icon: AppIcons.folder,
                  title: '当前目录为空',
                  detail: '可以返回上级目录或通过网页查看其他分支。',
                )
              else
                SettingsSection(
                  children: [
                    for (final entry in listing.entries)
                      SettingsRow(
                        leading: AppSettingsGlyph(
                          _glyphForEntry(entry),
                          color: entry.isDirectory ? p.primary : p.muted,
                        ),
                        title: entry.name,
                        truncateTitle: true,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!entry.isDirectory && entry.sizeBytes > 0) ...[
                              Text(
                                formatStudyFileSize(entry.sizeBytes),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(fontSize: 12, color: p.subtle),
                              ),
                              const SizedBox(width: AppSpace.sm),
                            ],
                            Icon(
                              entry.isDirectory
                                  ? AppIcons.right
                                  : AppIcons.download,
                              size: 15,
                              color: p.subtle,
                            ),
                          ],
                        ),
                        onTap: () {
                          if (entry.isDirectory) {
                            _enterDirectory(entry.path);
                          } else {
                            unawaited(_showFileSheet(entry));
                          }
                        },
                      ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BreadcrumbBar extends StatelessWidget {
  const _BreadcrumbBar({
    required this.repoName,
    required this.segments,
    required this.mirrorLabel,
    required this.onSelectDepth,
  });

  final String repoName;
  final List<String> segments;
  final String mirrorLabel;
  final ValueChanged<int> onSelectDepth;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Panel(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm + 2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: AppTruncatedText(
                  repoName,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    color: p.subtle,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: p.pillMuted,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  mirrorLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 11,
                    color: p.muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.xs + 2),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppButton(
                label: '根目录',
                kind: segments.isEmpty
                    ? AppButtonKind.primary
                    : AppButtonKind.secondary,
                compact: true,
                onPressed: segments.isEmpty ? null : () => onSelectDepth(0),
              ),
              for (var i = 0; i < segments.length; i++) ...[
                Icon(AppIcons.right, size: 12, color: p.subtle),
                AppButton(
                  label: segments[i],
                  kind: i == segments.length - 1
                      ? AppButtonKind.primary
                      : AppButtonKind.secondary,
                  compact: true,
                  onPressed: i == segments.length - 1
                      ? null
                      : () => onSelectDepth(i + 1),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _LazyReadmeBody extends StatefulWidget {
  const _LazyReadmeBody({
    super.key,
    required this.onReveal,
    required this.loading,
    required this.error,
    required this.text,
  });

  final VoidCallback onReveal;
  final bool loading;
  final String? error;
  final String? text;

  @override
  State<_LazyReadmeBody> createState() => _LazyReadmeBodyState();
}

class _LazyReadmeBodyState extends State<_LazyReadmeBody> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onReveal();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.md,
        0,
        AppSpace.md,
        AppSpace.md,
      ),
      child: widget.loading
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpace.md),
              child: Center(child: CircularProgressIndicator()),
            )
          : widget.error != null
          ? Text(
              widget.error!,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: p.muted),
            )
          : SelectableText(
              widget.text ?? '',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 13,
                height: 1.55,
                color: p.inkBody,
              ),
            ),
    );
  }
}
