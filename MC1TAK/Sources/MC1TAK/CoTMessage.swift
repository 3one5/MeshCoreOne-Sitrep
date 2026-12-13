//
//  CoTMessage.swift
//  MeshCore Sitrep
//
//  Adapted from Meshtastic-Apple (https://github.com/meshtastic/Meshtastic-Apple),
//  licensed under the GNU General Public License v3.0.
//  Original: Created by niccellular 12/26/25.
//  Modified for MeshCore Sitrep: removed Meshtastic radio packet handling and
//  renamed identifiers.
//

import Foundation
import CoreLocation

/// Cursor on Target (CoT) message representation
/// Handles both parsing incoming CoT XML and generating outgoing CoT XML
struct CoTMessage: Identifiable, Sendable {
  let id = UUID()

  // MARK: - Core CoT Event Attributes

  /// Unique identifier for this event
  var uid: String

  /// CoT type (e.g., "a-f-G-U-C" for friendly ground unit, "b-t-f" for chat)
  var type: String

  /// Event generation time
  var time: Date

  /// Start of event validity
  var start: Date

  /// When this event becomes stale
  var stale: Date

  /// How the event was generated (e.g., "m-g" for machine GPS, "h-g-i-g-o" for human generated)
  var how: String

  // MARK: - Point Element (Location)

  /// Latitude in degrees
  var latitude: Double

  /// Longitude in degrees
  var longitude: Double

  /// Height above ellipsoid in meters
  var hae: Double

  /// Circular error in meters
  var ce: Double

  /// Linear error in meters
  var le: Double

  // MARK: - Detail Elements

  /// Contact information (callsign, endpoint)
  var contact: CoTContact?

  /// Group/team assignment
  var group: CoTGroup?

  /// Device status (battery)
  var status: CoTStatus?

  /// Movement track (speed, course)
  var track: CoTTrack?

  /// Chat message details
  var chat: CoTChat?

  /// Remarks/comments text
  var remarks: String?

  /// Raw detail XML content for elements we don't explicitly parse
  /// Used to preserve generic CoT elements (colors, shapes, labels, etc.)
  var rawDetailXML: String?

  /// The complete original `<event>...</event>` XML as received from the
  /// TAK client. Preferred over `toXML()` for the SDK compression path
  /// because `toXML()` loses shape geometry (`<link point="..."/>`
  /// vertices) that the app's parser treats as "known" elements but has
  /// no field to store.
  var sourceEventXml: String?

  // MARK: - Initialization

  init(
    uid: String,
    type: String,
    time: Date = Date(),
    start: Date = Date(),
    stale: Date = Date().addingTimeInterval(600),
    how: String = "m-g",
    latitude: Double = 0,
    longitude: Double = 0,
    hae: Double = 9999999.0,
    ce: Double = 9999999.0,
    le: Double = 9999999.0,
    contact: CoTContact? = nil,
    group: CoTGroup? = nil,
    status: CoTStatus? = nil,
    track: CoTTrack? = nil,
    chat: CoTChat? = nil,
    remarks: String? = nil,
    rawDetailXML: String? = nil
  ) {
    self.uid = uid
    self.type = type
    self.time = time
    self.start = start
    self.stale = stale
    self.how = how
    self.latitude = latitude
    self.longitude = longitude
    self.hae = hae
    self.ce = ce
    self.le = le
    self.contact = contact
    self.group = group
    self.status = status
    self.track = track
    self.chat = chat
    self.remarks = remarks
    self.rawDetailXML = rawDetailXML
  }

  // MARK: - Factory Methods

  /// Create a PLI (Position Location Information) message for a friendly ground unit
  static func pli(
    uid: String,
    callsign: String,
    latitude: Double,
    longitude: Double,
    altitude: Double = 9999999.0,
    speed: Double = 0,
    course: Double = 0,
    team: String = "Cyan",
    role: String = "Team Member",
    battery: Int = 100,
    staleMinutes: Int = 10,
    remarks: String? = nil
  ) -> CoTMessage {
    let now = Date()
    return CoTMessage(
      uid: uid,
      type: "a-f-G-U-C",
      time: now,
      start: now,
      stale: now.addingTimeInterval(TimeInterval(staleMinutes * 60)),
      how: "m-g",
      latitude: latitude,
      longitude: longitude,
      hae: altitude,
      ce: 9999999.0,
      le: 9999999.0,
      contact: CoTContact(callsign: callsign, endpoint: "0.0.0.0:4242:tcp"),
      group: CoTGroup(name: team, role: role),
      status: CoTStatus(battery: battery),
      track: CoTTrack(speed: speed, course: course),
      remarks: remarks
    )
  }

  /// Create a chat message (b-t-f type for outgoing)
  static func chat(
    senderUid: String,
    senderCallsign: String,
    message: String,
    chatroom: String = "All Chat Rooms"
  ) -> CoTMessage {
    let now = Date()
    let messageId = UUID().uuidString
    return CoTMessage(
      uid: "GeoChat.\(senderUid).\(chatroom).\(messageId)",
      type: "b-t-f",
      time: now,
      start: now,
      stale: now.addingTimeInterval(86400),
      how: "h-g-i-g-o",
      latitude: 0,
      longitude: 0,
      hae: 9999999.0,
      ce: 9999999.0,
      le: 9999999.0,
      chat: CoTChat(
        message: message,
        senderCallsign: senderCallsign,
        chatroom: chatroom
      ),
      remarks: message
    )
  }

  // MARK: - XML Generation

  /// Generate CoT XML string for transmission to TAK clients.
  ///
  /// **Important:** the output must NOT include an `<?xml ... ?>` declaration. The CoT TCP
  /// streaming protocol used by ATAK / iTAK / WinTAK is a continuous sequence of `<event>`
  /// elements concatenated together; an XML declaration is only legal at the very start
  /// of a document and the client will drop the connection as malformed the moment it
  /// sees a second declaration mid-stream.
  private static let xmlDateFormatStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: TimeZone(secondsFromGMT: 0)!)

  func toXML() -> String {
    let dateFormatter = Self.xmlDateFormatStyle

    var cot = "<event version='2.0' uid='\(uid.xmlEscaped)' "
    cot += "type='\(type)' "
    cot += "time='\(time.formatted(dateFormatter))' "
    cot += "start='\(start.formatted(dateFormatter))' "
    cot += "stale='\(stale.formatted(dateFormatter))' "
    cot += "how='\(how)'>"
    cot += "<point lat='\(latitude)' lon='\(longitude)' "
    cot += "hae='\(hae)' ce='\(ce)' le='\(le)'/>"
    cot += "<detail>"

    // Contact element
    if let contact {
      cot += "<contact endpoint='\(contact.endpoint ?? "0.0.0.0:4242:tcp")' "
      cot += "callsign='\(contact.callsign.xmlEscaped)'/>"
      cot += "<uid Droid='\(contact.callsign.xmlEscaped)'/>"
    }

    // Group element
    if let group {
      cot += "<__group role='\(group.role.xmlEscaped)' name='\(group.name.xmlEscaped)'/>"
    }

    // Status element
    if let status {
      cot += "<status battery='\(status.battery)'/>"
    }

    // Track element
    if let track {
      cot += "<track course='\(track.course)' speed='\(track.speed)'/>"
    }

    // Chat elements (for b-t-f messages)
    if let chat {
      // Derive sender UID and messageId from GeoChat UID when possible, with safe fallbacks
      let senderUid: String
      let messageId: String

      if uid.hasPrefix("GeoChat.") {
        let components = uid.split(separator: ".")
        if components.count >= 3 {
          // Expected GeoChat format: GeoChat.<senderUid>.<messageId>
          senderUid = String(components[1])
          messageId = String(components[2])
        } else {
          // Malformed GeoChat UID; fall back safely
          senderUid = uid
          messageId = uid
        }
      } else {
        // Non-GeoChat UID; use uid as both sender and stable message identifier
        senderUid = uid
        messageId = uid
      }
      cot += "<__chat parent='RootContactGroup' groupOwner='false' "
      cot += "messageId='\(messageId)' "
      cot += "chatroom='\(chat.chatroom.xmlEscaped)' id='\(chat.chatroom.xmlEscaped)' "
      cot += "senderCallsign='\(chat.senderCallsign?.xmlEscaped ?? "")'>"
      cot += "<chatgrp uid0='\(senderUid.xmlEscaped)' "
      cot += "uid1='\(chat.chatroom.xmlEscaped)' id='\(chat.chatroom.xmlEscaped)'/>"
      cot += "</__chat>"
      cot += "<link uid='\(senderUid.xmlEscaped)' type='a-f-G-U-C' relation='p-p'/>"
      cot += "<__serverdestination destinations='0.0.0.0:4242:tcp:\(senderUid.xmlEscaped)'/>"
      cot += "<remarks source='BAO.F.ATAK.\(senderUid.xmlEscaped)' "
      cot += "to='\(chat.chatroom.xmlEscaped)' "
      cot += "time='\(time.formatted(dateFormatter))'>"
      cot += "\(chat.message.xmlEscaped)</remarks>"
    } else if let remarks, !remarks.isEmpty {
      cot += "<remarks>\(remarks.xmlEscaped)</remarks>"
    }

    // Include raw detail XML for generic CoT elements (colors, shapes, labels, etc.)
    // This preserves elements we don't explicitly parse
    if let rawDetailXML, !rawDetailXML.isEmpty {
      cot += rawDetailXML
    }

    cot += "</detail></event>"

    return cot
  }
}

// MARK: - Supporting Types

/// Contact information for a CoT event
struct CoTContact: Sendable, Equatable {
  var callsign: String
  var endpoint: String?
  var phone: String?

  init(callsign: String, endpoint: String? = nil, phone: String? = nil) {
    self.callsign = callsign
    self.endpoint = endpoint
    self.phone = phone
  }
}

/// Group/team assignment for a CoT event
struct CoTGroup: Sendable, Equatable {
  /// Team color name (e.g., "Cyan", "Green", "Red")
  var name: String
  /// Role name (e.g., "Team Member", "Team Lead")
  var role: String
}

/// Device status for a CoT event
struct CoTStatus: Sendable, Equatable {
  var battery: Int
}

/// Movement track for a CoT event
struct CoTTrack: Sendable, Equatable {
  var speed: Double
  var course: Double
}

/// Chat message details for a CoT event
struct CoTChat: Sendable, Equatable {
  var message: String
  var senderCallsign: String?
  var chatroom: String

  init(message: String, senderCallsign: String? = nil, chatroom: String = "All Chat Rooms") {
    self.message = message
    self.senderCallsign = senderCallsign
    self.chatroom = chatroom
  }
}

// MARK: - String Extension for XML Escaping

extension String {
  /// Escape special XML characters
  var xmlEscaped: String {
    self.replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
      .replacingOccurrences(of: "\"", with: "&quot;")
      .replacingOccurrences(of: "'", with: "&apos;")
  }
}

// MARK: - XML Parsing

extension CoTMessage {
  /// Parse a CoT XML string into a CoTMessage
  /// - Parameter xml: The CoT XML string
  /// - Returns: Parsed CoTMessage, or nil if parsing failed
  static func parse(from xml: String) -> CoTMessage? {
    guard let data = xml.data(using: .utf8) else {
      return nil
    }

    // Use the existing CoTXMLParser class
    let parser = CoTXMLParser(data: data)
    do {
      return try parser.parse()
    } catch {
      return nil
    }
  }
}
