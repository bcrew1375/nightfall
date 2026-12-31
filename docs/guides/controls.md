# Controls and clipboard sharing

These instructions describe the current development preview. Default Quest
shortcuts assume the right controller is primary; changing Primary Hand moves
app shortcuts to that hand. PCVR games use their own bindings.

## Pointing and browser input

- Trigger clicks the item under the pointer. In a browser, trigger-drag scrolls
  the page like a touchscreen; it is not a desktop text-selection gesture.
- Grip normally sends right-click. The browser provides a text-edit context
  menu with Select All, Copy, Cut and Paste where applicable.
- Dragging a screen's grab bar with the trigger moves the screen around you,
  always facing you. Dragging it with the grip moves and turns that screen
  alone, with your hand, and it stays at the angle you leave it. Either way it
  stays as far away, unless you push or pull your hand. With Grid Mode
  on, the main screen takes the screens on the grid with it. With hand
  tracking, pinch the bar with the middle finger instead of the index finger.
- Drag a corner handle with the trigger or the grip to resize a screen.
- While you hold a screen by a bar, push that hand's thumbstick up or down to
  move it 0.1 m further or nearer; hold it to keep going. By a corner, it makes
  the screen larger or smaller. The arrows by the number show when it can. It
  doesn't change the distance of a screen on the grid, which the grid decides.
- The label of a screen held by a bar shows how far away it is and in which
  direction, such as "7.0 m, 35° right · 5° up"; by a corner, its width. Note the
  width, distance and direction of each screen to be able to set them up again.
  They are measured from where you last recentred (the Meta button, or holding
  left ☰), so leaning or walking about doesn't change them. Pin takes that point
  along with you. No screen goes further than 10 m from it.
- With Grid Shape set to **Around You** (Grid Mode on), every screen has its own
  distance and size, and resizing or moving one never moves the others; only the
  main screen, when you drag it, takes along those attached to it: edge to edge with it,
  or with another one that is. One with a gap, or last moved with the grip, stays put. Drag another screen near one and
  it goes right beside, above or below it, and as far away if it nearly was. Drag it further to let go. The grip moves it without lining up. Screens
  about level with you stand upright, like a wall around you; further up or down they
  tip towards you. Above or below a large screen that leaves a gap in the middle, so
  that the corners don't cover it.
- Your screens are where you left them the next time you connect to the same PC. A
  monitor you close is forgotten: added again, it starts at a free place. **Bring Into
  View** (Screens tab) moves the screens that are behind you to where you can see them.
- Where two screens overlap, the nearer one is in front. If they are within half a
  metre of each other, it is the main screen, then the others from left to right
  as on your desktop, then browser windows. The pointer takes the one in front, and
  a grab bar can't be used where its edge of the screen is covered. A screen that is
  covered until none of its grab bars can be reached comes in front, so one behind
  the main screen can always be got out. The main screen itself doesn't, nor does one
  that would only hide the screen over it: move that one away instead.
- A second grab bar sits between a screen and the controls that open above it. It
  does the same as the one below, for when another screen covers that one. It is
  hidden while a menu is open there.
- Point just outside a screen's left or right edge for a grab bar there too. It
  only comes up where that space is empty, not next to or in front of another
  screen.
- Right thumbstick Y scrolls. Optional **Grip Scroll** replaces right-click
  with grip-drag scrolling; controller mapping must be off. It is off by default.
- B toggles the menu and A toggles the keyboard with the default primary hand.
- In a 3D room (Background › Environments or Custom), pushing the right
  thumbstick left or right turns the room smoothly around you; your screens
  stay put unless the room holds them. A push that's mostly up or down still
  scrolls. Off while controller mapping is on.
- Right thumbstick click toggles SBS off/on when you let go, unless you also pressed
  the left one (for controller mapping). It uses the last Stretch or Crop mode
  chosen in the menu. It does not cycle between Stretch and Crop.
- Point at grab bars or corner handles to move or resize screens. A screen follows
  the pointer; move your hand away or closer to push or pull it, from 1 m to 10 m.
  Resizing keeps a screen's distance, and the opposite corner where you see it.
  How near and far also depends on its size: a 16:9 screen is always between a
  quarter of and four times as wide as it is far away.
  Dragging the main screen with the trigger carries the others along (in Around You,
  those attached to it). Browser controls appear above browser content when you point at that area.

Text selection by dragging is limited by the browser's touch behavior. For
editable fields, Select All and keyboard shortcuts are the most reliable path.

## Controller mapping on Quest

Click both thumbsticks, or use Mapping in the Control tab, to toggle mapping.
The activation help stays visible until you press a button to continue.

| Input | Gamepad action |
|---|---|
| Thumbsticks | Left/right sticks, including clicks |
| Triggers | Left/right triggers |
| Grips | Left/right bumpers |
| Left Menu | Select / Back normally; Start with the left alternate mapping active |

The right Meta/Horizon button belongs to Horizon OS and opens its system menu;
use the left Menu alternate mapping for Start.

The face-button layouts are:

| Layout | Left X / Y | Left alternate | Right A / B | Right alternate |
|---|---|---|---|---|
| PAD-HAND | D-pad Left / Right | D-pad Down / Up | A / B | X / Y |
| PAD-ABXY | X / Y | D-pad Down / Up | A / B | D-pad Right / Left |

Alternate Mode can be **Tilt**, **Head** or **None**. Tilt the relevant
controller outward, or bring it close to your head, to use that hand's
alternate mapping. The activation help describes the selected mode.

**Keep Connected When Off**, under **VR Controllers as Gamepad** in the Advanced
Settings, chooses what the PC sees once mapping is off. On, the default, leaves the
gamepad there with nothing pressed, so a game doesn't notice, until you first use another
gamepad. Off unplugs it, which makes many games pause; it is back on your next input with
mapping on.

While playing, the buttons' current actions show on either side of the main
screen and change as you tilt. **Button Guide** in the Advanced Settings'
Input section turns this off.

KBM maps the left stick to WASD, left trigger to Shift, left grip to Ctrl,
A to Space, B to R, X to E, Y to F and left Menu to Esc. Pointer control remains
available. System-reserved buttons may not reach Nightfall.

In gamepad mode, normal pointing is suppressed while playing; opening
Nightfall's menu or keyboard makes its UI available again.

## Steam Frame

The experimental Frame client uses physical face buttons, D-pad, bumpers and
stick clicks. View is Select / Back and Menu is Start. Press both grips to
toggle controller mapping. See the [Frame guide](steam-frame.md) for installation
and current package limitations.

## Virtual keyboard and trackpad

The virtual keyboard includes text-edit shortcuts and special keys such as
Insert. Point at the trackpad and click the trigger to activate relative mouse
movement. Trigger is left-click, grip is right-click, thumbstick Y scrolls and
right thumbstick click exits trackpad mode.

## Clipboard

Clipboard sharing transfers **plain text**, up to 64 KiB of UTF-8 text. It does
not transfer images, files or rich formatting, and it does not continuously
mirror everything copied on either device. It needs a compatible host clipboard
endpoint; update the managed host alongside Meteor when testing this feature.

To copy browser text into the desktop:

1. Focus the browser input and use **Select All**, then **Copy**, on Nightfall's
   keyboard, or use Ctrl+A and Ctrl+C on a connected keyboard.
2. Switch to the desktop tab and focus the destination input.
3. Use Nightfall's **Paste** shortcut or Ctrl+V on the connected keyboard.

For the reverse direction, copy in the desktop, then focus a browser input and
use Nightfall's Paste shortcut. Ctrl+X is also supported for editable content.

Choosing Paste from the PC application's own context menu does not request a
clipboard transfer from Nightfall: it can paste the PC's previous clipboard
instead. If sharing fails, verify the destination has focus and try the explicit
keyboard shortcuts. Browser text-selection gestures remain an area for improvement.

## PCVR

The wristwatch's screen button shows or hides the desktop; its gear opens PCVR
settings independently. Game input bindings are separate from Nightfall's
flat-game controller mapper. See the [game compatibility guide](game-compatibility.md)
for game-specific setup and known controller requirements.
