# MeshCore Sitrep Privacy Policy

_Last updated: December 13, 2026_

MeshCore Sitrep is an open-source iPhone app for MeshCore LoRa radios, based on
[MeshCore One](https://github.com/Avi0n/MeshCoreOne). This policy explains what the app does
with your information.

## 1. Summary

- There are no accounts or sign-ups, and the app asks for no email address or phone number.
- The app has no analytics, advertising, tracking or advertising identifiers.
- The developer does not run any servers for the app and does not receive, store or sell
  your personal information.
- Your messages, contacts and settings stay on your iPhone. Anything you send goes out over
  the MeshCore radio network, not the internet.

## 2. Data stored on your device

Messages, contacts and nodes, channels, SitRep reports, teammates' shared positions, network
and diagnostic data (such as paths, logs and telemetry), downloaded offline maps and app
settings are stored only on your iPhone. You can delete them in the app, and deleting the app
erases them. They may be included in your own iCloud or computer backups of your iPhone,
which Apple handles under its own privacy policy.

## 3. Data sent over the mesh

What you send (messages, reactions, adverts, SitRep reports, shared positions and node
commands) is transmitted by your MeshCore radio over the mesh, where other people's radios and
repeaters relay it. The developer cannot see or control this traffic.

- Direct messages and private channels are encrypted; only people with the key can read them.
- The Public channel and #hashtag channels (such as #sitrep) can be read by anyone who joins
  them.
- Adverts are not encrypted. If you include your location in your adverts, anyone on the mesh
  can see it.

## 4. Location

Location is optional and is used only for features you turn on:

- **Showing your position** on the map and sorting contacts by distance, on your iPhone.
- **Adverts:** if you turn on location sharing, your position is included in your public
  adverts.
- **SitRep reports:** when you send a report, it includes the grid square you choose (from
  your GPS or typed in), at the precision you pick.
- **Team tracking:** if you choose a team channel and turn on Share My Position, your GPS
  position is sent on that channel according to your distance and timing settings. While
  sharing is on, the app uses location in the background so updates continue with the app
  closed, and iOS shows its location indicator. Use a private channel to keep your position to
  your team; the app warns you if the channel is Public or a #hashtag channel.

Your location is never sent to the developer or to any analytics service.

## 5. Bluetooth and local network

Bluetooth and, where used, your local network connect the app to your MeshCore radio. No data
from them is collected or shared.

## 6. Notifications

If you allow notifications, alerts for new messages are created on your iPhone. If push
notifications are used, Apple issues and delivers them through its push service; the developer
does not use them to identify or track you.

## 7. Internet services the app contacts

The app works without the internet, but some features use these services when you are online.
They receive your IP address and the request, as any website would:

- **Map tiles:** OpenFreeMap (street maps), OpenTopoMap (topographic maps) and Esri (satellite
  imagery), when you view the map or download offline maps. The requested map area reveals
  roughly where you are looking.
- **Elevation:** Open-Meteo, when you use the Line of Sight tool, receives the coordinates
  being checked.
- **Link previews:** if link previews are on, the app fetches web links that appear in
  messages to show a preview, so those sites see the request.
- **Link safety lists:** the app downloads public lists of known malicious websites to warn you
  about dangerous links. Nothing about you is sent.
- **Translation:** message translation uses Apple's Translation framework.
- **Apple:** distribution through TestFlight or the App Store, and any purchases, are handled
  by Apple. TestFlight shares crash reports and the feedback you choose to send with the
  developer.

## 8. What the app does not collect

No names, contact details, payment details, browsing history, advertising identifiers or usage
analytics are collected by the developer.

## 9. Children

The app is not directed at children and does not knowingly collect personal information from
anyone, including children under 13.

## 10. Changes to this policy

Changes will be published at this address with a new "Last updated" date. The full history is
visible in the project's GitHub repository.

## 11. Contact

Questions about privacy can be raised as an issue at
<https://github.com/3one5/MeshCoreOne-Sitrep/issues>.
