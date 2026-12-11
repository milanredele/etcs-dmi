--  The host of the DMI's trial program on a bare core under QEMU
--  (ports/dmi/run.sh): what the emulator gives a program without any of
--  the chip's peripherals, through semihosting (a file written on the
--  PC's side, a line on the emulator's standard output, the exit status),
--  and what the start of the architecture (ports/dmi/<arch>/start.S)
--  measures: a counter of the instructions executed and the main stack's
--  high-water mark. Also the runtime's last chance handler: a line and
--  the exit status 3.

with Interfaces;
with System;

package Target_Host is

   --  Create a binary file for writing on the PC's side (the emulator's
   --  current directory); OK when the emulator opened it
   procedure Create (Name : String; OK : out Boolean);

   --  Append Length bytes from Addr to the file of Create
   procedure Write_At (Addr : System.Address; Length : Natural);

   --  A line on the emulator's standard output
   procedure Put_Line (Text : String);

   --  The decimal digits of N
   function Image (N : Interfaces.Unsigned_64) return String;

   --  Close the file and end the emulator with Status as its exit status
   procedure Finish (Status : Natural) with No_Return;

   --  Start the counter of Counter
   procedure Start_Counter;

   --  The counter of the architecture: on RISC-V the instructions retired
   --  (minstret), on the Cortex-M7 the SysTick's ticks of the processor's
   --  clock, which under -icount advances a fixed number of instructions
   --  a tick (Spin calibrates it)
   function Counter return Interfaces.Unsigned_64;

   --  A loop of exactly 2 * Count instructions, for the calibration of
   --  Counter
   procedure Spin (Count : Interfaces.Unsigned_32);

   --  The bytes of the main stack ever written since the start
   function Stack_Used return Natural;

end Target_Host;
