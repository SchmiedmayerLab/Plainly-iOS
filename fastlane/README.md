fastlane documentation
----

# Installation

Make sure you have the latest version of the Xcode command line tools installed:

```sh
xcode-select --install
```

For _fastlane_ installation instructions, see [Installing _fastlane_](https://docs.fastlane.tools/#installing-fastlane)

# Available Actions

## iOS

### ios screenshots

```sh
[bundle exec] fastlane ios screenshots
```

Capture the App Store screenshots

### ios firebase_uitest

```sh
[bundle exec] fastlane ios firebase_uitest
```

Run the Firebase emulator end-to-end UI test

### ios archive

```sh
[bundle exec] fastlane ios archive
```

Archive app

### ios deploy

```sh
[bundle exec] fastlane ios deploy
```

Publish a release to TestFlight or the App Store depending on the environment

----

This README.md is auto-generated and will be re-generated every time [_fastlane_](https://fastlane.tools) is run.

More information about _fastlane_ can be found on [fastlane.tools](https://fastlane.tools).

The documentation of _fastlane_ can be found on [docs.fastlane.tools](https://docs.fastlane.tools).
