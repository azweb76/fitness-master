import SwiftUI

/// A square card to post: a record or a weekly summary, with the app's name.
struct ShareCardView: View {
    var eyebrow: String
    var headline: String
    var value: String
    var lines: [String] = []
    var symbol: String = "trophy.fill"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(eyebrow.uppercased(), systemImage: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
            Text(headline)
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            Text(value)
                .font(.system(size: 64, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            ForEach(lines, id: \.self) { line in
                Text(line).font(.system(size: 20, weight: .medium)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
            }
            Spacer(minLength: 0)
            HStack {
                Image(systemName: "figure.strengthtraining.traditional")
                Text("Arizona Fit").font(.system(size: 20, weight: .bold))
            }
            .foregroundStyle(.white.opacity(0.9))
        }
        .padding(32)
        .frame(width: 540, height: 540, alignment: .topLeading)
        .background(
            LinearGradient(colors: [Color(red: 0.85, green: 0.33, blue: 0.16), Color(red: 0.55, green: 0.12, blue: 0.35)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }
}

/// A toolbar button that renders the card to an image and opens the share sheet.
struct ShareCardButton: View {
    let card: ShareCardView
    @State private var image: Image?

    var body: some View {
        Group {
            if let image {
                ShareLink(item: image, preview: SharePreview(card.headline, image: image)) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share")
            } else {
                ProgressView()
            }
        }
        .task(id: card.headline + card.value) { render() }
    }

    @MainActor
    private func render() {
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        if let uiImage = renderer.uiImage { image = Image(uiImage: uiImage) }
    }
}
