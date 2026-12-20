import '../audio/audio_packet_codec.dart';
import '../dsp/mfsk.dart';
import '../protocol/frame.dart';
import '../protocol/transfer.dart';
import 'acoustic_channel.dart';
import 'transfer_link.dart' show TransferFrameDropRule;

class SimulatedAudioTransferLink implements TransferLink {
  SimulatedAudioTransferLink({
    required this.receiver,
    this.codec = const AudioPacketCodec(),
    this.returnChannelAvailable = true,
    this.snrDb = 24,
    this.volume = 0.6,
    this.echoDelaySamples = 48,
    this.echoGain = 0.04,
    this.clockDriftPpm = 120,
    this.leadingSilenceSamples = 137,
    this.randomSeed = 1,
    this.dropFrame,
    this.dropResponse,
  });

  final TransferReceiver receiver;
  final AudioPacketCodec codec;
  final bool returnChannelAvailable;
  final double snrDb;
  final double volume;
  final int echoDelaySamples;
  final double echoGain;
  final double clockDriftPpm;
  final int leadingSilenceSamples;
  final int randomSeed;
  final TransferFrameDropRule? dropFrame;
  final TransferFrameDropRule? dropResponse;

  final List<SoundFrame> _responses = [];
  final List<SoundFrame> _transmittedFrames = [];
  final List<TransferMode> _modeChanges = [];
  int _transmissionCount = 0;
  int _responseCount = 0;
  int _channelSeed = 0;
  int _sampleCount = 0;
  int _droppedTransmissions = 0;
  int _corruptedTransmissions = 0;
  TransferMode? currentMode;

  List<SoundFrame> get transmittedFrames =>
      List<SoundFrame>.unmodifiable(_transmittedFrames);

  List<TransferMode> get modeChanges =>
      List<TransferMode>.unmodifiable(_modeChanges);

  int get droppedTransmissions => _droppedTransmissions;

  int get corruptedTransmissions => _corruptedTransmissions;

  Duration get simulatedAirtime => Duration(
    microseconds:
        _sampleCount *
        Duration.microsecondsPerSecond ~/
        MfsKModem.defaultSampleRate,
  );

  @override
  Future<void> setMode(TransferMode mode) async {
    currentMode = mode;
    _modeChanges.add(mode);
  }

  @override
  Future<void> transmit(SoundFrame frame) async {
    _transmissionCount++;
    _transmittedFrames.add(frame);
    final mode = currentMode ?? TransferMode.normal;
    final incoming = _passThrough(
      frame,
      mode,
      attempt: _transmissionCount,
      isRequest: true,
    );
    if (incoming == null) return;

    final response = receiver.handleFrame(incoming);
    _responseCount++;
    if (!returnChannelAvailable) return;
    final receivedResponse = _passThrough(
      response,
      mode,
      attempt: _responseCount,
      isRequest: false,
    );
    if (receivedResponse != null) _responses.add(receivedResponse);
  }

  @override
  Future<SoundFrame?> receiveResponse(Duration timeout) async {
    if (_responses.isNotEmpty) return _responses.removeAt(0);
    if (timeout <= Duration.zero) return null;
    await Future<void>.delayed(timeout);
    if (_responses.isEmpty) return null;
    return _responses.removeAt(0);
  }

  SoundFrame? _passThrough(
    SoundFrame frame,
    TransferMode mode, {
    required int attempt,
    required bool isRequest,
  }) {
    final waveform = codec.encode(frame, _audioMode(mode));
    _sampleCount += waveform.length;
    final shouldDrop = isRequest
        ? (dropFrame?.call(frame, attempt) ?? false)
        : (dropResponse?.call(frame, attempt) ?? false);
    if (shouldDrop) {
      _droppedTransmissions++;
      return null;
    }

    final channel = AcousticChannel.apply(
      waveform,
      snrDb: snrDb,
      volume: volume,
      echoDelaySamples: echoDelaySamples,
      echoGain: echoGain,
      clockDriftPpm: clockDriftPpm,
      leadingSilenceSamples: leadingSilenceSamples,
      randomSeed: randomSeed + _channelSeed++,
    );
    try {
      return codec.decode(channel);
    } on FormatException {
      _corruptedTransmissions++;
      return null;
    }
  }

  MfsKMode _audioMode(TransferMode mode) => switch (mode) {
    TransferMode.safe => MfsKMode.safe,
    TransferMode.normal => MfsKMode.normal,
    TransferMode.fast => MfsKMode.fast,
  };
}
