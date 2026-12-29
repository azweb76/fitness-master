import SwiftUI

/// Draws whichever game is being played.
enum GameScene {
    static func draw(_ game: any PowerGame, in context: GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        switch game {
        case let game as ExpeditionGame: ExpeditionScene(game: game).draw(in: context, size: size)
        case let game as GapJumperGame: GapJumperScene(game: game).draw(in: context, size: size)
        case let game as HillClimbGame: HillClimbScene(game: game).draw(in: context, size: size)
        case let game as RocketLaunchGame: RocketLaunchScene(game: game).draw(in: context, size: size)
        case let game as ZombieChaseGame: ZombieChaseScene(game: game).draw(in: context, size: size)
        case let game as LongshipGame: LongshipScene(game: game).draw(in: context, size: size)
        case let game as SlalomGame: SlalomScene(game: game).draw(in: context, size: size)
        default: break
        }
    }
}
