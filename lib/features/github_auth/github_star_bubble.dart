import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_toast.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';

import 'github_auth_controller.dart';

/// Unobtrusive floating R25 bubble shown after GitHub binding when the user
/// has not yet starred `MidiAug/xmu-rollcall`. Already-starred users never see it.
class GithubStarBubble extends ConsumerWidget {
  const GithubStarBubble({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(githubAuthControllerProvider);
    final p = AppPalette.of(context);
    final visible = auth.shouldShowStarBubble;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.18),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: !visible
          ? const SizedBox.shrink(key: ValueKey('github-star-bubble-hidden'))
          : AppGlassSurface(
              key: const ValueKey('github-star-bubble-visible'),
              blur: 0,
              opacity: 1,
              cacheShadows:
                  !kIsWeb && defaultTargetPlatform == TargetPlatform.windows,
              borderRadius: BorderRadius.circular(AppRadii.card),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        auth.justStarred
                            ? '已点 Star，感谢你的支持'
                            : '觉得有帮助的话，欢迎给项目点个 Star',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: p.inkBody,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpace.xs + 2),
                    if (auth.starring)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    else
                      AppIconButton(
                        key: const ValueKey('github-star-bubble-star-btn'),
                        tooltip: auth.justStarred ? '已点 Star' : '给项目点 Star',
                        icon: Icon(
                          auth.justStarred ? AppIcons.starFill : AppIcons.star,
                          size: 18,
                          color: auth.justStarred ? p.warning : p.primary,
                        ),
                        onPressed: auth.justStarred
                            ? null
                            : () async {
                                final ok = await ref
                                    .read(githubAuthControllerProvider.notifier)
                                    .starProjectNow();
                                if (!ok && context.mounted) {
                                  final err = ref
                                      .read(githubAuthControllerProvider)
                                      .error;
                                  AppToast.show(context, err ?? '点 Star 失败');
                                }
                              },
                      ),
                    if (!auth.justStarred)
                      AppIconButton(
                        key: const ValueKey('github-star-bubble-close-btn'),
                        tooltip: '收起提示',
                        icon: Icon(AppIcons.close, size: 14, color: p.subtle),
                        onPressed: () => ref
                            .read(githubAuthControllerProvider.notifier)
                            .dismissStarBubble(),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Dialog for binding/unbinding a GitHub account (browser OAuth + PAT fallback).
Future<void> showGithubBindDialog(BuildContext context, WidgetRef ref) {
  final tokenController = TextEditingController();
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => Consumer(
      builder: (dialogContext, dialogRef, _) {
        final p = AppPalette.of(dialogContext);
        final auth = dialogRef.watch(githubAuthControllerProvider);
        final service = dialogRef.read(githubAuthServiceProvider);
        final controller = dialogRef.read(
          githubAuthControllerProvider.notifier,
        );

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
                          auth.isBound ? 'GitHub 账号已绑定' : '绑定 GitHub 账号',
                          style: Theme.of(dialogContext).textTheme.titleMedium
                              ?.copyWith(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: p.ink,
                              ),
                        ),
                      ),
                      AppSheetCloseButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.sm),
                  if (auth.isBound) ...[
                    Text(
                      '当前账号 @${auth.login}',
                      style: Theme.of(dialogContext).textTheme.bodyMedium
                          ?.copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: p.ink,
                          ),
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      'API 限额已提升至每小时 5000 次，令牌仅保存在本机安全存储且只用于访问 api.github.com。',
                      style: Theme.of(dialogContext).textTheme.bodySmall
                          ?.copyWith(fontSize: 13, color: p.muted),
                    ),
                    if (auth.hasStarred == false) ...[
                      const SizedBox(height: AppSpace.md),
                      SizedBox(
                        width: double.infinity,
                        child: AppButton(
                          label: auth.starring
                              ? '正在点 Star...'
                              : '给项目点个 Star 支持一下',
                          kind: AppButtonKind.primary,
                          onPressed: auth.starring
                              ? null
                              : () async {
                                  final ok = await controller.starProjectNow();
                                  if (ok && dialogContext.mounted) {
                                    AppToast.show(dialogContext, '感谢你的 Star');
                                  }
                                },
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpace.md),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        AppButton(
                          label: '解除绑定',
                          kind: AppButtonKind.secondary,
                          onPressed: () async {
                            await controller.unbind();
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop();
                            }
                            if (context.mounted) {
                              AppToast.show(context, '已解除 GitHub 绑定');
                            }
                          },
                        ),
                        const SizedBox(width: AppSpace.sm),
                        AppButton(
                          label: '完成',
                          kind: AppButtonKind.primary,
                          onPressed: () => Navigator.of(dialogContext).pop(),
                        ),
                      ],
                    ),
                  ] else ...[
                    Text(
                      '绑定后浏览开源学习资料目录树将享有每小时 5000 次请求额度，令牌仅加密保存在本机，绝不上传至任何第三方服务器。',
                      style: Theme.of(dialogContext).textTheme.bodySmall
                          ?.copyWith(
                            fontSize: 13,
                            height: 1.5,
                            color: p.muted,
                          ),
                    ),
                    const SizedBox(height: AppSpace.md),
                    SizedBox(
                      width: double.infinity,
                      child: AppButton(
                        label: auth.busy
                            ? '等待浏览器完成授权...'
                            : '在浏览器中授权绑定 GitHub',
                        kind: AppButtonKind.primary,
                        onPressed: auth.busy
                            ? null
                            : () async {
                                final ok = await controller.bindWithBrowser();
                                if (ok && dialogContext.mounted) {
                                  Navigator.of(dialogContext).pop();
                                  if (context.mounted) {
                                    AppToast.show(context, 'GitHub 绑定成功');
                                  }
                                }
                              },
                      ),
                    ),
                    if (!service.hasOAuthClientId) ...[
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        '提示：浏览器一键授权需在构建时配置 GITHUB_CLIENT_ID，当前可先展开下方使用 Token 绑定。',
                        style: Theme.of(dialogContext).textTheme.bodySmall
                            ?.copyWith(fontSize: 12, color: p.subtle),
                      ),
                    ],
                    if (auth.error != null) ...[
                      const SizedBox(height: AppSpace.sm),
                      Text(
                        auth.error!,
                        style: Theme.of(dialogContext).textTheme.bodySmall
                            ?.copyWith(fontSize: 12, color: p.danger),
                      ),
                    ],
                    const SizedBox(height: AppSpace.md),
                    SettingsSection(
                      padTop: false,
                      children: [
                        AppDisclosure(
                          title: '使用 GitHub Token 手动绑定',
                          subtitle: '无需 OAuth Client ID，支持 Fine-grained Token',
                          initiallyExpanded: !service.hasOAuthClientId,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpace.md,
                                0,
                                AppSpace.md,
                                AppSpace.md,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  TextField(
                                    controller: tokenController,
                                    obscureText: true,
                                    decoration: const InputDecoration(
                                      labelText: 'GitHub Access Token',
                                      hintText: 'ghp_... 或 github_pat_...',
                                    ),
                                  ),
                                  const SizedBox(height: AppSpace.sm),
                                  AppButton(
                                    label: auth.busy ? '正在校验...' : '校验并绑定',
                                    kind: AppButtonKind.secondary,
                                    onPressed: auth.busy
                                        ? null
                                        : () async {
                                            final ok = await controller
                                                .bindWithPersonalToken(
                                                  tokenController.text,
                                                );
                                            if (ok && dialogContext.mounted) {
                                              Navigator.of(dialogContext).pop();
                                              if (context.mounted) {
                                                AppToast.show(
                                                  context,
                                                  'GitHub 绑定成功',
                                                );
                                              }
                                            }
                                          },
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    ),
  ).whenComplete(tokenController.dispose);
}
