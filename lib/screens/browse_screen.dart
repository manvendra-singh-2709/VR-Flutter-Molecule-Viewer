import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../models/structure.dart';

/// Arguments for the view screen: Browse passes folder and file names;
/// Upload and Create pass a [source] and use [Session.temporaryStructure].
class ViewScreenArguments {
  const ViewScreenArguments({this.folderName, this.fileName, this.source});

  final String? folderName;
  final String? fileName;
  final String? source;
}

/// browse.html.
class BrowseScreen extends StatefulWidget {
  const BrowseScreen({super.key});

  @override
  State<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends State<BrowseScreen> {
  List<Folder>? _allFolders;
  String? _folderLoadError;
  String _folderSearchQuery = '';
  Folder? _selectedFolder;
  String? _selectedFileName;

  // Structure Information panel state.
  String _structureStatus = 'Select a file';
  Structure? _loadedStructure;
  String? _structureLoadError;
  bool _isLoadingStructure = false;

  @override
  void initState() {
    super.initState();
    Api.folders().then(
      (List<Folder> folders) {
        if (mounted) setState(() => _allFolders = folders);
      },
      onError: (Object _) {
        if (mounted) setState(() => _folderLoadError = 'Unable to load folders');
      },
    );
  }

  List<Folder> get _matchingFolders {
    final String query = _folderSearchQuery.toLowerCase().trim();
    return (_allFolders ?? <Folder>[])
        .where((Folder folder) => folder.name.toLowerCase().contains(query))
        .toList();
  }

  void _selectFolder(Folder folder) => setState(() {
    _selectedFolder = folder;
    _selectedFileName = null;
    _structureStatus = 'Select a file';
    _loadedStructure = null;
    _structureLoadError = null;
    _isLoadingStructure = false;
  });

  Future<void> _loadStructure(Folder folder, String fileName) async {
    setState(() {
      _selectedFileName = fileName;
      _structureStatus = 'Loading structure...';
      _isLoadingStructure = true;
      _loadedStructure = null;
      _structureLoadError = null;
    });
    // Ignore responses for a file that is no longer selected.
    bool isStillSelected() => mounted && _selectedFileName == fileName;
    try {
      final Structure structure = await Api.structure(folder.name, fileName);
      if (!isStillSelected()) return;
      setState(() {
        _structureStatus = fileName;
        _loadedStructure = structure;
      });
    } catch (error) {
      if (!isStillSelected()) return;
      setState(() {
        _structureStatus = 'Error';
        _structureLoadError = error.toString();
      });
    } finally {
      if (isStillSelected()) setState(() => _isLoadingStructure = false);
    }
  }

  /// browse.js getFileFormat().
  static String _fileFormatLabel(String fileName) {
    final String upperCaseName = fileName.toUpperCase();
    if (upperCaseName == 'POSCAR' || upperCaseName == 'CONTCAR') return 'VASP';
    final List<String> nameParts = fileName.split('.');
    return nameParts.length < 2 ? 'STRUCTURE' : nameParts.last.toUpperCase();
  }

  static String _structureCountLabel(int fileCount) => '$fileCount structure${fileCount == 1 ? '' : 's'}';

  @override
  Widget build(BuildContext context) {
    final bool isNarrow = MediaQuery.sizeOf(context).width <= 1100;
    final bool hasFileSelected = _selectedFolder != null && _selectedFileName != null;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: <Widget>[
          TopChrome(
            child: Row(
              children: <Widget>[
                HeaderBackButton(
                  onTap: () =>
                      Navigator.pushNamedAndRemoveUntil(context, '/', (Route<Object?> route) => false),
                ),
                const SizedBox(width: 16),
                const HeaderTitle(
                  'Browse Structures',
                  'Index of active structure volumes',
                  subtitleSpacing: 0,
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 28),
              child: Column(
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      _FolderSearchBar(
                        onChanged: (String query) => setState(() => _folderSearchQuery = query),
                      ),
                      const SizedBox(width: 12),
                      _ViewButton(
                        isEnabled: hasFileSelected,
                        onTap: () => Navigator.pushNamed(
                          context,
                          '/view',
                          arguments: ViewScreenArguments(
                            folderName: _selectedFolder!.name,
                            fileName: _selectedFileName!,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        SizedBox(width: isNarrow ? 210 : 240, child: _folderPanel()),
                        const SizedBox(width: 16),
                        SizedBox(width: isNarrow ? 260 : 310, child: _filePanel()),
                        const SizedBox(width: 16),
                        Expanded(child: _structurePanel()),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Footer(),
        ],
      ),
    );
  }

  Widget _folderPanel() {
    final List<Folder> matchingFolders = _matchingFolders;
    final String folderCountLabel = _folderLoadError != null
        ? 'Error'
        : _allFolders == null
        ? 'Loading...'
        : '${matchingFolders.length} folders';
    final Widget panelBody;
    if (_folderLoadError != null) {
      panelBody = MessageState(_folderLoadError!, isError: true);
    } else if (_allFolders == null) {
      panelBody = const MessageState('Loading folders...');
    } else if (matchingFolders.isEmpty) {
      panelBody = const EmptyState(title: 'No folders found');
    } else {
      panelBody = ListView(
        children: <Widget>[
          for (final Folder folder in matchingFolders)
            _ListCard(
              height: 68,
              horizontalPadding: 15,
              isActive: identical(folder, _selectedFolder),
              icon: const _OutlinedIcon(
                '▱',
                boxSize: 34,
                cornerRadius: 7,
                fontSize: 19,
                borderColor: Color(0xFF1E5060),
              ),
              title: folder.name,
              subtitle: _structureCountLabel(folder.files.length),
              onTap: () => _selectFolder(folder),
            ),
        ],
      );
    }
    return Panel(title: 'Folders', subtitle: folderCountLabel, child: panelBody);
  }

  Widget _filePanel() {
    final Folder? folder = _selectedFolder;
    if (folder == null) {
      return const Panel(
        title: 'Select a folder',
        subtitle: 'Choose a folder to view its structures',
        child: EmptyState(
          icon: '⌕',
          title: 'No structure selected',
          subtitle: 'Select a folder to view its files',
        ),
      );
    }
    return Panel(
      title: folder.name,
      subtitle: _structureCountLabel(folder.files.length),
      child: folder.files.isEmpty
          ? const EmptyState(title: 'Folder is empty', subtitle: 'No structure files found')
          : ListView(
              children: <Widget>[
                for (final String fileName in folder.files)
                  _ListCard(
                    height: 64,
                    horizontalPadding: 16,
                    isActive: fileName == _selectedFileName,
                    icon: const _OutlinedIcon(
                      '◇',
                      boxSize: 30,
                      cornerRadius: 6,
                      fontSize: 16,
                      borderColor: Color(0xFF263746),
                    ),
                    title: fileName,
                    subtitle: _fileFormatLabel(fileName),
                    onTap: () => _loadStructure(folder, fileName),
                  ),
              ],
            ),
    );
  }

  Widget _structurePanel() {
    final Widget panelBody;
    if (_isLoadingStructure) {
      panelBody = const MessageState('Loading structure...');
    } else if (_structureLoadError != null) {
      panelBody = MessageState(_structureLoadError!, isError: true);
    } else if (_loadedStructure != null) {
      panelBody = StructureDetails(_loadedStructure!, layout: StructureDetailsLayout.browse);
    } else {
      panelBody = const EmptyState(
        icon: '✦',
        title: 'No structure selected',
        subtitle: 'Select a structure file to inspect it',
      );
    }
    return Panel(title: 'Structure Information', subtitle: _structureStatus, child: panelBody);
  }
}

/// `.search-bar` with the cyan border while focused.
class _FolderSearchBar extends StatefulWidget {
  const _FolderSearchBar({required this.onChanged});

  final ValueChanged<String> onChanged;

  @override
  State<_FolderSearchBar> createState() => _FolderSearchBarState();
}

class _FolderSearchBarState extends State<_FolderSearchBar> {
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: hoverTransitionDuration,
      width: 360,
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: AppColors.buttonBackground,
        border: Border.all(color: _focusNode.hasFocus ? AppColors.accent : AppColors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: <Widget>[
          const Text('⌕', style: TextStyle(color: AppColors.accent, fontSize: 19)),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              focusNode: _focusNode,
              onChanged: widget.onChanged,
              cursorColor: AppColors.text,
              style: geistText(13, AppColors.text),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: 'Search folders...',
                hintStyle: geistText(13, AppColors.dimText),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// `.view-btn` on the browse toolbar.
class _ViewButton extends StatelessWidget {
  const _ViewButton({required this.isEnabled, required this.onTap});

  final bool isEnabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color labelColor = isEnabled ? AppColors.text : AppColors.dimText;
    return HoverBuilder(
      onTap: isEnabled ? onTap : null,
      cursor: isEnabled ? SystemMouseCursors.click : SystemMouseCursors.forbidden,
      builder: (BuildContext context, bool isHovered) => AnimatedOpacity(
        duration: hoverTransitionDuration,
        opacity: isEnabled ? 1 : 0.5,
        child: AnimatedContainer(
          duration: hoverTransitionDuration,
          transform: Matrix4.translationValues(0, isEnabled && isHovered ? -2 : 0, 0),
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          decoration: BoxDecoration(
            color: isEnabled ? null : AppColors.buttonBackground,
            gradient: isEnabled
                ? LinearGradient(
                    colors: <Color>[
                      AppColors.accent.withValues(alpha: 0.10),
                      AppColors.accent.withValues(alpha: 0.035),
                    ],
                  )
                : null,
            border: Border.all(color: isEnabled ? AppColors.accent : AppColors.border),
            borderRadius: BorderRadius.circular(10),
            boxShadow: isEnabled
                ? <BoxShadow>[
                    BoxShadow(
                      color: AppColors.accent.withValues(alpha: isHovered ? 0.18 : 0.08),
                      blurRadius: isHovered ? 28 : 18,
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('◉', style: TextStyle(fontSize: 15, color: labelColor)),
              const SizedBox(width: 9),
              Text('View', style: outfitText(13, 600, labelColor)),
            ],
          ),
        ),
      ),
    );
  }
}

/// `.folder-icon` / `.file-icon`: a glyph in an outlined square.
class _OutlinedIcon extends StatelessWidget {
  const _OutlinedIcon(
    this.glyph, {
    required this.boxSize,
    required this.cornerRadius,
    required this.fontSize,
    required this.borderColor,
  });

  final String glyph;
  final double boxSize;
  final double cornerRadius;
  final double fontSize;
  final Color borderColor;

  @override
  Widget build(BuildContext context) => Container(
    width: boxSize,
    height: boxSize,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      border: Border.all(color: borderColor),
      borderRadius: BorderRadius.circular(cornerRadius),
    ),
    child: Text(
      glyph,
      style: TextStyle(color: AppColors.accent, fontSize: fontSize, height: 1),
    ),
  );
}

/// `.folder-card` / `.file-card`.
class _ListCard extends StatelessWidget {
  const _ListCard({
    required this.height,
    required this.horizontalPadding,
    required this.isActive,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final double height;
  final double horizontalPadding;
  final bool isActive;
  final Widget icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      onTap: onTap,
      builder: (BuildContext context, bool isHovered) => AnimatedContainer(
        duration: hoverTransitionDuration,
        height: height,
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        decoration: BoxDecoration(
          color: isActive
              ? AppColors.homeAccent.withValues(alpha: 0.07)
              : isHovered
              ? AppColors.homeAccent.withValues(alpha: 0.035)
              : null,
          border: Border(
            bottom: const BorderSide(color: AppColors.rowBorder),
            left: BorderSide(color: isActive ? AppColors.accent : Colors.transparent, width: 2),
          ),
        ),
        child: Row(
          children: <Widget>[
            icon,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: outfitText(12, 600, AppColors.text),
                  ),
                  const SizedBox(height: 4),
                  Text(subtitle, style: geistText(10, AppColors.dimText)),
                ],
              ),
            ),
            AnimatedContainer(
              duration: hoverTransitionDuration,
              transform: Matrix4.translationValues(isHovered ? 3 : 0, 0, 0),
              child: Text(
                '›',
                style: TextStyle(fontSize: 21, color: isHovered ? AppColors.accent : AppColors.dimText),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
