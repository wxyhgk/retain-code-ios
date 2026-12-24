import Foundation

/// Text from the package's string catalog.
func t(_ key: String.LocalizationValue) -> String {
  String(localized: key, bundle: ShownLanguage.resources(of: .kit), locale: ShownLanguage.locale)
}

extension Bundle {
  /// The catalog's bundle: the package's own in its tests, the framework's in the app.
  #if SWIFT_PACKAGE
    fileprivate static let kit = Bundle.module
  #else
    fileprivate static let kit = Bundle(for: KitMarker.self)
  #endif
}

#if !SWIFT_PACKAGE
  private final class KitMarker {}
#endif
