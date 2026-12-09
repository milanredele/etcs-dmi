--  ETCS on-board (EVC)
--  A SUBSET-076 test sequence in memory (host only), as the sibling
--  repository ../etcs-subset076 writes it (sequences/<SV>/*.scn, its
--  README.md "The .scn format" and "Executable step descriptions").
--
--  The reader keeps what the runner of the sequences (evc_s076_run)
--  executes and reports: the header (name, system version, feature),
--  the steps (number, row, distance, the level and mode before and
--  after, I/O, interface, the classified "input" / "expect" line, the
--  text for the report), the balise telegrams with their bits, the
--  radio messages (only to know that there are some), the DMI events
--  of the PDF ("dmi" lines: the data of a driver's entry), the timer
--  values found in the "var" rows, and the speed chart. Everything else
--  (comments of the PDF, workbook cells, raw lines) is passed over.
--
--  Bounded: a sequence with more steps, telegrams or chart points than
--  the limits below keeps the first ones and says so (Truncated). Never
--  raises on any content of a file.

pragma Ada_2012;
with Interfaces; use Interfaces;

package S076_Sequences is

   Max_Steps     : constant := 512;
   Max_Telegrams : constant := 96;
   Max_Messages  : constant := 160;
   Max_DMI       : constant := 48;
   Max_Points    : constant := 128;
   Max_Timers    : constant := 64;
   Max_Text      : constant := 1000;
   Max_Line      : constant := 512;
   Max_Bytes     : constant := 104;  -- an 830 bit telegram

   --  A short text (a word, a line), bounded
   type Text_T is record
      S : String (1 .. Max_Line) := (others => ' ');
      N : Natural := 0;
   end record;

   function Image (T : Text_T) return String is (T.S (1 .. T.N));
   function To_Text (S : String) return Text_T;

   --  A step's comment, bounded by Max_Text: the corpus's longest
   --  "comment:" line has 956 characters (SV21, SV22, SV30), 1571 of
   --  them in SV30 are longer than a Text_T
   type Comment_T is record
      S : String (1 .. Max_Text) := (others => ' ');
      N : Natural := 0;
   end record;

   function Image (T : Comment_T) return String is (T.S (1 .. T.N));

   type IO_T is (Input, Output, Unknown);

   --  The level and mode columns as the sequence writes them ("N/A",
   --  "L1", "SB", ...), kept as text: the runner maps them
   subtype Column_T is String (1 .. 4);

   type Step_T is record
      Number, Row : Natural := 0;
      --  the distance column, cm
      Dist_Cm     : Integer_64 := 0;
      Lvl_Before, Mode_Before, Lvl_After, Mode_After : Column_T :=
        (others => ' ');
      IO          : IO_T := Unknown;
      Interface_Name : Column_T := (others => ' ');
      --  the step line had the ten words of the format
      Well_Formed : Boolean := False;
      --  the "input ..." / "expect ..." line, verbatim; N = 0 when the
      --  step's text matched no classifier of the sibling
      Line        : Text_T;
      Text        : Text_T;     -- "text:" (cut to Max_Line)
      Comment     : Comment_T;  -- "comment:" (cut to Max_Text)
      Line_No     : Natural := 0;
      --  the test case of the step, the last "case <feature> <n>" line
      --  before it (0 0 before the first)
      Case_Feature, Case_No : Natural := 0;
   end record;
   type Steps_T is array (1 .. Max_Steps) of Step_T;

   type Byte_Array is array (Positive range <>) of Unsigned_8;

   --  A balise telegram (or a Euroloop or standalone packet block)
   type Telegram_T is record
      Step      : Natural := 0;
      Tag       : String (1 .. 16) := (others => ' ');  -- BG1d, LOOP
      Tag_Len   : Natural := 0;
      Part      : Natural := 1;                  -- k of k/n
      Parts     : Natural := 1;                  -- n
      Dist_Cm   : Integer_64 := 0;
      Rel_Cm    : Integer_64 := 0;               -- "rel": 0 when absent
      Has_Bits  : Boolean := False;
      Bits      : Natural := 0;
      Data      : Byte_Array (1 .. Max_Bytes) := (others => 0);
      M_Version : Integer := -1;                 -- -1: no var row
      --  the group's identity of its header, the first var rows NID_C and
      --  NID_BG (7.4.1.1, 7.5.1.85, 7.5.1.77); -1 when none
      NID_C, NID_BG : Integer := -1;
      --  the D_LEVELTR of its packet 41 by the Q_SCALE before it, cm
      --  (7.5.1.23, 7.5.1.130); -1 when none or 32767 (immediate)
      Scale       : Natural := 1;
      Leveltr_Cm  : Integer_64 := -1;
      --  the NID_PACKET of its var rows (255 left out)
      Packets   : Byte_Array (1 .. 24) := (others => 0);
      Packet_Count : Natural := 0;
      --  a var row M_LEVELTEXTDISPLAY 5: "no level" in the coding before
      --  4.0.0 (7.5.1.66 of 4.0.0 has it as 4, 5 is spare)
      Old_Level_Text : Boolean := False;
      --  a var row M_LEVELTR 4: an order to level 3, which 4.0.0 has
      --  no longer (7.5.1.67: 4 is spare)
      Level_3 : Boolean := False;
      Loop_Tag  : Boolean := False;
      Packet_Tag : Boolean := False;
   end record;
   type Telegrams_T is array (1 .. Max_Telegrams) of Telegram_T;

   --  An RBC message ("message" block): the message to the on-board of
   --  an input step, or the one an expectation describes. Data: the
   --  message from its first bit on (NID_MESSAGE), as the var rows give
   --  it (Has_Bits False when the extractor refused it); T_Train_At: the
   --  bit of each T_TRAIN var row (the header's, then the time stamp of
   --  the message answered: 8.4.4, messages 4, 5, 7, 8, 27, 28); the
   --  NID_PACKET of its var rows (255 left out)
   Max_Message_Bytes : constant := 160;   -- 1093 bits in the corpus
   type T_Train_At_T is array (1 .. 4) of Natural;
   type Message_T is record
      Step    : Natural := 0;
      Dist_Cm : Integer_64 := 0;
      NID     : Natural := 0;
      Has_Bits : Boolean := False;
      Bits    : Natural := 0;
      Data    : Byte_Array (1 .. Max_Message_Bytes) := (others => 0);
      T_Train_At : T_Train_At_T := (others => 0);
      T_Train_Count : Natural := 0;
      Packets : Byte_Array (1 .. 24) := (others => 0);
      Packet_Count : Natural := 0;
   end record;
   type Messages_T is array (1 .. Max_Messages) of Message_T;

   --  "dmi <step> <event> <name> | <data> | <delay>": the data part
   type DMI_Event_T is record
      Step  : Natural := 0;
      Event : Natural := 0;
      Data  : Text_T;
   end record;
   type DMI_Events_T is array (1 .. Max_DMI) of DMI_Event_T;

   --  A timer value or a national speed value of a var row
   --  (T_SECTIONTIMER, T_TEXTDISPLAY, ..., V_NVALLOWOVTRP, ...):
   --  the name, the value as coded, the step of its telegram / message
   type Timer_T is record
      Name  : Column_T := (others => ' ');
      Name_Text : Text_T;
      Value : Unsigned_64 := 0;
      Step  : Natural := 0;
   end record;
   type Timers_T is array (1 .. Max_Timers) of Timer_T;

   --  The speed chart (chart speedprofile): metres and km/h
   type Point_T is record
      X_M, V_Kmh : Long_Float := 0.0;
   end record;
   type Points_T is array (1 .. Max_Points) of Point_T;
   Max_Charts : constant := 8;
   type Chart_Ends_T is array (1 .. Max_Charts) of Natural;

   --  The braking curve results of the ERA braking curves tool filled by
   --  the test authors (a workbook's "curves <sheet>" block: "limit",
   --  "curve-columns" and "curve" lines, README of the sequences, "The
   --  .scn format"). Limits: the tool's table 3, the locations of the
   --  supervision limits at the initial speed, in metres counted from
   --  the target (the speeds in km/h). Curves: per sampled speed (km/h),
   --  the distance of each curve from the target, m; the rows between
   --  two sampled ones are linear (Curve_Distance). No_Value where the
   --  sheet has none. Names and columns not listed here are skipped.
   Max_Curve_Sets : constant := 10;    -- 9 workbooks in a sequence
   Max_Curve_Rows : constant := 340;   -- 330 rows in a set
   No_Value       : constant Long_Float := -1.0E12;
   type Limit_Name_T is
     (Initial_Speed, Perturbation, Indication, Permitted, Warning, SBI,
      EBI, Start_RSM, Release_Speed);
   type Curve_Column_T is
     (EBD, SBD, EBI, SBI1, SBI2, SBI, Warning, Permitted, Indication,
      GUI_EOA, EBI_Release);
   type Limits_T is array (Limit_Name_T) of Long_Float;
   type Distances_T is array (Curve_Column_T) of Long_Float;
   type Curve_Row_T is record
      Speed_Kmh : Long_Float := 0.0;
      D         : Distances_T := (others => No_Value);
   end record;
   type Curve_Rows_T is array (1 .. Max_Curve_Rows) of Curve_Row_T;

   --  B290, B291: the workbook's sheet "Integrated correction factors"
   --  (the values in force the workbook cached; README of the sequences,
   --  "The .scn format") and its tool's option buttons. A step table
   --  holds ten rows of (speed km/h or length m, factor), No_Value where
   --  the sheet has none; two rows a step (from, to), so the factor at X
   --  is that of the first row whose X is at least X, else of the last
   --  given (Sheet_Factor)
   type Sheet_Row_T is record
      X, K : Long_Float := No_Value;
   end record;
   type Sheet_Table_T is array (1 .. 10) of Sheet_Row_T;
   type Sheet_Tables_T is (Kv_Freight, Kv_A, Kv_Interpolated, Kv_B, Kr);
   type Sheet_Set_T is array (Sheet_Tables_T) of Sheet_Table_T;
   --  a pair of option buttons: Unknown when neither is given
   type Choice_T is (Unknown, First, Second);
   type Train_Type_T is (Unknown, Freight_G, Freight_P, Passenger_P);
   type Sheet_T is record
      Present    : Boolean := False;   -- any cell of the sheet
      Tables     : Sheet_Set_T;
      A_NVP12, A_NVP23, Kt_Int : Long_Float := No_Value;
      Train_Type : Train_Type_T := Unknown;   -- Train (main)
      Gamma      : Choice_T := Unknown;       -- First Gamma, Second Lambda
      Target     : Choice_T := Unknown;       -- First EoA_SvL, Second LoA_MRSP
      Release    : Choice_T := Unknown;       -- First fixed, Second OB
      --  B225: the fixed release speed of Track!E2, km/h
      Release_Kmh : Long_Float := No_Value;
      --  the tool's confidence interval: Train (main)!D9 m + D10 % of
      --  the distance from the relocation balise Track!F2 (a second one
      --  F3), its location accuracy G2, the consist in front of the
      --  engine beyond its nominal length F17 - D16 (m)
      CI_A_M, CI_Pct, CI_Reloc_M, CI_Reloc2_M, CI_Locacc_M,
      CI_Front_Nom_M, CI_Front_Max_M : Long_Float := No_Value;
      --  whether the tool computed a guidance curve: the radio pair
      --  National values!Q_NVGUIPERM_yes (First) / _no (Second)
      Gui        : Choice_T := Unknown;
   end record;

   --  The workbook's sheet "Brake parameters (gamma)", its cells
   --  as numbers by combination (1 columns G to K, 2 columns S to W):
   --  the speed column (H, T, km/h), the value column (J, V: m/s² or
   --  a factor) and the time column (K, W, s) by row. A step function
   --  starts at a row First: V0 at First, V_k at First + 2 k - 1 (k 1
   --  to 7, v7 the last), AD_k (or the factor k) at First + 2 k; the
   --  rows below
   Gamma_Rows : constant := 90;
   Gamma_Emergency_Row       : constant := 7;    -- A_brake_emergency
   Gamma_Kdry_Row            : constant := 23;   -- Kdry_rst (V, EBCL)
   Gamma_Kwet_Row            : constant := 38;   -- Kwet_rst (V)
   Gamma_T_Emergency_Row     : constant := 52;   -- T_brake_emergency
   Gamma_Service_Row         : constant := 54;   -- A_brake_service
   Gamma_T_Service_Row       : constant := 68;   -- T_brake_service
   Gamma_Normal_Row          : constant := 70;   -- A_brake_normal_service
   Gamma_T_Emergency_React_Row : constant := 85;
   Gamma_T_Service_React_Row : constant := 86;
   type Gamma_Column_T is (Speed_Column, Value_Column, Time_Column);
   type Gamma_Cells_T is
     array (1 .. 2, Gamma_Column_T, 1 .. Gamma_Rows) of Long_Float;
   --  the special brakes of a combination (rows 6 regenerative, 7 eddy
   --  current, 8 magnetic shoe; X in column B for combination 1, C for
   --  combination 2, "Brake inhibition of special brake(s) area")
   type Gamma_Brakes_T is array (1 .. 2, 6 .. 8) of Boolean;
   type Gamma_Sheet_T is record
      Present : Boolean := False;   -- a number of the sheet read
      Cells   : Gamma_Cells_T := (others => (others => (others => No_Value)));
      Brakes  : Gamma_Brakes_T := (others => (others => False));
      --  the confidence level the sheet's Kdry_rst is for (the cell
      --  EBCL0 .. EBCL9 that is 1); -1 none
      EBCL    : Integer := -1;
      --  the workbook's train interfaces (Train (main)): the traction
      --  cut-off time D4 in s, the option buttons of the service brake
      --  and traction cut-off interfaces (3.13.2.2.7.1, 3.13.2.2.8.1)
      T_Traction_Cut_Off : Long_Float := No_Value;
      Service_Brake      : Boolean := True;
      Traction_Cut_Off   : Boolean := True;
      --  the nominal rotating mass in % (Train (main)!D19, the row
      --  labelled so in column C) and whether the tool takes it (the
      --  option button RotatingMassEnter; else RotatingMassUnknown)
      M_Rotating_Nom     : Long_Float := No_Value;
      Rotating_Known     : Boolean := False;
      --  the correction factors for gradient on the normal service
      --  deceleration, Kn+ and Kn- in m/s2 (3.13.2.2.9.2), of the sheet
      --  Gradient correction factors: (speed km/h, Kn) by row, two rows
      --  a step as in the tables of Sheet_T, Kn+ from A4:B13, Kn- from
      --  C4:D13 (the labels in row 3); No_Value where the file has none
      Kn_Plus, Kn_Minus  : Sheet_Table_T;
   end record;

   --  Where the gamma sheet of a sequence comes from. The old tool's
   --  sheets (SV21, SV22) lack the reaction times, rows 85 and 86: a
   --  sequence whose gamma curve sets are all copies of its SV30
   --  twin's (curves-from) takes the twin's whole sheet, the one the
   --  curves were computed with (Twin_Sheet); one with curve sets of
   --  its own takes the twin's two times alone (Twin_Times: the old
   --  tool's rows equal the twin's, so they hold the same reaction
   --  times); a twin whose train is a lambda train has none to give
   --  (Twin_Lambda), the block stays
   type Gamma_From_T is (Own_Sheet, Twin_Sheet, Twin_Times, Twin_Lambda);

   --  The factor of the step table T at X (No_Value when T is empty)
   function Sheet_Factor (T : Sheet_Table_T; X : Long_Float)
                          return Long_Float;

   --  B370: a workbook's gradient profile (Track!I, J from row 3: the
   --  boundaries from the origin, m, and the gradient of each segment
   --  from its boundary to the next, permille, positive uphill) and the
   --  distance from the origin to the target (Track!B3, m)
   Max_Grades : constant := 8;
   type Grade_Values_T is array (1 .. Max_Grades) of Long_Float;
   type Grades_T is record
      Bounds      : Grade_Values_T := (others => 0.0);
      Bound_Count : Natural := 0;
      Permil      : Grade_Values_T := (others => 0.0);
      Grade_Count : Natural := 0;
      Target_M    : Long_Float := 0.0;
   end record;

   type Curve_Set_T is record
      Workbook  : Text_T;          -- the .xlsm file name
      Sheet     : Text_T;          -- "Curves Gamma train", ...
      --  the block is the copy of the SV30 twin's (a "curves-from <name>"
      --  line right after "curves <sheet>"; plan section 13 round 17):
      --  the name of that SV30 sequence
      From_Twin : Boolean := False;
      Twin      : Text_T;
      --  B200: the target speed of its workbook (Track!B2, km/h;
      --  No_Value when not given) and whether that workbook's gradient
      --  profile is flat (every Track!J value 0)
      Target_Kmh : Long_Float := No_Value;
      Flat       : Boolean := True;
      Grades     : Grades_T;
      --  B290, B291: its workbook's factor sheet and option buttons
      Cells      : Sheet_T;
      --  A set of a Gamma train whose gamma sheet is not the
      --  sequence's (Sequence_T.Gamma, the train the bench installs)
      Gamma_Other : Boolean := False;
      Limits    : Limits_T := (others => No_Value);
      Rows      : Curve_Rows_T;
      Row_Count : Natural := 0;
   end record;
   type Curve_Sets_T is array (1 .. Max_Curve_Sets) of Curve_Set_T;

   --  B200: the integrated correction factors of the sequence's packets
   --  3 (the first Max_P3, in file order), at the resolutions of 7.5.1:
   --  Kv_int of set 0 by speed step (V_NVKVINT, km/h), Kr_int by train
   --  length step (L_NVKRINT, m), Kt_int; Given is Q_NVKINT 1, else the
   --  packet means the defaults of A.3.2
   Max_K_Steps : constant := 8;
   Max_P3      : constant := 6;
   type K_Step_T is record
      From : Natural := 0;           -- km/h for Kv_int, m for Kr_int
      K    : Long_Float := 0.0;
   end record;
   type K_Steps_T is array (1 .. Max_K_Steps) of K_Step_T;
   type Factors_T is record
      Given    : Boolean := False;
      Kv       : K_Steps_T;
      Kv_Count : Natural := 0;
      Kr       : K_Steps_T;
      Kr_Count : Natural := 0;
      Kt       : Long_Float := 1.1;
      --  B280: the packet's own country (its first NID_C) and that of
      --  the balise telegram carrying it (the header's NID_C; 0 for a
      --  message)
      Country, Group_Country : Natural := 0;
   end record;
   type Factor_Sets_T is array (1 .. Max_P3) of Factors_T;

   --  B471, B472: the train of the packet 11 (Validated train data) of a
   --  message 129: the distance of the message, M_AXLELOADCAT,
   --  M_LOADINGGAUGE and the M_VOLTAGE list as a bit mask (bit n for
   --  M_VOLTAGE n, as EVC_Config.Voltages), the cant deficiency and the
   --  other international train categories NC_CDTRAIN and NC_TRAIN
   --  (7.5.1.82.2, 7.5.1.84); -1 for a field not given
   Max_Trains : constant := 4;
   type Train_T is record
      Dist_Cm : Integer_64 := 0;
      Axle_Load, Gauge, Voltages : Integer := -1;
      CD_Train, Other_Train : Integer := -1;
   end record;
   type Trains_T is array (1 .. Max_Trains) of Train_T;

   type Sequence_T is record
      Name      : Text_T;
      SV        : Natural := 0;     -- 21, 22, 30
      Feature   : Text_T;
      Steps     : Steps_T;
      Step_Count : Natural := 0;
      Telegrams : Telegrams_T;
      Telegram_Count : Natural := 0;
      Messages  : Messages_T;
      Message_Count : Natural := 0;
      DMI       : DMI_Events_T;
      DMI_Count : Natural := 0;
      Timers    : Timers_T;
      Timer_Count : Natural := 0;
      Chart     : Points_T;
      Chart_Count : Natural := 0;
      --  B303: the chart of a reverse movement ("speedprofile-reverse",
      --  its points by increasing location, the speed without its sign)
      Rev       : Points_T;
      Rev_Count : Natural := 0;
      --  B4324: every chart of each kind in the order of the file, one
      --  per run in that direction (a sequence that reverses and goes on
      --  has a chart for each leg): the points of all of them in a row,
      --  the last point of the K-th at Fwd_Ends (K), Rev_Ends (K); Chart
      --  and Rev above keep the first
      All_Fwd, All_Rev     : Points_T;
      Fwd_Ends, Rev_Ends   : Chart_Ends_T := (others => 0);
      Fwd_Charts, Rev_Charts : Natural := 0;
      --  B160: the axis of its charts (see Calibrated): the speed drawn
      --  for standstill and the scale; 0 and 1 when not calibrated
      Chart_Zero  : Long_Float := 0.0;
      Chart_Scale : Long_Float := 1.0;
      --  B9525, B9465: its "mrsp" line is drawn in corners, ERA's
      --  corrected image (see On_Mrsp_Chart): the first point of each
      --  speed profile leg is drawn at the metres of its start taken as
      --  pixels, and a reverse leg above the zero
      Chart_Corner : Boolean := False;
      Truncated : Boolean := False;
      --  a "workbook" line: the braking curves are those of the ERA
      --  braking curve workbook's train (not the Train Data entered)
      Workbook  : Boolean := False;
      --  its train: the length (Train (main)!D18, m) and the brake
      --  percentage (Brake parameters (lambda)!F2); 0 when not given
      WB_Length, WB_Lambda : Natural := 0;
      --  the emergency brake percentage the tool computed its EBD with
      --  (Brake parameters (lambda)!F3; 100 in every workbook)
      WB_Lambda_EB : Natural := 0;
      --  B225: the V_RELEASEDP of its packets 12 and 15 (7.5.1.157, 5
      --  km/h; 126 and 127 left out), the first Max_P3
      Release_DP : K_Steps_T;
      Release_DP_Count : Natural := 0;
      --  B140: a V_RELEASEDP 126 given (the release speed calculated on
      --  board, 3.13.9.4.6)
      Release_OB : Boolean := False;
      --  B200: its packets 3
      P3       : Factor_Sets_T;
      P3_Count : Natural := 0;
      --  its brake position (Train (main), "Current brake position:"):
      --  0 not given, 1 passenger in P, 2 freight in P, 3 freight in G
      WB_Brake_Position : Natural := 0;
      --  The gamma sheet of its first workbook whose train is a
      --  Gamma train (Train (main)!Gamma 1); Gamma_Sets and Lambda_Sets
      --  count its curve sets of either train
      Gamma : Gamma_Sheet_T;
      Gamma_From : Gamma_From_T := Own_Sheet;
      Gamma_Sets, Lambda_Sets : Natural := 0;
      --  B471, B472: the trains of the packets 11 of its messages 129, the
      --  first Max_Trains
      Trains      : Trains_T;
      Train_Count : Natural := 0;
      --  its braking curve results, in the order of the workbooks
      Curves      : Curve_Sets_T;
      Curve_Count : Natural := 0;
   end record;

   --  The sequence read last (Read): too big for a stack, one at a time
   Loaded : aliased Sequence_T;

   --  B471: the train of the first message 129 at or after a location,
   --  else of the last one; all fields -1 when the sequence has none
   function Train_At (S : Sequence_T; Dist_Cm : Integer_64) return Train_T;

   --  B472: the traction systems of the sequence's engine as M_VOLTAGE
   --  bits: those of its first packet 11, else Default; bit 0 added when
   --  a step's comment says it "is able to run on a line not fitted with
   --  any traction system" (3.12.2.3.1)
   function Engine_Voltages (S : Sequence_T; Default : Natural)
                             return Natural;

   --  Read the sequence file at Path into Loaded; Ok is False when the
   --  file could not be read
   procedure Read (Path : String; Ok : out Boolean);

   --  The data part of the "dmi" line of Step ("LEVEL=1"), "" when none
   function DMI_Data (S : Sequence_T; Step : Natural) return String;

   --  The speed of the chart at X_M metres, km/h; -1.0 without a chart
   function Chart_Speed (S : Sequence_T; X_M : Long_Float) return Long_Float;
   --  B303: the same of the reverse movement's chart, -1.0 without one
   function Chart_Speed_Reverse (S : Sequence_T; X_M : Long_Float)
     return Long_Float;
   --  B4324: the speed of the K-th chart of a direction (Forward: the
   --  speedprofile charts, else the reverse ones) at X_M, -1.0 without it,
   --  and its first and last location (0.0 without it)
   function Chart_Speed_Of (S : Sequence_T; Forward : Boolean; K : Positive;
                            X_M : Long_Float) return Long_Float;
   function Chart_From (S : Sequence_T; Forward : Boolean; K : Positive)
     return Long_Float;
   function Chart_To (S : Sequence_T; Forward : Boolean; K : Positive)
     return Long_Float;

   --  B160: the speed of the language for a speed V_Kmh read from a
   --  chart of S (forward or reverse, without its sign), km/h, at least
   --  0. The charts are drawings: their axis is offset (standstill is
   --  drawn at -2.0 to +4.0 km/h, the first point of the "mrsp" chart)
   --  and scaled (0.95 to 1.09). The plateaus of the "mrsp" chart are
   --  speeds of the language (multiples of 5 km/h: V_STATIC, V_MAIN, the
   --  national values), so the scale is the one that puts every plateau
   --  higher than 3 km/h above the zero within 0.5 km/h of a multiple of
   --  5 km/h, searched from 0.90 to 1.10 by 0.0005; within the
   --  interval of the scales that fit, the least squares fit of the
   --  plateaus to their multiples of 5. Where more than one interval
   --  fits (too few plateaus: 39.6 and 80.9 fit 40 and 80, or 45 and
   --  90) the one holding the scale of the chart's family (the old
   --  drawings fall into families by their zero, each with one scale:
   --  zero -1.9, 415 sequences of SV30, 0.954 to 0.963; -1.8, 221, 0.962
   --  to 0.973; 0.3, 174, 1.065 to 1.091; and five smaller ones), else
   --  the one nearest 1; where none fits, the family's scale, else the
   --  scale 1. The zero is always subtracted. ERA's corrected images
   --  (drawn in corners, see On_Mrsp_Chart) have no family: among the
   --  scales that fit their plateaus to the round ceilings, the one
   --  nearest to 1 is taken, which is 1 itself whenever 1 lies in the
   --  interval that fits; where none fits, the scale is 1
   function Calibrated (S : Sequence_T; V_Kmh : Long_Float)
     return Long_Float
   is (Long_Float'Max (0.0, (V_Kmh - S.Chart_Zero) * S.Chart_Scale));

   --  The distance from the target of Column of C at V_Kmh, m, linear
   --  between the two sampled rows around it; No_Value outside the rows
   --  or where either row has no value
   function Curve_Distance
     (C : Curve_Set_T; Column : Curve_Column_T; V_Kmh : Long_Float)
      return Long_Float;

   --  Print the braking curve results of S (VERBOSE=1 of one sequence):
   --  per set its workbook, sheet, rows, limits, and the curves at its
   --  initial speed
   procedure Put_Curves (S : Sequence_T);

   --  The corrections of mechanical habits of SUBSET-076 (B9275, the
   --  user's decision of 2026-12-06): a value a sequence carries in a
   --  code the clause does not give, replaced where the file itself
   --  shows the intended one; the sequences in the sibling stay as
   --  extracted. M1 and M7 correct a telegram as the on-board receives
   --  it (its bits, at its reading by Read), M4 and M5 an expectation
   --  as the runner judges it (S076_Run). A sequence that passes with
   --  one is counted apart from a plain pass (S076_Main).
   type Correction_T is (M1, M4, M5, M7);
   type Correction_Set_T is array (Correction_T) of Boolean;
   No_Correction : constant Correction_Set_T := (others => False);

   --  The table of the corrections: what is replaced by what, and the
   --  clause that gives the replacement
   function Correction_Text (C : Correction_T) return String is
     (case C is
         when M1 => "M_LEVELTEXTDISPLAY 5 of a telegram of version 3.x"
                    & " (spare) read as 4, no level sub-condition: the"
                    & " value 5 is no level in the table of 2.x"
                    & " (SUBSET-026 7.5.1.66, 6.5.1.5.27.4)",
         when M4 => "DMI_SYMB_STATUS Bit27 (MO12, Non-leading) expected"
                    & " in record 21 after the Full Supervision symbol"
                    & " judged as Bit26 (MO11) (SUBSET-027 4.2.4.21, DMI"
                    & " 13.3.1.1)",
         when M5 => "M_MODE 21 (spare) expected on a step whose own mode"
                    & " column is LS judged as 12, Limited Supervision"
                    & " (SUBSET-026 7.5.1.72)",
         when M7 => "M_VERSION 110 0000 of a telegram of an SV30"
                    & " sequence that names no version read as 011 0000,"
                    & " version 3.0 (SUBSET-026 7.5.1.79)");

   --  The corrections applied in the sequence replayed (Note_Correction),
   --  reset by Read; Trace_Corrections prints each application
   Applied : Correction_Set_T := No_Correction;
   --  the step of each correction's last application
   Applied_At : array (Correction_T) of Natural := (others => 0);
   Trace_Corrections : Boolean := False;
   procedure Note_Correction (C : Correction_T; Step : Natural);

   --  The ids of S joined by "+" ("M1+M4"), "" when none
   function Image (S : Correction_Set_T) return String;

   --  The corrections made in telegram I of Loaded at its reading: given
   --  to Note_Correction when the runner gives the telegram
   function Telegram_Corrections (I : Positive) return Correction_Set_T;

   --  B9465: the speed drawn at X_M on the K-th chart of a direction of
   --  a corrected image (Chart_Corner) whose leg began at Start_M, the
   --  location where the train changed direction: the leg's first point
   --  (a standstill, drawn at the metres of its start taken as pixels)
   --  is taken there; as Chart_Speed_Of otherwise
   function Chart_Speed_Started (S : Sequence_T; Forward : Boolean;
                                 K : Positive; X_M, Start_M : Long_Float)
                                 return Long_Float;

end S076_Sequences;
