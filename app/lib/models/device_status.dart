/// STATUS characteristic messages from docs/ble_protocol.md section 6:
///   `S,IDLE`   `S,MON`   `S,TEST,<step>,<seconds_left>`   `E,<code>`

enum DeviceState { idle, monitoring, test }

/// Steps of both tests (protocol v3). The order of each test is in test_kind.dart.
enum TestStep {
  gotoRest, rest, gotoFlex, holdFlex, gotoExt, holdExt, // flexion/extension test
  gotoEmpty, holdEmpty, gotoCup, holdCup, gotoMouth, holdMouth, // cup test
  done,
}

class DeviceStatus {
  final DeviceState state;
  final TestStep? step;   // only set when state == test
  final int secondsLeft;  // countdown for the current test step

  const DeviceStatus(this.state, {this.step, this.secondsLeft = 0});

  static const idle = DeviceStatus(DeviceState.idle);

  /// Parse one S message. Throws FormatException if it is not valid.
  factory DeviceStatus.fromProtocol(String line) {
    final p = line.trim().split(',');
    if (p.length < 2 || p[0] != 'S') {
      throw FormatException('Not a status message', line);
    }
    switch (p[1]) {
      case 'IDLE':
        return const DeviceStatus(DeviceState.idle);
      case 'MON':
        return const DeviceStatus(DeviceState.monitoring);
      case 'TEST':
        if (p.length != 4) throw FormatException('Bad TEST status', line);
        return DeviceStatus(
          DeviceState.test,
          step: _parseStep(p[2]),
          secondsLeft: int.parse(p[3]),
        );
      default:
        throw FormatException('Unknown device state', line);
    }
  }

  static TestStep _parseStep(String s) => switch (s) {
        'GOTO_REST' => TestStep.gotoRest,
        'REST' => TestStep.rest,
        'GOTO_FLEX' => TestStep.gotoFlex,
        'HOLD_FLEX' => TestStep.holdFlex,
        'GOTO_EXT' => TestStep.gotoExt,
        'HOLD_EXT' => TestStep.holdExt,
        'GOTO_EMPTY' => TestStep.gotoEmpty,
        'HOLD_EMPTY' => TestStep.holdEmpty,
        'GOTO_CUP' => TestStep.gotoCup,
        'HOLD_CUP' => TestStep.holdCup,
        'GOTO_MOUTH' => TestStep.gotoMouth,
        'HOLD_MOUTH' => TestStep.holdMouth,
        'DONE' => TestStep.done,
        _ => throw FormatException('Unknown test step', s),
      };
}

/// An E message from the device.
class DeviceError {
  final String code;
  const DeviceError(this.code);

  factory DeviceError.fromProtocol(String line) {
    final p = line.trim().split(',');
    if (p.length != 2 || p[0] != 'E') {
      throw FormatException('Not an error message', line);
    }
    return DeviceError(p[1]);
  }

  /// Plain-language text for the user.
  String get message => switch (code) {
        'BUSY' => 'Device is busy. Stop the current session first.',
        'UNKNOWN_CMD' => 'Device did not recognise the command.',
        'SENSOR' => 'Sensor not found. Check the sensor cable.',
        'POSTURE_TIMEOUT' => 'The arm did not reach the position in time. Test stopped.',
        // App-side codes (not sent by the firmware)
        'DISCONNECTED' => 'Connection to the device was lost. Go back to reconnect.',
        'NOT_CONNECTED' => 'Not connected to the device. Go back to reconnect.',
        _ => 'Device error: $code',
      };
}