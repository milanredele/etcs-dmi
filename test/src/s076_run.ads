--  ETCS on-board (EVC)
--  One SUBSET-076 test sequence replayed against the on-board (host
--  only): the steps of S076_Sequences.Loaded in order on the bench of
--  S076_Bench, each step ending in exactly one verdict.
--
--  A step is an input (I) or an expected output (O). Before it, the
--  train moves to the step's distance. An input is applied through the
--  ports (SIM power, TIU signals, the odometer, balise groups, the
--  driver on the DMI's touch screen, timers as time passing), then the
--  bench runs Settle_Cycles. An expectation is judged against what the
--  on-board output since the last input (the observation window of
--  S076_Bench), waiting at most Wait_Cycles more cycles per window for
--  it to come. Then the step's level and mode columns are judged
--  against the on-board's mode and level: the state must be the one
--  before or the one after the step (for an input, at the moment the
--  input arrives).
--
--  The verdicts: Passed; Failed (a signature "expected, got"); Not
--  judged with a Reason_T. A sequence is passed when every judged step
--  passed and nothing blocked it; failed at its first failed step (the
--  later failures are counted as "after the first failure"); blocked at
--  the step whose input (or whose level or mode) the runner or the
--  on-board cannot take yet: the steps before it are judged, the steps
--  after it are not run.

pragma Ada_2012;
with S076_Sequences; use S076_Sequences;

package S076_Run is

   Settle_Cycles : constant := 3;
   Wait_Cycles   : constant := 40;

   type Verdict_T is (Passed, Failed, Not_Judged, Not_Run);

   --  Why a step is not judged, or why a sequence is blocked (a fixed
   --  list)
   type Reason_T is
     (R_None,
      R_Radio,            -- the radio side the runner does not model
                          -- yet (the RBC data dialogues of the DMI,
                          -- the radio timers, the SM symbol; E5)
      R_Handover,         -- an RBC/RBC handover: the steps after the
                          -- transition order (packet 131) talk to a
                          -- second RBC, which the runner does not
                          -- tell apart yet (E5, 3.15.1)
      R_Radio_Infill,     -- radio infill (3.9, E7): message 37 from an
                          -- RIU, the radio infill request 153
      R_Level_3,          -- level 3, absent from 4.0.0 (M_LEVELTR 4 is
                          -- spare, 7.5.1.67)
      R_Version,          -- system version other than the 4.0 layout
                          -- (chapter 6, E7)
      R_Envelope,         -- the sequence is written for an on-board
                          -- whose highest version is 2.1 or 2.2 (6.4.2):
                          -- a version it expects, or a reaction to a
                          -- version of X 3, that ours (highest 3.0)
                          -- cannot give
      R_Euroloop,        -- Euroloop (E7)
      R_E6,               -- a function of phase E6 (VBC, set speed, ...)
      R_NTC,              -- NTC / STM (out of scope)
      R_ATO,              -- ATO (the ATO port has no payload yet)
      R_DMI_Internal,     -- DMI internal, no query of DMI_Core for it
      R_JRU_Not_Modelled, -- a SUBSET-027 message or field this JRU port
                          -- does not carry
      R_Not_Modelled,     -- an on-board input or output this on-board
                          -- does not have
      R_Unclassified,     -- vocabulary unclassified in the sibling
      R_Extractor,        -- the step line or the telegram could not be
                          -- read by the sibling's extractor
      R_Optional,         -- an optional or implementation dependent
                          -- step of the sequence that our on-board does
                          -- not take (its comment says so)
      R_S076_Defect,      -- a defect of SUBSET-076 against SUBSET-026
                          -- 4.0.0 (the Known list of S076_Run)
      R_Gamma,            -- a braking curve step whose ERA workbook's
                          -- train is a Gamma train: the runner enters
                          -- every train with the lambda model, the
                          -- pre-programmed braking model is E6 (B100)
      R_Old_Tool,         -- a Lambda curve step of an SV21 / SV22
                          -- sequence whose workbook is its own, filled by
                          -- the ERA tool without the build up time
                          -- reduction of A.3.12 (B170)
      R_Placement,        -- a curve step whose location is off its own
                          -- workbook while our status changed where the
                          -- workbook says (B173)
      R_Tool_Target,      -- a curve step whose workbook was computed with
                          -- the ERA tool's target type LoA/MRSP at 0 km/h
                          -- for the sequence's EOA (no SBI1, no T_bs
                          -- reduction, no release speed; B200)
      R_Factors,          -- a curve step whose workbook was computed with
                          -- other integrated correction factors than the
                          -- sequence's packet 3 or the A.3.2 defaults
                          -- (B200)
      R_Runner);          -- runner not implemented for this kind

   function Reason_Image (R : Reason_T) return String;

   type Result_T is record
      Verdict : Verdict_T := Not_Run;
      Reason  : Reason_T := R_None;
      --  for a failure: the normalised signature (expected, got); for a
      --  step not judged: what was not judged (the JRU message id, the
      --  DMI object); for a pass: what was checked
      Signature : Text_T;
      Detail    : Text_T;
      After_First_Failure : Boolean := False;
   end record;
   type Results_T is array (1 .. Max_Steps) of Result_T;

   type Outcome_T is (Seq_Passed, Seq_Failed, Seq_Blocked);

   Results : Results_T;
   Outcome : Outcome_T := Seq_Passed;
   --  the step (its number in the sequence) of the first failure or the
   --  block; 0 for a passed sequence
   Outcome_Step : Natural := 0;
   --  the index in Results of that step
   Outcome_Index : Natural := 0;
   Block_Reason : Reason_T := R_None;
   Block_Detail : Text_T;
   --  when a sequence both failed and was blocked later
   Blocked_Too  : Boolean := False;

   --  A loop message (a telegram tagged LOOP) whose header has Q_UPDOWN
   --  0 or Q_MEDIA 0, the first and the ninth bit (8.4.3.1): given like
   --  any other, the two bits not judged by the user's decision on
   --  B6084, the step flagged in the report
   function Loop_Header_Flagged (T : Telegram_T) return Boolean is
     (T.Loop_Tag and then T.Has_Bits and then T.Bits >= 9
      and then (Natural (T.Data (1)) < 128
                or else Natural (T.Data (2)) < 128));
   Loop_Flag_Note : constant String := "8.4.3.1: not judged (B6084)";

   --  The monitoring type a step's comment names in its form
   --  "M_SDMTYPE (Speed and distance monitoring type) = n (Name)": by the
   --  name, SUBSET-027 4.2.4.20 (0 ceiling, 1 target, 2 release speed
   --  monitoring), the number before it not read; -1 when none is named
   function SDM_Type_Named (Comment : String) return Integer;
   --  A step expecting the JRU message 20 with one M_SDMTYPE whose value
   --  is not the type its own comment names (the coordinator's runner
   --  rule: the value and the name contradict, the datum is the
   --  sequence's): its M_SDMTYPE is not judged, its other fields are, the
   --  step listed in the report
   function SDM_Type_Contradicted (St : Step_T) return Boolean;
   SDM_Type_Note : constant String :=
     "SUBSET-027 4.2.4.20: the value not judged (B6684)";

   --  Replay S076_Sequences.Loaded; Verbose prints a line per step
   procedure Run_Loaded (Verbose : Boolean);

end S076_Run;
