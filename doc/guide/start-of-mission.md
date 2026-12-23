# Start of mission

Before a train may move under ETCS, the on-board computer has to know who
drives, how the line is equipped and what kind of train it is. The driver
tells it, window by window, on the display. ETCS calls this the start of
mission (SRS [5.4](../SRS/SUBSET-026_v400/sections/05_procedures.md)).

The train of this chapter is a passenger train of 400 m on a line with
ETCS level 1: balises in the track give it its orders, and it needs no
radio. On the website the story runs here, in nine steps: the driver opens
the desk, answers the windows one after the other, presses *Start*,
acknowledges the mode the on-board proposes and drives over the first
balise group.

<!-- demo: scenario name=start-of-mission -->

## The desk is opened

While the desk is closed the on-board is awake, in the mode *Stand By*, and
the display is dark: nothing is asked of a driver who is not there (SRS
[4.4.7.1.4](../SRS/SUBSET-026_v400/sections/04_modes_and_transitions.md)).
With the desk open the display shows the speed dial, the symbol of Stand By
to the lower right of the dial, and the first question.

> The specification leaves open what a display shows in a closed cab. A dark
> screen is this project's choice.

## Four questions

| Window | What the driver enters | In the story |
|--------|------------------------|--------------|
| Driver ID (DMI [11.3.3](../SRS/ERA_ERTMS_015560_v400/sections/11_etcs_sublevel_windows.md)) | the driver's own identity | 1234 |
| Level (DMI [11.3.2](../SRS/ERA_ERTMS_015560_v400/sections/11_etcs_sublevel_windows.md)) | how the line here is equipped | Level 1 |
| Train data (DMI [11.3.9](../SRS/ERA_ERTMS_015560_v400/sections/11_etcs_sublevel_windows.md)) | category, length, brake percentage, maximum speed, axle load, airtightness, loading gauge | PASS 1, 400 m, 135 %, 140 km/h, A, yes, G1 |
| Train running number (DMI [11.3.1](../SRS/ERA_ERTMS_015560_v400/sections/11_etcs_sublevel_windows.md)) | the number of this service | 5678 |

All of them work the same way. The driver types on the keyboard of the
window and then touches the input field itself, which stands for "enter"
(DMI [10.3.1.22](../SRS/ERA_ERTMS_015560_v400/sections/10_sublevel_general.md)).

The display leads through the first two questions by itself. Then it shows
the Main window, where the driver chooses what to enter next. A button
whose text is dark cannot be pressed yet: *Start* stays dark until the
driver ID, the level, the train data and the train running number are all
known.

## The train data are entered twice, in a way

The train data matter most: the length and the brakes decide where the
train has to begin to brake. So the display shows them a second time, in
the Train data validation window (DMI
[11.4.1](../SRS/ERA_ERTMS_015560_v400/sections/11_etcs_sublevel_windows.md)).
Only when the driver answers *Yes* there does the on-board store them.

## Start, and Staff Responsible

With everything known, *Start* asks the on-board for permission to go. It
has none to give yet. It knows the train, but not the route: no movement
authority has reached it. In level 1 it therefore proposes the mode *Staff
Responsible* (SRS
[5.4.3.2](../SRS/SUBSET-026_v400/sections/05_procedures.md), step S24): the
train may move, on the driver's own responsibility and under a low ceiling
speed (SRS
[4.4.11](../SRS/SUBSET-026_v400/sections/04_modes_and_transitions.md)),
40 km/h in the story.

The symbol of the mode flashes under the speed dial until the driver
accepts it. This one has to be touched for two seconds, so that nobody
accepts it by brushing the screen (DMI
[8.2.3.1.4](../SRS/ERA_ERTMS_015560_v400/sections/08_default_window.md)).

## The first balise group

The driver applies power. After a few metres the train passes the first
balise group. Its telegram holds what the on-board was missing:

- a movement authority: how far the train may go, here about 10 km;
- the speeds allowed on the way;
- the gradients.

Now the on-board can supervise the train completely, and it changes to
*Full Supervision* by itself; a driver cannot select this mode (SRS
[4.4.9.1](../SRS/SUBSET-026_v400/sections/04_modes_and_transitions.md)).
Three things change on the display. The mode's symbol is another one. An
arc around the speed dial ends at the permitted speed, 140 km/h. And the
right half shows the planning area: the line ahead, the train at the
bottom, with the gradients and the next change of speed. The text *Entering
FS* says that the train has only just come in: the on-board does not yet
know the line under the whole length of the train.

## What this story leaves out

- **Level 2**: the start of mission there also opens a radio connection to
  the control centre (the RBC). The test bench can run it, but only with a
  driver who follows a script; this story's train has no radio.
- **A driver ID or a level the on-board remembers** from the day before: it
  would only ask to confirm it. Every story here starts with an on-board
  that remembers nothing.

## Try it

1. Go to the step *Complete the train data* and then touch *No* and the
   input field instead of going on: the display takes you back to the train
   data. The train is yours from the first touch.
2. After *Press Start*, touch the flashing symbol only briefly: nothing
   happens.
3. The same train on the full [test bench](../../test/wasm/index.html), with
   the track, the desk and a wire that loses messages.

Next: [Braking to a target](braking.md).
