#if os(Android)
/// Foundation on Android has no `String(localized:)`, and the Android app has no string catalogs:
/// shared code keeps its English there.
extension String {
    public init(localized text: String) { self = text }
}
#endif
