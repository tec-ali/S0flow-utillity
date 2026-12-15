import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ScooterWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ResetLiveActivity()
    }
}

private func countdown(_ s: ResetAttributes.ContentState) -> some View {
    let end = max(s.resetAt, Date().addingTimeInterval(1))
    return Text(timerInterval: Date()...end, countsDown: true)
        .monospacedDigit()
}

private func headline(_ s: ResetAttributes.ContentState) -> String {
    if s.done { return s.de ? "Limit zurückgesetzt" : "Limit reset" }
    return s.de ? "Limit wird zurückgesetzt" : "Limit resets soon"
}

struct ResetLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ResetAttributes.self) { ctx in
            HStack(spacing: 14) {
                Image(systemName: ctx.state.done ? "checkmark.circle.fill" : "timer")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline(ctx.state)).font(.headline)
                    Text("\(ctx.attributes.scooterName) · \(ctx.state.limit) km/h")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if !ctx.state.done {
                    countdown(ctx.state)
                        .font(.system(size: 34, weight: .bold))
                        .frame(maxWidth: 90, alignment: .trailing)
                }
            }
            .padding(16)
            .activityBackgroundTint(Color.black.opacity(0.85))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: ctx.state.done ? "checkmark.circle.fill" : "timer")
                        .foregroundColor(.green)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(headline(ctx.state)).font(.headline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !ctx.state.done {
                        countdown(ctx.state).font(.title2.bold()).frame(maxWidth: 70)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("\(ctx.attributes.scooterName) · \(ctx.state.limit) km/h")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            } compactLeading: {
                Image(systemName: ctx.state.done ? "checkmark.circle.fill" : "timer").foregroundColor(.green)
            } compactTrailing: {
                if ctx.state.done {
                    Text("\(ctx.state.limit)")
                } else {
                    countdown(ctx.state).frame(maxWidth: 44)
                }
            } minimal: {
                Image(systemName: "timer").foregroundColor(.green)
            }
        }
    }
}
