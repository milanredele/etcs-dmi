--  ETCS on-board (EVC)
--  The session and link half: the position reports of 3.6.5
--  (see the specification).

with ETCS_Bits;
with ETCS_Catalogue;
with ETCS_Message;
with ETCS_Message_Catalogue; use ETCS_Message_Catalogue;
with ETCS_Track_Packets.P58;
with ETCS_Train_Packets.P0;
with EVC_Air_Gap;
with ETCS_Train_Packets.P1;
with ETCS_Train_Packets.P4;
with ETCS_Train_Packets.P5;
with EVC_Bytes;
with EVC_JRU_Records;
with EVC_Ports;
with Interfaces;             use Interfaces;
with ETCS_Variables;         use ETCS_Variables;

package body EVC_Sessions.Reports
  with SPARK_Mode => On,
       Refined_State => (State => (P58, P58_Ref, P58_Held, Due,
                                   Was_Up, Acc_Up, Last_Level,
                                   Level_Seen, N_Sent, N_Params,
                                   Errors, Msg, Bal, Flt, TRN_Due,
                                   Watch, Watch_Mode, Watch_S, Watch_At,
                                   Watch_Reps, Repeat_Due, Areas))
is
   package R renames EVC_Radio;
   use type R.Session_Ref_T;
   use type R.Session_State_T;
   use type ETCS_Catalogue.Packet_Kind_T;
   use type ETCS_Catalogue.Sender_T;
   use type R.RBC_Id_T;
   use type EVC_Position.Report_Kind_T;
   use type EVC_Mission.Data_Status_T;

   --  The packet 58 of the last message that had one, its LRBG
   P58        : ETCS_Track_Packets.P58.Packet_T;
   P58_Ref    : EVC_Balise_Groups.Identity_T :=
     EVC_Balise_Groups.Unknown_Identity;
   P58_Held   : Boolean := False;
   --  A report to send at the end of the cycle
   Due        : Boolean := False;
   --  h): the supervising RBC's session was established
   Was_Up     : Boolean := False;
   --  h): the Accepting RBC's session was established
   Acc_Up     : Boolean := False;
   --  g): the level of the last cycle
   Last_Level : EVC_Modes.Level_T := EVC_Modes.L0;
   Level_Seen : Boolean := False;
   N_Sent     : Natural := 0;
   N_Params   : Natural := 0;
   --  The M_ERROR of the errors still to report, oldest first: one
   --  message 136 each, one per cycle (8.4.1.5: one packet 4 per message;
   --  3.6.5.1.4 l): each error detected is a report; decision: at most 8
   --  kept, a ninth drops the oldest)
   Max_Errors : constant := 8;
   type Error_Count_T is range 0 .. Max_Errors;
   type Error_List_T is array (1 .. Max_Errors) of M_ERROR_T;
   type Error_Queue_T is record
      N    : Error_Count_T := 0;
      Code : Error_List_T := (others => 0);
   end record;
   No_Errors : constant Error_Queue_T := (N => 0, Code => (others => 0));
   --  per session, the errors to report on it (3.16.3.1.1.2, 3.16.4.1)
   Errors     : array (R.Session_T) of Error_Queue_T :=
     (others => No_Errors);
   --  per session, the inconsistent messages received on it and not yet
   --  given by Produce to the sessions of a report
   Msg        : array (R.Session_T) of Error_Queue_T :=
     (others => No_Errors);
   --  the balise group and odometer errors found and not yet given by
   --  Produce to the sessions a report goes to (3.15.1.3.4), kept while
   --  the supervising session's connection is lost (3.16.4.1)
   Bal        : Error_Queue_T := No_Errors;
   --  the safety critical faults memorised in SL or NL (4.4.6.1.6,
   --  4.4.15.1.5) not yet given by Produce to the sessions of a report
   Flt        : Error_Queue_T := No_Errors;
   --  the train running number to send with the next report to the
   --  supervising RBC (3.18.4.5.4)
   TRN_Due    : Boolean := False;
   --  5.6.4.2, 5.11.4.1.1 (Supervise_Mode_Report): the report of SH or
   --  PT to send (Armed) or sent and awaiting the reply (Running), its
   --  session, the time of its latest sending, the repetitions made
   type Watch_T is (Off, Armed, Running);
   Watch      : Watch_T := Off;
   Watch_Mode : Mode_T := M_SH;
   Watch_S    : R.Session_T := R.Session_T'First;
   Watch_At   : R.Time_Ms_T := 0;
   --  A.3.1: "Repetition of radio messages (i.e. excluding the first
   --  sending)" 3 times, "Waiting time before radio message repetition"
   --  15 s
   Repetitions : constant := 3;
   Repeat_Ms   : constant := 15_000;
   Watch_Reps : Natural range 0 .. Repetitions := 0;
   Repeat_Due : Boolean := False;
   --  3.9.3.10: the radio infill area of an order taken (Taken), the RIU
   --  and the next main signal balise group; Started: the location of
   --  the order passed; Entered, Exited: its message 153 of a) and b)
   --  sent; Ended: that group read or missed once Started; Closing: its
   --  session terminated, dropped after the exit due in that cycle;
   --  Seen: a session with its RIU seen alive once Started
   type Area_T is record
      Taken   : Boolean := False;
      RIU     : R.RBC_Id_T := R.No_RBC;
      NMBG    : EVC_Balise_Groups.Identity_T :=
        EVC_Balise_Groups.Unknown_Identity;
      Started : Boolean := False;
      Entered : Boolean := False;
      Ended   : Boolean := False;
      Exited  : Boolean := False;
      Closing : Boolean := False;
      Seen    : Boolean := False;
   end record;
   No_Area : constant Area_T :=
     (Taken => False, RIU => R.No_RBC,
      NMBG => EVC_Balise_Groups.Unknown_Identity, others => False);
   --  one area per order to establish whose location is not passed, and
   --  one whose location is passed and whose exit is owed
   Max_Areas : constant := Max_RIU_Orders + 1;
   subtype Area_Index_T is Positive range 1 .. Max_Areas;
   --  the areas taken, from the first place on in the order of their
   --  taking (Take_Infill_Area); the first area of an RIU is its current
   --  one, a later one of the same RIU waits for its exit
   Areas      : array (Area_Index_T) of Area_T := (others => No_Area);

   function Reports_Sent return Natural is (N_Sent)
     with Refined_Global => N_Sent;
   function Parameters_Taken return Natural is (N_Params)
     with Refined_Global => N_Params;

   procedure Bump (N : in out Natural) is
   begin
      if N < Natural'Last then
         N := N + 1;
      end if;
   end Bump;

   --  Adds E after the errors of Q, the oldest dropped when Q is full
   procedure Push (Q : in out Error_Queue_T; E : M_ERROR_T) is
   begin
      if Q.N = Max_Errors then
         Q.Code (1 .. Max_Errors - 1) := Q.Code (2 .. Max_Errors);
         Q.Code (Max_Errors) := E;
      else
         Q.N := Q.N + 1;
         Q.Code (Positive (Q.N)) := E;
      end if;
   end Push;

   --  Removes the oldest error of Q
   procedure Pop (Q : in out Error_Queue_T) is
   begin
      if Q.N > 0 then
         Q.Code (1 .. Max_Errors - 1) := Q.Code (2 .. Max_Errors);
         Q.Code (Max_Errors) := 0;
         Q.N := Q.N - 1;
      end if;
   end Pop;

   --  Adds the errors of From after those of To, in their order
   procedure Append (To : in out Error_Queue_T; From : Error_Queue_T) is
   begin
      for I in 1 .. Positive (From.N) loop
         pragma Loop_Invariant (True);
         Push (To, From.Code (I));
      end loop;
   end Append;

   procedure Clear is
   begin
      P58 := (others => <>);
      P58_Ref := EVC_Balise_Groups.Unknown_Identity;
      P58_Held := False;
      Due := False;
      Was_Up := False;
      Acc_Up := False;
      Last_Level := EVC_Modes.L0;
      Level_Seen := False;
      N_Sent := 0;
      N_Params := 0;
      Errors := (others => No_Errors);
      Msg := (others => No_Errors);
      Bal := No_Errors;
      Flt := No_Errors;
      TRN_Due := False;
      Watch := Off;
      Watch_Mode := M_SH;
      Watch_S := R.Session_T'First;
      Watch_At := 0;
      Watch_Reps := 0;
      Repeat_Due := False;
      Areas := (others => No_Area);
   end Clear;

   --  3.6.5.1.5, 3.6.5.1.7 (decision 4): the last packet 58 of the
   --  message, referred to its LRBG (8.4.2.1)
   procedure Take_Message is
      pragma Warnings
        (GNATprove, Off, """Rd"" is set by ""Decode"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      Rd : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P  : ETCS_Track_Packets.P58.Packet_T;
      OK : Boolean;
   begin
      for I in 1 .. EVC_Received.Last_Packet_Count loop
         pragma Loop_Invariant (True);
         if EVC_Received.Last_Packet_Kind (I) = ETCS_Catalogue.Track_P58
         then
            EVC_Received.Open_Message_Packet (I, Rd);
            ETCS_Track_Packets.P58.Decode (Rd, P, OK);
            if OK and then ETCS_Track_Packets.P58.Valid (P) then
               P58 := P;
               P58_Ref :=
                 (NID_C  => NID_C_T (EVC_Received.Last_Value (NID_C)
                                     mod 1024),
                  NID_BG => NID_BG_T (EVC_Received.Last_Value (NID_BG)
                                      mod 16384));
               P58_Held := True;
            end if;
         end if;
      end loop;
   end Take_Message;

   --  4.5.2, "Report Train Position" (PDF page 43 of chapter 4): the
   --  modes in which an event is reported. No row has NP or PS; SF and
   --  IS are "not relevant" and report nothing here.
   subtype Mode_T is EVC_Modes.Mode_T;
   --  a), i): the train reaches or leaves standstill
   function Standstill_Reported (M : Mode_T) return Boolean is
     (M in EVC_Modes.M_SB | EVC_Modes.M_SM | EVC_Modes.M_FS
         | EVC_Modes.M_AD | EVC_Modes.M_LS | EVC_Modes.M_SR
         | EVC_Modes.M_OS | EVC_Modes.M_RV);
   --  g): a change of level (the rows of the trackside order and of the
   --  driver's request together)
   function Level_Reported (M : Mode_T) return Boolean is
     (M in EVC_Modes.M_SB | EVC_Modes.M_FS | EVC_Modes.M_AD
         | EVC_Modes.M_LS | EVC_Modes.M_SR | EVC_Modes.M_OS
         | EVC_Modes.M_SL | EVC_Modes.M_NL | EVC_Modes.M_TR);
   --  h): a session established with the RBC
   function Session_Reported (M : Mode_T) return Boolean is
     (M not in EVC_Modes.M_NP | EVC_Modes.M_PS | EVC_Modes.M_SF
             | EVC_Modes.M_IS);
   --  "As requested by RBC" (3.6.5.1.5) and j)
   function Requested_Reported (M : Mode_T) return Boolean is
     (M not in EVC_Modes.M_NP | EVC_Modes.M_PS | EVC_Modes.M_SH
             | EVC_Modes.M_SF | EVC_Modes.M_IS);

   --  4.8.4, "Position Report parameters": the
   --  modes that accept them from the RBC (rejected in PS, SH, SL and
   --  TR; NP, SF and IS not relevant). The notes [1], [2], [13] of the
   --  row concern the message's filters of 4.8.2 and 4.8.3, applied
   --  before (EVC_Radio_Acceptance)
   function Parameters_Accepted (M : Mode_T) return Boolean is
     (M not in EVC_Modes.M_NP | EVC_Modes.M_PS | EVC_Modes.M_SH
             | EVC_Modes.M_SL | EVC_Modes.M_TR | EVC_Modes.M_SF
             | EVC_Modes.M_IS);

   --  3.6.5.1.4, 3.6.5.1.5, 4.9.1.3. h) per session: the supervising
   --  RBC's session established, or the Accepting RBC's (the report then
   --  to both, 3.15.1.3.4, in the cycle of the establishment after the
   --  Train Data of 3.15.1.3.3, which EVC_Sessions.Produce sends first)
   --  @req 3.6.3.1.3
   --  @req 3.6.5.1.4 h), 3.15.1.3.4
   --  @req 6.6.3.4.2
   procedure Evaluate (SoM : Boolean; Mode : EVC_Modes.Mode_T) is
      T     : constant EVC_Position.Triggers_T :=
        EVC_Position.Report_Triggers;
      Level : constant EVC_Modes.Level_T := EVC_Levels.Level;
      Up    : constant Boolean := R.In_Communication;
      Acc   : constant R.Session_Ref_T := R.Accepting;
      Sv    : constant R.Session_Ref_T := R.Supervising;
      --  h) per session: the Accepting RBC's session established too
      Acc_Now : constant Boolean :=
        Acc /= R.No_Session
        and then R.Info (R.Session_T (Acc)).State = R.Established;
      OK    : Boolean;
   begin
      --  4.9.1.3: entering level 1 deletes the parameters
      if Level_Seen and then Level /= Last_Level
        and then Level = EVC_Modes.L1
      then
         EVC_Position.Delete_Report_Parameters;
      end if;
      --  4.8.4: taken in the mode of the cycle that received them
      --  (SUBSET-076 4080428_01: given in SH, not applied in the SB of
      --  the next session, step 134); 3.6.3.1.3: only when valid for the
      --  train orientation relative to the LRBG of its message (its
      --  Q_DIR), the packet alone ignored otherwise
      if P58_Held and then Parameters_Accepted (Mode)
        and then EVC_Position.Radio_Valid_For (P58_Ref, P58.Q_DIR)
      then
         EVC_Position.Set_Report_Parameters (P58, P58_Ref, OK);
         if OK then
            Bump (N_Params);
         end if;
      end if;
      P58_Held := False;
      --  a), g), h), i), j); 3.6.5.1.5 a) to e)
      if ((T.Standstill_Reached or else T.Standstill_Left)
          and then Standstill_Reported (Mode))
        or else ((T.LRBG_Passed or else T.Periodic_Time
                  or else T.Periodic_Distance or else T.Location_Passed
                  or else T.Immediate)
                 and then Requested_Reported (Mode))
        or else (Level_Seen and then Level /= Last_Level
                 and then Level_Reported (Mode))
        or else (Up and then not Was_Up and then not SoM
                 and then Session_Reported (Mode))
        or else (Acc_Now and then not Acc_Up
                 and then Session_Reported (Mode))
      then
         Due := True;
      end if;
      --  3.18.4.5.4: the train running number after the driver's entry
      --  with the session established, or after its establishment
      --  outside the start of mission (whose message 157 carries it);
      --  3.18.4.5.4.1: not the one received from the RBC; to a
      --  supervising RBC of X = 1 never: its Train Data carry it
      --  (6.6.3.4.2, the packet 5 not relevant, 6.6.3.4.5)
      if not Up or else EVC_Mission.TRN_From_RBC
        or else (Sv /= R.No_Session
                 and then R.Info (R.Session_T (Sv)).Version_Known
                 and then EVC_System_Version.TRN_By_Train_Data
                            (R.Info (R.Session_T (Sv)).Version))
      then
         TRN_Due := False;
      elsif EVC_Mission.TRN_Status = EVC_Mission.Valid
        and then (EVC_Mission.TRN_Entered
                  or else (not Was_Up and then not SoM))
      then
         TRN_Due := True;
         Due := True;
      end if;
      Last_Level := Level;
      Level_Seen := True;
      Was_Up := Up;
      Acc_Up := Acc_Now;
   end Evaluate;

   --  3.6.5.1.4 b)
   procedure Mode_Changed (From, To : EVC_Modes.Mode_T) is
   begin
      if Mode_Reported (From, To) then
         Due := True;
      end if;
      --  a report of another mode ends the watch of the one before
      if Mode_Reported (From, To) and then To in M_SH | M_PT then
         Watch := Armed;
         Watch_Mode := To;
      else
         Watch := Off;
      end if;
   end Mode_Changed;

   procedure Supervise_Mode_Report (Now    : EVC_Radio.Time_Ms_T;
                                    Failed : out EVC_Radio.Session_Ref_T)
   is
   begin
      Failed := R.No_Session;
      Repeat_Due := False;
      if Watch /= Running then
         return;
      end if;
      if R.Info (Watch_S).State /= R.Established
        or else (Watch_Mode = M_PT and then R.Trip_Exit_Recognised)
      then
         Watch := Off;
      elsif Now >= Watch_At and then Now - Watch_At >= Repeat_Ms then
         if Watch_Reps < Repetitions then
            Watch_Reps := Watch_Reps + 1;
            Watch_At := Now;
            Repeat_Due := True;
         else
            Watch := Off;
            Failed := R.Session_Ref_T (Watch_S);
         end if;
      end if;
   end Supervise_Mode_Report;

   --  8.6.6: message 136 with packet 0, or packet 1 when the LRBG is a
   --  single group without co-ordinate system (3.6.5.1.2 i, 3.4.2.3.3)
   subtype Writer_T is ETCS_Bits.Writer (64);

   --  The position report of a message to S: packet 0, or packet 1 when
   --  the LRBG is a single group without co-ordinate system (3.6.5.1.2
   --  i), 3.4.2.3.3), with the integrity status, in the coding of S's
   --  version (EVC_Air_Gap)
   procedure Put_Position (S  : R.Session_T;
                           Ctx : R.Context_T;
                           W  : in out Writer_T;
                           OK : out Boolean)
     with Global => (Input => (R.State, EVC_Position.State,
                               EVC_Odometry.State, EVC_Levels.State,
                               Integrity.State))
   is
   begin
      if EVC_Position.Report_Kind = EVC_Position.Report_P1 then
         declare
            P : ETCS_Train_Packets.P1.Packet_T :=
              EVC_Position.Position_Report_2 (Ctx.Mode, EVC_Levels.Level);
         begin
            P.Q_INTEGRITY := Q_INTEGRITY_T (Integrity.Q_Integrity);
            P.Has_L_TRAININT := P.Q_INTEGRITY in 1 | 2;
            P.L_TRAININT := (if P.Has_L_TRAININT
                             then L_TRAININT_T (Integrity.Confirmed_Length)
                             else 0);
            EVC_Air_Gap.Encode_1 (P, R.Info (S).Version_Known,
                                  R.Info (S).Version, W, OK);
         end;
      else
         declare
            P : ETCS_Train_Packets.P0.Packet_T :=
              EVC_Position.Position_Report (Ctx.Mode, EVC_Levels.Level);
         begin
            P.Q_INTEGRITY := Q_INTEGRITY_T (Integrity.Q_Integrity);
            P.Has_L_TRAININT := P.Q_INTEGRITY in 1 | 2;
            P.L_TRAININT := (if P.Has_L_TRAININT
                             then L_TRAININT_T (Integrity.Confirmed_Length)
                             else 0);
            EVC_Air_Gap.Encode_0 (P, R.Info (S).Version_Known,
                                  R.Info (S).Version, W, OK);
         end;
      end if;
   end Put_Position;

   --  with packet 4 (7.4.3.4) when Error, M_ERROR Code in the coding of
   --  the session's version, without it where that version deletes the
   --  code (EVC_Air_Gap.Error_Sendable); Text: message
   --  158 instead (8.6.16), NID_TEXTMESSAGE Text_Id, the same position
   --  report, not counted as a position report
   procedure Send_136 (S       : R.Session_T;
                       Ctx     : R.Context_T;
                       Error   : Boolean;
                       Code    : M_ERROR_T;
                       Text    : Boolean := False;
                       Text_Id : Natural := 0)
     with Global => (In_Out => (R.State, R.Queue, N_Sent, TRN_Due,
                                Integrity.State),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, EVC_Mission.State))
   is
      pragma Warnings
        (GNATprove, Off, """W"" is set by ""*"" but not used after*",
         Reason => "the writer of one message is not used after it");
      V  : ETCS_Message.Value_Array := (others => 0);
      W  : Writer_T;
      OK : Boolean;
   begin
      ETCS_Bits.Clear (W);
      V (3) := Unsigned_64 (R.T_Train_At (Ctx.Now_Ms));
      V (4) := Unsigned_64 (R.Engine_Id);
      V (5) := Unsigned_64 (Text_Id mod 256);
      ETCS_Message.Write_Fields
        (W, (if Text then Train_M158 else Train_M136), V, OK);
      if OK then
         Put_Position (S, Ctx, W, OK);
      end if;
      --  by the version of the session (6.6.3.4.5 [2], 6.6.5.3.7 [3])
      if OK and then Error
        and then EVC_Air_Gap.Error_Sendable
                   (Code, R.Info (S).Version_Known, R.Info (S).Version)
      then
         ETCS_Train_Packets.P4.Encode
           ((M_ERROR => EVC_Air_Gap.Old_Error
                          (Code, R.Info (S).Version_Known, R.Info (S).Version),
             others  => <>),
            W, OK);
      end if;
      if OK and then TRN_Due and then not Text
        and then R.Supervising = R.Session_Ref_T (S)
      then
         ETCS_Train_Packets.P5.Encode
           ((NID_OPERATIONAL =>
               NID_OPERATIONAL_T (EVC_JRU_Records.TRN_Code (EVC_Mission.TRN)),
             others => <>), W, OK);
         TRN_Due := not OK;
      end if;
      if OK then
         ETCS_Message.Finish (W, OK);
      end if;
      if OK then
         declare
            M : constant EVC_Bytes.Byte_Array := ETCS_Bits.Data (W);
         begin
            if EVC_Ports.Valid_RTM (M) then
               R.Send (S, M);
               if not Text then
                  Bump (N_Sent);
               end if;
               --  3.6.5.2.5 Table 2c [5]
               Integrity.Reported;
            end if;
         end;
      end if;
   end Send_136;

   --  3.6.5.1.4 (decision 3): to the supervising RBC, its session
   --  established and its connection up; 3.15.1.3.4, 3.15.1.3.9: to the
   --  other RBC of a handover likewise; 3.16.3.1.1.2, 3.16.4.1: to a
   --  session with an inconsistent message to report, packet 4 added, as
   --  soon as the session is established (the report waits otherwise)
   procedure Produce (Ctx    : EVC_Radio.Context_T;
                      Also   : Targets_T := No_Targets;
                      Forced : Targets_T := No_Targets)
   is
      Sv : constant R.Session_Ref_T := R.Supervising;

      --  T is one of the sessions a report goes to, established
      function Report_Target (T : R.Session_T) return Boolean is
        ((Sv = R.Session_Ref_T (T) or else Also (T))
         and then R.Info (T).State = R.Established);
   begin
      --  an inconsistent radio message (3.16.3.1.1.2), once its session is
      --  established: received on a session a report goes to, to all the
      --  sessions of a report, so to both RBCs while connected to both.
      --  Decision of the user: 3.15.1.3.4 sends every position report to
      --  both and makes no exception; packet 4 carries only M_ERROR, so
      --  the receiving session no longer selects the target. Received on
      --  another session, to that one alone, a session with an RIU
      --  included: 3.9.3.14 binds the on-board to 3.16.3.1, so to
      --  3.16.3.1.1.2 (inform the trackside), and the packet 4 has no
      --  other carrier than the 136 and 157 (8.4.4.4.2, .3; the 153 has
      --  none, 8.6.11). Decision: the 136 is sent to the RIU although
      --  8.5.3 does not list it as sent to an RIU (SUBSET-076 3160300_02
      --  step 68 expects it)
      for S in R.Session_T loop
         pragma Loop_Invariant (True);
         if Msg (S).N > 0 and then R.Info (S).State = R.Established then
            if Report_Target (S) then
               for T in R.Session_T loop
                  pragma Loop_Invariant (True);
                  if Report_Target (T) then
                     Append (Errors (T), Msg (S));
                  end if;
               end loop;
            else
               Append (Errors (S), Msg (S));
            end if;
            Msg (S) := No_Errors;
         end if;
      end loop;
      --  the safety critical faults of SL and NL (4.4.6.1.6, 4.4.15.1.5),
      --  kept until a session of a report is established
      if Flt.N > 0 and then (for some T in R.Session_T => Report_Target (T))
      then
         for S in R.Session_T loop
            pragma Loop_Invariant (True);
            if Report_Target (S) then
               Append (Errors (S), Flt);
            end if;
         end loop;
         Flt := No_Errors;
      end if;
      --  the balise group errors to the sessions of a report, both RBCs
      --  while connected to both (3.6.5.1.4 l), 3.15.1.3.4); kept while
      --  the supervising session's connection is lost (3.16.4.1), each
      --  one reported once it is set up again
      if Bal.N > 0
        and then (Sv = R.No_Session
                  or else R.Info (R.Session_T (Sv)).State /= R.Connection_Lost)
      then
         for S in R.Session_T loop
            pragma Loop_Invariant (True);
            if Report_Target (S) then
               Append (Errors (S), Bal);
            end if;
         end loop;
         Bal := No_Errors;
      end if;
      for S in R.Session_T loop
         pragma Loop_Invariant (True);
         if ((Due and then (Sv = R.Session_Ref_T (S) or else Also (S)))
             or else Forced (S) or else Errors (S).N > 0
             or else (Repeat_Due and then Watch = Running
                      and then EVC_Ports."=" (Watch_S, S)))
           and then R.Info (S).State = R.Established
         then
            --  5.6.4.2, 5.11.4.1.1: the report of SH or PT watched
            if Due and then Watch = Armed and then Sv = R.Session_Ref_T (S)
            then
               Watch := Running;
               Watch_S := S;
               Watch_At := Ctx.Now_Ms;
               Watch_Reps := 0;
            end if;
            Send_136 (S, Ctx, Errors (S).N > 0, Errors (S).Code (1));
            Pop (Errors (S));
         end if;
      end loop;
      --  not sent: no session established to watch (5.6.4.2)
      if Watch = Armed then
         Watch := Off;
      end if;
      Due := False;
      Repeat_Due := False;
   end Produce;

   procedure Produce_Text_Acks (Ctx : EVC_Radio.Context_T) is
   begin
      for I in 1 .. EVC_Text_Messages.Ack_Report_Count loop
         pragma Loop_Invariant (True);
         declare
            A : constant EVC_Text_Messages.Ack_Report_T :=
              EVC_Text_Messages.Ack_Report (I);
         begin
            for S in R.Session_T loop
               pragma Loop_Invariant (True);
               if R.Info (S).State = R.Established
                 and then R.Info (S).RBC.NID_C = NID_C_T (A.NID_C)
                 and then R.Info (S).RBC.NID_RBC = NID_RBC_T (A.NID_RBC)
                 and then EVC_System_Version.Major (R.Info (S).Version) >= 2
               then
                  Send_136 (S, Ctx, False, 0, Text => True, Text_Id => A.Id);
               end if;
            end loop;
         end;
      end loop;
   end Produce_Text_Acks;

   --  A session with the RIU RIU is being set up, established or its
   --  connection lost: a message 153 can still reach it
   function Lives (RIU : R.RBC_Id_T) return Boolean is
     (for some S in R.Session_T =>
        R.Info (S).State not in R.Idle | R.Terminating
        and then R.Info (S).Peer = ETCS_Catalogue.RIU
        and then R.Info (S).RBC = RIU)
     with Global => R.State;

   --  The areas taken moved to the first places, their order kept
   procedure Compact
     with Global => (In_Out => Areas)
   is
      K : Natural := 0;
   begin
      for I in Area_Index_T loop
         pragma Loop_Invariant (K < I);
         if Areas (I).Taken then
            K := K + 1;
            Areas (K) := Areas (I);
         end if;
      end loop;
      for I in K + 1 .. Max_Areas loop
         pragma Loop_Invariant (True);
         Areas (I) := No_Area;
      end loop;
   end Compact;

   procedure Take_Infill_Area (RIU  : EVC_Radio.RBC_Id_T;
                               NMBG : EVC_Balise_Groups.Identity_T)
   is
      Slot : Area_Index_T := Max_Areas;
   begin
      for I in reverse Area_Index_T loop
         pragma Loop_Invariant (True);
         if not Areas (I).Taken then
            Slot := I;
         end if;
      end loop;
      for I in Area_Index_T loop
         pragma Loop_Invariant (True);
         if Areas (I).Taken and then Areas (I).RIU = RIU
           and then not Areas (I).Started
         then
            Slot := I;
         end if;
      end loop;
      Areas (Slot) :=
        (Taken => True, RIU => RIU, NMBG => NMBG, others => False);
   end Take_Infill_Area;

   procedure Drop_Infill_Area (RIU    : EVC_Radio.RBC_Id_T;
                               Ending : Boolean;
                               Every  : Boolean := False)
     with Refined_Global => (In_Out => Areas)
   is
   begin
      for I in Area_Index_T loop
         pragma Loop_Invariant (True);
         if Areas (I).Taken and then (Every or else Areas (I).RIU = RIU)
         then
            if not Areas (I).Started then
               Areas (I) := No_Area;
            elsif Ending then
               Areas (I).Closing := True;
            end if;
         end if;
      end loop;
      Compact;
   end Drop_Infill_Area;

   --  8.6.11: message 153 to S, the target group NMBG of the area,
   --  Q_INFILL Q, the position report
   procedure Send_153 (S    : R.Session_T;
                       Ctx  : R.Context_T;
                       NMBG : EVC_Balise_Groups.Identity_T;
                       Q    : Q_INFILL_T)
     with Global => (In_Out => (R.State, R.Queue),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, Integrity.State))
   is
      pragma Warnings
        (GNATprove, Off, """W"" is set by ""*"" but not used after*",
         Reason => "the writer of one message is not used after it");
      V  : ETCS_Message.Value_Array := (others => 0);
      W  : Writer_T;
      OK : Boolean;
   begin
      ETCS_Bits.Clear (W);
      V (3) := Unsigned_64 (R.T_Train_At (Ctx.Now_Ms));
      V (4) := Unsigned_64 (R.Engine_Id);
      V (5) := Unsigned_64 (NMBG.NID_C);
      V (6) := Unsigned_64 (NMBG.NID_BG);
      V (7) := Unsigned_64 (Q);
      ETCS_Message.Write_Fields (W, Train_M153, V, OK);
      if OK then
         Put_Position (S, Ctx, W, OK);
      end if;
      if OK then
         ETCS_Message.Finish (W, OK);
      end if;
      if OK then
         declare
            M : constant EVC_Bytes.Byte_Array := ETCS_Bits.Data (W);
         begin
            if EVC_Ports.Valid_RTM (M) then
               R.Send (S, M);
            end if;
         end;
      end if;
   end Send_153;

   --  NMBG is among the groups EVC_Position read (the new LRBG) or
   --  found missed in its last cycle: its window ended (3.16.2.3.1 b)),
   --  or a group the linking chain places beyond it read (a), c): it
   --  was read early or skipped)
   function NMBG_Passed (NMBG : EVC_Balise_Groups.Identity_T) return Boolean
     with Global => (Input => EVC_Position.State)
   is
      C : constant Unsigned_64 := EVC_Balise_Groups.Code (NMBG);
      New_LRBG : Boolean := False;
   begin
      for I in 1 .. EVC_Position.Event_Count loop
         pragma Loop_Invariant (True);
         declare
            E : constant EVC_Position.Event_T := EVC_Position.Event (I);
         begin
            if E.Kind in EVC_Position.New_LRBG | EVC_Position.Missed_Group
              and then E.B2 = EVC_Bytes.Byte_Of (C, 0)
              and then E.B3 = EVC_Bytes.Byte_Of (C, 1)
              and then E.B4 = EVC_Bytes.Byte_Of (C, 2)
            then
               return True;
            end if;
            if E.Kind in EVC_Position.New_LRBG then
               New_LRBG := True;
            end if;
         end;
      end loop;
      return New_LRBG
        and then EVC_Position.Linking_Distance
                   (NMBG, EVC_Position.LRBG.Id).Known;
   end NMBG_Passed;

   --  An area of the same RIU as area I is taken after it
   function Later_Of_RIU (I : Area_Index_T) return Boolean is
     (for some J in Area_Index_T =>
        J > I and then Areas (J).Taken and then Areas (J).RIU = Areas (I).RIU)
     with Global => Areas;

   --  The area I, the first of its RIU: ended once its group is passed,
   --  its entry and exit 153 to the session with its RIU
   procedure Report_Area (I      : Area_Index_T;
                          Ctx    : R.Context_T;
                          Ending : Targets_T)
     with Global => (In_Out => (Areas, R.State, R.Queue),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, Integrity.State))
   is
   begin
      if Areas (I).Started and then not Areas (I).Ended
        and then NMBG_Passed (Areas (I).NMBG)
      then
         Areas (I).Ended := True;
      end if;
      for S in R.Session_T loop
         pragma Loop_Invariant (True);
         if R.Info (S).Peer = ETCS_Catalogue.RIU
           and then R.Info (S).RBC = Areas (I).RIU
         then
            if R.Info (S).State = R.Established and then not Ending (S)
              and then Areas (I).Started and then not Areas (I).Entered
              and then not Areas (I).Closing
            then
               Send_153 (S, Ctx, Areas (I).NMBG, 0);
               Areas (I).Entered := True;
            end if;
            if (R.Info (S).State = R.Established or else Ending (S))
              and then Areas (I).Entered and then Areas (I).Ended
              and then not Areas (I).Exited
            then
               Send_153 (S, Ctx, Areas (I).NMBG, 1);
               Areas (I).Exited := True;
            end if;
         end if;
      end loop;
   end Report_Area;

   procedure Produce_Infill (Ctx     : EVC_Radio.Context_T;
                             Awaited : Awaited_T;
                             Ending  : Targets_T)
   is
   begin
      for I in Area_Index_T loop
         pragma Loop_Invariant (True);
         if Areas (I).Taken and then not Areas (I).Started
           and then (for all J in RIU_Order_Index_T =>
                       Awaited (J) /= Areas (I).RIU)
         then
            Areas (I).Started := True;
         end if;
         if Areas (I).Started and then Lives (Areas (I).RIU) then
            Areas (I).Seen := True;
         end if;
      end loop;
      for I in Area_Index_T loop
         pragma Loop_Invariant (True);
         if Areas (I).Taken
           and then (for all J in Area_Index_T =>
                       (if J < I then not Areas (J).Taken
                          or else Areas (J).RIU /= Areas (I).RIU))
         then
            Report_Area (I, Ctx, Ending);
         end if;
      end loop;
      --  an area is over once exited, dropped, or its session gone (seen
      --  alive, or a later area of its RIU taken): the next of its RIU
      --  follows
      for I in Area_Index_T loop
         pragma Loop_Invariant (True);
         if Areas (I).Taken
           and then (Areas (I).Exited or else Areas (I).Closing
                     or else (Areas (I).Started
                              and then not Lives (Areas (I).RIU)
                              and then (Areas (I).Seen
                                        or else Later_Of_RIU (I))))
         then
            Areas (I) := No_Area;
         end if;
      end loop;
      Compact;
   end Produce_Infill;

   procedure Request
     with Refined_Global => (Output => Due)
   is
   begin
      Due := True;
   end Request;

   procedure Request_Error (S     : EVC_Radio.Session_T;
                            Error : ETCS_Variables.M_ERROR_T)
     with Refined_Global => (In_Out => Msg)
   is
   begin
      Push (Msg (S), Error);
   end Request_Error;

   function Fault_Due return Boolean is (Flt.N > 0)
     with Refined_Global => Flt;

   procedure Take_Fault
     with Refined_Global => (In_Out => Flt)
   is
   begin
      Push (Flt, M_ERROR_Safety_Critical_Fault_Ref);
   end Take_Fault;

   procedure Request_Balise_Errors (In_L2 : Boolean)
     with Refined_Global => (Input  => (EVC_Position.State, EVC_Radio.State),
                             In_Out => Bal)
   is
      use type EVC_Position.Event_Kind_T;
      Sv     : constant R.Session_Ref_T := R.Supervising;
      Found    : Boolean := False;
      Double   : Boolean := False;
      Repos    : Boolean := False;
      Linked   : Boolean := False;
      Unlinked : Boolean := False;
      Impaired : Boolean := False;
      Unsafe   : Boolean := False;
   begin
      for I in 1 .. EVC_Position.Event_Count loop
         pragma Loop_Invariant (True);
         declare
            E : constant EVC_Position.Event_T := EVC_Position.Event (I);
         begin
            --  the reaction to an inconsistent message is reported by its
            --  message error (1 or 2), not as a linking error
            if E.Kind = EVC_Position.Linking_Reaction
              and then E.B3 /= EVC_Position.Cause_Inconsistent
            then
               Found := True;
               Double := Double
                 or else E.B3 = EVC_Position.Cause_Double_Missed;
               Repos := Repos
                 or else E.B3 = EVC_Position.Cause_Double_Repos;
            elsif E.Kind = EVC_Position.Inconsistent_Linked then
               Linked := True;
            elsif E.Kind = EVC_Position.Inconsistent_Unlinked then
               Unlinked := True;
            elsif E.Kind = EVC_Position.Odometer_Accuracy then
               --  the cycle the odometer accuracy reaches a threshold
               --  (B2: 1 impaired, 2 safety threshold)
               Impaired := Impaired or else E.B2 = 1;
               Unsafe := Unsafe or else E.B2 = 2;
            end if;
         end;
      end loop;
      if (Found or else Linked or else Unlinked or else Impaired
          or else Unsafe)
        and then In_L2 and then Sv /= R.No_Session
        and then R.Info (R.Session_T (Sv)).State
                   in R.Established | R.Connection_Lost
      then
         --  3.6.5.1.4 l): each error detected, one report each; decision:
         --  the kinds found in one cycle in this order, a linking error
         --  given by its worst cause, the odometer by its worst threshold
         if Found then
            Push (Bal, (if Repos then M_ERROR_Double_Repositioning_Error_3
                        elsif Double then M_ERROR_Double_Linking_Error_3
                        else M_ERROR_Balise_Group_Linking_Consistency));
         end if;
         if Linked then
            Push (Bal, M_ERROR_Linked_Balise_Group_Message);
         end if;
         if Unlinked then
            Push (Bal, M_ERROR_Unlinked_Balise_Group_Message);
         end if;
         if Unsafe then
            Push (Bal, M_ERROR_Odometer_Accuracy_Monitoring_Safety);
         elsif Impaired then
            Push (Bal, M_ERROR_Odometer_Accuracy_Monitoring_Impairment);
         end if;
      end if;
   end Request_Balise_Errors;

   function Current_Area_RIU return EVC_Radio.RBC_Id_T
     with Refined_Global => Areas
   is
   begin
      for I in Area_Index_T loop
         pragma Loop_Invariant (True);
         if Areas (I).Taken and then Areas (I).Started
           and then not Areas (I).Exited and then not Areas (I).Closing
         then
            return Areas (I).RIU;
         end if;
      end loop;
      return R.No_RBC;
   end Current_Area_RIU;

end EVC_Sessions.Reports;
