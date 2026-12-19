# DualBar

An ultra-minimal PS4 / PS5 controller app for macOS.
It lives in your menu bar and does three things.

<p align="center">
  <img src="docs/menubar.png" width="96" alt="DualBar in the menu bar: a controller icon and 85 %">
  <br><br>
  <img src="docs/panel.png" width="313" alt="DualBar panel: battery, hue and brightness sliders, Turn Off Controller, Open at Login, Quit">
</p>

- **Battery:** see the level at a glance, right in the menu bar.
- **Lightbar:** pick any hue, dim it, or switch it off.
- **Power:** turn the controller off with one click.

DualBar is native SwiftUI with no dependencies, about 500 lines in total. It's in English and French and follows your system language.

## Install

1. Download `DualBar.zip` from [Releases](../../releases/latest).
2. Unzip it and move `DualBar.app` to `/Applications`.
3. DualBar isn't notarized, so macOS blocks it the first time you open it. Run this once in Terminal:

   ```sh
   xattr -dr com.apple.quarantine /Applications/DualBar.app
   ```

Open DualBar, then click the controller icon in the menu bar. To start it with your Mac, choose **Open at Login** in the panel.

## Build from source

You need macOS 14 or later and either Xcode or the Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/7ntys/dualbar.git
cd dualbar
./build.sh                               # builds build/DualBar.app (universal)
cp -R build/DualBar.app /Applications/
```

## How it works

| Feature  | How DualBar does it |
| -------- | ------------------- |
| Battery  | Apple's `GameController` framework |
| Lightbar | Raw HID output reports sent over IOKit (USB, or Bluetooth with CRC32), the same layout as the Linux `hid-playstation` driver |
| Power    | Closes the Bluetooth connection, and the controller shuts itself down |

DualBar asks for Bluetooth permission the first time you turn a controller off. It saves your lightbar color and sends it again each time the controller reconnects.

## Compatibility

DualBar has been tested with a DualSense over Bluetooth. The DualSense Edge, the DualShock 4 and USB connections should work, but they haven't been tested yet. If something doesn't work, please [open an issue](../../issues).

Over USB the controller can't be turned off from the Mac, so DualBar hides that button.

## License

[MIT](LICENSE)
