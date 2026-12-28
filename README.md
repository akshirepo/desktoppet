# DesktopPet

A little pixel-art pet that lives on your Mac. Pick a corgi or a sheep, or have both. It wanders along the bottom of your screen, hops onto windows, hangs off their edges, and has needs you look after: hunger, thirst, happiness, energy and cleanliness.

## Requirements

- macOS 14 or later
- Swift 6 toolchain: Xcode, or just the Command Line Tools (`xcode-select --install`)

## Install

```bash
git clone https://github.com/akshirepo/desktoppet.git
cd desktoppet
./scripts/bundle.sh
cp -R build/DesktopPet.app /Applications/
open /Applications/DesktopPet.app
```

The pet shows up in the bottom-right corner and its icon appears in the menu bar. There's no Dock icon.

The app isn't signed with a developer certificate. You built it yourself, so macOS runs it, but if you send the built app to someone else they'll need to right-click it and choose **Open** the first time.

To start it automatically, turn on **Launch at Login** in the menu. This only works once the app is in `/Applications`. If macOS asks, allow DesktopPet under System Settings > General > Login Items.

## Playing

- **Pet it:** click it, or rest your cursor on it. Hearts float up.
- **Tickle it:** rub the cursor quickly back and forth over it.
- **Throw it:** let go of it while your hand is moving. It flies off, bounces off the sides of the screen and lands on its wool. Hold still before you let go and you just put it down.
- **Play fetch:** pick **Play Ball**, grab the ball out of the air and throw it. The pet runs after it, brings it back and holds it out for another go. Leave it hanging there and it plays by itself.
- **Teach it tricks:** each has a sign you give with the mouse. It gets them wrong at first and better every time; after a dozen tries it knows one by heart. **Tricks** in the menu lists them, with stars for how well it knows each.
  - *give a paw:* double-click it
  - *spin*, from level 2: circle once around it with the cursor
  - *roll over*, from level 4: go over its head to the other side and back
  - *backflip*, from level 7: go from the pet straight up past its head, twice, fast
- **Have both out:** pick **Character > Both** and the corgi and the sheep share your screen. They touch noses, pass a ball to and fro, play tag, watch one TV together, nap head to head, read and listen to music side by side. They come up with it themselves, more of it when you're not busy. **Together** in the menu asks for one of these now. Pet one and the other comes over for its share; teach one a trick and the other may have a go too. Each keeps its own name, needs and level, and they take turns asking for things.
- **Change the channel:** click its TV. See [below](#whats-on-tv) for putting your own shows on.
- **Pick it up:** drag it anywhere. Drop it next to a window and it holds on:
  - just above a window's top edge: sits on the edge with its legs dangling
  - just below the top edge: peeks over it, body hidden behind the window
  - under the bottom edge: hangs on with its front paws
  - next to a side edge: clings to the side

  It rides along when you move the window and lets go after 30 to 40 minutes, or when the window closes.

  Drop it next to the left or right edge of a display and it slips just past the edge of the screen and peeks back in. Near the floor it pokes its head and a front leg back out; higher up it hangs on to the screen edge with both paws, head peeking in. While it's hidden it stays quiet: no bubbles, hearts or walking around. It comes back out after 30 to 40 minutes; pick it up to end it early. Where two displays meet side by side there's no edge to hide behind, so it doesn't peek there.
- **Home:** the bottom-right corner of your desktop. It hangs out there reading, listening to music, watching TV and playing with its ball. When you play ball it stays where it caught it and kicks it around there; it wanders home later.
- **Idle:** leave the Mac alone for 90 seconds, or watch something full screen, and it falls asleep.
- **Hello:** come back to the Mac and it's pleased to see you: a wag after a short break, a wave and a few words after an hour, "Good morning" on a new day. It lets you settle in for ten minutes before it asks for anything. It also counts the days: a week together, a month, every hundred days and every year. New levels get a little cheer.
- **When you talk:** dictate something and it looks up, pricks an ear until you're done, and nods. A microphone that stays on longer than about 45 seconds is a call: then it stays put, asks for nothing and makes no sound. It only checks whether a microphone is on. It never hears what you say, and macOS doesn't ask for permission.
- **Your music:** play something in Music, Spotify, TIDAL or Deezer and it puts its headphones on too. It takes them off when the music stops. It knows that one of them is playing, not what.
- **Focus timer:** pick 15, 25 or 50 minutes in the menu. It sits down with its book and asks for nothing, and the minutes left show next to the menu bar icon. When the time is up it comes over to say so. In a call it waits until you've hung up.
- **Your battery:** it runs on it too. At 20% it yawns, says so and gets sleepy: it takes things slowly and naps for a few minutes every so often. At 10% it comes over to ask for the charger, in a call or full screen from where it is. Plug it in and it's wide awake again. On a Mac without a battery it never tires.
- **New Year:** on January 1 it wishes you a happy new year, with fireworks. If you're up at midnight, that's when.
- **Needs:** they drop slowly. While it rests (asleep, put away, the screen locked or the app closed) they drop at a quarter of the speed and stop at 40, so it's peckish after a weekend, not miserable.
- **Little things to say:** speech and thought bubbles in each pet's own voice, like "Snack break?" when hungry or "My wool is fuzzy…" when the sheep wants a bath. It also says hi, thanks you after you help, and sometimes just keeps you company. The lines live in `Assets/Bubbles/messages.json` if you want to change them.
- **Daily routine:** what it does follows what just happened. Running around makes it thirsty and hungry, so after a chase it sits to catch its breath and then asks for water. While you're playing with it, it's lively and stays close. When you're busy it heads home and settles down with TV, a book or some music for minutes at a time, and after about 15 quiet minutes it comes over to ask you to play. It yawns before it sleeps and when it wakes up.
- **Eating and drinking:** it takes a mouthful, chews and looks up, and the bowl goes down between mouthfuls, from full to half to empty.
- **A real bath:** the tub drops in, it hops over the rim and washes: it scrubs, splashes, ducks under and comes up with foam on its cap. Then it climbs out and shakes itself dry.
- **Smooth moves:** it doesn't jump between poses. It finishes its step before it stops, sits down and stands up, lies down to sleep, gets into the bath, picks up its book, puts on headphones and settles in front of the TV, with an animation for each move.
- **More than one display:** with external monitors connected it travels between them. It walks across where two displays meet side by side (hopping a step when one floor sits higher), leaps up or hops down between a laptop and a monitor stacked above it, and follows you across in **Chase Me**. It's drawn at the same physical size on every display.
- **Asking for help:** when a need gets low it comes over to your cursor and waits there, with a bubble showing what it wants (food, a bath, play or a nap). Click it to give it that. Ignore it and it goes back to what it was doing and leaves you alone for 20 minutes, then 40, up to 2 hours; pet it or give it something and it starts over. In between, a small bubble now and then shows what it could do with. It never asks while you're away, in a call, in full screen, or busy with it. Turn it off with **Ask for Care** in the menu.

### Menu

Click the menu bar icon (its face, with its eyes closed while it sleeps) or right-click the pet:

- **Feed, Water, Play Ball, Chase Me, Bath, Nap**
- **Tricks:** what it can do, the sign for each, and how good it is at it
- **Focus Timer:** 15, 25 or 50 minutes, and **Stop** while it runs
- **Stats:** need levels and how long you've been together
- **Rename:** give the current pet a name
- **Character:** the corgi, the sheep or both. Each pet has its own name and stats. With both out, the menu bar menu is for the two of them, and right-clicking one is for just that one.
- **Together:** what the two can do together, when both are out
- **Speech Bubbles:** ten looks (soft colors, a dark one, a cloud, a comic strip and pixels) and eight fonts, in any mix. The pet shows you each one as you pick it.
- **Ask for Care:** let it ask for what it needs: coming to your cursor, begging, and "I'm hungry" bubbles. Turn it off and it stops asking; its needs still show in **Stats**. On by default.
- **Sign-in reminder:** if you sign in somewhere with a short-lived SSH certificate, it can tell you before that runs out. See [below](#sign-in-reminder).
- **Sounds:** cartoony sound effects for petting, eating, baths, snoring, footsteps, hops and the ball. Off by default.
- **Launch at Login**
- **Check for Updates:** asks GitHub now and tells you whether you have the newest version. The app also checks by itself, 20 seconds after launch and every 6 hours.
- **Update Available:** shows up at the top (with a small arrow next to the menu bar icon) when GitHub has a newer version. **Update and Restart** downloads it, builds it and starts the new version, and the menu counts along while it does. The first time it downloads about 110 MB, later only what changed. If it doesn't work, the menu says why and you can try again; the version you have keeps running. It needs the Command Line Tools and an app in a folder you can write to, like `/Applications`. The folder you first built it in isn't needed any more.

## What's on TV

Put GIFs in `~/Library/Application Support/DesktopPet/TV/` and they're on its TV: one each time it sits down to watch, another every minute or two, and the next one when you click the TV. New files are picked up the next time it watches. PNGs work as well, moving or not. Any size will do, but the screen is only 64 by 45 dots, so simple pictures with big shapes look best. About a minute of pictures in all is kept.

Without any you see what's always on, and a click gives you a moment of snow.

## Sign-in reminder

Some workplaces sign you in for a few hours at a time and hand you an SSH certificate that ends with the session. The pet can come over and tell you before it does, half an hour ahead and again with ten minutes left. When it has run out it comes over with a scared face, and when you have signed in again with a happy one. In a call it only says the last one, from where it is. An hourglass shows next to the menu bar icon meanwhile, and the menu has the time left and a switch.

It's off until you add `~/Library/Application Support/DesktopPet/signin.json`:

```json
{"name": "Work", "certificate": "~/.ssh/id_ed25519-cert.pub", "minutes": [30, 10]}
```

`name` is what the pet calls it. `minutes` is optional. The certificate is the public half of the sign-in and holds no secret. The pet reads its end date and nothing else, and sends it nowhere.

## Custom art

The corgi and sheep art is built into the app. To use your own, put a pack folder in `~/Library/Application Support/DesktopPet/` named `CorgiPack` or `SheepPack`. It overrides the built-in art for that character.

A pack is one folder per animation state with numbered PNG frames, plus a `manifest.json`. See `Assets/Packs/CorgiPack/manifest.json` for the format and the full list of states. Frames should face right; the app mirrors them when the pet walks left. Missing states fall back to `idle`.

A pack can also have `bridges`: one-shot transition animations between poses, like `stand>sit`, `sit>sleep`, `enter:watch` (getting into an activity from the standing or sitting pose) and `pair:walk>fetch`. Set `"reversed": true` to play a folder backwards, for example `sit>stand` from the `stand>sit` frames. Without bridges the pet switches poses directly. `happy` is the pet being petted while it sits; draw `happyStanding` as well and it stays on its feet when it was standing. A state can set `"posture"` (`stand`, `sit` or `lie`) and `"scale"` (a size correction for a pose drawn bigger or smaller than the rest).

A state can have a `life`, which keeps it from being one loop over and over. Its own frames are then a breath, and between breaths it rests on the first frame and now and then does an act, a short animation that starts and ends on that frame:

```json
"life": {
  "rest": [0.2, 1.8],
  "pace": [0.9, 1.15],
  "acts": {"lookLeft": {"folder": "acts/idle/lookLeft", "fps": 24, "every": [16, 50], "toward": "left"}}
}
```

`rest` is how many seconds it stays still between breaths (leave it out for something with a beat, like nodding to music), `pace` how much slower or quicker a breath can be, `swell` how much taller it gets breathing in (0.03 for deep sleep), and `every` how many seconds pass between two of the same act. Leave `every` out for an act it never does by itself. An act with `toward` (`left`, `right` or `up`, for a pet facing right) is also how it looks at your cursor when that comes by. A pose held for four frames or more inside an act lasts a little longer or shorter each time.

An act named `listen` is what it does while you talk. `"hold": [19, 73]` marks the frames that go round for as long as that lasts; the frames before are how it looks up, the ones after how it goes back. A pack without one carries on with what it's doing.

`turns` has the first half of turning round for a state, from its first frame to a front view; the app plays it back mirrored for the second half. Without one the picture flips over like a card. A state seen from the front can set `"front": true`, since it has nothing to turn, or `"keepsSide": true` when something stands beside it that can't swap sides, like the water bowl it asks with. A bridge with `"timed": true` plays exactly as drawn; the others are eased in and out.

`puffs` is for what floats up from a pose, so it doesn't repeat with the loop: `"puffs": {"from": [[116, 112]], "pictures": ["puffs/note-1.png"], "every": [0.5, 1.2]}`. `from` is one or more places to start from in canvas pixels. For a sleeping pose only `from` is needed: the app's Zzz rise from there.

`ball` is the ball it plays with: `"ball": {"picture": "ball.png", "held": [317, 165], "after": 0.29}`. The app throws that picture. `held` is where its paws close on it in `pair:roam>holdBall`, in `idle` canvas pixels, and `after` how many seconds into that bridge the drawn ball is there; until then the app's own moves to that spot. Leave both out for a pack that doesn't draw the catch, and `ball` out for a plain red ball.

For two pets out together a pack needs `ready` (standing, facing the other), `nuzzle` and `pass`, which start and end on the first `ready` frame, and `watchAlong`, watching a TV that the other one put up. `"meet": [320, 168]` is where `nuzzle` touches the other's nose, or where the ball is when `pass` kicks it, in canvas pixels, and `"touch": [25, 48]` the first and last frame it touches. A pack without one of these leaves that out.

`screen`, on the `watch` state, is where the TV's screen is: `"screen": {"corners": [[258, 162], [386, 154], [386, 244], [258, 238]], "on": 16}`. The corners are canvas pixels, clockwise from the top left, and `on` is the frame of `enter:watch` in which the picture comes on. Leave it out for a pack without a TV.

Edge peeking uses the states `peekEdge` (on the floor) and `holdEdge` (hanging on higher up) with the bridges `enter:peekEdge`, `exit:peekEdge`, `enter:holdEdge` and `exit:holdEdge`. Draw them facing right, peeking in from the **left** screen edge, with the same canvas size and anchor as `idle`. `enter:peekEdge` starts on the idle frame and ends on the first `peekEdge` frame; `enter:holdEdge` starts on the first `scared` frame (the pose it has while you carry it) and ends on the first `holdEdge` frame. The exits can be the entries reversed, but a pet that walks behind the edge should walk out facing the other way, so the sheep has its own. A pack without these states just lands normally when dropped by an edge.

The built-in frames have in-between frames added so they play at about 24 fps. A spec can carry `"crop": [x, y, w, h]` (canvas pixels from the top-left): the box the art stays inside, which is all the app keeps in memory. Leave it out and the whole canvas is used.

## Development

```bash
swift build          # build
swift test           # tests for the core logic (needs Xcode for XCTest on macOS)
```

- `Sources/CorgiCore`: all the logic (needs, behavior, movement, window edges) with no UI. It also builds and tests on Linux. `PetMind` makes every decision: what to do, when to rest, when to ask, when to say hello.
- `Sources/DesktopPet`: the macOS app (AppKit + SpriteKit). `PetController` tells `PetMind` what's going on and carries out what it decides.

`WorkdayTests` lives through nine-hour workdays with `PetMind` and prints how they went: how often it came over, how long it stuck with things, how long before it first asked. Run it after changing how often it does anything (`swift test --filter WorkdayTests`).

With Xcode installed, `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` also runs the app-side tests, which draw the pet off-screen. `FILM=/tmp/film swift test --filter FilmTests` films it moving, without a window: a folder of PNGs per scene (`SCENES=walk,sleep` for just those, `SCENES=both-tag` for the two of them, `SHOWS=` a folder of GIFs for the TV).

Debugging aids:

- **Debug Overlay:** open the menu with Option held to get it.
- **Recorder:** `kill -USR1 $(pgrep -x DesktopPet)` saves what the pet draws for the next 12 seconds, one PNG per tick with timings, in `~/Library/Logs/DesktopPet/recording`. `kill -USR2` replays a moment worth recording: the pet coming over to ask for food and being fed, or what the word in `~/Library/Logs/DesktopPet/replay` names: `peek` (put down at an outer screen edge), `cross` (walking to the next display), `ending`, `ended` and `back` (the visits about a sign-in), `focus` (the timer is up), `tv`, `fling`, `fetch`, `tickle`, `talk` (you dictate for eight seconds), `music` (yours is on for 25), `newyear`, `lowbattery`, `lastbattery`, a trick (`paw`, `spin`, `roll`, `flip`) or, with both pets out, `both` and what they should do (`both nuzzle`, `pass`, `tag`, `watchTV`, `read`, `music`, `nap`). Each line of `frames.tsv` ends with the box the pet is drawn in (screen points), its draw scale, and each display's redraw rate and copy of the pet.
- **Logs:** `~/Library/Logs/DesktopPet/transitions.log` has every animation change, late ticks (with what the system took long to answer, when that was it) and update checks.
- **Update from a terminal:** `open -g /Applications/DesktopPet.app --args --update-now` checks GitHub straight away and installs what it finds. `scripts/update.sh APP FOLDER` is the update itself. It works in `~/Library/Caches/DesktopPet/Source` and writes to `~/Library/Logs/DesktopPet/update.log`.
- **Icons:** `scripts/soft_icons.py` redraws the hearts, drops, Zzz and need icons (needs Pillow).
- **Checking art:** `scripts/check_packs.py` looks through the pet packs for clipped frames, folders that take a lot of memory, transitions that jump, acts that don't start and end on their pose and pictures that dissolve into each other (needs Pillow and NumPy).
- **Checking bubbles:** `BUBBLE_SHEET=/tmp/bubbles.png swift test --filter BubblesTests` draws every bubble theme and font (needs Xcode).
- `Assets/`: the pet art, the doodle icons, the sound effects and the bubble fonts.
- `scripts/sounds/`: the scripts that synthesize the sound effects from scratch.

## License

The code is under the MIT License, see [LICENSE](LICENSE). The artwork and sounds in `Assets/` (corgi, sheep, doodle icons and sound effects) are not covered by the MIT License and all rights are reserved, see [ASSETS-LICENSE](ASSETS-LICENSE). The fonts in `Assets/Fonts` are other people's work under the SIL Open Font License; each has its license next to it.
