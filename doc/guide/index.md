# Guide

This guide shows ETCS at work from the driver's seat: what the driver sees
on the display (the DMI, the Driver Machine Interface), what the driver
does, and what the on-board computer does about it. It is for a reader who
knows trains; it needs no knowledge of this project's code. How the code is
made is the subject of the [developer documentation](../dev/index.md).

Each chapter takes one feature and tells it as a story in steps. On the
website the story runs in the page: the display and the on-board computer
of this repository, compiled for the browser, on a simulated line. On
GitHub the chapters read as they are, without the motion.

## How to use a story

- The button *Next* plays one step: the train moves, a blue dot shows where
  the driver's finger touches the screen.
- When a step has ended, numbered blue frames on the display mark what to
  look at. While the train is running, time stands still until you go on.
- *Run on by itself* plays the steps one after the other, with time to
  read. *Sound* turns the display's sounds on.
- Touch the display between two steps and the train is yours: time runs,
  your touches count, and a desk with power and brake appears. *From the
  start* brings the story back.

The rules behind each step are in two public specifications. The numbers in
brackets are their clauses: "DMI" for the display's specification
(ERA_ERTMS_015560), "SRS" for the system's (SUBSET-026), both version 4.0.0.

## Chapters

1. [Start of mission](start-of-mission.md): from a closed cab to Full Supervision
2. [Braking to a target](braking.md): the permitted speed, driving too fast, the release speed and the stop
