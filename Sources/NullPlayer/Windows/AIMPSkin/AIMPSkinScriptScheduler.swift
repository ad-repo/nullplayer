import AppKit

/// Where and when a skin's scripts run. Skin scripts are untrusted input: a window runs them off the
/// main thread, on the AIMP queue its frames draw on (`AIMPSkinFrameScheduler.queue`), over a copy
/// of the skin's state and a snapshot of the player, and hands the main actor back only what each
/// job changed and asked for (`AIMPSkinScript.Outcome`). The main thread never waits for them.
///
/// One request is out at a time, so each starts from the state every request before it left: those
/// asked meanwhile wait, in order, and go out together when it lands (a tick waiting gives way to a
/// later tick, as only the latest is drawn). A request reads the state and the player as they stand
/// when it goes out, not when it is asked: a player read before the last outcome's change would
/// feed that change back against a state that has already seen it. Within a batch each request
/// reads the player the one before it left: what its scripts set of it reads back at once
/// (`AIMPSkinPlayerSnapshot.readBack`). The probe runs each request as
/// it asks, so what it clicks and counts is that request's.
@MainActor
final class AIMPSkinScriptScheduler {
    enum Timing: Equatable {
        /// On the AIMP queue; the outcome lands on a later turn of the main run loop.
        case background
        /// At once, before `run` returns (the probe).
        case inline
    }

    var timing = Timing.background

    typealias Job = AIMPSkinScript.Job
    typealias Outcome = AIMPSkinScript.Outcome

    /// Jobs that share one budget (a tick, the load, one pointer move over several handlers), what
    /// they read of the frame as they were asked (its clock and feedback), and what takes their
    /// outcomes, one per job, on the main actor. The host's player is set when the request goes out.
    private struct Request {
        let jobs: [Job]
        let host: AIMPSkinHostState
        let coalesces: Bool
        let done: @MainActor ([Outcome]) -> Void
    }

    private let skin: AIMPSkin
    /// The skin's state and the player as they stand: a request reads both when it goes out.
    private let snapshot: @MainActor () -> (state: AIMPSkinState, player: AIMPSkinPlayerSnapshot)
    private var running = false
    private var waiting: [Request] = []
    /// Moves on `cancel`, so an outcome of a request sent before it is dropped.
    private var generation = 0

    init(skin: AIMPSkin, snapshot: @escaping @MainActor () -> (state: AIMPSkinState, player: AIMPSkinPlayerSnapshot)) {
        self.skin = skin
        self.snapshot = snapshot
    }

    /// Runs `jobs` over `host` and hands their outcomes to `done`. `coalesces`: a request that
    /// stands for the latest of its kind (a tick), replacing one of its kind still waiting.
    func run(_ jobs: [Job], host: AIMPSkinHostState, coalesces: Bool = false, done: @escaping @MainActor ([Outcome]) -> Void) {
        guard timing == .background else {
            let now = snapshot()
            return done(AIMPSkinScript.perform(jobs, skin: skin, host: Self.host(host, player: now.player), state: now.state).outcomes)
        }
        if coalesces { waiting.removeAll(where: \.coalesces) }
        waiting.append(Request(jobs: jobs, host: host, coalesces: coalesces, done: done))
        if !running { send() }
    }

    /// Drops what is waiting and what is out: the skin is going.
    func cancel() {
        waiting = []
        generation += 1
    }

    /// The host with `player` as the one a request's scripts read: the single point where a request
    /// takes the player.
    nonisolated private static func host(_ host: AIMPSkinHostState, player: AIMPSkinPlayerSnapshot) -> AIMPSkinHostState {
        var host = host
        host.player = player
        return host
    }

    /// Sends what is waiting as one hop to the AIMP queue, each request from the state and player
    /// the one before it left there, the first from them as they stand now.
    private func send() {
        guard !waiting.isEmpty else { return }
        let requests = waiting
        waiting = []
        running = true
        let skin = skin, start = snapshot(), sent = generation
        let asked = requests.map { (jobs: $0.jobs, host: $0.host) }
        AIMPSkinFrameScheduler.queue.async { [weak self] in
            var (state, player) = start
            let outcomes = asked.map { request in
                let performed = AIMPSkinScript.perform(request.jobs, skin: skin, host: Self.host(request.host, player: player), state: state)
                (state, player) = (performed.state, performed.player)
                return performed.outcomes
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    // Still running while the outcomes land: a request one of them asks for waits
                    // until they all have, and starts from the state they leave.
                    // Checked before each: a completion that cancels drops the rest of the batch.
                    for (request, outcome) in zip(requests, outcomes) where sent == self.generation { request.done(outcome) }
                    self.running = false
                    self.send()
                }
            }
        }
    }
}
