import ActivityKit
import SwiftUI
import WidgetKit

/// De lopende timer op het vergrendelscherm en in het eiland: klant, case en de klok die doorloopt. Tikken opent Tijd.
struct TimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerActivityAttributes.self) { context in
            HStack(spacing: 14) {
                dot(size: 40, icon: 17)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.client).font(W.text(13, .semibold)).foregroundStyle(W.runningDot).lineLimit(1)
                    if !context.state.title.isEmpty {
                        Text(context.state.title).font(W.text(16, .semibold)).foregroundStyle(.white).lineLimit(2)
                    }
                    if context.state.others > 0 {
                        Text("+\(context.state.others)").font(W.text(12, .medium)).foregroundStyle(.white.opacity(0.6))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                clock(context.state, size: 30)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .activityBackgroundTint(.black.opacity(0.78))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(W.timeURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { dot(size: 34, icon: 15).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.trailing) { clock(context.state, size: 24).padding(.trailing, 4) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(context.state.client).font(W.text(12, .semibold)).foregroundStyle(W.runningDot)
                        Text(context.state.title).font(W.text(15, .semibold)).foregroundStyle(.white)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: "timer").foregroundStyle(W.runningDot)
            } compactTrailing: {
                clock(context.state, size: 14).frame(maxWidth: 58)
            } minimal: {
                Image(systemName: "timer").foregroundStyle(W.runningDot)
            }
            .widgetURL(W.timeURL)
            .keylineTint(W.runningDot)
        }
    }

    private func dot(size: CGFloat, icon: CGFloat) -> some View {
        Image(systemName: "timer").font(.system(size: icon, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size).background(Circle().fill(W.runningDot))
    }

    /// De klok telt zelf door, ook als de app niet draait. Zo'n doorlopende tekst vraagt veel meer breedte dan hij nodig
    /// heeft (dan bleef er te weinig over voor de case), daarom krijgt hij die van "0:00:00".
    private func clock(_ state: TimerActivityAttributes.ContentState, size: CGFloat) -> some View {
        Text("0:00:00").hidden()
            .overlay(alignment: .trailing) {
                Text(timerInterval: state.zero...Date.distantFuture, countsDown: false)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .font(W.text(size, .semibold)).monospacedDigit()
    }
}
