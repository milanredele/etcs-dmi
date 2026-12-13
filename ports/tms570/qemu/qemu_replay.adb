--  The replay of a record of the SUBSET-076 runner (S076_RECORD,
--  test/src/s076_bench.adb: the tunnel's records and four kinds of the
--  runner's own) into the on-board compiled for the target, under QEMU's
--  Cortex-R5F (ports/tms570/qemu_replay.sh): every call of EVC_Core and
--  of EVC_Config's test data in the order of the record, read from
--  record.bin on the PC's side; the outputs of each taking written to
--  outputs.bin in the format of the runner's ".out" file (the taking's
--  record, then the bytes of Take_Outputs), so that the host compares
--  them byte for byte. Then one line: the records, the cycles, the
--  core's cycle counter around EVC_Core.Tick alone (worst, the cycle of
--  the worst, mean; under the emulator instructions, not the board's
--  time) and the main stack's high-water mark in the cycles (from the
--  first Tick on) and before them (the power-up and the configuration).
--  With a file retained.on beside record.bin, the kept image is also
--  taken after every Tick (EVC_Core.Take_Retained, as a host writing it
--  every cycle; ports/tms570/estimate counts its instructions); the
--  outputs and the line are the same either way.

with Interfaces;    use Interfaces;
with EVC_Bytes;     use EVC_Bytes;
with EVC_Config;
with EVC_Core;
with EVC_Ports;
with EVC_Retained;
with Mem_C;
pragma Unreferenced (Mem_C);  --  linked in place of the runtime's
with Qemu_Host;

procedure Qemu_Replay is
   package Host renames Qemu_Host;

   K_Initialise    : constant := 16#10#;
   K_Configure     : constant := 16#11#;
   K_Set_UTC       : constant := 16#12#;
   K_Enter_Failure : constant := 16#13#;
   K_Tick          : constant := 16#14#;
   K_Power_Up      : constant := 16#16#;
   K_Taken         : constant := 16#17#;
   K_Test_Data     : constant := 16#18#;
   K_Report        : constant := 16#19#;
   Test_Data_Length : constant := 13;
   Last_Port : constant Natural :=
     EVC_Ports.Port_T'Pos (EVC_Ports.Port_T'Last);

   Header   : Byte_Array (1 .. 3);
   Got      : Natural;
   Kind     : Natural;
   Length   : Natural;
   Last     : Natural;
   OK       : Boolean;
   Counting : Boolean;
   Retain   : Boolean;
   Copy     : EVC_Retained.Copy_T;
   T0, Dt   : Unsigned_32 := 0;
   Worst    : Unsigned_32 := 0;
   Worst_At : Natural := 0;
   Total    : Unsigned_64 := 0;
   Ticks    : Natural := 0;
   Records  : Natural := 0;
   Dropped  : Natural := 0;
   Before   : Natural := 0;
   Refilled : Boolean := False;

   --  the test data of the bench's power-up (EVC_Config's setters for
   --  the tests of the hosts): sessions u8, engine u32, systems u8,
   --  network type u8, NID_MN u32, voltages u16
   procedure Test_Data (P : Byte_Array) is
      Sessions : constant Natural := Natural (P (P'First));
      Engine   : constant Unsigned_32 := Get_U32 (P, P'First + 1);
      Systems  : constant Natural := Natural (P (P'First + 5));
      Net      : constant Natural := Natural (P (P'First + 6));
      MN       : constant Unsigned_32 := Get_U32 (P, P'First + 7);
      Volts    : constant Natural := Natural (Get_U16 (P, P'First + 11));
   begin
      if Sessions in EVC_Config.Radio_Sessions_T
        and then Engine <= 2**24 - 1 and then MN <= 2**24 - 1
        and then Systems <= EVC_Config.Radio_Systems_T'Pos
                              (EVC_Config.Radio_Systems_T'Last)
        and then Net <= EVC_Config.Network_Type_T'Pos
                          (EVC_Config.Network_Type_T'Last)
      then
         EVC_Config.Set_Radio_For_Test
           ((Sessions     => Sessions,
             Engine_Id    => Natural (Engine),
             Systems      => EVC_Config.Radio_Systems_T'Val (Systems),
             Default_Type => EVC_Config.Network_Type_T'Val (Net),
             Default_MN   => Natural (MN),
             Phones       => <>));
         EVC_Config.Set_Voltages_For_Test (Volts);
      else
         Dropped := Dropped + 1;
      end if;
   end Test_Data;

   --  the taking's record, then every Take_Outputs until none is pending
   procedure Take (P : Byte_Array) is
   begin
      Host.Write_At (Header'Address, Header'Length);
      Host.Write_At (P'Address, P'Length);
      loop
         EVC_Core.Take_Outputs (Host.Outputs, Last);
         exit when Last < Host.Outputs'First;
         Host.Write_At (Host.Outputs'Address, Last);
      end loop;
   end Take;

   procedure Tick (P : Byte_Array) is
   begin
      if not Refilled then
         Before := Host.Stack_Used;
         Host.Refill_Stack;
         Refilled := True;
      end if;
      Ticks := Ticks + 1;
      if Counting then
         T0 := Host.Cycles;
      end if;
      EVC_Core.Tick (Natural (Get_U32 (P, P'First)));
      if Counting then
         Dt := Host.Cycles - T0;
         if Dt > Worst then
            Worst := Dt;
            Worst_At := Ticks;
         end if;
         Total := Total + Unsigned_64 (Dt);
      end if;
      if Retain then
         EVC_Core.Take_Retained (Host.Image, Copy);
      end if;
   end Tick;

begin
   Host.Open_Input ("retained.on", Retain);
   Host.Open_Input ("record.bin", OK);
   if not OK then
      Host.Put_Line ("qemu_replay: record.bin not opened");
      Host.Finish (2);
   end if;
   Host.Create ("outputs.bin", OK);
   if not OK then
      Host.Put_Line ("qemu_replay: outputs.bin not created");
      Host.Finish (2);
   end if;
   Counting := Host.Start_Cycles;
   loop
      Host.Read_At (Header'Address, Header'Length, Got);
      exit when Got < Header'Length;
      Kind := Natural (Header (1));
      Length := Natural (Header (2)) + 256 * Natural (Header (3));
      if Length > Host.Payload'Length then
         Host.Put_Line ("qemu_replay: a record longer than the buffer");
         Host.Finish (2);
      end if;
      Host.Read_At (Host.Payload'Address, Length, Got);
      if Got < Length then
         Host.Put_Line ("qemu_replay: the record ends inside a record");
         Host.Finish (2);
      end if;
      Records := Records + 1;
      declare
         P : Byte_Array renames Host.Payload (1 .. Length);
      begin
         if Kind <= Last_Port then
            EVC_Core.Handle_Input (EVC_Ports.Port_T'Val (Kind), P);
         elsif Kind = K_Initialise then
            EVC_Core.Initialise;
         elsif Kind = K_Power_Up then
            EVC_Core.Power_Up;
         elsif Kind = K_Configure then
            EVC_Core.Configure (P);
         elsif Kind = K_Set_UTC and then Length = 4 then
            EVC_Core.Set_UTC (Get_U32 (P, 1));
         elsif Kind = K_Enter_Failure then
            EVC_Core.Enter_Failure;
         elsif Kind = K_Tick and then Length = 4 then
            Tick (P);
         elsif Kind = K_Taken and then Length = 4 then
            Take (P);
         elsif Kind = K_Test_Data and then Length = Test_Data_Length then
            Test_Data (P);
         elsif Kind = K_Report then
            EVC_Config.Report_Taken;
         else
            Dropped := Dropped + 1;
         end if;
      end;
   end loop;
   Host.Put_Line
     ("qemu_replay:" & Natural'Image (Records) & " records,"
      & Natural'Image (Ticks) & " cycles,"
      & Natural'Image (Dropped) & " dropped; main stack"
      & Natural'Image (Host.Stack_Used) & " B in the cycles,"
      & Natural'Image (Before) & " B before them");
   if Counting then
      Host.Put_Line
        ("qemu_replay: counter per Tick: worst"
         & Unsigned_32'Image (Worst) & " at cycle"
         & Natural'Image (Worst_At) & ", mean"
         & Unsigned_64'Image (Total / Unsigned_64 (Natural'Max (Ticks, 1))));
   else
      Host.Put_Line ("qemu_replay: no cycle counter");
   end if;
   Host.Finish (if Dropped = 0 then 0 else 4);
end Qemu_Replay;
