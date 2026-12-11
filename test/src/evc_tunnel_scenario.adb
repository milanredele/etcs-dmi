--  ETCS on-board on the bench, host test
--  The scenario of the bench's golden: implementation.

with Ada.Streams;  use Ada.Streams;
with EVC_Bytes;
with EVC_Config;
with EVC_Core;
with GNAT.SHA256;
with Sim_JRU;
with Sim_Onboard_Env;
with Sim_RBC;
with Sim_Vehicle;
with Interfaces;   use Interfaces;

package body Evc_Tunnel_Scenario is

   package Env renames Sim_Onboard_Env;

   Frames : Stream_Element_Array (1 .. 16_384);
   Golden : GNAT.SHA256.Context := GNAT.SHA256.Initial_Context;
   Final  : Digest_T := (others => '0');
   JRU_Seen   : Natural := 0;
   RSM_Seen   : Boolean := False;
   Is_Stopped : Boolean := False;
   In_Level_2 : Boolean := False;
   Last_DMI, Last_JRU, Last_Rest : Digest_T := (others => '0');

   Max_Script : constant := 512;
   type Script_Entry_T is record
      Cycle  : Natural := 0;
      Length : Stream_Element_Offset := 0;
      Data   : Stream_Element_Array (1 .. 1_024) := (others => 0);
   end record;
   Script   : array (1 .. Max_Script) of Script_Entry_T;
   Script_N : Natural := 0;

   procedure Script_Add (Cycle : Natural; Frame : Stream_Element_Array) is
   begin
      if Script_N < Max_Script and then Frame'Length <= 1_024 then
         Script_N := Script_N + 1;
         Script (Script_N).Cycle := Cycle;
         Script (Script_N).Length := Frame'Length;
         Script (Script_N).Data (1 .. Frame'Length) := Frame;
      end if;
   end Script_Add;

   procedure Clear_Script is
   begin
      Script_N := 0;
   end Clear_Script;

   --  The script's frames after cycle K
   procedure Play (K : Natural) is
   begin
      for I in 1 .. Script_N loop
         if Script (I).Cycle = K then
            Env.Receive (Script (I).Data (1 .. Script (I).Length));
         end if;
      end loop;
   end Play;

   function DMI_Part return Digest_T is (Last_DMI);
   function JRU_Part return Digest_T is (Last_JRU);
   function Rest_Part return Digest_T is (Last_Rest);

   procedure Start (Radio : Boolean := False; Hello : Boolean := False) is
   begin
      --  the golden's configuration (EVC_Config.Default, as the hosts
      --  run without one) given as its image, as the board needs one
      EVC_Core.Configure
        (EVC_Bytes.Byte_Array (EVC_Config.Encode (EVC_Config.Default)));
      Env.Reset;
      Env.Set_Radio (Radio);
      In_Level_2 := Radio;
      Env.Set_Desk (0, Auto => True);
      Golden := GNAT.SHA256.Initial_Context;
      Final := (others => '0');
      JRU_Seen := 0;
      RSM_Seen := False;
      Is_Stopped := False;
      if Hello then
         Env.Receive ((1 => 16#43#, 2 .. 5 => 0));
      end if;
      Play (0);
   end Start;

   procedure Cycle (K : Positive; Observed : out Digest_T) is
      Ctx   : GNAT.SHA256.Context := GNAT.SHA256.Initial_Context;
      --  the same without the DMI frames
      Rest  : GNAT.SHA256.Context;
      JRU   : GNAT.SHA256.Context := GNAT.SHA256.Initial_Context;
      In_JRU : Boolean := True;
      Last  : Stream_Element_Offset;
      State : Stream_Element_Array (1 .. 64);

      procedure Add (N : Unsigned_64; Bytes : Positive) is
         S : Stream_Element_Array (1 .. Stream_Element_Offset (Bytes));
      begin
         for I in S'Range loop
            S (I) := Stream_Element
              (Shift_Right (N, 8 * Natural (I - 1)) and 16#FF#);
         end loop;
         GNAT.SHA256.Update (Ctx, S);
         if In_JRU then
            GNAT.SHA256.Update (JRU, S);
         else
            GNAT.SHA256.Update (Rest, S);
         end if;
      end Add;
   begin
      Env.Step (100);
      Env.Take_DMI (Frames, Last);
      if K <= Golden_Cycles then
         GNAT.SHA256.Update (Golden, Frames (Frames'First .. Last));
         if K = Golden_Cycles then
            Final := GNAT.SHA256.Digest (Golden);
         end if;
      end if;
      GNAT.SHA256.Update (Ctx, Frames (Frames'First .. Last));
      Last_DMI := GNAT.SHA256.Digest (Frames (Frames'First .. Last));
      Rest := GNAT.SHA256.Initial_Context;
      --  the juridical records of the cycle, oldest first
      for Age in reverse
        0 .. Natural'Min (Sim_JRU.Count - JRU_Seen, Sim_JRU.Available) - 1
      loop
         declare
            R : constant Sim_JRU.Record_T := Sim_JRU.Get (Age);
         begin
            Add (Unsigned_64 (R.Event), 1);
            Add (Unsigned_64 (R.B2), 1);
            Add (Unsigned_64 (R.B3), 1);
            Add (Unsigned_64 (R.B4), 1);
            Add (Unsigned_64 (R.NID), 1);
            Add (R.Time_Ms, 8);
         end;
      end loop;
      JRU_Seen := Sim_JRU.Count;
      Add (Unsigned_64 (Sim_JRU.Malformed), 4);
      Last_JRU := GNAT.SHA256.Digest (JRU);
      In_JRU := False;
      --  the train interface's commands and track conditions
      Add (Unsigned_64 (Sim_Vehicle.Commands), 1);
      Add (Unsigned_64 (Sim_Vehicle.Reasons), 2);
      Add (Unsigned_64 (Env.TC_Length), 2);
      declare
         TC : constant Sim_Vehicle.TIU_TC_Array := Env.TC_Payload;
      begin
         for I in TC'Range loop
            Add (Unsigned_64 (TC (I)), 1);
         end loop;
      end;
      --  the bench's state and the failure
      Env.Sim_State_Payload (State, Last);
      GNAT.SHA256.Update (Ctx, State (State'First .. Last));
      GNAT.SHA256.Update (Rest, State (State'First .. Last));
      Add (Boolean'Pos (Env.Failed), 1);
      Observed := GNAT.SHA256.Digest (Ctx);
      Last_Rest := GNAT.SHA256.Digest (Rest);

      --  the driver: the brake release, the start of mission
      if Env.V_Perm_KMH > 0 and then Env.Monitoring = 2 then
         RSM_Seen := True;
      end if;
      if Script_N > 0 then
         Play (K);
      else
         if Env.Ack_Requested then
            Env.Receive (Env.Brake_Release_Ack);
         end if;
         if not In_Level_2 and then K <= Env.SoM_Steps then
            Env.Receive (Env.SoM_Frame (K));
         end if;
      end if;
      Is_Stopped := K > Golden_Cycles and then RSM_Seen
                    and then Env.Speed_KMH = 0;
   end Cycle;

   function Stopped return Boolean is (Is_Stopped);

   function DMI_Digest return Digest_T is (Final);

   function RTM_Taken return Natural is (Sim_RBC.Taken);

end Evc_Tunnel_Scenario;
