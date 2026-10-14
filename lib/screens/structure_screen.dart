import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../models/structure.dart';
import 'browse_screen.dart' show ViewScreenArguments;

/// structure.html — shows the temporary (uploaded or created) structure.
/// The route argument is the `source` ("upload" or "create").
class StructureScreen extends StatelessWidget {
  const StructureScreen({super.key, required this.source});

  final String? source;

  void _goBack(BuildContext context) {
    // structure.js returns to the page the structure came from.
    if (source == 'create') {
      Navigator.pushReplacementNamed(context, '/create');
    } else if (source == 'describe') {
      // The Describe screen is still underneath, with the user's text in it.
      Navigator.maybePop(context);
    } else if (source == 'upload') {
      Navigator.pushReplacementNamed(context, '/upload');
    }
  }

  @override
  Widget build(BuildContext context) {
    final Structure? temporaryStructure = Session.temporaryStructure;
    final String formatLabel = temporaryStructure == null
        ? 'Loading...'
        : temporaryStructure.format.isEmpty
        ? 'Unknown format'
        : temporaryStructure.format;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: <Widget>[
          TopChrome(
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 220,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: HeaderBackButton(
                      hoverBackgroundColor: const Color(0xFF101A2D),
                      onTap: () => _goBack(context),
                    ),
                  ),
                ),
                Expanded(
                  child: HeaderTitle(
                    temporaryStructure?.name ?? 'Structure Information',
                    formatLabel,
                    isCentered: true,
                    subtitleSpacing: 3,
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _ViewStructureButton(
                      isEnabled: temporaryStructure != null,
                      onTap: () => Navigator.pushNamed(
                        context,
                        '/view',
                        arguments: ViewScreenArguments(source: source),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 28),
              child: Panel(
                title: 'Structure Information',
                subtitle: 'Temporary uploaded structure',
                headerHorizontalPadding: 20,
                child: temporaryStructure == null
                    ? const MessageState('No temporary structure found.', isError: true)
                    : StructureDetails(temporaryStructure, layout: StructureDetailsLayout.page, padding: 22),
              ),
            ),
          ),
          const Footer(rightText: 'Temporary Structure'),
        ],
      ),
    );
  }
}

/// `.view-btn` in the structure page header.
class _ViewStructureButton extends StatelessWidget {
  const _ViewStructureButton({required this.isEnabled, required this.onTap});

  final bool isEnabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      onTap: isEnabled ? onTap : null,
      builder: (BuildContext context, bool isHovered) => AnimatedContainer(
        duration: hoverTransitionDuration,
        transform: Matrix4.translationValues(0, isHovered ? -1 : 0, 0),
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: <Color>[
              AppColors.accent.withValues(alpha: isHovered ? 0.18 : 0.12),
              AppColors.accent.withValues(alpha: isHovered ? 0.07 : 0.04),
            ],
          ),
          border: Border.all(color: AppColors.accent),
          borderRadius: BorderRadius.circular(8),
          boxShadow: isHovered
              ? <BoxShadow>[BoxShadow(color: AppColors.accent.withValues(alpha: 0.14), blurRadius: 24)]
              : null,
        ),
        child: Text('View Structure', style: outfitText(12, 600, AppColors.text)),
      ),
    );
  }
}
