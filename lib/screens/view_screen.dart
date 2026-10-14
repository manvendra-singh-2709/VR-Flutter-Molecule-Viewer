import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_scene/scene.dart' show Scene, SceneView;

import '../api.dart';
import '../camera/background_camera.dart';
import '../room/room_mode.dart';
import '../scene/atom_color_schemes.dart';
import '../scene/orbit_input.dart';
import '../scene/structure_scene.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../models/atom.dart';
import '../models/structure.dart';
import 'browse_screen.dart' show ViewScreenArguments;

/// State of the viewer's camera background (view.js "Camera" toggle).
/// `seeThrough`: the camera could not be used, so the canvas shows
/// whatever is behind the app window (on Quest, the room or environment
/// around the panel) instead of the dark page colour.
enum _CameraBackgroundState { off, starting, on, seeThrough }

// view.css palette.
const Color _viewerPanelColor = Color(0xFF0F152B);
const Color _viewerPanelHoverColor = Color(0xFF131B2D);

/// view.html — the 3D structure viewer.
class ViewScreen extends StatefulWidget {
  const ViewScreen({super.key, required this.arguments});

  final ViewScreenArguments arguments;

  @override
  State<ViewScreen> createState() => _ViewScreenState();
}

class _ViewScreenState extends State<ViewScreen> {
  StructureScene? _structureScene;
  Structure? _structure;
  String _headerTitle = 'Structure Viewer';
  String _headerSubtitle = 'Loading structure...';
  String _viewerStatus = 'Loading structure...';

  /// `#viewerLoading` text; null once the structure is shown.
  String? _loadingMessage = 'Loading structure...';
  String _cameraDebugMessage = 'Camera OFF';
  PickResult? _selection;
  Offset? _tooltipPosition;
  _CameraBackgroundState _cameraState = _CameraBackgroundState.off;
  BackgroundCameraFeed? _cameraFeed;

  @override
  void initState() {
    super.initState();
    _loadStructure();
  }

  @override
  void dispose() {
    if (_cameraFeed != null) BackgroundCamera.close();
    super.dispose();
  }

  /// Shows the live camera (Quest 3 passthrough) behind the molecule, or
  /// returns to the dark background.
  Future<void> _toggleCameraBackground() async {
    switch (_cameraState) {
      case _CameraBackgroundState.starting:
        return;
      case _CameraBackgroundState.on:
        setState(() {
          _cameraFeed = null;
          _cameraState = _CameraBackgroundState.off;
          _cameraDebugMessage = 'Camera OFF';
        });
        await BackgroundCamera.close();
      case _CameraBackgroundState.off:
      case _CameraBackgroundState.seeThrough:
        setState(() {
          _cameraState = _CameraBackgroundState.starting;
          _cameraDebugMessage = 'Requesting camera permission...';
        });
        try {
          final BackgroundCameraFeed openedFeed = await BackgroundCamera.open();
          if (!mounted) {
            await BackgroundCamera.close();
            return;
          }
          setState(() {
            _cameraFeed = openedFeed;
            _cameraState = _CameraBackgroundState.on;
            _cameraDebugMessage = 'Camera ON';
            debugPrint('[Viewer] Camera ON: texture ${openedFeed.textureId}, ${openedFeed.size}');
          });
        } on PlatformException catch (cameraError) {
          _showCameraError(cameraError.message ?? cameraError.code);
        } catch (error) {
          _showCameraError('$error');
        }
    }
  }

  /// Sends the structure out of the panel into the room (Quest only).
  Future<void> _enterRoomMode() async {
    final StructureScene? structureScene = _structureScene;
    if (structureScene?.roomModel == null) return;
    if (!RoomMode.isAvailable) {
      setState(() => _cameraDebugMessage = 'Room Mode runs on Meta Quest');
      return;
    }
    setState(() => _cameraDebugMessage = 'Opening Room Mode...');
    debugPrint('[Viewer] Entering Room Mode with ${structureScene!.roomModel!.atoms.length} atoms');
    try {
      // Release the camera first; Horizon OS closes this panel next.
      if (_cameraFeed != null) await BackgroundCamera.close();
      _cameraFeed = null;
      await RoomMode.enter(structureScene.roomModel!);
    } on PlatformException catch (roomError) {
      if (!mounted) return;
      debugPrint('[Viewer] Room Mode ERROR: ${roomError.message ?? roomError.code}');
      setState(() => _cameraDebugMessage = 'Room Mode ERROR: ${roomError.message ?? roomError.code}');
    }
  }

  void _showCameraError(String reason) {
    debugPrint('[Viewer] Camera ERROR: $reason');
    if (!mounted) return;
    setState(() {
      _cameraState = _CameraBackgroundState.seeThrough;
      _cameraDebugMessage = 'Camera ERROR: $reason — showing transparent background';
    });
  }

  /// view.js initialize(): atom visuals first, then the structure from
  /// either the temporary session structure or `/get_structure`.
  Future<void> _loadStructure() async {
    try {
      await Scene.initializeStaticResources();
      final Map<String, AtomVisual> atomVisuals = await Api.atomVisuals();
      final ViewScreenArguments arguments = widget.arguments;
      final Structure structure;
      // Upload, Create and a return from Room Mode keep the structure in
      // the session instead of fetching it by folder/file.
      if (const <String>{'upload', 'create', 'room', 'describe'}.contains(arguments.source)) {
        structure = Session.temporaryStructure ?? (throw ApiException('No temporary structure found'));
      } else {
        final String? folderName = arguments.folderName;
        final String? fileName = arguments.fileName;
        if (folderName == null || fileName == null) {
          throw ApiException('Missing folder_name or file_name');
        }
        structure = await Api.structure(folderName, fileName);
      }
      if (structure.atoms.isEmpty) throw ApiException('No atoms found in structure');

      final StructureScene structureScene = StructureScene()..build(structure, atomVisuals);
      final String formatLabel = structure.format.isEmpty ? 'ASE' : structure.format;
      if (!mounted) return;
      setState(() {
        _structureScene = structureScene;
        _structure = structure;
        _headerTitle = structure.name;
        _headerSubtitle = '$formatLabel • Structure';
        _viewerStatus = '${structure.atoms.length} atoms';
        _loadingMessage = null;
        _cameraDebugMessage = RoomMode.pendingRoomError ?? 'Camera OFF';
        RoomMode.pendingRoomError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingMessage = 'Error: $error';
        _viewerStatus = 'Failed to load';
        _cameraDebugMessage = 'Viewer error: $error';
      });
    }
  }

  // view.js picks on every left-button press (including the start of a
  // rotate drag) and never deselects on empty space.
  void _handlePointerDown(PointerDownEvent event, Size viewSize) {
    final StructureScene? structureScene = _structureScene;
    if (structureScene == null) return;
    final bool isNonPrimaryMouseButton =
        event.kind == PointerDeviceKind.mouse && event.buttons != kPrimaryMouseButton;
    if (isNonPrimaryMouseButton) return;
    final PickResult? pickResult = structureScene.pick(event.localPosition, viewSize);
    if (pickResult == null) return;
    setState(() {
      _selection = pickResult;
      _tooltipPosition = event.localPosition;
    });
  }

  void _handleHover(PointerHoverEvent event, Size viewSize) {
    // view.js keeps the tooltip following the pointer for a selected atom.
    if (_selection is PickedAtom) {
      setState(() => _tooltipPosition = event.localPosition);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool showsInfoPanel = MediaQuery.sizeOf(context).width > 900;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          color: AppColors.background,
          gradient: RadialGradient(
            center: Alignment(0, -0.1),
            radius: 0.76,
            colors: <Color>[Color(0x0900F0FF), Color(0x0000F0FF)],
            stops: <double>[0, 0.5],
          ),
        ),
        child: Column(
          children: <Widget>[
            TopChrome(
              backgroundColor: const Color(0xF2060913),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: showsInfoPanel ? 240 : null,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: HeaderBackButton(
                        verticalPadding: 9,
                        hoverBackgroundColor: _viewerPanelHoverColor,
                        onTap: () => Navigator.maybePop(context),
                      ),
                    ),
                  ),
                  Expanded(
                    child: HeaderTitle(
                      _headerTitle,
                      _headerSubtitle,
                      isCentered: true,
                      titleFontSize: 16,
                      subtitleSpacing: 3,
                    ),
                  ),
                  if (showsInfoPanel) const SizedBox(width: 240),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(child: _viewerPanel()),
                    if (showsInfoPanel) ...<Widget>[
                      const SizedBox(width: 16),
                      SizedBox(width: 280, child: _infoPanel()),
                    ],
                  ],
                ),
              ),
            ),
            const Footer(rightText: 'Molecular Viewer', height: 46, horizontalPadding: 24),
          ],
        ),
      ),
    );
  }

  Widget _viewerPanel() {
    return Container(
      decoration: BoxDecoration(
        color: _viewerPanelColor,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            height: 58,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: const BoxDecoration(
              color: Color(0xD90F152B),
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: Row(
              children: <Widget>[
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('MOLECULAR VIEW', style: outfitText(11, 600, AppColors.text, letterSpacing: 1.5)),
                    const SizedBox(height: 3),
                    Text(_viewerStatus, style: geistText(10, AppColors.dimText)),
                  ],
                ),
                const Spacer(),
                _ToolbarButton(
                  label: switch (_cameraState) {
                    _CameraBackgroundState.off || _CameraBackgroundState.seeThrough => 'Camera',
                    _CameraBackgroundState.starting => 'Loading...',
                    _CameraBackgroundState.on => 'Camera On',
                  },
                  isActive: _cameraState == _CameraBackgroundState.on,
                  isEnabled: _cameraState != _CameraBackgroundState.starting,
                  onTap: _toggleCameraBackground,
                ),
                const SizedBox(width: 8),
                _RoomModeButton(isEnabled: _structureScene != null, onTap: _enterRoomMode),
                const SizedBox(width: 8),
                _ToolbarButton(
                  label: 'Reset View',
                  onTap: () => setState(() => _structureScene?.resetView()),
                ),
              ],
            ),
          ),
          Expanded(child: _canvas()),
          Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: Row(
              children: <Widget>[
                for (final (String gesture, String action) in const <(String, String)>[
                  ('DRAG', 'Rotate'),
                  ('SCROLL', 'Zoom'),
                  ('RIGHT DRAG', 'Pan'),
                  ('CLICK', 'Select atom / bond'),
                ]) ...<Widget>[
                  Text(gesture, style: geistText(9, AppColors.dimText, letterSpacing: 0.5)),
                  const SizedBox(width: 5),
                  Text(action, style: geistText(9, AppColors.mutedText, weight: 500, letterSpacing: 0.5)),
                  const SizedBox(width: 24),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _canvas() {
    final StructureScene? structureScene = _structureScene;
    final String? tooltipText = switch (_selection) {
      PickedAtom(:final Atom atom) => '${atom.species} ${atom.index}',
      PickedBond(:final int atom1Index, :final int atom2Index) => 'Bond $atom1Index–$atom2Index',
      null => null,
    };
    final BackgroundCameraFeed? cameraFeed = _cameraFeed;
    return Stack(
      children: <Widget>[
        // The 3D scene has no sky, so whatever is behind it shows through:
        // the live camera when it is on, otherwise the dark page colour.
        Positioned.fill(
          child: cameraFeed != null
              ? _CameraBackground(feed: cameraFeed)
              : _cameraState == _CameraBackgroundState.seeThrough
              ? const _SeeThroughBackground()
              : const ColoredBox(color: AppColors.background),
        ),
        if (structureScene != null)
          Positioned.fill(
            child: OrbitInput(
              controller: structureScene.orbit,
              onPointerDown: _handlePointerDown,
              onHover: _handleHover,
              onExit: () => setState(() => _tooltipPosition = null),
              child: SceneView(structureScene.scene),
            ),
          ),
        Positioned(
          left: 12,
          top: 12,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xA6000000),
              border: Border.all(color: const Color(0x26FFFFFF)),
              borderRadius: BorderRadius.circular(6),
            ),
            child: SelectableText(_cameraDebugMessage, style: monoText(12, Colors.white)),
          ),
        ),
        if (_loadingMessage != null)
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Text(_loadingMessage!, style: geistText(12, AppColors.mutedText, letterSpacing: 0.4)),
              ),
            ),
          ),
        if (tooltipText != null && _tooltipPosition != null)
          Positioned(
            left: _tooltipPosition!.dx + 12,
            top: _tooltipPosition!.dy + 12,
            child: IgnorePointer(child: _tooltip(tooltipText)),
          ),
      ],
    );
  }

  /// `#atomTooltip`.
  Widget _tooltip(String text) {
    return Container(
      constraints: const BoxConstraints(minWidth: 150),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xF007090D),
        border: Border.all(color: AppColors.accent),
        borderRadius: BorderRadius.circular(7),
        boxShadow: <BoxShadow>[BoxShadow(color: AppColors.accent.withValues(alpha: 0.12), blurRadius: 18)],
      ),
      child: Text(text, style: geistText(11, AppColors.text)),
    );
  }

  Widget _infoPanel() {
    final Structure? structure = _structure;
    final String formatLabel = structure == null
        ? '—'
        : structure.format.isEmpty
        ? 'ASE'
        : structure.format;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _InfoSection(
            title: 'STRUCTURE',
            children: <Widget>[
              _InfoRow(label: 'FILE', value: structure?.name ?? '—'),
              _InfoRow(label: 'FORMAT', value: formatLabel, isAccent: true),
              _InfoRow(label: 'ATOMS', value: structure == null ? '—' : '${structure.atoms.length}'),
              _InfoRow(
                label: 'BONDS',
                value: structure == null ? '—' : '${_structureScene!.bondCount}',
                isLastRow: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          _InfoSection(
            title: 'SELECTION',
            children: <Widget>[
              CustomPaint(
                painter: const DashedBorderPainter(borderColor: AppColors.border, cornerRadius: 8),
                child: Padding(padding: const EdgeInsets.all(14), child: _selectionDescription()),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _InfoSection(title: 'COLORS', children: <Widget>[_colorControls()]),
          const SizedBox(height: 12),
          const _InfoSection(
            title: 'CONTROLS',
            children: <Widget>[
              _ControlDescription(input: 'Left mouse', action: 'Rotate'),
              _ControlDescription(input: 'Scroll', action: 'Zoom'),
              _ControlDescription(input: 'Right mouse', action: 'Pan'),
              _ControlDescription(input: 'Atom click', action: 'Inspect atom'),
              _ControlDescription(input: 'Bond click', action: 'Inspect bond'),
            ],
          ),
        ],
      ),
    );
  }

  /// Colour-scheme chips plus a legend of the structure's elements.
  Widget _colorControls() {
    final StructureScene? structureScene = _structureScene;
    if (structureScene == null) {
      return Text('Load a structure to change colours', style: geistText(10, AppColors.dimText));
    }
    final AtomColorScheme activeScheme = structureScene.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            for (final AtomColorScheme scheme in AtomColorScheme.values)
              _ColorSchemeChip(
                label: scheme.label,
                isSelected: scheme == activeScheme,
                onTap: () => setState(() => structureScene.applyColorScheme(scheme)),
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (activeScheme == AtomColorScheme.rainbow)
          _RainbowLegend(atomCount: _structure?.atoms.length ?? 0)
        else
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: <Widget>[
              for (final ColorLegendEntry entry in structureScene.colorLegendEntries)
                _LegendSwatch(entry: entry),
            ],
          ),
      ],
    );
  }

  /// `#selectionInfo` content written by view.js.
  Widget _selectionDescription() {
    final TextStyle headingStyle = geistText(11, AppColors.dimText, weight: 700);
    final TextStyle bodyStyle = geistText(11, AppColors.dimText, height: 1.25);
    return switch (_selection) {
      PickedAtom(:final Atom atom) => Text.rich(
        TextSpan(
          children: <InlineSpan>[
            TextSpan(text: 'Atom ${atom.index}', style: headingStyle),
            TextSpan(
              text:
                  '\nElement: ${atom.species}'
                  '\nX: ${atom.x.toStringAsFixed(4)}'
                  '\nY: ${atom.y.toStringAsFixed(4)}'
                  '\nZ: ${atom.z.toStringAsFixed(4)}',
            ),
          ],
        ),
        textAlign: TextAlign.center,
        style: bodyStyle,
      ),
      PickedBond(:final int atom1Index, :final int atom2Index) => Text.rich(
        TextSpan(
          children: <InlineSpan>[
            TextSpan(text: 'Bond', style: headingStyle),
            TextSpan(text: '\nAtom $atom1Index ↔ Atom $atom2Index'),
          ],
        ),
        textAlign: TextAlign.center,
        style: bodyStyle,
      ),
      null => Text('Select an atom or bond', textAlign: TextAlign.center, style: bodyStyle),
    };
  }
}

/// `.info-section` card in the right-hand panel.
class _InfoSection extends StatelessWidget {
  const _InfoSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _viewerPanelColor,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(title, style: geistText(9, AppColors.dimText, weight: 600, letterSpacing: 1.5)),
          const SizedBox(height: 15),
          ...children,
        ],
      ),
    );
  }
}

/// `.info-row`: label on the left, value on the right.
class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.isAccent = false, this.isLastRow = false});

  final String label;
  final String value;
  final bool isAccent;
  final bool isLastRow;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: isLastRow ? null : const Border(bottom: BorderSide(color: Color(0x8C1E293B))),
      ),
      child: Row(
        children: <Widget>[
          Text(label, style: geistText(11, AppColors.dimText)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: geistText(11, isAccent ? AppColors.accent : AppColors.mutedText),
            ),
          ),
        ],
      ),
    );
  }
}

/// `.control-description` row in the CONTROLS card.
class _ControlDescription extends StatelessWidget {
  const _ControlDescription({required this.input, required this.action});

  final String input;
  final String action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: <Widget>[
          Text(input, style: geistText(10, AppColors.mutedText)),
          const Spacer(),
          Text(action, style: geistText(10, AppColors.dimText)),
        ],
      ),
    );
  }
}

/// Clears the canvas area to fully transparent pixels, cutting through the
/// page and panel backgrounds painted underneath. With the transparent
/// Android window (MainActivity.getBackgroundMode) this shows whatever is
/// behind the app; the 3D scene draws on top since it has no sky.
class _SeeThroughBackground extends StatelessWidget {
  const _SeeThroughBackground();

  @override
  Widget build(BuildContext context) =>
      const CustomPaint(painter: _ClearPixelsPainter(), size: Size.infinite);
}

class _ClearPixelsPainter extends CustomPainter {
  const _ClearPixelsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..blendMode = BlendMode.clear);
  }

  @override
  bool shouldRepaint(_ClearPixelsPainter oldDelegate) => false;
}

/// The camera feed filling the canvas (CSS `object-fit: cover`).
class _CameraBackground extends StatelessWidget {
  const _CameraBackground({required this.feed});

  final BackgroundCameraFeed feed;

  @override
  Widget build(BuildContext context) {
    // The passthrough frames are landscape, like the Quest panel and canvas.
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: feed.size.width,
          height: feed.size.height,
          child: Texture(textureId: feed.textureId),
        ),
      ),
    );
  }
}

/// `.control-btn` in the viewer toolbar (`#cameraToggle.active` when on).
class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    required this.label,
    required this.onTap,
    this.isActive = false,
    this.isEnabled = true,
  });

  final String label;
  final VoidCallback onTap;
  final bool isActive;
  final bool isEnabled;

  @override
  Widget build(BuildContext context) => HoverBuilder(
    onTap: isEnabled ? onTap : null,
    builder: (BuildContext context, bool isHovered) {
      final bool isHighlighted = isActive || (isHovered && isEnabled);
      return AnimatedContainer(
        duration: hoverTransitionDuration,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: isActive ? AppColors.accent.withValues(alpha: 0.08) : const Color(0xFF111827),
          border: Border.all(color: isHighlighted ? AppColors.accent : AppColors.border),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          label,
          style: geistText(
            11,
            isActive
                ? AppColors.accent
                : isHighlighted
                ? AppColors.text
                : AppColors.mutedText,
          ),
        ),
      );
    },
  );
}

/// The glowing "Room Mode" button: always softly pulsing, brighter and
/// lifted on hover.
class _RoomModeButton extends StatefulWidget {
  const _RoomModeButton({required this.isEnabled, required this.onTap});

  final bool isEnabled;
  final VoidCallback onTap;

  @override
  State<_RoomModeButton> createState() => _RoomModeButtonState();
}

class _RoomModeButtonState extends State<_RoomModeButton> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      onTap: widget.isEnabled ? widget.onTap : null,
      builder: (BuildContext context, bool isHovered) => AnimatedBuilder(
        animation: _pulse,
        builder: (BuildContext context, Widget? label) {
          final double pulseAmount = Curves.easeInOut.transform(_pulse.value);
          final bool isGlowing = widget.isEnabled;
          final double glowAlpha = !isGlowing ? 0 : (isHovered ? 0.55 : 0.22 + 0.16 * pulseAmount);
          final double glowBlur = isHovered ? 30 : 14 + 8 * pulseAmount;
          return AnimatedContainer(
            duration: hoverTransitionDuration,
            transform: Matrix4.translationValues(0, isHovered && isGlowing ? -1 : 0, 0),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: <Color>[
                  AppColors.accent.withValues(alpha: isHovered ? 0.30 : 0.16),
                  AppColors.accent.withValues(alpha: isHovered ? 0.14 : 0.06),
                ],
              ),
              border: Border.all(
                color: isGlowing ? AppColors.accent : AppColors.border,
                width: isHovered ? 1.5 : 1,
              ),
              borderRadius: BorderRadius.circular(7),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: AppColors.accent.withValues(alpha: glowAlpha),
                  blurRadius: glowBlur,
                  spreadRadius: isHovered ? 2 : 0,
                ),
              ],
            ),
            child: Opacity(opacity: isGlowing ? 1 : 0.5, child: label),
          );
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              '◈',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.accent,
                shadows: glowShadows(AppColors.accent, <(double, double)>[(8, 0.8)]),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              'Room Mode',
              style: outfitText(
                11,
                600,
                AppColors.text,
                letterSpacing: 0.3,
                shadows: glowShadows(AppColors.accent, <(double, double)>[(10, 0.6)]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A selectable colour-scheme pill in the COLORS card.
class _ColorSchemeChip extends StatelessWidget {
  const _ColorSchemeChip({required this.label, required this.isSelected, required this.onTap});

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => HoverBuilder(
    onTap: onTap,
    builder: (BuildContext context, bool isHovered) => AnimatedContainer(
      duration: hoverTransitionDuration,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isSelected ? AppColors.accent.withValues(alpha: 0.12) : const Color(0xFF111827),
        border: Border.all(color: isSelected || isHovered ? AppColors.accent : AppColors.border),
        borderRadius: BorderRadius.circular(999),
        boxShadow: isSelected
            ? <BoxShadow>[BoxShadow(color: AppColors.accent.withValues(alpha: 0.18), blurRadius: 10)]
            : null,
      ),
      child: Text(
        label,
        style: geistText(
          10,
          isSelected ? AppColors.accent : (isHovered ? AppColors.text : AppColors.mutedText),
          weight: isSelected ? 600 : 400,
        ),
      ),
    ),
  );
}

/// A colour dot with the element or group it stands for.
class _LegendSwatch extends StatelessWidget {
  const _LegendSwatch({required this.entry});

  final ColorLegendEntry entry;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Container(
        width: 11,
        height: 11,
        decoration: BoxDecoration(
          color: colorFromHex(entry.hexColor),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0x33FFFFFF)),
        ),
      ),
      const SizedBox(width: 5),
      Text(entry.label, style: geistText(10, AppColors.mutedText)),
    ],
  );
}

/// Red → violet bar for the Rainbow scheme (atom order in the file).
class _RainbowLegend extends StatelessWidget {
  const _RainbowLegend({required this.atomCount});

  final int atomCount;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Container(
        height: 8,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: LinearGradient(
            colors: <Color>[for (int stop = 0; stop <= 6; stop++) colorFromHex(rainbowHexColor(stop, 7))],
          ),
        ),
      ),
      const SizedBox(height: 6),
      Row(
        children: <Widget>[
          Text('Atom 1', style: geistText(10, AppColors.mutedText)),
          const Spacer(),
          Text('Atom $atomCount', style: geistText(10, AppColors.mutedText)),
        ],
      ),
    ],
  );
}
