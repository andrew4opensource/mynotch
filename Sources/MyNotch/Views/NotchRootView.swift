import SwiftUI

struct NotchRootView: View {
    let model: NotchModel

    private var showsActivity: Bool {
        !model.isOpen && !model.isCovered && model.closedActivity != nil
    }

    private var size: CGSize {
        if model.isOpen { return model.geometry.openFrame.size }
        if !showsActivity { return model.geometry.closedFrame.size }
        if model.closedActivity == .timeSensitive { return model.geometry.meetingFrame.size }
        return model.showsClosedLyrics ? model.geometry.lyricsFrame.size : model.geometry.activityFrame.size
    }

    private var shape: AnyShape {
        if model.geometry.hasNotch {
            AnyShape(NotchShape(topRadius: model.isOpen ? 14 : 6, bottomRadius: model.isOpen ? 30 : 10))
        } else {
            AnyShape(RoundedRectangle(cornerRadius: model.isOpen ? 30 : min(size.height / 2, 14), style: .continuous))
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            shape.fill(.black)
            if showsActivity {
                closedActivity
                    .frame(width: size.width, height: size.height, alignment: .top)
            }
            if model.isOpen {
                VStack(spacing: 0) {
                    NotchHeaderView(model: model)
                        .frame(height: model.geometry.headerHeight)
                    NotchContentView(model: model)
                        .frame(height: NotchGeometry.contentHeight)
                }
                .padding(.horizontal, 20)
                .frame(width: model.geometry.openFrame.width)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipShape(shape)
        .padding(.top, model.isOpen || model.geometry.hasNotch ? 0 : NotchGeometry.pillTopInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: showsActivity)
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: model.closedActivity)
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: model.showsClosedLyrics)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var closedActivity: some View {
        let notchWidth = model.geometry.hasNotch ? model.geometry.closedFrame.width : nil
        if model.closedActivity == .music {
            ClosedMusicView(
                music: model.music,
                notchWidth: notchWidth,
                barHeight: model.geometry.closedFrame.height,
                showsLyrics: model.showsClosedLyrics,
                followsAudio: model.followsAudio
            )
        } else if model.closedActivity == .recording, let started = model.widgets.voice.recordingStart {
            ClosedRecordingView(started: started, notchWidth: notchWidth)
        } else if model.closedActivity == .conversion {
            ClosedConversionView(store: model.converter, notchWidth: notchWidth)
        } else if model.closedActivity == .timeSensitive, let notice = model.widgets.timer.notice {
            ClosedTimerView(
                notice: notice,
                phase: model.widgets.timer.timer.phase,
                notchWidth: notchWidth,
                barHeight: model.geometry.closedFrame.height
            )
        } else if model.closedActivity == .timeSensitive, let meeting = model.calendar.meeting {
            ClosedMeetingView(event: meeting, notchWidth: notchWidth, barHeight: model.geometry.closedFrame.height)
        } else {
            ClosedAgentStatusView(
                agent: model.agents.activeSessions.first?.key.agent ?? "",
                state: model.agents.busiestState,
                sessionCount: model.agents.activeSessions.count,
                notchWidth: notchWidth
            )
        }
    }
}
