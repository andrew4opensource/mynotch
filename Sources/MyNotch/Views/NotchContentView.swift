import SwiftUI

enum HomeWidget: String, CaseIterable {
    case player, calendar, bookmarks, notes, timer, mirror

    var title: String {
        switch self {
        case .player: "Music"
        case .calendar: "Calendar"
        case .bookmarks: "Bookmarks"
        case .notes: "Notes"
        case .timer: "Timer"
        case .mirror: "Mirror"
        }
    }

    var share: CGFloat {
        switch self {
        case .player: 26.1
        case .calendar: 14.3
        case .bookmarks: 8
        case .notes: 14.3
        case .timer: 13.1
        case .mirror: 14.3
        }
    }
}

struct NotchContentView: View {
    let model: NotchModel

    var body: some View {
        switch model.tab {
        case .home:
            if model.isAddingBookmark {
                AddBookmarkView(
                    store: model.widgets.bookmarks,
                    chooseFiles: model.chooseBookmarks,
                    done: { model.isAddingBookmark = false },
                    holdOpen: { model.holdOpen(.addBookmark, $0) }
                )
            } else {
                home
            }
        case .tray:
            TrayTabView(model: model)
        case .agents:
            AgentsTabView(store: model.agents, usage: model.widgets.usage, open: model.openSession)
        case .clipboard:
            ClipboardTabView(
                store: model.widgets.clipboard,
                settings: model.settings,
                holdOpen: { model.holdOpen(.clipboardSearch, $0) }
            )
        case .teleprompter:
            TeleprompterTabView(
                store: model.teleprompter,
                play: model.playScript,
                holdOpen: { model.holdOpen(.teleprompter, $0) }
            )
        case .voice:
            VoiceTabView(model: model)
        case .record:
            RecordTabView(model: model)
        case .game:
            GameTabView(games: model.settings.shownGames, holdOpen: { model.holdOpen(.game, $0) })
        }
    }

    private var home: some View {
        let widgets = model.settings.shownWidgets
        return GeometryReader { proxy in
            let total = widgets.reduce(0) { $0 + $1.share }
            HStack(spacing: 0) {
                ForEach(widgets, id: \.self) { item in
                    widget(item)
                        .frame(width: proxy.size.width * item.share / total)
                        .overlay(alignment: .leading) {
                            if item != widgets.first {
                                Rectangle()
                                    .fill(.separator)
                                    .frame(width: 1)
                            }
                        }
                }
            }
        }
        .padding(.vertical, 14)
    }

    @ViewBuilder private func widget(_ item: HomeWidget) -> some View {
        switch item {
        case .player:
            PlayerWidget(music: model.music)
        case .calendar:
            CalendarWidget(store: model.calendar)
        case .bookmarks:
            BookmarksWidget(
                store: model.widgets.bookmarks,
                open: model.openBookmark,
                add: { model.isAddingBookmark = true }
            )
        case .notes:
            NotesWidget(
                store: model.widgets.notes,
                textSize: model.settings.notesTextSize,
                holdOpen: { model.holdOpen(.notes, $0) }
            )
        case .timer:
            TimerWidget(store: model.widgets.timer)
        case .mirror:
            MirrorWidget(
                mirror: model.widgets.mirror,
                shape: model.settings.mirrorShape,
                viewerID: model.viewerID,
                requestAccess: model.requestCameraAccess
            )
        }
    }
}
