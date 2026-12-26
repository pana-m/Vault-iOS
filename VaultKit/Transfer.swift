import Foundation
import Combine

final class VaultTransfer: ObservableObject {
    @Published var text = "Verbinden …"
    @Published var fraction: Double?
    @Published var seconds = 0
    private var last = Date()
    private var bytes:Int64 = 0
    private var speed:Double = 0
    private var start = Date()
    func reset() {
        last = Date(); start = last; bytes = 0; speed = 0
        text = "Verbinden …"; fraction = nil; seconds = 0
    }
    func update(_ n:Int64,_ total:Int64) {
        let now = Date()
        let delta = now.timeIntervalSince(last)
        seconds = Int(now.timeIntervalSince(start))
        guard delta >= 0.35 else { return }
        let rate = Double(max(0,n-bytes))/delta
        speed = speed == 0 ? rate : (0.65*speed + 0.35*rate)
        bytes = n; last = now
        guard n > 0 else { text = "Verbinden … \(seconds) s"; return }
        func size(_ b:Int64)->String { ByteCountFormatter.string(fromByteCount:b,countStyle:.file) }
        let amount = total > 0 ? "\(size(n)) / \(size(total))" : size(n)
        fraction = total > 0 ? min(1,Double(n)/Double(total)) : nil
        let eta = speed > 1 && total > n ? " · ca. \(Int(min(86400,Double(total-n)/speed))) s" : ""
        text = amount + " · " + size(Int64(min(1e15,speed))) + "/s" + eta
    }
}

enum VaultNetwork {
    static func fetch(_ url:URL,session:URLSession,meter:VaultTransfer) async throws -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".ipa")
        let taskBox = TaskBox()
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { (continuation:CheckedContinuation<URL,Error>) in
                var request = URLRequest(url:url)
                request.timeoutInterval = 25
                request.setValue("application/octet-stream, */*", forHTTPHeaderField:"Accept")
                let receiver = Receiver(file:file,continuation:continuation)
                let transfer = URLSession(configuration:session.configuration,delegate:receiver,delegateQueue:nil)
                let task = transfer.downloadTask(with:request)
                taskBox.start(task)
                Task { @MainActor in
                    var last = Date()
                    var n:Int64 = 0
                    while task.state == .running {
                        let (current,total) = receiver.counts()
                        if current > n { n = current; last = Date() }
                        if Date().timeIntervalSince(last) > 30 { task.cancel(); break }
                        meter.update(n,total)
                        try? await Task.sleep(nanoseconds:400_000_000)
                    }
                }
            }
        },onCancel:{taskBox.cancel()})
    }
    private final class Receiver:NSObject,URLSessionDownloadDelegate,@unchecked Sendable {
        private let lock = NSLock()
        private var received:Int64 = 0
        private var total:Int64 = -1
        private let file:URL
        private let continuation:CheckedContinuation<URL,Error>
        private var outcome:Result<URL,Error>?
        init(file:URL,continuation:CheckedContinuation<URL,Error>) {
            self.file = file; self.continuation = continuation
        }
        func counts()->(Int64,Int64) {
            lock.lock(); defer {lock.unlock()}
            return (received,total)
        }
        func urlSession(_ session:URLSession,downloadTask:URLSessionDownloadTask,didWriteData bytesWritten:Int64,totalBytesWritten:Int64,totalBytesExpectedToWrite:Int64) {
            lock.lock(); defer {lock.unlock()}
            received = totalBytesWritten; total = totalBytesExpectedToWrite
        }
        func urlSession(_ session:URLSession,downloadTask:URLSessionDownloadTask,didFinishDownloadingTo location:URL) {
            outcome = Result {
                guard let http = downloadTask.response as? HTTPURLResponse, http.url?.scheme == "https" else {
                    throw VaultError(message:"Keine gültige HTTPS-Antwort.")
                }
                guard (200...299).contains(http.statusCode) else {
                    throw VaultError(message:"HTTP "+String(http.statusCode)+" · "+(http.url?.host ?? "")+". Prüfe den Link oder wähle eine andere Quelle.")
                }
                guard http.mimeType != "text/html" else { throw VaultError(message:"Die Quelle liefert eine Webseite statt einer IPA.") }
                try FileManager.default.moveItem(at:location,to:file)
                return file
            }
        }
        func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?) {
            defer { session.finishTasksAndInvalidate() }
            if let error {
                try? FileManager.default.removeItem(at:file)
                continuation.resume(throwing:error)
            } else {
                continuation.resume(with:outcome ?? .failure(VaultError(message:"Keine Datei erhalten.")))
            }
        }
    }
    private final class TaskBox: @unchecked Sendable {
        private var task: URLSessionTask?
        private var cancelled = false
        private let lock = NSLock()
        func start(_ value:URLSessionTask) {
            lock.lock(); defer {lock.unlock()}
            task = value
            if cancelled { value.cancel() } else { value.resume() }
        }
        func cancel() {
            lock.lock(); defer {lock.unlock()}
            cancelled = true; task?.cancel()
        }
    }
}
