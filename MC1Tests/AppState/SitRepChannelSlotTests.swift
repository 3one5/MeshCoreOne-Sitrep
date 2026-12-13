import Foundation
@testable import MC1
import Testing

struct SitRepChannelSlotTests {
  @Test
  func `picks the lowest free user slot and never the public slot`() {
    #expect(AppState.firstFreeUserChannelSlot(used: [0], maxChannels: 8) == 1)
    #expect(AppState.firstFreeUserChannelSlot(used: [0, 1, 2, 4], maxChannels: 8) == 3)
    #expect(AppState.firstFreeUserChannelSlot(used: [], maxChannels: 8) == 1)
  }

  @Test
  func `returns nil when every slot is taken or the radio has only Public`() {
    #expect(AppState.firstFreeUserChannelSlot(used: Set(0..<8), maxChannels: 8) == nil)
    #expect(AppState.firstFreeUserChannelSlot(used: [], maxChannels: 1) == nil)
    #expect(AppState.firstFreeUserChannelSlot(used: [], maxChannels: 0) == nil)
  }

  @Test
  func `auto-join is remembered per radio`() {
    let first = UUID()
    let second = UUID()
    #expect(AppState.sitRepAutoJoinKey(radioID: first) != AppState.sitRepAutoJoinKey(radioID: second))
  }
}
