# Build Boltflow on macOS

[English](../README.md) · [한국어](../README.ko.md) · [Next: pairing](getting-started.md)

Build on **each Mac** using the same Git commit. This produces a local app linked to Homebrew libraries. Copying this build to a Mac without those libraries can prevent it from starting. The upstream Deskflow installer does not contain Boltflow.

## Prepare the toolchain

Use macOS 15 or later, Xcode with the macOS SDK and Swift compiler, Git and Homebrew. The project requires CMake 3.24+, Qt 6.7+ and OpenSSL 3+. Check that Xcode is selected and install the build dependencies.

```sh
xcrun --find swiftc
xcrun --sdk macosx --show-sdk-path
brew install cmake ninja qtbase qttools qttranslations qtsvg openssl@3
```

## Build the app and its core

If you already have a checkout, start at its root. Otherwise clone the repository first.

```sh
git clone https://github.com/psh4607-works/Boltflow.git
cd Boltflow
git rev-parse HEAD
```

Compare the commit IDs on both Macs. The personal build switch selects the Boltflow bundle. Set an explicit macOS deployment target to include the Swift window and file sharing code. This example targets the major version of the build Mac.

```sh
cmake -S . -B build-boltflow -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DMAC_PERSONAL_BUILD=ON -DBUILD_OSX_BUNDLE=ON \
  -DCMAKE_OSX_DEPLOYMENT_TARGET="$(sw_vers -productVersion | cut -d. -f1).0" \
  -DCMAKE_PREFIX_PATH="$(brew --prefix qtbase);$(brew --prefix qttools);$(brew --prefix qttranslations)" \
  -DQt6LinguistTools_DIR="$(brew --prefix qttools)/lib/cmake/Qt6LinguistTools" \
  -DOPENSSL_ROOT_DIR="$(brew --prefix openssl@3)"
cmake --build build-boltflow --target Boltflow deskflow-core --parallel 6
build-boltflow/bin/Boltflow.app/Contents/MacOS/Boltflow --version
```

Check that `build-boltflow/bin/Boltflow.app/Contents/MacOS/` contains both `Boltflow` and `deskflow-personal-core`. If the link step warns about a dependency built for a newer macOS, check the deployment target and the installed dependency versions before using the build on an older system.

## Run locally

Quit an existing copy from its menu before opening the new build. Keep the app at a stable location when granting permissions. To run from the build directory, use the following command.

```sh
open build-boltflow/bin/Boltflow.app
```

For an Applications install, copy the complete bundle to Applications on the **same** Mac before opening it. Keep the previous working copy for rollback. See [migration](migration.md) for existing users.

For repeated development builds, configure with `-DAPPLE_CODESIGN_DEV="YOUR SIGNING IDENTITY"` and build the `codesign-dev` target. See [development signing](dev/build.md) for certificate setup. These development entitlements are for local testing only.
