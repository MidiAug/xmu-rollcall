import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';

/// Content-owned page header. Nothing is registered with the native window bar.
class DesktopPageHeader extends StatelessWidget {
  const DesktopPageHeader({
    super.key,
    required this.title,
    this.leading,
    this.subtitle,
    this.subtitleWidget,
    this.onBack,
    this.parentLabel,
    this.headerCenter,
    this.maxWidth,
    this.inlineSubtitle = false,
    this.keepActionsInline = false,
    this.actions = const [],
  });
  final String title;
  final Widget? leading;
  final String? subtitle;
  final Widget? subtitleWidget;
  final VoidCallback? onBack;
  final String? parentLabel;
  final Widget? headerCenter;
  final double? maxWidth;
  final bool inlineSubtitle;
  final bool keepActionsInline;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final isSubpage = onBack != null;
    final padX = AppSpace.pageXOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final effectiveMaxWidth =
            maxWidth ?? (isSubpage ? AppLayout.workspaceMaxWidth : double.infinity);
        final gutter = effectiveMaxWidth.isFinite
            ? ((constraints.maxWidth - effectiveMaxWidth) / 2)
                .clamp(0.0, double.infinity)
            : 0.0;
        final horizontalPad = gutter + padX;

        if (isSubpage) {
          final innerWidth = constraints.maxWidth - horizontalPad * 2;
          final compactCenter = headerCenter != null && innerWidth < 680;
          final breadcrumb = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _BreadcrumbBackButton(
                label: parentLabel ?? '返回',
                onPressed: onBack!,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  '/',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                    color: p.subtle,
                  ),
                ),
              ),
              Flexible(
                child: leading ??
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: p.ink,
                      ),
                    ),
              ),
            ],
          );
          final controls = Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          );
          return DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: p.divider)),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                horizontalPad,
                12,
                horizontalPad,
                compactCenter ? 10 : 10,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 36),
                    child: Row(
                      children: [
                        if (headerCenter != null && !compactCenter) ...[
                          Expanded(child: breadcrumb),
                          const SizedBox(width: 12),
                          headerCenter!,
                          if (actions.isNotEmpty) ...[
                            const SizedBox(width: 12),
                            controls,
                          ],
                        ] else ...[
                          Expanded(child: breadcrumb),
                          if (actions.isNotEmpty) ...[
                            const SizedBox(width: 16),
                            controls,
                          ],
                        ],
                      ],
                    ),
                  ),
                  if (compactCenter) ...[
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: headerCenter!,
                    ),
                  ],
                ],
              ),
            ),
          );
        }

        return Padding(
          padding: EdgeInsets.fromLTRB(horizontalPad, 16, horizontalPad, 16),
          child: Builder(
            builder: (context) {
              final heading = Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: inlineSubtitle
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (leading != null)
                          leading!
                        else
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.pageTitle.copyWith(color: p.ink),
                          ),
                        if (subtitleWidget != null && !inlineSubtitle) ...[
                          const SizedBox(height: 8),
                          subtitleWidget!,
                        ] else if (subtitle != null && !inlineSubtitle) ...[
                          const SizedBox(height: 8),
                          Text(
                            subtitle!,
                            style: TextStyle(fontSize: 13, color: p.muted),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (subtitle != null && inlineSubtitle) ...[
                    const SizedBox(width: 14),
                    Flexible(
                      child: Text(
                        subtitle!,
                        style: AppTypography.control.copyWith(color: p.ink),
                      ),
                    ),
                  ],
                ],
              );
              final controls = Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              );
              if (!keepActionsInline &&
                  constraints.maxWidth <
                      (inlineSubtitle ? 300 + actions.length * 52 : 420) *
                          MediaQuery.textScalerOf(context).scale(1) &&
                  actions.isNotEmpty) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [heading, const SizedBox(height: 16), controls],
                );
              }
              return Row(
                children: [
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Align(alignment: Alignment.centerLeft, child: heading),
                    ),
                  ),
                  if (actions.isNotEmpty) ...[const SizedBox(width: 20), controls],
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _BreadcrumbBackButton extends StatefulWidget {
  const _BreadcrumbBackButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  State<_BreadcrumbBackButton> createState() => _BreadcrumbBackButtonState();
}

class _BreadcrumbBackButtonState extends State<_BreadcrumbBackButton> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final fill = _pressed
        ? (p.isDark
              ? Colors.white.withValues(alpha: .10)
              : Colors.black.withValues(alpha: .075))
        : _hovered
        ? (p.isDark
              ? Colors.white.withValues(alpha: .06)
              : Colors.black.withValues(alpha: .045))
        : Colors.transparent;
    return Tooltip(
      message: '返回',
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPressed();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : AppMotion.instant,
            curve: AppMotion.instantCurve,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(
                color: _focused ? p.focus : AppPalette.clearOf(p.focus),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  AppIcons.back,
                  size: 14,
                  color: _hovered ? p.ink : p.muted,
                ),
                const SizedBox(width: 4),
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: _hovered ? p.ink : p.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One surface and one header for desktop roots and nested routes alike.
class DesktopPage extends StatelessWidget {
  const DesktopPage({
    super.key,
    required this.title,
    required this.child,
    this.headerLeading,
    this.showHeader = true,
    this.subtitle,
    this.subtitleWidget,
    this.onBack,
    this.parentLabel,
    this.headerCenter,
    this.maxWidth,
    this.actions = const [],
  });
  final String title;
  final Widget? headerLeading;
  final bool showHeader;
  final String? subtitle;
  final Widget? subtitleWidget;
  final VoidCallback? onBack;
  final String? parentLabel;
  final Widget? headerCenter;
  final double? maxWidth;
  final List<Widget> actions;
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
    color: AppPalette.of(context).canvas,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader)
          DesktopPageHeader(
            title: title,
            leading: headerLeading,
            subtitle: subtitle,
            subtitleWidget: subtitleWidget,
            onBack: onBack,
            parentLabel: parentLabel,
            headerCenter: headerCenter,
            maxWidth: maxWidth,
            actions: actions,
          ),
        Expanded(child: child),
      ],
    ),
  );
}
