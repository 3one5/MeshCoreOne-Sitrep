import OSLog

extension Logger {
  /// TAK server, iTAK connections and the MeshCore ↔ TAK bridge.
  static let tak = Logger(subsystem: "com.mc1", category: "TAK")
}
