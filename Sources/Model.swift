import SwiftUI

final class Monitor: ObservableObject {
    @Published var summary: Summary?
    @Published var rows: [Connection] = []
    @Published var error: String?
    var needsRows = false
    private var busy = false
    private let queue = DispatchQueue(label:"cn.arbin.ClashPulse.read", qos:.utility)
    private var meter = Meter()
    private var timer: Timer?

    func start() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval:2,repeats:true) { [weak self] _ in self?.poll() }
        timer?.tolerance = 0.2
    }
    func poll() {
        guard !busy else { return }
        busy = true
        queue.async {
            let sample: Sample?
            let issue: String?
            do { sample = try Sample.fetch(); issue = nil }
            catch is DecodingError { sample = nil; issue = "暂时无法解析这个版本的连接数据。" }
            catch { sample = nil; issue = "未连上本机 Clash Verge，请检查内核是否正在运行。" }
            let summary = self.meter.update(sample)
            DispatchQueue.main.async {
                self.busy = false
                self.summary = summary
                self.error = issue
                self.rows = self.needsRows ? (sample?.rows ?? []) : []
            }
        }
    }
}
