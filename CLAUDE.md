# Forma

## Toolchain

Built with Flutter 3.50 (Dart 3.14). Android builds on Gradle 9.5 with
Android Gradle Plugin 9.3.1, whose release lint step needs Java 21 or
newer: `flutter config --jdk-dir` points at Android Studio's bundled
runtime. On Java 17 a debug build passes and `flutter build appbundle`
fails in `lintVitalAnalyzeRelease` with `List.removeLast()`.

iOS plugins install through Swift Package Manager; CocoaPods is gone from
the project (no `Podfile`, no `Pods/`). The native SDK versions are pinned
in the two `Package.resolved` files under `ios/Runner.xcodeproj` and
`ios/Runner.xcworkspace`, which are committed. A new plugin must ship a
Swift package, or the Podfile has to come back.

## Version bumps

The version is `name+build` in `pubspec.yaml` (e.g. `1.1.2+9`). A bump
touches three places, and only the first is the source of truth:

1. `pubspec.yaml` — `version: X.Y.Z+N`. Raise the build number `N` as
   well as the name: App Store Connect rejects an upload that reuses a
   build number it has already seen.
2. `ios/Runner.xcodeproj/project.pbxproj` — the three `MARKETING_VERSION`
   lines on the Runner target, kept equal to `X.Y.Z` so Xcode's Version
   field agrees. Display only: `Info.plist` does not read it.
3. `ios/Flutter/Generated.xcconfig` — what the shipped app reads
   (`Info.plist` points `CFBundleShortVersionString` and `CFBundleVersion`
   at `FLUTTER_BUILD_NAME` / `FLUTTER_BUILD_NUMBER`). Gitignored, and
   refreshed only by a Flutter build, not by `flutter pub get`. After
   bumping, run

   ```bash
   flutter build ios --config-only --no-codesign
   ```

   or a build started from Xcode alone ships the previous version.

`android/local.properties` is the Android equivalent of step 3;
`flutter build appbundle` regenerates it.

Commit the bump as `Version X.Y.Z+N: <what it ships>`.

## Building the release for an archive

Flutter builds a native framework for some Dart packages (today just
`objective_c`, pulled in by `path_provider_foundation`) and the app must
ship the device build of it. Since Flutter 3.50 the framework is kept per
build type, in `build/ios/<Configuration>-<sdk>/native_assets/`
(`Release-iphoneos`, `Debug-iphoneos`, and so on), and Xcode embeds the
one beside the product it is building: `xcode_backend.dart` copies from
`$BUILT_PRODUCTS_DIR/native_assets/`. A simulator build therefore writes
to its own folder and cannot replace the device framework.

Before archiving, run

```bash
rm -rf .dart_tool/flutter_build && flutter build ios --release --no-codesign
```

then check that both the cached framework and the one inside the app are
device builds:

```bash
otool -l build/ios/Release-iphoneos/native_assets/objective_c.framework/objective_c | grep platform
```

```bash
otool -l build/ios/iphoneos/Runner.app/Frameworks/objective_c.framework/objective_c | grep platform
```

Each must print `platform 2` only (iOS; arm64 is the one architecture).
Never start an Xcode archive while a Flutter build is running: both write
the same `build/` folder, and the archive fails.

Checked on Flutter 3.50.2 on 2026-12-06, for 1.1.5+18: both commands
print `platform 2`, and the built app reads version 1.1.5 build 18. Not
yet checked: that an archive made straight after a simulator build is
accepted by App Store Connect. Until one has been, keep running the
recipe before every archive.

### What this guarded against (Flutter 3.38)

The framework used to live in one folder, `build/native_assets/ios/`, for
every SDK. After a simulator build it was a simulator binary, an Xcode
archive embedded it as is, and App Store Connect rejected the upload with
"Invalid executable … references an unsupported platform in the x86_64
slice" for `Runner.app/Frameworks/objective_c.framework`. Clearing only
that folder made things worse: Flutter's install step stayed stamped up
to date in `.dart_tool/flutter_build/`, nothing was written back, and the
archive shipped with no `objective_c` at all, which fails at runtime
rather than at upload. If either symptom returns, that folder layout is
the first thing to look at. `build/native_assets/` no longer exists, so
the old `rm -rf build/native_assets` and the old `otool` path do nothing.

## Error reporting

Sentry (org `forma-rf`, project `forma`, EU region) receives uncaught
Flutter and Dart errors through `ErrorReportingService` in
`lib/data/services/error_reporting_service.dart`, which `main` runs first.
Every build reports, `flutter run` included, and the environment tells
them apart: `production` for a release build, `debug` and `profile`
otherwise. Filter the issue list on `environment:production` to see only
what users hit. The DSN is a public key and lives in
`AppConfig.sentryDsn`; the release is the bundle id at the version and
build (`tryforma.co@X.Y.Z+N` on iOS, `co.tryforma.app@X.Y.Z+N` on Android);
release and environment are both set by the SDK. Tracing samples one run
in ten, in release builds only. Reports carry the Supabase user id and
nothing else personal.

Native (Swift/ObjC) frames in a crash from a store build are readable only
after that build's dSYMs are uploaded. After the release build in the
archive recipe above, run

```bash
dart run sentry_dart_plugin
```

with `SENTRY_AUTH_TOKEN` set (or in a gitignored `sentry.properties`); the
plugin's settings are the `sentry:` block in `pubspec.yaml`. Dart frames
are readable without this as long as the build is not obfuscated.
