<img src="docs/icon.png" width="128" alt="NotchJam's icon: a cat looking out from under a notch">

# NotchJam

A cat in your Mac's notch that nods to the beat of whatever you're playing.

<img src="docs/demo.webp" width="640" alt="The notch widens to show Bad Habit by Steve Lacy, shrinks to the cover and a soundwave, and a cat starts nodding. Under the pointer it opens, with the song, controls and a larger cat.">

<sub>Made from NotchJam's own interface, with a simulated soundwave. Song and cover: "Bad Habit" by Steve Lacy, who has no connection to NotchJam.</sub>

Inspired by [Cat Jam Synced](https://github.com/BlafKing/spicetify-cat-jam-synced) for Spicetify. NotchJam is a Mac app that listens to the sound itself, so it isn't tied to one player.

## What it does

- **New song:** the notch widens to show the cover, title and artist.
- **While it plays:** the cover sits on the left and a soundwave in the cover's colors on the right. Once the beat is found, the cat takes the soundwave's place.
- **Hover:** the notch opens, with playback controls and a gear for the settings. Click the cover to go to the player.
- **Music stops:** everything slides away.

It follows Spotify, and music in Chrome and Safari. Apple Music and Microsoft Edge can be turned on in the settings, but are less tested. Videos that aren't music get a soundwave and no cat, or nothing at all if you prefer. NotchJam can also hide in fullscreen.

You can swap the cat for your own GIF, MP4 or MOV.

## Install

You need an Apple silicon Mac with macOS 15 or later. A notch is nice but not required.

1. Download `NotchJam.zip` from [Releases](../../releases), unzip it and move NotchJam to Applications.
2. Open it. macOS blocks it, because the app isn't notarized by Apple. Click Done.
3. Go to System Settings → Privacy & Security, scroll down and click **Open Anyway**.
4. Play something and allow what macOS asks for.

If you'd rather not skip that check, [build it yourself](#build-it-yourself).

NotchJam has no Dock or menu bar icon. To change settings or quit, hover over the notch and click the gear, or open the app again.

| macOS asks for | NotchJam uses it to |
|---|---|
| System audio recording | hear the beat |
| Control of Spotify | read the song and cover, and play, pause or skip |
| Control of your browser | see which tab is playing, and whether it's music |

macOS may ask again after an update. NotchJam doesn't look for updates by itself; use **Check for Updates…** in the settings.

## Privacy

There are no accounts and no analytics. Sound is analyzed in memory, then dropped. It is never saved or sent.

NotchJam goes online for two things:

- It downloads the current song's cover from Spotify.
- It loads the page of the YouTube video you're playing, without your cookies, to see whether YouTube lists it as music.

To find that video, it reads the titles and addresses of your open tabs. Those stay on your Mac.

Beat corrections are saved on your Mac under a fingerprint of each song, not its name.

## When the beat is off

The beat is worked out by listening, so it isn't always right. Clear drums work best. Soft, very syncopated or free-flowing music may take a while, be off, or never get a cat.

The Beat page in the settings can help:

- **Speed** fixes a cat nodding at half or double time.
- **Nod on the offbeat** fixes one that nods between beats.
- **Timing** makes up for the delay of headphones and speakers.

Speed and offbeat are remembered for each song, and Timing for each output.

## Known limits

- Where YouTube shows a cookie notice first, as in Europe, NotchJam may not be able to tell music from other videos. Turn on **Dance when unsure** to get the cat anyway.
- A browser counts as one app, so sound from another tab can confuse the beat.
- Titles and controls for everything except Spotify use a private part of macOS. An update could break them, and NotchJam would then follow only Spotify.
- On a laptop, it only appears on the built-in display.

## Build it yourself

With Xcode 27 installed:

```sh
./build.sh --run
```

This makes `build/NotchJam.app`. macOS treats each build as a new app and asks for permission again, unless you sign with your own certificate:

```sh
NOTCHJAM_IDENTITY="Apple Development" ./build.sh --run
```

`swift test` runs the tests. `swift run -c release BeatCheck <folder>` measures the beat tracker against a folder of GarageBand's Apple Loops, whose tempos are known.

| Folder | Contents |
|---|---|
| `Sources/NotchJamCore` | beat tracking, and telling music from other media |
| `Sources/NotchJam` | the app |
| `Helper` | reads what macOS says is playing |

## Credits and license

The code is under the [MIT license](LICENSE). The notch's design was inspired by [Vorssaint](https://github.com/vorssaint/vorssaint-utils), without using its code.

The cat clip, which the icon also uses, is **not** covered by that license, and neither is the album cover in the demo. The clip is a well-known meme, taken from Cat Jam Synced, and I don't know who owns it. If it's yours and you want it removed, please open an issue.
