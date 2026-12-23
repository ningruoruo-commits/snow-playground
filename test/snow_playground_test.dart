import 'dart:ui' as ui;
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_playground/snow_playground.dart';

void main() {
  test('snow depletes locally and slowly accumulates again', () {
    final snow = SnowCover();
    expect(snow.at(60, 350), 1);
    for (var i = 0; i < 5; i++) {
      snow.collect(30, 90, 10, 350);
    }
    final depleted = snow.at(60, 350);
    expect(depleted, lessThan(.1));
    expect(snow.at(170, 350), 1);
    snow.regrow(2);
    expect(snow.at(60, 350), greaterThan(depleted));
    expect(snow.at(60, 350), lessThan(.5));
    snow.regrow(30);
    expect(snow.at(60, 350), greaterThan(1));
    snow.deposit(60, 18, 350);
    expect(snow.at(60, 350), greaterThan(1.4));
    snow.regrow(1);
    expect(snow.at(60, 350), greaterThan(1.4));
  });
  test(
    'snow 309 one light hover stroke cuts powder immediately at every speed',
    () {
      final slow = SnowCover(), fast = SnowCover(), far = SnowCover();
      const width = 850.0, ground = 148.0;
      for (final cover in [slow, fast, far]) {
        cover.regrow(1200);
      }
      final deep = fast.at(300, width);
      expect(deep, greaterThan(8));
      // One event across the bank removes the whole trail.
      expect(
        fast.sweep(
          const Offset(210, 146),
          const Offset(390, 146),
          width,
          ground,
        ),
        isTrue,
      );
      for (var x = 211.0; x <= 390; x += 1) {
        slow.sweep(Offset(x - 1, 146), Offset(x, 146), width, ground);
      }
      for (var x = 230.0; x <= 370; x += 10) {
        expect(fast.visibleDepthAt(x, width), lessThan(.08));
        expect(slow.visibleDepthAt(x, width), lessThan(.08));
      }
      // Hovering high above the snow does not carve it.
      expect(
        far.sweep(const Offset(210, 10), const Offset(390, 10), width, ground),
        isFalse,
      );
      expect(fast.at(500, width), closeTo(deep, .01));
      // A brush only at the crest makes a smooth depression, not an
      // infinitely deep trench or a collapse elsewhere.
      expect(
        far.sweep(
          const Offset(300, 100),
          const Offset(300, 100),
          width,
          ground,
        ),
        isTrue,
      );
      expect(far.at(300, width), lessThan(deep * .75));
      expect(far.at(300, width), greaterThan(1));
      expect(far.at(500, width), closeTo(deep, .01));
      fast.regrow(5);
      expect(fast.at(300, width), greaterThan(0));
      expect(fast.at(300, width), lessThan(1));
    },
  );
  test('snow 315 a large collapsed snowman leaves a large lasting mound', () {
    final big = SnowCover(), tiny = SnowCover();
    const center = 350.0, width = 850.0;
    for (final c in [big, tiny]) c.regrow(1200);
    final before = big.at(center, width);
    for (var i = 0; i < 3; i++) {
      big.deposit(center, 24, width);
      tiny.deposit(center, 7, width);
    }
    expect(big.at(center, width), greaterThan(before + 6));
    expect(
      big.at(center + 28, width) - before,
      greaterThan((big.at(center, width) - before) * .72),
      reason: 'broad round crown, not a steep peak',
    );
    expect(
      big.at(center, width) - before,
      greaterThan(2 * (tiny.at(center, width) - before)),
    );
    expect(big.at(center + 140, width), closeTo(before, .01));
    final deposited = big.at(center, width);
    big.regrow(5);
    expect(big.at(center, width), greaterThan(deposited - .2));
  });
  test('undisturbed snow thickens beyond the initial depth over idle time', () {
    final snow = SnowCover();
    final t0 = snow.at(120, 350);
    snow.regrow(10);
    final t10 = snow.at(120, 350);
    snow.regrow(20);
    final t30 = snow.at(120, 350);
    snow.regrow(30);
    final t60 = snow.at(120, 350);
    snow.regrow(26);
    final t86 = snow.at(120, 350);
    expect(t10, greaterThan(t0));
    expect(t30, greaterThan(t10));
    expect(t60, greaterThan(t30));
    expect(t86, greaterThan(t60));
    snow.regrow(26);
    final t112 = snow.at(120, 350);
    snow.regrow(28);
    final t140 = snow.at(120, 350);
    expect(t112, greaterThan(t86 + .2));
    expect(t140, greaterThan(t112 + .1));
    expect(t140, lessThan(SnowCover.naturalMax));
    // Later growth slows down rather than stopping around 86 seconds.
    expect(t112 - t86, lessThan(t86 - t60));
    // A local pile remains higher than the naturally accumulated snowpack.
    snow.deposit(120, 18, 350);
    expect(snow.at(120, 350), greaterThan(t140));
    expect(snow.at(320, 350), closeTo(t140, .001));
  });
  test(
    '304 long idle piles reach a much deeper bank; rolling strips thick snow',
    () {
      final snow = SnowCover();
      snow.regrow(140);
      final early = snow.at(120, 350);
      snow.regrow(1060);
      final deep = snow.at(120, 350);
      expect(deep, greaterThan(early * 2));
      expect(deep, lessThan(SnowCover.naturalMax));
      snow.collect(90, 150, 19, 350);
      expect(snow.at(120, 350), lessThan(deep * .25));
      expect(snow.at(260, 350), closeTo(deep, .001));
      final trail = snow.at(120, 350);
      snow.regrow(10);
      expect(snow.at(120, 350), greaterThan(trail));
      expect(snow.at(120, 350), lessThan(deep));
    },
  );
  testWidgets(
    'snowfall moves on a light background without intercepting input',
    (tester) async {
      var pressed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.white,
            body: Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: TextButton(
                    onPressed: () => pressed = true,
                    child: const Text('发送测试'),
                  ),
                ),
                const RepaintBoundary(
                  key: ValueKey('flakes-capture'),
                  child: SnowfallLayer(dark: false),
                ),
              ],
            ),
          ),
        ),
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('flakes-capture')),
      );
      Future<List<int>> pixels() async => (await tester.runAsync(() async {
            final img = await boundary.toImage(pixelRatio: 1);
            final bytes = (await img.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!
                .buffer
                .asUint8List()
                .toList();
            img.dispose();
            return bytes;
          }))!;
      final first = await pixels();
      expect(first.any((v) => v != 0), isTrue);
      await tester.pump(const Duration(seconds: 1));
      final next = await pixels();
      expect(next, isNot(equals(first)));
      await tester.tap(find.text('发送测试'));
      expect(pressed, isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('loose collisions, hover push and timed release inertia', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(850, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              SnowPlayground(onClose: () {}),
              const TextField(),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final box = tester.getRect(find.byKey(const ValueKey('snow-field')));
    final ground = box.bottom - 3;
    Semantics status() => tester.widget<Semantics>(
          find.byKey(const ValueKey('snow-scene-state')),
        );
    List<int> xs() => RegExp(r'(\d+)%')
        .allMatches(status().properties.value!)
        .map((m) => int.parse(m.group(1)!))
        .toList()
      ..sort();
    Future<void> roll(double from, double to) async {
      final g = await tester.startGesture(Offset(box.left + from, ground - 6));
      for (double x = from + 10; x <= to; x += 10) {
        await g.moveTo(Offset(box.left + x, ground - 6));
        await tester.pump();
      }
      await g.up();
      await tester.pump(const Duration(milliseconds: 350));
    }

    await roll(90, 180);
    final before = xs().single;
    await roll(20, 215);
    expect(xs(), hasLength(2));
    expect(
      xs().last,
      greaterThan(before + 3),
      reason: 'loose collision transfers horizontal movement without stacking',
    );
    final center = box.left + xs().last / 100 * box.width;
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset(center - 60, ground - 8));
    await mouse.moveTo(Offset(center - 48, ground - 8));
    await tester.pump();
    final beforeHover = xs().last;
    for (var dx = -37.0; dx <= 8; dx += 9) {
      await mouse.moveTo(Offset(center + dx, ground - 9));
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(
      xs().last,
      greaterThan(beforeHover),
      reason: 'unpressed hover pushes loose snowball',
    );
    await mouse.removePointer();
    await tester.tap(find.byKey(const ValueKey('snow-reset')));
    await tester.pump();
    // Explicit event time stamps supply genuine release velocity to Flutter.
    final start = box.right - 170;
    final fling = await tester.createGesture();
    await fling.down(
      Offset(start, ground - 6),
      timeStamp: const Duration(milliseconds: 10),
    );
    for (var i = 1; i <= 4; i++) {
      await fling.moveTo(
        Offset(start + i * 20, ground - 6),
        timeStamp: Duration(milliseconds: 10 + i * 10),
      );
    }
    await fling.up(timeStamp: const Duration(milliseconds: 55));
    await tester.pump();
    expect(
      xs(),
      hasLength(1),
      reason: 'the ball is still present immediately after release',
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      xs(),
      isEmpty,
      reason: 'post-release inertia carries it past the edge',
    );
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });
  for (final width in [393.0, 850.0]) {
    for (final gentle in [true, false]) {
      testWidgets(
        'snow 312 tiny head fits then large third gentle=$gentle width=$width',
        (tester) async {
          tester.view.physicalSize = Size(width, 700);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData.dark(),
              home: Scaffold(
                body: RepaintBoundary(
                  key: const ValueKey('snow308-capture'),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      SnowPlayground(onClose: () {}),
                      const TextField(),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          final field = find.byKey(const ValueKey('snow-field'));
          final box = tester.getRect(field);
          final ground = box.bottom - 3;
          Offset at(double x, double h) => Offset(box.left + x, ground - h);
          dynamic painter() => tester
              .widgetList<CustomPaint>(
                find.descendant(of: field, matching: find.byType(CustomPaint)),
              )
              .firstWhere(
                (w) => w.painter.runtimeType.toString() == '_SnowPainter',
              )
              .painter;
          List<dynamic> piles() => List<dynamic>.from(painter().piles as List);
          double held() => painter().radius as double;
          double depthAt(double x) =>
              (painter().cover as SnowCover).at(x, box.width);
          Future<void> capture(String name) async {
            final out = Platform.environment['SNOW_GRAIN_EVIDENCE'];
            if (out == null) return;
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('snow308-capture')),
            );
            await tester.runAsync(() async {
              final image = await boundary.toImage(pixelRatio: 2);
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File('$out/$width-$name.png')
                  .writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }

          // Roll a medium base until the intended radius is reached.
          var g = await tester.startGesture(at(60, 6));
          for (var x = 75.0; x <= 130 && held() < 14; x += 5) {
            await g.moveTo(at(x, 6));
            await tester.pump(const Duration(milliseconds: 20));
          }
          await g.up();
          await tester.pump(const Duration(milliseconds: 350));
          expect(piles(), hasLength(1));
          final dynamic base = piles().single;
          final double x = base.x;
          final double baseR = base.radii.first;
          expect(baseR, greaterThan(11));
          // Move a brand-new ball vertically, with no rolling travel.
          g = await tester.startGesture(at(200, 6));
          await g.moveTo(at(200, 48));
          await tester.pump();
          final smallR = held();
          expect(smallR, lessThan(baseR * .82));
          await g.moveTo(at(x, baseR * 2 + smallR - 3));
          await tester.pump();
          await g.up();
          await tester.pump(const Duration(milliseconds: 420));
          expect(piles(), hasLength(1));
          final dynamic stack = piles().single;
          final radii = List<double>.from(stack.radii as List);
          expect(radii, hasLength(2));
          expect(radii.last, closeTo(baseR * .82, .1));
          await capture('fitted-head');
          // Large ball travels above the established stack; the release is a
          // downward collision, not a sideways loose-ball collision.
          g = await tester.startGesture(at(340, 6));
          for (var xx = 320.0; xx >= 225; xx -= 10) {
            await g.moveTo(at(xx, 6));
            await tester.pump(const Duration(milliseconds: 20));
          }
          expect(held(), greaterThan(radii.last * 1.35));
          final before = depthAt(x);
          await g.moveTo(at(230, 105));
          await g.moveTo(at(x, 105));
          await tester.pump(const Duration(milliseconds: 100));
          if (gentle) {
            final actualRadius = held();
            final seatHeight = 2 * (radii[0] + radii[1]) + actualRadius - 6;
            await g.moveTo(at(x, seatHeight));
            await tester.pump(const Duration(milliseconds: 500));
            await capture('gentle-before');
            await g.up();
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 650));
            expect(piles(), hasLength(1));
            final fitted = List<double>.from(piles().single.radii as List);
            expect(fitted, hasLength(3));
            expect(fitted.last, lessThanOrEqualTo(radii.last + .1));
            expect(fitted.last, greaterThanOrEqualTo(radii.last * .82 - .1));
            expect(
              depthAt(x),
              lessThan(before + .4),
              reason: 'gentle placement does not deposit a crushed mound',
            );
            await capture('gentle-after');
            // Raise another large ball above the already complete three-ball
            // snowman, beyond the previous top clamp, then release it.
            await tester.pump(const Duration(seconds: 40));
            final high = await tester.startGesture(at(340, 6));
            for (var xx = 320.0; xx >= 225; xx -= 10) {
              await high.moveTo(at(xx, 6));
              await tester.pump(const Duration(milliseconds: 20));
            }
            expect(held(), greaterThanOrEqualTo(18));
            await high.moveTo(at(230, box.height + 65));
            await tester.pump();
            await high.moveTo(at(x, box.height + 65));
            await tester.pump();
            final Offset dragged = painter().drag;
            expect(
              dragged.dy,
              lessThan(-40),
              reason: 'no clamp at the field top',
            );
            await capture('above-three');
            final preImpact = depthAt(x);
            await high.up();
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 410));
            expect(
              piles(),
              isEmpty,
              reason:
                  'large ball from above full three-ball stack crushes all four',
            );
            expect(depthAt(x), greaterThan(preImpact + 5));
            await tester.pump(const Duration(milliseconds: 850));
            await capture('three-crushed-mound');
          } else {
            await capture('heavy-before');
            await g.up();
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            expect(piles(), isEmpty);
            expect(depthAt(x), greaterThan(before + 1));
            await capture('crushed');
            await tester.pump(const Duration(milliseconds: 850));
            await capture('mound');
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }
  for (final width in [350.0, 850.0]) {
    testWidgets('roll, stack, reset and close at width $width', (tester) async {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      bool closed = false;
      final input = TextEditingController();
      final pointer = ValueNotifier<Offset?>(null);
      addTearDown(pointer.dispose);
      addTearDown(input.dispose);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                RepaintBoundary(
                  key: const ValueKey("snow-look-capture"),
                  child: SnowPlayground(
                    pointer: pointer,
                    onClose: () => closed = true,
                  ),
                ),
                TextField(controller: input, key: const ValueKey('test-input')),
              ],
            ),
          ),
        ),
      );
      final box = tester.getRect(find.byKey(const ValueKey('snow-field')));
      final ground = box.bottom - 3;
      // Roll a large ball on the ground, then leave it at x=106.
      var g = await tester.startGesture(Offset(box.left + 20, ground - 7));
      await g.moveTo(Offset(box.left + 36, ground - 7));
      for (var x = 46.0; x <= 106; x += 10) {
        await g.moveTo(Offset(box.left + x, ground - 7));
      }
      await g.up();
      await tester.pump();
      expect(find.text('在雪地上拖动雪球，再叠起来'), findsOneWidget);
      // Roll a small ball, then move above the base and drop it.
      g = await tester.startGesture(Offset(box.left + 160, ground - 6));
      await g.moveTo(Offset(box.left + 176, ground - 6));
      await g.moveTo(Offset(box.left + 196, ground - 6));
      await g.moveTo(Offset(box.left + 196, ground - 56));
      await g.moveTo(Offset(box.left + 106, ground - 54));
      await g.up();
      await tester.pump();
      expect(find.text('雪人 × 1'), findsOneWidget);
      // A third, smaller ball stacks without increasing the footprint.
      g = await tester.startGesture(Offset(box.left + 245, ground - 6));
      await g.moveTo(Offset(box.left + 264, ground - 6));
      await g.moveTo(Offset(box.left + 264, ground - 75));
      await g.moveTo(Offset(box.left + 106, ground - 76));
      await g.up();
      await tester.pump();
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('snow-look-capture')),
      );
      Future<List<int>> pixels() async => (await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 1);
            final raw =
                await image.toByteData(format: ui.ImageByteFormat.rawRgba);
            image.dispose();
            return raw!.buffer.asUint8List().toList();
          }))!;
      pointer.value = Offset(box.left, ground - 50);
      await tester.pump();
      final left = await pixels();
      pointer.value = Offset(box.right, ground - 50);
      await tester.pump();
      final right = await pixels();
      expect(
        right,
        isNot(equals(left)),
        reason: 'head follows the pointer even with animation disabled',
      );

      await tester.enterText(
        find.byKey(const ValueKey('test-input')),
        '仍然可以输入',
      );
      expect(input.text, '仍然可以输入');
      // Click behavior is tested separately for 304; keep reset independent.
      expect(find.text('雪人 × 1'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('snow-reset')));
      await tester.pump();
      expect(find.text('在雪地上拖动雪球，再叠起来'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('snow-close')));
      expect(closed, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
    testWidgets(
      'manual roll lift place, two versus three, edge fall width $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final pointer = ValueNotifier<Offset?>(null);
        addTearDown(pointer.dispose);
        final dark = width > 600;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: dark ? Brightness.dark : Brightness.light,
            ),
            home: Scaffold(
              body: Stack(
                fit: StackFit.expand,
                children: [
                  SnowfallLayer(dark: dark),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      RepaintBoundary(
                        key: const ValueKey('snow-arc-capture'),
                        child: SnowPlayground(pointer: pointer, onClose: () {}),
                      ),
                      const TextField(key: ValueKey('test-input')),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        final box = tester.getRect(find.byKey(const ValueKey('snow-field')));
        final ground = box.bottom - 3;
        Future<void> roll(double from, double to) async {
          final g = await tester.startGesture(
            Offset(box.left + from, ground - 6),
          );
          final dx = (to - from).sign * 10;
          for (double x = from + dx; dx > 0 ? x <= to : x >= to; x += dx) {
            await g.moveTo(Offset(box.left + x, ground - 6));
          }
          await g.up();
          await tester.pump();
        }

        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('snow-arc-capture')),
        );
        Future<int> redPixels() async => (await tester.runAsync(() async {
              final image = await boundary.toImage(pixelRatio: 1);
              final bytes = (await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              ))!
                  .buffer
                  .asUint8List();
              image.dispose();
              int result = 0;
              for (int i = 0; i < bytes.length; i += 4) {
                if (bytes[i] > 115 &&
                    bytes[i] > bytes[i + 1] + 55 &&
                    bytes[i] > bytes[i + 2] + 45 &&
                    (bytes[i + 1] - bytes[i + 2]).abs() < 35) {
                  result++;
                }
              }
              return result;
            }))!;
        String state() => tester
            .widget<Semantics>(find.byKey(const ValueKey('snow-scene-state')))
            .properties
            .label!;
        final r = width > 600 ? 24.0 : 19.0;
        await roll(20, 110);
        await tester.pump(const Duration(milliseconds: 350));
        expect(state(), contains('双球 0，三球 0，独立雪球 1'));
        expect(await redPixels(), 0);
        await roll(240, 160);
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          state(),
          contains('双球 0，三球 0，独立雪球 2'),
          reason: 'nearby loose ball must not merge on ground',
        );
        Future<void> place(double from, double y) async {
          final g = await tester.startGesture(
            Offset(box.left + from, ground - r),
          );
          await g.moveTo(Offset(box.left + from, y));
          await tester.pump();
          final lifted = RegExp(r'手持雪球直径 (\d+)').firstMatch(state())!.group(1);
          await g.moveTo(Offset(box.left + 110, y));
          await tester.pump();
          expect(
            RegExp(r'手持雪球直径 (\d+)').firstMatch(state())!.group(1),
            lifted,
            reason: 'airborne ball does not grow',
          );
          await g.up();
          await tester.pump();
        }

        await place(160, ground - 3 * r + 3);
        expect(state(), contains('双球 1，三球 0，独立雪球 0'));
        expect(await redPixels(), 0, reason: 'new top is blank during landing');
        await tester.pump(const Duration(milliseconds: 340));
        final redOnTwoBalls = await redPixels();
        expect(
          redOnTwoBalls,
          lessThan(12),
          reason: 'two-ball phase has no scarf',
        );
        // Upward drag detaches only the top. Click preservation is covered by
        // a separate 313 test so stacking regression keeps its two-ball state.
        final detach = await tester.startGesture(
          Offset(box.left + 110, ground - 3 * r + 3),
        );
        await detach.moveTo(Offset(box.left + 110, ground - 4 * r - 4));
        await tester.pump();
        expect(state(), contains('双球 0，三球 0，独立雪球 1'));
        expect(state(), contains('手持雪球直径'));
        // Return the detached head to the base with a low release.
        await detach.moveTo(Offset(box.left + 110, ground - 3 * r + 3));
        await detach.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 420));
        expect(state(), contains('双球 1，三球 0，独立雪球 0'));
        // Roll an independent third ball beside the two-ball snowman.
        await roll(310, 160);
        await tester.pump(const Duration(milliseconds: 340));
        expect(state(), contains('双球 1，三球 0，独立雪球 1'));
        await place(160, ground - 5 * r + 6);
        expect(state(), contains('双球 0，三球 1，独立雪球 0'));
        await tester.pump(const Duration(milliseconds: 310));
        expect(
          await redPixels(),
          lessThan(110),
          reason: 'new head has appeared but scarf not yet',
        );
        final beforeScarf = await redPixels();
        await tester.pump(const Duration(milliseconds: 130));
        expect(
          await redPixels(),
          greaterThan(beforeScarf + 65),
          reason: 'scarf follows the third ball',
        );
        // Dragging an assembled snowman does not detach a ball or create another.
        final assembled = await tester.startGesture(
          Offset(box.left + 110, ground - r),
        );
        await assembled.moveTo(Offset(box.left + 210, ground - 90));
        await assembled.up();
        await tester.pump();
        expect(state(), contains('双球 0，三球 1，独立雪球 0'));
        // Roll a separate ball out of the left edge. It leaves the scene.
        final edge = await tester.startGesture(
          Offset(box.left + 65, ground - 6),
        );
        for (double x = 55; x >= -15; x -= 10) {
          await edge.moveTo(Offset(box.left + x, ground - 6));
          await tester.pump(const Duration(milliseconds: 35));
        }
        await edge.up();
        await tester.pump(const Duration(milliseconds: 550));
        expect(
          state(),
          contains('双球 0，三球 1，独立雪球 0'),
          reason: 'edge ball is gone; stack remains',
        );
        final path = Platform.environment['SNOW_TEST_SCREENSHOTS'];
        if (path != null) {
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 2);
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.png,
            ))!
                .buffer
                .asUint8List();
            await File('$path/snow298-reference-${dark ? "dark" : "light"}.png')
                .writeAsBytes(bytes);
            image.dispose();
          });
        }
        expect(find.text('雪人 × 1'), findsOneWidget);
        // Verify detaching the untouched third ball; click preservation has
        // its own independent test in 313.
        expect(state(), contains('双球 0，三球 1，独立雪球 0'));
        final third = await tester.startGesture(
          Offset(box.left + 110, ground - 5 * r + 6),
        );
        await third.moveTo(Offset(box.left + 110, ground - 5 * r - 25));
        await tester.pump();
        expect(state(), contains('双球 1，三球 0，独立雪球 0'));
        await third.moveTo(Offset(box.left + 260, ground - 5 * r - 25));
        await third.up();
        await tester.pump();
        // A high free drop shatters instead of adding an independent ball.
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump(const Duration(milliseconds: 620));
        expect(state(), contains('双球 1，三球 0，独立雪球 0'));
        await tester.tap(find.byKey(const ValueKey('snow-reset')));
        await tester.pump();
        expect(state(), contains('双球 0，三球 0，独立雪球 0'));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'snow 314 hover and click preserve snowballs; pressed base sweep crumbles stack; fast contact shatters moving ball',
    (tester) async {
      tester.view.physicalSize = const Size(850, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                SnowPlayground(onClose: () {}),
                const TextField(),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final box = tester.getRect(find.byKey(const ValueKey('snow-field')));
      final ground = box.bottom - 3;
      Offset at(double x, double y) => Offset(box.left + x, ground - y);
      String state() => tester
          .widget<Semantics>(find.byKey(const ValueKey('snow-scene-state')))
          .properties
          .label!;
      Future<void> roll(double from, double to) async {
        final g = await tester.startGesture(at(from, 6));
        final dx = (to - from).sign * 10;
        for (double x = from + dx; dx > 0 ? x <= to : x >= to; x += dx) {
          await g.moveTo(at(x, 6));
          await tester.pump();
        }
        await g.up();
        await tester.pump(const Duration(milliseconds: 340));
      }

      await roll(20, 110);
      await roll(240, 160);
      expect(state(), contains('独立雪球 2'));
      final place = await tester.startGesture(at(160, 24));
      await place.moveTo(at(160, 69));
      await tester.pump();
      await place.moveTo(at(110, 69));
      await place.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(state(), contains('双球 1'));
      await tester.tapAt(at(110, 69));
      await tester.pump();
      expect(
        state(),
        contains('双球 1，三球 0，独立雪球 0'),
        reason: 'clicking the head does not shatter it',
      );
      await tester.tapAt(at(110, 24));
      await tester.pump();
      expect(
        state(),
        contains('双球 1，三球 0，独立雪球 0'),
        reason: 'clicking the base does not shatter it',
      );
      await roll(300, 250);
      expect(state(), contains('独立雪球 1'));
      await tester.tapAt(at(250, 20));
      await tester.pump();
      expect(
        state(),
        contains('独立雪球 1'),
        reason: 'clicking an independent snowball does not shatter it',
      );
      final mouse = await tester.createGesture(
        kind: ui.PointerDeviceKind.mouse,
      );
      await mouse.addPointer(location: at(55, 105));
      await mouse.moveTo(at(60, 69));
      await mouse.moveTo(at(170, 69));
      await tester.pump();
      expect(
        state(),
        contains('双球 1'),
        reason: 'head sweep leaves the snowman intact',
      );
      await mouse.moveTo(at(60, 105));
      await mouse.moveTo(at(60, 24));
      await mouse.moveTo(at(170, 24));
      await tester.pump();
      expect(
        state(),
        contains('双球 1，三球 0，独立雪球 1'),
        reason: 'unpressed base hover must not destroy snowman',
      );
      await mouse.moveTo(at(110, 24));
      await mouse.down(at(110, 24));
      await mouse.moveTo(at(135, 24));
      await mouse.moveTo(at(170, 24));
      await mouse.up();
      await tester.pump();
      expect(
        state(),
        contains('双球 0，三球 0，独立雪球 1'),
        reason: 'pressed base sweep collapses whole snowman only',
      );
      await mouse.removePointer();
      await tester.tap(find.byKey(const ValueKey('snow-reset')));
      await tester.pump();
      await roll(400, 340);
      expect(state(), contains('独立雪球 1'));
      final fling = await tester.createGesture();
      await fling.down(at(180, 6), timeStamp: const Duration(milliseconds: 10));
      for (int i = 1; i <= 4; i++) {
        await fling.moveTo(
          at(180 + i * 18, 6),
          timeStamp: Duration(milliseconds: 10 + i * 10),
        );
      }
      await fling.up(timeStamp: const Duration(milliseconds: 55));
      await tester.pump();
      expect(state(), contains('独立雪球 2'));
      for (int i = 0; i < 12; i++)
        await tester.pump(const Duration(milliseconds: 30));
      expect(
        state(),
        contains('独立雪球 1'),
        reason:
            'fast moving ball shatters at contact, stationary neighbour remains',
      );
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );
}
