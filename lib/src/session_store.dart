/// An app-owned store for credentials.
///
/// Persist the value as one atomic record in an OS-backed secure store. Treat
/// the key as opaque. A null write deletes the record. A failed write must
/// throw. Use one active client per key across instances and isolates.
abstract interface class AnythinkSessionStore {
  /// Reads the opaque session record for [key]. Returns null when absent.
  Future<String?> read(String key);

  /// Atomically replaces the opaque session value or deletes it when null.
  Future<void> write(String key, String? value);
}

/// In-process storage. Each instance has its own lifetime and set of sessions.
final class MemorySessionStore implements AnythinkSessionStore {
  /// Creates an empty in-memory session store.
  ///
  /// Reuse the instance to restore a session within the same process.
  MemorySessionStore();

  final _values = <String, String>{};

  /// Reads a value from this instance, or returns null if the key is absent.
  @override
  Future<String?> read(String key) async => _values[key];

  /// Replaces a value in this instance. A null value removes the key.
  @override
  Future<void> write(String key, String? value) async {
    if (value == null) {
      _values.remove(key);
    } else {
      _values[key] = value;
    }
  }
}
