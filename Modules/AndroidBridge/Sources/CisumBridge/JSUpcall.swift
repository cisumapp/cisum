#if os(Android)
import Foundation
import SwiftJavaJNICore
import YouTubeSDK

/// Swift → Kotlin: `aaravgupta.cisum.swift.SwiftJS.evaluate(script: String): String?`, a hidden
/// WebView that has YouTube's EJS solver preloaded. Android has no JavaScriptCore.
///
/// ponytail: blocks the calling Swift thread on a WebView round trip through the UI thread.
/// Fine for the handful of challenge solves per stream; swap for an in-process engine if it shows up.
private nonisolated(unsafe) var jsClass: jclass?
private nonisolated(unsafe) var jsEvaluate: jmethodID?

/// Runs when Kotlin calls `System.loadLibrary("CisumBridge")`. Class lookups must happen here:
/// a native thread attached later only sees the system class loader, not the app's classes.
@_cdecl("JNI_OnLoad")
public func JNI_OnLoad(_ vm: UnsafeMutablePointer<JavaVM?>, _ reserved: UnsafeMutableRawPointer?) -> jint {
    javaVM = vm
    var rawEnv: UnsafeMutableRawPointer?
    guard vm.pointee!.pointee.GetEnv(vm, &rawEnv, jint(JNI_VERSION_1_6)) == JNI_OK,
          let env = rawEnv?.assumingMemoryBound(to: JNIEnv?.self)
    else { return JNI_VERSION_1_6 }
    let jni = env.pointee!.pointee

    if let local = jni.FindClass(env, "aaravgupta/cisum/swift/SwiftJS") {
        jsClass = jni.NewGlobalRef(env, local)
        jsEvaluate = jni.GetStaticMethodID(env, jsClass, "evaluate", "(Ljava/lang/String;)Ljava/lang/String;")
        YouTubeJavaScript.evaluator = { evaluateInWebView($0) }
    } else {
        jni.ExceptionClear(env) // app without SwiftJS: challenges just stay unsolved
    }
    return JNI_VERSION_1_6
}

private func evaluateInWebView(_ script: String) -> String? {
    guard let jsClass, let jsEvaluate else { return nil }
    return withAttachedEnv { env -> String? in
        let jni = env.pointee!.pointee
        guard let jScript = javaString(env, script) else { return nil }
        defer { jni.DeleteLocalRef(env, jScript) }
        var arg = jvalue(l: jScript)
        let result = jni.CallStaticObjectMethodA(env, jsClass, jsEvaluate, &arg)
        if jni.ExceptionCheck(env) == JNI_TRUE { jni.ExceptionClear(env); return nil }
        guard let result else { return nil }
        defer { jni.DeleteLocalRef(env, result) }
        return swiftString(env, result)
    }
}
#endif
