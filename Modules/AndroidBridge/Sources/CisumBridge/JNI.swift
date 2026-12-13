#if os(Android)
import BridgeCore
import Foundation
import SwiftJavaJNICore

// MARK: - Kotlin → Swift

/// Kotlin: `SwiftBridge.nativeCallAsync(method, argsJson, callback): Long`.
///
/// Starts the call as a Swift Task and returns at once with a handle for `nativeCancel`. The
/// result arrives on `callback.onResult(json: String?, error: String?)` from a Swift thread; Kotlin
/// resumes its coroutine there. Nothing blocks: no Kotlin thread waits on the network.
@_cdecl("Java_aaravgupta_cisum_swift_SwiftBridge_nativeCallAsync")
public func nativeCallAsync(
    _ env: UnsafeMutablePointer<JNIEnv?>,
    _ this: jobject?,
    _ method: jstring?,
    _ argsJson: jstring?,
    _ callback: jobject?
) -> jlong {
    let jni = env.pointee!.pointee
    let name = swiftString(env, method)
    let args = (try? JSONSerialization.jsonObject(with: Data(swiftString(env, argsJson).utf8))) as? [String: String] ?? [:]
    guard let callback, let cls = jni.GetObjectClass(env, callback),
          let onResult = jni.GetMethodID(env, cls, "onResult", "(Ljava/lang/String;Ljava/lang/String;)V"),
          let target = jni.NewGlobalRef(env, callback)
    else { return 0 }
    jni.DeleteLocalRef(env, cls)

    let reply = Callback(target: target, method: onResult)
    let id = Calls.shared.start {
        let result: (String?, String?)
        do { result = (try await Bridge.call(name, args), nil) } catch is CancellationError {
            result = (nil, "cancelled")
        } catch { result = (nil, "\(error)") }
        reply.deliver(result.0, result.1)
    }
    return jlong(id)
}

/// Kotlin: `SwiftBridge.nativeCancel(handle)`, from `invokeOnCancellation`.
@_cdecl("Java_aaravgupta_cisum_swift_SwiftBridge_nativeCancel")
public func nativeCancel(_ env: UnsafeMutablePointer<JNIEnv?>, _ this: jobject?, _ handle: jlong) {
    Calls.shared.cancel(Int64(handle))
}

/// The in-flight Tasks, by handle, so a cancelled coroutine cancels its Swift work.
private final class Calls: @unchecked Sendable {
    static let shared = Calls()
    private let lock = NSLock()
    private var next: Int64 = 1
    private var tasks: [Int64: Task<Void, Never>] = [:]

    func start(_ work: @escaping @Sendable () async -> Void) -> Int64 {
        lock.lock(); let id = next; next += 1; lock.unlock()
        let task = Task { [weak self] in
            await work()
            self?.finish(id)
        }
        lock.lock(); tasks[id] = task; lock.unlock()
        return id
    }

    func cancel(_ id: Int64) { lock.lock(); let t = tasks[id]; lock.unlock(); t?.cancel() }
    private func finish(_ id: Int64) { lock.lock(); tasks[id] = nil; lock.unlock() }
}

/// A global ref to the Kotlin callback, used once from whichever thread the Task ends on.
private final class Callback: @unchecked Sendable {
    let target: jobject
    let method: jmethodID
    init(target: jobject, method: jmethodID) { self.target = target; self.method = method }

    func deliver(_ json: String?, _ error: String?) {
        _ = withAttachedEnv { env -> Void in
            let jni = env.pointee!.pointee
            let j = json.flatMap { javaString(env, $0) }
            let e = error.flatMap { javaString(env, $0) }
            var args = [jvalue(l: j), jvalue(l: e)]
            jni.CallVoidMethodA(env, target, method, &args)
            if jni.ExceptionCheck(env) == JNI_TRUE { jni.ExceptionClear(env) }
            if let j { jni.DeleteLocalRef(env, j) }
            if let e { jni.DeleteLocalRef(env, e) }
            jni.DeleteGlobalRef(env, target)
        }
    }
}

// MARK: - Shared JNI helpers

nonisolated(unsafe) var javaVM: UnsafeMutablePointer<JavaVM?>?

/// Runs `body` with a JNIEnv for the current thread, attaching it for the call if needed and
/// detaching after: Dispatch retires idle threads, and a thread that exits attached aborts the VM.
func withAttachedEnv<T>(_ body: (UnsafeMutablePointer<JNIEnv?>) -> T?) -> T? {
    guard let vm = javaVM else { return nil }
    let invoke = vm.pointee!.pointee
    var rawEnv: UnsafeMutableRawPointer?
    var attached = false
    if invoke.GetEnv(vm, &rawEnv, jint(JNI_VERSION_1_6)) == JNI_EDETACHED {
        var newEnv: UnsafeMutablePointer<JNIEnv?>?
        guard invoke.AttachCurrentThread(vm, &newEnv, nil) == JNI_OK else { return nil }
        rawEnv = UnsafeMutableRawPointer(newEnv)
        attached = true
    }
    defer { if attached { _ = invoke.DetachCurrentThread(vm) } }
    guard let env = rawEnv?.assumingMemoryBound(to: JNIEnv?.self) else { return nil }
    return body(env)
}

/// UTF-16 both ways, not the *UTF* JNI calls: those use modified UTF-8 and mangle emoji.
func swiftString(_ env: UnsafeMutablePointer<JNIEnv?>, _ s: jstring?) -> String {
    let jni = env.pointee!.pointee
    guard let s, let chars = jni.GetStringChars(env, s, nil) else { return "" }
    defer { jni.ReleaseStringChars(env, s, chars) }
    return String(utf16CodeUnits: chars, count: Int(jni.GetStringLength(env, s)))
}

func javaString(_ env: UnsafeMutablePointer<JNIEnv?>, _ s: String) -> jstring? {
    let units = Array(s.utf16)
    return env.pointee!.pointee.NewString(env, units, jsize(units.count))
}
#endif
