# MC1TAK

A local TAK server that lets iTAK, ATAK or WinTAK on the same phone connect to MeshCore
Sitrep. It listens on `127.0.0.1:8089` only, with mutual TLS, and the app bridges MeshCore
traffic through the small public API in `TAKServer.swift`.

Most of this package is adapted from the TAK server in
[Meshtastic-Apple](https://github.com/meshtastic/Meshtastic-Apple), licensed under the GNU
General Public License v3.0: `CoTMessage`, `CoTXMLParser`, `TAKConnection`,
`TAKCertificateGenerator`, `TAKCertificateManager` and `TAKDataPackageGenerator`. Each file
keeps its original authorship notice and lists what was changed. The Meshtastic radio packet
handling was removed; `TAKServer.swift` replaces Meshtastic's `TAKServerManager`.

The package builds in Swift 5 language mode, matching the code it was adapted from.
