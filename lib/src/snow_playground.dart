import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';

/// A seasonal, local-only canvas. It owns no chat input or network state.
class SnowPlayground extends StatefulWidget {
  const SnowPlayground({
    super.key,
    required this.onClose,
    this.pointer,
    this.dark,
    this.scene,
    this.overlay = false,
  });
  final bool overlay;
  final SnowConversationScene? scene;
  final ValueNotifier<Offset?>? pointer;
  final bool? dark;
  final VoidCallback onClose;

  @override
  State<SnowPlayground> createState() => _SnowPlaygroundState();
}

class _SnowPile {
  _SnowPile(this.x, this.radii, {this.support = 0});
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
  Offset? landingFrom;
  double? landingRadiusFrom;
  int get widestIndex => radii.indexOf(radii.reduce(math.max));
  double get widest => radii[widestIndex];
}

/// Local snow depth: rolling removes snow only from the swept track;
/// falling flakes slowly replenish it.
double _bankScale(double x) =>
    5.9 +
    math.sin(x * .017 + .7) * .95 +
    math.sin(x * .043 + 2) * .55 +
    math.sin(x * .103) * .22;

class SnowCover {
  // Prevent a snow bank from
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

  void reset() => _depth.fillRange(0, _depth.length, 1);
}

/// In-memory, per-chat scene. It is independent of messages and is never
/// uploaded or persisted to the chat server.
class SnowConversationScene {
  bool open = false;
  final SnowCover _cover = SnowCover();
  final List<_SnowPile> _piles = [];
  double _width = 0;
  DateTime? _pausedAt;

  void close() {
    open = false;
    _cover.reset();
    _piles.clear();
    _width = 0;
    _pausedAt = null;
  }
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

  void _touchBegin(PointerDownEvent event) {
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

  // A clearly larger ball gently placed over a small,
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
  // anchored; destructive collision thresholds of the reference are approximate.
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
    if (widget.scene case final scene? when scene.open) {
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
  });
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
      final rr =
          r *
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
    for (final side in [-1, 1]) {
      final elbow = p + Offset(side * r * 1.13, -r * .17);
      c.drawLine(p + Offset(side * r * .70, -r * .01), elbow, twig);
      c.drawLine(elbow, elbow + Offset(side * r * .23, -r * .20), twig);
      c.drawLine(elbow, elbow + Offset(side * r * .02, -r * .24), twig);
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
    double cornerDrop(double x) {
      final distance = math.min(x, size.width - x).clamp(0.0, cornerRadius);
      final dx = cornerRadius - distance;
      return cornerRadius -
          math.sqrt(math.max(0.0, cornerRadius * cornerRadius - dx * dx));
    }

    for (var i = 0; i <= samples; i++) {
      // Sample both actual endpoints. The old three-pixel stepping could stop
      // before the right edge and leave a visibly chopped-off vertical seam.
      final xx = size.width * i / samples;
      double mound = 0;
      for (final p in piles) {
        final d = (xx - p.x).abs() / math.max(10, p.radii.first * 1.8);
        if (d < 1) mound = math.max(mound, (1 - d * d) * p.radii.first * .24);
      }
      final depth = cover.visibleDepthAt(xx, size.width);
      // Rounded, uneven drifts accumulated on top of the input border; depleted
      // patches are very thin and grow gradually as the scene snows.
      final bank = depth * _bankScale(xx) + mound * .7;
      final capWidth = (14.0 + bank * .35).clamp(14.0, 34.0);
      final u = (math.min(xx, size.width - xx) / capWidth).clamp(0.0, 1.0);
      // A soft, domed snowcap rather than the old straight triangular taper.
      // Vertical tangent at the tip and horizontal tangent at the shoulder.
      final edge = math.sqrt(1 - math.pow(1 - u, 2));
      final tip = math.min(2.5, bank * .18);
      ridge.add(
        Offset(xx, ground + .8 + cornerDrop(xx) - tip - (bank - tip) * edge),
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
          : ((elapsed() - pile.landedAt) / _SnowPile.settleMs).clamp(0.0, 1.0);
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
                elapsed() - pile.landedAt >= _SnowPile.settleMs + 105)) {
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
          final pos = Offset.lerp(impact.from, impact.end, t * t)!;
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
