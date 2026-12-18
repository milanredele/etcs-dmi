--  ETCS on-board (EVC)
--  The movement authority of level 1 and its use on board,
--  implementation.

with EVC_Location; use EVC_Location;

package body EVC_Movement_Authority
  with SPARK_Mode => On,
       Refined_State => (State => (Current, Main_Known, Main_Speed,
                                   Main_Finish, Main_Open, Trip,
                                   Profiles, Mode_In_Use, Kept_Profiles,
                                   Ignore_Profiles, Infill_Known,
                                   Infill_Speed, Infill_Start))
is

   Current     : MA_T;
   Main_Known  : Boolean := False;
   Main_Speed  : Speed_Cms_T := 0;
   Main_Finish : Location_T;
   Main_Open   : Boolean := True;
   Trip        : Boolean := False;
   Profiles    : Mode_Profile_Array;
   --  the M_MAMODE of the mode in use, 3 for another mode
   Mode_In_Use : Natural range 0 .. 3 := 3;
   --  3.12.4.3.1: the profiles an infill MA kept, at the front of
   --  Profiles (0 for any other MA), and c): the infill MA's own profiles
   --  ignored
   Kept_Profiles   : Natural range 0 .. Max_Mode_Profiles := 0;
   Ignore_Profiles : Boolean := False;
   --  3.11.6.2: the V_MAIN of an infill MA and the location reference it
   --  applies from
   Infill_Known : Boolean := False;
   Infill_Speed : Speed_Cms_T := 0;
   Infill_Start : Location_T;

   function MA return MA_T is (Current)
     with Refined_Global => Current;
   function MA_Present return Boolean is (Current.Present)
     with Refined_Global => Current;
   function MA_Sense return Sense_T is (Current.Sense)
     with Refined_Global => Current;
   function V_Main_Known return Boolean is (Main_Known)
     with Refined_Global => Main_Known;
   function Infill_Profiles_Ignored return Boolean is (Ignore_Profiles)
     with Refined_Global => Ignore_Profiles;
   function V_Main_Infill_Known return Boolean is (Infill_Known)
     with Refined_Global => Infill_Known;
   function V_Main_Infill return Speed_Cms_T is (Infill_Speed)
     with Refined_Global => Infill_Speed;
   function V_Main_Infill_Start return Location_T is (Infill_Start)
     with Refined_Global => Infill_Start;
   function V_Main return Speed_Cms_T is (Main_Speed)
     with Refined_Global => Main_Speed;
   function V_Main_Finish return Location_T is (Main_Finish)
     with Refined_Global => Main_Finish;
   function V_Main_Open return Boolean is (Main_Open)
     with Refined_Global => Main_Open;
   function Trip_Ordered return Boolean is (Trip)
     with Refined_Global => Trip;
   function Mode_Profiles return Mode_Profile_Array is (Profiles)
     with Refined_Global => Profiles;
   function Mode_Profile (I : Positive) return Mode_Profile_T is
     (Profiles (I))
     with Refined_Global => Profiles;
   function SH_Profile return Boolean is
     (for some I in Profiles'Range =>
        Profiles (I).Used and then Profiles (I).Mode = 1)
     with Refined_Global => Profiles;

   --  The time since Started (0 when the clock is before it)
   function Elapsed (Now, Started : Unsigned_64) return Unsigned_64 is
     (if Now >= Started then Now - Started else 0);

   --  The value of a running timer became greater than its time-out
   function Over (X : Timer_T; Now : Unsigned_64) return Boolean is
     (X.Given and then X.Running and then not X.Infinite
      and then Elapsed (Now, X.Started) > Unsigned_64 (X.Timeout));

   --  A timer of a packet: given, T seconds, 1023 infinite
   function Timer (Given : Boolean; T : Natural) return Timer_T is
     ((Given    => Given,
       Infinite => T >= 1_023,
       Timeout  => (if T >= 1_023 then 0 else T * 1_000),
       Running  => False,
       Started  => 0))
     with Pre => T <= 1_023;

   procedure Clear is
   begin
      Current := (others => <>);
      Main_Known := False;
      Main_Speed := 0;
      Main_Finish := (others => <>);
      Main_Open := True;
      Trip := False;
      Profiles := (others => No_Mode_Profile);
      Mode_In_Use := 3;
      Kept_Profiles := 0;
      Ignore_Profiles := False;
      Infill_Known := False;
      Infill_Speed := 0;
      Infill_Start := (others => <>);
   end Clear;

   --  A timer running towards a finite time-out reached within Lead_Ms
   function Near (X : Timer_T; Now_Ms, Lead_Ms : Unsigned_64) return Boolean
   is (X.Given and then X.Running and then not X.Infinite
       and then X.Started <= Now_Ms
       and then Unsigned_64 (X.Timeout) <= Unsigned_64'Last - Lead_Ms
       and then Now_Ms - X.Started + Lead_Ms >= Unsigned_64 (X.Timeout));

   function Timer_Expiring (Now_Ms, Lead_Ms : Unsigned_64) return Boolean
   is
   begin
      if not Current.Present or else Current.Withdrawn then
         return False;
      end if;
      if Is_LOA (Current) and then Near (Current.LOA_Timer, Now_Ms, Lead_Ms)
      then
         return True;
      end if;
      --  every section, the End Section too: the timer excluded by
      --  3.8.2.2.1 b) is the End Section timer (T_ENDTIMER, End_Timer),
      --  not the End Section's own Section timer
      for I in 1 .. Current.Count loop
         pragma Loop_Invariant (True);
         if not Current.Sections (I).Stopped
           and then Near (Current.Sections (I).Timer, Now_Ms, Lead_Ms)
         then
            return True;
         end if;
      end loop;
      return False;
   end Timer_Expiring;

   function From_Packet (P : ETCS_Track_Packets.P12.Packet_T;
                         M : Message_T) return MA_T
   is
      Scale : constant Natural := Natural (P.Q_SCALE);
      X     : MA_T;
      Pos   : Dist_T := 0;

      function D (Code : Natural) return Dist_T is
        (Scaled (Code, Scale))
        with Pre => Code <= 32_767 and then Scale <= 2;

      --  One more section of length L, its timer and stop location
      procedure Section (L : Natural; Q : Natural; T : Natural;
                         Stop : Natural)
        with Pre => L <= 32_767 and then Stop <= 32_767
                    and then T <= 1_023 and then Scale <= 2
                    and then X.Count < Max_Sections,
             Post => X.Count = X.Count'Old + 1
      is
         Begin_Pos : constant Dist_T := Pos;
      begin
         Pos := Sum (Pos, D (L));
         X.Count := X.Count + 1;
         X.Sections (X.Count) :=
           (Finish  => At_Offset (M, Pos),
            Timer   => Timer (Q = 1, T),
            Stop    => At_Offset (M, Sum (Begin_Pos, D (Stop))),
            Stopped => False);
      end Section;
   begin
      if Scale > 2 or else M.Origin = 0 then
         return X;
      end if;
      X.Present := True;
      X.Sense := M.Sense;
      X.Msg := M.Msg;
      X.Start := At_Offset (M, 0);
      for I in 1 .. Natural (P.N_ITER) loop
         pragma Loop_Invariant (X.Count = I - 1);
         Section (Natural (P.L_SECTION_List (I).L_SECTION),
                  Natural (P.L_SECTION_List (I).Q_SECTIONTIMER),
                  Natural (P.L_SECTION_List (I).T_SECTIONTIMER),
                  Natural (P.L_SECTION_List (I).D_SECTIONTIMERSTOPLOC));
      end loop;
      --  the End Section (3.8.3.3.1: the only one when N_ITER is 0)
      Section (Natural (P.L_ENDSECTION), Natural (P.Q_SECTIONTIMER),
               Natural (P.T_SECTIONTIMER),
               Natural (P.D_SECTIONTIMERSTOPLOC));
      if P.Q_ENDTIMER = 1 then
         X.End_Timer := Timer (True, Natural (P.T_ENDTIMER));
         X.End_Start :=
           At_Offset (M, Diff (Pos, D (Natural (P.D_ENDTIMERSTARTLOC))));
      end if;
      if P.Q_DANGERPOINT = 1 then
         X.Has_DP := True;
         X.DP := At_Offset (M, Sum (Pos, D (Natural (P.D_DP))));
         X.V_Release_DP := Natural (P.V_RELEASEDP);
      end if;
      if P.Q_OVERLAP = 1 then
         X.Has_OL := True;
         X.OL := At_Offset (M, Sum (Pos, D (Natural (P.D_OL))));
         X.OL_Start :=
           At_Offset (M, Diff (Pos, D (Natural (P.D_STARTOL))));
         X.OL_Timer := Timer (True, Natural (P.T_OL));
         X.V_Release_OL := Natural (P.V_RELEASEOL);
      end if;
      --  3.8.1.1 b): a non zero target speed makes it a LOA, the
      --  validity of the speed limited by T_EMA
      if P.V_EMA > 0 then
         X.Target_Speed := V5_To_Cms (Natural (P.V_EMA));
         X.LOA_Timer := Timer (True, Natural (P.T_EMA));
      end if;
      return X;
   end From_Packet;

   procedure Take_V_Main (P : ETCS_Track_Packets.P12.Packet_T) is
   begin
      if P.V_MAIN = 0 then
         Trip := True;
         Main_Known := False;
      else
         Main_Known := True;
         Main_Speed := V5_To_Cms (Natural (P.V_MAIN));
         Main_Open := True;
      end if;
      --  3.11.6.3: a new value replaces the infill one too
      Infill_Known := False;
   end Take_V_Main;

   procedure Take_Infill_V_Main (P     : ETCS_Track_Packets.P12.Packet_T;
                                 Start : Location_T)
   is
   begin
      Infill_Known := True;
      Infill_Speed := V5_To_Cms (Natural (P.V_MAIN));
      Infill_Start := Start;
      Main_Open := True;
   end Take_Infill_V_Main;

   procedure Drop_V_Main is
   begin
      Infill_Known := False;
      Main_Known := False;
      Main_Finish := (others => <>);
      Main_Open := True;
   end Drop_V_Main;

   procedure Clear_Trip_Order is
   begin
      Trip := False;
   end Clear_Trip_Order;

   --  The deletion beyond the SvL of X (A.3.4.1.3 [1])
   procedure Delete_Beyond_SvL (T       : Origin_Table_T;
                                X       : MA_T;
                                Before  : Natural;
                                Outcome : in out Outcome_T)
     with Post => Outcome.Accepted = Outcome.Accepted'Old
                  and then Outcome.Shortened = Outcome.Shortened'Old
   is
   begin
      Outcome.Delete := True;
      Outcome.Delete_X := Frame (T, SvL_Location (X), Estimated_Item);
      Outcome.Delete_To := SvL_Location (X);
      Outcome.Delete_Before := Before;
   end Delete_Beyond_SvL;

   --  3.10.2.2 b): the stop location Stop of an accepted
   --  conditional emergency stop. Not beyond the EOA: the new EOA and SvL
   --  (1st bullet); beyond the EOA, not beyond the SvL: the new SvL, the
   --  EOA unchanged (2nd); beyond the SvL: nothing (3rd); a LOA: the new
   --  EOA and SvL at the stop, or at the LOA when beyond it (4th). Always
   --  without release speed: the EOA and SvL withdrawn (as A.3.4.1.3 [11];
   --  the timers of the MA no longer run, a decision: the stop ends the
   --  MA's own ends), and the deletions beyond the new SvL (A.3.4.1.2 a,
   --  A.3.4.1.3 [1]). Updated: the EOA (or LOA) changed (Q_EMERGENCYSTOP
   --  0, else 1, 7.5.1.107).
   procedure Conditional_Stop (T       : Origin_Table_T;
                               Stop    : Location_T;
                               Updated : out Boolean;
                               Outcome : out Outcome_T)
   is
      S   : constant Sense_T := Current.Sense;
      E   : Dist_T := Frame (T, Stop, Estimated_Item);
      M   : Dist_T := Frame (T, Stop, Max_Item);
      EOA : constant Dist_T :=
        Frame (T, EOA_Location (Current), Estimated_Item);
      SvL : constant Dist_T := Frame (T, SvL_Location (Current), Max_Item);
   begin
      Outcome := (others => <>);
      Updated := False;
      if not Current.Present then
         return;
      end if;
      if Is_LOA (Current) or else A (S, E) <= A (S, EOA) then
         Updated := True;
         if A (S, E) > A (S, EOA) then
            E := EOA;
            M := Frame (T, EOA_Location (Current), Max_Item);
         end if;
      elsif A (S, M) <= A (S, SvL) then
         E := EOA;
      else
         return;
      end if;
      Current.Withdrawn := True;
      Current.Withdrawn_EOA := (Origin => 0, Offset => E);
      Current.Withdrawn_SvL := (Origin => 0, Offset => M);
      Current.Target_Speed := 0;
      Delete_Beyond_SvL (T, Current, Natural'Last, Outcome);
   end Conditional_Stop;

   --  3.8.5.2.2 (see the spec). The section is the first whose end lies
   --  ahead of Front; a withdrawn MA (an emergency stop) keeps its stop.
   --  A location beyond that end keeps its distance to it: it is moved
   --  by the change of the end, in the frame, on its own origin.
   procedure Reposition (T      : Origin_Table_T;
                         Front  : Dist_T;
                         Finish : Location_T)
   is
      S     : constant Sense_T := Current.Sense;
      I     : Natural := 0;
      Shift : Dist_T;

      function Moved_By (L : Location_T) return Location_T is
        (At_Frame (T, L.Origin, Sum (Frame (T, L, Estimated_Item), Shift)));
   begin
      if not Current.Present or else Current.Withdrawn then
         return;
      end if;
      for J in 1 .. Current.Count loop
         pragma Loop_Invariant (I = 0);
         if A (S, Frame (T, Current.Sections (J).Finish, Estimated_Item))
              > A (S, Front)
         then
            I := J;
            exit;
         end if;
      end loop;
      if I = 0 then
         return;
      end if;
      Shift := Diff (Frame (T, Finish, Estimated_Item),
                     Frame (T, Current.Sections (I).Finish, Estimated_Item));
      Current.Sections (I).Finish := Finish;
      for J in I + 1 .. Current.Count loop
         pragma Loop_Invariant (Current.Present);
         Current.Sections (J).Finish := Moved_By (Current.Sections (J).Finish);
         Current.Sections (J).Stop := Moved_By (Current.Sections (J).Stop);
      end loop;
      Current.End_Start := Moved_By (Current.End_Start);
      Current.DP := Moved_By (Current.DP);
      Current.OL := Moved_By (Current.OL);
      Current.OL_Start := Moved_By (Current.OL_Start);
   end Reposition;

   --  3.8.4.1.2: the End Section time-out withdraws the EOA to the train
   --  (A.3.4.1.3 [11]) and deletes beyond its max safe front end [10]
   --  @req 3.8.4.1.2, 3.8.4.1.2 b)
   procedure End_Section_Over (Train   : Train_Frame_T;
                               Outcome : in out Outcome_T)
     with Global => (In_Out => Current),
          Post => Current.Present = Current.Present'Old
                  and then Outcome.Accepted = Outcome.Accepted'Old
                  and then Outcome.Shortened = Outcome.Shortened'Old
   is
   begin
      Current.Withdrawn := True;
      Current.Withdrawn_EOA := (Origin => 0, Offset => Train.Est_Front);
      Current.Withdrawn_SvL := (Origin => 0, Offset => Train.Max_Front);
      Current.Target_Speed := 0;
      Current.End_Timer.Running := False;
      Current.End_Timer.Given := False;
      Outcome.End_Expired := True;
      Outcome.Delete := True;
      Outcome.Delete_X := Train.Max_Front;
      Outcome.Delete_To := (Origin => 0, Offset => Train.Max_Front);
      Outcome.Delete_Before := Natural'Last;
   end End_Section_Over;

   procedure Shorten_To_Train (Train   : Train_Frame_T;
                               Outcome : out Outcome_T)
   is
   begin
      Outcome := (others => <>);
      if Current.Present then
         End_Section_Over (Train, Outcome);
         --  no end section expired: the event is not recorded as one
         Outcome.End_Expired := False;
      end if;
      Outcome.Delete := True;
      Outcome.Delete_X := Train.Max_Front;
      Outcome.Delete_To := (Origin => 0, Offset => Train.Max_Front);
      Outcome.Delete_Before := Natural'Last;
   end Shorten_To_Train;

   --  3.8.4.4.2: the Overlap time-out deletes the overlap and its
   --  release speed; a LOA becomes an EOA
   --  @req 3.8.4.4.2, 3.8.4.4.2 c)
   procedure Overlap_Over (T       : Origin_Table_T;
                           Outcome : in out Outcome_T)
     with Global => (In_Out => Current),
          Post => Current.Present = Current.Present'Old
                  and then Outcome.Accepted = Outcome.Accepted'Old
                  and then Outcome.Shortened = Outcome.Shortened'Old
   is
   begin
      Current.Has_OL := False;
      Current.OL_Timer.Running := False;
      Current.Target_Speed := 0;
      Outcome.Overlap_Expired := True;
      Delete_Beyond_SvL (T, Current, Natural'Last, Outcome);
   end Overlap_Over;

   --  The count of the sections of the current MA, its End Section aside,
   --  that end in rear of X0 in the sense S
   function Kept (S : Sense_T; X0 : Dist_T; T : Origin_Table_T)
                  return Natural
     with Global => (Input => Current),
          Post => Kept'Result < Natural'Max (Current.Count, 1)
   is
      Keep : Natural := 0;
   begin
      for J in 1 .. Current.Count - 1 loop
         pragma Loop_Invariant (Keep = J - 1);
         exit when A (S, Frame (T, Current.Sections (J).Finish,
                                Estimated_Item)) >= A (S, X0);
         Keep := J;
      end loop;
      return Keep;
   end Kept;

   function Joinable (X : MA_T; T : Origin_Table_T) return Boolean
     with Refined_Global => Current
   is
      S  : constant Sense_T := X.Sense;
      X0 : constant Dist_T := Frame (T, X.Start, Estimated_Item);
   begin
      if not Current.Present or else Current.Sense /= S
        or else Current.Withdrawn or else Current.Count = 0
        or else A (S, X0)
                > A (S, Frame (T, Current.Sections (Current.Count).Finish,
                               Estimated_Item))
      then
         return False;
      end if;
      return Kept (S, X0, T) + 1 + X.Count <= Max_Sections;
   end Joinable;

   function Shortens (X : MA_T; T : Origin_Table_T) return Boolean is
     (Current.Present and then Current.Sense = X.Sense
      and then not Is_LOA (X)
      and then (Is_LOA (Current)
                or else A (X.Sense, Frame (T, SvL_Location (X), Max_Item))
                        < A (X.Sense,
                             Frame (T, SvL_Location (Current), Max_Item))))
     with Refined_Global => Current;

   function Deletion_X (X : MA_T; T : Origin_Table_T) return Dist_T is
     (Frame (T, SvL_Location (X), Estimated_Item));

   --  3.8.5.1 b), 3.8.5.1.2: the infill MA New_MA, its start the infill
   --  location reference, joined to the current MA: the sections of the
   --  current one that end in rear of that start, then the section in
   --  which it lies, ending there with its section timer (also the End
   --  Section's: the data in rear of the reference are kept; its End
   --  Section timer goes with its role, 3.8.3.4.1), then the sections of
   --  New_MA, with its own end, end timer, danger point and overlap; the
   --  MA's start the current one's.
   --  First: the first section of New_MA after the join (1 when nothing
   --  is kept: the caller refuses such an MA before, Joinable)
   procedure Join (New_MA : in out MA_T;
                   T      : Origin_Table_T;
                   First  : out Positive)
     with Global => (Input => Current),
          Post => New_MA.Present = New_MA.Present'Old
                  and then First <= New_MA.Count + 1
   is
      S    : constant Sense_T := New_MA.Sense;
      X0   : constant Dist_T := Frame (T, New_MA.Start, Estimated_Item);
      Keep : Natural;
      N    : constant Natural := New_MA.Count;
   begin
      First := 1;
      if not Current.Present or else Current.Sense /= S
        or else Current.Withdrawn or else Current.Count = 0
      then
         return;
      end if;
      Keep := Kept (S, X0, T);
      if Keep + 1 + N > Max_Sections then
         return;
      end if;
      for J in reverse 1 .. N loop
         pragma Loop_Invariant (Keep + 1 + N <= Max_Sections);
         New_MA.Sections (J + Keep + 1) := New_MA.Sections (J);
      end loop;
      for J in 1 .. Keep loop
         pragma Loop_Invariant (Keep + 1 + N <= Max_Sections);
         New_MA.Sections (J) := Current.Sections (J);
      end loop;
      New_MA.Sections (Keep + 1) := Current.Sections (Keep + 1);
      New_MA.Sections (Keep + 1).Finish := New_MA.Start;
      New_MA.Count := Keep + 1 + N;
      New_MA.Start := Current.Start;
      First := Keep + 2;
   end Join;

   --  3.12.4.3.1: the mode profiles when an infill MA whose location
   --  reference is Ref (the next main signal's group) joins the current
   --  MA: a) an OS or LS profile deleted beyond Ref, the one Ref lies in
   --  cut at it; b) an SH profile that starts at or beyond Ref deleted;
   --  c) an SH profile that starts in rear of Ref kept whole and the
   --  infill MA's own profiles ignored. The profiles kept are moved to
   --  the front, their number in Kept_Profiles
   --  @req 3.12.4.3.1, 3.12.4.3.1 a), 3.12.4.3.1 b), 3.12.4.3.1 c)
   procedure Profiles_At_Infill (T : Origin_Table_T;
                                 Ref : Location_T;
                                 S : Sense_T)
     with Global => (In_Out => Profiles,
                     Output => (Kept_Profiles, Ignore_Profiles))
   is
      R    : constant Dist_T := A (S, Frame (T, Ref, Estimated_Item));
      Kept : Mode_Profile_Array := (others => No_Mode_Profile);
      K    : Natural range 0 .. Max_Mode_Profiles := 0;
      P    : Mode_Profile_T;
   begin
      Ignore_Profiles := False;
      for I in Profiles'Range loop
         pragma Loop_Invariant (K < I);
         P := Profiles (I);
         if P.Used
           and then A (S, Frame (T, P.Start, Estimated_Item)) < R
         then
            if P.Mode = 1 then
               Ignore_Profiles := True;
            elsif P.Open
              or else A (S, Frame (T, P.Finish, Estimated_Item)) > R
            then
               P.Finish := Ref;
               P.Open := False;
            end if;
            K := K + 1;
            Kept (K) := P;
         end if;
      end loop;
      Profiles := Kept;
      Kept_Profiles := K;
   end Profiles_At_Infill;

   procedure Accept_MA (X          : MA_T;
                        T          : Origin_Table_T;
                        Train      : Train_Frame_T;
                        Passage_Ms : Unsigned_64;
                        Outcome    : out Outcome_T;
                        Infill     : Boolean := False)
   is
      Old      : constant MA_T := Current;
      New_MA   : MA_T := X;
      S        : constant Sense_T := X.Sense;
      End_Now  : Boolean := False;
      OL_Now   : Boolean := False;
      Started  : constant Unsigned_64 := Passage_Ms;
      First    : Positive := 1;
   begin
      Outcome := (others => <>);
      Outcome.Accepted := True;
      if Infill then
         Join (New_MA, T, First);
      end if;

      --  3.8.5.1.3, 3.8.5.1.4, 3.8.5.2.4
      Outcome.Shortened := Shortens (X, T);

      --  the section timers and the LOA speed timer: from the passage
      --  over the first balise of the group, the time the message came
      --  with (3.8.4.2.1 b, 3.8.4.3.1 b; for an infill MA the sections
      --  beyond the next main signal, 3.8.4.6.5 a)); 3.8.4.2.5
      for I in First .. New_MA.Count loop
         if New_MA.Sections (I).Timer.Given then
            New_MA.Sections (I).Timer.Running := True;
            New_MA.Sections (I).Timer.Started := Started;
            if Train.Valid
              and then A (S, Frame (T, New_MA.Sections (I).Stop, Min_Item))
                       <= A (S, Train.Min_Front)
            then
               New_MA.Sections (I).Stopped := True;
            end if;
         end if;
      end loop;
      if New_MA.LOA_Timer.Given then
         New_MA.LOA_Timer.Running := True;
         New_MA.LOA_Timer.Started := Started;
      end if;

      --  3.8.4.1.3, 3.8.4.1.4
      if New_MA.End_Timer.Given and then Train.Valid
        and then A (S, Frame (T, New_MA.End_Start, Max_Item))
                 <= A (S, Train.Max_Front)
      then
         if Old.Present and then Old.End_Timer.Given
           and then Old.End_Timer.Running
         then
            New_MA.End_Timer.Running := True;
            New_MA.End_Timer.Started := Old.End_Timer.Started;
         else
            End_Now := True;
         end if;
      end if;
      --  3.8.4.4.4, 3.8.4.4.5
      if New_MA.Has_OL and then Train.Valid
        and then A (S, Frame (T, New_MA.OL_Start, Max_Item))
                 <= A (S, Train.Max_Front)
      then
         if Old.Present and then Old.Has_OL and then Old.OL_Timer.Running
         then
            New_MA.OL_Timer.Running := True;
            New_MA.OL_Timer.Started := Old.OL_Timer.Started;
         else
            OL_Now := True;
         end if;
      end if;

      Current := New_MA;
      --  3.12.4.3: the mode profile goes with a new MA; 3.12.4.3.1: an
      --  infill MA joined to the current one
      if Infill and then First > 1 then
         Profiles_At_Infill (T, X.Start, S);
      else
         Profiles := (others => No_Mode_Profile);
         Kept_Profiles := 0;
         Ignore_Profiles := False;
      end if;

      --  A.3.4.1.3 [1], 3.8.5.1.5: beyond the new SvL, of the
      --  information stored before this message
      if Outcome.Shortened then
         Delete_Beyond_SvL (T, Current, X.Msg, Outcome);
      end if;
      if End_Now then
         End_Section_Over (Train, Outcome);
      elsif OL_Now then
         Overlap_Over (T, Outcome);
      end if;
   end Accept_MA;

   procedure Take_Mode_Profile (P : ETCS_Track_Packets.P80.Packet_T;
                                M : Message_T)
   is
      Scale : constant Natural := Natural (P.Q_SCALE);
      Start : Dist_T;
      N     : Natural range 0 .. Max_Mode_Profiles := Kept_Profiles;

      procedure Put (Mode : M_MAMODE_T; V : V_MAMODE_T; L : L_MAMODE_T;
                     Ack : L_ACKMAMODE_T; Q : Q_MAMODE_T)
        with Pre => Scale <= 2
      is
      begin
         if N = Max_Mode_Profiles or else Mode > 2 then
            return;
         end if;
         N := N + 1;
         Profiles (N) :=
           (Used         => True,
            Mode         => Mode,
            Speed        => V,
            Start        => At_Offset (M, Start),
            Finish       => At_Offset (M, Sum (Start,
                                               Scaled (Natural (L), Scale))),
            Open         => Mode = 1,
            Ack_Start    => At_Offset (M, Diff (Start,
                                                Scaled (Natural (Ack),
                                                        Scale))),
            SvL_At_Start => Q = 1,
            Msg          => M.Msg);
      end Put;
   begin
      if M.Origin = 0 or else Scale > 2 or else Ignore_Profiles then
         return;
      end if;
      for I in N + 1 .. Max_Mode_Profiles loop
         pragma Loop_Invariant (True);
         Profiles (I) := No_Mode_Profile;
      end loop;
      Start := Scaled (Natural (P.D_MAMODE), Scale);
      Put (P.M_MAMODE, P.V_MAMODE, P.L_MAMODE, P.L_ACKMAMODE, P.Q_MAMODE);
      for K in 1 .. Natural (P.N_ITER) loop
         declare
            X : ETCS_Track_Packets.P80.D_MAMODE_Item renames
              P.D_MAMODE_List (K);
         begin
            --  3.6.3.2.4 a): increments between the starts
            Start := Sum (Start, Scaled (Natural (X.D_MAMODE), Scale));
            Put (X.M_MAMODE, X.V_MAMODE, X.L_MAMODE, X.L_ACKMAMODE,
                 X.Q_MAMODE);
         end;
      end loop;
   end Take_Mode_Profile;

   function Mode_Profiles_Of (P : ETCS_Track_Packets.P80.Packet_T)
                              return Natural
   is
      N : Natural := (if P.M_MAMODE <= 2 then 1 else 0);
   begin
      for K in 1 .. Natural (P.N_ITER) loop
         pragma Loop_Invariant (N <= K);
         if P.D_MAMODE_List (K).M_MAMODE <= 2 then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Mode_Profiles_Of;

   function Mode_Profiles_Fit (N : Natural; Infill : Boolean) return Boolean
     with Refined_Global => Profiles
   is
      Kept : Natural := 0;
   begin
      if Infill then
         for I in Profiles'Range loop
            pragma Loop_Invariant (Kept < I);
            if Profiles (I).Used then
               Kept := Kept + 1;
            end if;
         end loop;
      end if;
      return N <= Max_Mode_Profiles - Kept;
   end Mode_Profiles_Fit;

   procedure Supervise (T       : Origin_Table_T;
                        Train   : Train_Frame_T;
                        Now_Ms  : Unsigned_64;
                        Outcome : out Outcome_T)
   is
      S : constant Sense_T := Current.Sense;
      K : Natural := 1;
   begin
      Outcome := (others => <>);
      if not Current.Present or else not Train.Valid then
         return;
      end if;

      --  3.8.4.2: the section timers, unless the EOA was withdrawn to the
      --  train (A.3.4.1.3 [11])
      while K <= Current.Count and then not Current.Withdrawn loop
         pragma Loop_Invariant
           (K >= 1 and then Current.Present = Current.Present'Loop_Entry);
         pragma Loop_Variant (Decreases => Current.Count - K);
         declare
            X : constant Section_T := Current.Sections (K);
            Back : constant Boolean :=
              A (S, Train.Min_Front)
                < A (S, Frame (T, X.Stop, Min_Item));
         begin
            if X.Timer.Given and then not X.Stopped
              and then not Back
            then
               --  3.8.4.2.3
               Current.Sections (K).Stopped := True;
               K := K + 1;
            elsif X.Timer.Given
              and then ((not X.Stopped and then Over (X.Timer, Now_Ms))
                        --  3.8.4.2.4
                        or else (X.Stopped and then Back
                                 and then Train.Standstill))
            then
               --  3.8.4.2.2: the EOA/LOA and the SvL at the entry of the
               --  section, the national release speed, no LOA
               Current.Count := K - 1;
               Current.Has_DP := False;
               Current.Has_OL := False;
               Current.End_Timer := (others => <>);
               Current.National_Release := True;
               Current.Target_Speed := 0;
               Current.LOA_Timer := (others => <>);
               Outcome.Section_Expired := K;
               Delete_Beyond_SvL (T, Current, Natural'Last, Outcome);
            else
               K := K + 1;
            end if;
         end;
      end loop;

      --  3.8.4.1: the End Section timer
      if Current.End_Timer.Given and then not Current.Withdrawn then
         if not Current.End_Timer.Running
           and then A (S, Train.Max_Front)
                    >= A (S, Frame (T, Current.End_Start, Max_Item))
         then
            Current.End_Timer.Running := True;
            Current.End_Timer.Started := Now_Ms;
         elsif Over (Current.End_Timer, Now_Ms) then
            End_Section_Over (Train, Outcome);
         end if;
      end if;

      --  3.8.4.4: the Overlap timer
      if Current.Has_OL and then not Current.Withdrawn then
         if not Current.OL_Timer.Running then
            if A (S, Train.Max_Front)
               >= A (S, Frame (T, Current.OL_Start, Max_Item))
            then
               Current.OL_Timer.Running := True;
               Current.OL_Timer.Started := Now_Ms;
            end if;
         elsif Over (Current.OL_Timer, Now_Ms)
           --  3.8.4.4.3
           or else Train.Standstill
         then
            Overlap_Over (T, Outcome);
         end if;
      end if;

      --  3.8.4.3: the LOA speed timer
      if Is_LOA (Current) and then Over (Current.LOA_Timer, Now_Ms) then
         Current.Target_Speed := 0;
         Current.LOA_Timer := (others => <>);
         Outcome.LOA_Expired := True;
         Delete_Beyond_SvL (T, Current, Natural'Last, Outcome);
      end if;
   end Supervise;

   procedure Delete_Beyond (T          : Origin_Table_T;
                            X          : Dist_T;
                            To         : Location_T;
                            Before_Msg : Natural)
   is
      S : constant Sense_T := Current.Sense;
   begin
      for I in Profiles'Range loop
         --  not unrolled by the proof, nothing needed after the loop
         pragma Loop_Invariant (True);
         if Profiles (I).Used and then Profiles (I).Msg < Before_Msg
           and then A (S, Frame (T, Profiles (I).Start, Estimated_Item))
                    >= A (S, X)
         then
            Profiles (I) := (others => <>);
         end if;
      end loop;
      --  A.3.4.1.3 [1]: the infill value that starts beyond X deleted
      if Infill_Known
        and then A (S, Frame (T, Infill_Start, Estimated_Item)) >= A (S, X)
      then
         Infill_Known := False;
      end if;
      if (Main_Known or else Infill_Known)
        and then (Main_Open
                  or else A (S, Frame (T, Main_Finish, Estimated_Item))
                          > A (S, X))
      then
         Main_Finish := To;
         Main_Open := False;
      end if;
   end Delete_Beyond;

   procedure Delete_Behind (T : Origin_Table_T; Rear : Dist_T;
                            Keep : Length_T)
   is
      S : constant Sense_T := Current.Sense;
   begin
      for I in Profiles'Range loop
         --  not unrolled by the proof, nothing needed after the loop
         pragma Loop_Invariant (True);
         if Profiles (I).Used and then not Profiles (I).Open
           and then A (S, Frame (T, Profiles (I).Finish, Min_Item))
                    < Diff (A (S, Rear), Keep)
         then
            Profiles (I) := (others => <>);
         end if;
      end loop;
      --  3.11.6.2: the location reference of the infill value (its
      --  farthest reading) passed by the min safe rear end: the value in
      --  force wherever the train is
      if Infill_Known
        and then A (S, Frame (T, Infill_Start, Min_Item)) <= A (S, Rear)
      then
         Main_Known := True;
         Main_Speed := Infill_Speed;
         Infill_Known := False;
      end if;
   end Delete_Behind;

   procedure Mark (Marks : in out Origin_Marks_T) is
   begin
      if Current.Present then
         Mark (Current.Start, Marks);
         for I in 1 .. Current.Count loop
            Mark (Current.Sections (I).Finish, Marks);
            Mark (Current.Sections (I).Stop, Marks);
         end loop;
         Mark (Current.End_Start, Marks);
         Mark (Current.DP, Marks);
         Mark (Current.OL, Marks);
         Mark (Current.OL_Start, Marks);
      end if;
      if (Main_Known or else Infill_Known) and then not Main_Open then
         Mark (Main_Finish, Marks);
      end if;
      if Infill_Known then
         Mark (Infill_Start, Marks);
      end if;
      for I in Profiles'Range loop
         --  not unrolled by the proof, nothing needed after the loop
         pragma Loop_Invariant (True);
         if Profiles (I).Used then
            Mark (Profiles (I).Start, Marks);
            Mark (Profiles (I).Finish, Marks);
            Mark (Profiles (I).Ack_Start, Marks);
         end if;
      end loop;
   end Mark;

   procedure Authority_Of (X       : MA_T;
                           T       : Origin_Table_T;
                           V_NVREL : Speed_Cms_T;
                           R       : out Movement_Authority_T)
   is
      S : constant Sense_T := X.Sense;
   begin
      R := (Present => False, EOA => 0, SvL => 0, LOA_Speed => 0,
            Release_Speed => (Kind => None, Speed => 0));
      if not X.Present then
         return;
      end if;
      R.Present := True;
      if Is_LOA (X) then
         --  an EBD target: the "max" item; no SvL, no release speed
         R.EOA := Frame (T, EOA_Location (X), Max_Item);
         R.SvL := R.EOA;
         R.LOA_Speed := X.Target_Speed;
         return;
      end if;
      R.EOA := Frame (T, EOA_Location (X), Estimated_Item);
      R.SvL := Frame (T, SvL_Location (X), Max_Item);
      if A (S, R.SvL) < A (S, R.EOA) then
         R.EOA := R.SvL;
      end if;
      if X.Withdrawn then
         null;  -- A.3.4.1.3 [11]: no release speed
      elsif X.National_Release then
         R.Release_Speed := (Kind => Fixed, Speed => V_NVREL);
      elsif X.Has_OL then
         R.Release_Speed := Release (X.V_Release_OL, V_NVREL);
      elsif X.Has_DP then
         R.Release_Speed := Release (X.V_Release_DP, V_NVREL);
      end if;
   end Authority_Of;

   procedure Authority (T       : Origin_Table_T;
                        V_NVREL : Speed_Cms_T;
                        R       : out Movement_Authority_T)
   is
   begin
      Authority_Of (Current, T, V_NVREL, R);
   end Authority;

   procedure Set_Mode_In_Use (Code : Natural) is
   begin
      Mode_In_Use := Code;
   end Set_Mode_In_Use;

   procedure Mode_Profile_Target (T       : Origin_Table_T;
                                  Front   : Dist_T;
                                  Found   : out Boolean;
                                  EOA     : out Dist_T;
                                  Has_SvL : out Boolean;
                                  SvL     : out Dist_T)
   is
      S    : constant Sense_T := Current.Sense;
      Best : Dist_T := Max_Cm;
      K    : Natural := 0;
   begin
      Found := False;
      EOA := 0;
      Has_SvL := False;
      SvL := 0;
      if not Current.Present then
         return;
      end if;
      for I in Profiles'Range loop
         --  the profile found so far, an index after the loop
         pragma Loop_Invariant (K < I);
         if Profiles (I).Used
           and then Natural (Profiles (I).Mode) /= Mode_In_Use
         then
            declare
               E : constant Dist_T :=
                 A (S, Frame (T, Profiles (I).Start, Estimated_Item));
            begin
               if E > A (S, Front) and then E < Best then
                  Best := E;
                  K := I;
               end if;
            end;
         end if;
      end loop;
      if K = 0 then
         return;
      end if;
      Found := True;
      EOA := Frame (T, Profiles (K).Start, Estimated_Item);
      if Profiles (K).SvL_At_Start then
         --  a)
         Has_SvL := True;
         SvL := Frame (T, Profiles (K).Start, Max_Item);
      elsif Is_LOA (Current) then
         if A (S, Frame (T, EOA_Location (Current), Min_Item))
            >= A (S, Frame (T, Profiles (K).Start, Min_Item))
         then
            --  b): as if no LOA had been given (3.8.4.5)
            Has_SvL := True;
            SvL := Frame (T, (if Current.Has_OL then Current.OL
                              elsif Current.Has_DP then Current.DP
                              else EOA_Location (Current)), Max_Item);
         else
            --  c)
            Has_SvL := True;
            SvL := Frame (T, Profiles (K).Start, Max_Item);
         end if;
      end if;
      if Has_SvL and then A (S, SvL) < A (S, EOA) then
         EOA := SvL;
      end if;
   end Mode_Profile_Target;

   procedure Delete_MA is
   begin
      Current := (others => <>);
      Main_Known := False;
      Main_Speed := 0;
      Main_Finish := (others => <>);
      Main_Open := True;
      Infill_Known := False;
      Profiles := (others => No_Mode_Profile);
   end Delete_MA;

   function Mode_Profile_Overlap (T         : Origin_Table_T;
                                  Min_Front : Dist_T;
                                  Max_Front : Dist_T) return Boolean
   is
      S : constant Sense_T := Current.Sense;
   begin
      for I in Profiles'Range loop
         --  not unrolled by the proof, nothing needed after the loop
         pragma Loop_Invariant (True);
         if Profiles (I).Used
           and then A (S, Max_Front)
                      >= A (S, Frame (T, Profiles (I).Start, Max_Item))
           and then (Profiles (I).Open
                     or else A (S, Min_Front)
                               < A (S, Frame (T, Profiles (I).Finish,
                                              Min_Item)))
         then
            return True;
         end if;
      end loop;
      return False;
   end Mode_Profile_Overlap;

end EVC_Movement_Authority;
