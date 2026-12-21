import SwiftUI

struct ExerciseDemonstrationView: View {
    let demonstration: ExerciseDemonstration

    @State private var angleIndex = 0

    var body: some View {
        if !demonstration.angles.isEmpty {
            let angle = demonstration.angles[angleIndex]
            if demonstration.angles.count > 1 {
                Picker("Viewing angle", selection: $angleIndex) {
                    ForEach(demonstration.angles.indices, id: \.self) { index in
                        Text(demonstration.angles[index].title).tag(index)
                    }
                }
            }
            if let initialPose = angle.frames.first {
                ExerciseDemonstrationPlayer(angle: angle, initialPose: initialPose)
                    .id(angle.id)
            }
        }
    }
}

private struct ExerciseDemonstrationPlayer: View {
    let angle: ExerciseDemonstration.Angle
    let initialPose: ExerciseDemonstration.Pose

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var frameIndex = 0
    @State private var playbackStart: Date?
    @State private var pausedElapsed: Double?

    private var selectedFrame: Binding<Int> {
        Binding(get: { frameIndex }, set: { index in
            frameIndex = index
            pausedElapsed = nil
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Group {
                if let playbackStart, !reduceMotion, scenePhase == .active {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                        illustration(angle.pose(at: max(0, timeline.date.timeIntervalSince(playbackStart))))
                    }
                } else {
                    illustration(staticPose)
                }
            }
            .frame(height: 212)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: DesignTokens.cornerRadius))
            .accessibilityHidden(true)

            if angle.frames.count > 1 {
                if !reduceMotion && angle.duration > 0 {
                    Button {
                        if playbackStart == nil {
                            playbackStart = Date.now.addingTimeInterval(-(pausedElapsed ?? 0))
                        } else {
                            pausePlayback()
                        }
                    } label: {
                        if playbackStart == nil {
                            Label("Play demonstration", systemImage: "play.fill")
                        } else {
                            Label("Pause demonstration", systemImage: "pause.fill")
                        }
                    }
                    .buttonStyle(.borderless)
                    .tint(DesignTokens.accent)
                    .disabled(scenePhase != .active)
                }

                if playbackStart == nil {
                    Stepper(value: selectedFrame, in: 0...(angle.frames.count - 1)) {
                        if pausedElapsed == nil || reduceMotion {
                            Text("Position \(frameIndex + 1) of \(angle.frames.count)")
                                .accessibilityLabel("Demonstration position")
                                .accessibilityValue("\(frameIndex + 1) of \(angle.frames.count)")
                        } else {
                            Text("Browse still positions")
                        }
                    }
                }
            }
        }
        .onDisappear { pausePlayback() }
        .onChange(of: reduceMotion) {
            if reduceMotion {
                playbackStart = nil
                pausedElapsed = nil
            }
        }
        .onChange(of: scenePhase) {
            if scenePhase != .active { pausePlayback() }
        }
    }

    private var staticPose: ExerciseDemonstration.Pose {
        if let pausedElapsed, !reduceMotion {
            return angle.pose(at: pausedElapsed)
        }
        return frameIndex == 0 ? initialPose : angle.frames[frameIndex]
    }

    private func pausePlayback() {
        guard let playbackStart else { return }
        let elapsed = max(0, Date.now.timeIntervalSince(playbackStart))
        pausedElapsed = elapsed
        let phase = elapsed.truncatingRemainder(dividingBy: angle.duration) / angle.duration
        frameIndex = Int((phase * Double(angle.frames.count)).rounded()) % angle.frames.count
        self.playbackStart = nil
    }

    private func illustration(_ pose: ExerciseDemonstration.Pose) -> some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) - 2 * DesignTokens.spaceSM
            guard scale > 0 else { return }
            let origin = CGPoint(x: (size.width - scale) / 2, y: (size.height - scale) / 2)

            func point(_ point: ExerciseDemonstration.Point) -> CGPoint {
                CGPoint(x: origin.x + point.x * scale, y: origin.y + point.y * scale)
            }

            func append(_ segment: ExerciseDemonstration.Segment, to path: inout Path) {
                path.move(to: point(segment.start))
                path.addLine(to: point(segment.end))
            }

            var supports = Path()
            var rear = Path()
            var near = Path()
            for segment in pose.supports {
                append(segment, to: &supports)
            }
            for segment in pose.segments {
                if segment.isRear {
                    append(segment, to: &rear)
                } else {
                    append(segment, to: &near)
                }
            }
            context.stroke(supports, with: .color(.secondary), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            context.stroke(rear, with: .color(DesignTokens.accent.opacity(0.55)),
                           style: StrokeStyle(lineWidth: 5, lineCap: .round))
            context.stroke(near, with: .color(DesignTokens.accent), style: StrokeStyle(lineWidth: 6, lineCap: .round))

            let head = point(pose.head)
            let radius = scale * 0.038
            let headBounds = CGRect(x: head.x - radius, y: head.y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: headBounds), with: .color(DesignTokens.accent))
        }
    }
}
