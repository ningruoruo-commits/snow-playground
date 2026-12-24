import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show rootBundle;

/// A seasonal, local-only canvas. It owns no chat input or network state.
class SnowPlayground extends StatefulWidget {
  const SnowPlayground({
    super.key,
    required this.onClose,
    this.pointer,
    this.dark,
    this.scene,
    this.overlay = false,
    this.clawdCue,
    this.clawdStack = false,
  });

  /// One newly issued action from the host. No action is replayed
  /// when the snow scene opens or when the message history is rebuilt.
  final String? clawdCue;
  final bool clawdStack;
  final bool overlay;
  final SnowConversationScene? scene;
  final ValueNotifier<Offset?>? pointer;
  final bool? dark;
  final VoidCallback onClose;

  @override
  State<SnowPlayground> createState() => _SnowPlaygroundState();
}

class _SnowPile {
  _SnowPile(this.x, this.radii, {this.support = 0, String? id, this.name})
      : id = id ??
            '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_nextId++}';
  static int _nextId = 0;
  final String id;
  String? name;
  double support;
  double x;
  final List<double> radii;

  double top(double ground) =>
      ground -
      radii.fold<double>(0, (h, r) => h + 2 * r) +
      (radii.length - 1) * 3;
  double tiltX = .20, tiltY = 0;
  double velocity = 0, rollAngle = 0;
  int landedAt = -1000;
  static const settleMs = 285;
  int landingDuration = settleMs;
  Offset? landingFrom;
  double? landingRadiusFrom;
  int get widestIndex => radii.indexOf(radii.reduce(math.max));
  double get widest => radii[widestIndex];
}

/// A short-lived helper, attached to actual snow objects rather than a
/// separate decorative runway. The user's gestures always take priority.
class _SnowClawdJob {
  _SnowClawdJob({
    required this.start,
    required this.end,
    required this.direction,
    this.ball,
    this.stackTarget,
    this.digTarget,
    this.commandId,
    this.kind = '堆雪人',
    this.specialTarget,
    this.newName,
  })  : x = start - direction * 45,
        facing = direction;
  final double start, end, direction;
  final _SnowPile? stackTarget, digTarget, specialTarget;
  final String? newName;
  String kind;
  _SnowImpact? throwing;
  Offset? carryOrigin, carryPos;
  double carryTime = 0;
  double? carrySeat, carryFit;
  bool carrying = false;
  String? commandId;
  _SnowPile? ball;
  double x, time = 0, finishTime = 0;
  double facing;
  double? exitX;
  double digTime = 0, digRate = 0;
  bool rolling = false, finished = false, remote = false;
  double get linger =>
      remote ? 25.0 : (digTarget != null || stackTarget != null ? 4.0 : 1.65);
}

/// Decode the intentionally short, model-controlled status (or existing
/// snowball pose). Never parse the user's words as an instruction to the pet.
bool? snowClawdAction(String? status, String? pose) {
  final value = (status ?? '').trim();
  if (RegExp(r'不(?:想|要|再)?(?:堆|推|滚)|别(?:堆|推|滚)|堆完|堆好了').hasMatch(value)) {
    return null;
  }
  if (RegExp(r'堆(?:小)?雪人|搭(?:小)?雪人|叠雪球').hasMatch(value)) return true;
  if (RegExp(r'[推滚团捏](?:小)?雪球|雪球(?:推|滚)').hasMatch(value) || pose == 'snowball')
    return false;
  return null;
}

/// Local snow depth: rolling removes snow only from the swept track;
/// falling flakes slowly replenish it.
double _bankScale(double x) =>
    5.9 +
    math.sin(x * .017 + .7) * .95 +
    math.sin(x * .043 + 2) * .55 +
    math.sin(x * .103) * .22;

double _snowCornerDrop(double x, double width) {
  final radius = math.min(25.0, width / 4);
  final distance = math.min(x, width - x).clamp(0.0, radius);
  final dx = radius - distance;
  return radius - math.sqrt(math.max(0.0, radius * radius - dx * dx));
}

double _snowTerrainY(
  SnowCover cover,
  List<_SnowPile> piles,
  double x,
  double width,
  double ground,
) {
  final xx = x.clamp(0.0, width).toDouble();
  double mound = 0;
  for (final p in piles) {
    final d = (xx - p.x).abs() / math.max(10, p.radii.first * 1.8);
    if (d < 1) mound = math.max(mound, (1 - d * d) * p.radii.first * .24);
  }
  final bank = cover.visibleDepthAt(xx, width) * _bankScale(xx) + mound * .7;
  final capWidth = (14.0 + bank * .35).clamp(14.0, 34.0);
  final u = (math.min(xx, width - xx) / capWidth).clamp(0.0, 1.0);
  final edge = math.sqrt(1 - math.pow(1 - u, 2));
  final tip = math.min(2.5, bank * .18);
  return ground + .8 + _snowCornerDrop(xx, width) - tip - (bank - tip) * edge;
}

class SnowCover {
  // Simulation limits: prevent a snow bank from
  // covering the composer indefinitely while leaving continued accumulation.
  static const naturalMax = 11.5;
  static const middleMax = 5.0;
  static const lateFrom = 4.45;
  static const lateRate = .0017;
  static const slowFrom = 3.10;
  static const slowRate = .017;
  static const refillRate = .047;
  static const accumulationRate = .035;
  static const impactMax = 23.0;
  final List<double> _depth = List.filled(96, 1.0);

  double at(double x, double width) {
    if (width <= 0) return 0;
    final n = (x / width * (_depth.length - 1)).clamp(
      0.0,
      (_depth.length - 1).toDouble(),
    );
    final lo = n.floor();
    final hi = math.min(_depth.length - 1, lo + 1);
    return _depth[lo] + (_depth[hi] - _depth[lo]) * (n - lo);
  }

  // Soft powder slopes into the cut after clearing, instead of hard vertical
  // edges. The same smoothed height is used for rendering and pointer contact.
  double visibleDepthAt(double x, double width) {
    final span = math.min(14.0, width * .018);
    return at(x, width) * .40 +
        (at(x - span * .65, width) + at(x + span * .65, width)) * .20 +
        (at(x - span * 1.4, width) + at(x + span * 1.4, width)) * .10;
  }

  double collect(double from, double to, double radius, double width) {
    final distance = (to - from).abs();
    if (width <= 0 || distance < .1) return 0;
    final left = math.min(from, to);
    final right = math.max(from, to);
    final centerSamples = math.max(1, (distance / 4).ceil());
    double available = 0;
    for (var i = 0; i <= centerSamples; i++) {
      available += at(left + distance * i / centerSamples, width);
    }
    available /= centerSamples + 1;
    final reach = math.max(5.0, radius * .65);
    final amount = math.min(.68, .50 * distance / math.max(8, radius));
    for (var i = 0; i < _depth.length; i++) {
      final x = i / (_depth.length - 1) * width;
      final d = x < left
          ? left - x
          : x > right
              ? x - right
              : 0.0;
      if (d >= reach) continue;
      // Thick drifts must lose a visible fraction, not the same tiny absolute
      // amount a thin dusting loses. Continue consuming even at ball size cap.
      final depth = _depth[i];
      final thickFactor = 1 + ((depth - 1) / 2).clamp(0.0, 1.0) * 1.4;
      final removed = amount * math.max(1.0, depth) * thickFactor;
      _depth[i] = math.max(0, depth - removed * (1 - d / reach));
    }
    return available;
  }

  /// An unpressed pointer brushes a smooth pocket into the powder. Remove
  /// everything above the lower edge of the brush immediately, not a small
  /// fraction on each mouse event. A slow pass clears just as well as a fast
  /// one; brushing low through the bank clears it down to the composer.
  bool sweep(
    Offset from,
    Offset to,
    double width,
    double ground, {
    bool Function(double x)? settling,
  }) {
    if (width <= 0) return false;
    final delta = to - from;
    const brushDepth = 21.0;
    var changed = false;
    for (var i = 0; i < _depth.length; i++) {
      final x = i / (_depth.length - 1) * width;
      if (settling?.call(x) ?? false) continue;
      final t = delta.dx.abs() < .1
          ? (from.dy > to.dy ? 0.0 : 1.0)
          : ((x - from.dx) / delta.dx).clamp(0.0, 1.0);
      final near = from + delta * t;
      final distance = (x - near.dx).abs();
      // A thick drift needs a broad brush; on fresh powder the cursor
      // only clears a narrow spot, so pressing down can still roll up the
      // nearby untouched snow.
      final reach = (7.0 + _depth[i] * 3.1).clamp(10.0, 34.0);
      if (distance >= reach || _depth[i] <= .005 || near.dy > ground + 7)
        continue;
      final shoulder = math.sqrt(1 - math.pow(distance / reach, 2));
      final cutHeight = math.max(0.0, ground - near.dy - brushDepth * shoulder);
      final old = _depth[i];
      final limit = cutHeight / _bankScale(x);
      if (limit >= old - .005) continue;
      // Fade off only at the outer rim so the center of the sweep is clean.
      final rim = ((reach - distance) / math.min(8.0, reach * .35)).clamp(
        0.0,
        1.0,
      );
      final blend = rim * rim * (3 - 2 * rim);
      _depth[i] = old + (limit - old) * blend;
      changed = true;
    }
    return changed;
  }

  void regrow(double seconds) {
    if (seconds <= 0) return;
    for (var i = 0; i < _depth.length; i++) {
      var d = _depth[i], remaining = seconds;
      if (d < 1) {
        final restore = math.min(remaining, (1 - d) / refillRate);
        d += restore * refillRate;
        remaining -= restore;
      }
      if (d < slowFrom) {
        final early = math.min(remaining, (slowFrom - d) / accumulationRate);
        d += early * accumulationRate;
        remaining -= early;
      }
      if (d >= slowFrom && d < lateFrom) {
        // Retain the short/medium-time accumulation curve; cross into the slow long-idle
        // phase without a jump or frame-size dependent behavior.
        final untilLate =
            math.log((middleMax - d) / (middleMax - lateFrom)) / slowRate;
        final mediumTime = math.min(remaining, untilLate);
        d = mediumTime >= untilLate
            ? lateFrom
            : middleMax - (middleMax - d) * math.exp(-slowRate * mediumTime);
        remaining -= mediumTime;
      }
      if (d >= lateFrom && d < naturalMax) {
        d = naturalMax - (naturalMax - d) * math.exp(-lateRate * remaining);
      } else if (d > naturalMax) {
        // A shattered ball leaves a taller local bank that settles slowly
        // only towards the natural snowpack, never back to the initial line.
        d = math.max(naturalMax, d - remaining * .012);
      }
      _depth[i] = d;
    }
  }

  void deposit(double center, double radius, double width) {
    if (width <= 0) return;
    // Spread the powder over a rounded footprint. Larger balls contribute
    // more snow, rather than every ball adding the same tiny amount.
    // With a footprint proportional to r and peak proportional to r, the
    // released volume scales with the cross-sectional area of the ball.
    // Looser powder spreads sideways and has a flattened round crown,
    // rather than forming a narrow pointed mountain. The wider footprint
    // compensates for the lower peak so the snow volume stays comparable.
    final reach = math.max(14.0, radius * 3.3);
    final peak = math.max(.53, radius * .12);
    for (var i = 0; i < _depth.length; i++) {
      final x = i / (_depth.length - 1) * width;
      final d = (x - center).abs() / reach;
      if (d < 1) {
        final u = d * d;
        final dome = 1 - 3 * u * u + 2 * u * u * u;
        // Keep the added physical height smooth even across the bank's
        // irregular underlying texture.
        final increment = peak * dome * 5.9 / _bankScale(x);
        _depth[i] = math.min(impactMax, _depth[i] + increment);
      }
    }
  }

  void excavate(double center, double radius, double width, double amount) {
    if (width <= 0) return;
    final reach = radius + 17;
    for (var i = 0; i < _depth.length; i++) {
      final x = i / (_depth.length - 1) * width;
      final distance = (x - center).abs();
      if (distance >= reach) continue;
      final taper = ((reach - distance) / 9).clamp(0.0, 1.0);
      _depth[i] = math.max(.05, _depth[i] - amount * taper);
    }
  }

  void reset() => _depth.fillRange(0, _depth.length, 1);
}

/// Per-chat snow simulation. The host may save or restore the geometry locally.
/// This component never transmits scene or conversation data.
class SnowConversationScene {
  bool open = false;
  final SnowCover _cover = SnowCover();
  final List<_SnowPile> _piles = [];
  final Set<String> _clawdSeen = {};
  double _width = 0;
  DateTime? _pausedAt;
  bool editing = false;
  bool remoteReady = false;
  bool restored = false;
  final List<SnowPetCommand> _commands = [];
  final Map<String, String> receipts = {};

  Map<String, dynamic>? snapshot() {
    if (_width <= 0 || editing) return null;
    return {
      'version': 2,
      'width': _width,
      'captured_at': DateTime.now().millisecondsSinceEpoch,
      'depth': _cover._depth.map((d) => (d * 1000).round() / 1000).toList(),
      'piles': [
        for (final p in _piles)
          {
            'id': p.id,
            if (p.name != null) 'name': p.name,
            'x': (p.x / _width).clamp(0.0, 1.0),
            'radii': List<double>.of(p.radii),
            'support': p.support,
            'buried': ((_cover.visibleDepthAt(p.x, _width) * _bankScale(p.x) -
                        p.support) /
                    (p.radii.fold<double>(0, (a, b) => a + 2 * b) -
                        (p.radii.length - 1) * 3))
                .clamp(0.0, 1.0),
          },
      ],
    };
  }

  void restore(Map<String, dynamic> data) {
    final width = (data['width'] as num).toDouble();
    final depth =
        (data['depth'] as List).map((v) => (v as num).toDouble()).toList();
    if (!width.isFinite ||
        width <= 0 ||
        depth.length != 96 ||
        depth.any((x) => !x.isFinite || x < 0 || x > SnowCover.impactMax)) {
      throw const FormatException('Invalid snow scene');
    }
    final entries = <_SnowPile>[];
    for (final raw in data['piles'] as List) {
      final p = Map<String, dynamic>.from(raw as Map);
      final x = (p['x'] as num).toDouble();
      final r = (p['radii'] as List).map((v) => (v as num).toDouble()).toList();
      final id = p['id'] as String;
      final support = (p['support'] as num).toDouble();
      if (id.isEmpty ||
          !x.isFinite ||
          x < 0 ||
          x > 1 ||
          !support.isFinite ||
          support < 0 ||
          r.isEmpty ||
          r.length > 3 ||
          r.any((v) => !v.isFinite || v < 3 || v > 40)) {
        throw const FormatException('Invalid snow pile');
      }
      entries.add(
        _SnowPile(
          width * x,
          r,
          support: support,
          id: id,
          name: p['name'] is String ? p['name'] as String : null,
        ),
      );
    }
    _width = width;
    _cover._depth.setAll(0, depth);
    _piles
      ..clear()
      ..addAll(entries);
  }

  /// Queue an explicit action. The result is recorded in [receipts] after
  /// the real animation and geometry change, not when the command is queued.
  /// The host can use this method from buttons or its own AI tool adapter.
  String play(SnowAction action, {String? target, String? name}) {
    final id =
        'local-${DateTime.now().microsecondsSinceEpoch}-${_nextCommand++}';
    remoteReady = true;
    acceptCommands([
      {'id': id, 'action': action.wireName, 'target': target, 'name': name},
    ]);
    return id;
  }

  static int _nextCommand = 0;

  /// Queue/receipt metadata can be persisted by the host independently of
  /// geometry. Restore only commands that do not already have receipts.
  Map<String, dynamic> commandState() => {
        'commands': [
          for (final command in _commands)
            {
              'id': command.id,
              'action': command.action,
              'target': command.target,
              'name': command.name
            },
        ],
        'receipts': Map<String, String>.of(receipts),
      };

  void restoreCommandState(Map<String, dynamic> data) {
    final raw = data['receipts'];
    if (raw is Map) {
      for (final entry in raw.entries) {
        if (entry.key is String &&
            const {'done', 'blocked', 'missing', 'cancelled'}
                .contains(entry.value)) {
          receipts[entry.key as String] = entry.value as String;
        }
      }
    }
    final pending = data['commands'];
    if (pending is List) acceptCommands(pending);
  }

  /// Inspect stable geometry for UI or model tools. Unlike [snapshot], this
  /// stays available during an animation; callers must not persist it mid-edit.
  Map<String, dynamic> look() => {
        'editing': editing,
        'scene': snapshot(),
        'pending': [for (final command in _commands) command.id],
        'receipts': Map<String, String>.of(receipts),
      };

  void acceptCommands(List raw) {
    for (final item in raw) {
      if (item is! Map) continue;
      final id = item['id'];
      final action = item['action'];
      if (id is! String ||
          receipts.containsKey(id) ||
          _commands.any((c) => c.id == id) ||
          (!const {'堆雪人', '刨雪人', '打雪仗', '搞破坏', '挨着堆', '起名'}.contains(action)))
        continue;
      remoteReady = true;
      _commands.add(
        SnowPetCommand(
          id,
          action as String,
          item['target'] is String ? item['target'] as String : null,
          item['name'] is String ? item['name'] as String : null,
        ),
      );
    }
  }

  void close({bool preserve = false}) {
    open = false;
    if (preserve) return;
    for (final command in _commands) {
      receipts[command.id] = 'cancelled';
    }
    _commands.clear();
    remoteReady = false;
    _cover.reset();
    _piles.clear();
    _clawdSeen.clear();
    _width = 0;
    _pausedAt = null;
  }
}

/// Explicit playground actions; never inferred from chat text.
enum SnowAction {
  build('堆雪人'),
  dig('刨雪人'),
  throwSnowball('打雪仗'),
  smash('搞破坏'),
  buildBeside('挨着堆'),
  name('起名');

  const SnowAction(this.wireName);
  final String wireName;
}

class SnowPetCommand {
  const SnowPetCommand(this.id, this.action, this.target, this.name);
  final String id, action;
  final String? target, name;
}

/// Keep snow scenes for the current logged-in session across chat navigation.
/// Changing the account clears every old scene.
class SnowConversationScenes {
  static Object? _scope;
  static final _scenes = <String, SnowConversationScene>{};
  static SnowConversationScene of(Object scope, String agent) {
    if (_scope != scope) {
      _scope = scope;
      _scenes.clear();
    }
    return _scenes.putIfAbsent(agent, SnowConversationScene.new);
  }

  static void clearForTest() {
    _scenes.clear();
    _scope = null;
  }
}

class _SnowPlaygroundState extends State<SnowPlayground>
    with SingleTickerProviderStateMixin {
  late final _piles = widget.scene?._piles ?? <_SnowPile>[];
  late final _cover = widget.scene?._cover ?? SnowCover();
  int? _snowTick;
  late final AnimationController _flakes;
  Offset? _down, _drag;
  Offset _grabOffset = Offset.zero;
  bool _onSnow = false;
  double? _groundDragY;
  final _falls = <_SnowFall>[];
  double _radius = 7;
  double _rotation = 0;
  _SnowPile? _picked, _pendingHead, _detachedFrom;
  double? _detachedRadius;
  Offset? _lastHover, _pressedSweepLast;
  // Touch has no hover. A quick stroke through loose powder acts like a
  // mouse brush; holding for a moment before dragging starts a new ball.
  // Existing balls and snowmen retain immediate grab and pressed-base actions.
  static const _touchRollDelay = Duration(milliseconds: 220);
  Timer? _touchHold;
  int? _touchPointer;
  Offset? _touchOrigin;
  bool _touchRollReady = false, _touchBrush = false;

  late final Set<String> _clawdSeen = widget.scene?._clawdSeen ?? <String>{};
  _SnowClawdJob? _clawdJob;
  bool _clawdPending = false;
  final _clawdFrames = <ui.Image>[];
  final _digFrames = <ui.Image>[];
  final _loadingClawdAssets = <String>{};
  bool _walkLoadFailed = false;

  // Reuse the exact runway art; walking and shovelling use separate poses.
  Future<void> _loadClawdFrames({bool dig = false}) async {
    final pose = dig ? 'sweep' : 'walk';
    final target = dig ? _digFrames : _clawdFrames;
    if (target.isNotEmpty || !_loadingClawdAssets.add(pose)) return;
    if (!dig) _walkLoadFailed = false;
    ui.Codec? codec;
    final frames = <ui.Image>[];
    try {
      final data = await rootBundle
          .load('packages/snow_playground/assets/clawd_runway/$pose.webp');
      codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      for (var i = 0; i < math.min(dig ? 12 : 6, codec.frameCount); i++) {
        frames.add((await codec.getNextFrame()).image);
      }
    } catch (_) {
      if (frames.isEmpty) {
        try {
          final data = await rootBundle
              .load('packages/snow_playground/assets/clawd_runway/$pose.png');
          final fallback = await ui.instantiateImageCodec(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          );
          try {
            frames.add((await fallback.getNextFrame()).image);
          } finally {
            fallback.dispose();
          }
        } catch (_) {}
      }
    } finally {
      codec?.dispose();
      _loadingClawdAssets.remove(pose);
      if (!dig && frames.isEmpty) _walkLoadFailed = true;
      if (mounted && frames.isNotEmpty) {
        setState(() => target.addAll(frames));
      } else {
        for (final frame in frames) {
          frame.dispose();
        }
      }
    }
  }

  void _finishCommand(_SnowClawdJob? job, String result) {
    final id = job?.commandId;
    final scene = widget.scene;
    if (id == null || scene == null) return;
    scene.receipts[id] = result;
    scene._commands.removeWhere((c) => c.id == id);
    job!.commandId = null;
  }

  void _cancelClawd() {
    _restoreCarriedBall(_clawdJob);
    _finishCommand(_clawdJob, 'cancelled');
    _clawdPending = false;
    _clawdJob = null; // The actual partly rolled ball remains in the scene.
  }

  @override
  void didUpdateWidget(covariant SnowPlayground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.clawdCue != null &&
        widget.clawdCue != oldWidget.clawdCue &&
        _clawdSeen.add(widget.clawdCue!)) {
      if (_clawdSeen.length > 128) _clawdSeen.remove(_clawdSeen.first);
      // Coalesce repeated host updates; never interrupt a held ball.
      if (_down == null && _drag == null) {
        if (widget.scene?.remoteReady != true) _clawdPending = true;
        unawaited(_loadClawdFrames());
      }
    }
  }

  _SnowClawdJob? _chooseClawdJob({
    bool? stack,
    _SnowPile? onlyTarget,
    bool preferLoose = true,
    bool allowShort = false,
  }) {
    final wantsStack = stack ?? widget.clawdStack;
    if (_size.width < 120 || _maxRadius < 8) return null;
    final r = math.min(15.0, _maxRadius);
    final piles = List<_SnowPile>.of(_piles);
    // Only choose a corridor long enough to leave the surrounding snowmen
    // untouched. Prefer a clear route ending alongside an unfinished stack.
    _SnowClawdJob? best;
    double bestScore = -1e9;
    for (final dir in [1.0, -1.0]) {
      for (double start = 45; start < _size.width - 45; start += 5) {
        final normalLength = math.min(86.0, _size.width * .27);
        for (final length in [
          normalLength,
          if (onlyTarget != null || allowShort) math.min(normalLength, 55.0),
          if (onlyTarget != null || allowShort) math.min(normalLength, 38.0),
        ]) {
          final end = start + dir * length;
          if (end < r + 8 || end > _size.width - r - 8) continue;
          final a = math.min(start, end), b = math.max(start, end);
          if (piles.any(
            (p) => p.x + p.widest + r + 4 > a && p.x - p.widest - r - 4 < b,
          )) continue;
          final available = _cover.at(start, _size.width) +
              _cover.at((start + end) / 2, _size.width) +
              _cover.at(end, _size.width);
          if (available < .25) continue;
          _SnowPile? target;
          double distance = 9999;
          if (wantsStack) {
            for (final p in piles) {
              if ((onlyTarget != null && p != onlyTarget) ||
                  p.radii.length >= 3 ||
                  (p.x - end) * dir <= 0) continue;
              final d = (p.x - end).abs();
              if (d < distance &&
                  d < 65 &&
                  piles.every((q) => q == p || (q.x - end) * (q.x - p.x) > 0)) {
                final room = (p.top(_pileGround(p)) + 2) / 2;
                if (room >= p.radii.last * .82) {
                  target = p;
                  distance = d;
                }
              }
            }
          }
          if (onlyTarget != null && target == null) continue;
          final score = available -
              (start - _size.width * .48).abs() * .008 +
              (target == null ? 0 : 100 - distance * .2) +
              length * .01;
          if (score > bestScore) {
            bestScore = score;
            best = _SnowClawdJob(
              start: start,
              end: end,
              direction: dir,
              stackTarget: target,
            );
          }
        }
      }
    }
    // When asked to push, prefer a real loose ball already on the snow if
    // there is room ahead. It stays the same draggable object afterwards.
    if (!wantsStack && preferLoose) {
      for (final p in piles) {
        if (p.radii.length != 1 || p.velocity.abs() > 10) continue;
        for (final dir in [1.0, -1.0]) {
          final end = p.x + dir * 60;
          final r = math.max(p.radii.first, 15.0);
          if (end < r + 8 || end > _size.width - r - 8) continue;
          final a = math.min(p.x, end), b = math.max(p.x, end);
          if (piles.any(
            (q) =>
                q != p &&
                q.x + q.widest + r + 4 > a &&
                q.x - q.widest - r - 4 < b,
          )) continue;
          return _SnowClawdJob(start: p.x, end: end, direction: dir, ball: p);
        }
      }
    }
    return best;
  }

  _SnowClawdJob? _besideJob(_SnowPile anchor, double? fromX) {
    final r = math.min(15.0, _maxRadius);
    _SnowClawdJob? best;
    double bestCost = double.infinity;
    for (final dir in [1.0, -1.0]) {
      final end = anchor.x - dir * (anchor.widest + r + 4);
      final start = end - dir * math.min(62.0, _size.width * .20);
      if (math.min(start, end) < r + 10 ||
          math.max(start, end) > _size.width - r - 10) continue;
      final a = math.min(start, end), b = math.max(start, end);
      if (_piles.any(
        (p) => p.x + p.widest + r + 3 > a && p.x - p.widest - r - 3 < b,
      )) continue;
      if (_cover.at(start, _size.width) + _cover.at(end, _size.width) < .25)
        continue;
      // Leave enough untouched powder outside the first rolling track to
      // build a second ball, particularly near the edge of a narrow phone.
      double clearance = dir > 0 ? end : _size.width - end;
      for (final p in _piles) {
        if (p == anchor || (end - p.x) * dir <= 0) continue;
        clearance = math.min(clearance, (end - p.x).abs() - p.widest);
      }
      final cost = -clearance * 2 +
          (start - (fromX ?? (dir > 0 ? 0 : _size.width))).abs() * .1;
      if (cost < bestCost) {
        bestCost = cost;
        best = _SnowClawdJob(
          start: start,
          end: end,
          direction: dir,
          kind: '挨着堆',
          specialTarget: anchor,
        );
      }
    }
    return best;
  }

  // When a direct rolling corridor is blocked, make a real ball elsewhere
  // and carry it above the crowded snowmen. No old pile changes position.
  _SnowClawdJob? _stackOrCarry(_SnowPile target) {
    if (!_piles.contains(target) ||
        target.radii.length >= 3 ||
        (target.top(_pileGround(target)) + 2) / 2 < 4) return null;
    final direct = _chooseClawdJob(stack: true, onlyTarget: target);
    if (direct != null) return direct;
    final source = _chooseClawdJob(
      stack: false,
      preferLoose: false,
      allowShort: true,
    );
    if (source == null) return null;
    return _SnowClawdJob(
      start: source.start,
      end: source.end,
      direction: source.direction,
      stackTarget: target,
      kind: '搬上堆',
    );
  }

  bool _freeSeat(double x, double radius, {_SnowPile? except}) =>
      x >= radius + 5 &&
      x <= _size.width - radius - 5 &&
      _piles.every(
        (p) => p == except || (p.x - x).abs() >= p.widest + radius + 2,
      );

  _SnowClawdJob? _besideOrCarry(_SnowPile anchor, double? fromX) {
    final direct = _besideJob(anchor, fromX);
    if (direct != null) return direct;
    final source = _chooseClawdJob(
      stack: false,
      preferLoose: false,
      allowShort: true,
    );
    if (source == null) return null;
    for (double r = math.min(15.0, anchor.widest); r >= 7; r -= 1) {
      for (final dir in [1.0, -1.0]) {
        final seat = anchor.x + dir * (anchor.widest + r + 2.5);
        if (!_freeSeat(seat, r)) continue;
        final job = _SnowClawdJob(
          start: source.start,
          end: source.end,
          direction: source.direction,
          specialTarget: anchor,
          kind: '搬过去挨着堆',
        );
        job.carrySeat = seat;
        job.carryFit = r;
        return job;
      }
    }
    return null;
  }

  void _beginCarry(_SnowClawdJob job, _SnowPile ball) {
    job.carryOrigin = Offset(ball.x, _pileGround(ball) - ball.radii.first);
    job.carryPos = job.carryOrigin;
    job.carrying = true;
    job.carryTime = 0;
    _piles.remove(ball);
  }

  void _restoreCarriedBall(_SnowClawdJob? job) {
    if (job == null || !job.carrying || job.ball == null) return;
    final ball = job.ball!;
    final r = ball.radii.first;
    // Return the partly moved material to the original clean rolling strip.
    // If the user has just occupied it, preserve it as powder instead.
    if (_freeSeat(ball.x, r, except: ball)) {
      ball.support = _newSupport(ball.x, r);
      ball.velocity = 0;
      _piles.add(ball);
    } else {
      _cover.deposit(ball.x, r, _size.width);
    }
    job.carrying = false;
    job.carryPos = null;
  }

  Offset _carriedPoint(_SnowClawdJob job, double x) {
    final r = job.ball!.radii.first;
    final cx = (x + job.facing * 12).clamp(r, _size.width - r).toDouble();
    final base =
        _snowTerrainY(_cover, _piles, x, _size.width, _ground) - 28 - r;
    double y = base;
    for (final p in _piles) {
      final d = (p.x - cx).abs();
      final reach = p.widest + r + 8;
      final weight = (1 - (d - reach) / 45).clamp(0.0, 1.0);
      if (weight <= 0) continue;
      final clearance = p.top(_pileGround(p)) - r - 7;
      y = math.min(
        y,
        base +
            (math.min(base, clearance) - base) *
                Curves.easeInOut.transform(weight),
      );
    }
    return Offset(cx, y);
  }

  bool _continueCarry(_SnowClawdJob job, double dt) {
    final ball = job.ball!;
    final target = job.stackTarget;
    final anchor = job.specialTarget;
    if ((target != null && !_piles.contains(target)) ||
        (anchor != null && !_piles.contains(anchor))) {
      _restoreCarriedBall(job);
      _finishCommand(job, 'missing');
      job.finished = true;
      return true;
    }
    final seat = target?.x ?? job.carrySeat!;
    final r = ball.radii.first;
    job.carryTime += dt;
    if (job.carryTime < .85) {
      final desired = _carriedPoint(job, job.x);
      job.carryPos = Offset.lerp(
        job.carryOrigin,
        desired,
        Curves.easeInOut.transform(job.carryTime / .85),
      )!;
      return false;
    }
    // Approach the destination from the nearest side of the travelling crab.
    final side = (seat - job.carryOrigin!.dx).sign;
    final contact = (seat -
            (side == 0 ? job.direction : side) *
                ((target?.widest ?? job.carryFit ?? r) + 12))
        .clamp(16.0, _size.width - 16)
        .toDouble();
    final arrived = _walkClawd(job, contact, dt);
    final desired = _carriedPoint(job, job.x);
    job.carryPos = Offset.lerp(job.carryPos, desired, math.min(1, dt * 14))!;
    if (!arrived) return false;
    // Re-check the physical fit immediately before committing the placement.
    final origin = job.carryPos!;
    if (target != null) {
      final room = (target.top(_pileGround(target)) + 2) / 2;
      double? fitted;
      if (target.radii.length < 3)
        fitted = math.min(
          room,
          r.clamp(target.radii.last * .82, target.radii.last),
        );
      if (fitted == null || fitted < 4) {
        _restoreCarriedBall(job);
        _finishCommand(job, 'blocked');
        job.finished = true;
        return true;
      }
      target.landingFrom = origin;
      target.landingRadiusFrom = r;
      target.landedAt = _elapsed;
      target.landingDuration = 1200;
      target.radii.add(fitted);
      job.carrying = false;
      job.carryPos = null;
      job.finished = true;
      _finishCommand(job, 'done');
      return true;
    }
    final fitted = math.min(r, job.carryFit ?? r);
    if (!_freeSeat(seat, fitted)) {
      _restoreCarriedBall(job);
      _finishCommand(job, 'blocked');
      job.finished = true;
      return true;
    }
    ball.x = seat;
    ball.radii[0] = fitted;
    ball.support = _newSupport(seat, fitted);
    ball.landedAt = _elapsed;
    ball.landingDuration = 1200;
    ball.landingFrom = origin;
    ball.landingRadiusFrom = r;
    _piles.add(ball);
    job.carrying = false;
    job.carryPos = null;
    // Build the second ball using another real rolling/carrying trip.
    final next = _stackOrCarry(ball);
    if (next == null) {
      job.finished = true;
      _finishCommand(job, 'blocked');
      return true;
    }
    next.remote = true;
    next.x = job.x;
    next.facing = job.facing;
    next.commandId = job.commandId;
    job.commandId = null;
    _clawdJob = next;
    return true;
  }

  bool _throwSnowball(_SnowClawdJob job, _SnowPile ball) {
    // Aim only at an unoccupied stretch of real snow, never the named
    // snowmen. It is an ordinary game snowball and deposits real powder.
    final r = ball.radii.first;
    final from = Offset(ball.x, _pileGround(ball) - r);
    double? landing;
    for (final dir in [job.direction, -job.direction]) {
      for (final distance in [105.0, 85.0, 65.0, 45.0]) {
        final x = ball.x + dir * distance;
        if (x < r + 7 || x > _size.width - r - 7) continue;
        if (_piles.any((p) => p != ball && (p.x - x).abs() < p.widest + r + 9))
          continue;
        landing = x;
        break;
      }
      if (landing != null) break;
    }
    if (landing == null) return false;
    _piles.remove(ball);
    job.facing = (landing - ball.x).sign;
    final end = Offset(landing, _ground - _newSupport(landing, r) - r);
    final impact = _SnowImpact(
      from,
      end,
      r,
      ball.rollAngle,
      _elapsed,
      1100,
      arcHeight: 48,
    );
    job.throwing = impact;
    _impacts.add(impact);
    return true;
  }

  _SnowClawdJob? _nextRemoteJob({double? fromX}) {
    final scene = widget.scene;
    if (scene == null ||
        !scene.remoteReady ||
        scene._commands.isEmpty ||
        _size.width < 120) return null;
    final command = scene._commands.first;
    final target = _piles.where((p) => p.id == command.target).firstOrNull;
    if (command.target != null && target == null) {
      scene.receipts[command.id] = 'missing';
      scene._commands.removeAt(0);
      return null;
    }
    _SnowClawdJob? job;
    if (command.action == '刨雪人' && target != null) {
      final dir =
          (fromX ?? (target.x < _size.width / 2 ? 0.0 : _size.width)) < target.x
              ? 1.0
              : -1.0;
      job = _SnowClawdJob(
        start: target.x,
        end: target.x,
        direction: dir,
        digTarget: target,
        commandId: command.id,
      );
    } else if (command.action == '堆雪人') {
      if (target == null || target.radii.length < 3) {
        job = target == null
            ? _chooseClawdJob(stack: true)
            : _stackOrCarry(target);
      }
    } else if (command.action == '打雪仗') {
      job = _chooseClawdJob(stack: false, preferLoose: false);
      job?.kind = '打雪仗';
    } else if (command.action == '挨着堆' &&
        target != null &&
        target.radii.length >= 2) {
      job = _besideOrCarry(target, fromX);
    } else if ((command.action == '搞破坏' || command.action == '起名') &&
        target != null &&
        target.radii.length >= 2) {
      final n = command.name?.trim();
      final validName = n != null &&
          n.isNotEmpty &&
          n.runes.length <= 12 &&
          !n.contains(RegExp(r'[\x00-\x1f]'));
      if ((command.action == '搞破坏' && target.name == null) ||
          (command.action == '起名' && validName)) {
        final dir =
            (fromX ?? (target.x < _size.width / 2 ? 0.0 : _size.width)) <
                    target.x
                ? 1.0
                : -1.0;
        job = _SnowClawdJob(
          start: target.x,
          end: target.x,
          direction: dir,
          kind: command.action,
          specialTarget: target,
          newName: n,
        );
      }
    }
    if (job == null) {
      scene.receipts[command.id] = 'blocked';
      scene._commands.removeAt(0);
    } else {
      job.remote = true;
      job.commandId = command.id;
      job.x = fromX ?? (job.direction > 0 ? -36.0 : _size.width + 36.0);
      job.facing = job.direction;
      unawaited(_loadClawdFrames());
      if (job.digTarget != null || job.kind == '搞破坏')
        unawaited(_loadClawdFrames(dig: true));
    }
    return job;
  }

  double _clawdSlope(double x, double direction) {
    final before = _snowTerrainY(
      _cover,
      _piles,
      x - direction * 9,
      _size.width,
      _ground,
    );
    final after = _snowTerrainY(
      _cover,
      _piles,
      x + direction * 9,
      _size.width,
      _ground,
    );
    return (after - before) / 18;
  }

  double _clawdTerrainSpeed(double x, double direction) {
    final slope = _clawdSlope(x, direction);
    // Uphill is slower; a downward slope permits a slightly faster gait.
    return slope < 0
        ? (1 / (1 - slope * 1.65)).clamp(.36, 1.0)
        : (1 + slope * .22).clamp(1.0, 1.22);
  }

  bool _walkClawd(_SnowClawdJob job, double target, double dt) {
    final delta = target - job.x;
    if (delta.abs() <= .5) {
      job.x = target;
      return true;
    }
    job.facing = delta.sign;
    final speed = (delta.abs() < 32 ? 70.0 : 120.0) *
        _clawdTerrainSpeed(job.x, delta.sign);
    job.x += delta.sign * math.min(speed * dt, delta.abs());
    return (target - job.x).abs() <= .5;
  }

  bool _advanceClawd(double dt) {
    if (_clawdJob == null && _down == null && _drag == null) {
      _clawdJob = _nextRemoteJob();
      if (_clawdJob != null) _clawdPending = false;
    }
    if (_clawdPending && _clawdJob == null && _down == null && _drag == null) {
      _clawdPending = false;
      if (_clawdJob == null) _clawdJob = _chooseClawdJob();
    }
    final job = _clawdJob;
    if (job == null || dt <= 0) return false;
    if (job.remote && _clawdFrames.isEmpty) {
      // Never advance an invisible crab while the real sprite is decoding.
      if (_walkLoadFailed) {
        _finishCommand(job, 'blocked');
        _clawdJob = null;
        return true;
      }
      return false;
    }
    if (_down != null || _drag != null) {
      _cancelClawd();
      return true;
    }
    job.time += dt;
    if (job.finished) {
      job.finishTime += dt;
      final nextQueued = widget.scene?._commands.isNotEmpty ?? false;
      if (job.remote && nextQueued && job.finishTime > 3.0) {
        final next = _nextRemoteJob(fromX: job.x);
        if (next != null) {
          _clawdJob = next;
          return true;
        }
      }
      if (job.finishTime > job.linger) {
        if (job.remote) {
          job.exitX ??= job.x < _size.width / 2 ? -36.0 : _size.width + 36.0;
          if (!_walkClawd(job, job.exitX!, dt)) return false;
        }
        _clawdJob = null;
        return true;
      }
      return false;
    }
    final dir = job.direction;
    if (job.carrying) return _continueCarry(job, dt);
    if (job.throwing case final thrown?) {
      if (thrown.deposited) {
        job.finished = true;
        _finishCommand(job, 'done');
        return true;
      }
      return false;
    }
    if ((job.kind == '起名' || job.kind == '搞破坏') && job.specialTarget != null) {
      final target = job.specialTarget!;
      if (!_piles.contains(target)) {
        _finishCommand(job, 'missing');
        _cancelClawd();
        return true;
      }
      if (job.kind == '搞破坏' && target.name != null) {
        _finishCommand(job, 'blocked');
        _cancelClawd();
        return true;
      }
      final contact = (target.x - dir * (target.widest + 12))
          .clamp(16.0, _size.width - 16)
          .toDouble();
      if (!_walkClawd(job, contact, dt)) return false;
      job.facing = dir;
      job.rolling = true;
      job.digTime += dt;
      if (job.kind == '起名' && job.digTime >= .8) {
        target.name = job.newName;
        job.finished = true;
        _finishCommand(job, 'done');
        return true;
      }
      if (job.kind == '搞破坏' && job.digTime >= 1.6) {
        _shatterStack(target);
        job.finished = true;
        _finishCommand(job, 'done');
        return true;
      }
      return true;
    }
    if (job.digTarget case final target?) {
      if (!_piles.contains(target)) {
        _finishCommand(job, 'missing');
        _cancelClawd();
        return true;
      }
      final contact = (target.x - dir * (target.widest + 10)).clamp(
        16.0,
        _size.width - 16,
      );
      if (!_walkClawd(job, contact.toDouble(), dt)) return false;
      job.facing = dir;
      if (!job.rolling) {
        job.digRate = math.max(
          .8,
          (_cover.visibleDepthAt(target.x, _size.width) + 1.2) / 4.5,
        );
        job.rolling = true;
      }
      job.digTime += dt;
      // Spread excavation over several shovelling strokes; never clear the
      // whole snowbank in a single blink, even if it is only lightly covered.
      _sweeps.removeWhere((s) => _elapsed - s.start > 320);
      if (_sweeps.isEmpty || _elapsed - _sweeps.last.start > 100) {
        _sweeps.add(
          _SnowSweep(
            Offset(target.x, _ground - _snowHeight(target.x)),
            -dir,
            _elapsed,
          ),
        );
      }
      _cover.excavate(target.x, target.widest, _size.width, job.digRate * dt);
      _settleSupports();
      if (job.digTime >= 4.5 &&
          _cover.visibleDepthAt(target.x, _size.width) < .7) {
        job.finished = true;
        _finishCommand(job, 'done');
      }
      return true;
    }
    final ball = job.ball;
    if (!job.rolling) {
      final contact = job.start - dir * ((ball?.radii.first ?? 7) + 16);
      if (job.remote) {
        if (!_walkClawd(job, contact, dt)) return false;
        job.facing = dir;
      } else {
        job.x += dir * math.min(56 * dt, (contact - job.x).abs());
        if ((job.x - contact).abs() > .5) return false;
      }
      job.rolling = true;
      if (ball == null) {
        final p = _SnowPile(job.start, [7], support: _newSupport(job.start, 7));
        job.ball = p;
        _piles.add(p);
      }
      return true;
    }
    if (ball == null || !_piles.contains(ball) || ball.radii.length != 1) {
      _cancelClawd();
      return true;
    }
    final from = ball.x;
    final travel = math.min(
      (job.remote ? 18 * _clawdTerrainSpeed(job.x, dir) : 28) * dt,
      (job.end - from).abs(),
    );
    final x = from + dir * travel;
    // Never bulldoze other balls or trigger the player's destructive physics.
    final maxR = math.max(ball.radii.first, math.min(15.0, _maxRadius));
    if ((job.end - from).abs() < .1 ||
        _piles.any((p) => p != ball && (p.x - x).abs() < p.widest + maxR + 3)) {
      if (job.kind == '搬上堆' || job.kind == '搬过去挨着堆') {
        _beginCarry(job, ball);
        return true;
      }
      if (job.kind == '打雪仗') {
        if (_throwSnowball(job, ball)) return true;
        job.finished = true;
        _finishCommand(job, 'blocked');
        return true;
      }
      if (job.kind == '挨着堆') {
        // The first rolled ball becomes the new base. Walk back and roll a
        // second real ball to it instead of making a snowman pop into being.
        final anchor = job.specialTarget;
        final next = anchor != null &&
                _piles.contains(anchor) &&
                (ball.x - job.end).abs() < 8
            ? _stackOrCarry(ball)
            : null;
        if (next != null) {
          next.remote = true;
          next.x = job.x;
          next.facing = job.facing;
          next.commandId = job.commandId;
          job.commandId = null;
          _clawdJob = next;
          return true;
        }
        job.finished = true;
        _finishCommand(job, 'blocked');
        return true;
      }
      final target = job.stackTarget;
      bool stacked = false;
      if (target != null &&
          _piles.contains(target) &&
          target.radii.length < 3 &&
          (target.x - ball.x).abs() <= 65) {
        final prev = target.radii.last;
        final room = (target.top(_pileGround(target)) + 2) / 2;
        final fitted = math.min(room, ball.radii.first.clamp(prev * .82, prev));
        if (fitted >= 4) {
          target.landingFrom = Offset(
            ball.x,
            _pileGround(ball) - ball.radii.first,
          );
          target.landingRadiusFrom = ball.radii.first;
          target.landedAt = _elapsed;
          target.landingDuration = job.remote ? 1050 : _SnowPile.settleMs;
          target.radii.add(fitted);
          _piles.remove(ball);
          stacked = true;
        }
      }
      job.finished = true;
      _finishCommand(job, target == null || stacked ? 'done' : 'blocked');
      return true;
    }
    final gathered = _cover.collect(from, x, ball.radii.first, _size.width);
    final growth = math.min(1.10, math.pow(gathered, .75).toDouble());
    final radius = ball.radii.first;
    ball.radii[0] = math.max(
      radius,
      math.min(math.min(15.0, _maxRadius), radius + travel * .22 * growth),
    );
    ball.rollAngle += travel * dir / ball.radii.first;
    ball.x = x;
    ball.support = _newSupport(x, ball.radii.first);
    job.x = x - dir * (ball.radii.first + 16);
    _settleSupports();
    return false;
  }

  void _touchBegin(PointerDownEvent event) {
    if (_clawdJob != null || _clawdPending) setState(_cancelClawd);
    if (_touchPointer != null) return;
    _touchHold?.cancel();
    _touchBrush = _touchRollReady = false;
    _touchOrigin = null;
    if (!widget.overlay ||
        event.kind != PointerDeviceKind.touch ||
        (defaultTargetPlatform != TargetPlatform.iOS &&
            defaultTargetPlatform != TargetPlatform.android)) {
      return;
    }
    final point = event.localPosition;
    // Only a new ball on loose snow requires the short hold. Already formed
    // objects are still immediately draggable, and can be dismantled.
    if (_piles.any((pile) => _hits(pile, point))) return;
    if (point.dy < _ground - math.max(12.0, _snowHeight(point.dx) + 6)) {
      return;
    }
    _touchPointer = event.pointer;
    _touchOrigin = point;
    _touchHold = Timer(_touchRollDelay, () {
      if (_touchPointer == event.pointer && !_touchBrush) {
        _touchRollReady = true;
      }
    });
  }

  void _touchMove(PointerMoveEvent event) {
    if (_touchPointer != event.pointer || _touchRollReady) return;
    final origin = _touchOrigin;
    if (origin == null) return;
    final point = event.localPosition;
    if (!_touchBrush) {
      // A tiny jitter while holding still is not a sweep.
      if ((point - origin).distance < 5) return;
      _touchHold?.cancel();
      _touchBrush = true;
      _lastHover = origin;
    }
    // Process the raw stroke, including the movement before pan slop.
    _hoverSnow(point);
  }

  void _touchFinish(PointerEvent event) {
    if (_touchPointer != event.pointer) return;
    _touchHold?.cancel();
    _touchPointer = null;
    _touchOrigin = null;
    _lastHover = null;
    // Keep the brush decision until GestureDetector receives pan-end.
  }

  final _hoverEntries = <_SnowPile, int>{};
  final _impacts = <_SnowImpact>[];
  final _sweeps = <_SnowSweep>[];
  Size _size = Size.zero;
  final _paintKey = GlobalKey();
  Offset? _localPointer;
  final _bursts = <_SnowBurst>[];
  Offset? _look() {
    final global = widget.pointer?.value;
    final box = _paintKey.currentContext?.findRenderObject();
    if (global != null && box is RenderBox && box.hasSize) {
      return box.globalToLocal(global);
    }
    return _localPointer;
  }

  double _pileX(_SnowPile pile) => pile.radii.length == 1
      ? pile.x.clamp(
          pile.radii.first * .42,
          math.max(
            pile.radii.first * .42,
            _size.width - pile.radii.first * .42,
          ),
        )
      : _x(pile.x, pile.widest);

  bool _hits(_SnowPile pile, Offset point) {
    if (point.dy >= _ground - _snowHeight(point.dx)) return false;
    var bottom = _pileGround(pile) + 1.2;
    for (final r in pile.radii) {
      final center = Offset(_pileX(pile), bottom - r);
      if ((point - center).distance <= r + 5) return true;
      bottom -= 2 * r - 3;
    }
    return false;
  }

  bool _interactiveAt(Offset point) {
    if (!widget.overlay) return true;
    // Let taps and scrolling pass through the clear parts of the snow
    // overlay. Only actual snow, snowballs, and their small grab margin
    // receive a new pressed gesture.
    if (point.dy >= _ground - math.max(10.0, _snowHeight(point.dx) + 7) &&
        point.dy <= _ground + 4) return true;
    for (final pile in _piles) {
      if (_hits(pile, point)) return true;
      if (pile.radii.length >= 2) {
        final r = pile.radii.first;
        final base = Offset(_pileX(pile), _pileGround(pile) - r + 1.2);
        if ((point.dx - base.dx).abs() <= r + 13 &&
            (point.dy - base.dy).abs() <= r * .8 &&
            point.dy < _ground - _snowHeight(point.dx)) return true;
      }
    }
    return false;
  }

  Offset _headCenter(_SnowPile pile) =>
      Offset(_pileX(pile), pile.top(_pileGround(pile)) + pile.radii.last + 1.2);
  bool _hitHead(_SnowPile pile, Offset point) =>
      pile.radii.length > 1 &&
      point.dy < _ground - _snowHeight(point.dx) &&
      (_headCenter(pile) - point).distance <= pile.radii.last + 3;

  // A deliberate pressed pass across the visible bottom ball crumbles it.
  // Hovering and ordinary head drags never invoke this structural hit test.
  bool _crossesSnowman(_SnowPile pile, Offset from, Offset to) {
    final cx = _pileX(pile);
    // Only the bottom ball is a structural support. Passing over the head
    // or scarf still lets it look towards the pointer.
    final r = pile.radii.first;
    final dx = to.dx - from.dx, dy = to.dy - from.dy;
    final bottomCenter = _pileGround(pile) + 1.2 - r;
    final minY = bottomCenter - r * .82;
    final maxY = math.min(
      bottomCenter + r * .82,
      _ground - _snowHeight(cx) + 2,
    );
    if (maxY <= minY || dx.abs() < 2 || dx.abs() < dy.abs() * 1.5) {
      if (to.dy < minY || to.dy > maxY) _hoverEntries.remove(pile);
      return false;
    }
    final origin = _down;
    if (origin != null &&
        (origin.dx - cx).abs() <= r * .65 &&
        origin.dy >= minY &&
        origin.dy <= maxY &&
        (to.dx - origin.dx).abs() >= math.max(10.0, r * .70) &&
        (to.dy - origin.dy).abs() <= (to.dx - origin.dx).abs() * .45 &&
        to.dy >= minY &&
        to.dy <= maxY) {
      _hoverEntries.remove(pile);
      return true;
    }
    final nearest = ((cx - from.dx) / dx).clamp(0.0, 1.0);
    final y = from.dy + dy * nearest;
    if (y < minY || y > maxY) {
      _hoverEntries.remove(pile);
      return false;
    }
    final left = cx - r * .54, right = cx + r * .54;
    if (from.dx <= left && to.dx >= right ||
        from.dx >= right && to.dx <= left) {
      _hoverEntries.remove(pile);
      return true;
    }
    if (from.dx <= left && to.dx > left && to.dx < right) {
      _hoverEntries[pile] = -1;
    } else if (from.dx >= right && to.dx < right && to.dx > left) {
      _hoverEntries[pile] = 1;
    }
    final side = _hoverEntries[pile];
    if (side == -1 && to.dx >= right || side == 1 && to.dx <= left) {
      _hoverEntries.remove(pile);
      return true;
    }
    if ((to.dx - cx).abs() > r * 1.4) _hoverEntries.remove(pile);
    return false;
  }

  void _hoverSnow(Offset point) {
    final previous = _lastHover;
    final last = previous ?? point;
    _lastHover = point;
    _localPointer = point;
    if (previous != null && (point - last).distance < .1) {
      if (!_flakes.isAnimating) setState(() {});
      return;
    }
    final dx = point.dx - last.dx;
    final surface = _ground - _snowHeight(point.dx);
    final removed = _cover.sweep(
      last,
      point,
      _size.width,
      _ground,
      settling: (x) => _bursts.any(
        (b) =>
            _elapsed - b.start < 420 &&
            (x - b.center.dx).abs() < b.radii.reduce(math.max) * 3.3,
      ),
    );
    if (removed) _settleSupports();
    final nearLoose = _piles.any(
      (pile) =>
          pile.radii.length == 1 &&
          (Offset(_pileX(pile), _pileGround(pile) - pile.radii.first) - point)
                  .distance <=
              pile.radii.first + 8 &&
          point.dy < _ground - _snowHeight(point.dx) + 3,
    );
    if (!removed && !nearLoose) {
      if (!_flakes.isAnimating) setState(() {});
      return;
    }
    setState(() {
      if (removed && _flakes.isAnimating) {
        _sweeps.removeWhere((s) => _elapsed - s.start > 320);
        if (_sweeps.length < 42) {
          _sweeps.add(
            _SnowSweep(
              Offset(point.dx, point.dy.clamp(surface, _ground)),
              dx.sign,
              _elapsed,
            ),
          );
        }
      }
      if (dx.abs() > .5) {
        for (final pile in List<_SnowPile>.of(_piles)) {
          if (pile.radii.length != 1) continue;
          final center = Offset(
            _pileX(pile),
            _pileGround(pile) - pile.radii.first,
          );
          if ((center - point).distance <= pile.radii.first + 8 &&
              point.dy < _ground - _snowHeight(point.dx) + 3 &&
              (center.dx - last.dx) * dx >= 0) {
            final desired = center.dx +
                dx.sign * math.min(14, math.max(2.5, dx.abs() * .86));
            _shiftLoose(pile, desired);
          }
        }
      }
    });
  }

  int get _elapsed => _flakes.lastElapsedDuration?.inMilliseconds ?? 0;

  double get _ground => _size.height - 3;
  double _snowHeight(double x) {
    final xx = x.clamp(0.0, _size.width);
    return _cover.visibleDepthAt(xx, _size.width) * _bankScale(xx);
  }

  double _newSupport(double x, double radius) {
    final height = _snowHeight(x);
    // The thin lip remains the original ground; thick drifts can support
    // playable snowballs above it. Leave enough height for the ball itself.
    return height <= 9
        ? 0
        : math.min(height - 3, math.max(0.0, _ground - 2 * radius - 3));
  }

  double _pileGround(_SnowPile pile) =>
      _ground -
      math.min(pile.support, _newSupport(_pileX(pile), pile.radii.first));

  void _settleSupports() {
    for (final pile in _piles) {
      pile.support = math.min(
        pile.support,
        _newSupport(_pileX(pile), pile.radii.first),
      );
    }
  }

  double get _maxRadius =>
      math.min(_size.width < 550 ? 19.0 : 24.0, (_ground - 2) / 6);
  Offset _seat(_SnowPile pile) =>
      Offset(_pileX(pile), pile.top(_pileGround(pile)) - _radius + 3);
  double _fittedRadius(_SnowPile pile) {
    final room = (pile.top(_pileGround(pile)) + 2) / 2;
    final previous = pile.radii.last;
    // A gently seated third ball is sculpted to the middle ball, even if
    // initially much larger. A tiny ball grows to an appropriate size.
    final cap = pile.radii.length >= 2 ? previous : previous * 1.19;
    return math.min(room, _radius.clamp(previous * .82, cap));
  }

  _SnowPile? _targetAt(Offset point) {
    _SnowPile? best;
    double distance = double.infinity;
    for (final pile in _piles) {
      if (pile.radii.length >= 3 ||
          (pile.radii.length == 1 && _radius > pile.radii.last * 1.19) ||
          _fittedRadius(pile) < 4) {
        continue;
      }
      final top = pile.top(_pileGround(pile));
      final rawSeat = _seat(pile);
      final fittedSeat = Offset(rawSeat.dx, top - _fittedRadius(pile) + 3);
      if (point.dy > top + _radius * .35 ||
          (point.dx - rawSeat.dx).abs() >
              math.max(15, _radius + pile.radii.last * .55)) {
        continue;
      }
      // Accept both the original sized ball's contact point and the final
      // corrected size. A big third ball shouldn't require impossible space
      // above the scene's upper edge.
      final d = math.min(
        (point - rawSeat).distance,
        (point - fittedSeat).distance,
      );
      if (d < math.max(20, _radius + 9) && d < distance) {
        best = pile;
        distance = d;
      }
    }
    return best;
  }

  // Simulation: a clearly larger ball gently placed over a small,
  // independent base may crumble at contact. This narrow scenario is based
  // on the observed low, centered placement; its numerical bounds are OUR
  // approximation, not a claim about the original implementation.
  _SnowPile? _oversizeContactAt(Offset point, double velocity) {
    if (velocity.abs() > 120) return null;
    for (final pile in _piles) {
      if (pile.radii.length != 1 || _radius < pile.radii.first * 1.35) {
        continue;
      }
      final seat = _seat(pile);
      if ((point.dx - seat.dx).abs() <= math.min(5.0, pile.radii.first * .55) &&
          point.dy >= seat.dy - 10 &&
          point.dy <= seat.dy + 5) {
        return pile;
      }
    }
    return null;
  }

  // A heavy ball released above a completed snowman falls onto the top,
  // not onto empty ground beside it. The exact original weight threshold
  // isn't known; use a visibly larger ball, not an ordinary stacking attempt.
  _SnowPile? _heavyStackAt(Offset point) {
    _SnowPile? best;
    var nearest = double.infinity;
    for (final pile in _piles) {
      if (pile.radii.length < 2) continue;
      final heavy =
          _radius >= pile.radii.last * 1.35 || _radius >= _maxRadius * .82;
      if (!heavy) continue;
      final top = pile.top(_pileGround(pile));
      final dx = (point.dx - _pileX(pile)).abs();
      if (pile.radii.length >= 3) {
        // A finished stack cannot accept a fourth section. A heavy ball whose
        // downward path intersects the actual upper sphere must hit it even
        // from a short height or a slightly off-centre release. Require an
        // approach from above; a true sideways miss remains a miss.
        final head = _headCenter(pile);
        final reach = _radius + pile.radii.last;
        if (dx >= reach - 1 || point.dy > head.dy - pile.radii.last * .25) {
          continue;
        }
      } else {
        final dropGap = _seat(pile).dy - point.dy;
        // Two-ball stacks can still accept a gently placed third section.
        if (dropGap < math.max(14.0, _radius * .75) ||
            point.dy > top + _radius * .35 ||
            dx > math.max(6, pile.radii.last * .65 + _radius * .25)) {
          continue;
        }
      }
      if (dx < nearest) {
        nearest = dx;
        best = pile;
      }
    }
    return best;
  }

  // Where an airborne heavy ball first touches the curved top of a
  // complete stack. Keep the released x coordinate rather than snapping it
  // into an unrealistically narrow central target.
  Offset _heavyImpactSeat(_SnowPile pile, Offset from) {
    if (pile.radii.length < 3) return _seat(pile);
    final head = _headCenter(pile);
    final reach = _radius + pile.radii.last;
    final dx = from.dx - head.dx;
    final touchY = head.dy - math.sqrt(math.max(0.0, reach * reach - dx * dx));
    return Offset(from.dx, math.max(from.dy, touchY));
  }

  void _shatterBall(_SnowPile pile, int index) {
    if (!_piles.contains(pile) || index >= pile.radii.length) return;
    final x = _pileX(pile);
    var bottom = _pileGround(pile) + 1.2;
    for (var i = 0; i < index; i++) {
      bottom -= 2 * pile.radii[i] - 3;
    }
    final radius = pile.radii.removeAt(index);
    _cover.deposit(x, radius, _size.width);
    if (!MediaQuery.disableAnimationsOf(context)) {
      _bursts.removeWhere((b) => _elapsed - b.start > 900);
      _bursts.add(_SnowBurst(Offset(x, bottom), [radius], _elapsed));
    }
    pile.velocity = 0;
    pile.landedAt = -1000;
    pile.landingFrom = null;
    if (pile.radii.isEmpty) _piles.remove(pile);
  }

  void _shatterStack(_SnowPile pile) {
    if (!_piles.contains(pile)) return;
    final x = _pileX(pile);
    final radii = List<double>.of(pile.radii);
    for (final r in radii) {
      _cover.deposit(x, r, _size.width);
    }
    if (!MediaQuery.disableAnimationsOf(context)) {
      _bursts.removeWhere((b) => _elapsed - b.start > 900);
      _bursts.add(
        _SnowBurst(Offset(x, _pileGround(pile) + 1.2), radii, _elapsed),
      );
    }
    _hoverEntries.remove(pile);
    _piles.remove(pile);
  }

  void _merge(_SnowPile pile, Offset origin) {
    pile.landingFrom = origin;
    pile.landedAt = _elapsed;
    pile.landingDuration = _SnowPile.settleMs;
    pile.landingRadiusFrom = _radius;
    // A tiny snowball is sculpted into a proportionate new section when seated.
    // Keep normal-sized balls unchanged; do not grow beyond the available field.
    final fitted = _fittedRadius(pile);
    pile.radii.add(fitted);
    _clearDrag();
  }

  // Stop a rolling ball at contact with the neighbouring base. It never
  // automatically jumps onto a pile; the pointer must lift it and release above.
  // Loose snowballs transfer horizontal movement at contact. Stacks remain
  // anchored; destructive collision thresholds of the reference are unknown.
  void _shiftLoose(_SnowPile pile, double desired, [Set<_SnowPile>? visited]) {
    if (!_piles.contains(pile) || pile.radii.length != 1) return;
    visited ??= <_SnowPile>{};
    if (!visited.add(pile)) return;
    final from = _pileX(pile);
    final direction = (desired - from).sign;
    if (direction == 0) return;
    final radius = pile.radii.first;
    var x = desired;
    final others = List<_SnowPile>.of(_piles)
      ..sort(
        (a, b) => direction > 0
            ? _pileX(a).compareTo(_pileX(b))
            : _pileX(b).compareTo(_pileX(a)),
      );
    for (final other in others) {
      if (other == pile || !_piles.contains(other)) continue;
      final center = _pileX(other);
      if ((center - from) * direction < 0) continue;
      final gap = radius + other.radii.first + 2;
      final contact = center - direction * gap;
      if ((x - contact) * direction <= 0) continue;
      if (pile.velocity.abs() >= 480) {
        pile.x = contact;
        _shatterBall(pile, 0);
        return;
      }
      if (other.radii.length == 1) {
        _shiftLoose(other, x + direction * gap, visited);
      }
      if (_piles.contains(other)) {
        final edge = _pileX(other) - direction * gap;
        x = direction > 0 ? math.min(x, edge) : math.max(x, edge);
      }
    }
    final lip = radius * .42;
    pile.rollAngle += (x - from) / radius;
    pile.landingFrom = null;
    if (x <= lip || x >= _size.width - lip) {
      final side = x < _size.width / 2 ? -1.0 : 1.0;
      _falls.add(
        _SnowFall(
          Offset(side < 0 ? lip : _size.width - lip, _ground - radius),
          radius,
          pile.rollAngle,
          side,
          _elapsed,
        ),
      );
      _piles.remove(pile);
    } else {
      pile.x = x;
      pile.support = _newSupport(x, radius);
    }
  }

  double _groundX(double previous, double desired, double radius) {
    final dir = (desired - previous).sign;
    if (dir == 0) return desired;
    var x = desired;
    final others = List<_SnowPile>.of(_piles)
      ..sort(
        (a, b) => dir > 0
            ? _pileX(a).compareTo(_pileX(b))
            : _pileX(b).compareTo(_pileX(a)),
      );
    for (final pile in others) {
      if (!_piles.contains(pile)) continue;
      final center = _pileX(pile);
      if ((center - previous) * dir < 0) continue;
      final gap = pile.radii.first + radius + 2;
      final contact = center - dir * gap;
      if ((x - contact) * dir <= 0) continue;
      if (pile.radii.length == 1) _shiftLoose(pile, x + dir * gap);
      if (_piles.contains(pile)) {
        final edge = _pileX(pile) - dir * gap;
        x = dir > 0 ? math.min(x, edge) : math.max(x, edge);
      }
    }
    return x;
  }

  void _fall(double side) {
    final at = _drag;
    if (at == null) return;
    _falls.removeWhere((f) => _elapsed - f.start > 650);
    _falls.add(_SnowFall(at, _radius, _rotation, side, _elapsed));
    _clearDrag();
  }

  @override
  void initState() {
    super.initState();
    if (widget.scene?.remoteReady == true) unawaited(_loadClawdFrames());
    if (widget.clawdCue case final cue?) _clawdSeen.add(cue);
    if (widget.scene case final scene?) {
      if (scene._pausedAt case final paused?) {
        final seconds = DateTime.now().difference(paused).inMilliseconds / 1000;
        if (seconds > 0) _cover.regrow(seconds);
      }
      scene._pausedAt = null;
    }
    _flakes = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..addListener(() {
        final now = _elapsed;
        final previous = _snowTick;
        if (previous != null && now >= previous) {
          final elapsedSeconds = (now - previous) / 1000;
          // Snow follows real elapsed ticker time even after a long idle gap.
          // Motion integration remains capped to avoid a fling after a pause.
          final dt = elapsedSeconds.clamp(0.0, .12);
          _cover.regrow(elapsedSeconds);
          _settleSupports();
          bool changed = false;
          final length = _piles.length;
          for (final pile in List<_SnowPile>.of(_piles)) {
            if (dt <= 0 || pile.radii.length != 1 || pile.velocity.abs() < 12) {
              continue;
            }
            final from = _pileX(pile);
            _shiftLoose(pile, from + pile.velocity * dt);
            if (_piles.contains(pile)) {
              final moved = (_pileX(pile) - from).abs();
              pile.velocity =
                  moved < .25 ? 0 : pile.velocity * math.exp(-2.6 * dt);
            }
          }
          changed = _piles.length != length;
          changed = _advanceClawd(dt) || changed;
          if (widget.scene case final scene?) {
            scene.editing = _down != null ||
                _drag != null ||
                (_clawdJob != null && !_clawdJob!.finished) ||
                _impacts.any((i) => !i.deposited);
          }
          for (final impact in List<_SnowImpact>.of(_impacts)) {
            if (!impact.deposited && now - impact.start >= impact.duration) {
              impact.deposited = true;
              if (impact.crushTarget case final target?) {
                _shatterStack(target);
              }
              _cover.deposit(impact.end.dx, impact.radius, _size.width);
              _bursts.removeWhere((b) => now - b.start > 900);
              _bursts.add(
                _SnowBurst(
                  Offset(impact.end.dx, impact.end.dy + impact.radius),
                  [impact.radius],
                  now,
                ),
              );
              changed = true;
            }
          }
          _impacts.removeWhere(
            (i) => i.deposited && now - i.start > i.duration + 650,
          );
          if (changed && mounted) setState(() {});
        }
        _snowTick = now;
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _flakes.stop();
    } else if (!_flakes.isAnimating) {
      _snowTick = null;
      _flakes.repeat();
    }
  }

  @override
  void dispose() {
    _restoreCarriedBall(_clawdJob);
    _finishCommand(_clawdJob, 'cancelled');
    if (widget.scene case final scene?) {
      scene.editing = false;
    }
    if (widget.scene case final scene? when scene.open || scene.remoteReady) {
      // Finish unresolved impacts into powder, restore a lifted ball, and
      // discard only transient animation timestamps before switching chats.
      _restorePick();
      for (final impact in _impacts.where((i) => !i.deposited)) {
        if (impact.crushTarget case final target?) {
          if (_piles.remove(target)) {
            for (final r in target.radii) {
              _cover.deposit(target.x, r, _size.width);
            }
          }
        }
        _cover.deposit(impact.end.dx, impact.radius, _size.width);
      }
      for (final p in _piles) {
        p.landingFrom = null;
        p.landingRadiusFrom = null;
        p.landedAt = -1000;
        p.velocity = 0;
      }
      scene._pausedAt = DateTime.now();
    }
    _touchHold?.cancel();
    for (final frame in _clawdFrames) {
      frame.dispose();
    }
    _clawdFrames.clear();
    for (final frame in _digFrames) {
      frame.dispose();
    }
    _digFrames.clear();
    _flakes.dispose();
    super.dispose();
  }

  double _x(double x, double r) =>
      x.clamp(r + 3, math.max(r + 3, _size.width - r - 3));

  void _start(Offset point) {
    if (_touchBrush) return;
    final p = _down ?? point;
    _pendingHead = null;
    _pressedSweepLast = null;
    _SnowPile? picked;
    double distance = double.infinity;
    for (final pile in _piles) {
      if (pile.radii.length != 1) continue;
      final r = pile.radii.first;
      final center = Offset(_pileX(pile), _pileGround(pile) - r);
      final d = (center - p).distance;
      if (point.dy < _ground - _snowHeight(point.dx) &&
          d <= r + 5 &&
          d < distance) {
        picked = pile;
        distance = d;
      }
    }
    if (picked == null) {
      for (final pile in _piles.reversed) {
        if (_hitHead(pile, p)) {
          _pendingHead = pile;
          return;
        }
      }
    }
    if (picked == null &&
        (_piles.any((pile) => pile.radii.length > 1 && _hits(pile, p)) ||
            p.dy < _ground - math.max(12.0, _snowHeight(p.dx) + 6))) {
      // A press on a snowman base or just above the powder is a bare brush,
      // not a freshly created snowball. This requires the pan gesture.
      _pressedSweepLast = p;
      return;
    }
    setState(() {
      _picked = picked;
      _radius = picked?.radii.first ?? 7;
      final center = Offset(
        picked == null ? _x(p.dx, _radius) : _pileX(picked),
        (picked == null
                ? _ground - _newSupport(p.dx, _radius)
                : _pileGround(picked)) -
            _radius,
      );
      // Horizontal grab offset avoids jumping when picking up a loose ball.
      _grabOffset = Offset(center.dx - p.dx, 0);
      if (picked != null) {
        picked.velocity = 0;
        _piles.remove(picked);
      }
      _drag = center;
      _onSnow = true;
      _groundDragY = p.dy;
      _rotation = 0;
    });
  }

  void _move(Offset p) {
    if (_touchBrush) return;
    if (_drag == null &&
        _pendingHead != null &&
        _down != null &&
        p.dy < _down!.dy - 6) {
      final pile = _pendingHead!;
      if (_piles.contains(pile) && pile.radii.length > 1) {
        setState(() {
          final center = _headCenter(pile);
          _radius = pile.radii.removeLast();
          _detachedFrom = pile;
          _detachedRadius = _radius;
          pile.landingFrom = null;
          pile.landedAt = -1000;
          _grabOffset = center - _down!;
          _drag = center;
          _onSnow = false;
          _rotation = 0;
          _pendingHead = null;
        });
      }
    }
    if (_drag == null) {
      final from = _pressedSweepLast;
      if (from != null && _pendingHead == null && _down != null) {
        _pressedSweepLast = p;
        final crossed = _piles
            .where(
              (pile) => pile.radii.length > 1 && _crossesSnowman(pile, from, p),
            )
            .toList();
        if (crossed.isNotEmpty) {
          setState(() {
            for (final pile in crossed) {
              _shatterStack(pile);
            }
          });
        }
      }
      return;
    }
    setState(() {
      final at = _drag!;
      final desired = p.dx + _grabOffset.dx;
      final desiredY = p.dy + _grabOffset.dy;
      // Only actual rolling travel in contact with the snow consumes the cover.
      // A lifted ball keeps its size, even while travelling horizontally.
      // Determine the contact limit from the snowbank before collecting.
      // Use the prior contact point too so a gesture can roll into the now
      // lower trail rather than instantly switching to airborne mode.
      final snowTop = math.max(_snowHeight(at.dx), _snowHeight(desired));
      final contact = math.max(
        _radius + 9,
        snowTop > 9 ? snowTop + _radius + 6 : snowTop + 6,
      );
      final onSnow = desiredY >= _ground - contact ||
          (_onSnow && _groundDragY != null && desiredY >= _groundDragY! - 9);
      if (onSnow) {
        if (!_onSnow) _groundDragY = desiredY;
        var x = _groundX(at.dx, desired, _radius);
        if (_onSnow) {
          final gathered = _cover.collect(at.dx, x, _radius, _size.width);
          _settleSupports();
          // Snow depth affects harvesting, but not a proportional jump in
          // ball size. A light roll through thick snow still grows gently.
          final growth = math.min(1.10, math.pow(gathered, .75).toDouble());
          _radius = math.min(
            _maxRadius,
            _radius + (x - at.dx).abs() * .30 * growth,
          );
        }
        x = _groundX(at.dx, x, _radius);
        _rotation += (x - at.dx) / _radius;
        _drag = Offset(x, _ground - _newSupport(x, _radius) - _radius);
        final lip = _radius * .42;
        if ((x <= lip && desired < at.dx) ||
            (x >= _size.width - lip && desired > at.dx)) {
          final side = x < _size.width / 2 ? -1.0 : 1.0;
          _drag = Offset(side < 0 ? lip : _size.width - lip, _ground - _radius);
          _fall(side);
          return;
        }
      } else {
        _drag = Offset(
          _x(desired, _radius),
          // Drag may rise well above the snow scene, even over a tall
          // three-ball stack. Only the lower floor remains constrained.
          desiredY.clamp(-180.0, _ground - _radius),
        );
      }
      _onSnow = onSnow;
    });
  }

  void _drop([double velocity = 0]) {
    final at = _drag;
    if (at == null) {
      _clearDrag();
      return;
    }
    setState(() {
      if (_onSnow &&
          (at.dx < _radius * .38 || at.dx > _size.width - _radius * .38)) {
        _fall(at.dx < _size.width / 2 ? -1 : 1);
        return;
      }
      final heavy = _onSnow ? null : _heavyStackAt(at);
      if (heavy != null) {
        final seat = _heavyImpactSeat(heavy, at);
        if (MediaQuery.disableAnimationsOf(context)) {
          _shatterStack(heavy);
          _cover.deposit(seat.dx, _radius, _size.width);
        } else {
          final duration = (130 + (seat.dy - at.dy).abs() * 3).round().clamp(
                130,
                360,
              );
          _impacts.add(
            _SnowImpact(
              at,
              seat,
              _radius,
              _rotation,
              _elapsed,
              duration,
              crushTarget: heavy,
            ),
          );
        }
        _clearDrag();
        return;
      }
      final target = _onSnow ? null : _targetAt(at);
      if (target != null) {
        _merge(target, at);
        return;
      }
      final oversize = _onSnow ? null : _oversizeContactAt(at, velocity);
      if (oversize != null) {
        final seat = _seat(oversize);
        // Keep the base and nearby balls intact in this candidate; the
        // reference footage does not establish the base's final state.
        if (MediaQuery.disableAnimationsOf(context)) {
          _cover.deposit(seat.dx, _radius, _size.width);
        } else {
          _impacts.add(
            _SnowImpact(at, seat, _radius, _rotation, _elapsed, 150),
          );
        }
        _clearDrag();
        return;
      }
      final fallDistance =
          _ground - _newSupport(at.dx, _radius) - _radius - at.dy;
      // Candidate threshold is relative to the ball size; the original exact
      // drop-height/velocity threshold has not been established.
      if (!_onSnow && fallDistance >= math.max(55.0, _radius * 3.15)) {
        final x = _x(at.dx + velocity.clamp(-250, 250) * .035, _radius);
        final end = Offset(x, _ground - _newSupport(x, _radius) - _radius);
        final reduced = MediaQuery.disableAnimationsOf(context);
        if (reduced) {
          _cover.deposit(x, _radius, _size.width);
        } else {
          _impacts.add(_SnowImpact(at, end, _radius, _rotation, _elapsed, 340));
        }
        _clearDrag();
        return;
      }
      bool placed = false;
      // Land on the nearest piece of unoccupied ground.
      final candidates = <double>[at.dx];
      for (var i = 1; i <= _size.width ~/ 5; i++) {
        candidates.addAll([at.dx - i * 5, at.dx + i * 5]);
      }
      for (final candidate in candidates) {
        final x = _x(candidate, _radius);
        if (_piles.every(
          (p) => (_pileX(p) - x).abs() >= p.radii.first + _radius + 2,
        )) {
          _piles.add(
            _SnowPile(x, [_radius], support: _newSupport(x, _radius))
              ..landedAt = _elapsed
              ..landingFrom = at
              ..velocity = (_onSnow &&
                      velocity.abs() > 360 &&
                      !MediaQuery.disableAnimationsOf(context))
                  ? velocity.clamp(-950.0, 950.0)
                  : 0,
          );
          placed = true;
          break;
        }
      }
      if (!placed) _restorePick();
      _clearDrag();
    });
  }

  void _restorePick() {
    if (_picked != null && !_piles.contains(_picked)) _piles.add(_picked!);
    if (_detachedFrom != null &&
        _detachedRadius != null &&
        _piles.contains(_detachedFrom)) {
      _detachedFrom!.radii.add(_detachedRadius!);
    }
  }

  void _clearDrag() {
    _touchHold?.cancel();
    _touchPointer = null;
    _touchOrigin = null;
    _touchBrush = _touchRollReady = false;
    _down = _drag = _pressedSweepLast = null;
    _hoverEntries.clear();
    _picked = _pendingHead = _detachedFrom = null;
    _detachedRadius = null;
    _grabOffset = Offset.zero;
    _onSnow = false;
    _groundDragY = null;
  }

  void _cancel() => setState(() {
        _restorePick();
        _clearDrag();
      });

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final compact = screen.width < 600;
    final sceneHeight = math.min(
      compact ? 120.0 : 151.0,
      math.max(92.0, screen.height * .26),
    );
    final count = _piles.where((p) => p.radii.length >= 2).length;
    final muted =
        (widget.dark ?? Theme.of(context).brightness == Brightness.dark)
            ? const Color(0xffc0cbd0)
            : const Color(0xff6f8191);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!widget.overlay)
            Row(
              children: [
                Icon(Icons.ac_unit, size: 15, color: muted),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    count == 0 ? '在雪地上拖动雪球，再叠起来' : '雪人 × $count',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                ),
                IconButton(
                  key: const ValueKey('snow-reset'),
                  tooltip: '清空雪人',
                  onPressed: () => setState(() {
                    _cancelClawd();
                    _piles.clear();
                    _hoverEntries.clear();
                    _bursts.clear();
                    _falls.clear();
                    _impacts.clear();
                    _sweeps.clear();
                    _cover.reset();
                    _clearDrag();
                  }),
                  iconSize: 15,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 28,
                  ),
                  visualDensity: VisualDensity.compact,
                  color: muted,
                  icon: const Icon(Icons.refresh_rounded),
                ),
                IconButton(
                  key: const ValueKey('snow-close'),
                  tooltip: '结束堆雪人',
                  onPressed: widget.onClose,
                  iconSize: 15,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 28,
                  ),
                  visualDensity: VisualDensity.compact,
                  color: muted,
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          SizedBox(
            key: const ValueKey('snow-field'),
            height: sceneHeight,
            width: double.infinity,
            child: Semantics(
              key: const ValueKey('snow-scene-state'),
              value: _piles
                  .where((p) => p.radii.length == 1)
                  .map(
                    (p) => '${(p.x / math.max(1, _size.width) * 100).round()}%',
                  )
                  .join('，'),
              label:
                  '双球 ${_piles.where((p) => p.radii.length == 2).length}，三球 ${_piles.where((p) => p.radii.length == 3).length}，独立雪球 ${_piles.where((p) => p.radii.length == 1).length}'
                  '${_drag != null ? '，手持雪球直径 ${(_radius * 2).round()}' : ''}',
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final nextSize = Size(
                    constraints.maxWidth,
                    constraints.maxHeight,
                  );
                  if (widget.scene case final scene?) {
                    if (scene._width > 0 &&
                        (scene._width - nextSize.width).abs() > .5) {
                      for (final p in _piles) {
                        p.x = p.x / scene._width * nextSize.width;
                      }
                    }
                    scene._width = nextSize.width;
                  }
                  _size = nextSize;
                  return ClipRect(
                    clipper: const _SnowSceneOverflow(),
                    child: MouseRegion(
                      // A real snow hit consumes the press; transparent sky
                      // still passes through because its behavior is translucent.
                      opaque: true,
                      hitTestBehavior: widget.overlay
                          ? HitTestBehavior.translucent
                          : HitTestBehavior.opaque,
                      onEnter: (event) {
                        _lastHover = event.localPosition;
                        _localPointer = event.localPosition;
                      },
                      onHover: (event) => _hoverSnow(event.localPosition),
                      onExit: (_) {
                        _localPointer = null;
                        _lastHover = null;
                        _hoverEntries.clear();
                      },
                      child: _SnowGestureRegion(
                        canHit: _interactiveAt,
                        child: Listener(
                          onPointerDown: _touchBegin,
                          onPointerMove: _touchMove,
                          onPointerUp: _touchFinish,
                          onPointerCancel: _touchFinish,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            dragStartBehavior: DragStartBehavior.down,
                            // Clicking does not break a ball. Crumbling a snowman
                            // requires holding down and sweeping across the bottom.
                            onTapUp: (_) => _down = null,

                            onPanDown: (d) {
                              _hoverEntries.clear();
                              _down = d.localPosition;
                            },
                            onPanStart: (d) => _start(d.localPosition),
                            onPanUpdate: (d) => _move(d.localPosition),
                            onPanEnd: (event) =>
                                _drop(event.velocity.pixelsPerSecond.dx),
                            onPanCancel: _cancel,
                            child: RepaintBoundary(
                              child: CustomPaint(
                                key: _paintKey,
                                painter: _SnowPainter(
                                  List.of(_piles),
                                  _drag,
                                  _radius,
                                  _rotation,
                                  _flakes,
                                  cover: _cover,
                                  look: _look,
                                  pointer: widget.pointer,
                                  bursts: List.of(_bursts),
                                  falls: List.of(_falls),
                                  impacts: List.of(_impacts),
                                  sweeps: List.of(_sweeps),
                                  elapsed: () => _elapsed,
                                  clawd: () => _clawdJob,
                                  clawdFrames: _clawdFrames,
                                  digFrames: _digFrames,
                                  reducedMotion: MediaQuery.disableAnimationsOf(
                                    context,
                                  ),
                                  dark: widget.dark ??
                                      Theme.of(context).brightness ==
                                          Brightness.dark,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 0),
        ],
      ),
    );
  }
}

/// The snow edge is the lip of the composer, not a hard viewport wall.
/// Only the drawing clip expands; the layout and pointer hit region do not.
class _SnowGestureRegion extends SingleChildRenderObjectWidget {
  const _SnowGestureRegion({required this.canHit, required super.child});
  final bool Function(Offset) canHit;
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _SnowGestureRender(canHit);
  @override
  void updateRenderObject(
    BuildContext context,
    covariant _SnowGestureRender renderObject,
  ) {
    renderObject.canHit = canHit;
  }
}

class _SnowGestureRender extends RenderProxyBox {
  _SnowGestureRender(this.canHit);
  bool Function(Offset) canHit;
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      canHit(position) && super.hitTest(result, position: position);
}

class _SnowSceneOverflow extends CustomClipper<Rect> {
  const _SnowSceneOverflow();
  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-28, -220, size.width + 28, size.height + 52);
  @override
  bool shouldReclip(covariant _SnowSceneOverflow oldClipper) => false;
}

class _SnowImpact {
  _SnowImpact(
    this.from,
    this.end,
    this.radius,
    this.rotation,
    this.start,
    this.duration, {
    this.crushTarget,
    this.arcHeight = 0,
  });
  final double arcHeight;
  final _SnowPile? crushTarget;
  final Offset from, end;
  final double radius, rotation;
  final int start, duration;
  bool deposited = false;
}

class _SnowSweep {
  const _SnowSweep(this.at, this.direction, this.start);
  final Offset at;
  final double direction;
  final int start;
}

class _SnowFall {
  const _SnowFall(
    this.origin,
    this.radius,
    this.rotation,
    this.side,
    this.start,
  );
  final Offset origin;
  final double radius, rotation, side;
  final int start;
}

class _SnowBurst {
  _SnowBurst(this.center, this.radii, this.start);
  final Offset center;
  final List<double> radii;
  final int start;
}

/// A separate, non-interactive atmospheric layer, across the whole chat.
class SnowfallLayer extends StatefulWidget {
  const SnowfallLayer({super.key, required this.dark});
  final bool dark;
  @override
  State<SnowfallLayer> createState() => _SnowfallLayerState();
}

class _SnowfallLayerState extends State<SnowfallLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _SnowfallPainter(_clock, widget.dark),
            size: Size.infinite,
          ),
        ),
      );
}

class _SnowfallPainter extends CustomPainter {
  _SnowfallPainter(this.time, this.dark) : super(repaint: time);
  final Animation<double> time;
  final bool dark;
  @override
  void paint(Canvas c, Size s) {
    if (s.isEmpty) return;
    final count = (s.width * s.height / 4300).round().clamp(30, 180);
    for (int i = 0; i < count; i++) {
      final seed = (i * .61803398875) % 1;
      final a = (i * .41421356237) % 1;
      final depth = i % 4;
      final t = time.value;
      final x = (seed * s.width +
              (8 + depth * 4) *
                  math.sin(t * math.pi * 2 * (1 + depth % 2) + i)) %
          s.width;
      final phase = (a + t * (1 + depth % 2)) % 1;
      final y = phase * (s.height + 20) - 10;
      final r = .68 + depth * .23;
      final p = Offset(x, y);
      final fade = (math.min(phase, 1 - phase) * 11).clamp(0.0, 1.0);
      final alpha = (.36 + .13 * depth) * fade;
      final tint = dark
          ? const Color(0xffe8f3ff)
          : (depth > 1 ? const Color(0xff90b2dc) : const Color(0xffbfd4ed));
      final angle = i * 1.71 + t * 2;
      final flake = Path();
      for (var j = 0; j < 6; j++) {
        final theta = angle + j * math.pi / 3;
        final rr = r * (.67 + .27 * (1 + math.sin(i * 2.3 + j * 3.8)));
        final q = p + Offset(math.cos(theta) * rr, math.sin(theta) * rr * .84);
        if (j == 0)
          flake.moveTo(q.dx, q.dy);
        else
          flake.lineTo(q.dx, q.dy);
      }
      flake.close();
      c.drawPath(flake, Paint()..color = tint.withValues(alpha: alpha));
    }
  }

  @override
  bool shouldRepaint(covariant _SnowfallPainter oldDelegate) =>
      oldDelegate.dark != dark;
}

/// Four equal-length, pixel-aligned legs. Walking bends each leg sideways
/// instead of shortening either pair; the soles stay aligned to the terrain.
List<List<Rect>> snowClawdLegs(
  int frame, {
  bool still = false,
  int rootShift = 0,
}) {
  final stride = still ? 0 : const [0, 1, 2, 0, -1, -2][frame % 6];
  return [
    for (var i = 0; i < 4; i++)
      [
        Rect.fromLTWH(
          const [28.0, 36.0, 52.0, 60.0][i] - 46 + rootShift,
          -8,
          4,
          4,
        ),
        Rect.fromLTWH(
          const [28.0, 36.0, 52.0, 60.0][i] -
              46 +
              rootShift +
              (i.isEven ? stride : -stride),
          -4,
          4,
          4,
        ),
      ],
  ];
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(
    this.piles,
    this.drag,
    this.radius,
    this.rotation,
    this.snow, {
    required this.cover,
    required this.look,
    required this.pointer,
    required this.bursts,
    required this.falls,
    required this.impacts,
    required this.sweeps,
    required this.elapsed,
    required this.clawd,
    required this.clawdFrames,
    required this.digFrames,
    required this.reducedMotion,
    required this.dark,
  }) : super(repaint: Listenable.merge([snow, pointer]));
  final List<_SnowPile> piles;
  final Offset? drag;
  final double radius, rotation;
  final Animation<double> snow;
  final SnowCover cover;
  final Offset? Function() look;
  final ValueNotifier<Offset?>? pointer;
  final List<_SnowBurst> bursts;
  final List<_SnowFall> falls;
  final List<_SnowImpact> impacts;
  final List<_SnowSweep> sweeps;
  final int Function() elapsed;
  final _SnowClawdJob? Function() clawd;
  final List<ui.Image> clawdFrames, digFrames;
  final bool reducedMotion, dark;

  // A single snow material for loose balls, snowmen and accumulated powder.
  // Shape can change the lighting, never the base hue.
  static const _snowLight = Color(0xfffefefe);
  static const _snowWhite = Color(0xfff7f8f9);
  static const _snowShade = Color(0xffdfe5eb);
  static const _snowGrainShade = Color(0xffa9b8c7);
  static const _snowGrainLight = Color(0xffffffff);

  static final _grainCache = <(int, int), (List<Offset>, List<Offset>)>{};
  static (List<Offset>, List<Offset>) _grainPattern(Size size) {
    final key = (size.width.round(), size.height.round());
    return _grainCache.putIfAbsent(key, () {
      if (_grainCache.length >= 5) _grainCache.remove(_grainCache.keys.first);
      final ground = size.height - 3;
      final lightGrain = <Offset>[], blueGrain = <Offset>[];
      for (double x = 1; x < size.width; x += 2.05) {
        for (double y = math.max(0.0, ground - 100);
            y < size.height + 30;
            y += 2.1) {
          final hash =
              (math.sin(x * 12.9898 + y * 78.233) * 43758.5453).abs() % 1;
          if (hash < .15) continue;
          final point = Offset(x + hash * 1.45, y + (hash * 17 % 1) * 1.6);
          (hash < .71 ? blueGrain : lightGrain).add(point);
        }
      }
      return (blueGrain, lightGrain);
    });
  }

  // Almost spherical snowballs with just a hint of natural powder along
  // the outline. Keep the fine surface grain independent of the silhouette.
  Path _outline(Offset p, double r, double angle, {double flatten = 1}) {
    final pts = <Offset>[];
    for (var i = 0; i < 32; i++) {
      final a = i / 32 * math.pi * 2;
      final rr = r *
          (1 +
              .021 * math.sin(3 * a + angle + .6) +
              .010 * math.sin(5 * a - angle * .8) +
              .005 * math.cos(9 * a + angle * .5));
      pts.add(p + Offset(math.cos(a) * rr, math.sin(a) * rr * flatten));
    }
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    // Periodic Catmull-Rom spline, no straight polygon edges.
    for (var i = 0; i < pts.length; i++) {
      final q0 = pts[(i - 1 + pts.length) % pts.length];
      final q1 = pts[i];
      final q2 = pts[(i + 1) % pts.length];
      final q3 = pts[(i + 2) % pts.length];
      final c1 = q1 + (q2 - q0) / 6;
      final c2 = q2 - (q3 - q1) / 6;
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, q2.dx, q2.dy);
    }
    return path..close();
  }

  void _ball(
    Canvas c,
    Offset p,
    double r, {
    double angle = 0,
    double flatten = 1,
  }) {
    final path = _outline(p, r, angle, flatten: flatten);
    final rect = Rect.fromCircle(center: p, radius: r * 1.1);
    if (!dark) {
      c.drawPath(
        path.shift(const Offset(.15, .8)),
        Paint()
          ..color = const Color(0x38808b96)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.35),
      );
    }
    c.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.30, -.52),
          radius: 1.19,
          colors: const [_snowLight, _snowWhite, _snowShade],
          stops: const [0, .55, 1],
        ).createShader(rect),
    );
    if (!dark) {
      c.drawPath(
        path,
        Paint()
          ..color = const Color(0x76adb9c3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .46,
      );
    }
    c.save();
    c.clipPath(path);
    // Stable snow dust rotates with the ball; not speckles painted on the face.
    // Very fine, neutral-white powder, rather than visible dark freckles.
    final dustShadow = Paint()
      ..color = const Color(0xffc8d0d5).withValues(alpha: .25);
    final dustLight = Paint()..color = _snowGrainLight.withValues(alpha: .72);
    for (var i = 0; i < (r * r * .92).round(); i++) {
      final a = i * 2.399963 + angle;
      final sample = (math.sin((i + 1) * 12.9898) * 43758.5453).abs() % 1;
      final d = r * math.sqrt(sample);
      final q = p + Offset(math.cos(a), math.sin(a)) * d;
      c.drawCircle(q, .17 + (i % 4) * .045, i.isEven ? dustShadow : dustLight);
    }
    c.restore();
  }

  double terrainFootY(Size size, double x) =>
      _snowTerrainY(cover, piles, x, size.width, size.height - 3) - .7;

  // The original runway's coral pixel-art body, eyes and four walking legs.
  // Keep the sprite's feet on the real snow surface and mirror with travel.
  void _paintClawd(Canvas c, Size size, _SnowClawdJob job) {
    if (clawdFrames.isEmpty) return;
    final x = job.remote
        ? job.x
        : job.x.clamp(16.0, math.max(16.0, size.width - 16)).toDouble();
    final ground = size.height - 3;
    final feet = job.remote
        ? terrainFootY(size, x)
        : ground -
            math.max(
              0,
              cover.visibleDepthAt(x, size.width) * _bankScale(x) - 1.8,
            );
    final before = _snowTerrainY(cover, piles, x - 10, size.width, ground);
    final after = _snowTerrainY(cover, piles, x + 10, size.width, ground);
    final pitch = job.remote
        ? math.atan2(after - before, 20).clamp(-.42, .42).toDouble()
        : 0.0;
    final shovelling = (job.digTarget != null || job.kind == '搞破坏') &&
        job.rolling &&
        !job.finished &&
        digFrames.isNotEmpty;
    final frames = shovelling ? digFrames : clawdFrames;
    final still = (job.finished && job.exitX == null) || reducedMotion;
    final index = still
        ? 0
        : (job.time / (job.remote ? .115 : .084)).floor() % frames.length;
    final frame = frames[index];
    final fade = job.finished && !job.remote
        ? (job.linger - job.finishTime).clamp(0.0, .35) / .35
        : 1.0;
    const scale = 60.0 / 92.0;
    c.save();
    if (job.remote)
      c.clipRect(Rect.fromLTRB(0, -220, size.width, size.height + 52));
    c.translate(x, feet.toDouble());
    c.rotate(pitch);
    c.scale(job.facing * scale, scale);
    final spritePaint = Paint()
      ..filterQuality = FilterQuality.none
      ..isAntiAlias = false
      ..color = Colors.white.withValues(alpha: fade);
    if (shovelling) {
      // Preserve the original broom, mouth, eyes and shell. Mask only the
      // old uneven feet, then use equal legs at their original pivots.
      final mask = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(const Rect.fromLTRB(-46, -84, 46, 8))
        ..addRect(const Rect.fromLTRB(-20, -8, 23, 8));
      c.save();
      c.clipPath(mask, doAntiAlias: false);
      c.drawImage(frame, const Offset(-46, -84), spritePaint);
      c.restore();
    } else {
      // The source gait alternates 3- and 8-pixel legs. Crop them at the
      // shell, retain every original body pixel, and draw a true four-leg gait.
      final bottom = index % 3 == 0 ? 76.0 : 74.0;
      c.drawImageRect(
        frame,
        Rect.fromLTWH(0, 0, 92, bottom),
        Rect.fromLTWH(-46, -8 - bottom, 92, bottom),
        spritePaint,
      );
    }
    final rootShift =
        shovelling ? const [0, 0, 1, 1, 2, 2, 3, 3, 3, 2, 2, 1][index % 12] : 0;
    final legs = snowClawdLegs(
      index,
      still: still || shovelling,
      rootShift: rootShift,
    );
    final legPaint = Paint()
      ..isAntiAlias = false
      ..color = const Color(0xffde886d).withValues(alpha: fade);
    for (final leg in legs) {
      for (final segment in leg) c.drawRect(segment, legPaint);
    }
    c.restore();
  }

  void _face(Canvas c, Offset p, double r, _SnowPile pile, Offset? gaze) {
    final d = gaze == null ? Offset(32, -4) : gaze - p;
    final yaw = (d.dx / 86).clamp(-.94, .94).toDouble();
    final pitch = (d.dy / 135).clamp(-.52, .40).toDouble();
    final ease = reducedMotion ? 1.0 : .23;
    pile.tiltX += (yaw - pile.tiltX) * ease;
    pile.tiltY += (pitch - pile.tiltY) * ease;
    final xx = pile.tiltX;
    final yy = pile.tiltY;
    // Project the face onto the visible hemisphere, including far-eye foreshortening.
    final face = p + Offset(math.sin(xx) * r * .65, math.sin(yy) * r * .47);
    final perspective = math.cos(xx * .65);
    final coal = Paint()..color = const Color(0xff383534);
    for (final side in [-1, 1]) {
      final far = (xx * side < 0);
      final q = face +
          Offset(side * r * .30 * perspective, -r * .16 + side * xx * r * .024);
      final eye = r * .105 * (far ? 1 - .24 * xx.abs() : 1);
      c.drawOval(
        Rect.fromCenter(
          center: q,
          width: math.max(1.75, eye * 2),
          height: math.max(1.9, eye * 2.18),
        ),
        coal,
      );
    }
    // The visible carrot smoothly swings with the gaze; no abrupt left/right flip.
    final noseBase = face + Offset(0, r * .11);
    final tip = noseBase +
        Offset(r * .91 * math.sin(xx + .31), r * .038 + r * .16 * yy);
    final nose = Path()
      ..moveTo(noseBase.dx - r * .16, noseBase.dy - r * .10)
      ..quadraticBezierTo(tip.dx, tip.dy - r * .11, tip.dx + r * .035, tip.dy)
      ..quadraticBezierTo(
        tip.dx,
        tip.dy + r * .12,
        noseBase.dx - r * .12,
        noseBase.dy + r * .13,
      )
      ..close();
    c.drawPath(nose, Paint()..color = const Color(0xffd8895b));
    c.drawLine(
      noseBase + Offset(-r * .08, -r * .055),
      tip,
      Paint()
        ..color = const Color(0xffe69d70)
        ..strokeWidth = .65
        ..strokeCap = StrokeCap.round,
    );
  }

  void _arms(Canvas c, Offset p, double r) {
    final twig = Paint()
      ..color = const Color(0xff514742)
      ..strokeWidth = math.max(1.05, r * .080)
      ..strokeCap = StrokeCap.round;
    final fork = Paint()
      ..color = twig.color
      ..strokeWidth = math.max(.8, r * .063)
      ..strokeCap = StrokeCap.round;
    for (final side in [-1, 1]) {
      // A little more exposed branch past the snowy body, with a slender
      // upward fork rather than two short stubs at the edge of the ball.
      final root = p + Offset(side * r * .70, r * .035);
      final elbow = p + Offset(side * r * 1.27, -r * .19);
      final tip = p + Offset(side * r * 1.62, -r * .49);
      c.drawLine(root, elbow, twig);
      c.drawLine(elbow, tip, fork);
      c.drawLine(elbow, p + Offset(side * r * 1.29, -r * .56), fork);
    }
  }

  void _scarf(Canvas c, Offset head, double hr, Offset middle, double mr) {
    const rust = Color(0xffc9434e);
    const shade = Color(0xffa92d3c);
    final r = math.min(hr, mr);
    final neck = Offset(head.dx, (head.dy + hr + middle.dy - mr) * .5 + 1);
    // The long red scarf follows the middle ball, behind the curved wrap.
    final tail = Path()
      ..moveTo(neck.dx + r * .20, neck.dy + r * .13)
      ..quadraticBezierTo(
        neck.dx + r * .49,
        neck.dy + r * .15,
        neck.dx + r * .66,
        neck.dy + r * .37,
      )
      ..quadraticBezierTo(
        neck.dx + r * .70,
        neck.dy + r * .94,
        neck.dx + r * .59,
        neck.dy + r * 1.42,
      )
      ..quadraticBezierTo(
        neck.dx + r * .35,
        neck.dy + r * 1.55,
        neck.dx + r * .13,
        neck.dy + r * 1.37,
      )
      ..quadraticBezierTo(
        neck.dx + r * .03,
        neck.dy + r * .82,
        neck.dx + r * .20,
        neck.dy + r * .13,
      )
      ..close();
    c.drawPath(
      tail.shift(const Offset(.6, .7)),
      Paint()..color = const Color(0x33752b38),
    );
    c.drawPath(tail, Paint()..color = rust);
    final fold = Path()
      ..moveTo(neck.dx + r * .44, neck.dy + r * .34)
      ..quadraticBezierTo(
        neck.dx + r * .47,
        neck.dy + r * .90,
        neck.dx + r * .39,
        neck.dy + r * 1.37,
      );
    c.drawPath(
      fold,
      Paint()
        ..color = shade.withValues(alpha: .55)
        ..strokeWidth = math.max(.6, r * .055)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
    final span = math.min(hr * .94, mr * 1.02);
    final band = Path()
      ..moveTo(neck.dx - span, neck.dy - r * .23)
      ..quadraticBezierTo(
        neck.dx,
        neck.dy + r * .07,
        neck.dx + span,
        neck.dy - r * .22,
      )
      ..quadraticBezierTo(
        neck.dx + span + r * .10,
        neck.dy + r * .05,
        neck.dx + span - r * .06,
        neck.dy + r * .22,
      )
      ..quadraticBezierTo(
        neck.dx,
        neck.dy + r * .47,
        neck.dx - span + r * .07,
        neck.dy + r * .22,
      )
      ..quadraticBezierTo(
        neck.dx - span - r * .12,
        neck.dy + .04,
        neck.dx - span,
        neck.dy - r * .23,
      )
      ..close();
    c.drawPath(band, Paint()..color = rust);
    final seam = Path()
      ..moveTo(neck.dx - span + r * .08, neck.dy + r * .18)
      ..quadraticBezierTo(
        neck.dx,
        neck.dy + r * .38,
        neck.dx + span - r * .08,
        neck.dy + r * .18,
      );
    c.drawPath(
      seam,
      Paint()
        ..color = shade
        ..strokeWidth = math.max(.54, r * .044)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final ground = size.height - 3;
    final ridge = <Offset>[];
    final samples = (size.width / 3).ceil();
    final cornerRadius = math.min(25.0, size.width / 4);
    double cornerDrop(double x) => _snowCornerDrop(x, size.width);
    for (var i = 0; i <= samples; i++) {
      final xx = size.width * i / samples;
      ridge.add(
        Offset(xx, _snowTerrainY(cover, piles, xx, size.width, ground)),
      );
    }
    final path = Path()..moveTo(ridge.first.dx, ridge.first.dy);
    for (var i = 1; i < ridge.length; i++) {
      final prev = ridge[i - 1], point = ridge[i];
      final mid = (prev + point) / 2;
      path.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
    }
    path.quadraticBezierTo(
      size.width,
      ridge.last.dy,
      size.width,
      ridge.last.dy,
    );
    final edgePath = Path.from(path);
    // The lower contour hugs the quarter-circle of the actual composer.
    // Curve down at the outer 25 pixels; neither end floats on a straight bar.
    final round = math.min(3.5, size.width * .03);
    path.quadraticBezierTo(
      size.width + 1,
      size.height + cornerRadius,
      size.width - round,
      size.height + cornerDrop(size.width - round),
    );
    for (var i = samples - 1; i >= 1; i--) {
      final x = size.width * i / samples;
      if (x > size.width - round || x < round) continue;
      final prevX = size.width * (i + 1) / samples;
      final midX = (x + prevX) / 2;
      path.quadraticBezierTo(
        midX,
        size.height + cornerDrop(midX),
        x,
        size.height + cornerDrop(x),
      );
    }
    path
      ..lineTo(round, size.height + cornerDrop(round))
      ..quadraticBezierTo(-1, size.height + cornerRadius, 0, ridge.first.dy)
      ..close();
    final gaze = look();
    for (final pile in piles) {
      final minX =
          pile.radii.length == 1 ? pile.radii.first * .42 : pile.widest + 3;
      final x = pile.x.clamp(minX, math.max(minX, size.width - minX));
      final bankHeight = cover.visibleDepthAt(x.toDouble(), size.width) *
          _bankScale(x.toDouble());
      final currentSupport = bankHeight <= 9
          ? 0.0
          : math.min(
              bankHeight - 3,
              math.max(0.0, ground - 2 * pile.radii.first - 3),
            );
      var bottom = ground - math.min(pile.support, currentSupport) + 1.2;
      final centers = <Offset>[];
      final t = reducedMotion || pile.landingFrom == null
          ? 1.0
          : ((elapsed() - pile.landedAt) / pile.landingDuration).clamp(
              0.0,
              1.0,
            );
      final settled = t >= 1;
      for (var i = 0; i < pile.radii.length; i++) {
        final r = pile.radii[i];
        var p = Offset(x.toDouble(), bottom - r);
        if (i == pile.radii.length - 1 && !settled) {
          final from = pile.landingFrom!;
          final q = Curves.easeInOutSine.transform(t);
          if (pile.radii.length > 1) {
            // A short upward arc from the edge of the first snowball, then a soft landing.
            final control = Offset((from.dx + p.dx) * .5, p.dy - r * .92);
            p = from * ((1 - q) * (1 - q)) +
                control * (2 * q * (1 - q)) +
                p * (q * q);
          } else {
            p = Offset.lerp(from, p, Curves.easeOutCubic.transform(t))!;
          }
        }
        centers.add(p);
        bottom -= r * 2 - 3;
      }
      // Double snowmen have a face only. The top face migrates on landing
      // of the third ball; the orange scarf follows just afterwards.
      final visibleHead =
          settled ? pile.radii.length - 1 : pile.radii.length - 2;
      if (visibleHead >= 1) {
        final j = visibleHead - 1;
        _arms(canvas, centers[j], pile.radii[j]);
      }
      for (var i = 0; i < pile.radii.length; i++) {
        _ball(
          canvas,
          centers[i],
          i == pile.radii.length - 1 &&
                  !settled &&
                  pile.landingRadiusFrom != null
              ? ui.lerpDouble(
                  pile.landingRadiusFrom!,
                  pile.radii[i],
                  Curves.easeInOutSine.transform(t),
                )!
              : pile.radii[i],
          angle: i * .73 + pile.x * .005 + pile.rollAngle,
          flatten: i == 0 ? .99 : 1.0,
        );
      }
      if (visibleHead >= 1) {
        final j = visibleHead;
        if (j == 2 &&
            settled &&
            (reducedMotion ||
                elapsed() - pile.landedAt >= pile.landingDuration + 105)) {
          _scarf(
            canvas,
            centers[j],
            pile.radii[j],
            centers[j - 1],
            pile.radii[j - 1],
          );
        }
        _face(canvas, centers[j], pile.radii[j], pile, gaze);
      }
      if (pile.name case final name? when settled && centers.isNotEmpty) {
        final head = centers.last;
        final top = head.dy - pile.radii.last;
        if (top <
            _snowTerrainY(cover, piles, head.dx, size.width, ground) - 6) {
          final label = TextPainter(
            text: TextSpan(
              text: name,
              style: TextStyle(
                fontSize: 11,
                fontFamily: 'serif',
                color: dark ? const Color(0xffe8d8cf) : const Color(0xff655569),
                fontWeight: FontWeight.w500,
              ),
            ),
            textDirection: TextDirection.ltr,
            maxLines: 1,
            ellipsis: '…',
          )..layout(maxWidth: 100);
          label.paint(
            canvas,
            Offset(
              (head.dx - label.width / 2).clamp(
                0.0,
                math.max(0, size.width - label.width),
              ),
              top - label.height - 4,
            ),
          );
          label.dispose();
        }
      }
    }
    if (!dark) {
      canvas.drawPath(
        path.shift(const Offset(0, .7)),
        Paint()
          ..color = const Color(0x2397a9bc)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.05),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_snowLight, _snowWhite, _snowLight],
          stops: [0, .72, 1],
        ).createShader(Rect.fromLTWH(0, ground - 95, size.width, 98)),
    );

    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0x00ffffff),
            Color(0x159fb2c4),
            Color(0x00ffffff),
            Color(0x179fb2c4),
            Color(0x00ffffff),
            Color(0x139fb2c4),
          ],
          stops: [0, .21, .40, .63, .80, 1],
        ).createShader(Rect.fromLTWH(0, ground - 95, size.width, 98)),
    );
    // Reuse the same spatial grain points while the bank grows and shrinks.
    final (blueGrain, lightGrain) = _grainPattern(size);
    canvas.save();
    canvas.clipPath(path);
    canvas.drawPoints(
      ui.PointMode.points,
      blueGrain,
      Paint()
        ..color = _snowGrainShade.withValues(alpha: dark ? .38 : .47)
        ..strokeWidth = .8
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPoints(
      ui.PointMode.points,
      lightGrain,
      Paint()
        ..color = _snowGrainLight.withValues(alpha: .89)
        ..strokeWidth = .95
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();

    // Against white paper, a featherweight top edge is enough to make depth
    // readable without giving the drift a cartoon outline.
    if (!dark) {
      canvas.drawPath(
        edgePath,
        Paint()
          ..color = const Color(0x489ab0c8)
          ..strokeWidth = .65
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
    }
    if (clawd() case final job?) {
      _paintClawd(canvas, size, job);
      if (job.carrying && job.carryPos != null && job.ball != null) {
        final pos = job.carryPos!;
        _ball(canvas, pos, job.ball!.radii.first, angle: job.ball!.rollAngle);
      }
    }
    if (drag case final p?) _ball(canvas, p, radius, angle: rotation);
    if (!reducedMotion) {
      for (final sweep in sweeps) {
        final t = ((elapsed() - sweep.start) / 300).clamp(0.0, 1.0);
        if (t >= 1) continue;
        for (var n = 0; n < 9; n++) {
          final seed =
              (math.sin(sweep.at.dx * 1.714 + sweep.start * .027 + n * 7.135) *
                          43758.5453)
                      .abs() %
                  1;
          final seed2 = (seed * 37.762) % 1;
          final p = sweep.at +
              Offset(
                sweep.direction * (4 + 22 * seed) * t + (seed2 - .5) * 7,
                -(5 + seed2 * 14) * math.sin(t * math.pi) + t * 2 - seed * 3,
              );
          final grain = (1 - t * .5) * (.8 + seed * 1.35);
          canvas.drawOval(
            Rect.fromCenter(
              center: p,
              width: grain * 2,
              height: grain * (.9 + seed2),
            ),
            Paint()
              ..color =
                  (dark ? const Color(0xffe5f0ff) : const Color(0xffa0bad7))
                      .withValues(alpha: (1 - t) * (.48 + seed2 * .36)),
          );
        }
      }
      for (final impact in impacts) {
        final t = ((elapsed() - impact.start) / impact.duration).clamp(
          0.0,
          1.0,
        );
        if (!impact.deposited && t < 1) {
          final pos = impact.arcHeight > 0
              ? Offset.lerp(impact.from, impact.end, t)! +
                  Offset(0, -impact.arcHeight * math.sin(math.pi * t))
              : Offset.lerp(impact.from, impact.end, t * t)!;
          _ball(canvas, pos, impact.radius, angle: impact.rotation + t * .4);
        }
      }
      for (final fall in falls) {
        final t = ((elapsed() - fall.start) / 540).clamp(0.0, 1.0);
        if (t >= 1) continue;
        final p = fall.origin +
            Offset(
              fall.side * fall.radius * (.15 * t + .37 * t * t),
              fall.radius * (.55 * t + 2.85 * t * t),
            );
        _ball(canvas, p, fall.radius, angle: fall.rotation + fall.side * 3 * t);
      }
      for (final b in bursts) {
        // A readable short puff of ice-blue chips and fine snow, not a white
        // circle shrinking into the background. Pale blue was observed on the
        // reference's snow edge; the exact burst timing is our own tuning.
        final t = ((elapsed() - b.start) / 790).clamp(0.0, 1.0);
        if (t >= 1) continue;
        final fade = (t <= .40 ? 1.0 : (1 - t) / .60).clamp(0.0, 1.0);
        var bottom = b.center.dy;
        for (var j = 0; j < b.radii.length; j++) {
          final r = b.radii[j];
          final center = Offset(b.center.dx, bottom - r);
          final pieces = (18 + r * .85).round().clamp(24, 40);
          for (var i = 0; i < pieces; i++) {
            final a = (i + j * 7) * 2.39996;
            final velocity = 26 + (i % 7) * 5.5 + r * .70;
            final direction = Offset(math.cos(a), math.sin(a));
            final origin = center + direction * r * (.20 + (i % 4) * .16);
            final travel = velocity *
                (1 - math.exp(-2.6 * t)) /
                2 *
                (i % 5 == 0 ? .27 : 1.0);
            final p = origin + direction * travel + Offset(0, 65 * t * t);
            final grain = (1.15 + (i % 5) * .47 + r * .022) * (1 - .32 * t);
            final blue =
                dark ? const Color(0xffd5e8ff) : const Color(0xff91afd1);
            final pale =
                dark ? const Color(0xfff8fcff) : const Color(0xffc3d6eb);
            final tint = i % 3 == 0 ? pale : blue;
            // Irregular flecks: tiny chips with varied aspect ratio and angle.
            final angle = a + t * (i.isEven ? 2.4 : -2.2);
            canvas.save();
            canvas.translate(p.dx, p.dy);
            canvas.rotate(angle);
            if (i % 4 == 0) {
              final path = Path()
                ..moveTo(-grain, grain * .1)
                ..lineTo(-grain * .22, -grain * .82)
                ..lineTo(grain * .86, -grain * .35)
                ..lineTo(grain * .60, grain * .72)
                ..lineTo(-grain * .25, grain * .87)
                ..close();
              canvas.drawPath(
                path,
                Paint()..color = tint.withValues(alpha: fade * .95),
              );
            } else {
              canvas.drawOval(
                Rect.fromCenter(
                  center: Offset.zero,
                  width: grain * 2.0,
                  height: grain * (1.35 + i % 3 * .18),
                ),
                Paint()..color = tint.withValues(alpha: fade * .93),
              );
            }
            canvas.restore();
          }
          bottom -= 2 * r - 3;
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) => true;
}
