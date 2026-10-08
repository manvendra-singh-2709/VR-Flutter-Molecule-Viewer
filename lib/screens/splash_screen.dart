import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart' show Scene;

import '../theme.dart';

// Splash palette: white page, Flutter / Dart blues from the logos.
const Color _splashBackground = Colors.white;
const Color _headlineText = Color(0xFF0B1B33);
const Color _captionText = Color(0xFF64748B);
const Color _cardBorder = Color(0xFFE3EAF3);
const Color _flutterBlue = Color(0xFF02569B);
const Color _skyBlue = Color(0xFF54C5F8);
const Color _dartTeal = Color(0xFF01C3B0);

/// One "made with / powered by / backed by" credit on the splash.
class _TechnologyCredit {
  const _TechnologyCredit({required this.assetPath, required this.lead, required this.name, this.trailing});

  final String assetPath;
  final String lead;
  final String name;
  final String? trailing;
}

const List<_TechnologyCredit> _credits = <_TechnologyCredit>[
  _TechnologyCredit(assetPath: 'assets/images/flutter.png', lead: 'Made with', name: 'Flutter'),
  _TechnologyCredit(assetPath: 'assets/images/dart.png', lead: 'Powered by', name: 'Dart'),
  _TechnologyCredit(
    assetPath: 'assets/images/flutter_scene.png',
    lead: 'Backed by',
    name: 'Flutter Scene',
    trailing: 'Game Engine',
  ),
];

/// The opening loading screen: the three technology credits appear one after
/// another while the 3D engine warms up in the background, a progress bar
/// fills, "by Khan Lab" fades in, then the app continues to Home.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  /// Shortest time the splash stays up, so the sequence can play out.
  static const Duration minimumDuration = Duration(milliseconds: 3600);

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _timeline = AnimationController(
    vsync: this,
    duration: SplashScreen.minimumDuration,
  );

  @override
  void initState() {
    super.initState();
    _timeline.forward();
    _loadThenContinue();
  }

  @override
  void dispose() {
    _timeline.dispose();
    super.dispose();
  }

  /// Real work during the splash: load the shader bundle the viewer and the
  /// builder need, so they open without a pause later.
  Future<void> _loadThenContinue() async {
    final Future<void> engineWarmUp = Scene.initializeStaticResources().catchError((Object error) {
      debugPrint('[Splash] 3D engine warm-up failed: $error');
    });
    await Future.wait(<Future<void>>[engineWarmUp, Future<void>.delayed(SplashScreen.minimumDuration)]);
    if (!mounted) return;
    unawaited(Navigator.of(context).pushReplacementNamed('/'));
  }

  /// 0→1 progress of [_timeline] within the window [start, end] (fractions).
  double _phase(double start, double end, {Curve curve = Curves.easeOutCubic}) {
    final double linear = ((_timeline.value - start) / (end - start)).clamp(0.0, 1.0);
    return curve.transform(linear);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _splashBackground,
      body: AnimatedBuilder(
        animation: _timeline,
        builder: (BuildContext context, Widget? child) {
          final double titleIn = _phase(0.0, 0.18);
          final double progress = _phase(0.05, 0.92, curve: Curves.easeInOutCubic);
          final double creditIn = _phase(0.70, 0.90);
          return Stack(
            children: <Widget>[
              const Positioned.fill(child: _SoftBackdrop()),
              Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _FadeSlide(
                        amount: titleIn,
                        child: Column(
                          children: <Widget>[
                            Text(
                              'Molecular Viewer',
                              style: outfitText(44, 800, _headlineText, letterSpacing: -1.2),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Explore molecular structures in your room',
                              style: geistText(14, _captionText, letterSpacing: 0.2),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 44),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 22,
                        runSpacing: 22,
                        children: <Widget>[
                          for (int creditIndex = 0; creditIndex < _credits.length; creditIndex++)
                            _FadeSlide(
                              amount: _phase(0.12 + creditIndex * 0.16, 0.40 + creditIndex * 0.16),
                              child: _CreditCard(
                                credit: _credits[creditIndex],
                                // A gentle float once the card has landed.
                                bob: math.sin((_timeline.value * 2 + creditIndex * 0.33) * math.pi) * 2,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 48),
                      _ProgressBar(progress: progress),
                      const SizedBox(height: 12),
                      Text(
                        progress < 1 ? 'Loading ${(progress * 100).round()}%' : 'Ready',
                        style: geistText(11, _captionText, letterSpacing: 1.2),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 28,
                child: _FadeSlide(amount: creditIn, child: const _KhanLabCredit()),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Fades in while rising a few pixels; [amount] runs 0→1.
class _FadeSlide extends StatelessWidget {
  const _FadeSlide({required this.amount, required this.child});

  final double amount;
  final Widget child;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: amount,
    child: Transform.translate(offset: Offset(0, (1 - amount) * 18), child: child),
  );
}

class _CreditCard extends StatelessWidget {
  const _CreditCard({required this.credit, required this.bob});

  final _TechnologyCredit credit;
  final double bob;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 220,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _cardBorder),
        boxShadow: <BoxShadow>[
          BoxShadow(color: _flutterBlue.withValues(alpha: 0.08), blurRadius: 30, offset: const Offset(0, 12)),
        ],
      ),
      child: Column(
        children: <Widget>[
          Transform.translate(
            offset: Offset(0, bob),
            child: SizedBox(
              width: 96,
              height: 96,
              child: Image.asset(credit.assetPath, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
            ),
          ),
          const SizedBox(height: 18),
          Text(credit.lead.toUpperCase(), style: geistText(10, _captionText, weight: 600, letterSpacing: 2)),
          const SizedBox(height: 6),
          ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (Rect bounds) =>
                const LinearGradient(colors: <Color>[_flutterBlue, _skyBlue]).createShader(bounds),
            child: Text(credit.name, style: outfitText(22, 800, Colors.white, letterSpacing: -0.3)),
          ),
          if (credit.trailing != null) ...<Widget>[
            const SizedBox(height: 2),
            Text(credit.trailing!, style: outfitText(13, 600, _headlineText)),
          ],
        ],
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 320,
      height: 6,
      decoration: BoxDecoration(color: const Color(0xFFE9EFF6), borderRadius: BorderRadius.circular(999)),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: progress,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: const LinearGradient(colors: <Color>[_flutterBlue, _skyBlue, _dartTeal]),
            boxShadow: <BoxShadow>[BoxShadow(color: _skyBlue.withValues(alpha: 0.45), blurRadius: 10)],
          ),
        ),
      ),
    );
  }
}

class _KhanLabCredit extends StatelessWidget {
  const _KhanLabCredit();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Container(width: 36, height: 1, color: _cardBorder),
        const SizedBox(height: 12),
        Text.rich(
          TextSpan(
            children: <InlineSpan>[
              TextSpan(text: 'by ', style: geistText(13, _captionText)),
              TextSpan(text: 'Khan Lab', style: outfitText(15, 800, _headlineText, letterSpacing: 0.3)),
            ],
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// Two very faint blue glows on the white page, for depth.
class _SoftBackdrop extends StatelessWidget {
  const _SoftBackdrop();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(-0.7, -0.8),
          radius: 1.1,
          colors: <Color>[Color(0x1454C5F8), Color(0x00FFFFFF)],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.8, 0.9),
            radius: 1.0,
            colors: <Color>[Color(0x1201C3B0), Color(0x00FFFFFF)],
          ),
        ),
      ),
    );
  }
}
