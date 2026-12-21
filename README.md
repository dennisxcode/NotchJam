<img src="docs/icon.png" width="128" alt="NotchJam's icon: a cat looking out from under a notch">

# NotchJam

A cat in your Mac's notch that nods to the beat of whatever you're playing.

<img src="docs/demos/main.webp" width="640" alt="The notch widens to show Last Christmas by Wham!, shrinks to the cover and a soundwave, and a cat starts nodding. Under the pointer it opens, with the song, controls and a larger cat.">

NotchJam listens to the sound itself, so it isn't tied to one player.

## What it does

- **New song:** the notch widens to show the cover, title and artist.
- **While it plays:** the cover sits on the left and a soundwave in the cover's colors on the right. Once the beat is found, the cat takes the soundwave's place, unless you'd rather keep the soundwave.
- **Hover:** the notch opens, with playback controls and a gear for the settings.
- **Music stops:** everything slides away.

It follows Spotify, Apple Music, and music in Chrome, Safari and Edge. Brave and Vivaldi should work too, but are less tested.

## Features

<table>
<tr>
<td width="50%" valign="top"><img src="docs/demos/controls.webp" alt="butterflies. by Brent Faiyaz is paused, resumed and skipped to Best Part by Daniel Caesar from the open notch."><br><b>Playback controls</b><br>Hover to pause or skip. Click the cover to go to the player.</td>
<td width="50%" valign="top"><img src="docs/demos/clip.webp" alt="A spinning raccoon dances to Take On Me, then an orange blob takes over."><br><b>Pick a dancer</b><br>The cat, a spinning raccoon, a bouncy blob, a hopping frog, a thumping speaker, your own GIF, MP4 or MOV, or no dancer, just the soundwave. Each app can have its own.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/demos/speed.webp" alt="The cat nods to Bad Habit at half, normal and double speed."><br><b>Half or double speed</b><br>For songs that feel slower or faster than they are. Remembered for each song.</td>
<td width="50%" valign="top"><img src="docs/demos/catonly.webp" alt="The open notch shows only a large cat, nodding to Billie Jean."><br><b>Just the dancer</b><br>Choose what the open notch shows: the dancer, the song, or the controls too.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/demos/down.webp" alt="The notch grows downwards to announce Get Lucky, then shrinks."><br><b>Two ways to announce a song</b><br>Sideways, as above, or downwards.</td>
<td width="50%" valign="top"><img src="docs/demos/video.webp" alt="A pancake tutorial shows its thumbnail and a soundwave, but no cat."><br><b>No cat without music</b><br>Other videos get a soundwave, or nothing at all if you prefer.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/demos/notchless.webp" alt="On a screen without a notch, a small bar appears for Clementine by grentperez and opens under the pointer."><br><b>No notch needed</b><br>Other Macs get a small bar that only appears while something plays.</td>
<td width="50%" valign="top"><img src="docs/demos/tap.webp" alt="The cat nods between the beats of September by Earth, Wind &amp; Fire. Under it, a hint says to tap 4 times or press Control Option Command T. Over the cat the pointer turns into a baton and taps it four times in time; each tap sends out a ring, the hint counts the taps and says In step, and the cat nods on the beat."><br><b>Tap to fix the beat</b><br>Cat off the beat? Open the notch and tap the dancer 4 times in time, or hold ⌃⌥⌘ and tap T from any app. Over the dancer, the pointer turns into a baton.</td>
</tr>
<tr>
<td colspan="2" valign="top"><b>Also in the settings</b><ul><li>The size of the dancer</li><li>The soundwave: bars, bouncing dots, or a line that draws the sound itself like an oscilloscope; growing from the middle or the bottom; its size, color, number of bars and how it moves; and a pulse on every beat</li><li>Dance harder when the music gets louder</li><li>Which apps to listen to</li><li>Which display to appear on</li><li>Timing for each set of headphones or speakers</li><li>Stay open while music plays</li><li>Hide in fullscreen</li><li>Keyboard shortcuts: ⌃⌥⌘J to show and hide, ⌃⌥⌘T to tap the beat</li><li>Open at login</li></ul></td>
</tr>
</table>

<sub>The demos are made from NotchJam's own interface, with simulated sound. Songs and covers belong to their artists and labels, who have no connection to NotchJam.</sub>

## Install

You need an Apple silicon Mac with macOS 15 or later. A notch is nice but not required.

1. Download `NotchJam.zip` from [Releases](../../releases), unzip it and move NotchJam to Applications.
2. Open it. macOS blocks it, because the app isn't notarized by Apple. Click Done.
3. Go to System Settings → Privacy & Security, scroll down and click **Open Anyway**.
4. Play something and allow what macOS asks for.

If you'd rather not skip that check, [build it yourself](#build-it-yourself).

NotchJam has no Dock or menu bar icon. To change settings or quit, hover over the notch and click the gear, or open the app again. ⌃⌥⌘J hides it and brings it back.

| macOS asks for | NotchJam uses it to |
|---|---|
| System audio recording | hear the beat |
| Control of Spotify | read the song and cover, and play, pause or skip |
| Control of your browser | see which tab is playing, and whether it's music |

macOS may ask again after an update. When one is out, a dot appears on the gear, and the settings can install it and reopen NotchJam for you.

## Privacy

There are no accounts and no analytics. Sound is analyzed in memory, then dropped. It is never saved or sent.

NotchJam goes online for three things:

- It downloads the current song's cover from Spotify.
- Once a day, it asks GitHub for the newest version's number, and puts a dot on the gear when there's an update. Only if you click Install and Reopen does it download that release, from GitHub. You can turn the daily check off in the settings.
- It loads the page of the YouTube video you're playing, without your cookies, to see whether YouTube lists it as music. It does say no to YouTube's tracking, which skips the cookie notice some countries get.

To find that video, it reads the titles and addresses of your open tabs. Those stay on your Mac.

Beat corrections are saved on your Mac under a fingerprint of each song, not its name.

## When the beat is off

The beat is worked out by listening, so it isn't always right. Clear drums work best. Soft, very syncopated or free-flowing music may take a while, be off, or never get a cat.

The Beat page in the settings can help:

- **Speed** fixes a cat nodding at half or double time.
- **Nod on the offbeat** fixes one that nods between beats.
- **Timing** makes up for the delay of headphones and speakers.

Speed and offbeat are remembered for each song, and Timing for each output.

Still off? Hover to open the notch and tap the dancer along with the beat, four times or more. Or, from any app, hold ⌃⌥⌘ and tap T in time; the notch opens so you can watch. The hint under the dancer counts your taps. It follows them for the rest of the song, and remembers the tempo for next time.

## Known limits

- When YouTube's page can't be read, NotchJam guesses from the title and channel, such as "(Official Video)" or a "Topic" channel. Without such a sign it stays unsure; turn on **Dance when unsure** to get the cat anyway.
- A browser counts as one app, so sound from another tab can confuse the beat. Browsers play every tab's sound through one process, so macOS can't hear them apart.
- Titles and controls for everything except Spotify use a private part of macOS. An update could break them, and NotchJam would then follow only Spotify.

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
| `Tools` | draws the blob, frog and speaker, and the icon's layers |

## Credits and license

The code is under the [MIT license](LICENSE). The notch's design was inspired by [Vorssaint](https://github.com/vorssaint/vorssaint-utils), without using its code.
