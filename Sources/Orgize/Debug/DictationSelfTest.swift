import Foundation

/// `Orgize --dictation-test`: checks that the German on-device recogniser is ready (no microphone used).
enum DictationSelfTest {
    static func runIfRequested() {
        guard CommandLine.arguments.contains("--dictation-test") else { return }
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            await DictationProbe.report()
            sem.signal()
        }
        sem.wait()
        exit(0)
    }
}
