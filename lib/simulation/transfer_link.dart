import '../protocol/frame.dart';
import '../protocol/transfer.dart';

typedef TransferFrameDropRule = bool Function(SoundFrame frame, int attempt);

class SimulatedTransferLink implements TransferLink {
  SimulatedTransferLink({
    required this.receiver,
    this.returnChannelAvailable = true,
    this.dropFrame,
    this.dropResponse,
  });

  final TransferReceiver receiver;
  final bool returnChannelAvailable;
  final TransferFrameDropRule? dropFrame;
  final TransferFrameDropRule? dropResponse;
  final List<SoundFrame> _responses = [];
  final List<SoundFrame> _transmittedFrames = [];
  final List<TransferMode> _modeChanges = [];

  int _transmissionCount = 0;
  int _responseCount = 0;
  TransferMode? currentMode;

  List<SoundFrame> get transmittedFrames =>
      List<SoundFrame>.unmodifiable(_transmittedFrames);

  List<TransferMode> get modeChanges =>
      List<TransferMode>.unmodifiable(_modeChanges);

  @override
  Future<void> setMode(TransferMode mode) async {
    currentMode = mode;
    _modeChanges.add(mode);
  }

  @override
  Future<void> transmit(SoundFrame frame) async {
    _transmissionCount++;
    _transmittedFrames.add(frame);
    if (dropFrame?.call(frame, _transmissionCount) ?? false) return;

    final response = receiver.handleFrame(frame);
    _responseCount++;
    if (!returnChannelAvailable ||
        (dropResponse?.call(response, _responseCount) ?? false)) {
      return;
    }
    _responses.add(response);
  }

  @override
  Future<SoundFrame?> receiveResponse(Duration timeout) async {
    if (_responses.isNotEmpty) return _responses.removeAt(0);
    if (timeout <= Duration.zero) return null;
    await Future<void>.delayed(timeout);
    if (_responses.isEmpty) return null;
    return _responses.removeAt(0);
  }
}
