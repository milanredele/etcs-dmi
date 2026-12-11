--  ETCS on-board on the bench, host test
--  The scenario of the bench's golden (EVC_Test_Bench.Scenario_Bench_
--  Onboard: the start of mission in level 1 on the DMI's frames, the
--  automatic driver, a cycle of 100 ms) driven on Sim_Onboard_Env alone,
--  so that it runs the same against the on-board in the process
--  (evc_tunnel_board --direct) and against the proxy of EVC_Core
--  (evc_tunnel_test). Each cycle gives the digest of what the
--  environment saw of the on-board in it: the DMI frames, the juridical
--  records, the train interface's commands, the bench's state.

with Ada.Streams;

package Evc_Tunnel_Scenario is

   --  The cycles of the golden bench_onboard, then the mission to its
   --  stop in front of the EOA
   Golden_Cycles : constant := 600;
   Max_Cycles    : constant := 6_600;

   subtype Digest_T is String (1 .. 64);

   --  Radio: the start of mission in level 2 the environment scripts
   --  itself (Sim_Onboard_Env.Set_Radio), the RBC on the RTM port; not
   --  the golden's
   --  Hello: the DMI's request for the picture before the first cycle.
   --  With a script (Script_Add since the last Clear_Script) the
   --  driver's frames are the script's, not the scenario's own
   procedure Start (Radio : Boolean := False; Hello : Boolean := False);

   --  A frame for the on-board's DMI port after cycle Cycle (0: before
   --  the first), in the order added
   procedure Script_Add (Cycle : Natural; Frame : Ada.Streams.Stream_Element_Array);
   procedure Clear_Script;

   --  Cycle K (from 1) and its digest
   procedure Cycle (K : Positive; Observed : out Digest_T);

   --  Of the last cycle: the digest of its DMI frames, that of its
   --  juridical records, and that of the rest (the train interface's
   --  commands and track conditions, the bench's state, the failure)
   function DMI_Part return Digest_T;
   function JRU_Part return Digest_T;
   function Rest_Part return Digest_T;

   --  The train stopped under the release speed monitoring, after the
   --  golden's cycles
   function Stopped return Boolean;

   --  The digest of the DMI frames of the golden's cycles (that of
   --  test/golden/evc/bench_onboard.sha256 when the on-board is right)
   function DMI_Digest return Digest_T;

   --  The messages of the on-board the RBC took (Sim_RBC.Taken)
   function RTM_Taken return Natural;

end Evc_Tunnel_Scenario;
