# Contributing to Glance

Thank you for your interest in contributing to **Glance**!

## Development Setup

1. Install **macOS 14+** with Xcode or Apple Command Line Tools (`xcode-select --install`).
2. Clone the repository and fetch the bundled tool binaries:
   ```bash
   ./scripts/fetch-tools.sh
   ```
3. Run unit tests:
   ```bash
   swift test
   ```
   *(If building with Command Line Tools without Xcode.app on macOS, pass `-Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib`.)*
4. Build and launch the app bundle locally:
   ```bash
   ./scripts/build-app.sh
   open dist/Glance.app
   ```

## Guidelines
- Keep `GlanceCore` pure, testable, and free of AppKit/SwiftUI view dependencies where possible.
- Add unit tests in `Tests/GlanceCoreTests/` for any protocol, decoder, audio ring buffer, pacer, or gesture engine changes.
- Verify any new SF Symbols exist on macOS 14+ before submitting a PR.
- Keep user privacy first — never log device serial numbers, IPs, or personal clipboard/screen contents.
