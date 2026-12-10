--  evc_curve_probe: the locations of the on-board's supervision limits
--  before a target, measured on the whole on-board (EVC_Core through
--  EVC_Test_Support): a train is placed at a constant speed at a
--  distance before the target, the core runs four cycles, and the
--  distance where the supervision status of MSG_SPEED_STATE reaches
--  Indication, Overspeed (the Permitted limit), Warning, Intervention
--  (the SBI) and where the emergency brake is commanded (the EBI) is
--  bisected to the metre. Host only (B174).
--
--  Arguments, key=value, every one optional:
--    lambda=109 length=750 pos=pp|fp|fg vmax=200 tco=0.5 (s)
--    target=2300 (m from the origin of the gradient profile)
--    loa=30 (km/h: a target speed at the target; else an EOA)
--    svl=450 (m beyond the EOA) release=30 (km/h, EOA only; a release
--      speed calculated on-board is given here as its value)
--    grad=0:0,1000:-5 (start m : gradient per mille, positive uphill)
--    kv=0:0.96,100:0.9 (km/h : factor, freight / all trains)
--    kvp=... (passenger set, same form) kr=0:1.0,250:0.9 (m : factor)
--    kt=1.0 ebcl=9 inhsmic=0|1 gui=0|1 sbtsm=0|1
--    adhesion=1400:2350 (m: one reduced adhesion area) redadh=0.7
--      (m/s2: A_NVMAXREDADH1 .. 3 alike)
--    ci=0 (m: the confidence interval, max safe front end = estimated
--      front end + ci, min safe front end = estimated front end - ci)
--    odo=13:3:0 (instead of ci: a + p % of the distance from the
--      relocation balise at <from> m to the estimated front end, the
--      workbook's odometer inaccuracy and the balise's location accuracy)
--    vura=0|f41|<km/h> (V_max - V_est the odometer reports: f41 the
--      speed accuracy of SUBSET-041, 2 km/h up to 30 km/h, then up to
--      12 km/h at 500 km/h)
--    ceiling=<km/h> (the MRSP, default the highest speed + 20)
--    speeds=50,55,60
--    drive=<m> (B195: instead of the bisection, a continuous run at the
--      highest speed from <m> before the target, the state carried
--      from cycle to cycle; one line per change: distance, status,
--      V_Perm, V_SBI, target speed @ distance / 10, monitoring, SB, EB)
--    dip=<m>:<km/h> (with drive: the speed of the one cycle where the
--      train passes <m>, as the SUBSET-076 runner's last cycle before a
--      location reports it)
--    gamma=<sequence .scn>:<set> (a gamma train: the sequence's sheet
--      "Brake parameters (gamma)" read and built as the SUBSET-076
--      runner installs it, S076_Bench.Build_Gamma; lambda and pos are
--      then not used; exit status 3 with "refused: <why>" when the
--      curves set is not of that sheet or the sheet lacks a number)
--    mrot=15 (M_rotating_nom, %; after gamma=, which sets the sheet's
--      train with none)
--    knp=2.0 knm=2.0 (Kn+, Kn- of the normal service brake, m/s2, one
--      step for every speed, or the steps "25:2,55:2,100:0" by upper
--      speed in km/h, the last one open ended; after gamma=, which sets
--      the sheet's Gradient correction factors where the file has them)
--    nsb=0.6 (the normal service models of the train, m/s2, in the form
--      of knp: the three models of both sets, A_SB01 and A_SB12 0, so
--      a train of the conversion model gets its guidance curve as an
--      image of format version 8 gives it; after gamma=)
--    avadh=0.5 (M_NVAVADH) and, after gamma=, a term changed by hand:
--      kdry=0.8 kwet=0.8 (every step), tbe=2.5 tbs=2.5 (s, the
--      equivalent build up times), aeb=0.9 (A_brake_emergency scaled)
--  Output: one line per speed: the distances (m) from the max safe
--  front end to the target of I, P, W, SBI, EBI, the same from the
--  estimated front end, and V_Perm / V_SBI displayed (km/h) with the
--  train on the Permitted limit (3.13.9.3.5.7). -1: above the limit
--  everywhere up to 6000 m; -2: not even at the target.
with Ada.Text_IO;      use Ada.Text_IO;
with Ada.Command_Line; use Ada.Command_Line;
with Ada.Strings.Fixed;
with Interfaces;       use Interfaces;
with EVC_Test_Support; use EVC_Test_Support;
with EVC_Supervision_Input;
with EVC_Distances;
with EVC_Limits;
with EVC_Fixed;
with EVC_Config;
with S076_Sequences;
with S076_Bench;

procedure EVC_Curve_Probe is
   package SIn renames EVC_Supervision_Input;
   package SQ renames S076_Sequences;

   --  the target sits Shift beyond its given distance, so that the
   --  train is never behind the origin of the coordinates
   Shift_M : constant := 10_000;
   Max_D_M : constant := 6_000;

   Base     : SIn.Snapshot_T := Base_Snapshot;
   Target_M : Integer := 2_000;
   LOA_Kmh  : Integer := -1;
   SvL_M    : Integer := 0;
   Rel_Kmh  : Long_Float := 0.0;
   CI_Cm    : Integer_64 := 0;
   --  odo=<m>:<%>:<from m>: Odo_Pct < 0 none
   Odo_A_Cm   : Long_Float := 0.0;
   Odo_Pct    : Long_Float := -1.0;
   Odo_From_M : Integer := 0;
   Vura     : Integer := 0;        -- cm/s; -1: SUBSET-041
   Ceiling  : Integer := -1;
   Speeds   : String (1 .. 400) := (others => ' ');
   Speeds_L : Natural := 0;
   Drive_M  : Integer := -1;      -- drive=<m>: a continuous run from there
   Dip_M    : Integer := -1;      -- dip=<m>:<km/h>: one cycle's speed
   Dip_V    : Natural := 0;
   --  gamma=: the curves set is not the gamma train the probe can build
   Refused  : Boolean := False;
   Refused_Status : constant Exit_Status := 3;

   function To_LF (S : String) return Long_Float is
     (Long_Float'Value
        (if Ada.Strings.Fixed.Index (S, ".") = 0 then S & ".0" else S));
   function Milli (S : String) return Natural is
     (Natural (To_LF (S) * 1_000.0));
   function Img (N : Integer) return String is
     (Ada.Strings.Fixed.Trim (Integer'Image (N), Ada.Strings.Left));

   --  The pairs "a:b,c:d" of a list, one at a time
   procedure Next_Pair (S : String; From : in out Positive;
                        A, B : out Long_Float) is
      Comma : Natural := Ada.Strings.Fixed.Index (S, ",", From);
      Colon : Natural;
   begin
      if Comma = 0 then
         Comma := S'Last + 1;
      end if;
      Colon := Ada.Strings.Fixed.Index (S (From .. Comma - 1), ":");
      A := To_LF (S (From .. Colon - 1));
      B := To_LF (S (Colon + 1 .. Comma - 1));
      From := Comma + 1;
   end Next_Pair;

   function Kv_Of (S : String) return SIn.Kv_Set_T is
      R    : SIn.Kv_Set_T;
      From : Positive := S'First;
      A, B : Long_Float;
   begin
      while From <= S'Last and then R.Count < SIn.Max_Kv_Steps loop
         Next_Pair (S, From, A, B);
         R.Count := R.Count + 1;
         R.Steps (R.Count) := (Cms (A), Natural (B * 1_000.0));
      end loop;
      return R;
   end Kv_Of;

   --  Kn+ or Kn- (3.13.2.2.9.2): "Kn" one open ended step, or the
   --  steps "upper km/h:Kn,..." (m/s2), the last one open ended
   function Kn_Of (S : String) return SIn.Decel_Curve_T is
      R    : SIn.Decel_Curve_T := SIn.No_Decel_Curve;
      From : Positive := S'First;
      A, B : Long_Float;
   begin
      if Ada.Strings.Fixed.Index (S, ":") = 0 then
         R.Count := 1;
         R.Steps (1) := (SIn.Speed_Cms_T'Last, Natural (Long_Float'Value (S) * 1_000.0));
         return R;
      end if;
      while From <= S'Last and then R.Count < SIn.Max_Curve_Steps loop
         Next_Pair (S, From, A, B);
         R.Count := R.Count + 1;
         R.Steps (R.Count) := (Cms (A), Natural (B * 1_000.0));
      end loop;
      if R.Count > 0 then
         R.Steps (R.Count).Speed := SIn.Speed_Cms_T'Last;
      end if;
      return R;
   end Kn_Of;

   function Kr_Of (S : String) return SIn.Kr_Set_T is
      R    : SIn.Kr_Set_T;
      From : Positive := S'First;
      A, B : Long_Float;
   begin
      while From <= S'Last and then R.Count < SIn.Max_Kv_Steps loop
         Next_Pair (S, From, A, B);
         R.Count := R.Count + 1;
         R.Steps (R.Count) :=
           (EVC_Distances.Length_T (A * 100.0), Natural (B * 1_000.0));
      end loop;
      return R;
   end Kr_Of;

   --  the gradient profile, shifted; its first segment reaches back to 0
   procedure Set_Gradient (S : String) is
      G    : SIn.Gradient_Profile_T renames Base.Gradients;
      From : Positive := S'First;
      A, B : Long_Float;
   begin
      G.Count := 0;
      while From <= S'Last and then G.Count < SIn.Max_Gradient_Segments
      loop
         Next_Pair (S, From, A, B);
         G.Count := G.Count + 1;
         G.Segments (G.Count) :=
           (Start    => (if G.Count = 1 then 0
                         else EVC_Distances.Cm_T ((A + Long_Float (Shift_M))
                                                  * 100.0)),
            Gradient => Integer (B));
      end loop;
   end Set_Gradient;

   procedure Refuse (Why : String) is
   begin
      Put_Line (Standard_Error, "refused: " & Why);
      Refused := True;
   end Refuse;

   --  gamma=<sequence .scn>:<set>: the gamma train of the sequence's
   --  sheet "Brake parameters (gamma)" as the SUBSET-076 runner reads it
   --  (S076_Sequences.Read) and installs it (S076_Bench.Build_Gamma: the
   --  models by combination, Kdry_rst of the sheet's EBCL for every
   --  M_NVEBCL, Kwet_rst), the special brakes the sheet fits and its
   --  train interfaces. Refused: the set is not of the sequence's gamma
   --  sheet (Curve_Set_T.Gamma_Other) or a number of the sheet is missing
   procedure Set_Gamma_Train (Value : String) is
      Colon : constant Natural :=
        Ada.Strings.Fixed.Index (Value, ":", Ada.Strings.Backward);
      Path  : constant String :=
        (if Colon = 0 then Value else Value (Value'First .. Colon - 1));
      Set_N : constant Positive :=
        (if Colon = 0 then 1 else Positive'Value (Value (Colon + 1 .. Value'Last)));
      Ok    : Boolean;
      G     : EVC_Config.Gamma_T;
      TD    : SIn.Train_Data_T renames Base.Train_Data;
   begin
      SQ.Read (Path, Ok);
      if not Ok or else not SQ.Loaded.Gamma.Present then
         Refuse ("no gamma sheet read in " & Path);
         return;
      elsif Set_N > SQ.Loaded.Curve_Count
        or else Ada.Strings.Fixed.Index
          (SQ.Image (SQ.Loaded.Curves (Set_N).Sheet), "Gamma") = 0
      then
         Refuse ("curves block" & Positive'Image (Set_N)
                 & " is not a Gamma set of the runner's reading");
         return;
      elsif SQ.Loaded.Curves (Set_N).Gamma_Other then
         Refuse ("the set's gamma sheet is not the sequence's"
                 & " (Curve_Set_T.Gamma_Other)");
         return;
      end if;
      S076_Bench.Build_Gamma (SQ.Loaded.Gamma, False, G);
      if S076_Bench.Gamma_Gap /= "" then
         Refuse ("the gamma sheet lacks " & S076_Bench.Gamma_Gap);
         return;
      end if;
      TD.Model := SIn.Gamma;
      TD.A_Brake_Emergency := G.A_Brake_Emergency;
      TD.A_Brake_Service := G.A_Brake_Service;
      TD.A_Brake_Normal := G.A_Brake_Normal;
      TD.T_Brake_Emergency := G.T_Brake_Emergency;
      TD.T_Brake_Service := G.T_Brake_Service;
      TD.Has_Regenerative := SQ.Loaded.Gamma.Brakes (1, 6);
      TD.Has_Eddy_Current := SQ.Loaded.Gamma.Brakes (1, 7);
      TD.Has_Magnetic_Shoe := SQ.Loaded.Gamma.Brakes (1, 8);
      Base.Extra.Train := G.Extra;
      Base.Extra.Config.Service_Brake_Command :=
        SQ.Loaded.Gamma.Service_Brake;
      Base.Extra.Config.Traction_Cut_Off := SQ.Loaded.Gamma.Traction_Cut_Off;
   end Set_Gamma_Train;

   --  kdry=, kwet=: every step's factor; tbe=, tbs=: the equivalent
   --  build up time of every combination (s); aeb=: A_brake_emergency
   --  of every combination scaled (a term probe of a gamma train)
   procedure Set_Gamma_Term (Key, Value : String) is
      X : SIn.Train_Data_Extra_T renames Base.Extra.Train;
      F : constant Natural := Milli (Value);
   begin
      if Key = "kdry" then
         X.Kdry_Rst := (others => (others => F));
      elsif Key = "kwet" then
         X.Kwet_Rst := (others => F);
      elsif Key = "tbe" then
         Base.Train_Data.T_Brake_Emergency := F;
         for T of X.T_Emergency_Combination loop
            T.Build_Up := F;
         end loop;
      elsif Key = "tbs" then
         Base.Train_Data.T_Brake_Service := F;
         for T of X.T_Service_Combination loop
            T.Build_Up := F;
         end loop;
      else
         for K in 1 .. Base.Train_Data.A_Brake_Emergency.Count loop
            Base.Train_Data.A_Brake_Emergency.Steps (K).Decel :=
              Base.Train_Data.A_Brake_Emergency.Steps (K).Decel * F / 1_000;
         end loop;
         for C of X.A_Emergency_Combination loop
            for K in 1 .. C.Count loop
               C.Steps (K).Decel := C.Steps (K).Decel * F / 1_000;
            end loop;
         end loop;
      end if;
   end Set_Gamma_Term;

   procedure Set (Key, Value : String) is
      TD : SIn.Train_Data_T renames Base.Train_Data;
      NV : SIn.National_Values_T renames Base.National;
   begin
      if Key = "lambda" then
         TD.Brake_Percentage := Integer'Value (Value);
      elsif Key = "length" then
         TD.Length := EVC_Distances.Length_T (To_LF (Value) * 100.0);
      elsif Key = "pos" then
         TD.Brake_Position :=
           (if Value = "pp" then SIn.Passenger_P
            elsif Value = "fp" then SIn.Freight_P else SIn.Freight_G);
      elsif Key = "vmax" then
         TD.Max_Speed := Cms (To_LF (Value));
      elsif Key = "tco" then
         TD.T_Traction_Cut_Off := Milli (Value);
      elsif Key = "target" then
         Target_M := Integer'Value (Value);
      elsif Key = "drive" then
         Drive_M := Integer'Value (Value);
      elsif Key = "dip" then
         declare
            Colon : constant Natural := Ada.Strings.Fixed.Index (Value, ":");
         begin
            Dip_M := Integer'Value (Value (Value'First .. Colon - 1));
            Dip_V := Cms (To_LF (Value (Colon + 1 .. Value'Last)));
         end;
      elsif Key = "loa" then
         LOA_Kmh := Integer'Value (Value);
      elsif Key = "svl" then
         SvL_M := Integer'Value (Value);
      elsif Key = "release" then
         Rel_Kmh := To_LF (Value);
      elsif Key = "grad" then
         Set_Gradient (Value);
      elsif Key = "kv" then
         NV.Kv_Int_Fresh := Kv_Of (Value);
      elsif Key = "kvp" then
         NV.Kv_Int_Passenger := Kv_Of (Value);
      elsif Key = "kr" then
         NV.Kr_Int := Kr_Of (Value);
      elsif Key = "kt" then
         NV.Kt_Int := Milli (Value);
      elsif Key = "ebcl" then
         NV.M_NVEBCL := Integer'Value (Value);
      elsif Key = "avadh" then
         NV.M_NVAVADH := Milli (Value);
      elsif Key = "mrot" then
         --  M_rotating_nom, percent (3.13.4.3.2 b)
         Base.Extra.Train.M_Rotating_Nom := Natural'Min (100, Integer'Value (Value));
      elsif Key = "knp" or else Key = "knm" then
         --  Kn+ or Kn- (3.13.2.2.9.2), m/s2: one open ended step, or the
         --  steps "upper km/h:Kn,...", the last one open ended
         declare
            Kn : constant SIn.Decel_Curve_T := Kn_Of (Value);
         begin
            if Key = "knp" then
               Base.Extra.Train.Kn_Plus := Kn;
            else
               Base.Extra.Train.Kn_Minus := Kn;
            end if;
         end;
      elsif Key = "nsb" then
         --  3.13.2.2.3.1.9, .10: the same model in every place of the sets
         declare
            A : constant SIn.Decel_Curve_T := Kn_Of (Value);
         begin
            Base.Extra.Train.A_SB01 := 0;
            Base.Extra.Train.A_SB12 := 0;
            Base.Extra.Train.Normal_Service_G := (others => A);
            Base.Extra.Train.Normal_Service_P := (others => A);
         end;
      elsif Key = "gamma" then
         Set_Gamma_Train (Value);
      elsif Key = "kdry" or else Key = "kwet" or else Key = "tbe"
        or else Key = "tbs" or else Key = "aeb"
      then
         Set_Gamma_Term (Key, Value);
      elsif Key = "inhsmic" then
         NV.Q_NVINHSMICPERM := Value = "1";
      elsif Key = "adhesion" then
         --  one reduced adhesion area from:to (m, B192)
         declare
            A, B : Long_Float;
            From : Positive := Value'First;
         begin
            Next_Pair (Value, From, A, B);
            Base.Adhesion.Count := 1;
            Base.Adhesion.Areas (1) :=
              (Start  => EVC_Distances.Cm_T ((A + Long_Float (Shift_M)) * 100.0),
               Finish => EVC_Distances.Cm_T ((B + Long_Float (Shift_M)) * 100.0));
         end;
      elsif Key = "redadh" then
         --  A_NVMAXREDADH1 .. 3 alike, m/s2
         NV.A_NVMAXREDADH1 := Milli (Value);
         NV.A_NVMAXREDADH2 := Milli (Value);
         NV.A_NVMAXREDADH3 := Milli (Value);
      elsif Key = "sbtsm" then
         NV.Q_NVSBTSMPERM := Value = "1";
      elsif Key = "gui" then
         NV.Q_NVGUIPERM := Value = "1";
      elsif Key = "ci" then
         CI_Cm := Integer_64 (To_LF (Value) * 100.0);
      elsif Key = "odo" then
         declare
            C1 : constant Natural := Ada.Strings.Fixed.Index (Value, ":");
            C2 : constant Natural :=
              Ada.Strings.Fixed.Index (Value, ":", Ada.Strings.Backward);
         begin
            Odo_A_Cm := To_LF (Value (Value'First .. C1 - 1)) * 100.0;
            Odo_Pct := To_LF (Value (C1 + 1 .. C2 - 1));
            Odo_From_M := Integer (To_LF (Value (C2 + 1 .. Value'Last)));
         end;
      elsif Key = "vura" then
         Vura := (if Value = "f41" then -1 else Cms (To_LF (Value)));
      elsif Key = "ceiling" then
         Ceiling := Integer'Value (Value);
      elsif Key = "speeds" then
         Speeds_L := Value'Length;
         Speeds (1 .. Speeds_L) := Value;
      else
         Put_Line (Standard_Error, "evc_curve_probe: unknown key " & Key);
         Set_Exit_Status (Failure);
      end if;
   end Set;

   Target_Cm : Integer_64;

   --  The supervision level with the max safe front end D_M metres
   --  before the target at V km/h: 0 none, 1 Indication, 2 Overspeed,
   --  3 Warning, 4 Intervention, 5 the emergency brake commanded
   --  The confidence interval (cm) with the max safe front end D_M
   --  metres before the target: ci=, or with odo= the workbook's
   --  odometer inaccuracy over the distance from the relocation balise
   --  to the estimated front end, plus the balise's location accuracy:
   --  ci = a + p (est - b), est = msfe - ci
   function CI_At (D_M : Integer) return Integer_64 is
      Msfe : constant Long_Float := Long_Float (Target_Cm - Integer_64 (D_M) * 100);
      B    : constant Long_Float := Long_Float (Odo_From_M + Shift_M) * 100.0;
      Est  : Long_Float;
   begin
      if Odo_Pct < 0.0 then
         return CI_Cm;
      end if;
      Est := (Msfe - Odo_A_Cm + Odo_Pct / 100.0 * B) / (1.0 + Odo_Pct / 100.0);
      return Integer_64 (Long_Float'Max (0.0, Msfe - Est));
   end CI_At;

   --  The confidence interval (cm) of odo= with the estimated front end
   --  D_E metres before the target: a + p (est - b)
   function CI_Est (D_E : Integer) return Integer_64 is
      Est : constant Long_Float := Long_Float (Target_Cm - Integer_64 (D_E) * 100);
      B   : constant Long_Float := Long_Float (Odo_From_M + Shift_M) * 100.0;
   begin
      return Integer_64 (Long_Float'Max
        (0.0, Odo_A_Cm + Odo_Pct / 100.0 * (Est - B)));
   end CI_Est;

   --  The level with the max safe front end D metres before the target,
   --  or with Est the estimated front end (odo=)
   function Level_At (D : Integer; V_Kmh : Integer; Est : Boolean := False)
     return Natural
   is
      S  : SIn.Snapshot_T := Base;
      V  : constant SIn.Speed_Cms_T := Cms (Long_Float (V_Kmh));
      Vu : constant Integer :=
        (if Vura < 0 then Integer (EVC_Limits.F41 (EVC_Fixed.Speed_T (V)))
         else Vura);
      CI : constant Integer_64 := (if Est then CI_Est (D) else CI_At (D));
   begin
      Place (S, Target_Cm - Integer_64 (D) * 100 - (if Est then 0 else CI),
             V, CI);
      S.Train.Speed_Max := Natural'Min (V + Vu, SIn.Speed_Cms_T'Last);
      Sup_Start (S);
      for K in 1 .. 3 loop
         Sup_Cycle;
      end loop;
      return (if Cmd.EB then 5 else Natural'Min (Speed_Frame.Status, 4));
   end Level_At;

   --  The largest D (m before the target) with the level reached: the
   --  level rises as D falls
   function Limit_Of (Level : Natural; V_Kmh : Integer; Est : Boolean := False)
     return Integer
   is
      Lo : Integer := 0;
      Hi : Integer := Max_D_M;
   begin
      if Level_At (Hi, V_Kmh, Est) >= Level then
         return -1;
      elsif Level_At (Lo, V_Kmh, Est) < Level then
         return -2;
      end if;
      while Hi - Lo > 1 loop
         declare
            Mid : constant Integer := (Lo + Hi) / 2;
         begin
            if Level_At (Mid, V_Kmh, Est) >= Level then
               Lo := Mid;
            else
               Hi := Mid;
            end if;
         end;
      end loop;
      return Lo;
   end Limit_Of;

   procedure Probe (V_Kmh : Integer) is
      L      : array (1 .. 5) of Integer;
      Line   : String (1 .. 200) := (others => ' ');
      Last   : Natural := 0;
      procedure Add (S : String) is
      begin
         Line (Last + 1 .. Last + S'Length + 1) := ' ' & S;
         Last := Last + S'Length + 1;
      end Add;
   begin
      for K in L'Range loop
         L (K) := Limit_Of (K, V_Kmh);
      end loop;
      Add (Img (V_Kmh));
      for K in L'Range loop
         Add (Img (L (K)));
      end loop;
      Add ("|");
      for K in L'Range loop
         --  with odo= bisected on the estimated front end itself, to the
         --  metre as the max safe front end's (the interval added to that
         --  metre would err by up to one more)
         Add (Img (if Odo_Pct >= 0.0 then Limit_Of (K, V_Kmh, Est => True)
                   elsif L (K) < 0 then L (K)
                   else L (K) + Integer (CI_At (L (K)) / 100)));
      end loop;
      Add ("|");
      if L (2) >= 0 and then Level_At (L (2), V_Kmh) >= 2 then
         Add (Img (Speed_Frame.V_Perm));
         Add (Img (Speed_Frame.V_SBI));
      else
         Add ("- -");
      end if;
      Put_Line (Line (2 .. Last));
   end Probe;

   --  drive=<m>: the train at the highest speed from D metres before the
   --  target, moved on every 100 ms cycle at that speed (the state
   --  carried from cycle to cycle, as in a run), one line per change
   --  of the status or the shown speeds: D (max safe front end to the
   --  target, m), the status, V_Perm, V_SBI, the target speed and
   --  distance shown, the SB and EB commands
   procedure Drive (V_Kmh : Integer) is
      S   : SIn.Snapshot_T := Base;
      V   : constant SIn.Speed_Cms_T := Cms (Long_Float (V_Kmh));
      Vu  : constant Integer :=
        (if Vura < 0 then Integer (EVC_Limits.F41 (EVC_Fixed.Speed_T (V)))
         else Vura);
      At_Cm : Integer_64 := Target_Cm - Integer_64 (Drive_M) * 100 - CI_Cm;
      Last  : String (1 .. 60) := (others => ' ');
   begin
      Place (S, At_Cm, V, CI_Cm);
      S.Train.Speed_Max := Natural'Min (V + Vu, SIn.Speed_Cms_T'Last);
      Sup_Start (S);
      while At_Cm < Target_Cm loop
         At_Cm := At_Cm + Integer_64 (V) / 10;
         Place (Sup, At_Cm, V, CI_Cm);
         Sup.Train.Speed_Max := S.Train.Speed_Max;
         if Dip_M >= 0 and then Target_Cm - At_Cm - CI_Cm <= Integer_64 (Dip_M) * 100
         then
            --  the speed of one cycle only, the position moving on (the
            --  runner's last cycle before a location, B195)
            Sup.Train.Speed := Dip_V;
            Sup.Train.Speed_Max := Dip_V;
            Dip_M := -1;
         end if;
         Sup_Cycle;
         declare
            Now : String (1 .. 60) := (others => ' ');
            T   : constant String :=
              Img (Natural'Min (Speed_Frame.Status, 9)) & " "
              & Img (Speed_Frame.V_Perm) & " " & Img (Speed_Frame.V_SBI)
              & " t" & Img (Speed_Frame.V_Target) & "@"
              & Img (Speed_Frame.D_Target / 10) & " m" & Img (Speed_Frame.Monitoring)
              & (if Cmd.SB then " SB" else "")
              & (if Cmd.EB then " EB" else "");
         begin
            Now (1 .. T'Length) := T;
            if Now /= Last then
               Put_Line (Img (Integer ((Target_Cm - At_Cm - CI_Cm) / 100))
                         & " " & T);
               Last := Now;
            end if;
         end;
         exit when Cmd.EB;
      end loop;
   end Drive;

   Top : Integer := 0;
begin
   Base.Train_Data.Max_Speed := Cms (200.0);
   Base.Train_Data.T_Traction_Cut_Off := 500;
   Base.National.Kt_Int := 1_000;
   for N in 1 .. Argument_Count loop
      declare
         A  : constant String := Argument (N);
         Eq : constant Natural := Ada.Strings.Fixed.Index (A, "=");
      begin
         if Eq = 0 then
            Put_Line (Standard_Error, "evc_curve_probe: key=value: " & A);
            Set_Exit_Status (Failure);
            return;
         end if;
         Set (A (A'First .. Eq - 1), A (Eq + 1 .. A'Last));
      end;
   end loop;
   if Refused then
      Set_Exit_Status (Refused_Status);
      return;
   end if;
   Target_Cm := Integer_64 (Target_M + Shift_M) * 100;
   declare
      From : Positive := 1;
      Comma : Natural;
   begin
      while From <= Speeds_L loop
         Comma := Ada.Strings.Fixed.Index (Speeds (1 .. Speeds_L), ",", From);
         Comma := (if Comma = 0 then Speeds_L + 1 else Comma);
         Top := Integer'Max (Top, Integer'Value (Speeds (From .. Comma - 1)));
         From := Comma + 1;
      end loop;
   end;
   Base.MRSP.Count := 1;
   Base.MRSP.Segments (1) :=
     (Start => 0,
      Speed => Cms (Long_Float (if Ceiling > 0 then Ceiling else Top + 20)));
   Base.MA :=
     (Present       => True,
      EOA           => EVC_Distances.Cm_T (Target_Cm),
      SvL           => EVC_Distances.Cm_T (Target_Cm + Integer_64 (SvL_M) * 100),
      LOA_Speed     => (if LOA_Kmh >= 0 then Cms (Long_Float (LOA_Kmh)) else 0),
      Release_Speed =>
        (if LOA_Kmh < 0 and then Rel_Kmh > 0.0
         then (Kind => SIn.Fixed, Speed => Cms (Rel_Kmh))
         else (Kind => SIn.None, Speed => 0)));
   if Drive_M >= 0 then
      Drive (Top);
      return;
   end if;
   Put_Line ("# V_kmh  I P W SBI EBI (max safe front end to the target, m)"
             & " | the same from the estimated front end"
             & " | V_Perm V_SBI shown on P (km/h)");
   declare
      From : Positive := 1;
      Comma : Natural;
   begin
      while From <= Speeds_L loop
         Comma := Ada.Strings.Fixed.Index (Speeds (1 .. Speeds_L), ",", From);
         Comma := (if Comma = 0 then Speeds_L + 1 else Comma);
         Probe (Integer'Value (Speeds (From .. Comma - 1)));
         From := Comma + 1;
      end loop;
   end;
end EVC_Curve_Probe;
