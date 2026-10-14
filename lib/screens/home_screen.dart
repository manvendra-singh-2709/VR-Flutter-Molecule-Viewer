import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/common.dart';

// home.css palette (slightly different from the other pages).
const Color _homeBorder = Color(0xFF202832);
const Color _homeText = Color(0xFFF2F5F7);
const Color _homeMutedText = Color(0xFF7F8995);

/// home.html.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final double viewportWidth = MediaQuery.sizeOf(context).width;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          color: AppColors.homeBackground,
          gradient: RadialGradient(
            center: Alignment(0, -0.2),
            radius: 0.7,
            colors: <Color>[Color(0x0900E5FF), Color(0x0000E5FF)],
            stops: <double>[0, 0.5],
          ),
        ),
        child: Column(
          children: <Widget>[
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 40),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text.rich(
                        TextSpan(
                          children: <InlineSpan>[
                            const TextSpan(text: 'Welcome to '),
                            TextSpan(
                              text: 'Molecular Viewer',
                              style: TextStyle(
                                color: AppColors.homeAccent,
                                shadows: glowShadows(AppColors.homeAccent, <(double, double)>[
                                  (12, 0.2),
                                  (30, 0.08),
                                ]),
                              ),
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                        // CSS clamp(42px, 5vw, 68px).
                        style: outfitText(
                          (viewportWidth * 0.05).clamp(42, 68).toDouble(),
                          800,
                          _homeText,
                          letterSpacing: -2,
                        ),
                      ),
                      const SizedBox(height: 13),
                      Text(
                        'Synthesize, organize and translate abstract node formats.',
                        textAlign: TextAlign.center,
                        style: geistText(14, _homeMutedText, letterSpacing: 0.2),
                      ),
                      const SizedBox(height: 48),
                      SizedBox(
                        width: (viewportWidth - 40).clamp(0, 650).toDouble(),
                        child: Column(
                          children: <Widget>[
                            _GlowButton(
                              icon: '⇧',
                              label: 'Upload a Structure',
                              description: 'Upload a file containing atomic information and coordinates',
                              onTap: () => Navigator.pushNamed(context, '/upload'),
                            ),
                            const SizedBox(height: 12),
                            _GlowButton(
                              icon: '⌕',
                              label: 'Browse Structures',
                              description: 'Access a range of pre-existing structures',
                              onTap: () => Navigator.pushNamed(context, '/browse'),
                            ),
                            const SizedBox(height: 12),
                            _GlowButton(
                              icon: '✦',
                              label: 'Create Structure',
                              description: 'Create a structure of your own from the 3D canvas',
                              onTap: () => Navigator.pushNamed(context, '/create'),
                            ),
                            const SizedBox(height: 12),
                            _GlowButton(
                              icon: '✎',
                              label: 'Describe a Structure',
                              description: 'Type or speak a molecule and get its 3D structure',
                              onTap: () => Navigator.pushNamed(context, '/describe'),
                            ),
                          ],
                        ),
                      ),
                    ],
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

/// `.glow-btn` on the home page.
class _GlowButton extends StatelessWidget {
  const _GlowButton({
    required this.icon,
    required this.label,
    required this.description,
    required this.onTap,
  });

  final String icon;
  final String label;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      onTap: onTap,
      builder: (BuildContext context, bool isHovered) => AnimatedContainer(
        duration: hoverTransitionDuration,
        transform: Matrix4.translationValues(0, isHovered ? -2 : 0, 0),
        constraints: const BoxConstraints(minHeight: 82),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        decoration: BoxDecoration(
          color: isHovered ? const Color(0xFF0C1016) : const Color(0xBF0C1016),
          border: Border.all(color: isHovered ? const Color(0xFF35404D) : _homeBorder),
          borderRadius: BorderRadius.circular(6),
          boxShadow: isHovered
              ? <BoxShadow>[BoxShadow(color: AppColors.homeAccent.withValues(alpha: 0.06), blurRadius: 22)]
              : null,
        ),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 45,
              child: Center(
                child: Text(
                  icon,
                  style: TextStyle(
                    fontSize: 23,
                    color: AppColors.homeAccent.withValues(alpha: 0.9),
                    shadows: glowShadows(AppColors.homeAccent, <(double, double)>[(10, 0.18)]),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 15),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(label, style: outfitText(15, 600, _homeText)),
                  const SizedBox(height: 5),
                  Text(description, style: geistText(11, _homeMutedText)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
