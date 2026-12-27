import Foundation
import MusicKit

let ids = ["1239489061", "1239489062", "1239489064", "1239489065", "1239489067", "1239489069", "1239489581", "1239489584", "1239489599",
           "1239489607", "1239489609", "1239489610", "1239489762", "1239489763", "1239489765", "1239489768", "1239489769", "1239489770"]
let player = ApplicationMusicPlayer.shared

typealias Go = @MainActor () async throws -> Void
let simply: Go = { try await player.play() }

func attempt(_ name: String, _ make: () -> ApplicationMusicPlayer.Queue, _ want: String, _ before: String?, _ go: Go) async {
    player.queue = make()
    var said = "ok"
    let t = Date()
    do { try await go() } catch {
        let e = error as NSError
        said = "\(e.domain) \(e.code)"
    }
    let took = Int(Date().timeIntervalSince(t) * 1000)
    try? await Task.sleep(for: .seconds(1.5))
    var now = "none"
    if case .song(let s)? = player.queue.currentEntry?.item { now = s.id.rawValue }
    let moving = player.state.playbackStatus == .playing && player.playbackTime > 0.3
    print(name, moving && now == want ? "PLAYS" : "FAILS", said, "\(took)ms", now == want ? "right song" : "song \(now)", "entries \(player.queue.entries.count)")
    fflush(stdout)
    if let before, moving, now == want {
        try? await player.skipToPreviousEntry()
        try? await Task.sleep(for: .seconds(0.8))
        var back = "none"
        if case .song(let s)? = player.queue.currentEntry?.item { back = s.id.rawValue }
        print("   back one song:", back == before ? "right" : "WRONG")
    }
    player.pause()
    try? await Task.sleep(for: .seconds(0.5))
}

func run() async {
    print("access", MusicAuthorization.currentStatus.rawValue, "shuffle", String(describing: player.state.shuffleMode), "repeat", String(describing: player.state.repeatMode))
    guard let found = try? await MusicCatalogResourceRequest<Song>(matching: \.id, memberOf: ids.map { MusicItemID($0) }).response().items else { print("no songs"); return }
    let songs = ids.compactMap { id in found.first { $0.id.rawValue == id } }
    guard songs.count == ids.count else { print("only \(songs.count) songs"); return }
    typealias Make = ([Track], Int) -> ApplicationMusicPlayer.Queue
    let plain: Make = { t, _ in .init(for: t) }
    let named: Make = { t, i in .init(for: t, startingAt: t[i]) }
    let kinds: [(String, Make, ([Track], Int) -> Go)] = [
        ("choose, play          ", plain, { _, i in { player.queue.currentEntry = player.queue.entries[i]; try await player.play() } }),
        ("prepare, choose, play ", plain, { _, i in { try await player.prepareToPlay(); player.queue.currentEntry = player.queue.entries[i]; try await player.play() } }),
        ("named, play twice     ", named, { _, _ in { do { try await player.play() } catch { try await player.play() } } }),
        ("rest first, then front", { t, i in .init(for: Array(t[i...])) }, { t, i in {
            try await player.play()
            player.queue.entries.insert(contentsOf: t[..<i].map { .init($0) }, at: 0)
        } }),
    ]
    for (n, (name, make, go)) in (kinds + kinds + kinds).shuffled().enumerated() {
        let at = 2, picked = (0..<4).map { songs[(n - at + $0 + songs.count) % songs.count] }.map { Track.song($0) }
        await attempt(name, { make(picked, at) }, picked[at].id.rawValue, picked[at - 1].id.rawValue, go(picked, at))
    }
}

Task {
    await run()
    print("done")
    exit(0)
}
RunLoop.main.run()
