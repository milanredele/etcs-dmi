--  ETCS on-board, the board's executive
--  The cycle of the on-board on its board: implementation.

with EVC_Config;
with EVC_Core;
with EVC_Outbox;

package body Board_Executive
  with SPARK_Mode => On
is

   use type Interfaces.Unsigned_32;
   use type EVC_Config.Status_T;

   subtype U32 is Interfaces.Unsigned_32;

   Current : State_T := Not_Started;

   --  The buffers have no initial value: written before they are read,
   --  they stay out of the image of initialised data
   Image   : EVC_Bytes.Byte_Array (1 .. EVC_Config.Max_Image_Length);
   Input   : EVC_Bytes.Byte_Array (1 .. EVC_Ports.Largest_Payload);
   Outputs : EVC_Bytes.Byte_Array (1 .. EVC_Outbox.Take_Room);

   Last_Tick      : U32 := 0;
   Cycle_Count    : Natural := 0;
   Overrun_Count  : Natural := 0;
   In_Row         : Natural := 0;
   Longest        : U32 := 0;
   Accepted_Check : U32 := 0;

   --  A count, saturating
   procedure Count (N : in out Natural) is
   begin
      if N < Natural'Last then
         N := N + 1;
      end if;
   end Count;

   --  X1: the image, EVC_Core's configuration and power-up
   procedure Start is
      Length   : Natural;
      Restored : Boolean;
   begin
      Current := Not_Started;
      Last_Tick := 0;
      Cycle_Count := 0;
      Overrun_Count := 0;
      In_Row := 0;
      Longest := 0;
      Accepted_Check := 0;
      Start_Watchdog;
      --  the on-board in its power-up state whatever ran before (on the
      --  bench and in the host's test, a power-up of a program that
      --  stayed loaded): an image is accepted in No Power only
      --  (EVC_Core.Configure)
      EVC_Core.Initialise;
      Read_Image (Image, Length);
      if Length = 0 then
         Current := No_Image;
      elsif Length > Image'Length then
         Current := Image_Refused;
      else
         EVC_Core.Configure (Image (1 .. Length));
         if EVC_Config.Last_Status = EVC_Config.Accepted then
            --  the image without its own CRC field (its last four
            --  bytes): with it, the CRC-32 is the same for every image
            Accepted_Check :=
              EVC_Config.CRC_32
                (Image (1 .. Length - Natural'Min (4, Length)));
            Restore_Kept (Restored);
            if Restored then
               EVC_Core.Power_Up (Start_Kind);
            elsif EVC_Retained."=" (Start_Kind, EVC_Retained.Reset_With_Power)
            then
               --  the store damaged: System Failure until the power is cut
               EVC_Core.Power_Up_Damaged;
            else
               EVC_Core.Initialise;
            end if;
            Current := Running;
         else
            Current := Image_Refused;
         end if;
      end if;
      Start_Timer (Period_Ms);
      Last_Tick := Clock_Ms;
   end Start;

   procedure Take_Inputs is
      Port : EVC_Ports.Port_T;
      Last : Natural;
      Got  : Boolean;
   begin
      loop
         Next_Input (Port, Input, Last, Got);
         exit when not Got;
         if Current = Running and then Last <= Input'Last then
            EVC_Core.Handle_Input (Port, Input (Input'First .. Last));
         end if;
      end loop;
   end Take_Inputs;

   --  X2: Tick with the time elapsed, the outputs of one take sent
   procedure Run_On_Board (Began : U32) is
      Dt   : constant U32 := Began - Last_Tick;
      Last : Natural;
   begin
      Last_Tick := Began;
      EVC_Core.Tick (Natural (U32'Min (Dt, U32 (Natural'Last))));
      EVC_Core.Take_Outputs (Outputs, Last);
      if Last >= Outputs'First then
         Send (Outputs (Outputs'First .. Last));
      end if;
   end Run_On_Board;

   procedure Step is
      Began : U32;
   begin
      if Current = Not_Started or else not Flag_Set then
         return;
      end if;
      Clear_Flag;
      Began := Clock_Ms;
      Take_Inputs;
      if Current /= Running then
         --  X4: the inputs dropped, nothing else until the reset
         return;
      end if;
      Run_On_Board (Began);

      --  X3: the cycle completed
      Count (Cycle_Count);
      Longest := U32'Max (Longest, Clock_Ms - Began);
      if Flag_Set then
         Count (Overrun_Count);
         Count (In_Row);
         if In_Row > Max_Overruns then
            Current := Overrun;
         end if;
      else
         In_Row := 0;
      end if;
      if Current = Running then
         Serve_Watchdog;
      end if;
   end Step;

   function State return State_T is (Current);

   function Failed return Boolean is
     (Current in No_Image | Image_Refused | Overrun or else EVC_Core.Failed);

   function Cycles return Natural is (Cycle_Count);

   function Overruns return Natural is (Overrun_Count);

   function Overruns_In_Row return Natural is (In_Row);

   function Longest_Cycle_Ms return Interfaces.Unsigned_32 is (Longest);

   function Image_Check return Interfaces.Unsigned_32 is (Accepted_Check);

end Board_Executive;
