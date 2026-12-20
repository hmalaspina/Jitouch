# Jitouch

Jitouch lets you assign shortcuts and actions to gestures on a MacBook trackpad, Magic Trackpad, or Magic Mouse. This fork includes gesture previews and preferences in the menu bar app.

## Build and run

Use **macOS 27 or later** and **Xcode 27**. Open Xcode once to finish setup, then quit any running copy of Jitouch.

Run these commands in Terminal from the folder where you want to keep the project.

```sh
git clone https://github.com/hmalaspina/Jitouch.git
cd Jitouch
xcodebuild -project jitouch/Jitouch/Jitouch.xcodeproj \
  -scheme Jitouch -configuration Release -derivedDataPath build build
open build/Build/Products/Release/Jitouch.app
```

## First launch

1. Allow Jitouch in **System Settings → Privacy & Security → Accessibility**. If gestures don’t respond, quit Jitouch and run the `open` command again.
2. Click the Jitouch menu bar icon and choose **Open Preferences…**.
3. Hover over a gesture to preview it, or click **+** to add a mapping.

To start Jitouch automatically, turn on **General → Launch at login**. Keep the app in a permanent location such as Applications before enabling it.

## License

Copyright (c) Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.  
Modified work copyright (c) Aaron Kollasch. All rights reserved.

Licensed under the [GNU General Public License v3.0](LICENSE).
