--  ETCS DMI
--  The instances of DMI_Link_End that the proof of the link proves
--  (etcs_link.gpr, run by evc/prove.sh): a generic is proved per
--  instance, so the capacities the hosts use are instantiated here, the
--  handlers counting what they are given. The on-board's hosts take
--  protocol frames of 4096 bytes at most (ports/hosted/evc.adb, the
--  bench's on-board), the DMI's host 65536 (ports/hosted/dmi.adb).

with Ada.Streams; use Ada.Streams;
with DMI_Link_End;
with DMI_Link_Frame;
with Interfaces;  use Interfaces;

package DMI_Link_Proof
  with SPARK_Mode
is

   --  What the handlers were given (saturating)
   Frames    : Natural := 0;
   Gaps      : Natural := 0;
   Restarts  : Natural := 0;
   Last_Time : Unsigned_64 := 0;

   procedure Handle (Frame : Stream_Element_Array; Sent_Ms : Unsigned_64)
   with Global => (In_Out => (Frames, Last_Time));

   procedure Missed (Lost : Positive)
   with Global => (In_Out => Gaps);

   procedure Restarted
   with Global => (In_Out => Restarts);

   package Onboard_End is new DMI_Link_End
     (DMI => 1, Role => DMI_Link_Frame.Source, Capacity => 4096,
      Handle => Handle, Missed => Missed, Restarted => Restarted);

   package DMI_End is new DMI_Link_End
     (DMI => 1, Role => DMI_Link_Frame.Follower, Capacity => 65_536,
      Handle => Handle, Missed => Missed, Restarted => Restarted);

end DMI_Link_Proof;
