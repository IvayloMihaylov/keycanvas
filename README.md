# KeyCanvas

A black canvas for macOS, in a window you can resize or switch to full screen. Every key launches a shape that keeps moving and prints a permanent picture. Where the key sits on the keyboard decides how big and fast it is and what pattern it draws. Space turns the canvas into a live microphone visualiser. Cmd+I lets an AI (Google Gemini or OpenAI) compose the drawing while you watch.

Pure Swift + AppKit + Core Animation + AVAudioEngine + Accelerate. No third-party code. Needs macOS 13 or later.

Small donations are welcome and help me maintain the app: [ko-fi.com/ivomihaylov](https://ko-fi.com/ivomihaylov)

![The start screen: a keyboard with a small drawing of each key's pattern](docs/start-screen.png)

---

## Window and full screen

| You want | Do this |
|---|---|
| Resize | Drag any edge or corner of the window |
| Full screen on one display | Drag the window to that display, then press **Ctrl+Cmd+F** (or the green button, or View › Enter Full Screen) |
| Back to a window | **Esc twice quickly**, or Ctrl+Cmd+F again |
| Use another app meanwhile | Just click it. KeyCanvas keeps drawing in the background |

Good to know:

- Your other displays are left alone.
- Ink survives resizing. The picture stays anchored to the middle of the window: a smaller window crops it, a bigger one shows more black around it.
- macOS remembers the window's size and place for next time.
- To always start in full screen, set `startFullScreen` to `true` in `Sources/Config.swift`.

---

## AI drawing

The AI does not paint pixels. It plays the same instrument you do: it picks motions, sizes, shapes, colours, kaleidoscope and speed, and the app draws them. So printed ink still never changes.

**Set it up once**

1. Get a key: [Google AI Studio](https://aistudio.google.com/apikey) for Gemini, or [OpenAI Platform](https://platform.openai.com/account/api-keys) for OpenAI. One key is enough.
2. In KeyCanvas press **Cmd+,** to open Settings.
3. Paste the key and press **Save and test**. It tells you in plain words whether the key works.

**Use it**

| Key | What it does |
|---|---|
| Cmd+I | Start AI drawing. Press again to stop |
| Any shape key | Takes over from the AI and adds to its picture. Your own speed and kaleidoscope come back |
| Space | Stops the AI and opens Live Audio Mode |
| Enter | Pauses the AI's piece. Press again to carry on |
| ← → ↑ ↓, Delete, Tab | Still work while the AI draws |

**What you will see**

- The AI composes a "piece": a title, a one-line note and 3 to 7 steps. It can use all 48 pattern versions, at any size. Title and note show at the bottom left for a few seconds and in the window title.
- Near the end of a piece, the app sends the AI a small picture of the canvas and asks for the next piece. The AI decides whether to build on the picture or wipe it.
- If the AI cannot be reached, a message says why and the app draws on "autopilot" until the AI answers again.

**Settings (Cmd+,)**

| Setting | Meaning |
|---|---|
| Ask first | Google Gemini by default. The other one is the backup if the first fails |
| New piece every | 1, 2, 5 or 10 minutes |
| Let the AI see the canvas | Off = no picture is sent, only text |
| Show the AI's title and note | Off = no caption on the canvas |
| Direction for the AI | Your own words, for example "calm, deep-sea colours, slow spirals" |
| Gemini model / OpenAI model | The model names. Change them if a model is retired |

**Privacy and cost**

- Keys are kept in this Mac's Keychain. After the app is rebuilt, macOS may ask for your login password once to let the new build read them. Choose **Always Allow**.
- Nothing is sent unless AI drawing is on or you press Save and test. What is sent: the instructions, your direction text, and (if ticked) a small picture of the canvas.
- Each new piece is one request to Google or OpenAI, billed to your own key by them. A longer "New piece every" means fewer requests.

---

## The keyboard is a map

**Down the keyboard = bigger and slower.**

| Row | What it draws with |
|---|---|
| `1 2 3 4 5 6 7 8 9 0 - =` | A tiny dot, fastest. Draws thin lines |
| `Q W E R T Y U I O P [ ]` | Small shapes, fast |
| `A S D F G H J K L ; ' \` | Medium shapes |
| `Z X C V B N M , . /` | Big shapes, slowest |

**Across the keyboard = the pattern family.** Every column draws a different kind of pattern:

| Column | Pattern | What the shape does |
|---|---|---|
| `1 Q A Z` | straight | Dead straight, bounces off the edges |
| `2 W S X` | zigzag | Sharp left-right corners |
| `3 E D C` | wave | Smooth snake |
| `4 R F V` | loops | A chain of loops, like a stretched spring |
| `5 T G B` | spiral | Winds outward, runs off, starts the next spiral |
| `6 Y H N` | squares | Right-angle turns that grow into a square spiral |
| `7 U J M` | star | Long strokes that build a slowly turning star, then moves on |
| `8 I K ,` | flower | Petals around a centre, then moves on |
| `9 O L .` | eights | A chain of figure-eights |
| `0 P ; /` | orbit | Circles the middle of the screen, drifting in and out |
| `- [ '` | scribble | Wanders at random with smooth curves |
| `= ] \` | lightning | Straight dashes with sudden random corners |
| `§` and `` ` `` | surprise | Picks one of the patterns above at random |

**Every row draws its own version.** The rows are not just thinner and thicker copies of each other. Each key in a column draws a different version of that column's pattern, so no two keys draw the same thing:

| Column | `1` row | `Q` row | `A` row | `Z` row |
|---|---|---|---|---|
| straight | straight lines | staircase steps | ricochets at random angles | wide arcs |
| zigzag | even zigzag | sawtooth | square battlements | zigzag that grows |
| wave | smooth snake | fine ripple | deep river bends | wave that swells and fades |
| loops | spring loops | cursive curls | tight coil | loops that grow and shrink |
| spiral | round spiral | shell spiral | five-cornered spiral | spiral winding inward |
| squares | square spiral | triangle spiral | hexagon spiral | right-angle maze |
| star | five-point star | sunburst of rays | seven-point star | turning triangle |
| flower | many-petal daisy | six-petal flower | ring of circles | three-petal clover |
| eights | chain of eights | propeller of eights | pretzel knots | nested eights |
| orbit | round orbit | five-lobed orbit | oval orbit | three-cornered orbit |
| scribble | smooth wander | tight scrawl | lazy drift | curls |
| lightning | random dashes | forward bolt | sharp shards | swinging arcs |

The start screen shows a small drawing of each key's version on the key itself.

![All 48 patterns: twelve columns, four versions of each](docs/patterns.png)

**A surprise on every press:** colour, shape, start point, first direction, and whether it turns left or right.

**Printed stays printed.** Once ink is on the canvas it never changes. If the shape later crosses its own trail, or changes colour, the old ink stays exactly as it was; new ink only lands on empty canvas. The moving shape itself keeps changing on top.

The start screen shows the map as a picture of the keyboard. Press **Tab** to see it again at any time.

---

## Control keys

| Key | What it does |
|---|---|
| ← → | Kaleidoscope: off, 2, 3, 4, 5, 6, 8, 10 or 12 mirrored slices. Applies to new ink only |
| ↑ ↓ | Speed: ×0.25 up to ×4 |
| Shift + key | Keep the picture and add to it, instead of wiping first |
| Option + key | Wireframe trail (dots become a dotted line) |
| Delete | Wipe the canvas, keep the shape moving |
| Enter | Pause. Press again to carry on |
| Esc | Stop whatever is running (shape, AI, sound mode) and go back to the start screen. The picture stays, dimmed behind it |
| Tab | Show or hide the start screen without stopping anything |
| Space | Live Audio Mode on / off |
| Cmd+I | AI drawing on / off |
| Cmd+, | Settings |
| Ctrl+Cmd+F | Full screen on / off |
| Esc twice quickly | In full screen: back to a window. In a window: quit |
| Cmd+Q | Quit |

Good to know:

- A plain key press wipes the canvas and starts fresh.
- Keys are recognised by their position, not their letter, so the map is the same on any keyboard language.
- The start screen appears at launch, and after 5 seconds without a key press when nothing is drawing (blank canvas or paused). It stays away while the AI is drawing.
- In full screen the mouse pointer hides when you press a key and comes back when you move the mouse.
- Kaleidoscope and speed go back to "off" and ×1 each time the app starts.
- In a small window the shapes are smaller and slower in proportion, so the window shows the same kind of picture in miniature. From about 1200 points on the shorter side (and in full screen on a big display) they are full size.

---

## Build it

1. Open Terminal.
2. `cd` into this folder.
3. Run:
   ```bash
   bash build.sh
   ```
4. Drag `build/KeyCanvas.app` into Applications (replace the old one).

If Terminal says the Swift compiler is missing, run `xcode-select --install` first. Full Xcode is not needed.

---

## Change what keys do

Open **`Sources/KeyMap.swift`**. It has four small tables:

1. **`rows`** — size, speed and pattern size (`reach`) for each keyboard row.
2. **`columns`** — which motion each keyboard column uses. Reorder or repeat them freely.
   Just below it, **`rowVersions`**: `true` = every row draws its own version; `false` = every row draws the first version, only bigger and slower.
3. **`overrides`** — give one key a different motion, for example `"g": .flower,`
4. **`shapes`** — the shapes that can turn up, with their spin and pulse.

The motions themselves live in **`Sources/Motion.swift`**. Each one is a few lines that say how much to turn after moving a certain distance, with one line or case per version. The names of the versions are in the `versions` list at the top of that file.

---

## Other settings

Open **`Sources/Config.swift`**.

| Constant | Default | Meaning |
|---|---|---|
| `printedInkStays` | true | Printed ink never changes. `false` = new ink paints over old |
| `randomColors` / `randomShapes` / `randomDirection` | true | The surprises on each key press. `false` makes that part fixed per key |
| `speedDefault` | 1 | Speed the app starts with |
| `kaleidoscopeDefault` | 1 (off) | Mirror count the app starts with. Set 6 to always start in kaleidoscope |
| `kaleidoscopeMirror` | true | Each slice is also mirrored, like a real kaleidoscope |
| `clearOnNewKey` | true | A plain key wipes the canvas. `false` = keys always draw on top |
| `shapeScale` | 1.0 | Size of every shape and trail |
| `fullSizeCanvas` | 1200 | Windows with a shorter side below this get proportionally smaller, slower shapes |
| `escWipesCanvas` | false | `true` = Esc also wipes the canvas when it goes back to the start screen |
| `traceRipple` | 0.22 | Light/dark bands along the trail. 0 = flat colour |
| `idleSeconds` | 5.0 | Seconds before the start screen returns |
| `idleText` | "Press any button" | Start screen title |
| `startFullScreen` | false | `true` = go straight to full screen at launch |
| `windowSize` / `windowMinSize` | 1100×700 / 480×320 | First-launch window size, and the smallest it can be |
| `aiFirst` | `.gemini` | Which AI is asked first until you choose in Settings |
| `aiGeminiModel` / `aiOpenAIModel` | `gemini-flash-latest` / `gpt-6.2-sol` | Model names used until you change them in Settings |
| `aiPieceSeconds` | 120 | Length of one AI piece until you change it in Settings |
| `aiLeadSeconds` | 15 | How early the next piece is requested, so there is no gap |
| `aiPictureSide` | 512 | Longest side, in pixels, of the canvas picture sent to the AI |
| `aiNoteSeconds` | 14 | How long the AI's title and note stay on the canvas |
| `audioAttack` / `audioRelease` | 0.035 / 0.28 | Audio smoothing (bigger = calmer) |

---

## Live Audio Mode

- The first time you press Space, macOS asks for microphone access. Click **Allow**.
- Sound is analysed on your Mac only. Nothing is recorded or sent anywhere.
- Centre blob follows loudness, bass and pitch. The ring of bars is the spectrum. Orbiting shapes follow bass, mids and treble. Expanding rings mark sudden peaks. In silence everything slows, shrinks and dims.
- If you clicked "Don't Allow": System Settings › Privacy & Security › Microphone › switch KeyCanvas on.
- macOS asks again after each rebuild. That is normal for a locally built app.

---

## How the code is organised

| File | Job |
|---|---|
| `Sources/KeyMap.swift` | **Row, column, override and shape tables. Edit this one.** |
| `Sources/Motion.swift` | The twelve motion "equations", four versions of each |
| `Sources/Config.swift` | All constants |
| `Sources/Shapes.swift` | Shape geometry and the `ShapePreset` type |
| `Sources/CanvasView.swift` | State, key handling, motion, kaleidoscope, per-frame drawing |
| `Sources/TraceCanvas.swift` | The permanent trail (small bitmaps, created where ink lands, anchored to the window centre) |
| `Sources/AIDirector.swift` | AI drawing: what the AI is told, reading its answer, playing the piece, autopilot |
| `Sources/AIClient.swift` | Talks to Google Gemini and OpenAI, with plain-English error messages |
| `Sources/Settings.swift` | Saved choices (preferences) and the two keys (Keychain) |
| `Sources/SettingsWindow.swift` | The Settings window |
| `Sources/GuideOverlay.swift` | Start screen with the keyboard picture |
| `Sources/AudioAnalyzer.swift` | Microphone capture and FFT |
| `Sources/AudioVisualizer.swift` | Live Audio Mode drawing |
| `Sources/AppDelegate.swift` | The resizable window, the menu bar, and sending key presses to the canvas |
| `Sources/main.swift`, `Sources/Support.swift` | Entry point; colour and maths helpers |
| `Sources/SelfTest.swift` | A developer check. Does nothing unless the app is started with `KEYCANVAS_SELFTEST` set |
| `Info.plist` | App metadata, including `NSMicrophoneUsageDescription` |
| `build.sh` | Compiles, assembles and signs `build/KeyCanvas.app` |

---

## Troubleshooting

| Problem | Fix |
|---|---|
| "swiftc not found" | `xcode-select --install`, then build again |
| "You can't use this version of the application with this version of macOS" | Rebuild with `bash build.sh` |
| Audio mode says the microphone is off | Allow KeyCanvas under System Settings › Privacy & Security › Microphone |
| Kaleidoscope feels heavy on a big display | Use fewer slices (←) |
| Cmd+I opens Settings instead of drawing | No key is saved yet. Paste one and press Save and test |
| "did not accept the key" | Paste the key again. A brand-new Gemini key can need about a minute before it works |
| "does not know that model name" | Open Settings and change the model name, or clear the field to use the built-in default |
| macOS asks for your password to read the keys | Normal after a rebuild. Choose Always Allow |
| The AI's picture fills up and stops changing | Printed ink never changes, so a full canvas has no room. Press Delete to wipe; the AI also wipes when it starts a fresh piece |
| Keys do nothing | Click the canvas window once so it is in front |
| Stuck? | Esc goes back to the start screen. Cmd+Q always quits |

---

## Privacy

Everything stays on your Mac unless you switch on AI drawing with your own key. There is no developer server and no tracking. [PRIVACY.md](PRIVACY.md) lists exactly what is kept and what is sent.

## Support

If you enjoy KeyCanvas, you can support it at [ko-fi.com/ivomihaylov](https://ko-fi.com/ivomihaylov).

## Licence

[MIT](LICENSE). Not affiliated with Apple, Google or OpenAI.
