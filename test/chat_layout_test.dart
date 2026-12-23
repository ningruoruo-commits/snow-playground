import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_playground/snow_playground.dart';

import '../example/lib/main.dart' show Demo;

void main() {
  for (final desktop in [true, false]) {
    testWidgets(
        'demo: ${desktop ? "desktop" : "touch"} interaction and navigation',
        (t) async {
      debugDefaultTargetPlatformOverride =
          desktop ? TargetPlatform.macOS : TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize =
          desktop ? const Size(850, 700) : const Size(393, 852);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      // Optional local screenshot fonts; these are not a package dependency.
      final font = Platform.environment['SNOW_PREVIEW_FONT'];
      final icons = Platform.environment['SNOW_PREVIEW_ICONS'];
      if (font != null && icons != null) {
        await t.runAsync(() async {
          final textLoader = FontLoader('SnowPreview')
            ..addFont(Future.value(
                ByteData.sublistView(File(font).readAsBytesSync())));
          await textLoader.load();
          final iconLoader = FontLoader('MaterialIcons')
            ..addFont(Future.value(
                ByteData.sublistView(File(icons).readAsBytesSync())));
          await iconLoader.load();
        });
      }
      await t.pumpWidget(RepaintBoundary(
          key: const ValueKey('capture'),
          child: Demo(fontFamily: font == null ? null : 'SnowPreview')));
      await t.pump(const Duration(milliseconds: 200));
      final field = find.byKey(const ValueKey('snow-field'));
      final box = t.getRect(field), ground = box.bottom - 3;
      Offset pos(double x, double y) => Offset(box.left + x, ground - y);
      String state() => t
          .widget<Semantics>(find.byKey(const ValueKey('snow-scene-state')))
          .properties
          .label!;
      SnowCover cover() {
        final paint = t
            .widgetList<CustomPaint>(
                find.descendant(of: field, matching: find.byType(CustomPaint)))
            .firstWhere(
                (w) => w.painter.runtimeType.toString() == '_SnowPainter');
        final dynamic painter = paint.painter;
        return painter.cover as SnowCover;
      }

      Future<void> roll(double a, double b) async {
        final g = await t.startGesture(pos(a, 6),
            kind: desktop
                ? ui.PointerDeviceKind.mouse
                : ui.PointerDeviceKind.touch);
        if (!desktop) await t.pump(const Duration(milliseconds: 240));
        final dx = (b - a).sign * 10;
        for (var x = a + dx; dx > 0 ? x <= b : x >= b; x += dx) {
          await g.moveTo(pos(x, 6));
          await t.pump(const Duration(milliseconds: 16));
        }
        await g.up();
        if (desktop) await g.removePointer();
        await t.pump(const Duration(milliseconds: 350));
      }

      await roll(20, 110);
      await roll(240, 160);
      final r = desktop ? 24.0 : 19.0;
      final lift = await t.startGesture(pos(160, r),
          kind: desktop
              ? ui.PointerDeviceKind.mouse
              : ui.PointerDeviceKind.touch);
      await lift.moveTo(pos(160, 3 * r - 3));
      await lift.moveTo(pos(110, 3 * r - 3));
      await lift.up();
      if (desktop) await lift.removePointer();
      await t.pump(const Duration(milliseconds: 430));
      expect(state(), contains('双球 1'));
      expect(find.textContaining('雪人 ×'), findsNothing);
      expect(find.byKey(const ValueKey('snow-close')), findsNothing);
      await t.enterText(find.byType(TextField), 'A snowy evening');
      await t.tap(find.byTooltip('Send'));
      await t.pump();
      expect(find.text('A snowy evening'), findsOneWidget);
      expect(state(), contains('双球 1'));
      if (desktop) {
        await roll(310, 160);
        final third =
            await t.startGesture(pos(160, r), kind: ui.PointerDeviceKind.mouse);
        await third.moveTo(pos(160, 5 * r - 6));
        await third.moveTo(pos(110, 5 * r - 6));
        await third.up();
        await third.removePointer();
        await t.pump(const Duration(milliseconds: 430));
        expect(state(), contains('三球 1'));
        await t.tap(find.byTooltip('Change theme'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 350));
      }
      final out = Platform.environment['SNOW_PREVIEW'];
      if (out != null) {
        await t.runAsync(() async {
          final image = await t
              .renderObject<RenderRepaintBoundary>(
                  find.byKey(const ValueKey('capture')))
              .toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$out/${desktop ? "desktop" : "mobile"}.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      await t.tap(find.byTooltip('Change conversation'));
      await t.pump();
      expect(state(), contains('双球 0'));
      await t.tap(find.byTooltip('Change conversation'));
      await t.pump();
      expect(state(), contains(desktop ? '三球 1' : '双球 1'));
      await t.pump(const Duration(milliseconds: 16));
      await t.pump(const Duration(seconds: 1200));
      final before = cover().at(170, box.width);
      expect(before, greaterThan(8));
      if (desktop) {
        final mouse = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
        await mouse.addPointer(location: pos(135, 2));
        await mouse.moveTo(pos(205, 2));
        await mouse.removePointer();
      } else {
        final sweep =
            await t.startGesture(pos(135, 2), kind: ui.PointerDeviceKind.touch);
        await sweep.moveTo(pos(205, 2));
        await sweep.up();
      }
      await t.pump(const Duration(milliseconds: 16));
      expect(cover().at(170, box.width), lessThan(.08));
      await t.tap(find.byTooltip('Turn snow off'));
      await t.pump();
      expect(field, findsNothing);
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
