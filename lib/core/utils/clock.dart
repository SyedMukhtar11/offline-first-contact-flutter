import 'dart:math';

/// Injectable time source so backoff logic is deterministic in tests.
typedef Clock = DateTime Function();

/// Injectable id source for locally created contacts.
typedef IdGenerator = String Function();

final Random _random = Random();

/// Collision-resistant id for contacts created on the device (`l` prefix keeps
/// them visually distinct from server-originated `r<id>` rows).
String generateLocalId() {
  final micros = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final salt = _random.nextInt(1 << 32).toRadixString(36);
  return 'l$micros$salt';
}
