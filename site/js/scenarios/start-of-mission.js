// Scenario "start-of-mission", for doc/guide/start-of-mission.md: from a
// dark cab to Full Supervision on the bench's default track, in level 1.
export const SCENARIO = {
  title: 'Start of mission',
  intro: 'The train stands with its cab closed: the on-board is in Stand By and the DMI is dark. '
    + 'You are about to open the desk.',
  preset: 'default',
  cab: 'none',
  before: [{ wait: 2 }],
  starts: { mode: 'SB', dark: true, speed: 0 },
  steps: [
    {
      title: 'Open the desk',
      text: 'You open the desk of cab A. The DMI lights up in Stand By and asks first who is '
        + 'driving: the Driver ID window.',
      do: [{ cab: 'A' }, { until: { window: 'Driver_ID' }, within: 10 }, { wait: 0.5 }],
      look: [
        { at: 'B7', says: 'the mode: Stand By' },
        { at: 'window', says: 'the Driver ID window, with its keyboard' },
      ],
      holds: { mode: 'SB', level: 'Unknown', window: 'Driver_ID', dark: false, speed: 0 },
    },
    {
      title: 'Enter your driver ID',
      text: 'You type 1234 and touch the input field to accept it. The on-board does not know the '
        + 'level it stands in, so the DMI asks for that next.',
      do: [{ type: '1234' }, { touch: 'field' }, { until: { window: 'Level' }, within: 5 }, { wait: 0.5 }],
      look: [{ at: 'window', says: 'the ERTMS/ETCS level window' }],
      holds: { mode: 'SB', window: 'Level' },
    },
    {
      title: 'Select level 1',
      text: 'You press Level 1 and accept it. The Main window opens, and the level now stands at '
        + 'the left edge of the screen. Start is still grey: the train data are missing.',
      do: [{ touch: 'key 1' }, { touch: 'field' },
        { until: { window: 'Main', level: 'L1', enabled: 'Main/Train_Data' }, within: 5 }, { wait: 0.5 }],
      look: [
        { at: 'C8', says: 'the level: level 1' },
        { at: 'Main/Train_Data', says: 'Train data can be pressed' },
        { at: 'Main/Start', says: 'Start cannot yet' },
      ],
      holds: { mode: 'SB', level: 'L1', window: 'Main', enabled: 'Main/Train_Data', disabled: 'Main/Start' },
    },
    {
      title: 'Enter the train data',
      text: 'You open Train data and fill the first of its two windows: the train category, the '
        + 'length (400 m), the brake percentage (135) and the maximum speed (140 km/h), each '
        + 'accepted on its own field.',
      do: [{ touch: 'Main/Train_Data' }, { until: { window: 'Train_Data' }, within: 5 },
        { touch: 'key 1' }, { touch: 'field 1' }, { type: '400' }, { touch: 'field 2' },
        { type: '135' }, { touch: 'field 3' }, { type: '140' }, { touch: 'field 4' }, { wait: 0.5 }],
      look: [
        { at: 'field 4', says: 'the maximum speed, accepted' },
        { at: 'next', says: 'to the second window' },
      ],
      holds: { mode: 'SB', window: 'Train_Data' },
    },
    {
      title: 'Complete the train data',
      text: 'On the second window you give the axle load category, whether the train is airtight '
        + 'and the loading gauge, and answer that the entry is complete. The DMI shows every '
        + 'value again and asks you to validate them.',
      do: [{ touch: 'next' }, { touch: 'key 1' }, { touch: 'field 1' }, { touch: 'key 8' },
        { touch: 'field 2' }, { touch: 'key 1' }, { touch: 'field 3' }, { touch: 'entry complete' },
        { until: { window: 'Train_Data_Validation' }, within: 5 }, { wait: 0.5 }],
      look: [
        { at: 'E', says: 'the values entered end here: read them' },
        { at: 'validation field', says: 'your answer goes here' },
      ],
      holds: { mode: 'SB', window: 'Train_Data_Validation' },
    },
    {
      title: 'Validate, then the train running number',
      text: 'You answer Yes and the on-board stores the train data. It still needs the train '
        + 'running number; you enter 5678. Back in the Main window everything is known, and Start '
        + 'can be pressed.',
      do: [{ touch: 'key 8' }, { touch: 'validation field' }, { until: { window: 'TRN' }, within: 5 },
        { wait: 1 }, { type: '5678' }, { touch: 'field' },
        { until: { window: 'Main', enabled: 'Main/Start' }, within: 5 }, { wait: 0.5 }],
      look: [{ at: 'Main/Start', says: 'Start can be pressed' }],
      holds: { mode: 'SB', window: 'Main', enabled: 'Main/Start' },
    },
    {
      title: 'Press Start',
      text: 'The window closes. The on-board has no movement authority yet and does not know the '
        + 'route, so it proposes Staff Responsible: you would drive on your own responsibility, '
        + 'under a low speed limit. The proposal flashes, with a sound, until you accept it.',
      do: [{ touch: 'Main/Start' }, { until: { window: 'none', ack: 'SR' }, within: 5 }, { wait: 1.2 }],
      look: [{ at: 'C1', says: 'acknowledge Staff Responsible' }],
      holds: { mode: 'SB', window: 'none', ack: 'SR', sound: 'Sinfo' },
    },
    {
      title: 'Acknowledge Staff Responsible',
      text: 'You keep the finger on the symbol for two seconds: a short touch is not enough for '
        + 'this one. The mode is now Staff Responsible and you may move, up to 40 km/h.',
      do: [{ touch: 'C1', seconds: 2.2 }, { until: { mode: 'SR' }, within: 5 }, { wait: 0.5 }],
      look: [{ at: 'B7', says: 'the mode: Staff Responsible' }],
      holds: { mode: 'SR', level: 'L1', ack: 'none', permitted: [40, 40], speed: 0 },
    },
    {
      title: 'Pass the first balise group',
      text: 'You apply power. A few metres on the train passes the first balise group, which gives '
        + 'the on-board its movement authority with the speeds and gradients ahead. The mode '
        + 'changes to Full Supervision by itself.',
      do: [{ desk: 60 }, { until: { mode: 'FS' }, within: 30 }, { wait: 1 }],
      look: [
        { at: 'B7', says: 'the mode: Full Supervision' },
        { at: 'B2', says: 'the arc around the dial ends at the permitted speed, 140 km/h' },
        { at: 'D', says: 'the planning area: the line ahead' },
      ],
      holds: { mode: 'FS', level: 'L1', brake: 'none', speed: [1, 15], permitted: [140, 140],
               sound: 'Sinfo' },
    },
  ],
};
