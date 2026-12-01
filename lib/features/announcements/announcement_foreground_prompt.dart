import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/browser/campus_website.dart';
import 'package:xmu_rollcall/platform/platform_hooks.dart';

import 'announcement_controller.dart';
import 'announcement_models.dart';

/// Checks for unread serverless announcements on launch and when returning to
/// the foreground, presenting an R25 dialog only when the UI is unobstructed.
class AnnouncementForegroundPrompt extends ConsumerStatefulWidget {
  const AnnouncementForegroundPrompt({
    super.key,
    required this.navigatorKey,
    required this.child,
    this.startupDelay = const Duration(seconds: 2),
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  final Duration startupDelay;

  @override
  ConsumerState<AnnouncementForegroundPrompt> createState() =>
      _AnnouncementForegroundPromptState();
}

class _AnnouncementForegroundPromptState
    extends ConsumerState<AnnouncementForegroundPrompt>
    with WidgetsBindingObserver, WindowListener {
  bool _foreground = true;
  bool _presenting = false;
  Timer? _startupTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (PlatformHooks.isWindows) windowManager.addListener(this);
    _startupTimer = Timer(widget.startupDelay, () {
      if (mounted && _foreground) unawaited(_checkAndPresent());
    });
  }

  @override
  void dispose() {
    _startupTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (PlatformHooks.isWindows) windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _transition(state == AppLifecycleState.resumed);

  @override
  void onWindowFocus() => _transition(true);

  @override
  void onWindowBlur() => _transition(false);

  @override
  void onWindowMinimize() => _transition(false);

  void _transition(bool foreground) {
    if (_foreground == foreground) return;
    _foreground = foreground;
    if (foreground) unawaited(_checkAndPresent());
  }

  Future<void> _checkAndPresent() async {
    if (_presenting || !mounted || !_foreground) return;
    final item = await ref.read(announcementControllerProvider.notifier).check();
    if (!mounted || !_foreground || item == null) return;
    final navigator = widget.navigatorKey.currentState;
    if (_presenting ||
        navigator == null ||
        navigator.canPop() ||
        navigator.userGestureInProgress) {
      return;
    }
    final promptContext = navigator.overlay?.context;
    if (promptContext == null || !promptContext.mounted) return;

    _presenting = true;
    try {
      await _showAnnouncementDialog(promptContext, item);
      await ref
          .read(announcementControllerProvider.notifier)
          .markDismissed(item);
    } finally {
      _presenting = false;
    }
  }

  Future<void> _showAnnouncementDialog(
    BuildContext dialogHostContext,
    AppAnnouncement item,
  ) {
    final actionUri = item.safeActionUri;
    final actionLabel = (item.actionLabel?.isNotEmpty == true)
        ? item.actionLabel!
        : '查看详情';
    return showDialog<void>(
      context: dialogHostContext,
      builder: (dialogContext) {
        final p = AppPalette.of(dialogContext);
        final isWarning = item.level == AnnouncementLevel.warning;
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
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        isWarning ? AppIcons.error : AppIcons.info,
                        size: 20,
                        color: isWarning ? p.warning : p.primary,
                      ),
                      const SizedBox(width: AppSpace.sm),
                      Expanded(
                        child: Text(
                          item.title,
                          style: Theme.of(dialogContext).textTheme.titleMedium
                              ?.copyWith(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: p.ink,
                              ),
                        ),
                      ),
                      const SizedBox(width: AppSpace.xs),
                      AppSheetCloseButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.md),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Text(
                        item.body,
                        style: Theme.of(dialogContext).textTheme.bodyMedium
                            ?.copyWith(
                              fontSize: 14,
                              height: 1.55,
                              color: p.inkBody,
                            ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpace.lg),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (actionUri != null) ...[
                        AppButton(
                          label: actionLabel,
                          kind: AppButtonKind.secondary,
                          onPressed: () async {
                            Navigator.of(dialogContext).pop();
                            await openCampusWebsite(
                              dialogHostContext,
                              title: item.title,
                              url: actionUri,
                            );
                          },
                        ),
                        const SizedBox(width: AppSpace.sm),
                      ],
                      AppButton(
                        label: '我知道了',
                        kind: AppButtonKind.primary,
                        onPressed: () => Navigator.of(dialogContext).pop(),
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

  @override
  Widget build(BuildContext context) => widget.child;
}
