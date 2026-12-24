import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_playground/snow_playground.dart';

Map<String, dynamic> pile(String id, double x, {String? name}) => {
      'id': id,
      'x': x,
      'radii': [15, 12],
      'support': 0,
      'buried': 0,
      if (name != null) 'name': name,
    };
SnowConversationScene scene(List<Map<String, dynamic>> piles) =>
    SnowConversationScene()
      ..restore({
        'width': 850.0,
        'captured_at': 1,
        'depth': List.filled(96, 3.2),
        'piles': piles,
      })
      ..remoteReady = true
      ..open = true;

void main() {
  for (final width in [393.0, 850.0]) {
    testWidgets(
      'names persist, named snowmen cannot be destroyed width=$width',
      (t) async {
        setupSize(t, width);
        final s = scene([pile('frozen', .30), pile('blank', .73)]);
        s.acceptCommands([
          {'id': 'name', 'action': '起名', 'target': 'frozen', 'name': 'Frost'},
        ]);
        await mount(t, s);
        await waitReceipt(t, s, 'name');
        expect(s.receipts['name'], 'done');
        expect((s.snapshot()!['piles'] as List).first['name'], 'Frost');
        final restored = SnowConversationScene()..restore(s.snapshot()!);
        expect((restored.snapshot()!['piles'] as List).first['name'], 'Frost');
        await capture(t, 'named-$width');
        s.acceptCommands([
          {'id': 'protected', 'action': '搞破坏', 'target': 'frozen'},
        ]);
        await waitReceipt(t, s, 'protected');
        expect(s.receipts['protected'], 'blocked');
        s.acceptCommands([
          {'id': 'destroy', 'action': '搞破坏', 'target': 'blank'},
        ]);
        await waitReceipt(t, s, 'destroy');
        expect(s.receipts['destroy'], 'done');
        final piles = s.snapshot()!['piles'] as List;
        expect(piles.length, 1);
        expect(piles.single['id'], 'frozen');
        expect(piles.single['name'], 'Frost');
        expect((s.snapshot()!['depth'] as List).any((v) => v > 4), isTrue);
        await capture(t, 'destroyed-$width');
        await t.pumpWidget(const SizedBox());
        expect(t.takeException(), isNull);
      },
    );
    testWidgets(
      'builds beside named snowman without changing it width=$width',
      (t) async {
        setupSize(t, width);
        final s = scene([pile('family', .60, name: 'Frost')]);
        s.acceptCommands([
          {'id': 'beside', 'action': '挨着堆', 'target': 'family'},
        ]);
        await mount(t, s);
        await waitReceipt(t, s, 'beside', steps: 550);
        expect(s.receipts['beside'], 'done');
        final piles = s.snapshot()!['piles'] as List;
        expect(piles.length, 2);
        final old = piles.singleWhere((p) => p['id'] == 'family'),
            added = piles.singleWhere((p) => p['id'] != 'family');
        expect(old['radii'], [15, 12]);
        expect(old['name'], 'Frost');
        expect(added['radii'], hasLength(2));
        final distance = ((old['x'] - added['x']) as num).abs() * width;
        expect(distance, inInclusiveRange(20, 45));
        await capture(t, 'beside-$width');
        await t.pumpWidget(const SizedBox());
        expect(t.takeException(), isNull);
      },
    );
    testWidgets(
      'throws real snowball and keeps named snowman intact width=$width',
      (t) async {
        setupSize(t, width);
        final s = scene([pile('family', .48, name: 'Frost')]);
        s.acceptCommands([
          {'id': 'throw', 'action': '打雪仗'},
        ]);
        await mount(t, s);
        var sawArc = false;
        for (var i = 0; i < 400 && s.receipts['throw'] == null; i++) {
          await t.pump(const Duration(milliseconds: 100));
          final dynamic painter = t
              .widgetList<CustomPaint>(find.byType(CustomPaint))
              .firstWhere(
                (w) => w.painter.runtimeType.toString() == '_SnowPainter',
              )
              .painter;
          final impacts = painter.impacts as List;
          if (!sawArc && impacts.any((dynamic item) => item.arcHeight > 0)) {
            sawArc = true;
            await t.pump(const Duration(milliseconds: 310));
            await capture(t, 'throw-$width');
          }
        }
        expect(sawArc, isTrue, reason: 'actual airborne ball, not only GIF');
        expect(s.receipts['throw'], 'done');
        final piles = s.snapshot()!['piles'] as List;
        expect(piles.length, 1);
        expect(piles.single['radii'], [15, 12]);
        expect(piles.single['name'], 'Frost');
        await t.pumpWidget(const SizedBox());
        expect(t.takeException(), isNull);
      },
    );
  }
}

void setupSize(WidgetTester t, double w) {
  t.view.physicalSize = Size(w, 700);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

const key = ValueKey('new-snow-frame');
Future<void> mount(WidgetTester t, SnowConversationScene s) async {
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: RepaintBoundary(
          key: key,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              SnowPlayground(onClose: () {}, scene: s),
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
}

Future<void> waitReceipt(
  WidgetTester t,
  SnowConversationScene s,
  String id, {
  int steps = 400,
}) async {
  for (var i = 0; i < steps && s.receipts[id] == null; i++)
    await t.pump(const Duration(milliseconds: 100));
  await t.pump(const Duration(milliseconds: 1100));
}

Future<void> capture(WidgetTester t, String name) async {
  final out = Platform.environment['SNOW332_EVIDENCE'];
  if (out == null) return;
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(key));
  await t.runAsync(() async {
    final im = await boundary.toImage(pixelRatio: 2);
    final bytes = await im.toByteData(format: ui.ImageByteFormat.png);
    await File('$out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    im.dispose();
  });
}
