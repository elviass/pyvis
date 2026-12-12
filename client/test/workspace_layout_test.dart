import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pyvis_editor/main.dart';
import 'package:pyvis_editor/welcome_workspace.dart';

void main() {
  testWidgets('macOS releases the window controls inset in full screen on both toolbars', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    const channel = MethodChannel('dev.pyvis/editor_commands');
    final messenger = tester.binding.defaultBinaryMessenger;
    double inset(bool full) => full ? 0 : 88;
    messenger.setMockMethodCallHandler(
        channel, (call) async => call.method == 'toolbarInset' ? inset(true) : null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    double titleX() => tester.getTopLeft(find.text('Pyvis').first).dx;
    Future<void> switchMode(bool full, {bool welcome = true}) async {
      await messenger.handlePlatformMessage(
          channel.name, channel.codec.encodeMethodCall(MethodCall('toolbarInset', inset(full))), (_) {});
      final settings = tester.getCenter(find.byTooltip('设置').first);
      final brand = find.text('Pyvis').first;
      for (final ms in [0, 16, 114, 180]) {
        await tester.pump(Duration(milliseconds: ms));
        expect(tester.getCenter(find.byTooltip('设置').first), settings);
        if (welcome) {
          expect(titleX(), full ? 44 : 118);
          expect(tester.getCenter(brand).dy, 21);
          final icon = find.byWidgetPredicate((w) => w is Image && w.width == 22 && w.height == 22).first;
          expect(tester.getTopLeft(icon).dx, titleX() - 30);
          expect(tester.getCenter(icon).dy, 21);
        }
      }
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const PyvisApp(startOnWelcome: true));
    await tester.pumpAndSettle();
    expect(titleX(), 44);
    await switchMode(false);
    expect(titleX(), 118);
    expect(tester.getCenter(find.text('Pyvis').first).dy, 21);
    expect(tester.getCenter(find.byTooltip('设置')).dy, 21);
    await switchMode(true);
    expect(titleX(), 44);
    await tester.tap(find.byTooltip('关闭欢迎页'));
    await tester.pumpAndSettle();
    double homeX() => tester.getTopLeft(find.byTooltip('返回欢迎页').first).dx;
    final fullX = homeX();
    await switchMode(false, welcome: false);
    expect(homeX() - fullX, 80);
    expect(tester.getCenter(find.byTooltip('返回欢迎页').first).dy, 21);
    expect(tester.getCenter(find.byTooltip('演示运行').first).dy, 21);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }, skip: !Platform.isMacOS, variant: const TargetPlatformVariant({TargetPlatform.macOS}));

  testWidgets('start actions fit a short workspace and remain reachable on phones', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(740, 540);
    await tester.pumpWidget(const PyvisApp(startOnWelcome: true));
    await tester.pumpAndSettle();
    expect(find.text('打开示例').hitTestable(), findsOneWidget);
    expect(find.text('学习提问').hitTestable(), findsOneWidget);
    for (final width in [390.0, 320.0]) {
      tester.view.physicalSize = Size(width, 760);
      await tester.pumpAndSettle();
      expect(find.byType(WelcomeProjects), findsNothing);
      expect(find.byTooltip('项目').hitTestable(), findsOneWidget);
      expect(find.text('打开示例').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byTooltip('关闭欢迎页'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('直接运行').hitTestable(), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }, variant: const TargetPlatformVariant({TargetPlatform.macOS}));

  testWidgets('recent projects can be filtered, cleared and opened', (tester) async {
    String? opened;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: WelcomeProjects(
      projects: const ['/work/alpha', '/work/beta'],
      pick: () {},
      create: () {},
      open: (path) => opened = path,
    ))));
    await tester.enterText(find.byType(TextField), 'BETA');
    await tester.pump();
    expect(find.text('alpha'), findsNothing);
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pump();
    await tester.tap(find.text('alpha'));
    expect(opened, '/work/alpha');
  });
}
