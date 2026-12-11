--  The host of the on-board's program under QEMU's Cortex-R5F
--  (ports/tms570/qemu.sh): what the emulator gives a program without
--  any of the chip's peripherals, through semihosting (a file written on
--  the PC's side, a line on the emulator's standard output, the exit
--  status), and what the start (qemu_start.S) measures: the main stack's
--  high-water mark and the core's cycle counter. Not SPARK: it calls the
--  start's assembly by address. Also the runtime's last chance handler,
--  which on the board writes to the chip's serial line: here a line and
--  the exit status 3.

with Ada.Streams;
with EVC_Bytes;
with EVC_Outbox;
with EVC_Retained;
with Interfaces;
with System;

package Qemu_Host is

   --  The DMI frames of one cycle, taken from the bench's environment: a
   --  library level buffer, so that the main stack measured is the
   --  bench's and the on-board's
   Frames : Ada.Streams.Stream_Element_Array (1 .. 16_384);

   --  The replay's (qemu_replay.adb) record payload and the outputs of
   --  one EVC_Core.Take_Outputs, at library level for the same reason
   Payload : EVC_Bytes.Byte_Array (1 .. 4_096);
   Outputs : EVC_Bytes.Byte_Array (1 .. EVC_Outbox.Capacity + 16);

   --  The kept image the replay takes after every cycle when asked
   --  (EVC_Core.Take_Retained; the cycle estimate's switch), at library
   --  level for the same reason
   Image : EVC_Retained.Image_T;

   --  Create a binary file for writing on the PC's side (the emulator's
   --  current directory); OK when the emulator opened it
   procedure Create (Name : String; OK : out Boolean);

   --  Append Data to the file of Create
   procedure Write (Data : Ada.Streams.Stream_Element_Array);

   --  Append Length bytes from Addr to the file of Create
   procedure Write_At (Addr : System.Address; Length : Natural);

   --  Open a binary file for reading on the PC's side; OK when the
   --  emulator opened it
   procedure Open_Input (Name : String; OK : out Boolean);

   --  Read up to Length bytes of the file of Open_Input to Addr; Got the
   --  bytes read (fewer at its end)
   procedure Read_At (Addr : System.Address; Length : Natural;
                      Got : out Natural);

   --  A line on the emulator's standard output
   procedure Put_Line (Text : String);

   --  Close the file and end the emulator with Status as its exit status
   procedure Finish (Status : Natural) with No_Return;

   --  The bytes of the main stack ever written since the start or the
   --  last Refill_Stack (the depth from the stack's top)
   function Stack_Used return Natural;

   --  Forget the depth reached so far: the stack below the caller's
   --  frame filled with the pattern again
   procedure Refill_Stack;

   --  Start the core's cycle counter; False when the core has none
   function Start_Cycles return Boolean;

   --  The cycle counter (wraps at 2**32)
   function Cycles return Interfaces.Unsigned_32;

end Qemu_Host;
