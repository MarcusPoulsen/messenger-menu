# Messenger Menu

A manually launched macOS menu bar app for Facebook Messages. It uses AppKit and the system WebKit browser and builds with the Xcode Command Line Tools on macOS 14 or later.

## Build and open

```sh
./build.sh
open 'build/Messenger Menu.app'
```

Click the speech bubble in the menu bar to open Facebook Messages. Sign in directly on Facebook’s page if prompted. Click away to close the panel. Messenger stays loaded while the app runs, so reopening shows your current conversation and draft. Click **Refresh** in the top-right corner to reload the current conversation. Finish any unsent reply or attachment before refreshing.

A blue dot means Messenger reports unread chats. Right-click the speech bubble for **Reload Messages** and **Quit Messenger Menu**.

## Send a screenshot

1. Press **Control–Shift–Command–4** and select an area to copy it to the clipboard.
2. Open the conversation, click the message field, and press **Command–V**.
3. Check the attachment preview, then send it in Messenger.

## Check sign-in

Quit the app, then start it in sign-in check mode.

```sh
open 'build/Messenger Menu.app' --args --check-login
```

The check opens the panel and logs whether the Facebook sign-in form loaded. Complete sign-in in the panel and confirm that your conversations open. The app preserves the WebKit session locally.
