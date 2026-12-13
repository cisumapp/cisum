#if os(Android)
import CAndroidLooper
import SwiftJavaJNICore

// libdispatch's main-queue hooks, exported for CoreFoundation's run loop. On Android nothing calls
// them, so work sent to the main queue (every `@MainActor` hop) waits forever. The port is an
// eventfd that becomes readable when the main queue has work.
@_silgen_name("_dispatch_get_main_queue_port_4CF")
private func dispatchMainQueuePort() -> Int32

@_silgen_name("_dispatch_main_queue_callback_4CF")
private func dispatchMainQueueCallback(_ message: UnsafeMutableRawPointer?)

/// Kotlin: `SwiftBridge.nativeAttachMainLooper()`, once, on the main thread.
///
/// Watches the main queue's eventfd from the main thread's `Looper` and drains the queue when it
/// fires, so `@MainActor` code (the same view models and queue iOS runs) executes on Android's main
/// thread, interleaved with the UI like any other main-thread message.
@_cdecl("Java_aaravgupta_cisum_swift_SwiftBridge_nativeAttachMainLooper")
public func nativeAttachMainLooper(_ env: UnsafeMutablePointer<JNIEnv?>, _ this: jobject?) -> jboolean {
    guard let looper = ALooper_forThread() else { return jboolean(JNI_FALSE) }
    let added = ALooper_addFd(looper, dispatchMainQueuePort(), Int32(ALOOPER_POLL_CALLBACK),
                              Int32(ALOOPER_EVENT_INPUT), { fd, _, _ in
        // Clear the eventfd's counter, then run whatever is queued.
        var counter: UInt64 = 0
        _ = read(fd, &counter, MemoryLayout<UInt64>.size)
        dispatchMainQueueCallback(nil)
        return 1 // keep watching
    }, nil)
    return jboolean(added == 1 ? JNI_TRUE : JNI_FALSE)
}
#endif
