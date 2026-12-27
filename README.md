<p align="center"><img src="Icon/icon.png" width="200" alt="Hand app icon: a robot hand touching a glowing blue ring"></p>

# Hand

**Control your Mac with your voice.** Scroll, click, type, open apps, and run whole routines by saying a phrase you made up yourself.

Hand is a small menu bar app written in Swift. It has no dependencies, no account and no server, and it asks before it touches any app or website.

> "Scroll down." "Click Sign in." "Open Notes then type buy milk." "Start my day."

## Features

- **Wakes when called:** Hand ignores everything until someone says **"hi hand"** or **"hand"**.
- **Voice control:** scroll, click, drag, type, press shortcuts, switch apps, browse the web, change the volume.
- **Click by name or number:** say "click Save", or "show numbers" to label everything you can click.
- **Your own phrases:** write a phrase, tick what it should do, and say it.
- **Permission first:** Hand asks once for each app and each website, and outlines what it is about to act on.
- **Talks back:** Hand speaks its replies with the free voices built into macOS.
- **Games and jokes:** rock paper scissors, voice racer, Simon says, drawing by voice, high fives and more.
- **Your day in the drop-down:** today's reminders and meetings with boxes to tick, and the coming days below.
- **Copied items and reminders:** paste anything you copied recently, mark it important, or say "remind me about this at 5".
- **Ask an AI about your screen:** "ask Claude what this error means" sends a screenshot and your question to Claude, ChatGPT or Gemini.
- **Dictation:** type by talking into any app.
- **On-device speech** where macOS supports it for your language.

## Requirements

- macOS 13 Ventura or later
- A Mac with Apple silicon or Intel
- Apple's command line tools (`xcode-select --install`)
- Dictation turned on in System Settings > Keyboard, so your Mac can recognize "hi hand" by itself

See [Compatibility](#compatibility) for what has been tested.

## Install

Get the code with `git clone` (best, because Hand can then update itself) or as a download. Then in Terminal, inside its folder:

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
   | Screen Recording | Only for asking an AI about your screen. macOS asks the first time you do that |

2. Open any page and say **"hi hand"**, then **"scroll down"**.
3. When Hand asks about that app or site, say **"allow"**.

Say **"hand, help"** to see the commands.

## Waking it

- Say **"hi hand"**, "hey hand" or just **"hand"**. The hand in the menu bar lights up and Hand takes commands.
- Or say it in one go: **"hand, scroll down"**.
- After 20 seconds without a command, or a minute of silence while dictating, Hand goes back to waiting. It stays awake while it is scrolling continuously, dragging or waiting for your permission, so it can still hear "stop" or "allow".
- Say **"stop listening"** to send it back to waiting at once.
- Anyone's voice can wake it. Hand does not recognize who is speaking.
- "Hand" is also an ordinary word, so on its own it works only by itself or straight before a command. "Hand me the pen" does nothing.

The microphone stays on while Hand waits, because it has to hear its name, so macOS shows its microphone indicator.

### Turning Hand on and off

To quit Hand, right-click its icon and choose **Quit Hand**, or say "hand, quit hand". To keep it in the Dock as well, choose **Show in Dock** there.

Click the hand icon in the menu bar and use the switch at the top, or right-click the icon and choose **Turn Hand Off**. While it is off, the icon is crossed out, the microphone is closed and "hi hand" does nothing. Hand remembers this after a restart. Reading selected text aloud and **Run Now** still work, because you start those yourself.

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
| Change tabs | "go to the 3rd tab", "last tab", "4th last tab", "go to the Gmail tab", "next tab" |
| Control sound | "volume up", "mute", "pause", "next song" |
| Wake Hand, or send it back to waiting | "hi hand", "stop listening" |

**Tabs:** for a name, Hand picks the open tab whose title is closest, in any window of the browser. "Go to YouTube" moves to an open YouTube tab if there is one, and opens the site if not. "4th last tab" and "last 4th tab" both count from the end.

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

## Your day

Click the hand icon. The **Reminders** page opens on today:

```
▾ Today, 27 Dec
   ☐ 📅 Meeting @ 12 PM
   ☐ Book flight @ 6 PM
   ☐ Submit assignment
▸ 28 Dec (3)
▸ 29 Dec (4)
```

- Click a day to open or close it. **Late** holds what was due earlier, and **No date** the rest.
- Tick something to complete it. Reminders are then complete in Apple's Reminders app too. What you finished today stays crossed out until midnight, so you can untick it.
- Meetings come from Apple's Calendar app, two weeks ahead. Add your Google or Outlook account in System Settings > Internet Accounts to see those. Hand never changes your calendar: a ticked meeting is remembered only in Hand. All-day events and meetings you declined are left out.
- Hand asks before it reads either one. Press **Show My Reminders** and **Show My Meetings** the first time.
- "Show my reminders" opens the page by voice.
- Your phrases are on the **My Phrases** page.

## Copied items and reminders

| Say | What happens |
|---|---|
| "paste the last item", "paste the second last item", "paste 3" | Pastes from the last 30 things you copied. 1 is the newest |
| "paste the invoice link" | Pastes the copied text that fits those words best |
| "mark this important", "mark number 2 important" | Keeps the item until you remove it |
| "paste important 1", "show important items" | Uses only the important ones |
| "show copied items" | Opens the list, with buttons to paste, mark, remind and remove |
| "remind me about this at 5" | Makes a reminder with the text you copied last |
| "remind me to call Rahul tomorrow at 10" | Makes any reminder |
| "remind me to submit the assignment today" | Puts it on today's list without a time, so it does not notify |

- Reminders go into Apple's Reminders app, so they notify you even when Hand is closed, and on your iPhone if you use iCloud. macOS asks for permission the first time.
- Times can be "in 20 minutes", "at 5:30 pm", "tonight", "tomorrow morning" or "Monday at 9". Without a time, Hand asks for one.
- Only text is remembered, not pictures or files.
- **Privacy:** recent items are kept in memory and forgotten when Hand quits. Only important ones are saved, unencrypted, in Hand's settings, so don't mark passwords. Items that password managers mark as secret are skipped, but a password copied from an ordinary note is not. To stop all this, turn off **Remember Copied Items** in the right-click menu.
- Newer macOS versions may ask whether Hand can paste from other apps. Allow it, or the list stays empty.

## Ask an AI about your screen

| Say | What happens |
|---|---|
| "hand, ask Claude what this error means" | Sends a picture of your screen and the question in a new chat |
| "ask GPT ..." or "ask Gemini ..." | The same with ChatGPT or Gemini |
| "ask Claude in the old chat why" | Continues the chat in front of you, or the last one Hand started |
| "ask Claude what is in this window" | Sends only the front window |
| "select an area and ask Claude ..." | Lets you drag over the part to send |
| "ask Claude without a screenshot ..." | Sends only the question |
| "ask Claude" | Hand waits for your question |

**Hand reads the answer aloud** and shows it in a small window. Click **Stop Reading** to stop it.

**In the background:** if [Claude Code](https://code.claude.com/docs/en/setup) is installed and signed in, "ask Claude" uses it and no window opens at all. It needs a paid Claude plan or a Console account. Hand lets it look at the picture and nothing else. These chats are separate from the ones on claude.ai.

**In the browser:** ChatGPT, Gemini, and Claude without Claude Code. The chat comes to the front for a few seconds while Hand pastes and sends, and then you get your app back. Leave that chat as the open tab of its window until you hear the answer.

- It uses the website in your browser, with the account you are signed in to there. No API key is needed, and your plan's limits apply.
- It works in Chrome, Safari and the other browsers Hand knows, not in the desktop apps.
- **Everything visible on your screen goes to that company.** Hand asks first, separately for each AI. "Always allow" stops it asking, so choose that only if you are happy with anyone nearby saying it.
- The picture is not kept on your Mac, and your clipboard is put back afterwards.
- Don't switch windows while Hand is pasting. It stops if the chat is no longer in front. "Stop" cancels.
- These websites change now and then, which can break this until Hand is updated.

## Voice

Hand makes a short sound when you wake it. It speaks when it needs permission, when something goes wrong, and during jokes and games. It stays silent for commands that simply work.

- Right-click the menu bar icon and open **Voice** to choose a voice or turn speech off. There are Indian, US and UK English voices, Hindi, and the funny ones like Zarvox, depending on what your Mac has installed.
- The basic voices sound robotic. **Get More Free Voices…** opens System Settings, where **System voice > Manage Voices** has free Enhanced and Premium versions. Until you choose a voice yourself, Hand uses the best English one installed.
- Hand does not listen while it is talking, so it never obeys itself.

### Read selected text aloud

Select text in any app, right-click it and choose **Services > Speak with Hand**. Some apps show it directly in the right-click menu. Click the hand icon in the menu bar to stop.

It uses the voice you chose, and switches to a Hindi voice for Hindi script. It works while the microphone is off, and the text never leaves your Mac.

## Play

| Say | What happens |
|---|---|
| "hand, let's play" | Rock paper scissors. Say your move; Hand keeps score |
| "hand, voice racer" | Numbers pop up around the screen. Clear 20 of them as fast as you can by saying them |
| "hand, Simon says" | Say the word only when Simon says. It gets faster |
| "hand, let's draw" | Draw by voice: "draw a red circle", "draw a cat", "go left", "jump up", "bigger", "undo" |
| "hand, high five" | You get one, with confetti |
| "flip a coin", "roll the dice", "pick a number between 1 and 10" | Quick decisions |
| "tell me a joke", "another joke" | 24 jokes of mixed quality |
| "be a butler", "be sarcastic", "be filmy", "be friendly", "be quiet" | Changes how Hand replies |

Say **"stop"** to leave a game. Everything is also in the right-click menu under **Play** and **Personality**.

Games run on a see-through layer above your screen. While one is open, nothing you say reaches your other apps, so games never ask for permission. Drawings are not saved: take a screenshot to keep one.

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

- After "hi hand", speech is recognized by Apple's Speech framework. It stays on your Mac when macOS supports that for your language; otherwise Apple processes it. The right-click menu shows which one applies.
- Hand has no analytics and no server, and does not save audio or transcripts.
- Reminders and meetings are read when you open the drop-down and are not sent anywhere.
- Copied text never leaves your Mac, unless you make a reminder and your Reminders sync with iCloud.
- Your screen is sent somewhere only when you ask an AI about it, and only to the one you name.
- Your phrases and permissions are stored in Hand's preferences on your Mac.
- While waiting for "hi hand", everything is recognized on your Mac and ignored. Nothing is sent to Apple. If your Mac cannot do that, Hand does not listen in the background.

## Battery, memory and storage

- **Waiting costs little.** While waiting for "hi hand", Hand only measures how loud the microphone is. Speech recognition starts when someone may be talking and stops after two quiet seconds.
- **It rests with your Mac.** The microphone turns off when the screen sleeps or you switch user, so Hand does not keep your Mac awake. It comes back with the screen.
- **Other apps are left alone.** Browsers and apps like Slack work harder while their buttons are being read, so Hand asks for that only while it is in use.
- **Nothing is kept in memory for later.** Games, the panel and the voice load when used.
- A noisy room, music or a TV keeps recognition running and uses more battery. Turn Hand off from its icon then.

## Updating

Right-click the hand icon and choose **Check for Updates…**, or say "hand, check for updates".

- Hand looks in the folder it was built from. If the code there is newer than the running app, it offers to build it, then closes and reopens.
- If you got that folder with `git clone`, Hand first gets the newest version from GitHub. With a downloaded copy, replace the files yourself and then check for updates.
- If a build fails, your current version keeps running.
- macOS may ask once whether Hand can read the folder. It asks for Hand's other permissions again after each update, unless you have an Apple developer certificate, which the build then uses by itself.
- Keep the folder. If you move it, run `bash build.sh` there once.

## Troubleshooting

| Problem | Try this |
|---|---|
| It hears me but nothing happens | Check that Hand is on in System Settings > Privacy & Security > Accessibility |
| "Turn on Dictation" appears | Turn on Dictation in System Settings > Keyboard |
| No hand icon in the menu bar | The menu bar is full, or the notch hides it. Open Hand again from Spotlight or `~/Applications` to get its window, or say "hand, show hand". Hand also moves to the Dock when it notices this. To move the icon, hold Command and drag it towards the clock. On newer macOS versions, check System Settings > Menu Bar too |
| It won't close | Say "hand, quit hand", or run `pkill -x Hand` in Terminal |
| It is not listening | Right-click the hand icon: the second line says what is wrong. **Copy Problem Report** copies the details, without anything you said |
| "Hi hand" does nothing | Click the hand icon and check that the switch is on. Try "hey hand", and check that Dictation is on in System Settings > Keyboard |
| It wakes by accident, or videos set it off | Use headphones, or turn Hand off from its icon when you don't need it |
| "Speak with Hand" is missing | Open Hand once, then turn it on in System Settings > Keyboard > Keyboard Shortcuts > Services > Text. Restart the app you are reading in |
| It can't find a button | Say "show numbers". If the app has none, say "show grid" |
| It mishears me | Change **Language** in the right-click menu |
| Permissions are asked again after a rebuild | Expected without an Apple developer certificate: macOS treats each build as a new app |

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
- [ ] "Hi hand" and "hand" both wake it, and the icon lights up
- [ ] "Hand, scroll down" works in one go
- [ ] Commands do nothing before the wake word
- [ ] "Scroll down" asks for permission, outlines the window, and scrolls after "allow"
- [ ] "Keep scrolling down" continues until "stop"
- [ ] "Click" and a button's name works in Safari, in Chrome and in one other app
- [ ] "Show numbers" puts labels in the right places, also on a second display if you have one
- [ ] "Type hello" types into a text field
- [ ] "Start dictation" and "stop dictation" work
- [ ] "Go to the 3rd tab", "last tab" and "go to the Gmail tab" work in Chrome and Safari
- [ ] Right-click on selected text > Services > Speak with Hand reads it aloud
- [ ] The switch turns Hand off and on, the icon is crossed out while off, and it stays off after a restart
- [ ] "Ask Claude what is this" sends a picture and the question; "in the old chat" continues it. The same for GPT and Gemini
- [ ] **Check for Updates…** says it is up to date, and offers an update after a file in `Sources` changes
- [ ] The drop-down opens on today's reminders; ticking one completes it in the Reminders app, and unticking brings it back
- [ ] After copying three texts, "paste the second last item" and "mark this important" work, and "remind me about this in 2 minutes" notifies you
- [ ] Hand speaks, and does not react to its own voice
- [ ] Each game starts, plays and ends with "stop"
- [ ] A phrase of your own runs the steps you ticked
- [ ] The icon dims again after 20 seconds without a command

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
| `Speech.swift` | Microphone and speech recognition |
| `VoiceGate.swift` | Notices when someone may be talking |
| `CommandParser.swift` | Turns a sentence into commands |
| `Executor.swift` | Checks permission, then runs commands and phrases |
| `ScreenReader.swift` | Finds buttons, windows and the current website |
| `Input.swift` | Mouse, keyboard, scrolling and media keys |
| `Permissions.swift`, `PermissionPanel.swift` | Remembering and asking for permission |
| `Routines.swift`, `RoutinePanel.swift` | Your own phrases and the panel to edit them |
| `Play.swift`, `Scenes.swift`, `PlayRoom.swift` | Rules, looks and running of the games |
| `Tabs.swift` | Which tab you meant |
| `Voice.swift` | Speaking |
| `Ask.swift`, `Asker.swift`, `ClaudeCode.swift`, `AnswerWindow.swift` | Asking an AI about the screen, and its answer |
| `Copied.swift`, `Clipboard.swift`, `CopiedWindow.swift`, `When.swift` | Copied items and spoken times |
| `Agenda.swift`, `Planner.swift`, `DayList.swift` | Reminders and meetings by day |
| `Updater.swift` | Check for Updates |
| `Overlays.swift` | Numbers, grid, outline and status bubble |

## Development

Run the tests for the parser, permissions, phrases and games:

```bash
bash test.sh
```

- To add a shortcut phrase, edit `phraseKeys` in `Sources/CommandParser.swift`.
- To add a joke, edit `JokeDeck` in `Sources/Play.swift`. Personality lines are in the same file.
- To add a nickname for an app, edit `appNicknames` in `Sources/Executor.swift`.

Bug reports are most useful with your macOS version, the app you were using, and what the status bubble showed.

## License

[MIT](LICENSE)
