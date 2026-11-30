import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import 'package:xmu_rollcall/features/lifestyle/card_capture_page.dart';

import '../fixtures/desktop_ui_capture.dart';

void main() {
  initializeDesktopUiCapture();
  setUpAll(loadDesktopUiCaptureFonts);

  for (final width in [360.0, 960.0]) {
    testWidgets('开发采集页给出两种采集入口 $width', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final capture = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          child: RepaintBoundary(
            key: capture,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: desktopCaptureTheme(
                AppTheme.light().copyWith(
                  platform: width < 600
                      ? TargetPlatform.android
                      : TargetPlatform.windows,
                ),
              ),
              home: const CardCapturePage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('采集中央配置'), findsOneWidget);
      expect(find.text('打开校园卡页面'), findsOneWidget);
      if (Platform.environment['CAPTURE_CARD_CAPTURE'] == '1') {
        await tester.runAsync(() async {
          final image =
              await (capture.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('build/card-capture-review').create(recursive: true);
          await File(
            'build/card-capture-review/capture-$width.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    });
  }
}
