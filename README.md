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

1. Click the Jitouch menu bar icon and choose **Open Preferences…**.
2. In **General**, click **Open Settings…** and allow Jitouch to control your Mac under **System & App Protection Override** (**Accessibility** on macOS 27.0–27.2). If it’s missing, click **Show in Finder** in Jitouch and drag the selected app into the list.
3. Hover over a gesture to preview it. Click **+** to add one or double-click its name to change it. Click an app’s gesture count to enable or disable all its mappings.

To calibrate character recognition, choose **General → Finger spacing → Calibrate…** and follow the two tapping exercises.

To start Jitouch automatically, turn on **General → Launch at login**. Keep the app in a permanent location such as Applications before enabling it.

## License

Copyright (c) Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.  
Modified work copyright (c) Aaron Kollasch. All rights reserved.

Licensed under the [GNU General Public License v3.0](LICENSE).
