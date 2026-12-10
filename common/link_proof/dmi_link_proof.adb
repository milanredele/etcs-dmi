--  ETCS DMI
--  The instances the proof of the link proves: the handlers.

package body DMI_Link_Proof
  with SPARK_Mode
is

   procedure Handle (Frame : Stream_Element_Array; Sent_Ms : Unsigned_32) is
   begin
      if Frame'Length > 0 and then Frames < Natural'Last then
         Frames := Frames + 1;
      end if;
      Last_Time := Unsigned_32'Max (Last_Time, Sent_Ms);
   end Handle;

   procedure Missed (Lost : Positive) is
   begin
      if Gaps <= Natural'Last - Lost then
         Gaps := Gaps + Lost;
      end if;
   end Missed;

   procedure Restarted is
   begin
      if Restarts < Natural'Last then
         Restarts := Restarts + 1;
      end if;
   end Restarted;

end DMI_Link_Proof;
