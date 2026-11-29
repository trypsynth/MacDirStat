# MacDirStat

A small disk usage app for the Mac, in the spirit of WinDirStat. Pick a drive, press Go, and get a tree of everything on it, sorted by size. Works well with VoiceOver.

## Download

Get `MacDirStat.zip` from the [Releases](https://github.com/TheQuinbox/MacDirStat/releases) page, unzip it, and move `MacDirStat.app` to Applications. Requires macOS 15 or later.

To scan everything, give the app Full Disk Access in System Settings > Privacy & Security > Full Disk Access. Without it, protected folders show as empty.

## Build

```sh
./build.sh
open MacDirStat.app
```

To make a signed, notarized zip (needs a Developer ID certificate and a `notarytool` keychain profile):

```sh
./build.sh release <profile>
```

## License

MIT
