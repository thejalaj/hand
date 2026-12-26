<p align="center"><img src="Icon/icon.png" width="200" alt="Hand app icon: a robot hand touching a glowing blue ring"></p>

# Hand

**Control your Mac with your voice.** Scroll, click, type, open apps, and run whole routines by saying a phrase you made up yourself.

Hand is a small menu bar app written in Swift. It has no dependencies, no account and no server, and it asks before it touches any app or website.

> "Scroll down." "Click Sign in." "Open Notes then type buy milk." "Start my day."

## Features

- **Listens only when you ask:** the microphone is off until you press **fn + H**.
- **Voice control:** scroll, click, drag, type, press shortcuts, switch apps, browse the web, change the volume.
- **Click by name or number:** say "click Save", or "show numbers" to label everything you can click.
- **Your own phrases:** write a phrase, tick what it should do, and say it.
- **Permission first:** Hand asks once for each app and each website, and outlines what it is about to act on.
- **Dictation:** type by talking into any app.
- **On-device speech** where macOS supports it for your language.

## Requirements

- macOS 13 Ventura or later
- A Mac with Apple silicon or Intel
- Apple's command line tools (`xcode-select --install`)
- A keyboard with an **fn** or **Globe** key for the shortcut. Without one, turn the microphone on from the menu bar icon

See [Compatibility](#compatibility) for what has been tested.

## Install

Download or clone this repository, then in Terminal, inside its folder:

```bash
bash build.sh
```

This builds `Hand.app`, puts it in `~/Applications` and opens it. Then:

1. Allow the three permissions macOS asks for:

   | Permission | Why Hand needs it |
   |---|---|
   | Microphone | To hear you |
   | Speech Recognition | To turn speech into text |
   | Accessibility | To find buttons, click, scroll and type |

2. Open any page, press **fn + H** and say **"scroll down"**.
3. When Hand asks about that app or site, say **"allow"**.

Say **"help"** while it is listening to see the commands.

## Turning it on and off

- **fn + H** (Globe + H on some keyboards) starts listening. Press it again to stop.
- The microphone also switches itself off after 20 seconds without a command. While dictating, that is a minute of silence. It stays on while Hand is scrolling continuously, dragging or waiting for your permission, so it can still hear "stop" or "allow".
- The hand in the menu bar is dimmed while the microphone is off.
- To detect fn + H, Hand sees key presses as they happen. It checks only for that shortcut and does not record or store anything.

## What you can say

| To do this | Say |
|---|---|
| Scroll | "scroll down", "scroll up a little", "scroll down 3 times", "go to top" |
| Keep scrolling | "keep scrolling down", "faster", "slower", "stop" |
| Click by name | "click Save", "right click Downloads" |
| Click by number | "show numbers", then "12" |
| Click anywhere | "show grid", then 1 to 9 to zoom in, then "click" |
| Click at the pointer | "click", "double click", "right click" |
| Move or drag | "move mouse left 200", "hold mouse", "drop" |
| Type | "type hello world", "type weather in Jaipur and press enter" |
| Dictate | "start dictation", "new line", "scratch that", "stop dictation" |
| Press keys | "press enter", "press command shift T", "press down 3 times" |
| Edit | "copy", "paste", "undo", "select all", "save", "find" |
| Use apps | "open Notes", "switch to Chrome", "close window", "quit app" |
| Browse | "go to YouTube", "search for flights to Hanoi", "new tab", "go back" |
| Control sound | "volume up", "mute", "pause", "next song" |
| Turn the microphone off | "stop listening" |

Join steps with "then": *"new tab then type hello and press enter"*.

## Your own phrases

1. Click the hand icon in the menu bar and press **New**.
2. Write what you want to say and press Return.
3. Use **Add step**, or the website box, to choose what it does.

"Start my day", "Close my day" and "Close everything" are there to begin with. Their steps are unticked until you choose them, and you can change or delete all three.

| Step | What it does |
|---|---|
| Open an app or website | Opens it. Websites use your default browser |
| Quit an app | Asks it to quit normally, so it can offer to save |
| Never quit an app | Protects it, and its tabs, from every other step in the phrase |
| Close all browser tabs | Closes the browser's windows and leaves the browser open |
| Quit all other apps | Quits everything except Finder, Hand, apps marked "never quit" and apps the phrase opens |
| Mute, lock the screen, microphone off | Locking and microphone off always come last |

Closing and quitting happen before opening. A phrase needs at least two words and can't be one Hand already uses, such as "scroll down".

## Permission

Nothing is allowed until you say so.

- Hand asks the first time it would control an **app**. In a browser it asks for each **website**: allowing github.com does not allow gmail.com.
- Answer by voice or click: **"allow"** lasts until Hand quits, **"always allow"** is remembered, **"don't allow"** cancels. No answer within 30 seconds means no.
- While it asks, Hand outlines the button, field or window and dims the rest of the screen.
- A phrase of your own asks once, showing all its steps. If you change the steps, it asks again. **Run Now** in the panel does not ask.
- To take permission back, right-click the menu bar icon and use **Always Allowed** or **Ask Again for Everything**.

Permission covers the whole app or site. Once Mail is allowed, "click delete" there deletes without another question.

Volume and media keys, moving the pointer, the grid, "stop" and "help" never ask.

## Privacy

- Speech is recognized by Apple's Speech framework. It stays on your Mac when macOS supports that for your language; otherwise Apple processes it. The right-click menu shows which one applies.
- Hand has no analytics and no server, and does not save audio or transcripts.
- Your phrases and permissions are stored in Hand's preferences on your Mac.
- The microphone is off unless you turn it on with **fn + H** or the menu bar panel.

## Troubleshooting

| Problem | Try this |
|---|---|
| It hears me but nothing happens | Check that Hand is on in System Settings > Privacy & Security > Accessibility |
| "Turn on Dictation" appears | Turn on Dictation in System Settings > Keyboard |
| fn + H does nothing | Allow Hand in System Settings > Privacy & Security > Accessibility, then wait a few seconds |
| fn + H also shows the desktop | macOS uses the same shortcut. Hand tries to take it over; if both happen, turn off Show Desktop in System Settings > Keyboard > Keyboard Shortcuts |
| Videos or other people set it off | Turn on **Only Obey After "Computer"**, then say "computer, scroll down" |
| It can't find a button | Say "show numbers". If the app has none, say "show grid" |
| My keyboard has no fn key | Click the hand icon in the menu bar and press **Microphone: Off** to turn it on |
| It mishears me | Change **Language** in the right-click menu |
| Permissions are asked again after a rebuild | Expected: macOS treats each build as a new app |

## Compatibility

Hand is written for every Mac that runs macOS 13 or later. What matters is the chip and the macOS version, not the model or screen size.

| macOS | Apple silicon | Intel |
|---|---|---|
| 26 Tahoe | Not tested yet | Not tested yet |
| 15 Sequoia | Not tested yet | Not tested yet |
| 14 Sonoma | Not tested yet | Not tested yet |
| 13 Ventura | Not tested yet | Not tested yet |

If you run the checklist below, please open an issue with your result so this table can be updated.

### Test checklist

To see your chip and macOS version, open the Apple menu > About This Mac.

- [ ] `bash build.sh` finishes with "Done. Hand is in your menu bar."
- [ ] The hand icon appears in the menu bar, dimmed
- [ ] After you allow Accessibility, **fn + H** turns the microphone on, and pressing it again turns it off
- [ ] **fn + H** does not also show the desktop
- [ ] "Scroll down" asks for permission, outlines the window, and scrolls after "allow"
- [ ] "Keep scrolling down" continues until "stop"
- [ ] "Click" and a button's name works in Safari, in Chrome and in one other app
- [ ] "Show numbers" puts labels in the right places, also on a second display if you have one
- [ ] "Type hello" types into a text field
- [ ] "Start dictation" and "stop dictation" work
- [ ] A phrase of your own runs the steps you ticked
- [ ] The microphone turns itself off after 20 seconds without a command

### Sharing a built app

- `build.sh` builds for the chip of the Mac it runs on. An app built on Apple silicon does not open on an Intel Mac, so build it on each kind.
- The app is not signed with an Apple Developer account, so macOS blocks or warns about a copy that was downloaded. Building it from source avoids this.

## Known limits

- Commands are in English (India, US or UK).
- Shortcuts assume a US keyboard layout. Typed text works with any layout.
- "Close all browser tabs" may miss windows on another desktop or in full screen.
- Some apps don't describe their buttons to macOS, so only the grid works there.

## How it works

```
microphone → Speech.swift → CommandParser.swift → Executor.swift → Input.swift
                                                       │
                                     Permissions.swift ┤ may I?
                                    ScreenReader.swift ┘ where is it?
```

| File | Job |
|---|---|
| `App.swift` | Startup, menu, dictation, help |
| `HotKey.swift` | fn + H |
| `Speech.swift` | Microphone and speech recognition |
| `CommandParser.swift` | Turns a sentence into commands |
| `Executor.swift` | Checks permission, then runs commands and phrases |
| `ScreenReader.swift` | Finds buttons, windows and the current website |
| `Input.swift` | Mouse, keyboard, scrolling and media keys |
| `Permissions.swift`, `PermissionPanel.swift` | Remembering and asking for permission |
| `Routines.swift`, `RoutinePanel.swift` | Your own phrases and the panel to edit them |
| `Overlays.swift` | Numbers, grid, outline and status bubble |

## Development

Run the tests for the parser, permissions and phrases:

```bash
bash test.sh
```

- To add a shortcut phrase, edit `phraseKeys` in `Sources/CommandParser.swift`.
- To add a nickname for an app, edit `appNicknames` in `Sources/Executor.swift`.

Bug reports are most useful with your macOS version, the app you were using, and what the status bubble showed.

## License

[MIT](LICENSE)
