import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Rekonstruiert `.turntable-art` und `.player-deck` aus main/static/style.css:
/// - Deck: max. 360px breit, Seitenverhältnis 3:4, zentriert
/// - Platte: 48% Breite bei left 13%, top 52% (nicht so groß wie der Player!)
/// - Tonarm: 52% Breite bei left 43%, top 49%, Drehpunkt 50% 24%
class TurntableDeck extends StatefulWidget {
  const TurntableDeck({
    super.key,
    required this.playerMode,
    required this.playing,
    required this.needleDown,
    required this.onPlaybackRequest,
    this.discEnter = false,
  });

  final bool playerMode;
  final bool playing;
  final bool needleDown;
  final Future<void> Function(bool play) onPlaybackRequest;
  final bool discEnter;

  @override
  State<TurntableDeck> createState() => _TurntableDeckState();
}

class _TurntableDeckState extends State<TurntableDeck>
    with TickerProviderStateMixin {
  late final AnimationController _spinController;
  late final AnimationController _needleController;
  late final AnimationController _enterController;
  late final Animation<double> _enterCurve;

  bool _dragging = false;
  double _dragStartAngle = 0;
  double _dragStartX = 0;
  double _deckWidth = 360;

  static const double _downAngle = 60; // Grad, wie "--needle-angle: 60deg"
  static const Duration _needleDuration = Duration(milliseconds: 850);

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
    _needleController = AnimationController(
      vsync: this,
      duration: _needleDuration,
      value: widget.playerMode && widget.needleDown ? _downAngle / 360 : 0.0,
    );
    _enterController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 720),
      value: 1,
    );
    _enterCurve = CurvedAnimation(
      parent: _enterController,
      curve: Curves.easeOutCubic,
    );
    if (widget.playerMode && widget.playing) {
      _spinController.repeat();
    }
    if (widget.playerMode && widget.discEnter) {
      _enterController.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(TurntableDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playerMode && widget.playing) {
      _spinController.repeat();
    } else {
      _spinController.stop();
    }
    if (widget.playerMode && widget.discEnter && !oldWidget.discEnter) {
      _enterController.forward(from: 0);
    }
    if (!_dragging) {
      final target = widget.playerMode && widget.needleDown ? _downAngle / 360 : 0.0;
      if (_needleController.value != target) {
        _needleController.animateTo(
          target,
          duration: _needleDuration,
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  @override
  void dispose() {
    _spinController.dispose();
    _needleController.dispose();
    _enterController.dispose();
    super.dispose();
  }

  double get _currentAngle => _needleController.value * 360;

  void _animateNeedleTo(double angle) {
    _needleController.animateTo(
      angle / 360,
      duration: _needleDuration,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(360.0, constraints.maxWidth);
        final height = width * 4 / 3; // aspect-ratio: 3/4
        _deckWidth = width;
        return Center(
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: Image.asset(
                    'assets/images/turntable-full.png',
                    fit: BoxFit.contain,
                  ),
                ),
                if (widget.playerMode) ...[
                  _buildRecord(width),
                  _buildTonearm(width, draggable: true),
                ] else
                  _buildTonearm(width, draggable: false),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildRecord(double width) {
    final discWidth = width * 0.48;
    Widget disc = Image.asset(
      'assets/images/record.png',
      width: discWidth,
      fit: BoxFit.contain,
    );
    disc = RotationTransition(
      turns: _spinController,
      child: disc,
    );
    if (widget.discEnter && !_enterController.isCompleted) {
      disc = SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(-1.2, 0),
          end: Offset.zero,
        ).animate(_enterCurve),
        child: FadeTransition(
          opacity: Tween<double>(begin: 0.2, end: 1)
              .animate(_enterCurve),
          child: RotationTransition(
            turns: Tween<double>(begin: -100 / 360, end: 0)
                .animate(_enterCurve),
            child: disc,
          ),
        ),
      );
    }
    return Positioned(
      left: width * 0.13,
      top: width * 4 / 3 * 0.52,
      width: discWidth,
      child: IgnorePointer(child: disc),
    );
  }

  Widget _buildTonearm(double width, {required bool draggable}) {
    final armWidth = width * 0.52;
    final armWidget = RotationTransition(
      alignment: const FractionalOffset(0.5, 0.24),
      turns: _needleController,
      child: Image.asset(
        'assets/images/tonearm.png',
        width: armWidth,
        fit: BoxFit.contain,
      ),
    );

    final positioned = Positioned(
      left: width * 0.43,
      top: width * 4 / 3 * 0.49,
      width: armWidth,
      child: draggable
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: _onDragStart,
              onHorizontalDragUpdate: _onDragUpdate,
              onHorizontalDragEnd: _onDragEnd,
              onHorizontalDragCancel: _onDragCancel,
              child: Semantics(
                slider: true,
                label: 'Nadelsteuerung: nach links ziehen zum Starten, nach rechts zum Stoppen',
                value: '${_currentAngle.round()} Grad',
                child: armWidget,
              ),
            )
          : IgnorePointer(child: armWidget),
    );
    return positioned;
  }

  void _onDragStart(DragStartDetails details) {
    _dragging = true;
    _dragStartX = details.globalPosition.dx;
    _dragStartAngle = _currentAngle;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    final sensitivity = 60 / math.max(100, _deckWidth * 0.42);
    final angle = (_dragStartAngle -
            (details.globalPosition.dx - _dragStartX) * sensitivity)
        .clamp(0.0, _downAngle);
    _needleController.value = angle / 360;
  }

  Future<void> _onDragEnd(DragEndDetails details) async {
    if (!_dragging) return;
    _dragging = false;
    final targetPlaying = _currentAngle >= 30;
    _animateNeedleTo(targetPlaying ? _downAngle : 0);
    if (targetPlaying != widget.needleDown) {
      await widget.onPlaybackRequest(targetPlaying);
    }
  }

  void _onDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _animateNeedleTo(widget.needleDown ? _downAngle : 0);
  }
}
