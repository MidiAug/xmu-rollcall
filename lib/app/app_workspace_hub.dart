import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';

/// Shared top section switcher for unified cross-platform capability hubs.
/// Uses a lightweight underline tab strip (Fluent Pivot / Linear style) so it
/// stays visually distinct from in-page pill [AppSegmentedControl] filters.
class AppHubSectionTabs<T> extends StatefulWidget {
  const AppHubSectionTabs({
    super.key,
    required this.value,
    required this.segments,
    required this.onChanged,
    this.trailing,
  });

  final T value;
  final List<AppSegment<T>> segments;
  final ValueChanged<T> onChanged;
  final Widget? trailing;

  @override
  State<AppHubSectionTabs<T>> createState() => _AppHubSectionTabsState<T>();
}

class _AppHubSectionTabsState<T> extends State<AppHubSectionTabs<T>> {
  final _nodes = <FocusNode>[];

  void _syncNodes() {
    while (_nodes.length < widget.segments.length) {
      _nodes.add(FocusNode());
    }
    while (_nodes.length > widget.segments.length) {
      _nodes.removeLast().dispose();
    }
  }

  @override
  void initState() {
    super.initState();
    _syncNodes();
  }

  @override
  void didUpdateWidget(covariant AppHubSectionTabs<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncNodes();
  }

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || widget.segments.isEmpty) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final focused = _nodes.indexWhere((n) => n.hasFocus);
    if (focused < 0) return KeyEventResult.ignored;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final int next;
    if (key == LogicalKeyboardKey.arrowRight) {
      next = (focused + (rtl ? -1 : 1)) % _nodes.length;
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      next = (focused + (rtl ? 1 : -1)) % _nodes.length;
    } else if (key == LogicalKeyboardKey.home) {
      next = 0;
    } else if (key == LogicalKeyboardKey.end) {
      next = _nodes.length - 1;
    } else {
      return KeyEventResult.ignored;
    }
    _nodes[next].requestFocus();
    final target = widget.segments[next].value;
    if (target != widget.value) {
      widget.onChanged(target);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final padX = AppSpace.pageXOf(context);
    final gap = touch ? AppSpace.md : AppSpace.lg;

    return ColoredBox(
      color: p.pageBackground(context),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.divider)),
        ),
        child: AppPageViewport(
          maxWidth: AppLayout.workspaceMaxWidth,
          builder: (context, insets) => Padding(
            padding: EdgeInsets.only(
              left: insets.left + padX,
              right: insets.right + padX,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Focus(
                    canRequestFocus: false,
                    includeSemantics: false,
                    onKeyEvent: _handleKey,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (var i = 0; i < widget.segments.length; i++) ...[
                            if (i > 0) SizedBox(width: gap),
                            _HubUnderlineTab(
                              focusNode: _nodes[i],
                              label: widget.segments[i].label,
                              icon: widget.segments[i].icon,
                              selected: widget.segments[i].value == widget.value,
                              touch: touch,
                              onTap: () {
                                final target = widget.segments[i].value;
                                if (target != widget.value) {
                                  widget.onChanged(target);
                                }
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (widget.trailing != null) ...[
                  const SizedBox(width: AppSpace.md),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: widget.trailing!,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HubUnderlineTab extends StatefulWidget {
  const _HubUnderlineTab({
    required this.focusNode,
    required this.label,
    required this.selected,
    required this.touch,
    required this.onTap,
    this.icon,
  });

  final FocusNode focusNode;
  final String label;
  final IconData? icon;
  final bool selected;
  final bool touch;
  final VoidCallback onTap;

  @override
  State<_HubUnderlineTab> createState() => _HubUnderlineTabState();
}

class _HubUnderlineTabState extends State<_HubUnderlineTab> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final height = widget.touch ? 44.0 : 40.0;
    final textColor = widget.selected || _hovered ? p.ink : p.muted;
    final baseStyle = Theme.of(context).textTheme.labelLarge ?? const TextStyle();

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: Focus(
        focusNode: widget.focusNode,
        onFocusChange: (value) => setState(() => _focused = value),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: SizedBox(
              height: height,
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 4,
                      ),
                      decoration: _focused
                          ? BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: p.primary, width: 1.5),
                            )
                          : null,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.icon != null) ...[
                            Icon(widget.icon, size: 15, color: textColor),
                            const SizedBox(width: 6),
                          ],
                          Text(
                            widget.label,
                            maxLines: 1,
                            style: baseStyle.copyWith(
                              color: textColor,
                              fontWeight: widget.selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (widget.selected)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        height: 2,
                        decoration: BoxDecoration(
                          color: p.primary,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(1),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared cross-platform summary strip displaying aligned KPI metrics.
class AppHubSummaryStrip extends StatelessWidget {
  const AppHubSummaryStrip({
    super.key,
    required this.metrics,
    this.trailing,
    this.padding = const EdgeInsets.all(AppSpace.md),
  });

  final List<AppMetric> metrics;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Panel(
      lifted: true,
      outlined: true,
      padding: padding,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final narrow = bounds.maxWidth < 520;
          final metricWrap = Wrap(
            spacing: narrow ? AppSpace.lg : AppSpace.xl,
            runSpacing: AppSpace.md,
            children: metrics,
          );
          if (trailing == null) return metricWrap;
          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                metricWrap,
                const SizedBox(height: AppSpace.sm),
                Align(alignment: Alignment.centerLeft, child: trailing!),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: metricWrap),
              const SizedBox(width: AppSpace.md),
              trailing!,
            ],
          );
        },
      ),
    );
  }
}

/// Standard two-pane master-detail container for desktop (>= 860px)
/// that degrades cleanly to single-pane list on narrow windows / mobile.
class AppMasterDetailLayout extends StatelessWidget {
  const AppMasterDetailLayout({
    super.key,
    required this.master,
    required this.detail,
    this.masterWidth = 320.0,
    this.breakpoint = 860.0,
  });

  final Widget master;
  final Widget detail;
  final double masterWidth;
  final double breakpoint;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        if (bounds.maxWidth < breakpoint) {
          return master;
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: masterWidth, child: master),
            VerticalDivider(width: 1, thickness: 1, color: p.divider),
            Expanded(child: detail),
          ],
        );
      },
    );
  }
}

/// Unified inline partial-failure / degraded-platform warning banner.
class AppPartialWarningBanner extends StatelessWidget {
  const AppPartialWarningBanner({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = '重试',
  });

  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Panel(
      inset: true,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      child: Row(
        children: [
          Icon(AppIcons.info, size: 16, color: p.warning),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              message,
              style: AppTypography.caption.copyWith(color: p.ink),
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: AppSpace.sm),
            AppTextLink(retryLabel, onPressed: onRetry!),
          ],
        ],
      ),
    );
  }
}

/// Preserves tab child state like [IndexedStack] while adding a subtle
/// fade + micro-slide transition on tab changes.
class AppAnimatedIndexedStack extends StatefulWidget {
  const AppAnimatedIndexedStack({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  @override
  State<AppAnimatedIndexedStack> createState() =>
      _AppAnimatedIndexedStackState();
}

class _AppAnimatedIndexedStackState extends State<AppAnimatedIndexedStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _fade;
  late Animation<Offset> _slide;
  int _direction = 1;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.tabSwitch,
      value: 1,
    );
    _rebuildAnimations();
  }

  void _rebuildAnimations() {
    final curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.springCurve,
    );
    _fade = Tween<double>(begin: 0.72, end: 1.0).animate(curved);
    _slide = Tween<Offset>(
      begin: Offset(0, 0.012 * _direction),
      end: Offset.zero,
    ).animate(curved);
  }

  @override
  void didUpdateWidget(covariant AppAnimatedIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      _direction = widget.index >= oldWidget.index ? 1 : -1;
      _rebuildAnimations();
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stack = IndexedStack(index: widget.index, children: widget.children);
    if (MediaQuery.disableAnimationsOf(context)) return stack;
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: stack),
    );
  }
}
