--  The bench's scenario of the golden test/golden/evc/bench_onboard.sha256
--  (EVC_Test_Bench.Scenario_Bench_Onboard, its first 600 cycles) run by
--  the on-board compiled for the target, under QEMU's Cortex-R5F
--  (ports/tms570/qemu.sh): the on-board in the bench's environment of
--  sim/ (Sim_Onboard_Env), the automatic driver, the driver's start of
--  mission a step a cycle, after the check of the target's memcpy and
--  memset (Mem_Check). The DMI frames of every cycle go to the file
--  frames.bin on the PC's side as one record (the cycle, u16, and the
--  length, u32, both big endian, then the bytes): qemu.sh hashes the
--  bytes and compares them with the golden. Then one line: the train,
--  the main stack's high-water mark and, where the core has a cycle
--  counter, the counts of a cycle's Step (the environment's and the
--  on-board's work together; under the emulator, not the board's time).

with Ada.Streams;   use Ada.Streams;
with Interfaces;    use Interfaces;
with Mem_Check;
with Qemu_Host;
with Sim_Onboard_Env;

procedure Qemu_Bench is
   package Env renames Sim_Onboard_Env;
   package Host renames Qemu_Host;

   Bench_Cycles : constant := 600;

   Last     : Stream_Element_Offset;
   Length   : Unsigned_32;
   OK       : Boolean;
   Counting : Boolean;
   T0, Dt   : Unsigned_32 := 0;
   Worst    : Unsigned_32 := 0;
   Total    : Unsigned_64 := 0;
   --  the main stack's depth reached by the power-up (Reset)
   Reset_Depth : Natural;

   function Byte (V : Unsigned_32; Shift : Natural) return Stream_Element
   is (Stream_Element (Shift_Right (V, Shift) and 16#FF#));
begin
   if Mem_Check.Errors /= 0 then
      Host.Put_Line ("qemu_bench: memcpy or memset wrong (Mem_Check)");
      Host.Finish (1);
   end if;
   Host.Create ("frames.bin", OK);
   if not OK then
      Host.Put_Line ("qemu_bench: frames.bin not created");
      Host.Finish (2);
   end if;
   Env.Reset;
   Env.Set_Desk (0, Auto => True);
   Reset_Depth := Host.Stack_Used;
   Host.Refill_Stack;
   Counting := Host.Start_Cycles;
   for I in 1 .. Bench_Cycles loop
      if Counting then
         T0 := Host.Cycles;
      end if;
      Env.Step (100);
      if Counting then
         Dt := Host.Cycles - T0;
         Worst := Unsigned_32'Max (Worst, Dt);
         Total := Total + Unsigned_64 (Dt);
      end if;
      Env.Take_DMI (Host.Frames, Last);
      Length := Unsigned_32 (Last - Host.Frames'First + 1);
      Host.Write ((Byte (Unsigned_32 (I), 8), Byte (Unsigned_32 (I), 0),
                   Byte (Length, 24), Byte (Length, 16),
                   Byte (Length, 8), Byte (Length, 0)));
      Host.Write (Host.Frames (Host.Frames'First .. Last));
      if Env.Ack_Requested then
         Env.Receive (Env.Brake_Release_Ack);
      end if;
      if I <= Env.SoM_Steps then
         Env.Receive (Env.SoM_Frame (I));
      end if;
   end loop;
   Host.Put_Line
     ("qemu_bench:" & Integer'Image (Bench_Cycles) & " cycles, the train at"
      & Integer'Image (Env.Position_M) & " m,"
      & Integer'Image (Env.Speed_KMH) & " km/h; main stack"
      & Integer'Image (Host.Stack_Used) & " B in the cycles,"
      & Integer'Image (Reset_Depth) & " B in the power-up");
   if Counting then
      Host.Put_Line
        ("qemu_bench: counter per Step: worst"
         & Unsigned_32'Image (Worst) & ", mean"
         & Unsigned_64'Image (Total / Bench_Cycles));
   else
      Host.Put_Line ("qemu_bench: no cycle counter");
   end if;
   Host.Finish (0);
end Qemu_Bench;
