--  ETCS on-board (EVC)
--  The main of the runner of the SUBSET-076 test sequences against the on-board (host
--  only). See S076_Run for how a sequence is replayed and judged, and
--  S076_Tables for the mappings of the names the sequences use.
--
--  The sequences come from a sibling checkout (../etcs-subset076, or
--  $S076_CHECKOUT: sequences/<SV>/*.scn); the hand-written fixture
--  test/s076-sample/runner/*.scn exercises the runner itself and runs
--  always. Each sequence ends passed, failed at a step, or blocked at
--  a step by a reason; test/s076/baseline.csv holds the outcome of
--  every sequence of the last recorded run (our own results only, no
--  SUBSET-076 text) and the run fails when a sequence got worse: it
--  fails or blocks at an earlier step, or a step that blocked now
--  fails. Improvements are reported; UPDATE=1 records the baseline
--  anew. The report obj/evc_s076_run.txt has the counts per system
--  version, per feature and per reason, and the failure signatures
--  ranked by the number of sequences they stop; each failed sequence
--  is counted under its own line of test/s076/triage.csv (a line may
--  name the sequences it holds, see Read_Triage), the run fails on a
--  sequence no line holds and on a malformed name, and the lines no
--  sequence of the run takes are listed at the end.
--
--  Usage:  obj/evc_s076_run              the fixture and the corpus
--          obj/evc_s076_run NAME|PATH    one sequence; VERBOSE=1 for a
--                                        line per step
--          S076_ONLY=sv30 ...            only the system version given
--  Exit status 1 on a regression against the baseline. Never raises on
--  any content of a sequence file.

pragma Ada_2012;
with Ada.Calendar;     use Ada.Calendar;
with Ada.Command_Line;
with Ada.Directories;  use Ada.Directories;
with Ada.Environment_Variables;
with Ada.Strings.Fixed;
with Ada.Text_IO;      use Ada.Text_IO;
with Interfaces;       use Interfaces;
with S076_Bench;
with S076_Run;         use S076_Run;
with S076_Sequences;   use S076_Sequences;
with S076_Tables;
with Scn_Reader;

package body S076_Main is

   package Env renames Ada.Environment_Variables;

   Verbose : constant Boolean := Env.Exists ("VERBOSE");
   Update  : constant Boolean := Env.Exists ("UPDATE");

   Root : constant String :=
     (if Env.Exists ("S076_CHECKOUT") then Env.Value ("S076_CHECKOUT")
      else "../etcs-subset076");
   Fixture_Dir   : constant String := "test/s076-sample/runner";
   Baseline_Path : constant String := "test/s076/baseline.csv";
   Report_Path   : constant String := "obj/evc_s076_run.txt";

   function Img (N : Integer) return String is
      S : constant String := Integer'Image (N);
   begin
      return (if N < 0 then S else S (S'First + 1 .. S'Last));
   end Img;

   ---------------------------------------------------------------------
   --  Signatures: the normalised text of a failure, with a stable id
   ---------------------------------------------------------------------

   function Hash (S : String) return String is
      H : Unsigned_32 := 2_166_136_261;
      Hex : constant String := "0123456789abcdef";
      R : String (1 .. 8);
   begin
      for C of S loop
         H := (H xor Character'Pos (C)) * 16_777_619;
      end loop;
      for I in reverse R'Range loop
         R (I) := Hex (Natural (H and 15) + 1);
         H := Shift_Right (H, 4);
      end loop;
      return "S" & R;
   end Hash;

   Max_Sigs : constant := 4096;
   type Sig_T is record
      Text      : Text_T;
      Id        : String (1 .. 9) := (others => ' ');
      Sequences : Natural := 0;  -- sequences whose first failure it is
      Steps     : Natural := 0;  -- failed steps with it
      Examples  : Text_T;        -- names, comma separated
      Example_N : Natural := 0;
   end record;
   Sigs   : array (1 .. Max_Sigs) of Sig_T;
   Sig_N  : Natural := 0;

   function Find_Sig (S : String) return Natural is
   begin
      for I in 1 .. Sig_N loop
         if Image (Sigs (I).Text) = S then
            return I;
         end if;
      end loop;
      if Sig_N = Max_Sigs then
         return 0;
      end if;
      Sig_N := Sig_N + 1;
      Sigs (Sig_N) := (Text => To_Text (S), Id => Hash (S), others => <>);
      return Sig_N;
   end Find_Sig;

   procedure Add_Example (I : Positive; Name : String) is
      E : Text_T renames Sigs (I).Examples;
   begin
      if Sigs (I).Example_N < 3 then
         E := To_Text (Image (E) & (if E.N > 0 then ", " else "") & Name);
         Sigs (I).Example_N := Sigs (I).Example_N + 1;
      end if;
   end Add_Example;

   --  The signature of a failed step: the expectation's interface and
   --  kind, then what was expected and what was got
   function Signature (Index : Positive) return String is
      St : Step_T renames Loaded.Steps (Index);
      L  : Scn_Reader.Line_T (St.Line.N);
   begin
      L.Text := Image (St.Line);
      Scn_Reader.Split (L);
      return Scn_Reader.Word (L, 1) & " " & Scn_Reader.Word (L, 2) & " "
        & Scn_Reader.Word (L, 3) & ": "
        & Image (Results (Index).Signature);
   end Signature;

   ---------------------------------------------------------------------
   --  The triage of the failure signatures (test/s076/triage.csv): a
   --  line "match,category,note" where match is a signature id
   --  (S + 8 hex digits), the id with the sequences the line holds
   --  ("S27eb0678@4120100_02_SV22+4060300_03_SV22": a name is a test
   --  case and its number, nnnnnnn_nn, all its system versions, or one
   --  of them, nnnnnnn_nn_SVnn), or "~text", a part of the signature's
   --  text. A failed sequence takes the first line of its signature's
   --  id that names it, else the first line in the file that is the id
   --  without names or a "~text" that matches: a sequence is untriaged
   --  when its id has only lines with names, none naming it, and no
   --  "~text" line matches. A line with a name of another shape is
   --  malformed and fails the run. Categories: onboard (an on-board defect still
   --  open), E5, E6, E7 (a later phase), curves (the braking curves
   --  against the ERA workbook's), s076 (a defect of SUBSET-076 or of
   --  its extraction), model (a gap of the runner's model of the train,
   --  the driver or the track), dmi (our DMI).
   ---------------------------------------------------------------------

   Triage_Path : constant String := "test/s076/triage.csv";
   Max_Triage  : constant := 1024;
   type Triage_T is record
      Match, Category, Note : Text_T;
      Names : Text_T;          -- the sequences it holds, '+' between
      Used  : Natural := 0;    -- the failed sequences it holds
   end record;
   Triage   : array (1 .. Max_Triage) of Triage_T;
   Triage_N : Natural := 0;
   --  the lines with a name of another shape than the two above
   Malformed_Triage : Natural := 0;

   --  Whether S is a name a triage line may hold: nnnnnnn_nn or
   --  nnnnnnn_nn_SVnn
   function Name_Valid (S : String) return Boolean is
      function Digits_At (From, Count : Natural) return Boolean is
        (for all K in From .. From + Count - 1 => S (K) in '0' .. '9');
      F : constant Natural := S'First;
   begin
      return (S'Length = 10 or else S'Length = 15)
        and then Digits_At (F, 7) and then S (F + 7) = '_'
        and then Digits_At (F + 8, 2)
        and then (S'Length = 10
                  or else (S (F + 10 .. F + 12) = "_SV"
                           and then Digits_At (F + 13, 2)));
   end Name_Valid;

   --  Whether every name of the '+' separated list Names is valid and
   --  the list has one at least
   function Names_Valid (Names : String) return Boolean is
      From : Natural := Names'First;
   begin
      if Names'Length = 0 then
         return False;
      end if;
      for K in Names'First .. Names'Last + 1 loop
         if K > Names'Last or else Names (K) = '+' then
            if not Name_Valid (Names (From .. K - 1)) then
               return False;
            end if;
            From := K + 1;
         end if;
      end loop;
      return True;
   end Names_Valid;

   --  Whether the sequence Seq (its file name,
   --  Subset-076-6-3_<nnnnnnn_nn>_v<version>_<SVnn>, v400 or v401) is
   --  one of Names
   function Names_Hold (Names, Seq : String) return Boolean is
      From : Natural := Names'First;
   begin
      for K in Names'First .. Names'Last + 1 loop
         if K > Names'Last or else Names (K) = '+' then
            declare
               N : constant String := Names (From .. K - 1);
            begin
               if N'Length >= 10
                 and then Ada.Strings.Fixed.Index
                   (Seq, "_" & N (N'First .. N'First + 9) & "_v") > 0
                 and then (N'Length = 10
                           or else (Seq'Length >= 5
                                    and then Seq (Seq'Last - 4 .. Seq'Last)
                                      = "_" & N (N'First + 11 .. N'Last)))
               then
                  return True;
               end if;
            end;
            From := K + 1;
         end if;
      end loop;
      return False;
   end Names_Hold;

   procedure Read_Triage is
      F : File_Type;
   begin
      if not Exists (Triage_Path) then
         return;
      end if;
      Open (F, In_File, Triage_Path);
      while not End_Of_File (F) and then Triage_N < Max_Triage loop
         declare
            L  : constant String := Get_Line (F);
            C1 : constant Natural := Ada.Strings.Fixed.Index (L, ",");
            C2 : constant Natural :=
              (if C1 > 0 then Ada.Strings.Fixed.Index (L, ",", C1 + 1) else 0);
            At_Sign : constant Natural :=
              (if C1 > 0 then Ada.Strings.Fixed.Index (L (L'First .. C1), "@")
               else 0);
            Last_Id : constant Integer :=
              (if At_Sign > 0 then At_Sign - 1 else C1 - 1);
         begin
            if L'Length > 0 and then L (L'First) /= '#' and then C2 > 0 then
               if At_Sign > 0
                 and then (L (L'First) /= 'S'
                           or else Last_Id - L'First + 1 /= 9
                           or else not Names_Valid (L (At_Sign + 1 .. C1 - 1)))
               then
                  Malformed_Triage := Malformed_Triage + 1;
                  Put_Line ("evc_s076_run: " & Triage_Path & ": malformed "
                            & "names: " & L (L'First .. C1 - 1));
               end if;
               Triage_N := Triage_N + 1;
               Triage (Triage_N) :=
                 (Match    => To_Text (L (L'First .. Last_Id)),
                  Category => To_Text (L (C1 + 1 .. C2 - 1)),
                  Note     => To_Text (L (C2 + 1 .. L'Last)),
                  Names    =>
                    (if At_Sign > 0 then To_Text (L (At_Sign + 1 .. C1 - 1))
                     else To_Text ("")),
                  Used     => 0);
            end if;
         end;
      end loop;
      Close (F);
   end Read_Triage;

   --  The first field of a triage line, the id and its names
   function Match_Image (T : Positive) return String is
     (Image (Triage (T).Match)
      & (if Triage (T).Names.N > 0 then "@" & Image (Triage (T).Names)
         else ""));

   --  The triage line of the sequence Seq failed first on the signature
   --  Id, Text (Seq empty: of the signature alone), 0 when none holds it
   function Triage_Of (Id, Text, Seq : String) return Natural is
      Unnamed : Natural := 0;
   begin
      for I in 1 .. Triage_N loop
         if Image (Triage (I).Match) = Id then
            if Triage (I).Names.N = 0 then
               if Unnamed = 0 then
                  Unnamed := I;
               end if;
            elsif Names_Hold (Image (Triage (I).Names), Seq) then
               return I;
            end if;
         end if;
      end loop;
      --  decision: between the id's line without names and a "~text"
      --  line the first in the file wins, as before lines had names; a
      --  "~text" line is a family line without names, so a sequence that
      --  no named line of its id holds stays on it (the braking curve
      --  families), and is untriaged only when neither exists
      for I in 1 .. Triage_N loop
         declare
            M : constant String := Image (Triage (I).Match);
         begin
            if I = Unnamed
              or else (M'Length > 1 and then M (M'First) = '~'
                       and then Ada.Strings.Fixed.Index
                                  (Text, M (M'First + 1 .. M'Last)) > 0)
            then
               return I;
            end if;
         end;
      end loop;
      return 0;
   end Triage_Of;

   ---------------------------------------------------------------------
   --  Counters
   ---------------------------------------------------------------------

   type Count_T is record
      Sequences, Passed_S, Failed_S, Blocked_S : Natural := 0;
      Passed, Failed, After_First, Not_Judged, Not_Run : Natural := 0;
      --  of Passed_S, those with a correction of S076_Sequences (B9275)
      Corrected_S : Natural := 0;
   end record;

   procedure Add (C : in out Count_T) is
   begin
      C.Sequences := C.Sequences + 1;
      case Outcome is
         when Seq_Passed  =>
            C.Passed_S := C.Passed_S + 1;
            if Applied /= No_Correction then
               C.Corrected_S := C.Corrected_S + 1;
            end if;
         when Seq_Failed  => C.Failed_S := C.Failed_S + 1;
         when Seq_Blocked => C.Blocked_S := C.Blocked_S + 1;
      end case;
      for I in 1 .. Loaded.Step_Count loop
         case Results (I).Verdict is
            when Passed => C.Passed := C.Passed + 1;
            when Failed =>
               C.Failed := C.Failed + 1;
               if Results (I).After_First_Failure then
                  C.After_First := C.After_First + 1;
               end if;
            when Not_Judged => C.Not_Judged := C.Not_Judged + 1;
            when Not_Run => C.Not_Run := C.Not_Run + 1;
         end case;
      end loop;
   end Add;

   function Line_Of (C : Count_T) return String is
     (Img (C.Sequences) & " sequences: " & Img (C.Passed_S) & " passed"
      & (if C.Corrected_S > 0
         then " (" & Img (C.Corrected_S) & " with a correction)" else "")
      & ", "
      & Img (C.Failed_S) & " failed, " & Img (C.Blocked_S) & " blocked; steps: "
      & Img (C.Passed) & " passed, " & Img (C.Failed) & " failed ("
      & Img (C.After_First) & " after the first failure), "
      & Img (C.Not_Judged) & " not judged, " & Img (C.Not_Run) & " not run");

   Total, Fixture : Count_T;
   By_SV   : array (0 .. 2) of Count_T;     -- sv21, sv22, sv30
   Max_Features : constant := 400;
   type Feature_T is record
      Name : String (1 .. 7) := (others => ' ');
      C    : Count_T;
   end record;
   Features  : array (1 .. Max_Features) of Feature_T;
   Feature_N : Natural := 0;

   --  not judged steps by reason, and by reason and detail
   Reason_Steps : array (Reason_T) of Natural := (others => 0);
   Block_Seqs   : array (Reason_T) of Natural := (others => 0);
   Max_Details : constant := 2048;
   type Detail_T is record
      Reason : Reason_T := R_None;
      Text   : Text_T;
      Count  : Natural := 0;
      Blocks : Natural := 0;
   end record;
   Details  : array (1 .. Max_Details) of Detail_T;
   Detail_N : Natural := 0;

   procedure Count_Detail (R : Reason_T; S : String; Is_Block : Boolean) is
      --  the detail without its numbers past the message id, so that
      --  "JRU not modelled" lists the messages
      K : Natural := 0;
   begin
      for I in 1 .. Detail_N loop
         if Details (I).Reason = R and then Image (Details (I).Text) = S then
            K := I;
            exit;
         end if;
      end loop;
      if K = 0 then
         if Detail_N = Max_Details then
            return;
         end if;
         Detail_N := Detail_N + 1;
         K := Detail_N;
         Details (K) := (Reason => R, Text => To_Text (S), others => <>);
      end if;
      if Is_Block then
         Details (K).Blocks := Details (K).Blocks + 1;
      else
         Details (K).Count := Details (K).Count + 1;
      end if;
   end Count_Detail;

   ---------------------------------------------------------------------
   --  The baseline
   ---------------------------------------------------------------------

   Max_Rows : constant := 4096;
   type Row_T is record
      Name    : Text_T;
      Outcome : Outcome_T := Seq_Passed;
      Step    : Natural := 0;
      Why     : Text_T;      -- the reason code or the signature id
      Seen    : Boolean := False;
   end record;
   Old_Rows : array (1 .. Max_Rows) of Row_T;
   Old_N    : Natural := 0;
   New_Rows : array (1 .. Max_Rows) of Row_T;
   New_N    : Natural := 0;

   --  the failed sequences of the corpus with their first failure's
   --  signature (an index of Sigs), for the triage by sequence
   type Failed_Seq_T is record
      Name : Text_T;
      Sig  : Positive := 1;
   end record;
   Failed_Seqs : array (1 .. Max_Rows) of Failed_Seq_T;
   Failed_N    : Natural := 0;

   --  The triage line of the failed sequence F
   function Triage_Of_Failed (F : Positive) return Natural is
     (Triage_Of (Sigs (Failed_Seqs (F).Sig).Id,
                 Image (Sigs (Failed_Seqs (F).Sig).Text),
                 Image (Failed_Seqs (F).Name)));

   Regressions, Improvements, New_Seqs : Natural := 0;
   --  the failure signatures of the report without a triage line
   Untriaged_Signatures : Natural := 0;
   Regression_List, Improvement_List : Text_T;

   ---------------------------------------------------------------------
   --  The radio work list (phase E5): per output of the on-board that an
   --  "expect RTM" step waits for and does not get (a message by its
   --  NID_MESSAGE, a request to the radio), the sequences with such a
   --  step, those whose first failure it is, and the steps
   ---------------------------------------------------------------------

   Max_Radio_Keys : constant := 64;
   type Radio_Key_T is record
      Key : Text_T;
      Sequences, First, Steps : Natural := 0;
      In_Sequence : Boolean := False;
   end record;
   Radio_Keys  : array (1 .. Max_Radio_Keys) of Radio_Key_T;
   Radio_Key_N : Natural := 0;

   --  The half of phase E5 that sends it (doc/EVC-PLAN.md §13 "Joint:
   --  outcome", "What each half fills")
   function Radio_Half (Key : String) return String is
     (if Key = "message 132" or else Key = "message 137"
        or else Key = "message 138" or else Key = "message 147"
        or else Key = "message 149" or else Key = "message 130"
        or else Key = "message 131" or else Key = "message 133"
        or else Key = "message 158"
      then "authority (EVC_Radio_Authority)"
      elsif Key = "message 153" then "radio infill (E7)"
      else "session (EVC_Sessions)");

   procedure Note_Radio_Wait (Index : Positive) is
      St : Step_T renames Loaded.Steps (Index);
      L  : Scn_Reader.Line_T (St.Line.N);
      Sig : constant String := Image (Results (Index).Signature);
      K  : Natural := 0;
   begin
      L.Text := Image (St.Line);
      Scn_Reader.Split (L);
      if Scn_Reader.Word (L, 1) /= "expect"
        or else Scn_Reader.Word (L, 2) /= "RTM"
        or else not (Ada.Strings.Fixed.Index (Sig, "not sent") > 0
                     or else Ada.Strings.Fixed.Index (Sig, "not requested")
                             > 0)
      then
         return;
      end if;
      declare
         Key : constant String :=
           (if Scn_Reader.Word (L, 3) = "message"
            then "message " & Scn_Reader.Word (L, 4)
            else Scn_Reader.Word (L, 3));
      begin
         for I in 1 .. Radio_Key_N loop
            if Image (Radio_Keys (I).Key) = Key then
               K := I;
            end if;
         end loop;
         if K = 0 and then Radio_Key_N < Max_Radio_Keys then
            Radio_Key_N := Radio_Key_N + 1;
            K := Radio_Key_N;
            Radio_Keys (K).Key := To_Text (Key);
         end if;
      end;
      if K > 0 then
         declare
            R : Radio_Key_T renames Radio_Keys (K);
         begin
            R.Steps := R.Steps + 1;
            if not R.In_Sequence then
               R.In_Sequence := True;
               R.Sequences := R.Sequences + 1;
            end if;
            if Outcome = Seq_Failed and then Outcome_Index = Index then
               R.First := R.First + 1;
            end if;
         end;
      end if;
   end Note_Radio_Wait;

   function Outcome_Word (O : Outcome_T) return String is
     (case O is when Seq_Passed => "passed", when Seq_Failed => "failed",
                when Seq_Blocked => "blocked");

   function Reason_Code (R : Reason_T) return String is
     (case R is
         when R_None             => "-",
         when R_Radio            => "E5-radio",
         when R_Handover         => "E5-handover",
         when R_Radio_Infill     => "E7-infill",
         when R_Level_3          => "L3",
         when R_Version          => "E7-version",
         when R_Envelope         => "envelope",
         when R_Euroloop         => "E7-euroloop",
         when R_E6               => "E6",
         when R_NTC              => "NTC",
         when R_ATO              => "ATO",
         when R_DMI_Internal     => "DMI-internal",
         when R_JRU_Not_Modelled => "JRU-not-modelled",
         when R_Not_Modelled     => "not-modelled",
         when R_Unclassified     => "unclassified",
         when R_Extractor        => "extractor",
         when R_S076_Defect      => "S076-defect",
         when R_Optional         => "optional",
         when R_Gamma            => "Gamma",
         when R_Old_Tool         => "old-tool",
         when R_Placement        => "placement",
         when R_Tool_Target      => "tool-target",
         when R_Factors          => "factors",
         when R_Runner           => "runner");

   procedure Read_Baseline is
      F : File_Type;
   begin
      if not Exists (Baseline_Path) then
         return;
      end if;
      Open (F, In_File, Baseline_Path);
      while not End_Of_File (F) and then Old_N < Max_Rows loop
         declare
            L : constant String := Get_Line (F);
            C1, C2, C3 : Natural := 0;
         begin
            if L'Length > 0 and then L (L'First) /= '#' then
               for I in L'Range loop
                  if L (I) = ',' then
                     if C1 = 0 then C1 := I;
                     elsif C2 = 0 then C2 := I;
                     elsif C3 = 0 then C3 := I;
                     end if;
                  end if;
               end loop;
               if C3 > 0 then
                  Old_N := Old_N + 1;
                  Old_Rows (Old_N).Name := To_Text (L (L'First .. C1 - 1));
                  Old_Rows (Old_N).Outcome :=
                    (if L (C1 + 1 .. C2 - 1) = "failed" then Seq_Failed
                     elsif L (C1 + 1 .. C2 - 1) = "blocked" then Seq_Blocked
                     else Seq_Passed);
                  Old_Rows (Old_N).Step :=
                    Natural'Value (L (C2 + 1 .. C3 - 1));
                  Old_Rows (Old_N).Why := To_Text (L (C3 + 1 .. L'Last));
               end if;
            end if;
         exception
            when others =>
               null;
         end;
      end loop;
      Close (F);
   end Read_Baseline;

   --  A step frontier: where a sequence stops being clean (passed:
   --  beyond every step)
   function Frontier (O : Outcome_T; Step : Natural) return Natural is
     (if O = Seq_Passed then Natural'Last else Step);

   procedure Compare (Name : String; Why : String) is
      Old : Natural := 0;
   begin
      for I in 1 .. Old_N loop
         if Image (Old_Rows (I).Name) = Name then
            Old := I;
            exit;
         end if;
      end loop;
      if New_N < Max_Rows then
         New_N := New_N + 1;
         New_Rows (New_N) := (Name => To_Text (Name), Outcome => Outcome,
                              Step => Outcome_Step, Why => To_Text (Why),
                              Seen => True);
      end if;
      if Old = 0 then
         New_Seqs := New_Seqs + 1;
         return;
      end if;
      Old_Rows (Old).Seen := True;
      declare
         O  : Row_T renames Old_Rows (Old);
         Fo : constant Natural := Frontier (O.Outcome, O.Step);
         Fn : constant Natural := Frontier (Outcome, Outcome_Step);
         Note : constant String :=
           Name & ": " & Outcome_Word (O.Outcome) & " " & Img (O.Step)
           & " -> " & Outcome_Word (Outcome) & " " & Img (Outcome_Step)
           & " " & Why;
      begin
         --  a pass with other corrections than the baseline's (its
         --  fourth field) is a change to understand and re-record too
         if Fn < Fo or else (Fn = Fo and then O.Outcome = Seq_Blocked
                             and then Outcome = Seq_Failed)
           or else (O.Outcome = Seq_Passed and then Outcome = Seq_Passed
                    and then Image (O.Why) /= Why)
         then
            Regressions := Regressions + 1;
            Put_Line ("REGRESSION " & Note);
            if Regression_List.N < 200 then
               Regression_List := To_Text (Image (Regression_List) & " "
                                           & Name);
            end if;
         elsif Fn > Fo or else (Fn = Fo and then O.Outcome = Seq_Failed
                                and then Outcome = Seq_Blocked)
         then
            Improvements := Improvements + 1;
            if Verbose or else Improvements <= 20 then
               Put_Line ("improved " & Note);
            end if;
            if Improvement_List.N < 200 then
               Improvement_List := To_Text (Image (Improvement_List) & " "
                                            & Name);
            end if;
         end if;
      end;
   end Compare;

   procedure Write_Baseline is
      F : File_Type;
   begin
      --  sorted by name
      for I in 2 .. New_N loop
         for J in reverse 2 .. I loop
            exit when Image (New_Rows (J - 1).Name)
                      <= Image (New_Rows (J).Name);
            declare
               T : constant Row_T := New_Rows (J);
            begin
               New_Rows (J) := New_Rows (J - 1);
               New_Rows (J - 1) := T;
            end;
         end loop;
      end loop;
      Create_Path (Containing_Directory (Baseline_Path));
      Create (F, Out_File, Baseline_Path);
      Put_Line (F, "# obj/evc_s076_run: the outcome of every SUBSET-076 "
                & "sequence of the last recorded run (UPDATE=1).");
      Put_Line (F, "# name,outcome,step,reason (blocked) or signature id "
                & "(failed, see obj/evc_s076_run.txt) or the corrections "
                & "a passed one applied (M1+M4, else -)");
      for I in 1 .. New_N loop
         Put_Line (F, Image (New_Rows (I).Name) & ","
                   & Outcome_Word (New_Rows (I).Outcome) & ","
                   & Img (New_Rows (I).Step) & ","
                   & Image (New_Rows (I).Why));
      end loop;
      Close (F);
   end Write_Baseline;

   ---------------------------------------------------------------------
   --  One sequence
   ---------------------------------------------------------------------

   function SV_Index return Natural is
     (case Loaded.SV is when 21 => 0, when 22 => 1, when others => 2);

   --  The loop messages of the corpus with Q_UPDOWN 0 or Q_MEDIA 0
   --  (S076_Run.Loop_Header_Flagged), reached or not: "name step N: u, m"
   Max_Loop_Flags : constant := 128;
   Loop_Flags     : array (1 .. Max_Loop_Flags) of Text_T;
   Loop_Flags_N   : Natural := 0;
   Loop_Flag_Seqs : Natural := 0;

   procedure Note_Loop_Flags (Name : String) is
      Any : Boolean := False;
   begin
      for I in 1 .. Loaded.Telegram_Count loop
         declare
            T : Telegram_T renames Loaded.Telegrams (I);
         begin
            if Loop_Header_Flagged (T) and then Loop_Flags_N < Max_Loop_Flags
            then
               Loop_Flags_N := Loop_Flags_N + 1;
               Loop_Flags (Loop_Flags_N) := To_Text
                 (Name & " step" & Natural'Image (T.Step) & ":"
                  & Natural'Image (Natural (T.Data (1)) / 128) & ","
                  & Natural'Image (Natural (T.Data (2)) / 128));
               Any := True;
            end if;
         end;
      end loop;
      if Any then
         Loop_Flag_Seqs := Loop_Flag_Seqs + 1;
      end if;
   end Note_Loop_Flags;

   --  The JRU 20 steps of the corpus whose M_SDMTYPE contradicts the
   --  type their comment names (S076_Run.SDM_Type_Contradicted), reached
   --  or not: "name step N: M_SDMTYPE=v, named n"
   Max_SDM_Flags : constant := 64;
   SDM_Flags     : array (1 .. Max_SDM_Flags) of Text_T;
   SDM_Flags_N   : Natural := 0;

   procedure Note_SDM_Flags (Name : String) is
   begin
      for I in 1 .. Loaded.Step_Count loop
         declare
            St : Step_T renames Loaded.Steps (I);
         begin
            if SDM_Type_Contradicted (St) and then SDM_Flags_N < Max_SDM_Flags
            then
               SDM_Flags_N := SDM_Flags_N + 1;
               SDM_Flags (SDM_Flags_N) := To_Text
                 (Name & " step" & Natural'Image (St.Number) & ": named"
                  & Integer'Image (SDM_Type_Named (Image (St.Comment))));
            end if;
         end;
      end loop;
   end Note_SDM_Flags;

   --  The sequences of the corpus and the fixture in which a correction
   --  of S076_Sequences applied (B9275), with their outcome: the report's
   --  section of the corrections
   type Corrected_Row_T is record
      Name    : Text_T;
      Set     : Correction_Set_T := No_Correction;
      Outcome : Outcome_T := Seq_Passed;
      Step    : Natural := 0;
      Why     : Text_T;
      --  failed or blocked at the step of one of its corrections
      Same_Step : Boolean := False;
   end record;
   Max_Corrected : constant := 400;
   Corrected_Rows : array (1 .. Max_Corrected) of Corrected_Row_T;
   Corrected_N : Natural := 0;

   procedure Note_Corrected (Name, Why : String) is
      Same : Boolean := False;
   begin
      if Applied = No_Correction or else Corrected_N = Max_Corrected then
         return;
      end if;
      for C in Correction_T loop
         if Applied (C) and then Outcome /= Seq_Passed
           and then Applied_At (C) = Outcome_Step
         then
            Same := True;
         end if;
      end loop;
      Corrected_N := Corrected_N + 1;
      Corrected_Rows (Corrected_N) :=
        (Name => To_Text (Name), Set => Applied, Outcome => Outcome, Step => Outcome_Step, Why => To_Text (Why),
         Same_Step => Same);
   end Note_Corrected;

   procedure Put_Corrections (F : File_Type) is
   begin
      Put_Line (F, "");
      Put_Line (F, "## Corrections of mechanical habits of SUBSET-076 "
                & "(B9275): a sequence passed with one is counted apart");
      for C in Correction_T loop
         declare
            Applied_N, Passed_N : Natural := 0;
         begin
            for I in 1 .. Corrected_N loop
               if Corrected_Rows (I).Set (C) then
                  Applied_N := Applied_N + 1;
                  if Corrected_Rows (I).Outcome = Seq_Passed then
                     Passed_N := Passed_N + 1;
                  end if;
               end if;
            end loop;
            Put_Line (F, Correction_T'Image (C) & ": "
                      & Correction_Text (C));
            Put_Line (F, "    applied in " & Img (Applied_N)
                      & " sequences, passed with it " & Img (Passed_N));
            for I in 1 .. Corrected_N loop
               declare
                  R : Corrected_Row_T renames Corrected_Rows (I);
               begin
                  if R.Set (C) then
                     Put_Line
                       (F, "      " & Image (R.Name) & ": "
                        & Outcome_Word (R.Outcome)
                        & (if R.Outcome = Seq_Passed then ""
                           else " at step " & Img (R.Step) & " "
                                & Image (R.Why))
                        & " (" & Image (R.Set) & ")"
                        & (if R.Same_Step
                           then ", at the step of a correction: not a"
                                & " correction"
                           else ""));
                  end if;
               end;
            end loop;
         end;
      end loop;
   end Put_Corrections;

   procedure Run_One (Path : String; Is_Fixture : Boolean) is
      Ok : Boolean;
   begin
      Read (Path, Ok);
      if not Ok or else Loaded.Name.N = 0 then
         Put_Line ("evc_s076_run: " & Path & " unreadable, skipped");
         return;
      end if;
      S076_Bench.Time_Sequence (Image (Loaded.Name));
      Run_Loaded (Verbose => False);
      declare
         Name : constant String := Image (Loaded.Name);
         Why  : Text_T;
      begin
         if Is_Fixture then
            Add (Fixture);
         else
            Add (Total);
            Add (By_SV (SV_Index));
            for K in 1 .. Radio_Key_N loop
               Radio_Keys (K).In_Sequence := False;
            end loop;
            declare
               F : constant String :=
                 (if Loaded.Feature.N >= 7
                  then Image (Loaded.Feature) (1 .. 7) else "unknown");
               K : Natural := 0;
            begin
               for I in 1 .. Feature_N loop
                  if Features (I).Name = F then
                     K := I;
                  end if;
               end loop;
               if K = 0 and then Feature_N < Max_Features then
                  Feature_N := Feature_N + 1;
                  K := Feature_N;
                  Features (K).Name := F;
               end if;
               if K > 0 then
                  Add (Features (K).C);
               end if;
            end;
            Note_Loop_Flags (Name);
            Note_SDM_Flags (Name);
            for I in 1 .. Loaded.Step_Count loop
               declare
                  R : Result_T renames Results (I);
               begin
                  if R.Verdict in Passed | Failed and then R.Detail.N > 0
                  then
                     Count_Detail (R_JRU_Not_Modelled,
                                   "field (step judged on the others): "
                                   & Image (R.Detail), Is_Block => False);
                  end if;
                  if R.Verdict = Not_Judged then
                     Reason_Steps (R.Reason) := Reason_Steps (R.Reason) + 1;
                     if R.Reason in R_JRU_Not_Modelled | R_DMI_Internal
                       | R_Runner | R_Not_Modelled | R_Unclassified
                       | R_Radio | R_Handover | R_Radio_Infill
                     then
                        Count_Detail (R.Reason, Image (R.Signature),
                                      Is_Block => False);
                     end if;
                  elsif R.Verdict = Failed then
                     Note_Radio_Wait (I);
                     declare
                        K : constant Natural := Find_Sig (Signature (I));
                     begin
                        if K > 0 then
                           Sigs (K).Steps := Sigs (K).Steps + 1;
                        end if;
                     end;
                  end if;
               end;
            end loop;
         end if;
         case Outcome is
            when Seq_Passed =>
               --  the corrections it passed with, "-" none
               Why := To_Text (if Applied = No_Correction then "-"
                               else Image (Applied));
            when Seq_Blocked =>
               Why := To_Text (Reason_Code (Block_Reason));
               if not Is_Fixture then
                  Block_Seqs (Block_Reason) := Block_Seqs (Block_Reason) + 1;
                  Count_Detail (Block_Reason, Image (Block_Detail),
                                Is_Block => True);
               end if;
            when Seq_Failed =>
               declare
                  S : constant String := Signature (Outcome_Index);
                  K : constant Natural := Find_Sig (S);
               begin
                  Why := To_Text (Hash (S));
                  if K > 0 and then not Is_Fixture then
                     Sigs (K).Sequences := Sigs (K).Sequences + 1;
                     Add_Example (K, Name);
                     if Failed_N < Max_Rows then
                        Failed_N := Failed_N + 1;
                        Failed_Seqs (Failed_N) :=
                          (Name => To_Text (Name), Sig => K);
                     end if;
                  end if;
               end;
         end case;
         Note_Corrected (Name, Image (Why));
         Compare (Name, Image (Why));
      end;
   end Run_One;

   ---------------------------------------------------------------------
   --  The report
   ---------------------------------------------------------------------

   procedure Write_Report (Elapsed : Duration; Corpus : Boolean) is
      F : File_Type;
      Order : array (1 .. Sig_N) of Positive;
   begin
      Create (F, Out_File, Report_Path);
      Put_Line (F, "SUBSET-076 sequences against the on-board "
                & "(obj/evc_s076_run)");
      Put_Line (F, "");
      Put_Line (F, "fixture: " & Line_Of (Fixture));
      if not Corpus then
         Put_Line (F, "corpus: " & Root & " absent");
         Close (F);
         return;
      end if;
      Put_Line (F, "corpus:  " & Line_Of (Total));
      Put_Line (F, "run time:" & Duration'Image (Elapsed) & " s");
      Put_Line (F, "tables: " & S076_Tables.Table_Sizes);
      Put_Line (F, "baseline: " & Img (Regressions) & " regressions, "
                & Img (Improvements) & " improvements, " & Img (New_Seqs)
                & " new");
      Put_Line (F, "");
      Put_Line (F, "## Per system version");
      for I in By_SV'Range loop
         Put_Line (F, (case I is when 0 => "SV21", when 1 => "SV22",
                                 when others => "SV30")
                   & ": " & Line_Of (By_SV (I)));
      end loop;
      Put_Line (F, "");
      Put_Line (F, "## Sequences blocked, by reason");
      for R in Reason_T loop
         if Block_Seqs (R) > 0 then
            Put_Line (F, Img (Block_Seqs (R)) & "  " & Reason_Image (R));
            for I in 1 .. Detail_N loop
               if Details (I).Reason = R and then Details (I).Blocks >= 3 then
                  Put_Line (F, "      " & Img (Details (I).Blocks) & "  "
                            & Image (Details (I).Text));
               end if;
            end loop;
         end if;
      end loop;
      Put_Line (F, "");
      Put_Line (F, "## Steps not judged, by reason");
      for R in Reason_T loop
         if Reason_Steps (R) > 0 then
            Put_Line (F, Img (Reason_Steps (R)) & "  " & Reason_Image (R));
            for I in 1 .. Detail_N loop
               if Details (I).Reason = R and then Details (I).Count >= 1 then
                  Put_Line (F, "      " & Img (Details (I).Count) & "  "
                            & Image (Details (I).Text));
               end if;
            end loop;
         end if;
      end loop;
      Put_Line (F, "");
      --  the failed sequences by the triage of their first failure
      Put_Line (F, "## Failed sequences by the triage of their first "
                & "failure");
      declare
         Untriaged : Natural := 0;
         Seen_Cat  : array (1 .. Max_Triage) of Boolean := (others => False);
      begin
         for I in 1 .. Triage_N loop
            Triage (I).Used := 0;
         end loop;
         for I in 1 .. Failed_N loop
            declare
               T : constant Natural := Triage_Of_Failed (I);
            begin
               if T > 0 then
                  Triage (T).Used := Triage (T).Used + 1;
               else
                  Untriaged := Untriaged + 1;
               end if;
            end;
         end loop;
         --  per category, then per line
         for I in 1 .. Triage_N loop
            if not Seen_Cat (I) then
               declare
                  Cat : constant String := Image (Triage (I).Category);
                  Sum : Natural := 0;
               begin
                  for J in I .. Triage_N loop
                     if Image (Triage (J).Category) = Cat then
                        Seen_Cat (J) := True;
                        Sum := Sum + Triage (J).Used;
                     end if;
                  end loop;
                  Put_Line (F, Img (Sum) & "  " & Cat);
                  for J in I .. Triage_N loop
                     if Image (Triage (J).Category) = Cat
                       and then Triage (J).Used > 0
                     then
                        Put_Line (F, "      " & Img (Triage (J).Used) & "  "
                                  & Match_Image (J) & "  "
                                  & Image (Triage (J).Note));
                     end if;
                  end loop;
               end;
            end if;
         end loop;
         Put_Line (F, Img (Untriaged) & "  not triaged");
      end;
      Put_Line (F, "");
      Put_Line (F, "## Radio: the outputs of the on-board the sequences "
                & "wait for (sequences, of them first failure, steps, "
                & "output, the half of E5 that sends it)");
      for I in 1 .. Radio_Key_N loop
         for J in I + 1 .. Radio_Key_N loop
            if Radio_Keys (J).Sequences > Radio_Keys (I).Sequences then
               declare
                  T : constant Radio_Key_T := Radio_Keys (I);
               begin
                  Radio_Keys (I) := Radio_Keys (J);
                  Radio_Keys (J) := T;
               end;
            end if;
         end loop;
      end loop;
      for I in 1 .. Radio_Key_N loop
         declare
            R : Radio_Key_T renames Radio_Keys (I);
         begin
            Put_Line (F, Img (R.Sequences) & "  " & Img (R.First) & "  "
                      & Img (R.Steps) & "  " & Image (R.Key) & "  "
                      & Radio_Half (Image (R.Key)));
         end;
      end loop;
      Put_Line (F, "");
      Put_Line (F, "## Failure signatures (sequences stopped, failed steps, "
                & "id, signature, triage, examples)");
      for I in Order'Range loop
         Order (I) := I;
      end loop;
      for I in 2 .. Order'Last loop
         for J in reverse 2 .. I loop
            exit when Sigs (Order (J - 1)).Sequences
                        > Sigs (Order (J)).Sequences
              or else (Sigs (Order (J - 1)).Sequences
                         = Sigs (Order (J)).Sequences
                       and then Sigs (Order (J - 1)).Steps
                                  >= Sigs (Order (J)).Steps);
            declare
               T : constant Positive := Order (J);
            begin
               Order (J) := Order (J - 1);
               Order (J - 1) := T;
            end;
         end loop;
      end loop;
      for I of Order loop
         declare
            T : constant Natural :=
              Triage_Of (Sigs (I).Id, Image (Sigs (I).Text), "");
            --  the sequences of the signature per triage line, 0 none
            Held  : array (0 .. Triage_N) of Natural := (others => 0);
            Lines : Natural := 0;
         begin
            Put_Line (F, Img (Sigs (I).Sequences) & "  "
                      & Img (Sigs (I).Steps) & "  " & Sigs (I).Id & "  "
                      & Image (Sigs (I).Text));
            for S in 1 .. Failed_N loop
               if Failed_Seqs (S).Sig = I then
                  declare
                     L : constant Natural := Triage_Of_Failed (S);
                  begin
                     if Held (L) = 0 and then L > 0 then
                        Lines := Lines + 1;
                     end if;
                     Held (L) := Held (L) + 1;
                  end;
               end if;
            end loop;
            if Sigs (I).Sequences = 0 then
               if T > 0 then
                  Put_Line (F, "        triage: "
                            & Image (Triage (T).Category) & ": "
                            & Image (Triage (T).Note));
               end if;
            else
               for L in 1 .. Triage_N loop
                  if Held (L) > 0 then
                     Put_Line (F, "        triage: "
                               & Image (Triage (L).Category)
                               & (if Lines > 1 or else Held (0) > 0
                                  then " (" & Img (Held (L)) & ")" else "")
                               & ": " & Image (Triage (L).Note));
                  end if;
               end loop;
               if Held (0) > 0 then
                  Put_Line (F, "        triage: NONE"
                            & (if Lines > 0
                               then " (" & Img (Held (0)) & ")" else ""));
                  Untriaged_Signatures := Untriaged_Signatures + 1;
               end if;
            end if;
            if Sigs (I).Example_N > 0 then
               Put_Line (F, "        e.g. " & Image (Sigs (I).Examples));
            end if;
         end;
      end loop;
      Put_Line (F, "");
      Put_Line (F, "## Loop messages with Q_UPDOWN 0 or Q_MEDIA 0, "
                & Loop_Flag_Note & ": " & Img (Loop_Flags_N)
                & " messages in" & Natural'Image (Loop_Flag_Seqs)
                & " sequences (step: Q_UPDOWN, Q_MEDIA)");
      for I in 1 .. Loop_Flags_N loop
         Put_Line (F, "      " & Image (Loop_Flags (I)));
      end loop;
      Put_Line (F, "");
      Put_Line (F, "## JRU 20 steps whose M_SDMTYPE contradicts the type "
                & "their comment names, " & SDM_Type_Note & ": "
                & Img (SDM_Flags_N) & " steps (step: the type named)");
      for I in 1 .. SDM_Flags_N loop
         Put_Line (F, "      " & Image (SDM_Flags (I)));
      end loop;
      Put_Line (F, "");
      Put_Corrections (F);
      Put_Line (F, "");
      Put_Line (F, "## Per feature");
      for I in 1 .. Feature_N loop
         Put_Line (F, Features (I).Name & "  " & Line_Of (Features (I).C));
      end loop;
      --  the triage lines no failed sequence of this run takes, not an
      --  error (a line kept for its history, or a run of a part of the
      --  corpus)
      declare
         Idle : Natural := 0;
      begin
         for I in 1 .. Triage_N loop
            if Triage (I).Used = 0 then
               Idle := Idle + 1;
            end if;
         end loop;
         Put_Line (F, "");
         Put_Line (F, "triage lines without a sequence: " & Img (Idle));
         for I in 1 .. Triage_N loop
            if Triage (I).Used = 0 then
               Put_Line (F, "    " & Match_Image (I) & "  "
                         & Image (Triage (I).Category));
            end if;
         end loop;
      end;
      Close (F);
   end Write_Report;

   ---------------------------------------------------------------------
   --  A single sequence by name or path
   ---------------------------------------------------------------------

   function Find (Arg : String) return String is
      Cands : constant array (1 .. 4) of Text_T :=
        (To_Text (Root & "/sequences/sv30/"), To_Text (Root & "/sequences/sv22/"),
         To_Text (Root & "/sequences/sv21/"), To_Text (Fixture_Dir & "/"));
   begin
      if Exists (Arg) then
         return Arg;
      end if;
      for C of Cands loop
         declare
            P1 : constant String := Image (C) & Arg;
            P2 : constant String := Image (C) & Arg & ".scn";
            P3 : constant String := Image (C) & "Subset-076-6-3_" & Arg
                                    & "_v400_SV30.scn";
            P4 : constant String := Image (C) & "Subset-076-6-3_" & Arg
                                    & "_v401_SV30.scn";
         begin
            if Exists (P1) then
               return P1;
            elsif Exists (P2) then
               return P2;
            elsif Exists (P3) then
               return P3;
            elsif Exists (P4) then
               return P4;
            end if;
         end;
      end loop;
      return "";
   end Find;

   Paths : Scn_Reader.Paths_T;

   procedure Run is
   Start : constant Time := Clock;
   Count : Natural := 0;
   Corpus : Boolean := False;
   Only  : constant String :=
     (if Env.Exists ("S076_ONLY") then Env.Value ("S076_ONLY") else "");
begin
   if Ada.Command_Line.Argument_Count >= 1 then
      declare
         Path : constant String := Find (Ada.Command_Line.Argument (1));
         Ok   : Boolean;
      begin
         if Path = "" then
            Put_Line ("evc_s076_run: " & Ada.Command_Line.Argument (1)
                      & " not found");
            Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
            return;
         end if;
         Read (Path, Ok);
         if Verbose then
            Put_Curves (Loaded);
         end if;
         Trace_Corrections := Verbose;
         S076_Bench.Time_Sequence (Image (Loaded.Name));
         Run_Loaded (Verbose);
         S076_Bench.Write_Times;
         Put_Line (Image (Loaded.Name) & ": "
                   & Outcome_Word (Outcome)
                   & (if Applied = No_Correction then ""
                      else " with the corrections " & Image (Applied))
                   & (if Outcome = Seq_Passed then ""
                      else " at step" & Natural'Image (Outcome_Step))
                   & (case Outcome is
                         when Seq_Blocked => " by " & Reason_Image (Block_Reason)
                                             & ": " & Image (Block_Detail),
                         when Seq_Failed => ": " & Signature (Outcome_Index),
                         when Seq_Passed => ""));
      end;
      return;
   end if;

   Read_Baseline;
   Read_Triage;

   --  the fixture, always
   Scn_Reader.List_Scn_Files (Fixture_Dir, Recurse => False,
                              Paths => Paths, Count => Count);
   for I in 1 .. Count loop
      Run_One (Paths (I).S (1 .. Paths (I).N), Is_Fixture => True);
   end loop;

   --  the corpus, when the sibling checkout is there
   if Exists (Root) and then Kind (Root) = Directory
     and then Exists (Root & "/sequences")
   then
      Corpus := True;
      Scn_Reader.List_Scn_Files (Root & "/sequences", Recurse => True,
                                 Paths => Paths, Count => Count);
      for I in 1 .. Count loop
         declare
            P : constant String := Paths (I).S (1 .. Paths (I).N);
         begin
            if Only = "" or else Ada.Strings.Fixed.Index (P, "/" & Only & "/")
                                   > 0
            then
               Run_One (P, Is_Fixture => False);
            end if;
         end;
      end loop;
   end if;

   --  baseline rows of sequences that did not run: kept, unless the
   --  corpus ran (then they are gone from it)
   for I in 1 .. Old_N loop
      if not Old_Rows (I).Seen
        and then (not Corpus or else Only /= "")
        and then New_N < Max_Rows
      then
         New_N := New_N + 1;
         New_Rows (New_N) := Old_Rows (I);
      end if;
   end loop;

   Write_Report (Clock - Start, Corpus);
   S076_Bench.Write_Times;
   if Update then
      Write_Baseline;
   end if;

   if not Corpus then
      Put_Line ("evc_s076_run: " & Root & " absent, corpus skipped; "
                & "fixture: " & Line_Of (Fixture));
   else
      Put_Line ("evc_s076_run: " & Line_Of (Total)
                & "; baseline: " & Img (Regressions) & " regressions, "
                & Img (Improvements) & " improvements"
                & (if Update then " (recorded)" else "")
                & "; " & Img (Untriaged_Signatures) & " untriaged");
   end if;
   --  decision: an untriaged signature fails the run under UPDATE=1 too
   --  (the baseline is still recorded): a re-recording is for a change
   --  understood, and a signature without its triage line is not
   if (Regressions > 0 and then not Update) or else Untriaged_Signatures > 0
     or else Malformed_Triage > 0
   then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Run;

end S076_Main;
