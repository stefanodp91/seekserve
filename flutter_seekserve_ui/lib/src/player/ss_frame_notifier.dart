import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// A [ValueNotifier] that can change while widgets are being built: its
/// listeners are told once that frame is over, since most of them ask for a
/// build. Outside a build they are told at once, as usual.
class SsFrameNotifier<T> extends ValueNotifier<T> {
  SsFrameNotifier(super.value);

  bool _waiting = false;
  bool _disposed = false;

  @override
  void notifyListeners() {
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase != SchedulerPhase.persistentCallbacks) {
      super.notifyListeners();
      return;
    }
    if (_waiting) return;
    _waiting = true;
    scheduler.addPostFrameCallback((_) {
      _waiting = false;
      if (!_disposed) super.notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
