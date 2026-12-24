import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_playground/snow_playground.dart';

void main() {
  for (final left in [true, false]) {
    testWidgets(
      'Clawd enters from ${left ? "left" : "right"} and climbs real bank',
      (t) async {
        const width = 850.0;
        t.view.physicalSize = const Size(width, 700);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final target = left ? .37 : .63;
        final scene = SnowConversationScene()
          ..restore({
            'width': width,
            'captured_at': 1,
            'depth': List.generate(96, (i) {
              final p = left ? i / 95 : 1 - i / 95;
              return 1.0 + 7.5 * math.exp(-math.pow((p - .15) / .055, 2));
            }),
            'piles': [
              {
                'id': 'target',
                'x': target,
                'radii': [15, 12],
                'support': 0,
                'buried': 0,
              },
            ],
          })
          ..remoteReady = true
          ..open = true;
        scene.acceptCommands([
          {'id': 'dig', 'action': '刨雪人', 'target': 'target'},
        ]);
        const capture = ValueKey('terrain-capture');
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: RepaintBoundary(
                key: capture,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    SnowPlayground(onClose: () {}, scene: scene),
                    const TextField(),
                  ],
                ),
              ),
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 100));
        dynamic painter() => t
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .firstWhere(
              (w) => w.painter.runtimeType.toString() == '_SnowPainter',
            )
            .painter;
        for (var i = 0;
            i < 10 && (painter().clawdFrames as List).isEmpty;
            i++) {
          await t.runAsync(() async {
            await Future<void>.delayed(const Duration(milliseconds: 100));
          });
          await t.pump();
        }
        expect(
          painter().clawdFrames,
          isNotEmpty,
          reason: 'actual original asset ready before walk',
        );
        final field = find.byKey(const ValueKey('snow-field'));
        final size = t.getSize(field);
        final points = <Offset>[];
        final files = Platform.environment['SNOW_TERRAIN_FRAMES'];
        final captured = <int>{};
        for (var i = 0; i < 180; i++) {
          await t.pump(const Duration(milliseconds: 100));
          final dynamic p = painter();
          final dynamic job = p.clawd();
          if (job == null || job.rolling == true) break;
          final x = job.x as double;
          final y = p.terrainFootY(size, x) as double;
          if (points.isNotEmpty)
            expect(
              (x - points.last.dx).abs(),
              lessThan(16),
              reason: 'no teleport',
            );
          points.add(Offset(x, y));
          final distance = left ? x : width - x;
          for (final mark in [25, 60, 125, 200, 260]) {
            if (files != null && distance >= mark && captured.add(mark)) {
              final boundary = t.renderObject<RenderRepaintBoundary>(
                find.byKey(capture),
              );
              await t.runAsync(() async {
                final img = await boundary.toImage(pixelRatio: 1);
                final data = await img.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await File('$files/${left ? "left" : "right"}-$mark.png')
                    .writeAsBytes(data!.buffer.asUint8List());
                img.dispose();
              });
            }
          }
        }
        expect(
          left ? points.first.dx : width - points.first.dx,
          lessThanOrEqualTo(0),
          reason: 'first visible trail begins outside edge',
        );
        expect(points.length, greaterThan(20));
        final yValues = points
            .where((p) => p.dx > 0 && p.dx < width)
            .map((p) => p.dy)
            .toList();
        final peak = yValues.reduce(math.min);
        expect(
          yValues.first - peak,
          greaterThan(20),
          reason: 'walk climbs the hill',
        );
        expect(
          yValues.last - peak,
          greaterThan(15),
          reason: 'walk descends the other side',
        );
        for (var i = 0; i < 100; i++)
          await t.pump(const Duration(milliseconds: 100));
        expect(scene.receipts['dig'], 'done');
        await t.pumpWidget(const SizedBox());
        expect(t.takeException(), isNull);
      },
    );
  }
}
