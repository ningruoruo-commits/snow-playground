import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_playground/snow_playground.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final path = Platform.environment['SNOW_DEMO_FONT'];
    if (path != null) {
      final bytes = ByteData.sublistView(File(path).readAsBytesSync());
      for (final family in ['DemoFont', 'serif']) {
        await (FontLoader(family)..addFont(Future.value(bytes))).load();
      }
    }
  });
  for (final action in [
    SnowAction.dig,
    SnowAction.build,
    SnowAction.throwSnowball
  ]) {
    testWidgets('public demo: ${action.name}', (t) async {
      const w = 560.0;
      t.view.physicalSize = const Size(w, 240);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final crowd = action == SnowAction.build;
      Map<String, dynamic> pile(String id, double x, List<int> radii,
              [String? name]) =>
          {
            'id': id,
            'x': x,
            'radii': radii,
            'support': 0,
            if (name != null) 'name': name,
          };
      final scene = SnowConversationScene()
        ..restore({
          'width': w,
          'depth': List.generate(
              96,
              (i) => action == SnowAction.dig
                  ? 2 + 7 * math.exp(-math.pow((i / 95 - .25) / .13, 2))
                  : 2.5),
          'piles': crowd
              ? [
                  pile('left', .45, [13, 10]),
                  pile('target', .502, [13, 10], 'Frost'),
                  pile('right', .554, [13, 10]),
                ]
              : [
                  pile('target', .36, [15, 12], 'Frost')
                ],
        })
        ..open = true;
      const key = ValueKey('capture-public');
      final title = switch (action) {
        SnowAction.dig => '01  ·  WALK & DIG',
        SnowAction.build => '02  ·  LIFT & STACK',
        _ => '03  ·  SNOWBALL FIGHT',
      };
      await t.pumpWidget(MaterialApp(
          theme: ThemeData(brightness: Brightness.dark, fontFamily: 'DemoFont'),
          home: Scaffold(
            backgroundColor: const Color(0xff1d2534),
            body: RepaintBoundary(
                key: key,
                child: ColoredBox(
                    color: const Color(0xff1d2534),
                    child: Stack(fit: StackFit.expand, children: [
                      const SnowfallLayer(dark: true),
                      Column(children: [
                        Padding(
                            padding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
                            child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(title,
                                    style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xffd9e8ef))))),
                        const Spacer(),
                        SnowPlayground(
                            onClose: () {},
                            scene: scene,
                            dark: true,
                            overlay: true),
                        Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                            child: Container(
                              height: 44,
                              decoration: BoxDecoration(
                                  color: const Color(0xff303b4e),
                                  borderRadius: BorderRadius.circular(24)),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              child: const Row(children: [
                                Expanded(
                                    child: Text('Write a message…',
                                        style: TextStyle(
                                            color: Color(0xffb6c6d4)))),
                                Text('↑',
                                    style: TextStyle(
                                        fontSize: 20, color: Color(0xffd9e8ef)))
                              ]),
                            )),
                      ])
                    ]))),
          )));
      final id = scene.play(action,
          target: action == SnowAction.throwSnowball ? null : 'target');
      await t.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 5; i++) {
        await t.runAsync(() async =>
            Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.pump();
      }
      final out = Platform.environment['SNOW_DEMO_FRAMES'];
      var frame = 0;
      Future<void> capture() async {
        if (out == null) return;
        final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(key));
        await t.runAsync(() async {
          final img = await boundary.toImage(pixelRatio: 1);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory('$out/${action.name}')
            ..createSync(recursive: true);
          await File('${dir.path}/${(frame++).toString().padLeft(4, '0')}.png')
              .writeAsBytes(data!.buffer.asUint8List());
          img.dispose();
        });
      }

      // Real simulation frames, sampled at 10 fps; skip long final pause.
      for (var i = 0; i < 700 && scene.receipts[id] == null; i++) {
        await t.pump(const Duration(milliseconds: 100));
        await capture();
      }
      expect(scene.receipts[id], 'done');
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
        await capture();
      }
      expect(scene.snapshot(), isNotNull);
      await t.pumpWidget(const SizedBox());
      expect(t.takeException(), isNull);
    });
  }
}
