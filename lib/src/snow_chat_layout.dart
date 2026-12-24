import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'snow_playground.dart';

/// A transparent seasonal overlay anchored above an existing composer.
/// The caller owns all chat data, controller state, and the mode toggle.
class SnowChatLayout extends StatefulWidget {
  const SnowChatLayout({
    super.key,
    required this.enabled,
    required this.historyBuilder,
    required this.composer,
    this.scene,
    this.attachments,
    this.attachmentExtent = 68,
    this.dark,
    this.onClose,
    this.bottomClearance,
    this.preserveOnClose = false,
  });

  final bool enabled;

  /// Build your scrolling message history using this *scrollable* bottom
  /// padding. Never reserve a separate opaque box for the snow.
  final Widget Function(BuildContext context, double bottomClearance)
      historyBuilder;
  final Widget composer;

  /// An optional, normally laid-out preview above the input. It is painted
  /// in front of the snow so its controls remain accessible.
  final Widget? attachments;
  final double attachmentExtent;
  final SnowConversationScene? scene;
  final bool? dark;
  final VoidCallback? onClose;

  /// Override the resting clearance, not the size of the history viewport.
  final double? bottomClearance;

  /// Keep geometry when toggling the overlay off. The host owns persistence.
  final bool preserveOnClose;

  @override
  State<SnowChatLayout> createState() => _SnowChatLayoutState();
}

class _SnowChatLayoutState extends State<SnowChatLayout> {
  final _anchor = LayerLink();
  final _attachmentsAnchor = LayerLink();
  final _pointer = ValueNotifier<Offset?>(null);
  final _localScene = SnowConversationScene();
  SnowConversationScene get _scene => widget.scene ?? _localScene;

  @override
  void initState() {
    super.initState();
    _scene.open = widget.enabled;
  }

  @override
  void didUpdateWidget(covariant SnowChatLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scene != widget.scene) {
      _scene.open = widget.enabled;
    } else if (oldWidget.enabled != widget.enabled) {
      if (widget.enabled) {
        _scene.open = true;
      } else {
        _scene.close(preserve: widget.preserveOnClose);
      }
    }
  }

  @override
  void dispose() {
    _pointer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final dark = widget.dark ?? Theme.of(context).brightness == Brightness.dark;
    final visible = widget.enabled &&
        screen.height - MediaQuery.viewInsetsOf(context).bottom > 240;
    final compact = screen.width < 600;
    final field = math.min(
      compact ? 120.0 : 151.0,
      math.max(92.0, screen.height * .26),
    );
    final clearance = visible
        ? math.max(
            0.0,
            (widget.bottomClearance ?? field + (compact ? 40.0 : 20.0)) -
                (widget.attachments == null ? 0 : widget.attachmentExtent))
        : 0.0;
    return MouseRegion(
      onHover: (event) => _pointer.value = event.position,
      onExit: (_) => _pointer.value = null,
      child: Listener(
        onPointerDown: (event) => _pointer.value = event.position,
        onPointerMove: (event) => _pointer.value = event.position,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (widget.enabled)
              Positioned.fill(child: SnowfallLayer(dark: dark)),
            Column(
              children: [
                Expanded(child: widget.historyBuilder(context, clearance)),
                if (widget.attachments != null)
                  CompositedTransformTarget(
                    link: _attachmentsAnchor,
                    child: SizedBox(height: widget.attachmentExtent),
                  ),
                CompositedTransformTarget(
                  link: _anchor,
                  child: widget.composer,
                ),
              ],
            ),
            if (widget.enabled)
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, constraints) => Align(
                    alignment: Alignment.topLeft,
                    child: CompositedTransformFollower(
                      link: _anchor,
                      showWhenUnlinked: false,
                      targetAnchor: Alignment.topLeft,
                      followerAnchor: Alignment.bottomLeft,
                      child: SizedBox(
                        width: constraints.maxWidth,
                        child: Offstage(
                          offstage: !visible,
                          child: TickerMode(
                            enabled: visible,
                            child: SnowPlayground(
                              key: ObjectKey(_scene),
                              scene: _scene,
                              pointer: _pointer,
                              dark: dark,
                              overlay: true,
                              onClose: widget.onClose ?? () {},
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (widget.attachments != null)
              Positioned.fill(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: CompositedTransformFollower(
                    link: _attachmentsAnchor,
                    showWhenUnlinked: false,
                    child: SizedBox(
                      width: double.infinity,
                      height: widget.attachmentExtent,
                      child: widget.attachments!,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
