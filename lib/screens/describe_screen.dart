import 'package:flutter/material.dart';

import '../api.dart';
import '../describe/ai_service.dart';
import '../describe/api_key_store.dart';
import '../describe/structure_from_text.dart';
import '../describe/voice_typing.dart';
import '../models/structure.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Example prompts shown as one-tap chips.
const List<String> _examplePrompts = <String>[
  'caffeine',
  'aspirin',
  'CCO',
  'the sugar found in milk',
  'benzene ring with a nitro group',
];

/// "Describe a Structure": type or speak a molecule; the app identifies it
/// (PubChem directly, or an AI service for free-form descriptions), fetches
/// PubChem's 3D coordinates and opens the Structure Information page.
class DescribeScreen extends StatefulWidget {
  const DescribeScreen({super.key});

  @override
  State<DescribeScreen> createState() => _DescribeScreenState();
}

class _DescribeScreenState extends State<DescribeScreen> {
  final TextEditingController _descriptionController = TextEditingController();
  final FocusNode _descriptionFocus = FocusNode();
  late final VoiceTyping _voiceTyping = VoiceTyping(
    aiServices: () => _aiKeys.services,
    onTranscript: _insertDictatedText,
    onStateChanged: () {
      if (mounted) setState(() {});
    },
    onMessage: (String? message) {
      if (mounted) setState(() => _infoMessage = message);
    },
  );

  AiKeys _aiKeys = const AiKeys();

  /// Text that was in the box when dictation started; dictation appends to it.
  String _textBeforeDictation = '';

  bool _isGenerating = false;
  final List<DescribeStep> _completedSteps = <DescribeStep>[];
  DescribeStep? _currentStep;
  String? _errorMessage;
  String? _infoMessage;

  bool get _isListening => _voiceTyping.isListening;

  @override
  void initState() {
    super.initState();
    ApiKeyStore.load().then((AiKeys savedKeys) {
      if (mounted) setState(() => _aiKeys = savedKeys);
    });
    _descriptionController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _voiceTyping.dispose();
    _descriptionController.dispose();
    _descriptionFocus.dispose();
    super.dispose();
  }

  // ---- Voice typing ----------------------------------------------------------

  Future<void> _toggleDictation() async {
    if (!_voiceTyping.isBusy) {
      _textBeforeDictation = _descriptionController.text.trim();
      setState(() => _errorMessage = null);
    }
    await _voiceTyping.toggle();
  }

  void _insertDictatedText(String spokenText, {required bool isFinal}) {
    if (!mounted) return;
    final String combinedText = <String>[
      _textBeforeDictation,
      spokenText,
    ].where((String part) => part.isNotEmpty).join(' ');
    _descriptionController.value = TextEditingValue(
      text: combinedText,
      selection: TextSelection.collapsed(offset: combinedText.length),
    );
  }

  // ---- Generating the structure ---------------------------------------------

  Future<void> _generateStructure() async {
    if (_isGenerating || _voiceTyping.isTranscribing) return;
    if (_isListening) await _voiceTyping.stop();
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _isGenerating = true;
      _errorMessage = null;
      _infoMessage = null;
      _completedSteps.clear();
      _currentStep = null;
    });
    try {
      final Structure structure = await StructureFromText(aiServices: _aiKeys.services).build(
        _descriptionController.text,
        onStep: (DescribeStep step) {
          if (!mounted) return;
          setState(() {
            final DescribeStep? previousStep = _currentStep;
            if (previousStep != null && !_completedSteps.contains(previousStep)) {
              _completedSteps.add(previousStep);
            }
            _currentStep = step;
          });
        },
      );
      debugPrint('[Describe] Built "${structure.name}": ${structure.atoms.length} atoms');
      if (!mounted) return;
      Session.temporaryStructure = structure;
      setState(() {
        _isGenerating = false;
        _currentStep = null;
      });
      await Navigator.pushNamed(context, '/structure', arguments: 'describe');
    } on DescribeException catch (describeError) {
      debugPrint('[Describe] Failed: ${describeError.message}');
      if (mounted) {
        setState(() {
          _isGenerating = false;
          _currentStep = null;
          _errorMessage = describeError.message;
        });
      }
    } catch (unexpectedError) {
      debugPrint('[Describe] Unexpected failure: $unexpectedError');
      if (mounted) {
        setState(() {
          _isGenerating = false;
          _currentStep = null;
          _errorMessage = 'Something went wrong while building the structure: $unexpectedError';
        });
      }
    }
  }

  Future<void> _editApiKeys() async {
    final AiKeys? updatedKeys = await showDialog<AiKeys>(
      context: context,
      builder: (BuildContext dialogContext) => _ApiKeysDialog(initialKeys: _aiKeys),
    );
    if (updatedKeys == null) return;
    await ApiKeyStore.save(updatedKeys);
    final AiKeys effectiveKeys = await ApiKeyStore.load();
    if (mounted) setState(() => _aiKeys = effectiveKeys);
  }

  // ---- Layout ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final bool canGenerate = !_isGenerating && _descriptionController.text.trim().isNotEmpty;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: <Widget>[
          TopChrome(
            padding: const EdgeInsets.only(left: 32, right: 16),
            child: Row(
              children: <Widget>[
                HeaderBackButton(
                  onTap: () => Navigator.pushNamedAndRemoveUntil(context, '/', (Route<Object?> route) => false),
                ),
                const SizedBox(width: 24),
                const Expanded(
                  child: HeaderTitle('Describe Structure', 'Type or speak a molecule — we\'ll build it in 3D'),
                ),
                _ApiKeyButton(keys: _aiKeys, onTap: _editApiKeys),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _descriptionCard(),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.only(top: 7, right: 4),
                            child: Text('TRY', style: geistText(9, AppColors.dimText, letterSpacing: 1.2)),
                          ),
                          for (final String example in _examplePrompts)
                            _ExampleChip(
                              text: example,
                              onTap: _isGenerating
                                  ? null
                                  : () => setState(() {
                                      _descriptionController.text = example;
                                      _errorMessage = null;
                                      _infoMessage = null;
                                    }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      Center(
                        child: _GenerateButton(
                          isEnabled: canGenerate,
                          isBusy: _isGenerating,
                          onTap: _generateStructure,
                        ),
                      ),
                      if (_isGenerating) ...<Widget>[const SizedBox(height: 22), _progressPanel()],
                      if (_errorMessage != null) ...<Widget>[
                        const SizedBox(height: 22),
                        _MessagePanel(message: _errorMessage!, isError: true),
                      ],
                      if (_infoMessage != null) ...<Widget>[
                        const SizedBox(height: 22),
                        _MessagePanel(message: _infoMessage!, isError: false),
                      ],
                      const SizedBox(height: 18),
                      Text(
                        _aiKeys.hasAnyKey
                            ? 'Descriptions are interpreted by ${_aiKeys.services.map((AiService service) => service.providerName).join(' (then ')}${_aiKeys.services.length > 1 ? ')' : ''}; '
                                  '3D coordinates come from PubChem.'
                            : 'Molecule names and SMILES work without a key. Add a free Groq or Gemini key ("AI keys") '
                                  'to describe molecules in your own words. 3D coordinates come from PubChem.',
                        textAlign: TextAlign.center,
                        style: geistText(10, AppColors.dimText, height: 1.6),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _descriptionCard() {
    return AnimatedContainer(
      duration: hoverTransitionDuration,
      decoration: BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _isListening
              ? AppColors.error
              : _descriptionFocus.hasFocus
              ? AppColors.accent
              : AppColors.border,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: (_isListening ? AppColors.error : AppColors.accent).withValues(
              alpha: _isListening || _descriptionFocus.hasFocus ? 0.12 : 0,
            ),
            blurRadius: 24,
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(22, 18, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text('DESCRIBE A MOLECULE', style: geistText(9, AppColors.dimText, weight: 600, letterSpacing: 1.5)),
              const Spacer(),
              if (_isListening)
                Text('● Listening…', style: geistText(10, AppColors.error, weight: 600, letterSpacing: 0.5)),
            ],
          ),
          const SizedBox(height: 10),
          Focus(
            onFocusChange: (bool _) => setState(() {}),
            child: TextField(
              controller: _descriptionController,
              focusNode: _descriptionFocus,
              enabled: !_isGenerating,
              minLines: 4,
              maxLines: 7,
              maxLength: 600,
              cursorColor: AppColors.accent,
              style: outfitText(20, 400, AppColors.text, height: 1.4),
              textInputAction: TextInputAction.done,
              onSubmitted: (String _) => _generateStructure(),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                counterStyle: geistText(9, AppColors.dimText),
                hintText: 'e.g.  caffeine  ·  aspirin  ·  CCO  ·  "the sugar found in milk"',
                hintStyle: outfitText(18, 400, AppColors.dimText),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Name, SMILES or a plain-language description. Tap the microphone to dictate.',
                  style: geistText(10, AppColors.dimText),
                ),
              ),
              if (_descriptionController.text.isNotEmpty && !_isGenerating)
                _SmallTextButton(label: 'Clear', onTap: () => _descriptionController.clear()),
              const SizedBox(width: 10),
              _MicrophoneButton(
                isListening: _isListening,
                isTranscribing: _voiceTyping.isTranscribing,
                isEnabled: !_isGenerating,
                onTap: _toggleDictation,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _progressPanel() {
    final List<DescribeStep> shownSteps = <DescribeStep>[..._completedSteps, ?_currentStep];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: AppColors.cellBackground,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (final DescribeStep step in shownSteps)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: step == _currentStep
                        ? const CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent)
                        : const Icon(Icons.check_circle, size: 16, color: Color(0xFF10B981)),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    step.label,
                    style: geistText(12, step == _currentStep ? AppColors.text : AppColors.mutedText),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _MicrophoneButton extends StatelessWidget {
  const _MicrophoneButton({
    required this.isListening,
    required this.isTranscribing,
    required this.isEnabled,
    required this.onTap,
  });

  final bool isListening;
  final bool isTranscribing;
  final bool isEnabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color tint = isListening ? AppColors.error : AppColors.accent;
    return Tooltip(
      message: isTranscribing
          ? 'Transcribing…'
          : isListening
          ? 'Stop voice typing'
          : 'Voice typing',
      child: HoverBuilder(
        onTap: isEnabled && !isTranscribing ? onTap : null,
        builder: (BuildContext context, bool isHovered) => AnimatedContainer(
          duration: hoverTransitionDuration,
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: tint.withValues(alpha: isListening ? 0.22 : (isHovered ? 0.16 : 0.08)),
            border: Border.all(color: tint, width: isListening ? 2 : 1),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: tint.withValues(alpha: isListening || isHovered ? 0.45 : 0.15),
                blurRadius: isListening ? 22 : 12,
                spreadRadius: isListening ? 2 : 0,
              ),
            ],
          ),
          child: isTranscribing
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent),
                )
              : Icon(isListening ? Icons.stop_rounded : Icons.mic_rounded, color: tint, size: 24),
        ),
      ),
    );
  }
}

class _GenerateButton extends StatelessWidget {
  const _GenerateButton({required this.isEnabled, required this.isBusy, required this.onTap});

  final bool isEnabled;
  final bool isBusy;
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
          opacity: isEnabled || isBusy ? 1 : 0.45,
          child: AnimatedContainer(
            duration: hoverTransitionDuration,
            transform: Matrix4.translationValues(0, showHover ? -2 : 0, 0),
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 28),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: <Color>[
                  AppColors.accent.withValues(alpha: showHover ? 0.24 : 0.14),
                  AppColors.accent.withValues(alpha: showHover ? 0.10 : 0.05),
                ],
              ),
              border: Border.all(color: AppColors.accent, width: showHover ? 1.5 : 1),
              borderRadius: BorderRadius.circular(10),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: AppColors.accent.withValues(alpha: showHover ? 0.35 : 0.14),
                  blurRadius: showHover ? 28 : 16,
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (isBusy) ...<Widget>[
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent),
                  ),
                  const SizedBox(width: 10),
                ],
                Text(
                  isBusy ? 'Building structure…' : 'Generate Structure  →',
                  style: outfitText(14, 600, AppColors.text, letterSpacing: 0.3),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ExampleChip extends StatelessWidget {
  const _ExampleChip({required this.text, required this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => HoverBuilder(
    onTap: onTap,
    builder: (BuildContext context, bool isHovered) => AnimatedContainer(
      duration: hoverTransitionDuration,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: isHovered ? AppColors.accent.withValues(alpha: 0.08) : AppColors.buttonBackground,
        border: Border.all(color: isHovered ? AppColors.accent : AppColors.border),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text, style: geistText(11, isHovered ? AppColors.text : AppColors.mutedText)),
    ),
  );
}

class _SmallTextButton extends StatelessWidget {
  const _SmallTextButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => HoverBuilder(
    onTap: onTap,
    builder: (BuildContext context, bool isHovered) =>
        Text(label, style: geistText(11, isHovered ? AppColors.text : AppColors.mutedText)),
  );
}

class _MessagePanel extends StatelessWidget {
  const _MessagePanel({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final Color tint = isError ? AppColors.error : AppColors.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.07),
        border: Border.all(color: tint.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(isError ? Icons.error_outline : Icons.info_outline, size: 18, color: tint),
          const SizedBox(width: 12),
          Expanded(child: Text(message, style: geistText(12, AppColors.text, height: 1.5))),
        ],
      ),
    );
  }
}

class _ApiKeyButton extends StatelessWidget {
  const _ApiKeyButton({required this.keys, required this.onTap});

  final AiKeys keys;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final List<String> configuredProviders = <String>[
      if (keys.groqKey.isNotEmpty) 'Groq',
      if (keys.geminiKey.isNotEmpty) 'Gemini',
    ];
    return HoverBuilder(
      onTap: onTap,
      builder: (BuildContext context, bool isHovered) => AnimatedContainer(
        duration: hoverTransitionDuration,
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: AppColors.buttonBackground,
          border: Border.all(color: isHovered ? AppColors.accent : AppColors.border),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: keys.hasAnyKey ? const Color(0xFF10B981) : AppColors.dimText,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              keys.hasAnyKey ? 'AI keys: ${configuredProviders.join(' + ')}' : 'AI keys: none',
              style: outfitText(12, 600, isHovered ? AppColors.text : AppColors.mutedText),
            ),
          ],
        ),
      ),
    );
  }
}

/// Paste / remove the Groq and Gemini keys (stored only on this device).
class _ApiKeysDialog extends StatefulWidget {
  const _ApiKeysDialog({required this.initialKeys});

  final AiKeys initialKeys;

  @override
  State<_ApiKeysDialog> createState() => _ApiKeysDialogState();
}

class _ApiKeysDialogState extends State<_ApiKeysDialog> {
  late final TextEditingController _groqKeyController = TextEditingController(text: widget.initialKeys.groqKey);
  late final TextEditingController _geminiKeyController = TextEditingController(text: widget.initialKeys.geminiKey);

  @override
  void dispose() {
    _groqKeyController.dispose();
    _geminiKeyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.border),
      ),
      title: Text('AI keys', style: outfitText(16, 600, AppColors.text)),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Used to understand plain-language descriptions and for voice typing when the headset '
              'has no speech service. One free key is enough; with both, the other one is used if a '
              'service is busy. Keys are saved only on this device.',
              style: geistText(12, AppColors.mutedText, height: 1.5),
            ),
            const SizedBox(height: 18),
            _KeyField(
              label: 'Groq',
              whereToGetIt: 'console.groq.com/keys → Create API Key (free, no card)',
              controller: _groqKeyController,
            ),
            const SizedBox(height: 16),
            _KeyField(
              label: 'Gemini',
              whereToGetIt: 'aistudio.google.com/apikey → Create API key (free)',
              controller: _geminiKeyController,
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: geistText(12, AppColors.mutedText)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(
            context,
            AiKeys(geminiKey: _geminiKeyController.text, groqKey: _groqKeyController.text),
          ),
          child: Text('Save', style: outfitText(13, 600, AppColors.accent)),
        ),
      ],
    );
  }
}

/// One labelled, hidden key field with a clear button.
class _KeyField extends StatefulWidget {
  const _KeyField({required this.label, required this.whereToGetIt, required this.controller});

  final String label;
  final String whereToGetIt;
  final TextEditingController controller;

  @override
  State<_KeyField> createState() => _KeyFieldState();
}

class _KeyFieldState extends State<_KeyField> {
  bool _isKeyVisible = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(widget.label, style: outfitText(13, 600, AppColors.text)),
            const SizedBox(width: 8),
            Expanded(child: Text(widget.whereToGetIt, style: geistText(10, AppColors.dimText))),
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: widget.controller,
          obscureText: !_isKeyVisible,
          autocorrect: false,
          enableSuggestions: false,
          style: monoText(13, AppColors.text),
          cursorColor: AppColors.accent,
          decoration: InputDecoration(
            hintText: 'Paste your ${widget.label} API key',
            hintStyle: geistText(13, AppColors.dimText),
            filled: true,
            fillColor: AppColors.buttonBackground,
            isDense: true,
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppColors.accent),
            ),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  tooltip: _isKeyVisible ? 'Hide' : 'Show',
                  icon: Icon(
                    _isKeyVisible ? Icons.visibility_off : Icons.visibility,
                    color: AppColors.mutedText,
                    size: 18,
                  ),
                  onPressed: () => setState(() => _isKeyVisible = !_isKeyVisible),
                ),
                IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.close, color: AppColors.mutedText, size: 18),
                  onPressed: () => setState(widget.controller.clear),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
