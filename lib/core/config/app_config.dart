/// Static application configuration. Exposed through a Riverpod provider so
/// tests and other environments can override it.
class AppConfig {
  const AppConfig({
    this.baseUrl = 'https://dummyjson.com',
    this.pageSize = 20,
    this.searchDebounce = const Duration(milliseconds: 350),
    this.connectTimeout = const Duration(seconds: 10),
    this.receiveTimeout = const Duration(seconds: 15),
    this.remoteIsSimulated = true,
  });

  final String baseUrl;

  /// Number of contacts requested per API page and revealed per scroll step.
  final int pageSize;

  /// Quiet period after the last keystroke before a search is executed.
  final Duration searchDebounce;

  final Duration connectTimeout;
  final Duration receiveTimeout;

  /// DummyJSON acknowledges writes but never persists them, so a later GET
  /// returns the *old* data. When true, rows the user has touched locally are
  /// never overwritten (or resurrected) by data coming back from the server.
  /// Set to false for a real backend that persists writes.
  final bool remoteIsSimulated;
}
