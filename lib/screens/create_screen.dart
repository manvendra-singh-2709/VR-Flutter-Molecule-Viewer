import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../api.dart';
import '../scene/builder_scene.dart';
import '../scene/orbit_input.dart';
import '../theme.dart';
import '../widgets/common.dart';

const Color _builderChromeColor = AppColors.builderBackground;
const Color _elementCellBorder = Color(0xFF263449);
const Color _elementCellBackground = Color(0xFF0D1422);
const Color _toolbarButtonBackground = Color(0xFF0C1422);
const Color _cardBackground = Color(0xFF0B111E);

const double _cellSize = 35;
const double _columnPitch = 42;
const double _rowPitch = 40;

typedef TablePosition = ({int row, int column});

Map<int, TablePosition> _mainBlockPositions() {
  final Map<int, TablePosition> positionByAtomicNumber = <int, TablePosition>{
    1: (row: 0, column: 0),
    2: (row: 0, column: 17),
  };
  void placeRun(int row, int firstAtomicNumber, List<int> columns) {
    for (int offset = 0; offset < columns.length; offset++) {
      positionByAtomicNumber[firstAtomicNumber + offset] = (row: row, column: columns[offset]);
    }
  }

  final List<int> shortPeriodColumns = <int>[0, 1, 12, 13, 14, 15, 16, 17];
  final List<int> allColumns = List<int>.generate(18, (int column) => column);
  final List<int> transitionColumns = List<int>.generate(15, (int offset) => offset + 3);
  placeRun(1, 3, shortPeriodColumns);
  placeRun(2, 11, shortPeriodColumns);
  placeRun(3, 19, allColumns);
  placeRun(4, 37, allColumns);
  placeRun(5, 55, <int>[0, 1, 2]);
  placeRun(5, 72, transitionColumns);
  placeRun(6, 87, <int>[0, 1, 2]);
  placeRun(6, 104, transitionColumns);
  return positionByAtomicNumber;
}

/// create.html — the interactive 3D builder.
class CreateScreen extends StatefulWidget {
  const CreateScreen({super.key});

  @override
  State<CreateScreen> createState() => _CreateScreenState();
}

class _CreateScreenState extends State<CreateScreen> {
  BuilderScene? _builderScene;
  List<ElementInfo>? _elements;
  bool _didElementsFailToLoad = false;
  ElementInfo? _selectedElement;
  bool _isEditMode = false;
  BuilderAtom? _selectedAtom;
  String _canvasHint = 'VIEW MODE — Rotate, pan and zoom';

  // Pointer state (create.js onPointerDown / onPointerMove / onPointerUp).
  Offset? _pointerDownPosition;
  BuilderAtom? _grabbedAtom;
  bool _hasDraggedGrabbedAtom = false;
  vm.Vector3? _grabOffset;
  vm.Vector3? _dragPlanePoint;
  BuilderAtom? _hoveredAtom;
  Offset? _tooltipPosition;
  MouseCursor _canvasCursor = SystemMouseCursors.basic;

  @override
  void initState() {
    super.initState();
    Scene.initializeStaticResources().then((void _) {
      if (mounted) setState(() => _builderScene = BuilderScene());
    });
    Api.elements().then(
      (List<ElementInfo> elements) {
        if (mounted) setState(() => _elements = elements);
      },
      onError: (Object _) {
        if (mounted) setState(() => _didElementsFailToLoad = true);
      },
    );
  }

  ElementInfo? _elementWithSymbol(String symbol) =>
      _elements?.where((ElementInfo element) => element.symbol == symbol).firstOrNull;

  MouseCursor get _idleCanvasCursor => _isEditMode ? SystemMouseCursors.precise : SystemMouseCursors.basic;

  void _selectElement(ElementInfo element) => setState(() {
    _selectedElement = element;
    _canvasHint = _isEditMode
        ? 'EDIT MODE — Click the canvas to place ${element.symbol}'
        : 'VIEW MODE — Turn on EDIT MODE to place atoms';
  });

  void _setEditMode(bool isEditMode) => setState(() {
    _isEditMode = isEditMode;
    if (isEditMode) {
      _canvasHint = _selectedElement != null
          ? 'EDIT MODE — Click canvas to place ${_selectedElement!.symbol}'
          : 'EDIT MODE — Select an element and click the canvas to place it';
    } else {
      _grabbedAtom = null;
      _hasDraggedGrabbedAtom = false;
      _selectAtom(null);
      _canvasHint = 'VIEW MODE — Rotate, pan and zoom';
    }
    _canvasCursor = _idleCanvasCursor;
  });

  void _selectAtom(BuilderAtom? atom) {
    final BuilderScene? builderScene = _builderScene;
    if (builderScene == null) return;
    final BuilderAtom? previousAtom = _selectedAtom;
    if (previousAtom != null && builderScene.atoms.contains(previousAtom)) {
      builderScene.setHighlighted(previousAtom, false);
    }
    _selectedAtom = atom;
    if (atom != null) builderScene.setHighlighted(atom, true);
  }

  // ---- Canvas pointer handling ---------------------------------------------

  bool _isPrimaryPointer(PointerEvent event) =>
      event.kind != PointerDeviceKind.mouse || event.buttons & kPrimaryMouseButton != 0;

  void _handlePointerDown(PointerDownEvent event, Size viewSize) {
    final BuilderScene? builderScene = _builderScene;
    _pointerDownPosition = event.localPosition;
    _hasDraggedGrabbedAtom = false;
    if (builderScene == null || !_isEditMode || !_isPrimaryPointer(event)) return;
    final BuilderAtom? atomUnderPointer = builderScene.atomAt(event.localPosition, viewSize);
    if (atomUnderPointer == null) return;
    final vm.Vector3? pointerOnPlane = builderScene.screenPlaneHit(
      event.localPosition,
      viewSize,
      atomUnderPointer.position,
    );
    setState(() {
      _selectAtom(atomUnderPointer);
      _grabbedAtom = atomUnderPointer;
      _dragPlanePoint = atomUnderPointer.position.clone();
      _grabOffset = pointerOnPlane == null ? vm.Vector3.zero() : atomUnderPointer.position - pointerOnPlane;
      _canvasCursor = SystemMouseCursors.grabbing;
    });
  }

  void _handlePointerMove(PointerMoveEvent event, Size viewSize) {
    final BuilderScene? builderScene = _builderScene;
    final BuilderAtom? grabbedAtom = _grabbedAtom;
    final Offset? pointerDownPosition = _pointerDownPosition;
    if (builderScene == null || grabbedAtom == null || pointerDownPosition == null) {
      return;
    }
    // create.js starts the drag only after 3 px of movement.
    final Offset movement = event.localPosition - pointerDownPosition;
    if (!_hasDraggedGrabbedAtom && movement.dx.abs() <= 3 && movement.dy.abs() <= 3) {
      return;
    }
    _hasDraggedGrabbedAtom = true;
    final vm.Vector3? pointerOnPlane = builderScene.screenPlaneHit(
      event.localPosition,
      viewSize,
      _dragPlanePoint!,
    );
    if (pointerOnPlane == null) return;
    final vm.Vector3 validPosition = builderScene.findValidPosition(
      pointerOnPlane + _grabOffset!,
      grabbedAtom.element,
      ignoredAtom: grabbedAtom,
    );
    setState(() => builderScene.moveAtom(grabbedAtom, validPosition));
  }

  void _handlePointerUp(PointerUpEvent event, Size viewSize) {
    final BuilderScene? builderScene = _builderScene;
    final Offset? pointerDownPosition = _pointerDownPosition;
    if (builderScene == null) return;
    if (_grabbedAtom != null) {
      final bool wasDragged = _hasDraggedGrabbedAtom;
      setState(() {
        _grabbedAtom = null;
        _canvasCursor = SystemMouseCursors.basic;
      });
      if (wasDragged) return;
    }
    // A click (under 5 px of movement) on empty canvas places an atom.
    final double movedDistance = pointerDownPosition == null
        ? 0
        : (event.localPosition - pointerDownPosition).distance;
    final ElementInfo? elementToPlace = _selectedElement;
    if (!_isEditMode || movedDistance >= 5 || elementToPlace == null) return;
    if (builderScene.atomAt(event.localPosition, viewSize) != null) return;
    final vm.Vector3? placementPoint = builderScene.screenPlaneHit(
      event.localPosition,
      viewSize,
      builderScene.orbitTarget,
    );
    if (placementPoint == null) return;
    setState(() {
      final BuilderAtom placedAtom = builderScene.createAtom(
        elementToPlace,
        builderScene.findValidPosition(placementPoint, elementToPlace),
      );
      _selectAtom(placedAtom);
    });
  }

  void _handleHover(PointerHoverEvent event, Size viewSize) {
    final BuilderScene? builderScene = _builderScene;
    if (builderScene == null || _grabbedAtom != null) return;
    final BuilderAtom? atomUnderPointer = builderScene.atomAt(event.localPosition, viewSize);
    setState(() {
      _hoveredAtom = atomUnderPointer;
      _tooltipPosition = atomUnderPointer == null ? null : event.localPosition;
      _canvasCursor = atomUnderPointer != null && _isEditMode ? SystemMouseCursors.grab : _idleCanvasCursor;
    });
  }

  void _handlePointerExit() => setState(() {
    _tooltipPosition = null;
    if (_grabbedAtom == null) _canvasCursor = _idleCanvasCursor;
  });

  // ---- Toolbar actions -------------------------------------------------------
  // These check state at click time, as create.js does.

  void _duplicateSelectedAtom() {
    final BuilderScene? builderScene = _builderScene;
    final BuilderAtom? sourceAtom = _selectedAtom;
    if (builderScene == null || sourceAtom == null || !_isEditMode) return;
    final ElementInfo element = _elementWithSymbol(sourceAtom.element.symbol) ?? sourceAtom.element;
    final vm.Vector3 offsetDirection = vm.Vector3(1, 0.2, 0.1).normalized();
    final vm.Vector3 desiredPosition =
        sourceAtom.position + offsetDirection * builderScene.minimumDistance(element, element);
    setState(
      () => _selectAtom(
        builderScene.createAtom(element, builderScene.findValidPosition(desiredPosition, element)),
      ),
    );
  }

  void _deleteSelectedAtom() {
    final BuilderScene? builderScene = _builderScene;
    final BuilderAtom? atomToDelete = _selectedAtom;
    if (builderScene == null || atomToDelete == null || !_isEditMode) return;
    setState(() {
      builderScene.removeAtom(atomToDelete);
      _selectedAtom = null;
    });
  }

  void _clearAllAtoms() {
    final BuilderScene? builderScene = _builderScene;
    if (builderScene == null || !_isEditMode) return;
    setState(() {
      builderScene.removeAllAtoms();
      _selectedAtom = null;
    });
  }

  void _saveStructure() {
    final BuilderScene? builderScene = _builderScene;
    if (builderScene == null) return;
    Session.temporaryStructure = builderScene.toStructure();
    Navigator.pushNamed(context, '/structure', arguments: 'create');
  }

  /// Changing the safety factor pushes apart any atoms that now overlap.
  void _setSafetyFactor(double safetyFactor) {
    final BuilderScene? builderScene = _builderScene;
    if (builderScene == null) return;
    setState(() {
      builderScene.safetyFactor = safetyFactor;
      for (final BuilderAtom atom in <BuilderAtom>[...builderScene.atoms]) {
        builderScene.moveAtom(
          atom,
          builderScene.findValidPosition(atom.position, atom.element, ignoredAtom: atom),
        );
      }
    });
  }

  // ---- Layout ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final bool showsPropertiesPanel = MediaQuery.sizeOf(context).width > 1100;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: DefaultTextStyle(
        style: geistText(16, AppColors.builderText),
        child: Column(
          children: <Widget>[
            _header(),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  SizedBox(width: showsPropertiesPanel ? 310 : 250, child: _periodicTablePanel()),
                  Expanded(child: _canvasPanel()),
                  if (showsPropertiesPanel) SizedBox(width: 270, child: _propertiesPanel()),
                ],
              ),
            ),
            const Footer(
              rightText: 'Molecular Viewer',
              height: 36,
              horizontalPadding: 18,
              fontSize: 10,
              backgroundColor: _builderChromeColor,
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() => Container(
    height: 72,
    decoration: const BoxDecoration(
      color: _builderChromeColor,
      border: Border(bottom: BorderSide(color: AppColors.border)),
    ),
    child: Row(
      children: <Widget>[
        SizedBox(
          width: 220,
          child: Padding(
            padding: const EdgeInsets.only(left: 24),
            child: Align(
              alignment: Alignment.centerLeft,
              child: HoverBuilder(
                onTap: () => Navigator.pushNamedAndRemoveUntil(context, '/', (Route<Object?> route) => false),
                builder: (BuildContext context, bool isHovered) => Text(
                  '← Back',
                  style: outfitText(16, 600, isHovered ? AppColors.accent : AppColors.mutedText),
                ),
              ),
            ),
          ),
        ),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Create Structure', style: outfitText(20, 800, AppColors.builderText)),
            const SizedBox(height: 3),
            Text('Interactive 3D Builder', style: geistText(12, AppColors.secondaryText)),
          ],
        ),
      ],
    ),
  );

  Widget _panelTitle(String title) =>
      Text(title, style: outfitText(13, 800, AppColors.lightText, letterSpacing: 1.5));

  /// `.periodic-panel`: scrolls both ways, like the overflowing CSS grid.
  Widget _periodicTablePanel() {
    return Container(
      decoration: const BoxDecoration(
        color: _builderChromeColor,
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      child: Scrollbar(
        child: SingleChildScrollView(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _panelTitle('PERIODIC TABLE'),
                const SizedBox(height: 5),
                Text('Select an element', style: geistText(12, AppColors.secondaryText)),
                const SizedBox(height: 20),
                _periodicTable(),
                const SizedBox(height: 22),
                _selectedElementCard(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _periodicTable() {
    const double tableWidth = 17 * _columnPitch + _cellSize;
    final List<ElementInfo>? elements = _elements;
    if (_didElementsFailToLoad || elements == null) {
      return SizedBox(
        width: tableWidth,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            _didElementsFailToLoad ? 'Unable to load elements' : 'Loading elements...',
            textAlign: TextAlign.center,
            style: geistText(16, AppColors.secondaryText),
          ),
        ),
      );
    }

    final Map<int, ElementInfo> elementByAtomicNumber = <int, ElementInfo>{
      for (final ElementInfo element in elements) element.atomicNumber: element,
    };
    final List<Widget> positionedCells = <Widget>[];
    for (final MapEntry<int, TablePosition> placement in _mainBlockPositions().entries) {
      final ElementInfo? element = elementByAtomicNumber[placement.key];
      if (element == null) continue;
      positionedCells.add(
        Positioned(
          left: placement.value.column * _columnPitch,
          top: placement.value.row * _rowPitch,
          child: _ElementCell(
            element: element,
            isSelected: element == _selectedElement,
            onSelect: _selectElement,
          ),
        ),
      );
    }

    // An 8 px spacer row (with 5 px row gaps) separates the f-block series.
    const double seriesTop = 7 * _rowPitch + 8 + 5;
    const List<(String, int)> fBlockSeries = <(String, int)>[('Lanthanides', 58), ('Actinides', 90)];
    for (int seriesIndex = 0; seriesIndex < fBlockSeries.length; seriesIndex++) {
      final (String seriesLabel, int firstAtomicNumber) = fBlockSeries[seriesIndex];
      final double rowTop = seriesTop + seriesIndex * _rowPitch;
      positionedCells.add(
        Positioned(
          left: 0,
          top: rowTop,
          child: Container(
            width: 106,
            height: _cellSize,
            padding: const EdgeInsets.only(right: 6),
            alignment: Alignment.centerRight,
            child: Text(seriesLabel, style: outfitText(12, 700, AppColors.secondaryText, letterSpacing: 0.5)),
          ),
        ),
      );
      int column = 3;
      for (int atomicNumber = firstAtomicNumber; atomicNumber < firstAtomicNumber + 14; atomicNumber++) {
        final ElementInfo? element = elementByAtomicNumber[atomicNumber];
        if (element == null) continue;
        positionedCells.add(
          Positioned(
            left: column * _columnPitch,
            top: rowTop,
            child: _ElementCell(
              element: element,
              isSelected: element == _selectedElement,
              onSelect: _selectElement,
            ),
          ),
        );
        column++;
      }
    }
    return SizedBox(
      width: tableWidth,
      height: seriesTop + _rowPitch + _cellSize,
      child: Stack(children: positionedCells),
    );
  }

  Widget _selectedElementCard() {
    final ElementInfo? element = _selectedElement;
    return Container(
      width: 266,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _cardBackground,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: const Color(0xFF101A2A), borderRadius: BorderRadius.circular(7)),
            child: Text(element?.symbol ?? '—', style: outfitText(20, 800, AppColors.accent)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  element?.symbol ?? 'No element selected',
                  style: geistText(16, AppColors.builderText, weight: 600),
                ),
                const SizedBox(height: 4),
                Text(
                  element == null
                      ? 'Select an atom'
                      : 'Covalent radius: ${element.covalentRadius.toStringAsFixed(3)} Å',
                  style: geistText(11, AppColors.secondaryText),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _canvasPanel() {
    final BuilderScene? builderScene = _builderScene;
    final int atomCount = builderScene?.atoms.length ?? 0;
    final BuilderAtom? hoveredAtom = _hoveredAtom;
    final Offset? tooltipPosition = _tooltipPosition;
    final bool showsTooltip =
        hoveredAtom != null &&
        tooltipPosition != null &&
        builderScene != null &&
        builderScene.atoms.contains(hoveredAtom);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: const BoxDecoration(
            color: _builderChromeColor,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: <Widget>[
              Text('3D STRUCTURE', style: outfitText(12, 800, AppColors.builderText, letterSpacing: 1.2)),
              const SizedBox(width: 14),
              Text(
                '$atomCount atom${atomCount == 1 ? '' : 's'}',
                style: geistText(12, AppColors.secondaryText),
              ),
              const Spacer(),
              Text('EDIT', style: geistText(11, AppColors.mutedText, weight: 800, letterSpacing: 1.32)),
              const SizedBox(width: 10),
              _EditModeSwitch(isOn: _isEditMode, onChanged: _setEditMode),
              const SizedBox(width: 15),
              _ToolbarButton('Duplicate', onTap: _duplicateSelectedAtom, isEnabled: _isEditMode),
              const SizedBox(width: 7),
              _ToolbarButton('Delete', onTap: _deleteSelectedAtom, isEnabled: _isEditMode, isDanger: true),
              const SizedBox(width: 7),
              _ToolbarButton('Clear', onTap: _clearAllAtoms, isEnabled: _isEditMode),
              const SizedBox(width: 7),
              _ToolbarButton('Save Structure', onTap: _saveStructure, isEnabled: true, isPrimary: true),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: <Widget>[
              const Positioned.fill(child: ColoredBox(color: AppColors.background)),
              if (builderScene != null)
                Positioned.fill(
                  child: OrbitInput(
                    controller: builderScene.orbit,
                    canOrbit: () => _grabbedAtom == null,
                    cursor: _canvasCursor,
                    onPointerDown: _handlePointerDown,
                    onPointerMove: _handlePointerMove,
                    onPointerUp: _handlePointerUp,
                    onHover: _handleHover,
                    onExit: _handlePointerExit,
                    child: SceneView(builderScene.scene),
                  ),
                ),
              Positioned(
                top: 18,
                left: 0,
                right: 0,
                child: IgnorePointer(child: Center(child: _canvasHintBadge())),
              ),
              if (showsTooltip)
                Positioned(
                  left: tooltipPosition.dx + 14,
                  top: tooltipPosition.dy + 14,
                  child: IgnorePointer(child: _atomTooltip(builderScene, hoveredAtom)),
                ),
            ],
          ),
        ),
        Container(
          height: 42,
          decoration: const BoxDecoration(
            color: _builderChromeColor,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              for (final (int helpIndex, (String gesture, String action)) in const <(String, String)>[
                ('CLICK', 'Place'),
                ('DRAG', 'Move atom'),
                ('RIGHT DRAG', 'Pan'),
                ('SCROLL', 'Zoom'),
                ('ROTATE', 'Orbit'),
              ].indexed) ...<Widget>[
                if (helpIndex > 0) const SizedBox(width: 24),
                Text(gesture, style: geistText(10, AppColors.lightText, weight: 700)),
                const SizedBox(width: 4),
                Text(action, style: geistText(10, AppColors.secondaryText)),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// `#canvasHint`.
  Widget _canvasHintBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xD9060913),
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(_canvasHint, style: geistText(11, AppColors.secondaryText)),
    );
  }

  /// `#atomTooltip`: symbol, 1-based atom number and coordinates.
  Widget _atomTooltip(BuilderScene builderScene, BuilderAtom atom) {
    final vm.Vector3 position = atom.position;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: _builderChromeColor,
        border: Border.all(color: _elementCellBorder),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text.rich(
        TextSpan(
          children: <InlineSpan>[
            TextSpan(text: atom.element.symbol, style: geistText(11, AppColors.builderText, weight: 700)),
            TextSpan(
              text:
                  '\nAtom #${builderScene.atoms.indexOf(atom) + 1}'
                  '\n${position.x.toStringAsFixed(3)}, '
                  '${position.y.toStringAsFixed(3)}, '
                  '${position.z.toStringAsFixed(3)}',
            ),
          ],
        ),
        style: geistText(11, AppColors.builderText, height: 1.2),
      ),
    );
  }

  Widget _propertiesPanel() {
    final BuilderScene? builderScene = _builderScene;
    final BuilderAtom? selectedAtom = _selectedAtom;
    final double safetyFactor = builderScene?.safetyFactor ?? 0.8;
    final String selectedAtomLabel = selectedAtom == null || builderScene == null
        ? 'None'
        : '${selectedAtom.element.symbol} #${builderScene.atoms.indexOf(selectedAtom) + 1}';
    final TextStyle subscriptStyle = geistText(9, AppColors.accent);
    return Container(
      decoration: const BoxDecoration(
        color: _builderChromeColor,
        border: Border(left: BorderSide(color: AppColors.border)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _PropertySection(
              children: <Widget>[
                _panelTitle('STRUCTURE'),
                _PropertyRow(label: 'Atoms', value: '${builderScene?.atoms.length ?? 0}'),
                _PropertyRow(label: 'Selected', value: selectedAtomLabel),
              ],
            ),
            _PropertySection(
              children: <Widget>[
                _panelTitle('DISTANCE RULE'),
                const SizedBox(height: 14),
                Text(
                  'Atoms cannot overlap. Minimum separation is calculated from the '
                  'ASE covalent radii of the two elements.',
                  style: geistText(11, AppColors.secondaryText, height: 1.6),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _cardBackground,
                    border: Border.all(color: AppColors.border),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text.rich(
                    TextSpan(
                      children: <InlineSpan>[
                        const TextSpan(text: 'd'),
                        WidgetSpan(child: Text('min', style: subscriptStyle)),
                        const TextSpan(text: ' = safety × (r'),
                        WidgetSpan(child: Text('cov,1', style: subscriptStyle)),
                        const TextSpan(text: ' + r'),
                        WidgetSpan(child: Text('cov,2', style: subscriptStyle)),
                        const TextSpan(text: ')'),
                      ],
                    ),
                    textAlign: TextAlign.center,
                    style: outfitText(12, 400, AppColors.accent),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: <Widget>[
                    Text('Safety factor', style: geistText(11, AppColors.mutedText)),
                    const Spacer(),
                    Text(safetyFactor.toStringAsFixed(2), style: geistText(11, AppColors.accent)),
                  ],
                ),
                const SizedBox(height: 10),
                SliderTheme(
                  // The native <input type="range"> look.
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    activeTrackColor: const Color(0xFF0075FF),
                    inactiveTrackColor: const Color(0xFFEFEFEF),
                    thumbColor: const Color(0xFF0075FF),
                    overlayShape: SliderComponentShape.noOverlay,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                  ),
                  child: Slider(
                    min: 0.60,
                    max: 1.00,
                    divisions: 40,
                    value: safetyFactor,
                    onChanged: builderScene == null ? null : _setSafetyFactor,
                  ),
                ),
              ],
            ),
            _PropertySection(
              children: <Widget>[
                _panelTitle('SELECTED ATOM'),
                const SizedBox(height: 14),
                Text(
                  selectedAtom == null
                      ? 'No atom selected'
                      : 'Element: ${selectedAtom.element.symbol}\n'
                            'Atomic number: ${selectedAtom.element.atomicNumber}\n'
                            'Covalent radius: '
                            '${selectedAtom.element.covalentRadius.toStringAsFixed(3)} Å\n'
                            'X: ${selectedAtom.position.x.toStringAsFixed(4)} Å\n'
                            'Y: ${selectedAtom.position.y.toStringAsFixed(4)} Å\n'
                            'Z: ${selectedAtom.position.z.toStringAsFixed(4)} Å',
                  style: geistText(11, AppColors.secondaryText, height: 1.8),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// `.property-section` in the right-hand panel.
class _PropertySection extends StatelessWidget {
  const _PropertySection({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(22),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: AppColors.border)),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
  );
}

/// `.property-row`.
class _PropertyRow extends StatelessWidget {
  const _PropertyRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Row(
      children: <Widget>[
        Text(label, style: geistText(12, AppColors.secondaryText)),
        const Spacer(),
        Text(value, style: geistText(12, AppColors.lightText)),
      ],
    ),
  );
}

/// One `.element` button of the periodic table.
class _ElementCell extends StatelessWidget {
  const _ElementCell({required this.element, required this.isSelected, required this.onSelect});

  final ElementInfo element;
  final bool isSelected;
  final ValueChanged<ElementInfo> onSelect;

  @override
  Widget build(BuildContext context) {
    const Duration cellTransition = Duration(milliseconds: 150);
    return Tooltip(
      message: '${element.symbol} (${element.atomicNumber})',
      waitDuration: const Duration(milliseconds: 600),
      child: HoverBuilder(
        onTap: () => onSelect(element),
        builder: (BuildContext context, bool isHovered) => AnimatedScale(
          duration: cellTransition,
          scale: isHovered ? 1.08 : 1,
          child: AnimatedContainer(
            duration: cellTransition,
            width: _cellSize,
            height: _cellSize,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isSelected ? AppColors.accent : _elementCellBackground,
              border: Border.all(color: isSelected || isHovered ? AppColors.accent : _elementCellBorder),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              element.symbol,
              style: outfitText(
                12,
                600,
                isSelected
                    ? const Color(0xFF061018)
                    : isHovered
                    ? AppColors.accent
                    : AppColors.lightText,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `.toolbar-btn` (with `.primary` / `.danger` variants).
class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton(
    this.label, {
    required this.onTap,
    required this.isEnabled,
    this.isDanger = false,
    this.isPrimary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool isEnabled;
  final bool isDanger;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      onTap: isEnabled ? onTap : null,
      cursor: isEnabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      builder: (BuildContext context, bool isHovered) {
        final bool showsHover = isEnabled && isHovered;
        final Color? highlightColor = isPrimary || (showsHover && !isDanger)
            ? AppColors.accent
            : showsHover && isDanger
            ? AppColors.error
            : null;
        return Opacity(
          opacity: isEnabled ? 1 : 0.45,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _toolbarButtonBackground,
              border: Border.all(color: highlightColor ?? _elementCellBorder),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(label, style: geistText(11, highlightColor ?? AppColors.lightText)),
          ),
        );
      },
    );
  }
}

/// The EDIT toggle (`.switch` / `.slider`).
class _EditModeSwitch extends StatelessWidget {
  const _EditModeSwitch({required this.isOn, required this.onChanged});

  final bool isOn;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      onTap: () => onChanged(!isOn),
      builder: (BuildContext context, bool isHovered) => AnimatedContainer(
        duration: hoverTransitionDuration,
        width: 42,
        height: 22,
        decoration: BoxDecoration(
          color: isOn ? const Color(0xFF164E63) : AppColors.border,
          border: Border.all(color: isOn ? const Color(0xFF06B6D4) : const Color(0xFF334155)),
          borderRadius: BorderRadius.circular(999),
        ),
        child: AnimatedAlign(
          duration: hoverTransitionDuration,
          alignment: isOn ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.all(2),
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: isOn ? AppColors.accent : AppColors.mutedText,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}
