import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../widget/ui/kiro_mark.dart';
import '../../../../widget/ui/ui_tokens.dart';
import '../../../utils/app_identity.dart';
import '../controllers/splash_controller.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';

/// The opening screen.
///
/// The native splash that Android shows before Flutter draws is the Kiro mark
/// in the middle of the charcoal background. This screen opens on exactly that
/// picture and never moves the mark: the name fades in under it, then the
/// loading line at the bottom, whose blue run travels for as long as the app
/// is still starting. No glow, no shimmer, no background effects. Colours and
/// type are the app's own, so Home follows without a change of look.
/// Design: docs/design/kiro-stitch/splash/code.html.
class SplashView extends GetView<SplashController> {
  const SplashView({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: KiroTokens.background,
      body: SplashStage(),
    );
  }
}

/// How long the entry takes: the name, then the loading line, arriving around
/// the mark that is already there. The loading run starts when it is over.
const Duration kSplashEntry = Duration(milliseconds: 900);

/// One arrival inside the entry, and its curve (the design's surface-enter).
const int _kArriveMs = 240;
const Curve _kArriveCurve = Cubic(0.2, 0, 0, 1);

/// How far the name travels up as it fades in.
const double _kNameRise = 8;

/// The mark as the native splash draws it on Android 12 and later
/// (tool/make_kiro_assets.py): 88 wide, the middle of its ink in the middle
/// of the screen.
const double _kMarkWidth = 88;
const double _kMarkHeight = _kMarkWidth * 54 / 88;

/// Where the middle of the ink is, down the mark's height. The three shapes
/// run from 16 to 46.5 of the 54-unit view box, so it is below the box's own
/// middle.
const double _kInkCentre = 31.25 / 54;

const double _kNameGap = 16;
const double _kLineThickness = 4;
const double _kLineAboveSafeArea = 32;

/// The loading line never grows past the width it has in the design's 390 dp
/// frame.
const double _kLineMaxWidth = 390 - 2 * kPageGutter;

/// The share of the line the travelling run covers.
const double _kRunShare = 0.4;

class SplashStage extends StatefulWidget {
  const SplashStage({super.key});

  /// The Kiro mark.
  static const Key logoKey = Key('splash-logo');

  /// The track of the loading line at the bottom of the screen.
  static const Key horizonKey = Key('splash-horizon');

  /// The blue run on the loading line.
  static const Key sweepKey = Key('splash-sweep');

  @override
  State<SplashStage> createState() => _SplashStageState();
}

class _SplashStageState extends State<SplashStage>
    with TickerProviderStateMixin {
  late final AnimationController _entry =
      AnimationController(vsync: this, duration: kSplashEntry);
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  /// A short hold on the picture the native splash left, then the name.
  late final Animation<double> _name = _arrival(startMs: 200);

  /// Then the loading line.
  late final Animation<double> _line = _arrival(startMs: 520);

  /// Whether the device asks for no animation. Null until first read.
  bool? _still;

  Animation<double> _arrival({required int startMs}) {
    final total = kSplashEntry.inMilliseconds;
    return CurvedAnimation(
      parent: _entry,
      curve: Interval(
        startMs / total,
        (startMs + _kArriveMs) / total,
        curve: _kArriveCurve,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _entry.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted && _still == false) {
        _sweep.repeat();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still == _still) return;
    _still = still;
    if (still) {
      // Everything is shown at once and no clock runs.
      _sweep.stop();
      _entry.value = 1;
    } else if (_entry.isCompleted) {
      _sweep.repeat();
    } else {
      _entry.forward();
    }
  }

  @override
  void dispose() {
    _entry.dispose();
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final safe = MediaQuery.paddingOf(context);
    final left = kPageGutter + safe.left;
    final right = kPageGutter + safe.right;
    final lineBottom = safe.bottom + _kLineAboveSafeArea;

    return Semantics(
      container: true,
      label: '$kAppName is loading',
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            // The middle of the whole screen, not of what the system bars
            // leave: that is where the native splash drew the mark.
            final markTop = size.height / 2 - _kMarkHeight * _kInkCentre;
            final nameTop = markTop + _kMarkHeight + _kNameGap;
            // The name keeps clear of the loading line; in a window too short
            // for both it is scaled down, and left out when there is no room.
            final nameRoom = math.max(
              0.0,
              size.height - lineBottom - _kLineThickness - _kNameGap - nameTop,
            );

            return Stack(
              children: [
                Positioned(
                  top: markTop,
                  left: (size.width - _kMarkWidth) / 2,
                  child: const KiroMark(
                    key: SplashStage.logoKey,
                    width: _kMarkWidth,
                    semanticLabel: null,
                  ),
                ),
                Positioned(
                  top: nameTop,
                  left: left,
                  right: right,
                  height: nameRoom,
                  child: FadeTransition(
                    opacity: _name,
                    child: AnimatedBuilder(
                      animation: _name,
                      builder: (context, child) => Transform.translate(
                        offset: Offset(0, (1 - _name.value) * _kNameRise),
                        child: child,
                      ),
                      child: const Align(
                        alignment: Alignment.topCenter,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            kAppName,
                            maxLines: 1,
                            style: KiroText.headlineMd,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: left,
                  right: right,
                  bottom: lineBottom,
                  child: FadeTransition(
                    opacity: _line,
                    child: Center(
                      child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(maxWidth: _kLineMaxWidth),
                        child: _LoadingLine(sweep: _sweep, still: still),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The loading line: a hairline track with a short blue run that travels
/// along it for as long as the app is still starting. Blue is the app's
/// colour for progress.
///
/// The run waits off the start of the track until [sweep] runs. When [still]
/// (the device asks for no animation) it rests at the start instead, as the
/// design draws it.
class _LoadingLine extends StatelessWidget {
  const _LoadingLine({required this.sweep, required this.still});

  final Animation<double> sweep;
  final bool still;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(_kLineThickness / 2));
    return SizedBox(
      key: SplashStage.horizonKey,
      width: double.infinity,
      height: _kLineThickness,
      child: ClipRRect(
        borderRadius: radius,
        child: ColoredBox(
          color: KiroTokens.outlineVariant,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final run = width * _kRunShare;
              return AnimatedBuilder(
                animation: sweep,
                builder: (context, child) {
                  final t = Curves.easeInOut.transform(sweep.value);
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Transform.translate(
                      offset: Offset(still ? 0 : (width + run) * t - run, 0),
                      child: child,
                    ),
                  );
                },
                child: SizedBox(
                  key: SplashStage.sweepKey,
                  width: run,
                  height: _kLineThickness,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      color: KiroTokens.primary,
                      borderRadius: radius,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
