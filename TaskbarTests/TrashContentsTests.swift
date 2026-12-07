import Testing
@testable import Taskbar

struct TrashContentsTests {
  @Test func isEmptyWhenTrashHasNoEntries() {
    #expect(TrashContents.isEmpty(entryCount: 0, hasFinderSettingsFile: false))
  }

  @Test func isEmptyWhenOnlyFinderSettingsFileIsLeft() {
    #expect(TrashContents.isEmpty(entryCount: 1, hasFinderSettingsFile: true))
  }

  @Test func isNotEmptyWhenTheOnlyEntryIsAnItem() {
    #expect(!TrashContents.isEmpty(entryCount: 1, hasFinderSettingsFile: false))
  }

  @Test func isNotEmptyWhenItemsSitBesideFinderSettingsFile() {
    #expect(!TrashContents.isEmpty(entryCount: 2, hasFinderSettingsFile: true))
  }
}
