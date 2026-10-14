import 'dart:async';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'ai_service.dart';

/// How dictation currently works.
enum VoiceTypingMode {
  /// The device's speech recognizer (live words while speaking).
  device,

  /// Record, then transcribe with the AI service (Groq Whisper / Gemini).
  /// Used when the headset's recognizer is missing or lacks the language.
  cloud,
}

/// Voice typing for the Describe screen.
///
/// On Meta Quest the system speech service may exist but have no model for
/// the headset language ("language not available"). Then this switches to
/// recording a short clip and transcribing it with an AI key, which works on
/// any device with a microphone.
class VoiceTyping {
  VoiceTyping({
    required this.aiServices,
    required this.onTranscript,
    required this.onStateChanged,
    required this.onMessage,
  });

  /// Current providers for cloud transcription (re-read on every use).
  final List<AiService> Function() aiServices;

  /// Recognized text so far; [isFinal] once the utterance is complete.
  final void Function(String text, {required bool isFinal}) onTranscript;
  final VoidCallback onStateChanged;

  /// Something to tell the user (null clears it).
  final void Function(String? message) onMessage;

  static const Duration maximumRecording = Duration(seconds: 30);

  final SpeechToText _speechRecognizer = SpeechToText();
  final AudioRecorder _audioRecorder = AudioRecorder();
  Timer? _recordingTimeout;

  VoiceTypingMode mode = VoiceTypingMode.device;
  bool _isDeviceRecognizerReady = false;
  String? _deviceLocaleId;

  bool isListening = false;
  bool isTranscribing = false;

  bool get isBusy => isListening || isTranscribing;

  Future<void> toggle() async {
    if (isTranscribing) return;
    if (isListening) {
      await stop();
      return;
    }
    onMessage(null);
    if (mode == VoiceTypingMode.device && await _prepareDeviceRecognizer()) {
      await _listenOnDevice();
    } else {
      mode = VoiceTypingMode.cloud;
      await _startRecording();
    }
  }

  Future<void> stop() async {
    if (mode == VoiceTypingMode.device) {
      await _speechRecognizer.stop();
      _setListening(false);
    } else {
      await _finishRecordingAndTranscribe();
    }
  }

  Future<void> dispose() async {
    _recordingTimeout?.cancel();
    await _speechRecognizer.cancel();
    await _audioRecorder.dispose();
  }

  // ---- Device speech recognizer ---------------------------------------------

  /// Initializes the recognizer and picks a language it actually supports.
  Future<bool> _prepareDeviceRecognizer() async {
    if (_isDeviceRecognizerReady) return true;
    try {
      final bool isAvailable = await _speechRecognizer.initialize(
        onError: _handleDeviceError,
        onStatus: (String status) {
          if (status == 'done' || status == 'notListening') _setListening(false);
        },
      );
      if (!isAvailable) {
        debugPrint('[Voice] Device speech recognizer unavailable; using cloud transcription');
        return false;
      }
      final List<LocaleName> supportedLocales = await _speechRecognizer.locales();
      final LocaleName? systemLocale = await _speechRecognizer.systemLocale();
      debugPrint('[Voice] Device locales: ${supportedLocales.map((LocaleName l) => l.localeId).join(', ')}');
      if (supportedLocales.isEmpty) return false; // nothing to recognize with
      final List<String> supportedIds = <String>[for (final LocaleName locale in supportedLocales) locale.localeId];
      _deviceLocaleId = (systemLocale != null && supportedIds.contains(systemLocale.localeId))
          ? systemLocale.localeId
          : supportedIds.firstWhere(
              (String localeId) => localeId.toLowerCase().startsWith('en'),
              orElse: () => supportedIds.first,
            );
      _isDeviceRecognizerReady = true;
      return true;
    } catch (error) {
      debugPrint('[Voice] Device recognizer failed to start: $error');
      return false;
    }
  }

  Future<void> _listenOnDevice() async {
    try {
      await _speechRecognizer.listen(
        onResult: (SpeechRecognitionResult result) {
          onTranscript(result.recognizedWords.trim(), isFinal: result.finalResult);
          if (result.finalResult) _setListening(false);
        },
        listenOptions: SpeechListenOptions(
          localeId: _deviceLocaleId,
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: true,
          autoPunctuation: true,
          listenFor: maximumRecording,
          pauseFor: const Duration(seconds: 4),
        ),
      );
      _setListening(true);
    } catch (error) {
      debugPrint('[Voice] Device listen failed: $error — switching to cloud transcription');
      mode = VoiceTypingMode.cloud;
      await _startRecording();
    }
  }

  void _handleDeviceError(SpeechRecognitionError error) {
    debugPrint('[Voice] Device speech error: ${error.errorMsg} (permanent: ${error.permanent})');
    _setListening(false);
    final bool isLanguageProblem = error.errorMsg.contains('language') || error.errorMsg == 'error_server_disconnected';
    if (isLanguageProblem || error.errorMsg == 'error_client' || error.errorMsg == 'error_server') {
      mode = VoiceTypingMode.cloud;
      onMessage(
        aiServices().isEmpty
            ? 'This headset\'s speech service doesn\'t support your language. Add a free Groq or '
                  'Gemini key ("AI keys") and the microphone will transcribe through it instead — or '
                  'use the microphone key on the Quest keyboard.'
            : 'This headset\'s speech service doesn\'t support your language, so voice typing now '
                  'records and transcribes with your AI key. Tap the microphone and speak.',
      );
      return;
    }
    onMessage(switch (error.errorMsg) {
      'error_no_match' || 'error_speech_timeout' => 'Didn\'t catch that — tap the microphone and try again.',
      'error_permission' || 'error_insufficient_permissions' =>
        'Microphone permission is off. Allow it for Molecular Viewer in the headset settings.',
      'error_network' || 'error_network_timeout' => 'Voice typing needs an internet connection.',
      _ => 'Voice typing stopped (${error.errorMsg}). You can also type instead.',
    });
  }

  // ---- Cloud transcription (record → AI) ------------------------------------

  Future<void> _startRecording() async {
    if (aiServices().isEmpty) {
      onMessage(
        'Voice typing on this headset needs a free Groq or Gemini key ("AI keys"), because its '
        'built-in speech service isn\'t available. You can also use the microphone key on the '
        'Quest keyboard.',
      );
      return;
    }
    try {
      if (!await _audioRecorder.hasPermission()) {
        onMessage('Microphone permission is off. Allow it for Molecular Viewer in the headset settings.');
        return;
      }
      final String recordingPath = kIsWeb ? '' : '${(await getTemporaryDirectory()).path}/dictation.wav';
      await _audioRecorder.start(
        const RecordConfig(encoder: AudioEncoder.wav, sampleRate: 16000, numChannels: 1),
        path: recordingPath,
      );
      _recordingTimeout = Timer(maximumRecording, _finishRecordingAndTranscribe);
      _setListening(true);
      onMessage('Recording… speak, then tap the microphone again to finish.');
    } catch (error) {
      debugPrint('[Voice] Recording failed to start: $error');
      onMessage('Could not start the microphone: $error');
    }
  }

  Future<void> _finishRecordingAndTranscribe() async {
    _recordingTimeout?.cancel();
    if (!isListening) return;
    _setListening(false);
    final String? recordingPath = await _audioRecorder.stop();
    if (recordingPath == null) {
      onMessage('Nothing was recorded — please try again.');
      return;
    }
    isTranscribing = true;
    onStateChanged();
    onMessage('Transcribing…');
    try {
      final Uint8List wavAudio = await XFile(recordingPath).readAsBytes();
      final String transcript = await _transcribeWithFailover(wavAudio);
      if (transcript.isEmpty) {
        onMessage('Didn\'t catch any speech — tap the microphone and try again.');
      } else {
        onTranscript(transcript, isFinal: true);
        onMessage(null);
      }
    } on DescribeException catch (failure) {
      onMessage('Voice typing failed: ${failure.message}');
    } catch (error) {
      onMessage('Voice typing failed: $error');
    } finally {
      isTranscribing = false;
      onStateChanged();
    }
  }

  Future<String> _transcribeWithFailover(Uint8List wavAudio) async {
    final List<String> providerProblems = <String>[];
    for (final AiService service in aiServices()) {
      try {
        return await service.transcribe(wavAudio);
      } on DescribeException catch (failure) {
        if (!failure.isServiceProblem) rethrow;
        providerProblems.add(failure.message);
      }
    }
    throw DescribeException(providerProblems.join(' '));
  }

  void _setListening(bool listening) {
    if (isListening == listening) return;
    isListening = listening;
    onStateChanged();
  }
}
