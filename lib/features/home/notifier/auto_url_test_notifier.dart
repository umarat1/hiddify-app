import 'dart:async';

import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/proxy/active/active_proxy_notifier.dart';
import 'package:hiddify/features/proxy/data/proxy_data_providers.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Allowed auto URL-test intervals in seconds (default 3s).
const kAutoUrlTestIntervals = <int>[1, 3, 5, 10];
const kDefaultAutoUrlTestIntervalSeconds = 3;
const kUrlTestTimeout = Duration(seconds: 8);

/// Immutable state for the Cloud Glass Home URL-test scheduler.
class AutoUrlTestState {
  const AutoUrlTestState({
    this.enabled = false,
    this.intervalSeconds = kDefaultAutoUrlTestIntervalSeconds,
    this.isTesting = false,
    this.lastTimedOut = false,
    this.pausedByLifecycle = false,
    this.lastTestedAt,
  });

  final bool enabled;
  final int intervalSeconds;
  final bool isTesting;
  final bool lastTimedOut;
  final bool pausedByLifecycle;
  final DateTime? lastTestedAt;

  AutoUrlTestState copyWith({
    bool? enabled,
    int? intervalSeconds,
    bool? isTesting,
    bool? lastTimedOut,
    bool? pausedByLifecycle,
    DateTime? lastTestedAt,
  }) => AutoUrlTestState(
    enabled: enabled ?? this.enabled,
    intervalSeconds: intervalSeconds ?? this.intervalSeconds,
    isTesting: isTesting ?? this.isTesting,
    lastTimedOut: lastTimedOut ?? this.lastTimedOut,
    pausedByLifecycle: pausedByLifecycle ?? this.pausedByLifecycle,
    lastTestedAt: lastTestedAt ?? this.lastTestedAt,
  );
}

/// Callback that executes a single real core URL-test for the active profile.
/// Returns `true` if the test call completed without error, `false` on failure.
typedef UrlTestRunner = Future<bool> Function();

/// Scheduler for periodic & manual URL-test checks on the active connected profile.
///
/// Guarantees:
/// - Bounded concurrency (at most 1 in-flight test cycle; no overlapping runs).
/// - Per-test timeout ([timeout]).
/// - Automatic pause when the screen is hidden or the app moves to background.
/// - Clean disposal of timers.
/// - Never reconnects or switches the active VPN tunnel.
class AutoUrlTestController extends Notifier<AutoUrlTestState> {
  AutoUrlTestController({this.runnerOverride, this.timeout = kUrlTestTimeout});

  final UrlTestRunner? runnerOverride;
  final Duration timeout;

  Timer? _timer;
  bool _inFlight = false;
  bool _disposed = false;

  @override
  AutoUrlTestState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _cancelTimer();
    });
    return const AutoUrlTestState();
  }

  void setEnabled(bool enabled) {
    if (state.enabled == enabled) return;
    state = state.copyWith(enabled: enabled);
    if (enabled && !state.pausedByLifecycle) {
      _scheduleNext(immediate: true);
    } else {
      _cancelTimer();
    }
  }

  void setIntervalSeconds(int seconds) {
    if (!kAutoUrlTestIntervals.contains(seconds) || state.intervalSeconds == seconds) {
      return;
    }
    state = state.copyWith(intervalSeconds: seconds);
    if (state.enabled && !state.pausedByLifecycle) {
      _scheduleNext(immediate: false);
    }
  }

  /// Pauses periodic checks when the screen loses visibility or the app goes to background.
  void setLifecyclePaused(bool paused) {
    if (state.pausedByLifecycle == paused) return;
    state = state.copyWith(pausedByLifecycle: paused);
    if (paused) {
      _cancelTimer();
    } else if (state.enabled) {
      _scheduleNext(immediate: false);
    }
  }

  /// Triggers a single manual URL-test for the active connected profile.
  /// No-op if a test is already running (strict non-overlapping guard).
  Future<void> runOnce() async {
    if (_inFlight || _disposed) return;

    // Only test when connected (unless overridden in unit tests).
    if (runnerOverride == null && !ref.read(serviceRunningProvider)) {
      return;
    }

    _inFlight = true;
    state = state.copyWith(isTesting: true, lastTimedOut: false);

    var timedOut = false;
    try {
      final runner = runnerOverride ?? _defaultCoreUrlTest;
      await runner().timeout(timeout);
    } on TimeoutException {
      timedOut = true;
    } catch (_) {
      timedOut = true;
    } finally {
      _inFlight = false;
      if (!_disposed) {
        state = state.copyWith(isTesting: false, lastTimedOut: timedOut, lastTestedAt: DateTime.now());
        if (state.enabled && !state.pausedByLifecycle) {
          _scheduleNext(immediate: false);
        }
      }
    }
  }

  Future<bool> _defaultCoreUrlTest() async {
    final activeProxy = ref.read(activeProxyNotifierProvider).asData?.value;
    final tag = activeProxy?.tag ?? '';
    final repo = ref.read(proxyRepositoryProvider);
    final res = await repo.urlTest(tag).run();
    return res.isRight();
  }

  void _scheduleNext({required bool immediate}) {
    _cancelTimer();
    if (_disposed || !state.enabled || state.pausedByLifecycle) return;
    if (immediate) {
      unawaited(runOnce());
      return;
    }
    _timer = Timer(Duration(seconds: state.intervalSeconds), () {
      if (_disposed || !state.enabled || state.pausedByLifecycle) return;
      unawaited(runOnce());
    });
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }
}

final autoUrlTestProvider = NotifierProvider<AutoUrlTestController, AutoUrlTestState>(AutoUrlTestController.new);
