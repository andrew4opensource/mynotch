import Foundation
import Testing
@testable import MyNotch

@MainActor
private func freshSettings() -> (AppSettings, UserDefaults) {
    let name = "mynotch.features.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return (AppSettings(defaults: defaults), defaults)
}

private let toggleableTabs: [NotchTab] = [.tray, .agents, .clipboard, .teleprompter, .voice, .record]

@MainActor
struct FeatureVisibilityTests {
    @Test func everythingIsVisibleByDefault() {
        let (settings, _) = freshSettings()
        #expect(settings.shownWidgets == HomeWidget.allCases)
        #expect(settings.shownGames == GameID.allCases)
        #expect(settings.visibleTabs == NotchTab.allCases)
    }

    @Test func hidingTabAndGameRemovesIt() {
        let (settings, _) = freshSettings()
        settings.setShown(NotchTab.tray, false)
        settings.setShown(GameID.dino, false)
        #expect(!settings.visibleTabs.contains(.tray))
        #expect(!settings.shownGames.contains(.dino))
    }

    @Test func gamesTabHidesWhenNoGameIsShown() {
        let (settings, _) = freshSettings()
        for game in GameID.allCases { settings.setShown(game, false) }
        #expect(!settings.visibleTabs.contains(.game))
        #expect(settings.visibleTabs.contains(.home))
    }

    @Test func homeTabHidesWhenNoWidgetIsShown() {
        let (settings, _) = freshSettings()
        for widget in HomeWidget.allCases { settings.setShown(widget, false) }
        #expect(settings.shownWidgets.isEmpty)
        #expect(!settings.visibleTabs.contains(.home))
    }

    @Test func lastVisibleTabCannotBeHidden() {
        let (settings, _) = freshSettings()
        for widget in HomeWidget.allCases { settings.setShown(widget, false) }
        for game in GameID.allCases { settings.setShown(game, false) }
        for tab in toggleableTabs where tab != .tray { settings.setShown(tab, false) }
        #expect(settings.visibleTabs == [.tray])

        settings.setShown(NotchTab.tray, false)
        #expect(settings.isShown(NotchTab.tray))
        #expect(settings.visibleTabs == [.tray])
    }

    @Test func choicesPersistAcrossInstances() {
        let (settings, defaults) = freshSettings()
        settings.setShown(NotchTab.clipboard, false)
        settings.setShown(GameID.pong, false)
        settings.setShown(HomeWidget.mirror, false)

        let reloaded = AppSettings(defaults: defaults)
        #expect(!reloaded.isShown(NotchTab.clipboard))
        #expect(!reloaded.isShown(GameID.pong))
        #expect(!reloaded.isShown(HomeWidget.mirror))
        #expect(reloaded.isShown(GameID.snake))
    }

    @Test func disablingTrayTurnsOffOpenTrayOnDrag() {
        let (settings, _) = freshSettings()
        #expect(settings.interactionConfiguration.openTrayOnDrag)
        settings.setShown(NotchTab.tray, false)
        #expect(!settings.interactionConfiguration.openTrayOnDrag)
    }
}
