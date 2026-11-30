import 'package:flutter/material.dart';

/// Hosts a subpage inside a desktop split-view right pane with its own
/// isolated [Navigator]. Deeper pushes stay inside the pane, and popping the
/// pane's root page calls [onClose] instead of popping the parent workspace.
class AppDetailPane extends StatefulWidget {
  const AppDetailPane({
    super.key,
    required this.paneKey,
    required this.child,
    required this.onClose,
  });

  final Object paneKey;
  final Widget child;
  final VoidCallback onClose;

  @override
  State<AppDetailPane> createState() => _AppDetailPaneState();
}

class _AppDetailPaneState extends State<AppDetailPane> {
  late _PaneObserver _observer;

  @override
  void initState() {
    super.initState();
    _observer = _PaneObserver(_handleRootPop);
  }

  @override
  void didUpdateWidget(covariant AppDetailPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paneKey != widget.paneKey) {
      _observer = _PaneObserver(_handleRootPop);
    }
  }

  void _handleRootPop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onClose();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: Navigator(
        key: ValueKey(widget.paneKey),
        observers: [_observer],
        initialRoute: '/pane',
        onGenerateInitialRoutes: (state, initialRoute) => [
          PageRouteBuilder<void>(
            settings: const RouteSettings(name: '/root'),
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
          PageRouteBuilder<void>(
            settings: const RouteSettings(name: '/pane'),
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (_, _, _) => widget.child,
          ),
        ],
      ),
    );
  }
}

class _PaneObserver extends NavigatorObserver {
  _PaneObserver(this.onRootPop);
  final VoidCallback onRootPop;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route.settings.name == '/pane') {
      onRootPop();
    }
  }
}
