--  ETCS DMI
--  Core of the DMI: protocol message handling, state application and
--  rendering, independent of any transport. The live main (dmi.adb) feeds
--  it from a socket; the regression runner feeds it directly in process.

with Ada.Streams; use Ada.Streams;
with DMI_Protocol; use DMI_Protocol;

package DMI_Core is

   -- Reset the DMI to its power-up state
   procedure Initialise;

   -- Apply one received protocol message
   procedure Handle_Message (The_Type : Msg_Type_T;
                             Payload  : Stream_Element_Array);

   -- Advance time dependent behaviour (buttons, acknowledgements) by
   -- Dt_Ms milliseconds and process pending button activations
   procedure Tick (Dt_Ms : Natural);

   -- Draw the complete screen for the current state
   procedure Render;

   -- Write queued outbound messages (driver actions, sounds) to the
   -- stream and clear the queue
   procedure Flush_Outbox
     (Stream : not null access Ada.Streams.Root_Stream_Type'Class);

   -- Copy the queued outbound messages to Buffer and clear the queue;
   -- Last is Buffer'First - 1 when nothing is pending. Buffer should
   -- hold at least Outbox_Size bytes, the rest is dropped.
   -- With_Sounds = False leaves the pending messages for the UI
   -- (the sounds in DMI_Sounds, MSG_SETTINGS) where they are instead
   -- of queueing them: for a caller that only wants to look at the
   -- driver's actions.
   Outbox_Size : constant := 1024;
   procedure Take_Outbox (Buffer      : out Stream_Element_Array;
                          Last        : out Stream_Element_Offset;
                          With_Sounds : Boolean := True);

   -- Containment of DMI internal failures. The host calls Enter_Failure
   -- when any of the operations above failed (exception handler in a
   -- full runtime, last chance handler or trap handler otherwise). From
   -- then on and until Initialise, messages and time are ignored and
   -- Render shows nothing but the system failure symbol on a blank screen
   -- (8.2.3.1.2, 8.2.3.1.2.1): a picture that may be wrong is worse than
   -- none. The failure picture uses no state and no text. decision: a
   -- sounding S2 is stopped and no other sound goes out (the text is
   -- silent on a sound playing when the DMI fails; 14.3.3.2 ties S2 to
   -- the Warning status, which a failed DMI no longer knows).
   procedure Enter_Failure;
   function Failed return Boolean;

   -- True while the EVC is considered failed because the speed it shows is
   -- General_Parameters.EVC_Link_Timeout_Ms old: no speed state taken for
   -- that time of the DMI's ticks, whatever else the on-board sent; the
   -- time is counted from Initialise too, so that a DMI that never heard
   -- the on-board (one started before it, or with a board in a failure
   -- state) shows the failure picture at the bound (decision of the user
   -- of 2026-12-12; until then the Stand By picture of Initialise). Mode
   -- SF is shown, the messages of the on-board are dropped until a speed
   -- state comes; it ends the loss and the DMI asks for the whole picture
   -- (Request_Picture). decision of the user of 2026-12-10: the DMI
   -- supervises the age of the speed itself, in every mode; of
   -- 2026-12-11: one clock source, the on-board's, the DMI measures only
   -- the time since the last message (a speed state taken is of age 0;
   -- a stream that arrives regularly but late is not seen).
   function EVC_Link_Lost return Boolean;

   -- The DMI shows the dark screen of a cab that is not active
   -- (DMI_Protocol.MSG_DARK_SCREEN), until a message of the picture, or
   -- until EVC_Link_Timeout_Ms without a dark screen (the failure picture)
   function Dark_Screen return Boolean;

   -- The on-board is asked for the whole picture (MSG_DMI_HELLO): what it
   -- sends once is sent again. The hosts call it when frames of the
   -- on-board were lost or the on-board started again; at most one
   -- request goes out per General_Parameters.Picture_Request_Interval_Ms,
   -- one asked for within it goes out when it has passed (Tick)
   procedure Request_Picture;

   -- Queue an outbound message; used by input handling and sound logic
   procedure Queue_Message (The_Type : Msg_Type_T;
                            Payload  : Stream_Element_Array);

end DMI_Core;
