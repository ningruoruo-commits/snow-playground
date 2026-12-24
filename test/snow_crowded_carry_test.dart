import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_playground/snow_playground.dart';

const captureKey = ValueKey('crowded-carry');
void main() {
  for (final width in [393.0, 850.0]) {
    for (final beside in [false, true]) {
      testWidgets(
        'crowded ${beside ? "neighbor" : "stack"} uses actual carried balls width=$width',
        (t) async {
          t.view.physicalSize = Size(width, 700);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          final center = width * .53;
          Map<String, dynamic> pile(String id, double x, String name) => {
                'id': id,
                'x': x / width,
                'radii': [13, 10],
                'support': 0,
                'buried': 0,
                'name': name,
              };
          final original = [
            pile('middle', center, 'Frost'),
            pile('left', center - 29, 'Pine'),
            pile('right', center + (beside ? 49 : 29), 'Flake'),
          ];
          final scene = SnowConversationScene()
            ..restore({
              'width': width,
              'captured_at': 1,
              'depth': List.generate(96, (i) => 2.0),
              'piles': original,
            })
            ..remoteReady = true
            ..open = true;
          scene.acceptCommands([
            {
              'id': 'order',
              'action': beside ? '挨着堆' : '堆雪人',
              'target': 'middle',
            },
          ]);
          await t.pumpWidget(
            MaterialApp(
              theme: ThemeData.dark(),
              home: Scaffold(
                body: RepaintBoundary(
                  key: captureKey,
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
          for (var i = 0; i < 4; i++) {
            await t.runAsync(() async {
              await Future<void>.delayed(const Duration(milliseconds: 100));
            });
            await t.pump();
          }
          bool sawCarry = false, movedCarry = false;
          Offset? first;
          final stageFrames = <String>{};
          final out = Platform.environment['SNOW333_FRAMES'];
          for (var i = 0; i < 700 && scene.receipts['order'] == null; i++) {
            await t.pump(const Duration(milliseconds: 100));
            final dynamic p = t
                .widgetList<CustomPaint>(find.byType(CustomPaint))
                .firstWhere(
                  (w) => w.painter.runtimeType.toString() == '_SnowPainter',
                )
                .painter;
            final dynamic job = p.clawd();
            if (job != null && job.carrying == true && job.carryPos != null) {
              final point = job.carryPos as Offset;
              first ??= point;
              sawCarry = true;
              final moved = (point.dx - first!.dx).abs();
              if (moved > 30) movedCarry = true;
              if (out != null && width == 850.0 && !beside) {
                final label = job.carryTime < .9
                    ? 'lift'
                    : moved > 90
                        ? 'carry'
                        : moved > 30
                            ? 'walk'
                            : '';
                if (label.isNotEmpty && stageFrames.add(label))
                  await capture(t, '$out/$label.png');
              }
            }
          }
          await t.pump(const Duration(milliseconds: 1500));
          expect(
            sawCarry,
            isTrue,
            reason: 'crowding triggers actual pickup rather than a false done',
          );
          expect(movedCarry, isTrue, reason: 'held ball moves across the snow');
          expect(scene.receipts['order'], 'done');
          final piles = scene.snapshot()!['piles'] as List;
          expect(piles.length, beside ? 4 : 3);
          for (final p in original) {
            final found = piles.singleWhere((v) => v['id'] == p['id']);
            expect(
              found['x'],
              closeTo(p['x'] as double, .0001),
              reason: 'original snowmen never move',
            );
            expect(found['name'], p['name']);
            expect(
              found['radii'],
              hasLength(!beside && p['id'] == 'middle' ? 3 : 2),
            );
          }
          if (beside) {
            final added = piles.singleWhere(
              (p) => !['middle', 'left', 'right'].contains(p['id']),
            );
            expect(added['radii'], hasLength(2));
          }
          if (out != null && width == 850.0 && !beside)
            await capture(t, '$out/placed.png');
          await t.pumpWidget(const SizedBox());
          expect(t.takeException(), isNull);
        },
      );
    }
  }
}

Future<void> capture(WidgetTester t, String path) async {
  final b = t.renderObject<RenderRepaintBoundary>(find.byKey(captureKey));
  await t.runAsync(() async {
    final im = await b.toImage(pixelRatio: 2);
    final data = await im.toByteData(format: ui.ImageByteFormat.png);
    await File(path).writeAsBytes(data!.buffer.asUint8List());
    im.dispose();
  });
}
