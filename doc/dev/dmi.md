# The DMI

This chapter follows one picture of the DMI from the message that
arrives to the pixels, then shows how a picture is tested and how a
change of a picture is reviewed. The code is [dmi/](../../dmi/); the
specification is ERA_ERTMS_015560 v4.0.0 (here "the DMI specification",
its clauses written "DMI 8.2.3"), under
[doc/SRS/ERA_ERTMS_015560_v400/](../SRS/ERA_ERTMS_015560_v400/).

## The core

[DMI_Core](../../dmi/dmi_core.ads) is the whole DMI behind four calls. A
host calls them in a loop; the core has no task, no clock and no I/O of
its own.

1. `Handle_Message (The_Type, Payload)` applies one message of the
   protocol ([common/dmi_protocol.ads](../../common/dmi_protocol.ads)).
   Its body is a `case` on the type: each message has a procedure
   `Apply_<Message>` in [dmi/dmi_core.adb](../../dmi/dmi_core.adb) that
   first checks the payload's length and then stores what it says. A
   message of the wrong length is ignored. Nothing is drawn here.
2. `Tick (Dt_Ms)` lets time pass: the button timers, the
   acknowledgements, the hour glass, the 30 seconds of a system status
   message, and the silence of the on-board (below).
3. `Render` draws the whole screen from the stored state into the frame
   buffer: first area B (the speed dial), then A, C, D, E, F, G, then the
   windows over them. A failed DMI draws only its failure picture, and a
   DMI of a cab that is not active draws a black screen.
4. `Take_Outbox` gives the messages for the on-board (the driver's
   actions and data entries) and for the host (sounds, settings). A
   DMI's box drops what it takes before the on-board's first frame but
   the picture request ([protocol](protocol.md)).

The order of the calls is the host's: the tests send messages, then
`Tick` and `Render` once per step; the browser renders at its own
frame rate.

## The screen and its areas

The screen is 640 by 480 pixels (`Display_Resolution` in
[dmi/general_parameters.ads](../../dmi/general_parameters.ads)), cut into
the areas A to G of the DMI specification's chapter 5, each cut again
into sub-areas (A1, B3, ...). [Display](../../dmi/display.ads) holds the
names (`ID_T`), the places of the main areas (`Main_Layout`) and, in its
body, those of the sub-areas relative to their area (`Relative_Layout`
in [dmi/display.adb](../../dmi/display.adb)). Each area has its package,
whose `Draw` the core's `Render` calls:

| Package | Area | Shows |
|---------|------|-------|
| [Display.A_Area](../../dmi/display-a_area.ads) | A | the distance to target bar (A3, DMI 8.2.2.1) and the indications of A1 (DMI 8.2.1.7) |
| [Display.B_Area](../../dmi/display-b_area.ads) | B | the speed dial and its pointer (DMI 8.2.1), the mode symbol in B7 |
| [Display.C_Area](../../dmi/display-c_area.ads) | C | the acknowledgements of a mode or level (C1), the override (C7), the brake intervention (C9) |
| [Display.D_Area](../../dmi/display-d_area.ads) | D | the planning of the line ahead (DMI 8.3) |
| [Display.E_Area](../../dmi/display-e_area.ads) | E | the text messages (DMI 8.2.3.4) and the monitoring information (DMI 8.4.1) |
| [Display.F_Area](../../dmi/display-f_area.ads) | F | the buttons that open the sub-level windows (DMI 8.6.1) |
| [Display.G_Area](../../dmi/display-g_area.ads) | G | the geographical position, the local time and the ATO's indications (DMI 8.4.4, 8.4.3, 8.5) |

![The DMI in Full Supervision at 100 km/h of a permitted 120: the speed dial in area B, the main menu's buttons in area F on the right](img/fs_csm_nos.png)

The picture above is the golden frame `fs_csm_nos` rendered to a PNG.
On the website the next demo outlines the areas on the live picture and
names the area under the pointer.

<!-- demo: touch-map scenario=fs-csm -->

## The frame buffer

The screen is one buffer of colour indices, one byte per pixel, in
[Display.Screen](../../dmi/display-screen.ads); a colour is one of the
twelve values of `Color` in
[dmi/general_parameters.ads](../../dmi/general_parameters.ads), the
palette of DMI 5.2.1.3. A host turns the indices into colours: the
browser into a canvas, the board into its panel's format, the tests
into a SHA-256 digest.

An area does not draw into the screen directly. It instantiates the
generic [Display.Frame_Buffer](../../dmi/display-frame_buffer.ads) with
its area's name, and draws with coordinates relative to its own top left
corner: `Set_Pixel`, `Fill_Area`, `Draw_String`, `Draw_Symbol`,
`Draw_Frame` and the frames of buttons and input fields. The ranges of
the coordinates are subtypes of the area's size, so a pixel outside the
area is a constraint error at the call, found by the tests and the
fuzzer.

## Fonts and symbols as Ada

There is no font renderer and no image decoder on the target: the
glyphs and the symbols are constants in Ada source, compiled into the
program.

- The fonts are packages `Font.FreeSans_<size>` and
  `Font.FreeSansBold_<size>`, one per cap height
  ([dmi/font-freesans_12.ads](../../dmi/font-freesans_12.ads) for one),
  generated from GNU FreeFont by the C program
  [utils/ttf2ada.c](../../utils/ttf2ada.c);
  [utils/gen_fonts.sh](../../utils/gen_fonts.sh) is the command that
  made them, and the header of each package names the font's release.
  Do not edit them by hand: run the script.
- The symbols of the DMI specification's annex (`DR_01`, `MO_01`, ...)
  are constants of the type `Symbol.T` in
  [dmi/symbol.ads](../../dmi/symbol.ads), each a bitmap of palette
  colours; [utils/bmp2ada.c](../../utils/bmp2ada.c) turns a bitmap file
  into such a constant.

## Windows, data entry and the touch

The driver acts by touching the screen. A host gives the DMI a touch as
the message `MSG_POINTER` (an event, down, up or move, and the point);
the core passes it to [DMI_Buttons](../../dmi/dmi_buttons.ads), the
button engine of DMI 5.3.2 (up-type, down-type and delay-type buttons,
and the sensitive areas), which finds the button under the point.

A button can open a window. [DMI_Windows](../../dmi/dmi_windows.ads)
keeps a stack of them over the default window: menus, data entry, data
validation and data views of the DMI specification's chapters 10 and
11; only the top window answers the driver (DMI 5.3.1.1.5).
[DMI_Data_Entry](../../dmi/dmi_data_entry.ads) holds the fields of a
data entry window and its keyboard. What the driver confirms goes to the
on-board as a message in the outbox: an action
(`MSG_DRIVER_ACTION`, by `Queue_Driver_Action` in the core's body) or
the data entered.

The texts of the windows come from [DMI_Texts](../../dmi/dmi_texts.ads),
in the language the on-board keeps.

## When the on-board is silent

The DMI supervises its link to the on-board by one rule: when the speed
it shows is older than `EVC_Link_Timeout_Ms` (1000 ms, a variable of
[dmi/general_parameters.ads](../../dmi/general_parameters.ads)), it
shows the failure picture of a lost link. The age is counted in `Tick`
from the last `MSG_SPEED_STATE` taken, or from the DMI's own start before
the first one, so a DMI that never heard the on-board shows the failure
picture too; the next speed state ends it and asks the on-board for the
whole picture again. The DMI has no clock of its own to compare: it
measures only the time since the last message. On the website the next
demo starts a DMI that has heard nothing; after a second it shows the
failure picture.

<!-- demo: dmi-frame scenario=no-mode -->

## A picture and its golden

The DMI's regression runner, [obj/dmi_test](../../test/src/dmi_test.adb),
drives `DMI_Core` in the process and compares pictures. A scenario is a
procedure of a `DMI_Test_<Subject>` package of [test/src/](../../test/src/),
called from `dmi_test.adb`. It sends messages with the helpers of
[test/src/test_support.ads](../../test/src/test_support.ads)
(`Send_Mode_Level`, `Send_Speed_State`, `Pointer_Down`, ...), lets one
step pass (`Step`: a tick of 50 ms and a render) and checks the
picture by name (`Check_Frame`). For instance `Scenario_FS_CSM` in
[test/src/dmi_test_supervision.adb](../../test/src/dmi_test_supervision.adb):

```ada
Send_Mode_Level (Mode => 2, Level => 4); -- FS, L1
Send_Speed_State (V_Cur => 100, V_Perm => 120, V_Target => 0,
                  V_Release => 0, V_Sbi => 135, V_Wsl => 125,
                  D_Target => 0, Monitoring => 0, Dial_Range => 1,
                  Vrelease_Exists => False);
Drain_Sounds;
Step;
Check_Frame ("fs_csm_nos");
```

A golden is the SHA-256 digest of the screen's buffer, one line in
`test/golden/<name>.sha256` (the picture above is
[test/golden/fs_csm_nos.sha256](../../test/golden/fs_csm_nos.sha256)).
A picture that differs fails the check and is dumped next to the golden
as `<name>.actual`, raw colour indices that
[test/tools/frame2png.py](../../test/tools/frame2png.py) turns into a
PNG; `DUMP=1` dumps every checked picture.

**A new picture**: write the scenario, run `UPDATE=1 obj/dmi_test` to
record its golden (it records every golden: run it only when the others
pass), look at the picture, commit the scenario and the new
`.sha256` together.

**A changed picture**: when a change of the code moves goldens, they are
reviewed before they are recorded again.
[test/tools/golden_review.py](../../test/tools/golden_review.py) builds
both sides (a revision, by default `HEAD`, and the working tree), dumps
every golden on each side and writes a report directory: for every
changed picture the two pictures and their difference, `BLIND.md`, the
pictures alone for a reviewer who is not told what the change was meant
to do and describes everything that differs, and `REPORT.md`, which
judges that description against the intent given with `--intent` and
the areas given with `--areas`. Only then `UPDATE=1`. The reason for
the two steps: a reviewer told the intent tends to see only the change
it expects.

## Try it

1. `DUMP=1 obj/dmi_test`, then
   `python3 test/tools/frame2png.py test/golden/fs_csm_nos.actual obj/fs.png`:
   the picture above, from your build. The `.actual` files are ignored
   by git.
2. Change the picture on purpose: in `Scenario_FS_CSM` of
   [test/src/dmi_test_supervision.adb](../../test/src/dmi_test_supervision.adb)
   send `V_Cur => 101` instead of 100 in the first `Send_Speed_State`,
   rebuild (`gprbuild -P etcsdmi.gpr`) and run `obj/dmi_test`: it
   reports `frame differs: fs_csm_nos` and its last line counts one
   failure.
3. Review it as a change of the code would be reviewed:
   `python3 test/tools/golden_review.py --areas B --intent "the speed shown 101 instead of 100" --out obj/review`.
   It builds both sides (a minute or two) and writes
   `obj/review/REPORT.md`: one display group, the frame `fs_csm_nos`,
   in area B, none outside the declared areas; its pictures are under
   `obj/review/display/`, and `BLIND.md` waits for the blind
   description. Then undo the edit and rebuild.
4. `VERBOSE=1 obj/dmi_test | grep fs_csm`: the passing checks of the
   scenario by name, the four pictures of the ceiling speed monitoring
   (`fs_csm_nos`, `_ovs`, `_was`, `_ints`) among them.
