# Privacy

KeyCanvas runs on your own Mac. The developer runs no server for it and receives nothing: no accounts, analytics, adverts or tracking.

## What is kept, and where

| What | Where |
|---|---|
| Gemini and OpenAI API keys (optional) | macOS Keychain |
| Settings, your AI direction text, window size and place | The app's preferences on this Mac |
| Drawings | Memory only. They are gone when you wipe the canvas or quit |

## Microphone

Live Audio Mode (Space) analyses sound on your Mac, as it happens. Nothing is recorded, saved or sent. macOS asks for permission the first time, and the microphone is used only while that mode is on.

## If you use AI drawing

AI drawing is off until you save a key and press Cmd+I. While it is on, and when you press "Save and test", the app contacts Google Gemini or OpenAI directly with your own key. It sends:

- the fixed instructions that explain how the canvas works
- the canvas size, the length of a piece and the time of day
- the titles of recent AI pieces
- your direction text, if you wrote any
- a small picture of the canvas, unless you switch that off in Settings (never sent by "Save and test")

If a model name no longer works, the app also asks the service which models your key can use.

The other service is contacted only if the first one fails and you saved a key for both. "Save and test" checks every key you saved.

These services also see your internet address, as any website does. How long they keep what they receive, and whether it is used to improve their models, depends on your plan with them. Without a key, the app sends nothing.

## Deleting your data

- Keys: Settings, "Remove saved keys".
- Settings: quit the app, then run `defaults delete local.keycanvas.app` in Terminal.
- Microphone permission: System Settings, Privacy & Security, Microphone.
