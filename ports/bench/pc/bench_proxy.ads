--  ETCS on-board on the bench, the PC's side
--  The proxy of the on-board: a package EVC_Core with the entries the
--  environment of the bench (Sim_Onboard_Env) and its hosts call, each
--  turned into a record of the tunnel (Bench_Tunnel) on the pipe of
--  Bench_PC_Link, the on-board itself being on the other side
--  (Bench_Board). Taken in place of evc/evc_core.ads by the project
--  ports/bench/bench_pc.gpr (a Naming override): the environment's
--  sources are unchanged.
--
--  The turn: the records of the calls are queued in their order; Tick
--  sends them with its own record and waits for the board's answer, the
--  outputs of the cycle (kept for Take_Outputs) and the status (kept for
--  Failed, Time_Ms, Configuration). A query after Initialise, Configure
--  or Enter_Failure takes a turn of its own (Sync).
--
--  Two checks of every turn against the status: the output records
--  received are those the board sent (their check, every record of
--  every port), and the configuration is the image the board runs on:
--  the proxy loads its copy of the image of the last Configure only
--  when the status names that image, and counts a status naming one it
--  does not hold.

with Bench_Tunnel;
with EVC_Bytes;
with EVC_Config;
with EVC_Ports;
with Interfaces;

package EVC_Core is

   type Time_Ms_T is mod 2**64;  -- on-board time, ms since Initialise

   procedure Initialise;
   procedure Configure (Bytes : EVC_Bytes.Byte_Array);
   procedure Set_UTC (Seconds : Interfaces.Unsigned_32);
   procedure Handle_Input (Port    : EVC_Ports.Port_T;
                           Payload : EVC_Bytes.Byte_Array);
   procedure Tick (Dt_Ms : Natural);
   procedure Take_Outputs (Buffer : out EVC_Bytes.Byte_Array;
                           Last   : out Natural)
     with Pre => Buffer'First >= 1;
   procedure Enter_Failure;
   function Failed return Boolean;
   function Time_Ms return Time_Ms_T;
   function Configuration return EVC_Config.Config_T;

   --  The tunnel's counts: turns, and per turn the records and bytes
   --  (headers included) each way, their sums and maxima; the records
   --  dropped by the proxy's reader and by the board; the link lost
   type Counts_T is record
      Turns                  : Natural := 0;
      Records_Out, Bytes_Out : Natural := 0;  -- PC to board
      Records_In, Bytes_In   : Natural := 0;  -- board to PC
      Max_Records_Out, Max_Bytes_Out : Natural := 0;
      Max_Records_In, Max_Bytes_In   : Natural := 0;
      Dropped, Board_Dropped : Natural := 0;
      Lost                   : Boolean := False;
      --  turns whose output records differ from the board's check, the
      --  first of them; turns naming an image the proxy does not hold
      Outputs_Mismatch       : Natural := 0;
      First_Mismatch         : Natural := 0;
      Image_Mismatch         : Natural := 0;
   end record;

   function Counts return Counts_T;
   procedure Reset_Counts;

   --  The board's last status (a turn of its own when it is not known)
   function Board_Status return Bench_Tunnel.Status_Record_T;

   --  A record of any kind and payload, unchecked (for the tests of the
   --  board's reader)
   procedure Send_Raw (Kind : Bench_Tunnel.Kind_T;
                       Payload : EVC_Bytes.Byte_Array);

   --  A test switch: the next record of that kind is lost on the pipe
   --  (for the tests' negative controls)
   procedure Lose_Next (Kind : Bench_Tunnel.Kind_T);

end EVC_Core;
