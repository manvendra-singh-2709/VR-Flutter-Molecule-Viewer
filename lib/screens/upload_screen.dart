import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// upload_file.html.
class UploadScreen extends StatefulWidget {
  const UploadScreen({super.key});

  @override
  State<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends State<UploadScreen> {
  /// Text under "Drag & drop your structure here" (`#supportedFormats`).
  String _dropZoneMessage = 'Loading supported formats...';
  bool _isParsing = false;
  bool _hasParsedStructure = false;

  @override
  void initState() {
    super.initState();
    _loadSupportedFormats();
  }

  // upload_file.js reads `group.formats` from each entry; the API returns a
  // flat list, so the page always ends on this fallback text. Kept identical.
  Future<void> _loadSupportedFormats() async {
    String formatsMessage = 'Supported molecular structure formats';
    try {
      final List<JsonMap> formatGroups = await Api.supportedFormats();
      final List<String> extensions = <String>[
        for (final JsonMap formatGroup in formatGroups)
          if (formatGroup['formats'] case final List<Object?> groupFormats)
            for (final Object? extension in groupFormats) '$extension',
      ];
      if (extensions.isNotEmpty) {
        formatsMessage = extensions
            .map((String extension) => '.${extension.replaceFirst('.', '')}')
            .join(' · ');
      }
    } catch (_) {
      // upload_file.js keeps the fallback text on any error.
    }
    if (mounted) setState(() => _dropZoneMessage = formatsMessage);
  }

  Future<void> _pickAndParseFile() async {
    final PlatformFile? pickedFile = (await FilePicker.pickFiles()).firstOrNull;
    if (pickedFile == null) return;
    setState(() {
      _isParsing = true;
      _hasParsedStructure = false;
      _dropZoneMessage = 'Reading ${pickedFile.name}...';
    });
    try {
      final Uint8List fileBytes = await pickedFile.xFile.readAsBytes();
      Session.temporaryStructure = await Api.parse(fileBytes, pickedFile.name);
      _hasParsedStructure = true;
      _dropZoneMessage = '${pickedFile.name} loaded successfully';
    } catch (error) {
      _dropZoneMessage = error.toString();
    } finally {
      if (mounted) setState(() => _isParsing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final VoidCallback? pickFile = _isParsing ? null : _pickAndParseFile;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: <Widget>[
          TopChrome(
            padding: const EdgeInsets.only(left: 32, right: 16),
            child: Row(
              children: <Widget>[
                HeaderBackButton(
                  onTap: () =>
                      Navigator.pushNamedAndRemoveUntil(context, '/', (Route<Object?> route) => false),
                ),
                const SizedBox(width: 24),
                const Expanded(
                  child: HeaderTitle('Upload Structure', 'Incorporate a new molecular structure'),
                ),
                const SizedBox(width: 24),
                _NextButton(
                  isEnabled: _hasParsedStructure,
                  onTap: () => Navigator.pushNamed(context, '/structure', arguments: 'upload'),
                ),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 40),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: Column(
                    children: <Widget>[
                      HoverBuilder(
                        onTap: pickFile,
                        builder: (BuildContext context, bool isHovered) => _dropZone(isHovered),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: <Widget>[
                          const Expanded(child: Divider(color: AppColors.border, height: 1)),
                          const SizedBox(width: 14),
                          Text('OR', style: geistText(10, AppColors.dimText, letterSpacing: 1)),
                          const SizedBox(width: 14),
                          const Expanded(child: Divider(color: AppColors.border, height: 1)),
                        ],
                      ),
                      const SizedBox(height: 20),
                      HoverBuilder(
                        onTap: pickFile,
                        builder: (BuildContext context, bool isHovered) => _browseFilesButton(isHovered),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const Footer(),
        ],
      ),
    );
  }

  /// `.drag-zone`.
  Widget _dropZone(bool isHovered) {
    return AnimatedOpacity(
      duration: hoverTransitionDuration,
      opacity: _isParsing ? 0.7 : 1,
      child: CustomPaint(
        painter: DashedBorderPainter(
          borderColor: isHovered ? const Color(0xFF345263) : const Color(0xFF263746),
          fillColor: isHovered ? const Color(0xFF0D131E) : const Color(0xFF0B1019),
          cornerRadius: 12,
        ),
        child: Container(
          constraints: const BoxConstraints(minHeight: 320),
          width: double.infinity,
          padding: const EdgeInsets.all(50),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              const Text('⇧', style: TextStyle(fontSize: 42, color: AppColors.accent)),
              const SizedBox(height: 18),
              Text(
                'Drag & drop your structure here',
                textAlign: TextAlign.center,
                style: outfitText(20, 600, AppColors.text),
              ),
              const SizedBox(height: 10),
              Text(
                _dropZoneMessage,
                textAlign: TextAlign.center,
                style: geistText(12, AppColors.secondaryText, height: 1.6),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// `.browse-btn`.
  Widget _browseFilesButton(bool isHovered) {
    final TextStyle labelStyle = outfitText(12, 600, isHovered ? AppColors.text : AppColors.mutedText);
    return AnimatedContainer(
      duration: hoverTransitionDuration,
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      decoration: BoxDecoration(
        color: isHovered ? AppColors.accent.withValues(alpha: 0.06) : AppColors.buttonBackground,
        border: Border.all(color: isHovered ? AppColors.accent : AppColors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text('⌕', style: labelStyle),
          const SizedBox(width: 9),
          Text('Browse Files', style: labelStyle),
        ],
      ),
    );
  }
}

/// `.next-btn`, enabled once a file has been parsed.
class _NextButton extends StatelessWidget {
  const _NextButton({required this.isEnabled, required this.onTap});

  final bool isEnabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      onTap: isEnabled ? onTap : null,
      cursor: isEnabled ? SystemMouseCursors.click : SystemMouseCursors.forbidden,
      builder: (BuildContext context, bool isHovered) {
        final bool showHover = isEnabled && isHovered;
        return AnimatedOpacity(
          duration: hoverTransitionDuration,
          opacity: isEnabled ? 1 : 0.55,
          child: AnimatedContainer(
            duration: hoverTransitionDuration,
            transform: Matrix4.translationValues(0, showHover ? -1 : 0, 0),
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isEnabled
                  ? AppColors.accent.withValues(alpha: showHover ? 0.14 : 0.08)
                  : AppColors.buttonBackground,
              border: Border.all(color: isEnabled ? AppColors.accent : AppColors.border),
              borderRadius: BorderRadius.circular(8),
              boxShadow: isEnabled
                  ? <BoxShadow>[
                      BoxShadow(
                        color: AppColors.accent.withValues(alpha: showHover ? 0.15 : 0.08),
                        blurRadius: showHover ? 24 : 18,
                      ),
                    ]
                  : null,
            ),
            child: Text('Next →', style: outfitText(13, 600, isEnabled ? AppColors.text : AppColors.dimText)),
          ),
        );
      },
    );
  }
}
