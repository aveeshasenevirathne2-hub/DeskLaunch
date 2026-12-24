# DeskLaunch

DeskLaunch is a separate Android and computer companion. Tap its Quick Settings tile to open a controllable Android window on a computer that is running the DeskLaunch listener. It supports Android's authorized Wi-Fi debugging and USB debugging.

## Phone setup

1. Install `DeskLaunch.apk` on a Galaxy with Android 15 or later. On the Galaxy A56 used here, it is already installed.
2. Open DeskLaunch and choose **Add Quick Settings tile**, then approve the Android prompt. You can also edit the Quick Settings panel and move **DeskLaunch** into the active tiles.
3. For USB, enable USB debugging in Developer options, connect a data cable, and approve your computer on the phone. For Wi-Fi, enable Wireless debugging on Android and put both devices on the same network.

## Mac setup

1. Open **DeskLaunch Installer.dmg** on an Apple Silicon Mac with macOS 26 or later and drag DeskLaunch into Applications. Android Platform Tools must be installed. The Mac app includes a native listener and scrcpy 5.2. It looks for `adb` in standard locations. The local build is ad-hoc signed.
2. Open DeskLaunch. It starts the listener automatically. For Wi-Fi, expand **Set up Wi-Fi** and pair with the address and six-digit code from Android's pairing dialog. If the phone does not appear automatically, connect with the address shown on the main Wireless debugging screen.
3. Tap the **DeskLaunch** tile to open the desktop. Tap it again to close the session. The listener remains available while the Mac app is running.

## Windows and Linux setup

On Windows x64, extract **DeskLaunch for Windows.zip** and open **DeskLaunch.exe**. The portable bundle includes scrcpy and ADB. If you download only the EXE, place it beside an existing scrcpy 5.2+ installation or put scrcpy and ADB on PATH. Leave the listener window open.

On Linux, install Python 3.10+ and scrcpy 5.2+, then run `python3 host/desklaunch.py` from the source folder.

For Wi-Fi, use Android's Wireless debugging setup:

- Run `adb pair PHONE_PAIRING_IP:PORT` and type the six-digit code shown on the phone.
- If the device does not appear after pairing, run `adb connect PHONE_IP:PORT` using the connection address on the main Wireless debugging screen.
- Run `adb devices` to confirm the device is authorized.

## Compatibility and behavior

- **Automatic** requests the system desktop shell where available on Android 17 and later. On earlier releases the default is a dedicated widescreen Android app grid. Choose **App workspace** if a Samsung desktop shell does not appear or cannot launch apps. **Mirror** uses the existing phone screen as a fallback if the device cannot provide a usable virtual display.
- The Windows/Linux launcher accepts `--mode auto`, `--mode workspace`, or `--mode mirror`. It also accepts `--device SERIAL` to listen to one specific authorized device.
- This uses an authorized Android virtual display. Samsung's proprietary DeX for PC is unavailable on One UI 7 and later according to Samsung. DeskLaunch does not enable OEM features on unsupported models. App behavior on additional displays varies by Android version, OEM, and the app. Secure apps can limit external display use.
- DeskLaunch was exercised on one Galaxy A56 running Android 17. Wi-Fi opened its desktop, and USB opened the fallback workspace. The Windows x64 EXE was cross-compiled and packaged. It has not been run on a Windows host. There is no claim of verification across the full Galaxy A or M lineup.
- The phone starts a short-lived request only after you tap the tile. The computer must be awake, authorized, and running the listener. The Android bridge accepts requests only from the authorized ADB shell, and a session is claimed once even when both transports are visible.

## Build

Run `./build-apk.sh /absolute/path/DeskLaunch.apk` with JDK 17+, Android platform 36, and build tools 36.0.0. Run `./build-mac.sh /absolute/path/DeskLaunch.app` with Xcode. Build the Windows launcher with `GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -o DeskLaunch.exe windows/main.go` from a POSIX shell with Go installed. To bundle scrcpy on Mac, set `DESKLAUNCH_ENGINE_DIR` to the extracted official macOS scrcpy release for the architecture you build. The Android signing key is not included in source and is needed to update an APK built with that key.

- [Samsung DeX compatibility](https://www.samsung.com/us/support/answer/ANS10001972/)
- [Android Wireless debugging](https://developer.android.com/tools/adb#connect-to-a-device-over-wi-fi)
- [Official scrcpy releases](https://github.com/Genymobile/scrcpy/releases)
## Mac and Android 1.1 preview

Install both 1.1 downloads. Choose the USB serial or paired Wi-Fi address under Phone. The listener switch controls desktop requests separately. Choose an empty connection to stop panel syncing.

* Mirror opens a keyboard and mouse controlled phone window. Camera opens a 720p front-camera window. To use this in calls, capture DeskLaunch Live in OBS and start OBS Virtual Camera. There is no native camera extension.
* Read battery in the panel, control playback and volume, or ring a connected phone for up to 15 seconds. Silent mode may suppress the ring.
* Expand Files and transfers to drop files into Android Downloads or browse shared storage. Click a file to download it. Screenshot sync checks DCIM/Screenshots and Pictures/Screenshots for new images about every two seconds. Downloads go to Downloads/DeskLaunch.
* Enable clipboard on both devices and keep DeskLaunch focused on Android. Copy fresh text after connecting. Sync uses polling and skips marked sensitive Android clips. Paste an HTTP(S) address or copy one from Android and choose where to open it. Browser history and tabs are not synchronized.
* Grant notification access on Android and enable mirroring on Mac for up to 40 current alerts. Only use trusted computers. Authorized debugging hosts can request notifications while the phone is unlocked once access is granted. Disable notification access in Android Settings to revoke it.

Apple Silicon, macOS 26+, Android Platform Tools and Android 15+ required. Ad-hoc signed Mac preview. Windows remains on the 1.0 desktop listener. The A56 accepted the APK and passed a USB-to-Wi-Fi file round trip. Full UI and camera calling workflows remain unverified.
