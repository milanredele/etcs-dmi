--  ETCS on-board (EVC)
--  The End Of Loop Marker information (see the spec).

with EVC_Location;

package body EVC_Loop
  with SPARK_Mode => On,
       Refined_State => (State => (Has, Cur, Entered))
is

   use type EVC_Modes.Mode_T;
   use type EVC_Position.Status_T;

   Has     : Boolean := False;
   Cur     : EOLM_T := (others => <>);
   Entered : Boolean := False;

   function Stored return Boolean is (Has)
     with Refined_Global => Has;

   function Current return EOLM_T is (Cur)
     with Refined_Global => Cur;

   function In_Area return Boolean is (Has and then Entered)
     with Refined_Global => (Has, Entered);

   procedure Clear
     with Refined_Global => (Output => (Has, Cur, Entered))
   is
   begin
      Has := False;
      Cur := (others => <>);
      Entered := False;
   end Clear;

   procedure Take_EOLM (E : EOLM_T)
     with Refined_Global => (Output => (Has, Cur, Entered))
   is
   begin
      Has := True;
      Cur := E;
      Entered := False;
   end Take_EOLM;

   procedure Evaluate (Mode : EVC_Modes.Mode_T)
     with Refined_Global => (In_Out => (Has, Cur, Entered),
                             Input  => (EVC_Origins.State,
                                        EVC_Position.State,
                                        EVC_Odometry.State,
                                        EVC_Config.State))
   is
      T    : constant Origin_Table_T := Origin_Table;
      Solr : constant EVC_Location.Anchor_T := EVC_Position.SOLR;
      S    : constant Sense_T := EVC_Position.Orientation;
      Off  : constant Dist_T := EVC_Config.Loop_To_Front (S);
      SA   : constant Sense_T := Cur.Sense;
      --  the min and max safe loop antenna positions in the frame, the
      --  one less and the one more advanced along the area
      Min_A, Max_A, Low, High, Start_X, End_X : Dist_T;
   begin
      if not Has then
         return;
      end if;
      if Mode in EVC_Modes.M_PS | EVC_Modes.M_SH
        or else Cur.Start_At.Origin = 0
        or else not T (Cur.Start_At.Origin).Used
      then
         Clear;
         return;
      end if;
      if EVC_Position.Status /= EVC_Position.Valid or else not Solr.Valid
      then
         return;
      end if;
      Min_A := Advance (Advance (Solr.X, S, EVC_Position.SOLR_Min_Safe_Front),
                        Opposite (S), Off);
      Max_A := Advance (Advance (Solr.X, S, EVC_Position.SOLR_Max_Safe_Front),
                        Opposite (S), Off);
      if Along (SA, Min_A) <= Along (SA, Max_A) then
         Low := Min_A;
         High := Max_A;
      else
         Low := Max_A;
         High := Min_A;
      end if;
      Start_X := Frame (T, Cur.Start_At, EVC_Location.Max_Item);
      End_X := Frame (T, Cur.End_At, EVC_Location.Min_Item);
      if not Entered and then Along (SA, Low) > Along (SA, Start_X) then
         Entered := True;
      end if;
      if Entered
        and then (Along (SA, Low) > Along (SA, End_X)
                  or else Along (SA, High) < Along (SA, Start_X))
      then
         Clear;
      end if;
   end Evaluate;

   procedure Mark (Marks : in out Origin_Marks_T)
     with Refined_Global => (Has, Cur)
   is
   begin
      if Has then
         Mark (Cur.Start_At, Marks);
      end if;
   end Mark;

end EVC_Loop;
