// Scenario "braking-to-a-target", for doc/guide/braking.md: from the end
// of the scenario "start-of-mission" on to the end of the movement
// authority of the bench's default track, driving too fast on purpose once.
export const SCENARIO = {
  title: 'Braking to a target',
  intro: 'The same train, eight kilometres on: it runs in Full Supervision, below the permitted '
    + 'speed. Its movement authority ends about 1 700 m ahead.',
  after: 'start-of-mission',
  // the automatic driver over the line's first part, past the temporary
  // speed restriction (the permitted speed is back at 120 km/h once the
  // train's rear end has left it)
  before: [{ desk: 'auto' }, { until: { permitted: [80, 80] }, within: 400 },
    { until: { permitted: [120, 120] }, within: 100 }, { speed: 90 }, { wait: 1 }],
  starts: { mode: 'FS', monitoring: 'CSM', status: 'normal', permitted: [120, 120], position: [8200, 8450] },
  steps: [
    {
      title: 'The line ahead',
      text: 'You hold 90 km/h where 120 is permitted: nothing asks for your attention, and the '
        + 'pointer is grey. The planning area shows the end of the authority coming nearer, and '
        + 'before it a yellow line: the place where you will be told to get ready to brake.',
      do: [{ wait: 3 }],
      look: [
        { at: 'D', says: 'the planning area: the end of the authority (0) and the yellow line' },
        { at: 'B2', says: 'the arc around the dial ends at the permitted speed' },
      ],
      holds: { mode: 'FS', monitoring: 'CSM', status: 'normal', brake: 'none', speed: [85, 95],
               picture: { B1: 'GREY' } },
    },
    {
      title: 'The indication',
      text: 'A sound, and the pointer turns yellow: the end of the authority is now the target you '
        + 'have to brake for. At the left stands its distance. You need not brake this instant, '
        + 'but it is time to get ready.',
      do: [{ speed: 95 }, { until: { monitoring: 'TSM' }, within: 60 }, { wait: 0.5 }],
      look: [
        { at: 'B1', says: 'yellow: a target ahead' },
        { at: 'A2', says: 'the distance to the target' },
        { at: 'A3', says: 'the same as a bar' },
      ],
      holds: { mode: 'FS', monitoring: 'TSM', status: 'indication', target: [0, 0], release: [25, 25],
               distance: [1000, 1700], sound: 'Sinfo', brake: 'none',
               picture: { B1: 'YELLOW', A2: 'GREY', A3: 'GREY' } },
    },
    {
      title: 'Down the curve',
      text: 'The permitted speed falls as the target comes nearer: the end of the yellow arc moves '
        + 'down the dial. You brake so that the pointer stays below it. (This step runs three '
        + 'times faster than the train.)',
      do: [{ desk: 'auto' }, { until: { permitted: [0, 85] }, within: 120, faster: 3 }],
      look: [
        { at: 'B2', says: 'the end of the arc: the permitted speed, falling' },
        { at: 'A2', says: 'the distance left' },
      ],
      holds: { mode: 'FS', monitoring: 'TSM', status: 'indication', permitted: [80, 85], speed: [78, 85],
               distance: [700, 950], brake: 'none', picture: { B1: 'YELLOW' } },
    },
    {
      title: 'Too fast: overspeed',
      text: 'Now you release the brake, on purpose. The train keeps its speed while the permitted '
        + 'speed goes on falling: a short sound, and the pointer turns orange. No brake is '
        + 'commanded yet: brake now and nothing more happens.',
      do: [{ desk: 0 }, { until: { status: 'overspeed' }, within: 20 }, { wait: 0.5 }],
      look: [
        { at: 'B1', says: 'orange: above the permitted speed' },
        { at: 'B2', says: 'the orange piece of the arc reaches to where the on-board will brake' },
      ],
      holds: { mode: 'FS', monitoring: 'TSM', status: 'overspeed', brake: 'none', sound: 'S1',
               picture: { B1: 'ORANGE' } },
    },
    {
      title: 'The warning',
      text: 'You still do nothing. The warning sounds without a pause: a few seconds more and the '
        + 'on-board brakes in your place.',
      do: [{ until: { status: 'warning' }, within: 20 }, { wait: 0.5 }],
      look: [{ at: 'B1', says: 'still orange: listen' }],
      holds: { mode: 'FS', status: 'warning', brake: 'none', sound: 'S2', picture: { B1: 'ORANGE' } },
    },
    {
      title: 'The intervention',
      text: 'The on-board commands the service brake. The pointer is red, the brake symbol stands '
        + 'at the left, and the warning has stopped.',
      do: [{ until: { status: 'intervention' }, within: 20 }, { wait: 0.5 }],
      look: [
        { at: 'B1', says: 'red: the on-board intervenes' },
        { at: 'C9', says: 'the brake is commanded' },
      ],
      holds: { mode: 'FS', status: 'intervention', brake: 'service', brakeSign: 'shown', sound: 'S2 stop',
               picture: { B1: 'RED', C9: 'RED' } },
    },
    {
      title: 'The release of the brake',
      text: 'The brake holds until the train is no faster than permitted. Then the on-board '
        + 'releases it, the symbol goes out and the pointer is yellow again: the train is yours.',
      do: [{ until: { brake: 'none' }, within: 60 }, { desk: 'auto' }, { wait: 0.5 }],
      look: [
        { at: 'B1', says: 'yellow again' },
        { at: 'C9', says: 'no brake command' },
      ],
      holds: { mode: 'FS', monitoring: 'TSM', status: 'indication', brake: 'none', brakeSign: 'none',
               speed: [50, 75], picture: { B1: 'YELLOW' } },
    },
    {
      title: 'The release speed',
      text: 'You brake down the rest of the curve (five times faster here). Close to the end the '
        + 'curve no longer binds you: up to the release speed, 25 km/h, the on-board lets you roll '
        + 'on, and it is for you to stop in time.',
      do: [{ until: { monitoring: 'RSM' }, within: 120, faster: 5 }, { wait: 0.5 }],
      look: [
        { at: 'B2', says: 'the release speed on the dial' },
        { at: 'B6', says: 'and as a number' },
      ],
      holds: { mode: 'FS', monitoring: 'RSM', release: [25, 25], speed: [10, 25], brake: 'none',
               distance: [50, 200] },
    },
    {
      title: 'The stop',
      text: 'You stop before the end of the authority, with some metres in hand.',
      do: [{ desk: -100 }, { until: { speed: 0 }, within: 60 }, { wait: 0.5 }],
      look: [{ at: 'A2', says: 'the distance left' }],
      holds: { mode: 'FS', speed: 0, position: [9800, 9999], brake: 'none' },
    },
  ],
};
