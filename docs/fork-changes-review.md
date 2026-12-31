# Review of everything changed in this fork

2026-12-31. Compares this fork with the original project (`tB0nE/nightfall`) as
of the last commit the fork took from it, `7ea40e6` (2026-12-26). The question:
is every change a clear bug fix or an addition, and where original behaviour did
change, did the fork's owner approve it, and why?

## Result

**No, not everything is a pure fix or addition.** 20 things work differently
from the original on purpose.

| | Count | Which |
|---|---|---|
| Asked for by the owner, or approved in reply to a proposal that described it | 19 | 1 to 19 below |
| Approved, then found harmful; the correction is agreed but not merged | 1 | 20 |

Everything else is a bug fix or an addition. No other change to original
behaviour was found.

### Still open

1. **`main` still unplugs the Quest gamepad** when controller mode is turned off
   (20). The correction, and a setting to choose, are on the branch
   `keep-quest-gamepad-connected`, not merged yet. Both were confirmed in the
   headset on 12-30.
2. **`main` is behind what was approved.** It still has the Screen Distance
   slider, which reaches 20 m; its replacement and the 10 m limit are on
   `screen-placement`.

## What was compared

| Branch | State on 2026-12-31 | Content |
|---|---|---|
| `main` | Pushed | Keyboard, mouse and trackpad; gamepads; picture sharpness; Text Smoothing |
| `screen-placement` | Pushed (pull request 6) | Everything about placing screens |
| `text-smoothing-all-screens` | Pushed (pull request 5) | Text Smoothing on every screen |
| `refused-refresh-rate` | Pushed (pull request 7) | Stream at the rate the headset really runs at |
| `keep-quest-gamepad-connected` | Pushed | Correction for 20, and the setting Keep Connected When Off |
| `sbs-on-thumbstick-release` | Pushed | SBS no longer changes along with controller mode |
| `gamepad-disconnects` | Pushed | Repeats a fix already in `main`; nothing new |

`kbm-input-fixes`, `gamepad-fixes` and `visual-fidelity-improvements` are fully
in `main`. `headset-test-combined` is a temporary merge for test builds.

## Original behaviour that changed

Dates and quotes are from the working conversation (times in UTC). "Yes" and the
like answered a written proposal that described the change. Under each table is the
justification: the problem, why it was worth changing, and what is given up.

### Moving screens

| # | Original | Now | Approval |
|---|---|---|---|
| 1 | A dragged screen went by how far the hand moved, not by where it pointed, so it lagged behind the pointer | The point you grab stays under the pointer | 12-28 22:34 "Continue"; then "The speed feels right" |
| 2 | Dragging the main screen, or any screen on the Original grid, also tilted it with the hand. The design notes say this was wanted, for lying down | A screen dragged with the trigger keeps its distance and turns to face you. The grip tilts it freely (3) | 12-28 23:25 "Yes", to a proposal that said "This replaces the hand tilt". Listed again on 12-29 14:36, with the lying-down point |
| 3 | Grip on a grab bar or corner sent a right-click to the PC, wherever its mouse was last | It takes hold of the screen: a bar moves and turns it, a corner resizes it. Right-click elsewhere is unchanged | Bar: 12-29 00:23 "Sounds good"; then "The grip rotation is excellent". Corner: asked for on 12-30 01:10, "Yes" 01:25 |
| 4 | Screens could be up to 5 m away, "comfortable to aim at", with no nearest distance | 1 m to 10 m, or 20 m for a neighbour on the Original grid. The pointer reaches further to match, and the keyboard opens near you when the main screen is far away | 10 m: 12-28 22:30 "limit distance to 10m". 1 m: 12-29 19:32 "Yes, let's try it" |
| 5 | Smallest width 0.6 m at any distance; no largest | A 16:9 screen is between a quarter of and four times as wide as it is far away | 12-29 19:32 "Yes, let's try it"; then "I think this is good" |
| 6 | Resizing with Grid Mode off held the opposite corner still in the room, so a screen that grew ended up further off and at an angle | It keeps its distance and its angle to you; the opposite corner stays where you see it | 12-29 19:45 "Yes"; then "yes to all of this" |
| 7 | The thumbstick scrolled the PC even while a screen was held | While you hold a screen it sets the distance or width. Otherwise it scrolls as before | 12-29 18:41 "Yes", to a proposal that named the scrolling |

**Justification**

1. **Pointer-following drag.** No reason for the lag was found in the original's
   code or notes, and it made placing a far screen slow and imprecise. Two ways of dragging with one button
   can't exist side by side. *Given up:* nothing known.
2. **Facing you instead of hand tilt.** With hand tilt, a tall screen moved
   overhead ended up askew, one edge much nearer than the other. Moving it over a
   sphere around you gives the result the original wanted for lying down: a
   screen dragged overhead tilts to match. *Given up:* tilting while dragging
   with the trigger. The grip does that now (3). The owner tried it lying down on
   12-30: the screens were placed well, and came back when sitting up.
3. **Grip takes hold of the screen.** A right-click there landed wherever the
   PC's mouse had last been, not where you pointed, so it was of no use and could
   open a menu by accident. The grip was the only free button for turning a
   screen by hand. *Given up:* that stray right-click.
4. **Distance limits.** 5 m was chosen for aiming, and the pointer now reaches
   further. Text was steadier further away, which 5 m ruled out. The nearest
   limit stops a screen from ending up too close to use or to grab. *Given up:*
   having a screen closer than 1 m.
5. **Size limits that go with distance.** What matters is how large a screen
   looks. 0.6 m is large at 1 m and tiny at 10 m, so a single number can't
   prevent both extremes. The original 0.6 m still applies as well. *Given up:*
   sizes outside that range. A screen already outside it stays as it is.
6. **Resizing keeps distance and angle.** Changing the size shouldn't change
   where a screen is. Growing flat in the room took one from 3.1 m to 7 m away and
   56° askew. Text Smoothing, which goes by a screen that faces you, then did
   nothing on it. *Given up:* the held corner staying fixed in the room. It stays
   fixed as you see it instead. On the original grids nothing changed.
7. **Thumbstick sets the number while holding.** A layout can only be set up
   again if distance and width can be exact, and a hand can't hit 3.0 m. A number
   pad in a menu was tried first and was clumsy. *Given up:* scrolling the PC
   while also holding a screen.

### Recentring and distance

| # | Original | Now | Approval |
|---|---|---|---|
| 8 | Holding the Meta button was meant to leave the screens where they were in the room. A fault moved them twice as far off instead | The screens come to where you look, at the same distance | Asked for on 12-28 15:14; "Go ahead" 15:20. Confirmed 12-29 23:18 |
| 9 | Holding left ☰ put the screens level, at a set distance | They come round to face you and keep their height and distance. They lean as your head does | Asked for on 12-28 16:02; "Yes, I think this is good" 16:29 |
| 10 | Distance was measured from the head | From one point: where you last recentred. A screen you hold stays within 10 m of it if you walk away, and the main screen stops if a neighbour on the grid would pass 10 m | 12-29 21:55 "Yes". The side effects were listed 22:39; "Let's test it" 22:40; accepted 12-30 01:36 |
| 11 | The default positions button, and starting up, put the main screen 2.16 m away whatever its size | A wide screen goes further back, or to the distance you set. One of ordinary size still goes to 2.16 m | 12-28 14:53 "Okay, install" |
| 12 | The Cylinder and Sphere grids had a radius of at most 5 m | At most 10 m. The same as before for screens up to about 4 m away | 12-29 21:55 "Yes" |

**Justification**

8. **Meta button brings the screens.** The original intent never worked on the
   Quest: the headset reports the change the other way round, so the screens went
   twice as far off. Repairing it as intended would leave them where they were,
   also when you turned away and recentre to have them in front. *Given up:* recentring the
   headset while the screens stay put in the room.
9. **Left ☰ straightens.** With the Meta button now bringing the screens to you
   (8), a second button doing nearly the same had little use. Straightening
   without losing the height you chose did. *Given up:* one press that puts
   everything level at the set distance. The menu's default positions button
   does that.
10. **Fixed centre.** Measured from the head, the same screen gave another number
    whenever you leaned, so numbers couldn't be used to set up a layout again.
    That is the main goal of this work. *Given up:* limits that go along when you
    walk away from where you recentred; recentring moves them to you.
11. **Wide screens start further back.** At 2.16 m a very wide screen fills more
    than the whole view, and its edges and grab bars can't be seen. *Given up:*
    nothing for screens of ordinary size, which start where they did.
12. **Larger grid radius.** With screens allowed to 10 m (4), a surface held at
    5 m would bend around a point halfway to them, not around you. *Given up:*
    nothing for screens within about 4 m.

### Overlapping screens

| # | Original | Now | Approval |
|---|---|---|---|
| 13 | The screen nearest to the head was drawn in front | Nearest to the fixed point. Within half a metre: the main screen, then monitors from left to right, then browser windows. A screen covered so far that no grab bar can be reached comes in front | The order was the owner's idea (12-29 23:29); "Yes" 23:34. Covered screens: 12-30 16:19 "let's do option 1" |
| 14 | The pointer took the surface it met first. A grab bar could be used through another screen within half a metre, on purpose | It takes the screen you see in front. A bar whose edge is covered can't be used; a screen above another keeps its lower bar, as intended | 12-29 23:46 "I'd like the pointer to follow what I see"; "Yes" 12-30 00:43 |
| 15 | Of two display menus that could open at one spot, the first one met did | That of the screen in front | 12-30 18:03 "Yes"; then "I think it's resolved now" |
| 16 | The controls above a screen sat right over the picture | About 2% of the screen's width higher | Owner's idea (12-29 17:37); "Yes" 17:43 |

**Justification**

13. **Fixed drawing order.** Going by the head, two screens at the same distance
    kept swapping as you moved, which flickers and can't be controlled. A fixed
    point and a fixed order always give the same picture. The exception for
    covered screens is there because one behind the main screen couldn't be got
    out at all in Grid Mode. *Given up:* bringing a screen to the front by leaning
    towards it.
14. **Pointer follows what you see.** Clicking or grabbing something you can't see
    is never expected. The original's reason, that a screen above the main one
    keeps its lower bar, is still met. *Given up:* reaching a covered bar through
    another screen. The bars above and beside a screen, and (13), replace that.
15. **Menu of the screen in front.** The same rule as 14. Before, the front
    screen's menu couldn't be opened at all if a covered screen stuck out above
    it. *Given up:* opening a covered screen's menu at that spot.
16. **Controls slightly higher.** A screen just above another has its lower bar
    covered. The bar above the picture is the way to move it, and needs that
    room. *Given up:* about 2% of the screen's width in height.

### Connecting, and the picture

| # | Original | Now | Approval |
|---|---|---|---|
| 17 | Monitors came up in default places on every connect. Deliberate since `901a41b`: "Reusing a closed monitor ID must not resurrect an inaccessible manually placed screen" | They return to where you left them. Closing a monitor forgets its place, so the original's concern is still met. New ones don't start behind you with Around You | The original's reason was explained first; 12-30 18:17 "That sounds fine"; then "Yes, this seems correct" |
| 18 | A desktop shown smaller than it is was drawn as it is, with wavy thin lines | Text Smoothing averages it. On by default; it can be turned off | 12-27 16:44 "Go ahead", to a proposal to make it the default. Every screen: 12-29 01:47 "Yes"; stronger averaging up to 120 Hz and softer edges: 13:09 "Alright" |
| 19 | A tab dropped on a Cylinder or Sphere grid with no free space made a screen that overlapped another | Nothing happens; the tab stays where it was. Only very large screens can fill the grid like this | 12-30 "Yes", after it was explained by itself. The work dates from before the recorded conversation |

**Justification**

17. **Positions restored on connecting.** The original dropped them so that a
    reopened monitor couldn't turn up somewhere out of reach. But that also threw
    away every layout on every connect. Forgetting the place only when a monitor
    is closed solves the original's problem without that loss, and Bring Into
    View fetches screens from behind you. *Given up:* a clean arrangement on every
    connect. The default positions button gives one.
18. **Text Smoothing on by default.** At usual distances the headset has fewer
    pixels for the desktop than the PC sends, so thin lines are drawn unevenly and
    seem to move. Averaging is the remedy for that. As an option that was off, few
    would find it. In eight blind rounds, both without it were called worse and no
    others were. *Given up:* a little fine contrast, and some graphics time: 0.6 ms
    a frame at 1440p and 1.3 ms at 4K when first measured. It can be turned off.
19. **No drop where nothing fits.** An overlapping screen can hide another and be
    hard to reach. The tab isn't lost: it stays on its screen, and works again
    once there is room. *Given up:* a new screen in spite of the overlap. No
    message says why nothing happened.

### Gamepads

| # | Original | Now | Approval |
|---|---|---|---|
| 20 | Turning controller mode off released the Quest gamepad's buttons but left it plugged in on the PC | In `main` it is unplugged, which frees slot 1 for a physical gamepad | 12-28 13:17 "Yes". The downside, a "controller disconnected" message in games, wasn't mentioned then. Reported 12-29 14:36: "Make those corrections". The setting: "Yes, a setting is the best compromise", then its name; confirmed after testing |

**Justification**

20. **Unplugging the Quest gamepad.** Some games only listen to the first
    gamepad, and the Quest's kept that place after it was turned off, so a
    physical one didn't work in them. That reason holds, but the change goes too
    far: a game sees a controller disconnect even with no other gamepad around.
    **So `main` isn't justified as it is.** The correction leaves the gamepad
    plugged in, as the original did, until another one is first used,
    which then takes its place. One already in use as the second stays second.
    The original gives no reason for leaving it plugged in, in its code or its
    commit messages, so it can't be said whether that was meant. Unplugging has a
    use too: many action games pause when a controller disconnects. So **Keep Connected When Off** in the
    Advanced Settings leaves the choice to the user. It is on by default, as in
    the original. *Given up:* nothing, with the default.

## Bug fixes

Original faults:

- **Mouse:** on the PC, the wheel arrived as button presses, and right and
  middle click were swapped. Held buttons are now let go when the app is left.
- **Keyboard:** shifted punctuation such as `_`, `{` and `?` didn't arrive.
- **Gamepads:** Android's "changed" notices looked like a disconnect to games. An
  error about 120 times a second cut controller handling short. Two gamepads of
  one model could get each other's layout.
- **SBS shortcut:** pressing both thumbsticks to turn controller mode on or off
  also changed SBS if the right one went down first. The original meant to rule
  that out, but only did so with the left one down first. SBS now changes when the
  thumbstick is let go, a moment later than before (owner, 12-31).
- **Picture:** filtering blended in a little of the neighbouring monitor or the
  other eye, and packed monitors weren't shown pixel for pixel.
- **Drop outline:** it could show another shape than the screen got, and missed
  overlaps where the grid closes behind you.
- **Recentring:** the Quest reports a changed origin the other way round from the
  standard, and doesn't report every recentre.
- **Grid Mode:** turning it off and on moved screens above or below the main one
  closer to it each time. Grid Curve in the open menu didn't update with it.
- **Mirrored monitors:** no monitors could be added. A virtual monitor the PC
  couldn't start made every later connection fail (this recovery has only been
  tested automatically).
- **Refresh rate:** when the headset refused a rate, the stream kept running at
  it. It now follows the headset and says so.

Faults of the fork's own additions that were found and fixed on the way aren't
listed, such as trackpad movement stopping partway across the PC's screen, or
screens jumping in size while being resized.

## Additions

Nothing of the original's was taken away for these.

- **Input:** a physical mouse or trackpad controls the PC while in VR.
- **Keep Connected When Off:** whether the PC keeps the Quest gamepad while
  controller mode is off (20).
- **Before connecting:** a Resolution row on the Select Monitor page, and the
  size on its button, for PCs that don't report their monitors.
- **Moving screens:** grab bars above and beside a screen; distance and width
  with the thumbstick; a label with a held screen's distance, direction or width.
- **Around You:** a fourth Grid Shape, where screens don't depend on each other
  and line up as you drag them. Original, Cylinder and Sphere are still there,
  and the default hasn't changed. Only here, dragging the main screen leaves
  screens alone that aren't attached to it, edge to edge (owner, 12-30). The other
  shapes were left out on purpose, so that they stay as people know them.
- **Bring Into View:** a button in the Screens tab.
- **With the grip in Grid Mode,** the main screen takes the docked ones along,
  at the owner's request (12-29 01:30).
- **For development:** picture checks in `tools/verify.py`, a capture that only
  debug builds have, a dev container, and other ports in Meteor's own tests.

Added and removed again: Supersampling, Screen Distance, Size & Distance, Move
Together, and a larger pointer on far screens. Screen Distance is still in `main`.

## Original behaviour looked at and kept

- Dragging the main screen with the trigger takes all others along, on the three
  original grid shapes and with Grid Mode off.
- The grid doesn't follow the head.
- Turning on Grid Mode puts back only screens that belong to the grid.
- On Cylinder and Sphere, resizing the main screen still moves the others.
- Grid Curve bends too tightly. This is a known fault, left alone at the owner's
  request.
- The menu and keyboard still tilt with the hand and stay within 5 m.
- A grip press on a picture, or on nothing, is still a right-click.

## How this was checked

- All code differences from `7ea40e6` were read, on every branch. So were the original's comments, guides, design notes and
  commit messages where they give a reason.
- Every original test check that was removed or rewritten belongs to one of the
  changes above: the 5 m limit (4), hand tilt (2), exact picture edges, and the
  number of settings.
- Each approval was read together with the full proposal it answered.
- The code is the same as in the last build, where all 120 script tests passed.
  The branches merge with each other without conflicts, except that
  `keep-quest-gamepad-connected` and `screen-placement` both change the number of
  settings that one test expects.

What this can't show:

- Work from before the recorded conversation (2026-12-27 09:40) has no approval on
  record. This is the keyboard and trackpad work, which the owner called resolved
  on 12-28 14:53, and part of the shader and tab-dropping work. Of these, only 19
  changes original behaviour.
- Most changes were tried on one Quest 3 with one Linux PC. The app can't run in
  full on the development machine.
- Later changes in the original project haven't been compared.
