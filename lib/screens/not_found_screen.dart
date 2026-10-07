import 'package:flutter/material.dart';

import '../widgets/common.dart';

/// 404.html — deliberately light-themed and Arial, like the original.
class NotFoundScreen extends StatelessWidget {
  const NotFoundScreen({super.key});

  static const List<String> _arialFontStack = <String>['Arial', 'Helvetica', 'sans-serif'];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 650),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Image.asset('assets/images/404.png'),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Page Not Found',
                  style: TextStyle(
                    fontFamilyFallback: _arialFontStack,
                    fontSize: 42,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF222222),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  "Sorry, the page you're looking for doesn't exist.",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamilyFallback: _arialFontStack,
                    fontSize: 18,
                    color: Color(0xFF666666),
                  ),
                ),
                const SizedBox(height: 30),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _NotFoundButton(
                      label: '← Back',
                      backgroundColor: const Color(0xFFE5E5E5),
                      textColor: const Color(0xFF222222),
                      onTap: () => Navigator.maybePop(context),
                    ),
                    const SizedBox(width: 15),
                    _NotFoundButton(
                      label: 'Home',
                      backgroundColor: const Color(0xFF222222),
                      textColor: Colors.white,
                      onTap: () =>
                          Navigator.pushNamedAndRemoveUntil(context, '/', (Route<Object?> route) => false),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NotFoundButton extends StatelessWidget {
  const _NotFoundButton({
    required this.label,
    required this.backgroundColor,
    required this.textColor,
    required this.onTap,
  });

  final String label;
  final Color backgroundColor;
  final Color textColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const Duration buttonTransition = Duration(milliseconds: 150);
    return HoverBuilder(
      onTap: onTap,
      builder: (BuildContext context, bool isHovered) => AnimatedOpacity(
        duration: buttonTransition,
        opacity: isHovered ? 0.9 : 1,
        child: AnimatedContainer(
          duration: buttonTransition,
          transform: Matrix4.translationValues(0, isHovered ? -2 : 0, 0),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          decoration: BoxDecoration(color: backgroundColor, borderRadius: BorderRadius.circular(8)),
          child: Text(
            label,
            style: TextStyle(
              fontFamilyFallback: NotFoundScreen._arialFontStack,
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
        ),
      ),
    );
  }
}
