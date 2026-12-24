import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_playground/snow_playground.dart';

Map<String, dynamic> initial({double depth = 1}) => {
      'width': 850.0,
      'captured_at': 1,
      'depth': List.filled(96, depth),
      'piles': [
        {
          'id': 'frozen',
          'x': .64,
          'radii': [15, 12],
          'support': 0,
          'buried': 0,
        },
        {
          'id': 'other',
          'x': .13,
          'radii': [14, 10, 8],
          'support': 0,
          'buried': 0,
        },
      ],
    };

void main() {
  test('snow save and restore survives closing, scales stable ids', () {
    final scene = SnowConversationScene()..restore(initial());
    scene.open = true;
    final save = scene.snapshot()!;
    scene.close(preserve: true);
    expect(scene.snapshot()!['piles'], save['piles']);
    final next = SnowConversationScene()..restore(save);
    expect(next.snapshot()!['piles'], save['piles']);
    expect(next.snapshot()!['depth'], save['depth']);
  });
  for (final width in [393.0, 850.0]) {
    testWidgets('targeted stack only changes selected pile width=$width', (
      t,
    ) async {
      t.view.physicalSize = Size(width, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final scene = SnowConversationScene()
        ..restore(initial())
        ..remoteReady = true
        ..open = true;
      scene.acceptCommands([
        {'id': 'stack', 'action': '堆雪人', 'target': 'frozen'},
      ]);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                SnowPlayground(onClose: () {}, scene: scene),
                const TextField(),
              ],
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
      for (var i = 0; i < 120; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(scene.receipts['stack'], 'done');
      final piles = scene.snapshot()!['piles'] as List;
      expect(
        piles.singleWhere((p) => p['id'] == 'frozen')['radii'],
        hasLength(3),
      );
      expect(piles.singleWhere((p) => p['id'] == 'other')['radii'], [
        14,
        10,
        8,
      ]);
      scene.acceptCommands([
        {'id': 'stack', 'action': '堆雪人', 'target': 'frozen'},
      ]);
      for (var i = 0; i < 80; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect((scene.snapshot()!['piles'] as List), hasLength(2));
      await t.pumpWidget(const SizedBox());
      expect(t.takeException(), isNull);
    });
    testWidgets('dig uncovers only selected buried snowman width=$width', (
      t,
    ) async {
      t.view.physicalSize = Size(width, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final scene = SnowConversationScene()
        ..restore(initial(depth: 9))
        ..remoteReady = true
        ..open = true;
      final before = scene.snapshot()!;
      scene.acceptCommands([
        {'id': 'dig', 'action': '刨雪人', 'target': 'frozen'},
      ]);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                SnowPlayground(onClose: () {}, scene: scene),
                const TextField(),
              ],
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
      dynamic clawdJob() => t
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .firstWhere(
            (w) => w.painter.runtimeType.toString() == '_SnowPainter',
          )
          .painter as dynamic;
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(
        scene.receipts['dig'],
        isNull,
        reason: 'excavation is not instant',
      );
      for (var i = 0; i < 70; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(scene.receipts['dig'], 'done');
      expect(clawdJob().clawd(), isNotNull);
      final after = scene.snapshot()!;
      final piles = after['piles'] as List;
      expect(piles.singleWhere((p) => p['id'] == 'frozen')['radii'], [15, 12]);
      expect(piles.singleWhere((p) => p['id'] == 'other')['radii'], [
        14,
        10,
        8,
      ]);
      expect((after['depth'] as List)[61], lessThan(2.0));
      expect(
        (after['depth'] as List)[12],
        greaterThanOrEqualTo((before['depth'] as List)[12]),
      );
      // After ten more seconds the crab is still next to the rescued snowman.
      for (var i = 0; i < 100; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(clawdJob().clawd(), isNotNull, reason: 'finished helper lingers');
      // A fresh tool command starts promptly instead of waiting out the rest.
      scene.acceptCommands([
        {'id': 'second-dig', 'action': '刨雪人', 'target': 'other'},
      ]);
      for (var i = 0; i < 95; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(scene.receipts['second-dig'], 'done');
      await t.pumpWidget(const SizedBox());
      expect(t.takeException(), isNull);
    });
  }
}
