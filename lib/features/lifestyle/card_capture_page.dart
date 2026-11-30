import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_toast.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';

import '../campus_card/campus_card_entry.dart';
import '../campus_card/campus_card_web_page.dart';
import 'card_capture.dart';

/// 开发模式专用：连接校园网后跑一次，把接入生活服务还缺的信息保存到本机。
///
/// 数据与诊断 → 开发采集 → 校园卡数据采集。只读，不写任何业务数据。
class CardCapturePage extends ConsumerStatefulWidget {
  const CardCapturePage({super.key});

  @override
  ConsumerState<CardCapturePage> createState() => _CardCapturePageState();
}

class _CardCapturePageState extends ConsumerState<CardCapturePage> {
  bool _running = false;
  String? _path;
  final List<String> _steps = [];

  Future<void> _captureCentral() async {
    setState(() {
      _running = true;
      _steps.clear();
      _path = null;
    });
    try {
      final central = await captureCentralConfig(
        onStep: (step) {
          if (mounted) setState(() => _steps.add('$step…'));
        },
      );
      final path = await saveCardCapture(<String, dynamic>{
        'kind': 'central-config',
        'capturedAt': DateTime.now().toIso8601String(),
        'central': central,
      });
      final statuses = <String>[];
      final steps = central['steps'];
      if (steps is Map) {
        for (final entry in steps.entries) {
          final value = entry.value;
          final status = value is Map ? value['status'] : null;
          statuses.add('${entry.key}: $status');
        }
      }
      await Clipboard.setData(ClipboardData(text: path));
      if (!mounted) return;
      setState(() {
        _path = path;
        _steps
          ..clear()
          ..addAll(statuses);
      });
      AppToast.show(context, '已保存并复制路径');
    } catch (error) {
      if (mounted) AppToast.show(context, '采集失败：$error');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _openCardPage() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => const CampusCardPage(captureAfterLogin: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final theme = Theme.of(context).textTheme;
    return PageScaffold(
      title: '校园卡数据采集',
      onBack: () => Navigator.of(context).pop(),
      child: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            Text(
              '连上校园网后执行。只请求学校配置和四个只读查询，不下单、不改密、不挂失。'
              '结果写在应用支持目录的 card-captures/ 下，路径会自动复制到剪贴板。',
              style: theme.bodyMedium?.copyWith(color: p.muted),
            ),
            const SizedBox(height: AppSpace.lg),
            Panel(
              outlined: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '中央配置',
                    style: theme.titleMedium?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: p.ink,
                    ),
                  ),
                  const SizedBox(height: AppSpace.xxs),
                  Text(
                    '学校列表、学校配置、菜单配置、大厅配置。'
                    '这几项能给到真实 H5 基址和电费/流水页的菜单路径。',
                    style: theme.bodySmall?.copyWith(color: p.muted),
                  ),
                  const SizedBox(height: AppSpace.md),
                  Row(
                    children: [
                      AppButton(
                        label: _running ? '采集中…' : '采集中央配置',
                        onPressed: _running ? null : _captureCentral,
                      ),
                      if (_path != null) ...[
                        const SizedBox(width: AppSpace.sm),
                        AppButton(
                          kind: AppButtonKind.secondary,
                          label: '再复制路径',
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: _path!),
                            );
                            if (context.mounted) {
                              AppToast.show(context, '路径已复制');
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                  if (_steps.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.sm),
                    for (final step in _steps)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpace.xxs),
                        child: Text(
                          step,
                          style: theme.bodySmall?.copyWith(color: p.muted),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpace.md),
            Panel(
              outlined: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '页面与只读接口',
                    style: theme.titleMedium?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: p.ink,
                    ),
                  ),
                  const SizedBox(height: AppSpace.xxs),
                  Text(
                    '打开小灵龙 H5，登录后自动采集当前页面文本和 '
                    'GetInfoByToken / GetAccountListBySno / GetBelieveInfoBySno / '
                    'GetCardStatusByAccount 的原始响应。会话凭据不落盘。',
                    style: theme.bodySmall?.copyWith(color: p.muted),
                  ),
                  const SizedBox(height: AppSpace.md),
                  AppButton(
                    kind: AppButtonKind.secondary,
                    label: '打开校园卡页面',
                    onPressed: _openCardPage,
                  ),
                ],
              ),
            ),
            if (_path != null) ...[
              const SizedBox(height: AppSpace.lg),
              SelectableText(
                _path!,
                style: theme.bodySmall?.copyWith(color: p.muted),
              ),
            ],
            const SizedBox(height: AppSpace.lg),
            Text(
              '入口地址：${campusCardServiceUri()}',
              style: theme.bodySmall?.copyWith(color: p.muted),
            ),
          ],
        ),
      ),
    );
  }
}
