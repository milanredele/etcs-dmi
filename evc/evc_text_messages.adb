--  ETCS on-board (EVC)
--  Text messages from the trackside, implementation.

with ETCS_Bits;
with ETCS_Catalogue;
with ETCS_Packet_Index;
with ETCS_Track_Packets.P73;
with ETCS_Track_Packets.P74;
with ETCS_Variables;   use ETCS_Variables;
with EVC_Air_Gap;
with EVC_System_Version;

package body EVC_Text_Messages
  with SPARK_Mode => On,
       Refined_State => (State => (Messages, Next_Id, Outputs, Output_N,
                                   Events, Event_N, Last_Level_Valid,
                                   Last_Level, Pending, Pending_N,
                                   Reports, Report_N, Gap_Until, Freed,
                                   Asked_Last, Request_On, Request_Ms))
is

   No_Mode  : constant := 15;   -- M_MODETEXTDISPLAY: no sub-condition
   No_Level : constant := 4;    -- M_LEVELTEXTDISPLAY: no sub-condition

   type Message_T is record
      Used       : Boolean := False;
      Id         : Unsigned_16 := 0;
      Plain      : Boolean := False;
      Important  : Boolean := False;
      --  Q_TEXTDISPLAY 1: all the sub-conditions
      All_Of     : Boolean := False;
      --  the start sub-conditions
      Has_Start_X : Boolean := False;
      Start_X    : Dist_T := 0;
      Sense      : Sense_T := Plus;
      Start_Mode : Natural range 0 .. 15 := No_Mode;
      Start_Level : Natural range 0 .. 7 := No_Level;
      --  the end sub-conditions
      Has_End_X  : Boolean := False;
      End_X      : Dist_T := 0;
      Has_Time   : Boolean := False;
      Time_Ms    : Natural := 0;
      End_Mode   : Natural range 0 .. 15 := No_Mode;
      End_Level  : Natural range 0 .. 7 := No_Level;
      --  Q_TEXTCONFIRM, Q_CONFTEXTDISPLAY 0 (the acknowledgement ends
      --  the display), Q_TEXTREPORT and NID_TEXTMESSAGE
      Confirm    : Natural range 0 .. 3 := 0;
      Ack_Ends   : Boolean := True;
      Report     : Boolean := False;
      Report_Id  : Natural := 0;
      --  the RBC to report to (3.12.3.5.1)
      Report_C   : Natural range 0 .. 1023 := 0;
      Report_RBC : Natural range 0 .. 16383 := 0;
      Length     : Natural range 0 .. Max_Text := 0;
      Text       : Text_T := (others => 0);
      --  Q_TEXT of a fixed text
      Q_Text     : Natural range 0 .. 255 := 0;
      --  what happened
      Started    : Boolean := False;
      Start_Ms   : Unsigned_64 := 0;
      Shown      : Boolean := False;
      --  started and not ended at once, not sent to the DMI while a text
      --  awaits the driver's acknowledgement (Show_Or_Hold)
      Held       : Boolean := False;
      --  sent, then revoked while a text to be acknowledged is shown
      --  (Show_Or_Hold), and the on-board time of its first sending
      Hidden     : Boolean := False;
      Sent_Ms    : Unsigned_64 := 0;
      Loc_Done   : Boolean := False;
      Time_Done  : Boolean := False;
      Mode_Done  : Boolean := False;
      Level_Done : Boolean := False;
      Ended      : Boolean := False;
      Acked      : Boolean := False;
      Brake_SB   : Boolean := False;
      Brake_EB   : Boolean := False;
      --  a pending text (Take_Radio): 3.8.5.1.5, the rank in its cycle of
      --  its radio message (EVC_Position.Rank_T), Novel: taken since the
      --  last item released from a transition buffer (Next_Message)
      Rank       : EVC_Position.Rank_T := EVC_Position.No_Rank;
      Novel      : Boolean := True;
   end record;

   type Message_Array is array (1 .. Max_Messages) of Message_T;
   type Output_Array is array (1 .. Max_Outputs) of Output_T;
   --  A record of the cycle with the text of its message
   type Recorded_T is record
      E      : Event_T;
      Q_Text : Natural range 0 .. 255 := 0;
      Length : Natural range 0 .. Max_Text := 0;
      Text   : Text_T := (others => 0);
   end record;
   type Event_Array is array (1 .. Max_Events) of Recorded_T;

   --  the elements of the cleared lists: (others => No_X) is built in
   --  place, (others => (others => <>)) in a temporary on the stack
   No_Message : constant Message_T := (others => <>);
   No_Output  : constant Output_T := (others => <>);
   No_Event   : constant Recorded_T := (others => <>);

   Messages : Message_Array;
   Next_Id  : Unsigned_16 := 1;
   Outputs  : Output_Array;
   Output_N : Natural range 0 .. Max_Outputs := 0;
   Events   : Event_Array;
   Event_N  : Natural range 0 .. Max_Events := 0;
   --  the level of the last cycle (the end sub-condition "level")
   --  ERA_ERTMS_015560 5.4.1.9: the next text to be acknowledged is shown
   --  1 s after the current one was acknowledged or revoked; Gap_Until
   --  the on-board time from which one may be sent again, Freed a text
   --  awaiting its acknowledgement removed outside Evaluate (the gap
   --  starts at the next Evaluate)
   Ack_Gap_Ms : constant := 1000;
   Gap_Until  : Unsigned_64 := 0;
   Freed      : Boolean := False;
   --  a mode or a level transition awaited the driver's acknowledgement
   --  in the last cycle (5.4.1.9: its end starts the gap too)
   Asked_Last : Boolean := False;
   --  the protections' brake asks the acknowledgement of its release
   --  (Request_On), since the on-board time Request_Ms: the cycle it
   --  first asked, taken again when it asks after a cycle without
   Request_On : Boolean := False;
   Request_Ms : Unsigned_64 := 0;

   Last_Level_Valid : Boolean := False;
   Last_Level       : Level_T := L0;
   --  3.12.3: the text messages by radio (packets 73 and 74 of
   --  a message the authority half put to EVC_Radio_Info), decoded by
   --  Take_Radio in step 3 of the cycle (the table is emptied before the
   --  procedures run) and stored by the next Evaluate after the groups:
   --  storing may replace a message, and the outputs of a cycle start in
   --  Evaluate. An engineering constant; one more in a cycle is dropped
   Max_Pending : constant := 4;
   type Pending_Array is array (1 .. Max_Pending) of Message_T;
   Pending   : Pending_Array;
   Pending_N : Natural range 0 .. Max_Pending := 0;
   type Report_Array is array (1 .. Max_Events) of Ack_Report_T;
   Reports  : Report_Array := (others => (others => <>));
   Report_N : Natural range 0 .. Max_Events := 0;

   --  Queries

   function Ack_Report_Count return Natural is (Report_N)
     with Refined_Global => Report_N;
   function Ack_Report (I : Positive) return Ack_Report_T is (Reports (I))
     with Refined_Global => (Input => Reports, Proof_In => Report_N);

   function Output_Count return Natural is (Output_N)
     with Refined_Global => Output_N;
   function Output (I : Positive) return Output_T is (Outputs (I))
     with Refined_Global => (Input => Outputs, Proof_In => Output_N);

   function Service_Brake return Boolean is
     (for some I in Messages'Range =>
        Messages (I).Used and then Messages (I).Brake_SB)
     with Refined_Global => Messages;

   function Service_Brakes return Slot_Brakes_T
     with Refined_Global => Messages,
          Refined_Post =>
            (for all I in Slot_T =>
               Service_Brakes'Result (I)
                 = (Messages (I).Used and then Messages (I).Brake_SB))
   is
      R : Slot_Brakes_T := (others => False);
   begin
      for I in Slot_T loop
         R (I) := Messages (I).Used and then Messages (I).Brake_SB;
         pragma Loop_Invariant
           (for all J in 1 .. I =>
              R (J) = (Messages (J).Used and then Messages (J).Brake_SB));
      end loop;
      return R;
   end Service_Brakes;

   function Emergency_Brake return Boolean is
     (for some I in Messages'Range =>
        Messages (I).Used and then Messages (I).Brake_EB)
     with Refined_Global => Messages;

   function Displayed return Natural
     with Refined_Global => Messages
   is
      N : Natural range 0 .. Max_Messages := 0;
   begin
      for I in Messages'Range loop
         pragma Loop_Invariant (N < I);
         if Messages (I).Used and then Messages (I).Shown then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Displayed;

   function Shown (Slot : Positive) return Boolean is
     (Messages (Slot).Used and then Messages (Slot).Shown)
     with Refined_Global => Messages;

   function Shown_Ms (Slot : Positive) return Unsigned_64 is
     (Messages (Slot).Start_Ms)
     with Refined_Global => Messages;

   function Event_Count return Natural is (Event_N)
     with Refined_Global => Event_N;
   function Event (I : Positive) return Event_T is (Events (I).E)
     with Refined_Global => (Input => Events, Proof_In => Event_N);

   function Event_Q_Text (I : Positive) return Natural is
     (Events (I).Q_Text)
     with Refined_Global => (Input => Events, Proof_In => Event_N);

   function Event_Length (I : Positive) return Natural is
     (Events (I).Length)
     with Refined_Global => (Input => Events, Proof_In => Event_N);

   procedure Event_Text (I : Positive; Text : out Text_T)
     with Refined_Global => (Input => Events, Proof_In => Event_N)
   is
   begin
      Text := Events (I).Text;
   end Event_Text;

   --  Helpers

   procedure Record_Event (Kind : Natural; M : Message_T)
     with Global => (In_Out => (Events, Event_N))
   is
   begin
      if Event_N < Max_Events then
         Event_N := Event_N + 1;
         Events (Event_N) :=
           (E      => (Kind => Unsigned_8 (Kind mod 256),
                       B3   => Unsigned_8 (M.Id mod 256),
                       B4   => (if M.Plain then 1 else 0)),
            Q_Text => M.Q_Text,
            Length => (if M.Plain then M.Length else 0),
            Text   => M.Text);
      end if;
   end Record_Event;

   procedure Put_Output (O : Output_T)
     with Global => (In_Out => (Outputs, Output_N))
   is
   begin
      if Output_N < Max_Outputs then
         Output_N := Output_N + 1;
         Outputs (Output_N) := O;
      end if;
   end Put_Output;

   --  M_MODETEXTDISPLAY (7.5.1.73) names Mode
   function Names (Code : Natural; Mode : Mode_T) return Boolean is
     (case Code is
         when 0  => Mode = M_FS,
         when 1  => Mode = M_OS,
         when 2  => Mode = M_SR,
         when 3  => Mode = M_AD,
         when 4  => Mode = M_UN,
         when 5  => Mode = M_SM,
         when 6  => Mode = M_SB,
         when 7  => Mode = M_TR,
         when 8  => Mode = M_PT,
         when 12 => Mode = M_LS,
         when 14 => Mode = M_RV,
         when others => False);

   --  M_LEVELTEXTDISPLAY (7.5.1.66) names the level
   function Names_Level (Code : Natural; Valid : Boolean; Level : Level_T)
     return Boolean
   is (Valid
       and then (case Code is
                    when 0      => Level = L0,
                    when 1      => Level = NTC,
                    when 2      => Level = L1,
                    when 3      => Level = L2,
                    when others => False));

   --  Remove message I: from the DMI when it was shown
   procedure Remove (I : Positive)
     with Global => (In_Out => (Messages, Outputs, Output_N, Events,
                                Event_N, Freed)),
          Pre => I <= Max_Messages
   is
   begin
      if Messages (I).Used and then Messages (I).Shown then
         Put_Output ((Kind => Remove, Id => Messages (I).Id, others => <>));
         Record_Event (Event_Removed, Messages (I));
         --  revoked while awaiting the acknowledgement (5.4.1.9)
         if Messages (I).Confirm /= 0 and then not Messages (I).Acked then
            Freed := True;
         end if;
      end if;
      Messages (I) := (others => <>);
   end Remove;

   --  Reception

   --  How long ago message Id was received: the identifiers are given in
   --  the order of reception (1 .. 16#7FFF#, then 1 again; the slots are
   --  reused, so their order is not that of reception), the older the
   --  farther behind Next_Id
   function Age (Id : Unsigned_16) return Natural is
     ((Natural (Next_Id) + 16#7FFF# - Natural (Id)) mod 16#7FFF#)
     with Global => Next_Id;

   --  The oldest message that may give way to a new one when no slot is
   --  free (Shown False: those not displayed yet, but for one held to be
   --  acknowledged; True: those displayed and not waiting for the
   --  driver's acknowledgement), 0 for none
   function Oldest (Shown : Boolean) return Natural
     with Global => (Messages, Next_Id),
          Post => Oldest'Result <= Max_Messages
   is
      Slot : Natural range 0 .. Max_Messages := 0;
   begin
      for I in Messages'Range loop
         pragma Loop_Invariant (Slot < I);
         if Messages (I).Used and then Messages (I).Shown = Shown
           and then (Messages (I).Confirm = 0
                     or else (if Shown then Messages (I).Acked
                              else not Messages (I).Held))
           and then (Slot = 0
                     or else Age (Messages (I).Id) > Age (Messages (Slot).Id))
         then
            Slot := I;
         end if;
      end loop;
      return Slot;
   end Oldest;

   --  A message decoded, its common part: Q_SCALE, the location
   --  reference of the group (frame position of its origin T at offset
   --  0) and the sense of its distances
   --  @req 4.8.3.1.1 Table-footnote [12]
   procedure Store (New_M : Message_T)
     with Global => (In_Out => (Messages, Next_Id, Outputs, Output_N,
                                Events, Event_N, Freed))
   is
      Slot : Natural := 0;
      M    : Message_T := New_M;
   begin
      --  3.12.3.5.3: a message with a request to report the
      --  acknowledgement and the identifier of one not acknowledged yet
      if M.Report then
         for I in Messages'Range loop
            --  not unrolled by the proof, nothing needed after the loop
            pragma Loop_Invariant (True);
            if Messages (I).Used and then Messages (I).Report
              and then Messages (I).Report_Id = M.Report_Id
              and then not Messages (I).Acked
            then
               Record_Event (Event_Rejected, M);
               return;
            end if;
         end loop;
      end if;
      for I in Messages'Range loop
         --  no free slot before I: an index or 0 after the loop
         pragma Loop_Invariant (Slot = 0);
         if not Messages (I).Used then
            Slot := I;
            exit;
         end if;
      end loop;
      if Slot = 0 then
         --  No room. 3.12.3 sets no number of messages to keep, so what
         --  gives way is ours: the oldest message not displayed yet, else
         --  the oldest displayed one not waiting for the driver's
         --  acknowledgement. One waiting for it stays displayed with its
         --  brake (3.12.3.4.7.1) and its report (3.12.3.5.2): with eight
         --  of them, the new message is refused.
         Slot := Oldest (Shown => False);
         if Slot = 0 then
            Slot := Oldest (Shown => True);
         end if;
         if Slot = 0 then
            Record_Event (Event_Rejected, M);
            return;
         end if;
         Remove (Slot);
      end if;
      M.Used := True;
      M.Id := Next_Id;
      Next_Id := (if Next_Id >= 16#7FFF# then 1 else Next_Id + 1);
      Messages (Slot) := M;
   end Store;

   --  The conditions common to packets 73 and 74
   procedure Conditions
     (M        : in out Message_T;
      X0       : Dist_T;
      S        : Sense_T;
      Scale    : Natural;
      Class    : Q_TEXTCLASS_T;
      Display  : Q_TEXTDISPLAY_T;
      D        : D_TEXTDISPLAY_T;
      Mode_1   : M_MODETEXTDISPLAY_T;
      Level_1  : M_LEVELTEXTDISPLAY_T;
      L        : L_TEXTDISPLAY_T;
      T        : T_TEXTDISPLAY_T;
      Mode_2   : M_MODETEXTDISPLAY_T;
      Level_2  : M_LEVELTEXTDISPLAY_T;
      Confirm  : Q_TEXTCONFIRM_T;
      Conf     : Q_CONFTEXTDISPLAY_T;
      Report   : Q_TEXTREPORT_T;
      Id       : NID_TEXTMESSAGE_T)
     with Pre => Scale <= 2
   is
      Start : constant Length_T :=
        (if D = D_TEXTDISPLAY_No_Location_Sub_Condition then 0
         else Scaled (Natural (D), Scale));
   begin
      M.Important := Class = 1;
      M.All_Of := Display = 1;
      M.Sense := S;
      M.Has_Start_X := D /= D_TEXTDISPLAY_No_Location_Sub_Condition;
      M.Start_X := Advance (X0, S, Start);
      M.Start_Mode := Natural (Mode_1);
      M.Start_Level := Natural (Level_1);
      M.Has_End_X := L /= L_TEXTDISPLAY_No_Location_Sub_Condition;
      if M.Has_End_X then
         --  3.12.3.4.6: from the start location
         M.End_X := Advance (M.Start_X, S, Scaled (Natural (L), Scale));
      end if;
      M.Has_Time := T /= T_TEXTDISPLAY_No_Time_Sub_Condition;
      M.Time_Ms := (if M.Has_Time then Natural (T) * 1_000 else 0);
      M.End_Mode := Natural (Mode_2);
      M.End_Level := Natural (Level_2);
      M.Confirm := Natural (Confirm);
      M.Ack_Ends := Confirm = 0 or else Conf = 0;
      M.Report := Confirm /= 0 and then Report = 1;
      M.Report_Id := Natural (Id);
   end Conditions;

   subtype Reader_T is ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);

   --  The fixed texts of Q_TEXT (7.5.1.136), English
   LX_Text  : constant String := "Level crossing not protected";
   Ack_Text : constant String := "Acknowledgement";

   procedure Put_Text (M : in out Message_T; S : String)
     with Pre => S'Length <= Max_Text
   is
      N : Natural range 0 .. Max_Text := 0;
   begin
      for I in S'Range loop
         pragma Loop_Invariant (N = I - S'First);
         N := N + 1;
         M.Text (N) := Character'Pos (S (I));
      end loop;
      M.Length := N;
   end Put_Text;

   --  3.12.3.1: packet 73 (Plain) or 74, opened in R, into M with its
   --  conditions referred to the frame position X0 along S; not OK when
   --  the packet does not decode or carries a spare value. Layout and
   --  Old_Coding: the layout of its index entry and whether its levels
   --  are in the coding before 4.0.0 (EVC_Air_Gap.Decode_73)
   procedure Decode (Plain      : Boolean;
                     Layout     : ETCS_Catalogue.Layout_T;
                     Old_Coding : Boolean;
                     R          : in out Reader_T;
                     X0    : Dist_T;
                     S     : Sense_T;
                     M     : out Message_T;
                     OK    : out Boolean)
     with Global => null
   is
   begin
      M := No_Message;
      if Plain then
         declare
            X : ETCS_Track_Packets.P73.Packet_T;
         begin
            EVC_Air_Gap.Decode_73 (R, Layout, Old_Coding, X, OK);
            OK := OK and then X.Q_SCALE <= 2;
            if OK then
               Conditions
                 (M, X0, S, Natural (X.Q_SCALE),
                  X.Q_TEXTCLASS, X.Q_TEXTDISPLAY,
                  X.D_TEXTDISPLAY, X.M_MODETEXTDISPLAY,
                  X.M_LEVELTEXTDISPLAY, X.L_TEXTDISPLAY,
                  X.T_TEXTDISPLAY, X.M_MODETEXTDISPLAY_2,
                  X.M_LEVELTEXTDISPLAY_2, X.Q_TEXTCONFIRM,
                  X.Q_CONFTEXTDISPLAY, X.Q_TEXTREPORT,
                  X.NID_TEXTMESSAGE);
               M.Report_C := Natural (X.NID_C);
               M.Report_RBC := Natural (X.NID_RBC);
               M.Plain := True;
               M.Length := Natural (X.L_TEXT);
               for K in 1 .. Natural (X.L_TEXT) loop
                  M.Text (K) := Byte (X.X_TEXT_List (K));
               end loop;
            end if;
         end;
      else
         declare
            X : ETCS_Track_Packets.P74.Packet_T;
         begin
            EVC_Air_Gap.Decode_74 (R, Layout, Old_Coding, X, OK);
            OK := OK and then X.Q_SCALE <= 2 and then X.Q_TEXT <= 1;
            if OK then
               Conditions
                 (M, X0, S, Natural (X.Q_SCALE),
                  X.Q_TEXTCLASS, X.Q_TEXTDISPLAY,
                  X.D_TEXTDISPLAY, X.M_MODETEXTDISPLAY,
                  X.M_LEVELTEXTDISPLAY, X.L_TEXTDISPLAY,
                  X.T_TEXTDISPLAY, X.M_MODETEXTDISPLAY_2,
                  X.M_LEVELTEXTDISPLAY_2, X.Q_TEXTCONFIRM,
                  X.Q_CONFTEXTDISPLAY, X.Q_TEXTREPORT,
                  X.NID_TEXTMESSAGE);
               M.Report_C := Natural (X.NID_C);
               M.Report_RBC := Natural (X.NID_RBC);
               M.Plain := False;
               M.Q_Text := Natural (X.Q_TEXT);
               Put_Text (M, (if X.Q_TEXT = 0 then LX_Text else Ack_Text));
            end if;
         end;
      end if;
   end Decode;

   --  6.5.2.3.10.1: the levels of a text in a telegram of X = 2 are in
   --  the coding before 4.0.0 (EVC_Air_Gap.Level_Text_Of), by the
   --  M_VERSION of its telegram (those of a radio message by its slot,
   --  Take_Radio)
   --  The location reference of a group taken is the frame position of
   --  its anchor (EVC_Location.Anchor_T.X): the origin of the group in
   --  EVC_Origins is released in the cycle when no store of the stored
   --  information refers to it, and the text messages keep frame
   --  positions of their own
   procedure Take_Groups
     with Global => (Input  => EVC_Position.State,
                     In_Out => (Messages, Next_Id, Outputs, Output_N,
                                Events, Event_N, Freed))
   is
      use type ETCS_Catalogue.Packet_Kind_T;
   begin
      for G in 1 .. EVC_Position.Taken_Count loop
         declare
            Tk : constant EVC_Position.Taken_T := EVC_Position.Taken (G);
            X0 : constant Dist_T := Tk.Group.X;
         begin
            for J in Tk.First .. Tk.First + Tk.Count - 1 loop
               for P in 1 .. EVC_Position.Taken_Packet_Count (J) loop
                  declare
                     E  : constant ETCS_Packet_Index.Entry_T :=
                       EVC_Position.Taken_Entry (J, P);
                     pragma Warnings
                       (GNATprove, Off,
                        """R"" is set by ""Decode"" but not used after*",
                        Reason => "the reader of one packet");
                     R  : Reader_T;
                     OK : Boolean;
                     M  : Message_T;
                  begin
                     if E.Kind in ETCS_Catalogue.Track_P73
                                        | ETCS_Catalogue.Track_P74
                       and then EVC_Position.Valid_For
                                  (E.Q_DIR, Tk.Group.Orientation, Tk.T)
                     then
                        EVC_Position.Open_Taken_Packet (J, P, R);
                        Decode (E.Kind = ETCS_Catalogue.Track_P73,
                                E.Layout,
                                EVC_System_Version.Major
                                  (EVC_Position.Taken_Version (J)) = 2,
                                R, X0, Tk.S, M, OK);
                        if OK then
                           Store (M);
                        end if;
                     end if;
                  end;
               end loop;
            end loop;
         end;
      end loop;
   end Take_Groups;

   --  The text messages by radio of Take_Radio (their acceptance judged
   --  with their message, 4.8), then those of the groups when Taken (4.8)
   procedure Take_All (Taken : Boolean)
     with Global => (Input  => (EVC_Position.State, Pending),
                     In_Out => (Messages, Next_Id, Outputs, Output_N,
                                Events, Event_N, Pending_N, Freed))
   is
   begin
      for I in 1 .. Pending_N loop
         pragma Loop_Invariant (True);
         Store (Pending (I));
      end loop;
      Pending_N := 0;
      if Taken then
         Take_Groups;
      end if;
   end Take_All;

   --  3.12.3, 3.6.2.2.2 c): the packets 73 and 74 of the radio
   --  messages of the cycle, valid for the train (3.6.3.1.3), their levels
   --  in the coding of an RBC of 2.0 to 2.3 by the message's slot
   --  (6.5.2.3.9.2), referred to
   --  the estimated position of the LRBG their message names (its origin
   --  in EVC_Origins), kept until the next Evaluate stores them. Without
   --  an origin (the LRBG "unknown", 3.6.2.2.2.3) a text needs no
   --  position when it uses no location sub-condition (3.12.3.4.3.1.3,
   --  .4): decision: taken then, valid for both directions only
   --  (3.6.3.1.4: the train orientation cannot be referred to the LRBG);
   --  any other packet of such a message is not taken (the stored
   --  information records it)
   --  @req 3.6.3.1.4
   procedure Take_Radio (First : Positive := 1; Accepted : Boolean := True)
     with Refined_Global => (Input  => (EVC_Radio_Info.State,
                                        EVC_Origins.State,
                                        EVC_Position.State),
                             In_Out => (Pending, Pending_N))
   is
      use type ETCS_Catalogue.Packet_Kind_T;
   begin
      if not Accepted then
         return;
      end if;
      for I in First .. EVC_Radio_Info.Count loop
         pragma Loop_Invariant (True);
         declare
            Sl : constant EVC_Radio_Info.Slot_T := EVC_Radio_Info.Slot (I);
            Located : constant Boolean :=
              Sl.Origin /= 0 and then EVC_Origins.Get (Sl.Origin).Used;
            X0 : constant Dist_T :=
              (if Located then EVC_Origins.Get (Sl.Origin).Est.Ref.X else 0);
         begin
            for P in 1 .. EVC_Radio_Info.Packet_Count (I) loop
               pragma Loop_Invariant (True);
               declare
                  E  : constant ETCS_Packet_Index.Entry_T :=
                    EVC_Radio_Info.Packet_Entry (I, P);
                  pragma Warnings
                    (GNATprove, Off,
                     """R"" is set by ""Decode"" but not used after*",
                     Reason => "the reader of one packet");
                  R  : Reader_T;
                  OK : Boolean;
                  M  : Message_T;
               begin
                  if E.Kind in ETCS_Catalogue.Track_P73
                             | ETCS_Catalogue.Track_P74
                    and then EVC_Position.Valid_For (E.Q_DIR, Sl.G, Sl.T)
                    and then Pending_N < Max_Pending
                  then
                     EVC_Radio_Info.Open_Packet (I, P, R);
                     Decode (E.Kind = ETCS_Catalogue.Track_P73, E.Layout,
                             Sl.Old_Level_Coding, R, X0, Sl.S, M, OK);
                     if OK and then (Located
                                     or else not (M.Has_Start_X
                                                  or else M.Has_End_X))
                     then
                        M.Rank := EVC_Position.Radio_Rank (I);
                        M.Novel := True;
                        Pending_N := Pending_N + 1;
                        Pending (Pending_N) := M;
                     end if;
                  end if;
               end;
            end loop;
         end;
      end loop;
   end Take_Radio;

   --  Clear, Evaluate, Mode_Changed

   procedure Clear is
   begin
      Messages := (others => No_Message);
      Next_Id := 1;
      Outputs := (others => No_Output);
      Output_N := 0;
      Events := (others => No_Event);
      Event_N := 0;
      Last_Level_Valid := False;
      Last_Level := L0;
      Gap_Until := 0;
      Freed := False;
      Asked_Last := False;
      Request_On := False;
      Request_Ms := 0;
      Pending := (others => No_Message);
      Pending_N := 0;
      Reports := (others => (others => <>));
      Report_N := 0;
   end Clear;

   --  3.12.3.5.2: the report of the driver's acknowledgement of M to
   --  the RBC of its request, when it requests one
   procedure Add_Report (M : Message_T)
     with Global => (In_Out => (Reports, Report_N))
   is
   begin
      if M.Report and then Report_N < Max_Events then
         Report_N := Report_N + 1;
         Reports (Report_N) :=
           (Id      => M.Report_Id mod 256,
            NID_C   => M.Report_C,
            NID_RBC => M.Report_RBC);
      end if;
   end Add_Report;

   function Flags_Of (M : Message_T) return Byte is

     ((if M.Confirm /= 0 and then not M.Acked then 1 else 0)
      or (if M.Important then 2 else 0)
      or (if M.Plain then 4 else 0));

   function Shown_Output (Slot : Positive) return Output_T is
     ((Kind   => Show,
       Id     => Messages (Slot).Id,
       Flags  => (if Messages (Slot).Acked
                  then Flags_Of (Messages (Slot)) and not 1
                  else Flags_Of (Messages (Slot))),
       Length => Messages (Slot).Length,
       Text   => Messages (Slot).Text,
       Again  => False,
       At_Ms  => 0))
     with Refined_Global => Messages;

   --  The end condition of a started message in this cycle (3.12.3.4.3,
   --  3.12.3.4.3.1.2, 3.12.3.4.3.1.4): the sub-conditions fulfilled so
   --  far and whether one or all of them end the display. Level_Left:
   --  a transition from the level of the last cycle executed
   --  @req A.3.5.1 3rd bullet
   procedure End_Condition (M          : in out Message_T;
                            Est_Front  : Dist_T;
                            Now_Ms     : Unsigned_64;
                            Level_Left : Boolean)
     with Global => (Input => (Last_Level_Valid, Last_Level))
   is
      Used : constant Boolean :=
        M.Has_End_X or else M.Has_Time
        or else M.End_Mode /= No_Mode
        or else M.End_Level /= No_Level;
   begin
      if M.Has_End_X
        and then Along (M.Sense, Est_Front) >= Along (M.Sense, M.End_X)
      then
         M.Loc_Done := True;
      end if;
      if M.Has_Time and then Now_Ms >= M.Start_Ms
        and then Now_Ms - M.Start_Ms >= Unsigned_64 (M.Time_Ms)
      then
         M.Time_Done := True;
      end if;
      if M.End_Level /= No_Level and then Level_Left
        and then Names_Level (M.End_Level, Last_Level_Valid, Last_Level)
      then
         M.Level_Done := True;
      end if;
      --  3.12.3.4.3, decision: "mode" and "level" are fulfilled by the
      --  transition from them only, also when the on-board is in another
      --  mode or level at the start (SUBSET-076 3111200_01 step 57 shows
      --  such a text, 3120300_06 step 55 does not)
      if Used then
         if M.All_Of then
            M.Ended :=
              (M.Loc_Done or else not M.Has_End_X)
              and then (M.Time_Done or else not M.Has_Time)
              and then (M.Mode_Done or else M.End_Mode = No_Mode)
              and then (M.Level_Done or else M.End_Level = No_Level);
         else
            M.Ended := M.Loc_Done or else M.Time_Done
                       or else M.Mode_Done or else M.Level_Done;
         end if;
      end if;
   end End_Condition;

   --  M awaits the driver's acknowledgement, or will once sent; one
   --  acknowledged is managed as a text without acknowledgement (DMI
   --  8.2.3.4.8 c)
   function To_Ack (M : Message_T) return Boolean is
     (M.Confirm /= 0 and then not M.Acked);

   function Ack_Awaited return Boolean is
     (for some J in Messages'Range =>
        Messages (J).Used and then To_Ack (Messages (J))
        and then (Messages (J).Held or else Messages (J).Shown)
        and then (not Request_On
                  or else Messages (J).Start_Ms <= Request_Ms))
     with Refined_Global => (Messages, Request_On, Request_Ms);

   --  Whether the started text M of the slot I waits before it is sent:
   --  one to be acknowledged while another acknowledgement (a mode, a
   --  level transition, a status message, a brake's release) is asked
   --  (Asked) and during the 1 s after it or a
   --  text was acknowledged or revoked, while another awaits its
   --  acknowledgement or while one started before it waits (DMI 5.4.1.9:
   --  a FIFO by the starts, then the slots; 5.4.1.9.1: the mode and the
   --  level first); one without acknowledgement while a text to be
   --  acknowledged awaits it or waits (DMI 5.4.1.10)
   function Waits (I      : Positive;
                   M      : Message_T;
                   Now_Ms : Unsigned_64;
                   Asked  : Boolean) return Boolean
   is
     ((To_Ack (M) and then (Asked or else Now_Ms < Gap_Until))
      or else
        (for some J in Messages'Range =>
           J /= I and then Messages (J).Used
           and then To_Ack (Messages (J))
           and then (Messages (J).Shown
                     or else
                       (Messages (J).Held
                        and then (not To_Ack (M)
                                  or else Messages (J).Start_Ms < M.Start_Ms
                                  or else (Messages (J).Start_Ms = M.Start_Ms
                                           and then J < I))))))
     with Global => (Messages, Gap_Until);

   --  Decision: the on-board sends a text to the DMI, and records its
   --  display (SUBSET-027 4.3.1.1, records 16 and 18), when the driver is
   --  shown it, so a text that waits (Waits) is held, not sent: the DMI
   --  has no text to hide behind the one to be acknowledged. Decision: a
   --  text to be acknowledged is shown alone (DMI 8.2.3.4.8 a), so the
   --  on-board revokes the texts shown without acknowledgement when it
   --  sends one (records 17 and 19) and sends them again, with the hour
   --  of their first sending, once none awaits the driver (5.4.1.10,
   --  records 16 and 18): the DMI never hides a text on its own
   --  @req 3.12.3.4.4, 3.12.3.4.7.1
   procedure Show_Or_Hold (I      : Positive;
                           M      : in out Message_T;
                           Now_Ms : Unsigned_64;
                           Asked  : Boolean)
     with Global => (Input  => Gap_Until,
                     In_Out => (Messages, Outputs, Output_N, Events,
                                Event_N)),
          Pre => I <= Max_Messages
   is
   begin
      if Waits (I, M, Now_Ms, Asked) then
         M.Held := True;
      else
         if To_Ack (M) then
            for J in Messages'Range loop
               pragma Loop_Invariant (True);
               if J /= I and then Messages (J).Used
                 and then Messages (J).Shown
                 and then not To_Ack (Messages (J))
               then
                  Put_Output ((Kind => Remove, Id => Messages (J).Id,
                               others => <>));
                  Record_Event (Event_Removed, Messages (J));
                  Messages (J).Shown := False;
                  Messages (J).Held := True;
                  Messages (J).Hidden := True;
               end if;
            end loop;
         end if;
         M.Held := False;
         M.Shown := True;
         declare
            O : Output_T :=
              (Kind   => Show,
               Id     => M.Id,
               Flags  => Flags_Of (M),
               Length => M.Length,
               Text   => M.Text,
               Again  => M.Hidden,
               At_Ms  => (if M.Hidden then M.Sent_Ms else Now_Ms));
         begin
            O.Length := M.Length;
            Put_Output (O);
         end;
         if not M.Hidden then
            M.Sent_Ms := Now_Ms;
         end if;
         M.Hidden := False;
         Record_Event (Event_Displayed, M);
      end if;
   end Show_Or_Hold;

   --  The moment the protections' brake began to ask its release
   procedure Note_Request (Request : Boolean; Now_Ms : Unsigned_64)
     with Global => (In_Out => (Request_On, Request_Ms))
   is
   begin
      if not Request then
         Request_On := False;
      elsif not Request_On then
         Request_On := True;
         Request_Ms := Now_Ms;
      end if;
   end Note_Request;

   procedure Evaluate (Mode        : Mode_T;
                       Level_Valid : Boolean;
                       Level       : Level_T;
                       Est_Front   : Dist_T;
                       Now_Ms      : Unsigned_64;
                       Taken       : Boolean := True;
                       Asked       : Boolean := False;
                      Request     : Boolean := False;
                      Ack_Always  : Boolean := False)
   is
      Level_Left : constant Boolean :=
        Last_Level_Valid
        and then (not Level_Valid or else Level /= Last_Level);
   begin
      Output_N := 0;
      Event_N := 0;
      Report_N := 0;
      Note_Request (Request, Now_Ms);
      Take_All (Taken);
      if Freed or else (Asked_Last and then not Asked) then
         Gap_Until := Now_Ms + Ack_Gap_Ms;
         Freed := False;
      end if;
      Asked_Last := Asked;

      for I in Messages'Range loop
         declare
            M : Message_T := Messages (I);
         begin
            if M.Used then
               --  the driver's acknowledgement (3.12.3.4.3.2, 3.14.1.7.5)
               if M.Shown and then M.Confirm /= 0 and then not M.Acked
                 and then EVC_Driver_Requests.Text_Acknowledged (M.Id)
               then
                  M.Acked := True;
                  Gap_Until := Now_Ms + Ack_Gap_Ms;
                  M.Brake_SB := False;
                  M.Brake_EB := False;
                  Record_Event (Event_Acknowledged, M);
                  Add_Report (M);
               end if;

               --  the start condition (3.12.3.4.2, 3.12.3.4.3.1.1, .3)
               if not M.Started then
                  declare
                     Loc   : constant Boolean :=
                       M.Has_Start_X
                       and then Along (M.Sense, Est_Front)
                                >= Along (M.Sense, M.Start_X);
                     Md    : constant Boolean :=
                       M.Start_Mode /= No_Mode
                       and then Names (M.Start_Mode, Mode);
                     Lv    : constant Boolean :=
                       M.Start_Level /= No_Level
                       and then Names_Level (M.Start_Level, Level_Valid,
                                             Level);
                     Any_Used : constant Boolean :=
                       M.Has_Start_X or else M.Start_Mode /= No_Mode
                       or else M.Start_Level /= No_Level;
                  begin
                     if not Any_Used then
                        M.Started := True;
                     elsif M.All_Of then
                        M.Started :=
                          (Loc or else not M.Has_Start_X)
                          and then (Md or else M.Start_Mode = No_Mode)
                          and then (Lv or else M.Start_Level = No_Level);
                     else
                        M.Started := Loc or else Md or else Lv;
                     end if;
                     if M.Started then
                        M.Start_Ms := Now_Ms;
                     end if;
                  end;
               end if;

               --  the end condition (3.12.3.4.3, 3.12.3.4.3.1.2, .4),
               --  evaluated as soon as the start one is fulfilled
               if M.Started and then not M.Ended then
                  End_Condition (M, Est_Front, Now_Ms, Level_Left);
                  --  3.12.3.4.4: no display when ended at once; a text held
                  --  without acknowledgement and ended is not shown either
                  --  (DMI 5.4.1.10); one held to be acknowledged stays
                  --  until acknowledged (3.12.3.4.7.1)
                  if M.Ended and then not M.Shown
                    and then (not M.Held or else not To_Ack (M))
                  then
                     M := (others => <>);
                  end if;
                  --  3.12.3.4.7: the brake when the end comes before the
                  --  acknowledgement
                  if M.Used and then M.Ended and then M.Confirm >= 2
                    and then not M.Acked
                    and then not (M.Brake_SB or else M.Brake_EB)
                  then
                     M.Brake_SB := M.Confirm = 2;
                     M.Brake_EB := M.Confirm = 3;
                     Record_Event (Event_Brake, M);
                  end if;
               end if;
               if M.Used and then M.Started and then not M.Shown then
                  Show_Or_Hold (I, M, Now_Ms, Asked);
               end if;
               Messages (I) := M;

               --  the end of the display: the end condition, and the
               --  acknowledgement asked (3.12.3.4.7.1), or the
               --  acknowledgement alone (3.12.3.4.3.2 a), with X = 1 always
               --  (6.6.2.1.1)
               if M.Used and then M.Shown
                 and then ((M.Ended and then (M.Confirm = 0 or else M.Acked))
                           or else (M.Acked
                                    and then (M.Ack_Ends or else Ack_Always)))
               then
                  Remove (I);
               end if;
            end if;
         end;
      end loop;
      Last_Level_Valid := Level_Valid;
      Last_Level := Level;
   end Evaluate;

   procedure Mode_Changed (From, To : Mode_T) is
   begin
      for I in Messages'Range loop
         --  not unrolled by the proof, nothing needed after the loop
         pragma Loop_Invariant (True);
         if Messages (I).Used then
            --  4.10: deleted (and 4.12: their brake revoked)
            if To in M_NP | M_SB | M_PS | M_SH | M_SL | M_NL | M_SN then
               Remove (I);
            else
               --  the end sub-condition "mode": a transition from it
               if Messages (I).Started
                 and then Messages (I).End_Mode /= No_Mode
                 and then Names (Messages (I).End_Mode, From)
               then
                  Messages (I).Mode_Done := True;
               end if;
            end if;
         end if;
      end loop;
   end Mode_Changed;

   procedure Delete_Beyond (X : Dist_T) is
   begin
      for I in Messages'Range loop
         --  not unrolled by the proof, nothing needed after the loop
         pragma Loop_Invariant (True);
         if Messages (I).Used
           and then Messages (I).Has_Start_X
           and then Along (Messages (I).Sense, Messages (I).Start_X)
                    > Along (Messages (I).Sense, X)
         then
            Remove (I);
         end if;
      end loop;
   end Delete_Beyond;

   procedure Next_Message is
   begin
      for I in 1 .. Pending_N loop
         pragma Loop_Invariant (True);
         Pending (I).Novel := False;
      end loop;
   end Next_Message;

   procedure Delete_Pending_Beyond (X : Dist_T; From : EVC_Position.Rank_T)
   is
      N : Natural range 0 .. Max_Pending := 0;
   begin
      for I in 1 .. Pending_N loop
         pragma Loop_Invariant (N < I);
         if Pending (I).Has_Start_X
           and then Along (Pending (I).Sense, Pending (I).Start_X)
                    > Along (Pending (I).Sense, X)
           and then not (Pending (I).Novel
                         and then (From = EVC_Position.No_Rank
                                   or else Pending (I).Rank
                                             = EVC_Position.No_Rank
                                   or else Pending (I).Rank >= From))
         then
            null;
         else
            N := N + 1;
            Pending (N) := Pending (I);
         end if;
      end loop;
      Pending (N + 1 .. Max_Pending) := (others => No_Message);
      Pending_N := N;
   end Delete_Pending_Beyond;

end EVC_Text_Messages;
