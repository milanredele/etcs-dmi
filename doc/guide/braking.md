# Braking to a target

A train in Full Supervision has a movement authority: it may go so far and
no further. The on-board knows how well the train brakes, so it can work
out at every moment how fast the train may still be to stop in time. The
display shows this speed to the driver. If the driver does not brake, the
on-board does.

This is the train of the [start of mission](start-of-mission.md), eight
kilometres later. The end of its authority lies about 1 700 m ahead. On the
website the story runs here, in nine steps: the driver follows the
permitted speed, stops braking on purpose, lets the on-board intervene,
and then brings the train to a stand.

<!-- demo: scenario name=braking-to-a-target -->

## The line ahead

As long as no target is near, only the ceiling speed counts, here 120 km/h.
The pointer is grey and the arc around the dial ends at the permitted
speed. The right half of the screen is the planning area (DMI
[8.3](../SRS/ERA_ERTMS_015560_v400/sections/08_default_window.md)), with
the train at the bottom. The blue surface is the authority; it ends at a
mark with a 0, where the train must stand. The yellow line across it is the
place where the next message to the driver will come (DMI
[8.3.8](../SRS/ERA_ERTMS_015560_v400/sections/08_default_window.md)).

## The indication

At that place a short sound comes, and the pointer and the arc turn yellow.
The on-board now supervises a target (SRS
[3.13.10.4](../SRS/SUBSET-026_v400/sections/03_13_speed_and_distance_monitoring.md)).
At the left edge stand the distance to it, as a number and as a bar. The
driver need not brake at once, but should get ready to.

From here on the permitted speed falls with the distance. The end of the
yellow arc moves down the dial, and the driver brakes so that the pointer
stays below it.

## Too fast: three stages

In the story the driver lets go of the brake on purpose. The train keeps
its 84 km/h while the permitted speed goes on falling.

| Stage | On the display | Sound | What the on-board does |
|-------|----------------|-------|------------------------|
| Overspeed: faster than permitted | the pointer is orange, and an orange piece is added to the arc | a short one, once | nothing |
| Warning: the limit of the intervention is close | the same | a repeated one, as long as the stage lasts | nothing |
| Intervention: the limit is passed | the pointer and the added piece are red, a red symbol at the left edge | the warning stops | it commands the brake |

The added piece of the arc shows how much is left: its end is the speed at
which the on-board brakes. The rules are DMI
[7.4](../SRS/ERA_ERTMS_015560_v400/sections/07_supervision_status.md) for
the stages and
[14.3](../SRS/ERA_ERTMS_015560_v400/sections/14_audible_info.md) for the
sounds. Press *Sound* in the story to hear them.

In the story each stage comes about two seconds after the one before.
At the warning there is still time to brake and keep the train in hand.

## The brake, and its release

The on-board commands the service brake. The red symbol (DMI
[8.2.2.3](../SRS/ERA_ERTMS_015560_v400/sections/08_default_window.md))
stays as long as the command does. The driver does not have to do anything
to end it: once the train is no faster than permitted, the on-board
releases the brake, the symbol goes out, and the pointer is yellow again.

Whether the on-board uses the service brake, or only the emergency brake,
depends on how the train is fitted (SRS
[3.13.2.2.7](../SRS/SUBSET-026_v400/sections/03_13_speed_and_distance_monitoring.md)).

## The release speed

A curve that ends at 0 km/h would force the driver to creep over the last
metres. So the authority can come with a *release speed* (SRS
[3.13.9.4](../SRS/SUBSET-026_v400/sections/03_13_speed_and_distance_monitoring.md)),
25 km/h in the story. It has been on the display since the indication: the
number at the lower left of the dial, and the grey beginning of the arc.

Close to the end the on-board stops supervising the curve and supervises
only the release speed. Above it, the emergency brake comes at once. Below
it, stopping in time is the driver's task.

The story's train stops about 120 m before the end of its authority.

## What this story leaves out

- **Driving over the end of the authority**: the on-board would trip the
  train, with the emergency brake to a stand. That belongs to a chapter of
  its own.
- **A lower speed as the target** in place of a stop. The same train meets
  two on its way, before this story begins: 100 km/h after four kilometres,
  and a temporary restriction to 80 km/h. The display works in the same
  way, except that there is no release speed.
- **The level**: the symbol at the left edge shows level 2, because the
  train passed the change from level 1 on its way.

## Try it

1. At the step *The warning*, touch the display, then press *Brake*: the
   train is yours, and the intervention does not come if you were quick.
2. At the step *The release speed*, touch the display and press *Power*:
   above 25 km/h the on-board applies the emergency brake.
3. The whole journey, with an automatic driver, runs on the
   [first page](../../site/index.html) of the website.

Before this: [Start of mission](start-of-mission.md).
