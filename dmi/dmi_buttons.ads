--  ETCS DMI
--  Button engine per DMI 5.3.2: up-type, down-type and delay-type buttons
--  and touch sensitive areas, driven by pointer events from the UI.

with Display;

package DMI_Buttons is

   type Button_ID_T is (BTN_TAF_Yes,       -- 8.2.3.3 "Yes" answer
                        BTN_Speed_Toggle,  -- 8.2.2.4 sensitive area A/B
                        BTN_Ack,           -- 5.4.1.4 acknowledgement area
                        BTN_Msg_Up,        -- 8.2.3.4.7 f scroll up (E10)
                        BTN_Msg_Down,      -- 8.2.3.4.7 f scroll down (E11)
                        BTN_Tunnel_Toggle, -- 8.2.3.6.4 sensitive C2/C3/C4
                        BTN_Geo_Toggle,    -- 8.4.4.4 sensitive G12
                        BTN_Zoom_In,       -- 8.3.10.2 [Scale Up] (D9)
                        BTN_Zoom_Out,      -- 8.3.10.3 [Scale Down] (D12)
                        BTN_F1,            -- 8.6.1 window selection
                        BTN_F2,
                        BTN_F3,
                        BTN_F4,
                        BTN_F5,
                        BTN_Window_Close,  -- 5.3.2.7 [Close]
                        BTN_Menu_1,        -- 10.2.1 menu window buttons
                        BTN_Menu_2,
                        BTN_Menu_3,
                        BTN_Menu_4,
                        BTN_Menu_5,
                        BTN_Menu_6,
                        BTN_Menu_7,
                        BTN_Menu_8,
                        BTN_Menu_9,
                        BTN_Menu_10,
                        BTN_Menu_11,
                        BTN_Menu_12,
                        --  10.3.5: a data entry window has more objects
                        --  than a menu window: 12 keyboard keys, the
                        --  label and the data part of up to 4 input
                        --  fields and the 'Yes' button of Table 24
                        BTN_Menu_13,
                        BTN_Menu_14,
                        BTN_Menu_15,
                        BTN_Menu_16,
                        BTN_Menu_17,
                        BTN_Menu_18,
                        BTN_Menu_19,
                        BTN_Menu_20,
                        BTN_Menu_21,
                        --  Tables 22 and 23: [Previous] and [Next] of a
                        --  topic spread over several windows
                        BTN_Menu_22,
                        BTN_Menu_23,
                        --  11.3.3.5: the Driver ID window of the Start
                        --  Up step S1 adds the 'settings' and 'train
                        --  running number' buttons to those of the data
                        --  entry window
                        BTN_Menu_24,
                        BTN_Menu_25,
                        BTN_ATO_Engage,    -- 8.5.2.5/.6 G1 engage/disengage
                        BTN_ATO_Skip);     -- 8.5.8.5 G5 skip stopping point

   subtype Menu_Button_T is Button_ID_T range BTN_Menu_1 .. BTN_Menu_25;
   subtype F_Button_T is Button_ID_T range BTN_F1 .. BTN_F5;
   --  the buttons of the window on display: [Close] and its own ones
   subtype Window_Button_T is Button_ID_T
     range BTN_Window_Close .. BTN_Menu_25;

   --  DMI 5.3.2.6. The repeat function of 5.3.2.6.5 is a property of the
   --  button, not of the down type: "a down-type button CAN have a
   --  repeat function". 5.3.2.7.2 requires it for [Delete], [Up] and
   --  [Down]; every other owner chooses, and a plain Down_Type does not
   --  repeat. DMI 10.3.2.5 b is the other place that asks for it: an
   --  alphanumeric data key selects another character under the same key
   --  when it is held.
   type Kind_T is (Up_Type, Down_Type, Down_Repeat_Type, Delay_Type);

   subtype Down_Kind_T is Kind_T range Down_Type .. Down_Repeat_Type;

   type Pointer_Event_T is (Down, Up, Move);

   -- Register/refresh a button with its absolute touch sensitive area.
   -- Buttons not set active do not react to the pointer.
   procedure Set_Active (ID       : Button_ID_T;
                         The_Area : Display.Area_T;
                         Kind     : Kind_T);

   procedure Set_Inactive (ID : Button_ID_T);

   -- The window on display was replaced by another one: a press begun
   -- on a button of the window that is gone ends there, with no
   -- activation, also when a button of the new window has the same
   -- identity, area and kind (DMI 5.3.2.6.2, 5.3.2.6.3)
   procedure Window_Replaced;

   -- The object this button stands for was replaced by another one in
   -- the same area (another acknowledgement request, DMI_Ack): a press
   -- begun on the button ends there, with no activation, and a
   -- delay-type button's 2 s do not run on (DMI 5.3.2.6.2, 5.3.2.6.3,
   -- 5.3.2.6.6)
   procedure Object_Replaced (ID : Button_ID_T);

   procedure Pointer_Event (Event : Pointer_Event_T;
                            X, Y  : Natural);

   -- Advance time dependent behaviour (down-type repeat, delay-type
   -- timing); Dt_Ms is the elapsed time since the last call
   procedure Tick (Dt_Ms : Natural);

   -- Pressed state for rendering (DMI 5.3.2.5; delay-type toggles its
   -- pressed rendering every 0.25 s per 5.3.2.6.6)
   function Is_Pressed (ID : Button_ID_T) return Boolean;

   -- Take the next queued button activation; False when none pending
   function Pop_Activation (ID : out Button_ID_T) return Boolean;

end DMI_Buttons;
