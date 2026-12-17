--  ETCS DMI
--  Protocol v2 for EVC <-> DMI <-> test UI communication.
--
--  Every message is framed as:
--     type    : 1 byte
--     length  : 4 bytes, little endian (payload length in bytes)
--     payload : <length> bytes
--  Between the on-board and a DMI each frame travels as one frame of
--  their link (DMI_Link_Frame): the DMI it is for or from, the epoch (the
--  on-board's run), the sender's sequence number, the on-board's time (a
--  DMI's frame echoes it), the frame unchanged and a CRC-32 over all of
--  it, COBS-encoded and delimited, so that a corrupted, repeated,
--  reordered or lost frame, a frame from before a restart and the
--  on-board's restart are found and a stream is found again at the next
--  frame; the cores produce and take the protocol frames alone (the DMI
--  measures only the silence since the last speed state, or since its
--  own start before the first one: a DMI that never hears the on-board
--  shows its failure picture after General_Parameters.EVC_Link_Timeout_Ms
--  too). The test hub
--  forwards the plain frames to the browser UI, one per WebSocket
--  message.
--
--  Message directions, as DMI_Core takes and sends them (the on-board
--  frames its own in EVC_DMI_Port: this package is not SPARK):
--     EVC -> DMI : SPEED_STATE, MODE_LEVEL, TEXT, TEXT_REMOVE,
--                  TRACK_COND, PLANNING, STATUS, ONBOARD,
--                  RADIO_NETWORKS, RBC_CONTACT, STORED_VALUES,
--                  TRAIN_TYPES, LANGUAGE, SYSTEM_STATUS, SYSTEM_VERSION,
--                  VBC_LIST from the on-board; ATO from the ATO on-board
--                  of the bench (sim/evc_ato.ads); DARK_SCREEN from the
--                  on-board's host, for the DMI of a cab that is not
--                  active
--     UI  -> DMI : POINTER, DESK_INPUT
--     DMI -> EVC : DRIVER_ACTION, DRIVER_DATA, STATUS_ENDED, DMI_HELLO;
--                  SOUND too (the on-board records it)
--     DMI -> UI  : FRAME (the picture, Display.Screen), SOUND, SETTINGS
--     EVC simulator -> UI : TRACK_LAYOUT, SIM_STATE (the DMI ignores
--                  them); UI -> EVC simulator : DESK
--
--  All multi-byte fields are little endian.

with Ada.Streams; use Ada.Streams;
with Interfaces;  use Interfaces;

package DMI_Protocol is

   type Msg_Type_T is new Unsigned_8;

   -- EVC -> DMI
   MSG_SPEED_STATE : constant Msg_Type_T := 16#01#;
   --  v_cur u16, v_perm u16, v_target u16, v_release u16, v_sbi u16,
   --  v_wsl u16, d_target u32, monitoring u8 (0 CSM / 1 TSM / 2 RSM),
   --  dial_range u8 (0..3 -> 140/180/250/400),
   --  flags u8 (bit0 vrelease_exists, bit1 csm_target_info),
   --  status u8 (0 NoS / 1 IndS / 2 OvS / 3 WaS / 4 IntS): the supervision
   --  status is a result of the on-board speed and distance monitoring
   --  (DMI 7.1.1.1), the DMI does not derive it,
   --  mrdt u8: identity of the most relevant displayed target, any value;
   --  a change while in TSM is a change of MRDT (DMI 7.4.1.1)
   Speed_State_Length : constant := 21;

   MSG_MODE_LEVEL : constant Msg_Type_T := 16#02#;
   --  mode u8 (Mode_T'Pos), level u8 (Level_T'Pos),
   --  mode_ack u8 (16#FF# none, else Mode_T'Pos),
   --  level_ann u8 (16#FF# none, else Level_T'Pos), level_ann_ack u8 (bool),
   --  override u8 (bool), taf u8 (bool), lssma u16 (16#FFFF# not shown)
   --  Optionally followed by the abbreviation of the National System of
   --  level NTC (DMI 8.2.3.2.9, audit SDI-8), appended in P3:
   --    name_len u8 (0 .. Mode_Level_Name_Max), then name_len Latin-1
   --    bytes.
   --  It is shown instead of the text "NTC" of LE02 in C8 when the
   --  current level is NTC, and of LE08 / LE09 in C1 when the announced
   --  level is NTC; this protocol has one NTC level, so one name serves
   --  both. A message of Mode_Level_Length bytes, or name_len 0, means
   --  "no name": the symbols show "NTC". Any length other than
   --  Mode_Level_Length or Mode_Level_Length + 1 + name_len, and a
   --  name_len above Mode_Level_Name_Max, ignore the message as a whole.
   --  The definition of the abbreviation belongs to the National System
   --  (8.2.3.2.9); NTC itself is out of scope, so the DMI only shows it.
   --  Until the first one a DMI shows no mode (B7 empty). On the DMI's
   --  failure picture of a lost link (DMI_Core.EVC_Link_Lost) the
   --  message is dropped unless its mode is IS: then that mode alone is
   --  taken and kept until a speed state ends the loss. On a dark screen
   --  (MSG_DARK_SCREEN) a message whose mode is IS is taken the same
   --  way, the screen kept dark (the on-board's host tells it the DMI of
   --  every cab, active or not); any other ends the dark screen. The
   --  mode IS is kept by the dark screens that follow and by the
   --  silence, and shown in B7 in every one of these states
   --  (DMI_Core.Render, Display.B_Area.Draw_Isolation: B7 has no symbol
   --  of IS, 8.2.3.1.2.2), until another mode is told or the DMI starts
   --  again.
   Mode_Level_Length   : constant := 9;
   Mode_Level_Name_Max : constant := 10;

   MSG_TEXT : constant Msg_Type_T := 16#03#;
   --  id u16, flags u8 (bit0 ack_required, bit1 first_group/bold,
   --  bits2-3 class: 0 fixed text, 1 plain text, 2 system status, 3 NTC,
   --  bit4 shown before), hour u8, minute u8, length u8, text bytes
   --  (Latin-1)
   --  Bit 4: the on-board sends again a text it took back from the DMI
   --  (while a text to be acknowledged was shown alone), with the hour
   --  and minute of its first sending; the DMI puts it without Sinfo
   --  (ERA_ERTMS_015560 8.2.3.4.7 h: "for the first time") and in the
   --  place of that time among the texts it holds (8.2.3.4.7 d). An
   --  on-board that never sets it leaves every text a new one.
   --  MSG_TEXT carries the free texts: the fixed and plain text messages
   --  of the trackside. The system status messages of chapter 15 come as
   --  MSG_SYSTEM_STATUS. Class 2 is still accepted, and such a message is
   --  a first group message whatever bit1 says (8.2.3.4.7 a: the first
   --  group contains the system status messages).
   --  The length covers L_TEXT of SUBSET-026 7.5.1.53 (0 .. 255) and the
   --  DMI keeps all of it. Limit of the DMI (DMI_Text_Messages): 12
   --  messages are stored, see there for what gives way when the store
   --  is full.
   Text_Header_Length : constant := 6;

   MSG_TEXT_REMOVE : constant Msg_Type_T := 16#04#;
   --  id u16
   Text_Remove_Length : constant := 2;

   MSG_TRACK_COND : constant Msg_Type_T := 16#05#;
   --  count u8, then per entry: id u8, kind u8
   --  kind: 1..37 = TC symbol number, 38 = LX01 level crossing
   Track_Cond_Entry_Length : constant := 2;

   MSG_PLANNING : constant Msg_Type_T := 16#06#;
   --  ma_dist u16 (m; end of MA / first zero-speed target),
   --  indication_dist u16 (16#FFFF# none),
   --  next_advice_dist u16 (16#FFFF# none),
   --  ceiling_speed u16 (km/h at current front),
   --  gradient count u8, per entry: start u16, value i8 (permille)
   --  speed profile count u8, per entry: dist u16,
   --    speed u16 (bits 0-14 km/h, bit 15 target of the indication marker)
   --  order count u8, per entry: symbol u8 (PL number), dist u16
   --  The length must be exactly what the three counts describe; any
   --  other message is ignored as a whole, as is one with a ceiling
   --  speed above 400 km/h.
   --  Limits of the DMI (DMI_Planning): 64 gradients, 32 speed profile
   --  entries, 32 orders, distances up to 32000 m (the longest range, DMI
   --  8.3.3.4), speeds up to 400 km/h. Gradients and speed profile
   --  entries must come by ascending distance. A profile is cut at the
   --  first entry that breaks these rules or finds no room: the DMI
   --  draws it up to there and nothing beyond, so send the nearest
   --  entries first and no more than the limits. Orders may come in any
   --  order; unknown symbols are left out, and of more than 32 orders
   --  the nearest 32 are kept.
   Planning_Gradient_Entry_Length : constant := 3;
   Planning_Speed_Entry_Length    : constant := 4;
   Planning_Order_Entry_Length    : constant := 3;

   MSG_STATUS : constant Msg_Type_T := 16#07#;
   --  brake u8 (0 none, 1 shown, 2 shown + ack required, 3 shown, applied
   --  because a requested acknowledgement of a level, a mode or a text
   --  message is pending: its release comes with that acknowledgement and
   --  plays no Sinfo, DMI 8.2.2.3.4.1 / 8.2.2.3.6),
   --  radio u8 (0 no connection, 1 up, 2 lost/failed),
   --  adhesion u8 (bool slippery), bmm u8 (bool), reversing u8 (bool),
   --  sm_direction u8 (0 none, 1 forward, 2 backward),
   --  set_speed u16 (16#FFFF# none),
   --  tti u16 (the Time to Indication in tenths of a second,
   --  16#FFFF# none: DMI 8.2.2.5.3 steps the white square by TdispTTI / 10,
   --  which whole seconds cannot follow), t_disp_tti u8 (TdispTTI in
   --  seconds, SUBSET-026 A.3.1: 14; 0 keeps the value the DMI has),
   --  tunnel u8 (0 unknown, 1 active, 2 announced), tunnel_dist u32,
   --  geo_pos u32 (m, 16#FFFF_FFFF# unknown),
   --  hour u8, minute u8, second u8
   --  The message has a fixed length; one of any other length, the 22
   --  bytes of the earlier layout with a u8 tti in seconds included, is
   --  ignored as a whole.
   Status_Length : constant := 23;

   MSG_ONBOARD : constant Msg_Type_T := 16#0A#;
   --  On-board state the DMI cannot know but needs for the enabling
   --  conditions of the sub-level window buttons (DMI 11.2.1.4 Table 33,
   --  11.2.2.4 Table 34, 11.2.3.4 Table 35, 11.2.4.4 Table 36) and for
   --  the dialogue sequences of 11.7. It is the on-board's own data
   --  status (SUBSET-026 3.18, 4.10), its session with the RBC and the
   --  inputs of the vehicle; the DMI evaluates the tables, it does not
   --  guess the values. Every byte value is defined here; a value not
   --  listed takes the "nothing known" reading of its field.
   --
   --  data u8: validity of the stored data as the EVC sees it
   --    bit0 Driver ID is valid, bit1 Train data are valid,
   --    bit2 ERTMS/ETCS level is valid, bit3 Train running number is
   --    valid, bit4 RBC contact information is valid,
   --    bit5 the train position is valid and is referred to an LRBG
   --         (train bit5 is the status of the position alone),
   --    bit6 safe consist length information is available,
   --    bit7 the safe consist length values in front of the engine are
   --         equal to zero
   --  session u8: the communication session with the RBC
   --    0 no communication session exists, 1 a session is being
   --    established, 2 a communication session exists, 3 a session
   --    exists and it is the only one with a supervising RBC certified
   --    with a system version X.Y > 2.2 (Table 33 #11); any other value
   --    is read as 0
   --  rbc u8: what the RBC has answered / what is stored on-board
   --    bit0 Train data acknowledged by the RBC, bit1 a pending
   --    emergency stop is stored on-board, bit2 an RBC transition order
   --    is stored on-board, bit3 the distance between the current min
   --    safe rear end and the current estimated front end does not
   --    exceed the range of the confirmed train length information,
   --    bit4 safe consist length information has been sent to the RBC
   --    and has been acknowledged by it
   --  train u8: the state of the vehicle
   --    bit0 the train is at standstill, bit1 the train speed is under
   --    or equal to the speed limit for triggering the "override"
   --    function, bit2 the "non leading" input signal is received,
   --    bit3 the "passive shunting" input signal is received,
   --    bit4 the "BTM alarm reaction inhibition" function is active,
   --    bit5 the status of the train position is valid (SUBSET-026
   --         4.10, 5.4.3.2 D2), referred to an LRBG or not: a position
   --         on an unlinked group or on the SOLR is valid too (data
   --         bit5 is the position referred to an LRBG)
   --    bits6-7 the type of Train Data entry the train interface
   --         selects (DMI 11.3.9.6, SUBSET-034 2.6.1.1): 0 not known
   --         (no input received yet), read as flexible, 1 fixed, 2
   --         flexible, 3 switchable; 0 so that an EVC that does not
   --         know the input keeps the flexible entry
   --  national u8: national values and on-board storage
   --    bit0 modification of Driver ID while running is allowed,
   --    bit1 modification of adhesion factor by driver is allowed,
   --    bit2 the maximum on-board storage capacity of VBC set by the
   --    driver is not reached, bit3 at least one VBC is stored on-board,
   --    bit4 the on-board allows the driver to select "Override" now
   --    (SUBSET-026 5.8.2.1 a) to c), 5.4.5.3 a): the speed, the mode,
   --    the data, only at S10 and S20 in SB): the EOA button of the
   --    Override window is enabled on this bit (DMI Table 34 #1), so
   --    that a press is never refused; train bit1 is its speed term,
   --    bit5 the on-board takes a Set VBC / Remove VBC entry now
   --    (SUBSET-026 5.4.3.2 S1, 5.4.5.3 i): SB at the steps S1, S10 and
   --    S20 of the start of mission): the Set VBC and Remove VBC buttons
   --    of the Settings window are enabled on this bit with their other
   --    terms (DMI Table 36 #5, #6: bit2 the room, bit3 a VBC stored), so
   --    that a press is never refused,
   --    bit6 the on-board refuses the driver's level entry now
   --    (SUBSET-026 5.4.5.3 e): the level re-entered only at S10 and
   --    S20, so not at the level 2 radio steps or after 'Start'): the
   --    Level button of the Main window is disabled on this bit with its
   --    other terms (DMI Table 33 #5), so that a press is never refused;
   --    set means refused, so that an EVC that does not know the bit
   --    leaves 'Level' to the terms of the table
   --  som u8: start of mission (SUBSET-026 5.4, DMI Table 49)
   --    0 no start of mission is going on,
   --    1 the cab is active and the mode is SB but a communication
   --      session is still established or is being established (S0),
   --    2 all conditions to initiate a start of mission are fulfilled:
   --      the Start Up dialogue sequence is engaged (S0 -> S1). The DMI
   --      engages it on the change to 2, not on every message.
   --    3 no start of mission is going on and the on-board requests the
   --      driver to re-enter or re-validate the Train Data (SUBSET-026
   --      5.17.2.2 S6, new Train Data from an external source): the
   --      Train data window is opened on the change to 3,
   --    any other value is read as 0
   --  waiting u8: the on-board awaits an answer and the DMI shows the
   --    Main window with all buttons disabled and the hour glass ST05
   --    (11.2.1.6)
   --    0 nothing is awaited,
   --    1 the registration to the radio network(s) of the start of
   --      mission (Table 49 S4, SUBSET-026 5.4.3.2 S4): when it ends
   --      unregistered, D9 -> S5 if a mission with one radio system is
   --      possible, the Main window otherwise (S10); the DMI started or
   --      reconnected during it takes D9 too,
   --    2 an answer from the RBC (Table 49 A31, Table 50 S8 and S9):
   --      the Main window stays when it ends (S10 / S1),
   --    3 the MA or the SR authorisation after 'Start' (Table 50 S7):
   --      the default window is shown when it ends,
   --    4 the answer of the RBC to a "Request for Shunting" (Table 51
   --      S1): when it ends the default window is shown if the answer
   --      byte says 'Shunting Authorised', the Main window stays
   --      otherwise ('Shunting Refused', no reply: S0 = S1 of Table
   --      50),
   --    5 the answer of the RBC to a "Request for Supervised Manoeuvre"
   --      (Table 54a S1): likewise with 'Supervised Manoeuvre
   --      Authorisation',
   --    6 the FRMCS registration awaited after the driver's Radio
   --      network type (Table 49 S3-4 E5, Table 50 S5-4 E1; the
   --      on-board waits the time of A.3.1 before A41 / A6): a wait
   --      begun over the Radio data window ends in it again when the
   --      radio byte says FRMCS registered, or FRMCS+GSM-R stored with
   --      both systems installed (A41 -> D10 -> S3-1, A6 -> D9 -> S5-1),
   --      in the Main window otherwise, never in S5. Its own value and
   --      not 1, which keeps the wait the specification defines (S4): a
   --      DMI that reads 6 as 2 (below) shows the same Main window with
   --      ST05 and ends it in the Main window,
   --    any other non-zero value is read as 2
   --  start_pending u8: non-zero while a 'Start' request of the driver
   --    is pending on the EVC. Only the EVC knows when its answer (a new
   --    mode, or a mode proposed for acknowledgement) is out; 'Start' is
   --    dead meanwhile so that one press is one request (Table 33 #1).
   --  radio u8: the radio data of the on-board (SUBSET-026 3.18.4.3,
   --    5.4.3.2 S3/S4; DMI Table 37, Table 49 D7/S4/D9/D10, Table 50
   --    D5/D9), appended in P3 (audit WIN-12)
   --    bits0-1 the Radio Network type stored on-board: 0 unknown,
   --      1 FRMCS, 2 FRMCS+GSM-R, 3 GSM-R (the keys of Table 43b),
   --    bits2-3 the radio systems installed on-board: 0 none known,
   --      1 FRMCS only, 2 GSM-R only, 3 both,
   --    bit4 the FRMCS on-board is registered to the FRMCS Radio
   --      Network,
   --    bit5 at least one GSM-R Mobile Terminal is registered to a GSM-R
   --      Radio Network,
   --    bit6 "Perform mission with only one radio system" is Yes,
   --    bit7 the status of the RBC contact information is "valid" or
   --      "invalid", i.e. not "unknown" (Table 37 #1; data bit4 says
   --      whether it is "valid")
   --  radio_wait u8: the on-board awaits a step of the GSM-R network
   --    selection and the DMI shows the Radio data window with all
   --    buttons disabled and the hour glass ST05 (11.2.5.6)
   --    0 nothing is awaited,
   --    1 the alphanumeric list of available and allowed GSM-R networks
   --      (Table 49 S3-2-1, Table 50 S5-2-1),
   --    2 the registration to the GSM-R network the driver selected
   --      (Table 49 S3-2-3, Table 50 S5-2-3),
   --    any other non-zero value is read as 2.
   --    The DMI enters these steps itself when it sends the request
   --    (MSG_DRIVER_DATA kind 4), so that the Radio data window is not
   --    offered again before the EVC has spoken. S3-2-1 ends with the
   --    list (MSG_RADIO_NETWORKS) once radio_wait is not 1; S3-2-3 ends
   --    once the EVC has reported 2 for the selection and reports 0
   --    again: the EVC reports 2 in at least one MSG_ONBOARD after it
   --    received a selection, even when the registration is immediate.
   --  answer u8: the outcome of the request that waiting 4 or 5 awaited,
   --    reported in the MSG_ONBOARD that ends the wait and kept until the
   --    next request: 1 the RBC authorised it, 0 (and any other value)
   --    it did not (refused, or no reply within the fixed waiting time;
   --    the text messages "SH refused", "SM refused", ... are the EVC's).
   --    The mode cannot tell: 'Continue in SM' is authorised in SM.
   Onboard_Length : constant := 11;

   MSG_RADIO_NETWORKS : constant Msg_Type_T := 16#0D#;
   --  The alphanumeric list of available and allowed GSM-R Radio
   --  Networks the on-board acquired (SUBSET-026 3.18.4.3.6.2), offered
   --  to the driver by the dedicated keyboard of the GSM-R network ID
   --  window (DMI 11.3.4.4):
   --    count u8 (0 .. Radio_Networks_Max), then per network:
   --    length u8 (1 .. Radio_Network_Name_Max), Latin-1 bytes.
   --  The length of the message must be exactly what the count and the
   --  name lengths describe, and at most Radio_Networks_Max_Length; any
   --  other message is ignored as a whole. An empty list (count 0) is
   --  the answer "no allowed GSM-R network available" (Table 49 A29,
   --  Table 50 A5).
   Radio_Networks_Max      : constant := 20;
   Radio_Network_Name_Max  : constant := 18;
   Radio_Networks_Max_Length : constant :=
     1 + Radio_Networks_Max * (1 + Radio_Network_Name_Max);

   MSG_RBC_CONTACT : constant Msg_Type_T := 16#10#;
   --  The RBC contact information stored on-board (SUBSET-026 3.18.4.3,
   --  5.4.3.2 D7; written by the driver, by the trackside, 3.5.3.7, or
   --  memorized over No Power, 4.10), so that the RBC data window
   --  proposes the stored values (DMI 11.7.1.4, 11.3.5). The EVC sends
   --  it when the stored contact changes (the first cycle included);
   --  its status ("valid", "invalid", "unknown") travels in
   --  MSG_ONBOARD (data bit4, radio bit7), not here:
   --    known u8: 1 a contact is stored, 0 none (the fields below are 0
   --      and the DMI proposes no value),
   --    rbc_id u32: the RBC ID as the window shows it, NID_C above the
   --      14 bits of NID_RBC (DMI 11.3.5.3.1), 0 .. 16 777 214,
   --    phone_len u8: 0 .. RBC_Phone_Max, the digits of NID_RADIO
   --      (7.5.1.95) up to the first nibble that is not a digit; 0 for
   --      "use the short number stored onboard" (all F),
   --    phone 16 bytes: those digits as '0' .. '9', left adjusted,
   --      padded with 0 bytes.
   --  Fixed length RBC_Contact_Length; a message of any other length,
   --  an id above the range, a phone_len above 16 or a byte of the
   --  phone that is not a digit drops the message as a whole.
   RBC_Contact_Length : constant := 22;

   MSG_STORED_VALUES : constant Msg_Type_T := 16#11#;
   --  The values of the Driver ID, the train running number, the Train
   --  Data and the GSM-R network ID stored on-board (SUBSET-026 3.18.6.1:
   --  the driver can view them outside data entry, whoever wrote them:
   --  the driver, the RBC for the train running number, the train
   --  interface for the Train Data, or the store over No Power), for the
   --  DMI's data view (DMI 10.5). The EVC sends it when any value changes
   --  (the first cycle included); their status travels in MSG_ONBOARD
   --  (data bits 0 to 3, radio bit 5), not here:
   --    driver_id_len u8: 0 .. Stored_Text_Max (0: none stored),
   --    driver_id 16 bytes: Latin-1, left adjusted, padded with 0 bytes,
   --    trn_len u8: 0 .. Stored_Text_Max (0: none stored),
   --    trn 16 bytes: the digits of NID_OPERATIONAL as '0' .. '9', left
   --      adjusted, padded with 0 bytes,
   --    train_valid u8: 1 the Train Data below are stored, 0 none (the
   --      12 bytes are then 0),
   --    train data 12 bytes: as MSG_DRIVER_DATA kind 2 after its kind
   --      byte (length u16 m, brake percentage u16, max speed u16 km/h,
   --      NC_CDTRAIN u8, NC_TRAIN u16, M_AXLELOADCAT u8, M_AIRTIGHT u8,
   --      M_LOADINGGAUGE u8),
   --    network_len u8: 0 .. Stored_Text_Max (0: no network stored),
   --    network 16 bytes: the GSM-R network ID as the list of
   --      MSG_RADIO_NETWORKS names it (the digits of NID_MN), padded
   --      with 0 bytes,
   --    train_type u8: the train type of MSG_TRAIN_TYPES the Train Data
   --      above are (the driver chose it on the fixed layout, DMI
   --      11.3.9.6 a), 0 none (entered item by item, or no Train Data);
   --      for the data view's item 3 (DMI Table 44).
   --  Fixed length Stored_Values_Length; the short form of
   --  Stored_Values_Short_Length bytes (the Driver ID and the train
   --  running number alone) is read too, and so is the long form before
   --  the train type, Stored_Values_Typeless_Length bytes, as type 0.
   --  Decision, the rule of both directions (MSG_DRIVER_DATA kind 2 the
   --  same): a form one byte short is the form before the train type and
   --  reads as type 0 ("entered item by item"), because what it carries
   --  is complete without the type and the type 0 is true of every sender
   --  that knows no types; an older on-board's values are thus shown like
   --  an older DMI's data are taken. A message of any other length or a
   --  length above Stored_Text_Max drops the message as a whole.
   --  Once received, these values replace the ones entered on the DMI;
   --  before the first one the DMI shows its own entries (the Train Data
   --  and the network: before the first long form).
   Stored_Text_Max      : constant := 16;
   Stored_Train_Length  : constant := 12;
   Stored_Values_Short_Length : constant := 2 + 2 * Stored_Text_Max;
   Stored_Values_Length : constant :=
     Stored_Values_Short_Length + 1 + Stored_Train_Length
     + 1 + Stored_Text_Max + 1;
   --  the long form before the train type, read as type 0
   Stored_Values_Typeless_Length : constant := Stored_Values_Length - 1;

   MSG_TRAIN_TYPES : constant Msg_Type_T := 16#12#;
   --  The pre-configured train types of the fixed Train Data entry (DMI
   --  11.3.9.6 a, 11.3.9.8, Table 39; SUBSET-026 3.18.3.2.1), the keys
   --  of the dedicated keyboard of the 'Train type' field, each with
   --  the Train Data it stands for (the validation window and the data
   --  view show them). The EVC sends it once after its start:
   --    count u8 (0 .. Train_Types_Max), then per type:
   --    name_len u8 (1 .. Train_Type_Name_Max), Latin-1 bytes,
   --    the 12 bytes of MSG_DRIVER_DATA kind 2 after its kind byte
   --      (length u16 m, brake percentage u16, max speed u16 km/h,
   --      NC_CDTRAIN u8, NC_TRAIN u16, M_AXLELOADCAT u8, M_AIRTIGHT u8,
   --      M_LOADINGGAUGE u8).
   --  The length of the message must be exactly what the count and the
   --  name lengths describe; any other message is ignored as a whole.
   Train_Types_Max     : constant := 8;
   Train_Type_Name_Max : constant := 16;
   Train_Types_Max_Length : constant :=
     1 + Train_Types_Max * (1 + Train_Type_Name_Max + Stored_Train_Length);

   MSG_DARK_SCREEN : constant Msg_Type_T := 16#13#;
   --  The DMI's cab is not the active one (SUBSET-026 4.4.7.1.4,
   --  4.4.13.1.6: no interaction with the driver while the desk is closed,
   --  except isolation; ERA_ERTMS_015560 is silent on a DMI whose cab is
   --  not active, 5.2.2.2 speaking of the desk's opening only): decision
   --  of the user, the DMI shows a dark screen, takes no touch and no
   --  desk key but the isolation key and sounds nothing. The dark screen
   --  is refreshed as the picture is: a DMI that took none for
   --  General_Parameters.EVC_Link_Timeout_Ms (the silence since the last
   --  one, measured by the DMI) shows the failure picture of a lost
   --  picture, so that System Failure and a dead link are seen in every
   --  cab, and the next dark screen makes it dark again. Any message of
   --  the on-board's picture (MSG_SPEED_STATE .. MSG_TRAIN_TYPES) ends
   --  it, the cab having become active, and the DMI asks for the whole
   --  picture (MSG_DMI_HELLO); no other message does. The on-board's host
   --  sends it after every cycle of an on-board that has not failed
   --  (EVC_Core.Failed), to the DMI of every cab that is not active (the
   --  active one EVC_Position.Active_Cab, none before the first cycle),
   --  never to the active cab's DMI and never from a failed on-board.
   --  Whether the on-board is isolated (the mode IS, SUBSET-026
   --  4.4.3.1; every cab's DMI shows the isolation, the user's decision
   --  of 2026-12-13): no payload (Dark_Screen_Length) while it is not,
   --  one byte Dark_Screen_Isolated (Dark_Screen_Isolated_Length) while
   --  it is; a receiver ignores any other length or value. The DMI
   --  shows the isolation on its dark screen from the one form and
   --  drops a told IS on the other, so the isolation's end (the power
   --  cycled) is seen in every cab at the next refresh, whatever was
   --  lost before; the dark screen follows the cycle's records, so the
   --  mode IS told in the cycle and the dark screen after it agree.
   --  Decision: the flag is a byte present only while isolated, so that
   --  a receiver that knows the empty form alone stays right: it keeps
   --  the dark screen while the on-board is not isolated, and while it
   --  is it ignores the flagged form and shows, after the silence, its
   --  failure picture with the isolation it was told.
   Dark_Screen_Length          : constant := 0;
   Dark_Screen_Isolated_Length : constant := 1;
   Dark_Screen_Isolated        : constant := 1;

   MSG_LANGUAGE : constant Msg_Type_T := 16#14#;
   --  The language the driver selected, kept by the on-board
   --  (EVC_Core.Language, in what it keeps without power; decision of
   --  the user: the DMI's box has no store and comes up in its default,
   --  DMI_Texts.Default_Language): code 2 bytes, as MSG_DRIVER_DATA kind
   --  10 carries it (ISO 639-1, lower case Latin-1 letters), 0 0 none
   --  selected. The on-board sends it as it sends MSG_STORED_VALUES: in
   --  the first cycle, at a change, and again after MSG_DMI_HELLO. The
   --  DMI selects its texts by it (DMI_Texts); none selected: its
   --  default language, the one a box comes up in (decision of the user
   --  of 2026-12-12: the on-board is the one keeper of the language, so
   --  a new on-board and a DMI that kept running agree); a code it does
   --  not hold: it keeps the language it shows (the decision covers
   --  "none" only). Receiving the language it shows, the default with
   --  none included, changes nothing and sends nothing back. An on-board that
   --  never sends it leaves the DMI at its own language. Decision: a
   --  message of its own, not a fourth form of MSG_STORED_VALUES: a DMI
   --  that does not know it ignores it whole (an unknown type), where an
   --  unknown length of MSG_STORED_VALUES would drop the stored values
   --  with it. Fixed length Language_Length; a receiver ignores any other
   --  length.
   Language_Length : constant := 2;

   MSG_ATO : constant Msg_Type_T := 16#0B#;
   --  The information of the ERTMS/ATO on-board (DMI 8.5) as the EVC
   --  relays it, and the position of the ATO selector (SUBSET-026
   --  3.15.11.2), which the on-board holds and retains. The DMI shows the
   --  ATO objects only while the selector is "On" (8.5.1.1) and only
   --  those the on-board reports; it derives nothing. Every byte value is
   --  defined here; a value not listed takes the "nothing known" reading
   --  of its field, which shows nothing.
   --
   --  selector u8: the ATO selector position (11.3.14, Table 43a)
   --    1 Stand-by, 2 On; any other value: not known, read as Stand-by
   --    (nothing of 8.5 is shown, the ATO selector window proposes no
   --    position)
   --  status u8: the ATO status in G1 (8.5.2.4)
   --    0 none, 1 ATO01 "ATO selected", 2 ATO02 "ATO ready for
   --    engagement", 3 ATO03 "ATO engaged", 4 ATO04 "ATO disengaging",
   --    5 ATO05 "ATO failure"; any other value: none
   --  warning u8: non-zero while the ERTMS/ATO on-board requests the
   --    warning sound (8.5.1.7: S2 is played as long as it is set)
   --  location u8: 1 the train is at a stopping point, the ATO
   --    information is composed as in 8.5.1.2 c (stopping accuracy,
   --    dwell time, door information); any other value: outside
   --    stopping points, 8.5.1.2 d (next stopping point name and
   --    estimated arrival time, skip stopping point status, target
   --    advice speed, coasting advice, next advice change marker)
   --  accuracy u8: stopping accuracy in G2 (8.5.4)
   --    0 none, 1 ATO06 overshoot, 2 ATO07 undershoot, 3 ATO08 accurate
   --    stop; any other value: none
   --  dwell u16: remaining dwell time in G3 (8.5.5), seconds; the format
   --    '[m]m:ss' ends at 99:59, so 0 .. 5999 are shown and any other
   --    value (16#FFFF# by convention) is none
   --  train_hold u8: non-zero: "Train hold", ATO09 in G3 in place of the
   --    dwell time (8.5.5.7)
   --  doors u8: door information in G4 (8.5.6.3)
   --    0 none, 1 ATO10 request to open both sides doors, 2 ATO11
   --    request to open left doors, 3 ATO12 request to open right doors,
   --    4 ATO13 doors are open, 5 ATO14 request to close doors, 6 ATO15
   --    doors are being closed by ATO, 7 ATO16 doors are closed; any
   --    other value: none
   --  skip u8: skip stopping point status in G5 (8.5.8.4)
   --    0 none, 1 ATO17 inactive, 2 ATO18 requested by ATO-TS, 3 ATO19
   --    requested by driver; any other value: none
   --  advice_speed u16: target advice speed in B0 (8.5.9), km/h;
   --    0 .. 400 are shown, any other value (16#FFFF# by convention) is
   --    none
   --  coasting u8: non-zero: coasting advice, ATO20 in B8 (8.5.10)
   --  eta_hour u8, eta_minute u8, eta_second u8: estimated arrival time
   --    at the next stopping point, 24 hour local time (8.5.7.4); an
   --    hour above 23, a minute or a second above 59 is none
   --  name_length u8, then name_length bytes: the name of the next
   --    stopping point (8.5.7.3), Latin-1, at most ATO_Max_Name bytes;
   --    0: no name
   --  count u8, then per stopping point: distance u16, metres from the
   --    train front to the stopping point (8.5.3.5). Stopping points
   --    beyond the longest planning range (32000 m, 8.3.3.4) are left
   --    out; of more than DMI_Planning.Max_Stopping_Points the nearest
   --    ones are kept. They are displayed within the movement authority
   --    and up to the first target at zero speed (8.5.3.2).
   --  The length must be exactly ATO_Fixed_Length + name_length + 2 *
   --  count; any other message, and one with a name_length above
   --  ATO_Max_Name, is ignored as a whole.
   --  The next advice change marker of 8.5.11 travels in MSG_PLANNING
   --  (next_advice_dist) with the other planning distances.
   ATO_Header_Length : constant := 17; -- selector .. name_length
   ATO_Fixed_Length  : constant := 18; -- ... plus the count
   ATO_Max_Name      : constant := 32;
   ATO_Stop_Entry_Length : constant := 2;
   MSG_SYSTEM_STATUS : constant Msg_Type_T := 16#0C#;
   --  An event of a system status message of the catalogue of chapter 15
   --  (Tables 68 and 70). The EVC detects the SUBSET-026 conditions and
   --  reports them; the DMI owns the rest (DMI_System_Status): the text
   --  and its case (15.1.1.3), the first group / bold (8.2.3.4.7 a), the
   --  acknowledgement (15.1.1.4), the time stamp (its clock, MSG_STATUS),
   --  the 30 s timers, the end by a button of the Main window, the end by
   --  a mode change (15.1.1.2) and the single instance (15.1.1.7).
   --    entry u8: catalogue entry number, one of the SS_* below; any
   --      other value: the message is ignored
   --    event u8: 0 start: the start condition of a row of the entry is
   --                fulfilled (a start while the entry is displayed is a
   --                second instance, 15.1.1.7);
   --              1 end: the end condition of SUBSET-026 that the entry
   --                names is fulfilled, and, for the entries of a brake
   --                command reason, that reason is revoked by a mode
   --                change as per 4.12.1.2 (15.1.1.6). Ignored by the
   --                entries whose end the DMI owns alone (Trackside
   --                malfunction, Train is rejected, ...).
   --              2 the event that starts the 30 s of an entry "displayed
   --                for 30 s once / from ...": 3.14.1.6 fulfilled (SS 1),
   --                a train movement is detected (SS 17). Ignored by the
   --                other entries.
   --              any other value: the message is ignored
   --  An end or an intermediate event for an entry that is not displayed
   --  is ignored. The catalogue entries: a row group of Table 68 / 70
   --  with the same text, end condition and Table 4.7.2 row of
   --  SUBSET-026 (start conditions in brackets):
   SS_Balise_Read_Error_Brake : constant := 1;
   --  "Balise read error" (3.16.2.4.4.3, 3.16.2.5.3, 3.16.2.6.1,
   --  3.16.2.7.1.1, 3.16.2.7.2.2): 30 s from event 2 (3.14.1.6)
   SS_Balise_Read_Error_Trip : constant := 2;
   --  "Balise read error" (4.6.3 [17], [66]): end = PT mode left,
   --  4.6.3 [62], [63], [68]
   SS_Trackside_Malfunction : constant := 3;
   --  (3.16.2.4.9): 30 s from the start
   SS_Communication_Error_Brake : constant := 4;
   --  "Communication error" (3.16.3.4.1): end = 3.14.1.7 or the brake
   --  command reason revoked (4.12.1.2), not before 30 s displayed
   SS_Communication_Error_Trip : constant := 5; -- (4.6.3 [41])
   SS_Entering_FS : constant := 6; -- (4.4.9.1.4): end = 4.4.9.1.4
   SS_Entering_OS : constant := 7; -- (4.4.12.1.7): end = 4.4.12.1.7
   SS_Entering_SM : constant := 8; -- (4.4.21.1.6): end = 4.4.21.1.6
   SS_Runaway_Movement : constant := 9;
   --  (3.14.2.4, 3.14.3.2, 3.14.4.2 and 3.14.4.5, 3.18.3.3.1,
   --  4.4.11.1.5.1): end = 3.14.1.5
   SS_SM_Refused : constant := 10;        -- (5.21.2 A220): Main window
   SS_SM_Request_Failed : constant := 11; -- (5.21.4.1): Main window
   SS_SH_Refused : constant := 12;        -- (5.6.2 A220): Main window
   SS_SH_Refused_Trip : constant := 13;   -- (4.6.3 [35]): end = [63]
   SS_SH_Request_Failed : constant := 14; -- (5.6.4.1.2): Main window
   SS_Trackside_Not_Compatible : constant := 15;
   --  (3.5.3.7 d) 2nd bullet): 30 s from the start
   SS_Trackside_Not_Compatible_Trip : constant := 16; -- (4.6.3 [65])
   SS_Train_Data_Changed : constant := 17;
   --  (5.17.2.2 A1): 30 s from event 2 (a train movement is detected)
   SS_Train_Data_Changed_Brake : constant := 18;
   --  (5.17.2.2 S2, S4): end = 5.17.2.2 S3 (E3), S5 (E5)
   SS_Safe_Consist_Length : constant := 19;
   --  "Safe consist length no longer available" (4.4.21.1.12): end =
   --  3.14.1.7.6 or the brake command reason revoked (4.12.1.2), not
   --  before 30 s displayed
   SS_Train_Rejected : constant := 20;    -- (5.4.3.2 A40): Main window
   SS_Unauthorized_Passing : constant := 21;
   --  "Unauthorized passing of EOA / LOA" (4.6.3 [11], [12], [16], [18],
   --  [43])
   SS_No_MA_Level_Transition : constant := 22; -- (4.6.3 [39], [67])
   SS_SR_Distance_Exceeded : constant := 23;   -- (4.6.3 [42])
   SS_SH_Stop_Order : constant := 24;          -- (4.6.3 [49], [52])
   SS_SR_Stop_Order : constant := 25;
   --  (4.6.3 [36], 4.6.3 [54] (X >= 2), 6.6.2.2.2 (X = 1))
   SS_Emergency_Stop : constant := 26;         -- (4.6.3 [20])
   SS_RV_Distance_Exceeded : constant := 27;
   --  (3.15.4.8, 4.4.18.1.4): end = 3.14.1.7.1
   SS_PT_Distance_Exceeded : constant := 28;
   --  (4.4.14.1.3, 4.4.14.1.3.2): end = 3.14.1.7.4
   SS_No_Track_Description : constant := 29;   -- (4.6.3 [69])
   SS_Route_Unsuitable_Gauge : constant := 30;
   --  (3.12.2.3 a)): end = route suitability data deleted (A.3.4,
   --  3.7.3.2 d), 3.7.3.1 h) with 3.12.2.3 a) not fulfilled)
   SS_Route_Unsuitable_Traction : constant := 31; -- (3.12.2.3 b)), idem
   SS_Route_Unsuitable_Axle_Load : constant := 32; -- (3.12.2.3 c)), idem
   SS_FRMCS_Registration_Failed : constant := 33;
   --  (5.4.3.2 A41, A42, A43): end = the driver elects to perform the
   --  mission with only one radio system, or Main window
   SS_GSMR_Registration_Failed : constant := 34;
   --  (5.4.3.2 A29, A42, A43): idem
   SS_NL_No_Longer_Permitted : constant := 35;
   --  (4.4.15.1.1.3): to be acknowledged (15.1.1.4.1), ends when
   --  acknowledged
   SS_Odometer_Impaired : constant := 36;      -- (3.6.8.5): end = 3.6.8.6
   SS_ATO_Needs_Data : constant := 37;
   --  Table 70 (SUBSET-125 7.14.2.13): end = 7.14.2.14
   SS_ATO_Runaway_Movement : constant := 38;
   --  "Runaway movement", Table 70 (SUBSET-125 7.14.2.18): end = 7.14.2.18
   --  The trip reason entries (2, 5, 13, 16, 21 .. 26, 29) end with
   --  "PT mode left, 4.6.3 [62], [63]" and [68] where the row says so.
   --  "Main window": ends as soon as any button of the Main window is
   --  selected, which the DMI detects and reports (driver action 16).
   --  Not in the catalogue: "[name of NTC] brake demand" (Table 68) and
   --  Table 69, which need the name of a National System (15.1.1.5): NTC
   --  is out of scope.
   System_Status_Length : constant := 2;

   MSG_SYSTEM_VERSION : constant Msg_Type_T := 16#0E#;
   --  The operated system version (SUBSET-026 3.17.2), which the System
   --  version window shows (DMI 11.5.2, Table 46, Figure 135: "3.0"):
   --    x u8: the first number X, the three MSBs of M_VERSION (7.5.1.79),
   --      0 .. 7,
   --    y u8: the second number Y, the four LSBs, 0 .. 15.
   --  Fixed length System_Version_Length; a message of any other length
   --  is ignored as a whole. An X above 7 or a Y above 15 (16#FF# by
   --  convention) is "not known": the window shows the label and no
   --  value, as it does before the first message.
   System_Version_Length : constant := 2;

   MSG_VBC_LIST : constant Msg_Type_T := 16#0F#;
   --  The Virtual Balise Covers stored on-board (SUBSET-026 3.15.9), for
   --  the topic "VBCs stored on-board" of the Data view window (DMI
   --  Table 45, 11.5.1.6: "VBC #n set code"):
   --    count u8 (0 .. VBC_List_Max: the on-board's store, 20 covers set
   --      by the driver and 10 ordered by trackside, SUBSET-040 4.5.1.2
   --      and 4.3.2.1 w)), then per VBC:
   --    code u32: its VBC set code as DMI 11.3.12.5 composes it, NID_VBCMK
   --      in the 6 least significant bits, NID_C in the next 10 and
   --      T_VBC (7.5.1.154.1, 8 bits) above them: 0 .. VBC_Code_Max.
   --  The length must be exactly 1 + 4 * count; any other message, a
   --  count above VBC_List_Max or a code above VBC_Code_Max is ignored as
   --  a whole. The list replaces the previous one; count 0 is "no VBC
   --  stored". The enabling conditions of Table 36 #5 / #6 still come
   --  from MSG_ONBOARD (national bits 2 and 3), which is where the
   --  on-board states its storage capacity.
   VBC_List_Max    : constant := 30;
   VBC_Code_Max    : constant := 16#FF_FFFF#;  -- 24 bits: 6 + 10 + 8
   VBC_Code_Length : constant := 4;

   -- EVC simulator -> UI (visualization; the DMI ignores these)
   MSG_TRACK_LAYOUT : constant Msg_Type_T := 16#08#;
   --  eoa u32, release_speed u8,
   --  mrsp count u8, per entry: start u32, speed u16
   --  gradient count u8, per entry: start u32, value i8 (permille)
   --  condition count u8, per entry: symbol u8 (TC number),
   --    announce u32, start u32, end u32
   --  lx_from u32, lx_at u32,
   --  tunnel_announce u32, tunnel_start u32, tunnel_end u32,
   --  level_ann u32, level_transition u32, taf u32
   --  (all distances in metres from the mission start)

   MSG_SIM_STATE : constant Msg_Type_T := 16#09#;
   --  position u32 (m), speed u16 (km/h),
   --  mode u8 (0 SB / 1 SR / 2 FS / 3 TR / 4 AD),
   --  monitoring u8 (0 CSM / 1 TSM / 2 RSM),
   --  demand i8 (-100..100), brake_commanded u8
   Sim_State_Length : constant := 10;

   -- UI -> DMI
   MSG_POINTER : constant Msg_Type_T := 16#50#;
   --  event u8 (0 down, 1 up, 2 move), x u16, y u16
   Pointer_Length : constant := 5;

   -- UI -> DMI: the keys of the DMI unit on the driver's desk (not the
   -- touch screen)
   MSG_DESK_INPUT : constant Msg_Type_T := 16#52#;
   --  input u8, pressed u8 (1 the key goes down, 0 it comes up; any
   --  other value: the message is ignored). Inputs:
   --   1 Settings (DMI 8.6.1.6): the desk button that opens the
   --     Settings window, an up-type button (8.6.1.7): the window opens
   --     when the key comes up after it went down while the default
   --     window was displayed, and only if it still is (5.3.1.1.5),
   --   2 Isolation (DMI 5.6.1.1, SUBSET-026 4.7.1.3): the means to
   --     isolate the ERTMS/ETCS on-board equipment, a delay-type key
   --     (5.3.2.6.6): held down for at least 2 s and then released it
   --     sends MSG_DRIVER_ACTION 20; available in every mode and window
   --     (SUBSET-026 4.7.2, 'Isolation' input in all modes).
   --  Other input numbers are reserved (DMI 5.2.2.4 / 5.2.3.4 allow
   --  desk means for the luminance and the volume) and ignored, as is
   --  a message of another length.
   Desk_Input_Length : constant := 2;
   DESK_SETTINGS  : constant := 1;
   DESK_ISOLATION : constant := 2;

   -- UI -> EVC simulator
   MSG_DESK : constant Msg_Type_T := 16#51#;
   --  demand i8 (-100 full brake .. 100 full traction), auto_drive u8
   Desk_Length : constant := 2;

   -- DMI -> EVC
   MSG_DRIVER_ACTION : constant Msg_Type_T := 16#40#;
   --  action u8, arg u16; action 2 (ack) only: followed by id u16
   --  actions: 0 TAF yes, 1 speed toggle, 2 ack (see below),
   --  3 tunnel toggle, 4 geo toggle, 5 start mission, 6 override EOA,
   --  7 shunting request, 8 exit shunting, 9 adhesion (arg 0/1),
   --  10 train integrity confirmed, 11 level selected (arg Level_T'Pos),
   --  12 non-leading,
   --  13 ATO engage / disengage, the G1 button (DMI 8.5.2.5 / 8.5.2.6):
   --     arg 1 request the start of automatic driving (pressed while
   --     ATO02 was displayed), arg 0 request its stop (ATO03 or ATO04),
   --  14 skip stopping point, the G5 delay-type button (DMI 8.5.8.5):
   --     arg 1 request the skip (pressed while ATO17 was displayed),
   --     arg 0 revoke it (ATO19),
   --  15 ATO selector position entered or revalidated in the ATO
   --     selector window (DMI 11.3.14, Table 43a): arg 1 Stand-by, 2 On
   --  16 a button of the Main window was selected (arg 0): sent when the
   --     selection ends a displayed system status message whose end
   --     condition is "as soon as any button in the main window is
   --     selected" (Table 68, MSG_SYSTEM_STATUS), before the action of
   --     the button itself, so that the on-board applies that end too;
   --     not sent when no such message is displayed
   --  17 Supervised Manoeuvre (DMI Table 33 #11 / #12, 11.7.8): arg 0
   --     'Initiate SM', 1 'Continue in SM', 2 'Exit SM',
   --  18 BMM reaction inhibition (DMI Table 35 #4, SUBSET-026 5.22):
   --     arg 0 'BMM reaction inhibition', 1 'Revoke BMM reaction
   --     inhibition',
   --  19 Maintain Shunting (DMI Table 33 #9, SUBSET-026 4.4.20.1.5)
   --  20 isolate the ERTMS/ETCS on-board equipment (DMI 5.6.1.1,
   --     SUBSET-026 4.6.3 condition [1]), arg 0: the desk isolation key
   --     (MSG_DESK_INPUT input 2) was held for 2 s and released. The
   --     DMI sends it in every mode; leaving IS is a special operating
   --     procedure outside the DMI (SUBSET-026 4.4.3.1.3).
   --  21 Train Data entry requested (arg 0): the driver selected 'Train
   --     data' in the Main window (DMI Table 33 #3, SUBSET-026 5.4.3.2);
   --     the DMI opens the window itself, the on-board records the action
   --     (SUBSET-027 4.2.4.11, M_DRIVERACTIONS 20)
   --  22 Train Data entry left (arg 0): the driver closed the Train
   --     data window or the Train data validation window with [Close],
   --     or the DMI stopped the entry (11.7.1.7, 11.7.1.9), without the
   --     Train Data having been sent; the entry of SUBSET-026 3.18.3.3.1
   --     that action 21 began has ended (no SUBSET-027 record),
   --  23 SR speed / distance entry requested (arg 0): the driver
   --     selected 'SR speed / distance' in the Special window (DMI Table
   --     34 #2) and the DMI opened the SR speed / distance window; the
   --     entry of SUBSET-026 4.4.11.1.5.1 begins,
   --  24 SR speed / distance entry left (arg 0): that window closed with
   --     [Close] or stopped by the DMI without MSG_DRIVER_DATA kind 3;
   --     the entry of 4.4.11.1.5.1 has ended
   --  25 reserved
   Driver_Action_Length : constant := 3;
   --  Action 2, the driver's acknowledgement (DMI 5.4.1), names the one
   --  request it answers. Its payload is Driver_Ack_Length bytes:
   --    action u8 = 2,
   --    arg u16   = kind (DMI_Ack.Ack_Kind_T'Pos): 0 level transition,
   --                1 mode change, 2 fixed text message, 3 plain text
   --                message, 4 system status message, 5 brake release,
   --                6 NTC text message,
   --    id u16    = for kinds 2, 3, 4 and 6 the id of the acknowledged
   --                text message as given in MSG_TEXT; 0 otherwise.
   --                A system status message of MSG_SYSTEM_STATUS (kind 4)
   --                is named by 16#8000# + its catalogue entry number
   --                (SS_*), so an EVC that still sends MSG_TEXT class 2
   --                messages to be acknowledged keeps their ids below
   --                16#8000# to tell the two apart.
   --  All other actions keep the Driver_Action_Length payload. A receiver
   --  accepts both lengths and ignores an action 2 of the short form
   --  (it does not say what was acknowledged).
   Driver_Ack_Length : constant := 5;

   MSG_DRIVER_DATA : constant Msg_Type_T := 16#41#;
   --  kind u8, then:
   --   0 driver id  : len u8, Latin-1 bytes
   --   1 TRN        : len u8, Latin-1 bytes
   --   2 train data : the seven items of the flexible train data entry
   --                  (DMI 11.3.9.6 b, Table 40), sent once the driver
   --                  validated them (DMI 11.7.1.6.1):
   --                    length u16 (m, L_TRAIN),
   --                    brake percentage u16 (%),
   --                    max speed u16 (km/h, V_MAXTRAIN),
   --                    train category cd u8 (NC_CDTRAIN, SUBSET-026
   --                      7.5.1.82.2), 16#FF# no value,
   --                    train category other u16 (NC_TRAIN, 7.5.1.84,
   --                      a bit set; 0 no value),
   --                    axle load category u8 (M_AXLELOADCAT, 7.5.1.62),
   --                      16#FF# no value,
   --                    airtight u8 (M_AIRTIGHT, 7.5.1.61), 16#FF# no
   --                      value,
   --                    loading gauge u8 (M_LOADINGGAUGE, 7.5.1.68),
   --                      16#FF# no value,
   --                    train type u8: 0 the items were entered one by
   --                      one (the flexible layout), 1 .. the count of
   --                      MSG_TRAIN_TYPES the type chosen on the fixed
   --                      layout (11.3.9.6 a), whose data the items
   --                      above are; the on-board refuses an index above
   --                      its types or items that differ from the type's.
   --                  Driver_Data_Train_Length bytes; the short form of
   --                  Driver_Data_Train_Short_Length bytes, without the
   --                  train type, is read as type 0. Decision: the rule of
   --                  MSG_STORED_VALUES, a form one byte short is the
   --                  form before the train type; a DMI without the
   --                  fixed layout (and the bench's scripted driver,
   --                  Sim_Onboard_Env) entered the items one by one,
   --                  which is what type 0 says, so its data are taken
   --   3 SR data    : speed u16, distance u16
   --   4 GSM-R network ID (DMI 11.3.4, SUBSET-026 3.18.4.3.6): len u8,
   --                  Latin-1 bytes.
   --                  len 0: the driver elects to modify the GSM-R
   --                    network ID ('GSM-R network ID' pressed, Table 49
   --                    S3-1 / Table 50 S5-1): the on-board acquires the
   --                    list of networks (MSG_RADIO_NETWORKS),
   --                  len 1 .. Radio_Network_Name_Max: the network the
   --                    driver selected from that list (S3-2-2 / S5-2-2),
   --                    its name as the list gave it
   --   5 RBC data   : the RBC contact information (DMI 11.3.5, SUBSET-026
   --                  5.4.3.2 S3), Driver_Data_RBC_Length bytes:
   --                    choice u8: 0 entered in the RBC data window,
   --                      1 'Contact last RBC' (NID_RBC 16383 "Contact
   --                      last known RBC", 7.5.1.96), 2 'Use short
   --                      number' (NID_RADIO all F, "use the short
   --                      number stored onboard", 7.5.1.95),
   --                    rbc_id u32: choice 0 only (else 0), the RBC ID
   --                      as entered, 0 .. 16 777 214 (A.3.11); its 14
   --                      least significant bits are NID_RBC, the rest
   --                      NID_C (DMI 11.3.5.3.1),
   --                    phone_len u8: choice 0 only (else 0), 0 .. 16;
   --                      0 when the window had no 'RBC phone number'
   --                      field (11.3.5.4),
   --                    phone 16 bytes: the digits '0' .. '9' of the RBC
   --                      phone number (NID_RADIO, 16 digits, 7.5.1.95)
   --                      left adjusted, padded with 0 bytes
   --   6 Radio network type (DMI 11.3.15): type u8, 1 FRMCS,
   --                  2 FRMCS+GSM-R, 3 GSM-R (Table 43b);
   --                  Driver_Data_Byte_Length bytes
   --   7 Mission with one radio system (DMI 11.3.16): choice u8, 0 'No',
   --                  1 'Yes'; Driver_Data_Byte_Length bytes
   --   8 Set VBC    : code u32, the 'VBC set code' (DMI 11.3.12) as the
   --                  driver entered it, 0 .. VBC_Code_Max: NID_VBCMK in
   --                  the 6 least significant bits, NID_C in the next 10,
   --                  T_VBC in the rest (11.3.12.5). Sent once the Set
   --                  VBC validation window is left with 'Yes' (11.7.1.6.2,
   --                  Table 54 S6-2); Driver_Data_VBC_Length bytes
   --   9 Remove VBC : code u32, the 'VBC remove code' (DMI 11.3.13),
   --                  0 .. VBC_Code_Max: NID_C in the 10 least
   --                  significant bits, NID_VBCMK in the next 6, the rest
   --                  (at most 8 bits) not used by the on-board
   --                  (11.3.13.5). Sent once the Remove VBC validation
   --                  window is left with 'Yes' (Table 54 S7-2);
   --                  Driver_Data_VBC_Length bytes
   --  10 Language   : code 2 bytes, the ISO 639-1 code of the language
   --                  the driver selected in the Language window (DMI
   --                  11.3.6, Table 54 S2) in lower case Latin-1 letters
   --                  ("en" English, "de" German); sent on every entry
   --                  or revalidation. The on-board stores the language
   --                  (SUBSET-026 A.3.4), keeps it without power and
   --                  tells it back to the DMI (MSG_LANGUAGE), so that a
   --                  DMI that restarts shows it again; its own fixed
   --                  text messages (3.12.3.3.1, Q_TEXT 7.5.1.136) it
   --                  holds in English only and does not choose by it.
   --                  Driver_Data_Language_Length bytes
   Driver_Data_Train_Length : constant := 14;
   Driver_Data_Train_Short_Length : constant := 13;
   Driver_Data_RBC_Length   : constant := 23;
   Driver_Data_Byte_Length  : constant := 2;
   Driver_Data_VBC_Length   : constant := 5;
   Driver_Data_Language_Length : constant := 3;
   RBC_Phone_Max            : constant := 16;

   MSG_STATUS_ENDED : constant Msg_Type_T := 16#42#;
   --  The DMI ended a system status message of MSG_SYSTEM_STATUS by
   --  itself (DMI 15.1.1.2, 15.1.1.5 Table 68): its 30 s timers counted
   --  from the start or from the event 2, a change to a mode where the
   --  message is not displayed, a button of the Main window. One frame
   --  per entry ended, so that the on-board's view of the messages
   --  displayed (SUBSET-027 4.2.4.23) follows. Not sent for the ends
   --  the on-board knows already: its own event 1 (with the 30 s after
   --  it) and the driver's acknowledgement (MSG_DRIVER_ACTION 2).
   --    entry u8: the catalogue entry number (SS_*)
   --  Status_Ended_Length bytes; a receiver ignores any other length
   Status_Ended_Length : constant := 1;

   MSG_DMI_HELLO : constant Msg_Type_T := 16#43#;
   --  The DMI (re)started: sent once by DMI_Core.Initialise, before any
   --  other frame of the DMI; and when the DMI asks for the whole picture
   --  again (DMI_Core.Request_Picture: frames of the on-board lost, its
   --  restart, the end of a loss; at most one a second), so that the
   --  on-board sends again, in its
   --  next cycle, what it sends only once or at a change and the DMI
   --  shows until it changes: MSG_TRAIN_TYPES, MSG_SYSTEM_VERSION,
   --  MSG_STORED_VALUES, MSG_LANGUAGE, MSG_RBC_CONTACT (when a contact
   --  is stored),
   --  MSG_STATUS (once, with the position or "unknown"), MSG_TRACK_COND
   --  and MSG_VBC_LIST (the lists as they are, empty included), and what
   --  is displayed: a MSG_TEXT for every text shown and not removed (its
   --  hour and minute of first display, the acknowledgement asked while
   --  it is awaited) and a MSG_SYSTEM_STATUS start for every entry the
   --  on-board sees displayed (its starts and ends sent, the driver's
   --  acknowledgements, the ends the DMI reported by MSG_STATUS_ENDED).
   --  Not sent again: what the on-board sends every cycle
   --  (MSG_MODE_LEVEL, MSG_ONBOARD, MSG_SPEED_STATE, MSG_STATUS while the
   --  position is known), what the DMI asks for (MSG_RADIO_NETWORKS), and
   --  MSG_TEXT_REMOVE. A text or an entry the DMI shows already is not
   --  shown twice (the same text id replaces its message; the start of
   --  an active entry begins its end conditions anew, 15.1.1.7).
   --  No payload (Dmi_Hello_Length); a receiver ignores any other length.
   Dmi_Hello_Length : constant := 0;

   -- DMI -> UI
   MSG_FRAME : constant Msg_Type_T := 16#60#;
   --  x u16, y u16, w u16, h u16, pixels w*h bytes (colour indices)

   MSG_SOUND : constant Msg_Type_T := 16#61#;
   --  sound u8 (0 click, 1 sinfo, 2 s1, 3 s2 start, 4 s2 stop)
   --  The DMI starts or stops a sound: one frame, two receivers, the
   --  UI's loudspeaker and the on-board, which writes the record 22 of
   --  SUBSET-027 4.2.4.22 (DMI_SOUND_STATUS) at the start of Sinfo, S1
   --  and S2 (4.3.1.1; the click is none of the three); the on-board
   --  does not command the sounds.
   Sound_Length : constant := 1;

   MSG_SETTINGS : constant Msg_Type_T := 16#62#;
   --  The state of the devices of the DMI unit that the UI plays: the
   --  display unit shows MSG_FRAME, which carries colour indices, and
   --  the loudspeaker plays MSG_SOUND, so the luminance and the volume
   --  the driver chose are applied by the UI (DMI 5.2.2.1, 5.2.3.1):
   --   brightness u8 0 .. 10 (General_Parameters.Display_Luminance),
   --   volume u8 0 .. 10 (General_Parameters.Loudspeaker_Volume),
   --   isolated u8 1 while the mode is IS, else 0: the indication of the
   --     isolation device (DMI 8.2.3.1.2.2, SUBSET-026 4.7.1.3), a lamp
   --     of the desk isolation key, for a host that has one; on the
   --     failure picture of a lost link and on the dark screen too. The
   --     DMI also draws the isolation in B7 in all these states
   --     (MSG_MODE_LEVEL), so a box without a lamp shows it.
   --  0 is the lowest level of the device and 10 its highest. The range
   --  is the device's (5.2.2.3, 5.2.3.3), but level 0 is never dark or
   --  mute: the display must stay readable and the sounds must still
   --  draw the driver's attention (14.1.1.1). Sent once after
   --  DMI_Core.Initialise, once after the EVC link (re)starts, and
   --  whenever a value changes; a receiver keeps the last one.
   Settings_Length : constant := 3;

   Header_Length : constant := 5;

   -- Little endian primitives over Stream_Element_Array; Offset always
   -- points at the next element to read or write and is advanced.

   procedure Put_U8 (Buffer : in out Stream_Element_Array;
                     Offset : in out Stream_Element_Offset;
                     Value  : Unsigned_8);

   procedure Put_U16 (Buffer : in out Stream_Element_Array;
                      Offset : in out Stream_Element_Offset;
                      Value  : Unsigned_16);

   procedure Put_U32 (Buffer : in out Stream_Element_Array;
                      Offset : in out Stream_Element_Offset;
                      Value  : Unsigned_32);

   function Get_U8 (Buffer : Stream_Element_Array;
                    Offset : in out Stream_Element_Offset) return Unsigned_8;

   function Get_U16 (Buffer : Stream_Element_Array;
                     Offset : in out Stream_Element_Offset) return Unsigned_16;

   function Get_U32 (Buffer : Stream_Element_Array;
                     Offset : in out Stream_Element_Offset) return Unsigned_32;

   procedure Put_Header (Buffer   : in out Stream_Element_Array;
                         Offset   : in out Stream_Element_Offset;
                         The_Type : Msg_Type_T;
                         Length   : Natural);

end DMI_Protocol;
