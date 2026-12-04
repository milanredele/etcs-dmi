--  ETCS on-board (EVC)
--  The mission data, the start and the end of mission, implementation.

with ETCS_Bits;
with ETCS_Catalogue;
with ETCS_Track_Packets.P140;
with ETCS_Variables; use ETCS_Variables;
with EVC_Air_Gap;

package body EVC_Mission
  with SPARK_Mode => On,
       Refined_State => (State => (Driver_S, Driver_V, TRN_S, TRN_V,
                                   Train_Known, Engaged, Mission_On,
                                   Proposal, Proposal_Mode,
                                   Proposal_Level, Acked_Now,
                                   Acked_M, Desk_Closed_Now, D2_Now,
                                   SR_V, SR_D,
                                   SR_Origin, SR_Driver, SR_Nat_D,
                                   SR_Loop, SR_Loop_After, SR_RBC_Seen,
                                   Continue_On, NL_Lost, NL_Input,
                                   TD_Now, TD_Entry, SoM_TD_Entry,
                                   SR_Entry, RBC_Wait,
                                   RBC_Wait_Count,
                                   SR_After_Wait, SR_After_Wait_MAs,
                                   TRN_N, TRN_RBC, Cat_N, Events,
                                   Event_N))
is

   type Event_Array is array (1 .. Max_Events) of Event_T;

   Driver_S        : Data_Status_T := Unknown;
   Driver_V        : Text_T;
   TRN_S           : Data_Status_T := Unknown;
   TRN_V           : Text_T;
   --  the driver entered a train running number in this cycle
   TRN_N           : Boolean := False;
   --  the valid train running number came from the RBC (packet 140)
   TRN_RBC         : Boolean := False;
   --  the driver's Train Data of this cycle changed the train category,
   --  axle load category, loading gauge or traction system (3.18.3.7)
   Cat_N           : Boolean := False;
   --  Train Data were entered since the power-up
   Train_Known     : Boolean := False;
   Engaged         : Boolean := False;
   Mission_On      : Boolean := False;
   Proposal        : Boolean := False;
   Proposal_Mode   : Mode_T := M_SR;
   --  the level validated when the mode was proposed (5.4.3.2 S20, S21)
   Proposal_Level  : Level_T := L0;
   Acked_Now       : Boolean := False;
   Acked_M         : Mode_T := M_SR;
   Desk_Closed_Now : Boolean := False;
   D2_Now          : Boolean := False;
   SR_V           : Speed_Cms_T := 0;
   SR_D            : EVC_Odometry.Virtual_T;
   --  where SR was entered or Override activated (4.4.11.1.3.1 a), the
   --  SR values entered by the driver apply (4.4.11.1.6.3, .6.4 a), the
   --  national D_NVSTFF the SR distance was last taken from
   SR_Origin       : EVC_Odometry.Virtual_T;
   SR_Driver       : Boolean := False;
   SR_Nat_D        : Length_T := Max_Cm;
   SR_Loop         : Loop_SR_T;
   --  4.4.11.1.6.4: the SR authorisations of the RBC as of the last
   --  Evaluate, and as of the reception of the loop's SR distance
   SR_RBC_Seen     : Natural := 0;
   SR_Loop_After   : Natural := 0;
   Continue_On     : Boolean := False;
   --  4.4.15.1.1.3: the input lost in this cycle, the input of the last
   NL_Lost         : Boolean := False;
   NL_Input        : Boolean := False;
   --  Train Data validated in this cycle
   TD_Now          : Boolean := False;
   --  5.4.3.2 S21, 5.11.2.2 S150: 'Start' in level 2 waits for the RBC,
   --  with the count of SR authorisations at 'Start' (E26: a change)
   RBC_Wait        : Boolean := False;
   RBC_Wait_Count  : Natural := 0;
   --  3.18.3.3.1: the driver is modifying or revalidating the Train Data
   TD_Entry        : Boolean := False;
   --  5.4.3.2 S12: the driver is entering the Train Data during the
   --  start of mission
   SoM_TD_Entry    : Boolean := False;
   --  4.4.11.1.5.1: the driver is entering the SR speed / distance limits
   SR_Entry        : Boolean := False;
   --  5.4.3.2 E26 / E27: SR proposed by Take_RBC_Answer in the last
   --  cycle, with the count of radio MAs at that proposal
   SR_After_Wait     : Boolean := False;
   SR_After_Wait_MAs : Natural := 0;
   Events          : Event_Array;
   Event_N         : Natural range 0 .. Max_Events := 0;

   --  Queries

   function Driver_ID_Status return Data_Status_T is (Driver_S)
     with Refined_Global => Driver_S;
   function Driver_ID return Text_T is (Driver_V)
     with Refined_Global => Driver_V;
   function TRN_Status return Data_Status_T is (TRN_S)
     with Refined_Global => TRN_S;
   function TRN return Text_T is (TRN_V)
     with Refined_Global => TRN_V;

   function TRN_Entered return Boolean is (TRN_N)
     with Refined_Global => TRN_N;

   function TRN_From_RBC return Boolean is (TRN_RBC and then TRN_S = Valid)
     with Refined_Global => (TRN_RBC, TRN_S);

   function Categories_Changed return Boolean is (Cat_N)
     with Refined_Global => Cat_N;

   function Train_Data_Status return Data_Status_T is
     (if not Train_Known then Unknown
      elsif EVC_Train_Data.Valid then Valid
      else Invalid)
     with Refined_Global => (Train_Known, EVC_Train_Data.State);
   function SoM_Engaged return Boolean is (Engaged)
     with Refined_Global => Engaged;
   function Mission return Boolean is (Mission_On)
     with Refined_Global => Mission_On;
   function Proposed return Boolean is (Proposal)
     with Refined_Global => Proposal;
   function Proposed_Mode return Mode_T is (Proposal_Mode)
     with Refined_Global => Proposal_Mode;
   function Acknowledged (M : Mode_T) return Boolean is
     (Acked_Now and then Acked_M = M)
     with Refined_Global => (Acked_Now, Acked_M);
   function Ack_Taken return Boolean is (Acked_Now)
     with Refined_Global => Acked_Now;
   function Waiting_For_RBC return Boolean is (RBC_Wait)
     with Refined_Global => RBC_Wait;
   function Train_Data_Validated return Boolean is (TD_Now)
     with Refined_Global => TD_Now;
   function Modifying_Train_Data return Boolean is (TD_Entry)
     with Refined_Global => TD_Entry;
   function Entering_SR_Data return Boolean is (SR_Entry)
     with Refined_Global => SR_Entry;
   function VBC_Step (Level_Valid, Radio_Step : Boolean) return Boolean is
     (Engaged
      and then not Proposal
      and then not RBC_Wait
      and then not SoM_TD_Entry
      and then (Driver_S /= Valid
                or else (Level_Valid
                         and then not Radio_Step
                         and then (Train_Data_Status /= Valid
                                   or else TRN_S = Valid))))
     with Refined_Global => (Engaged, Proposal, RBC_Wait, SoM_TD_Entry,
                             Driver_S, TRN_S, Train_Known,
                             EVC_Train_Data.State);
   function Desk_Closed_In_SoM return Boolean is (Desk_Closed_Now)
     with Refined_Global => Desk_Closed_Now;

   function D2_Passed return Boolean is (D2_Now)
     with Refined_Global => D2_Now;
   function SR_Speed return Speed_Cms_T is (SR_V)
     with Refined_Global => SR_V;
   function SR_Distance return EVC_Odometry.Virtual_T is (SR_D)
     with Refined_Global => SR_D;
   function Loop_SR return Loop_SR_T is (SR_Loop)
     with Refined_Global => SR_Loop;
   function Loop_SR_After return Natural is
     (if SR_Loop.Given then SR_Loop_After else 0)
     with Refined_Global => (SR_Loop, SR_Loop_After);
   function SR_Distance_Passed return Boolean is
     (SR_D.Active and then EVC_Odometry.Remaining_Estimated (SR_D) < 0)
     with Refined_Global => (SR_D, EVC_Odometry.State);
   function Continue_Shunting return Boolean is (Continue_On)
     with Refined_Global => Continue_On;
   function NL_No_Longer_Permitted return Boolean is (NL_Lost)
     with Refined_Global => NL_Lost;
   function Event_Count return Natural is (Event_N)
     with Refined_Global => Event_N;
   function Event (I : Positive) return Event_T is (Events (I))
     with Refined_Global => (Input => Events, Proof_In => Event_N);

   procedure Put_Event (Kind, B3, B4 : Natural)
     with Global => (In_Out => (Events, Event_N))
   is
   begin
      if Event_N < Max_Events then
         Event_N := Event_N + 1;
         Events (Event_N) := (Kind => Unsigned_8 (Kind mod 256),
                              B3   => Unsigned_8 (B3 mod 256),
                              B4   => Unsigned_8 (B4 mod 256));
      end if;
   end Put_Event;

   procedure Clear is
   begin
      Driver_S := Unknown;
      Driver_V := (others => <>);
      TRN_S := Unknown;
      TRN_V := (others => <>);
      TRN_N := False;
      TRN_RBC := False;
      Cat_N := False;
      Train_Known := False;
      Engaged := False;
      Mission_On := False;
      Proposal := False;
      Proposal_Mode := M_SR;
      Proposal_Level := L0;
      Acked_Now := False;
      Acked_M := M_SR;
      Desk_Closed_Now := False;
      D2_Now := False;
      SR_V := 0;
      SR_D := (others => <>);
      SR_Origin := (others => <>);
      SR_Driver := False;
      SR_Nat_D := Max_Cm;
      SR_Loop := (others => <>);
      SR_RBC_Seen := 0;
      SR_Loop_After := 0;
      Continue_On := False;
      NL_Lost := False;
      NL_Input := False;
      TD_Now := False;
      TD_Entry := False;
      SoM_TD_Entry := False;
      SR_Entry := False;
      RBC_Wait := False;
      RBC_Wait_Count := 0;
      SR_After_Wait := False;
      SR_After_Wait_MAs := 0;
      Events := (others => (others => <>));
      Event_N := 0;
   end Clear;

   --  The entries

   --  A.3.11: a driver ID of 1 to 16 alphanumeric characters selected
   --  from 0 to 9 and a to z. Decision: the capital letters are not
   --  among them, as the DMI's alphanumeric keyboard offers none (DMI
   --  10.3.5.17)
   --  @req A.3.11 Table
   function Valid_Driver_ID (T : Text_T) return Boolean is
     (T.Length >= 1
      and then (for all I in 1 .. T.Length =>
                  T.Chars (I) in Character'Pos ('0') .. Character'Pos ('9')
                               | Character'Pos ('a') .. Character'Pos ('z')));

   --  A.3.11, NID_OPERATIONAL (7.5.1.98): 1 to 8 digits
   function Valid_TRN (T : Text_T) return Boolean is
     (T.Length in 1 .. 8
      and then (for all I in 1 .. T.Length =>
                  T.Chars (I) in Character'Pos ('0') .. Character'Pos ('9')));

   --  3.18.3.7: the train category (the cant deficiency and the other
   --  international categories), the axle load category, the loading
   --  gauge or the traction systems of A differ from those of B
   function Categories_Differ (A, B : EVC_Train_Data.Categories_T)
     return Boolean is
     (A.Cant_Deficiency /= B.Cant_Deficiency or else A.Other /= B.Other
      or else A.Axle_Load /= B.Axle_Load
      or else A.Loading_Gauge /= B.Loading_Gauge
      or else A.Voltages /= B.Voltages);

   --  The values of an entry are those of the train type T
   function Same_As_Type (E : Train_Entry_T;
                          T : EVC_Config.Train_Type_T) return Boolean is
     (Natural (E.Length_M) = T.Length_M
      and then Natural (E.Brake_Percentage) = T.Brake_Percentage
      and then Natural (E.Max_Speed_Kmh) = T.Max_Speed_Kmh
      and then Natural (E.Cant_Deficiency) = Natural (T.Cant_Deficiency)
      and then Natural (E.Other_Categories) = Natural (T.Other)
      and then Natural (E.Axle_Load) = Natural (T.Axle_Load)
      and then Natural (E.Airtight) = Natural (T.Airtight)
      and then Natural (E.Loading_Gauge) = Natural (T.Loading_Gauge));

   --  The Train Data of an entry with the fixed ones of the installation
   --  (OK False: an item out of its range)
   --  @req 3.18.3.2, 3.18.3.2 a), 3.18.3.2 b), 3.18.3.2 b) 2nd bullet
   --  @req 3.18.3.2 c), 3.18.3.2 c) 1st bullet, 3.18.3.2 c) 2nd bullet
   --  @req 3.18.3.2 c) 3rd bullet, 3.18.3.2 c) 4th bullet
   --  @req 3.18.3.2 c) 5th bullet, 3.18.3.2 d), 3.18.3.2 e), 3.18.3.2 f)
   --  @req 3.18.3.2 g), 3.18.3.2 h), 3.18.3.2.2, 3.18.3.2.3, 3.18.3.2.4
   procedure Train_Data_Of (E  : Train_Entry_T;
                            F  : EVC_Config.Fixed_Train_T;
                            D  : out Train_Data_T;
                            Cs : out EVC_Train_Data.Categories_T;
                            OK : out Boolean)
     with Global => (Input => EVC_Config.State)
   is
      Def : constant EVC_Train_Data.Categories_T :=
        EVC_Train_Data.Default_Categories;
   begin
      D := (others => <>);
      Cs := Def;
      OK := E.Length_M in 1 .. 4_095                       -- L_TRAIN
        and then E.Brake_Percentage in 10 .. 250            -- A.3.11
        and then E.Max_Speed_Kmh in 5 .. 600                -- V_MAXTRAIN
        and then (E.Cant_Deficiency <= 10                   -- NC_CDTRAIN
                  or else E.Cant_Deficiency = 16#FF#)
        and then E.Other_Categories <= 7                    -- NC_TRAIN
        and then (E.Axle_Load <= 12 or else E.Axle_Load = 16#FF#)
        and then (E.Airtight <= 1 or else E.Airtight = 16#FF#)
        and then (E.Loading_Gauge <= 4 or else E.Loading_Gauge = 16#FF#);
      if not OK then
         return;
      end if;
      --  the entry as a train type: an item not entered (16#FF#) the
      --  default category, not airtight unless the entry says so
      EVC_Train_Data.Of_Train_Type
        ((Name             => (others => ' '),
          Name_Length      => 1,
          Length_M         => Natural (E.Length_M),
          Brake_Percentage => Natural (E.Brake_Percentage),
          Max_Speed_Kmh    => Natural (E.Max_Speed_Kmh),
          Cant_Deficiency  =>
            (if E.Cant_Deficiency = 16#FF# then Def.Cant_Deficiency
             else NC_CDTRAIN_T (E.Cant_Deficiency)),
          Other            => NC_TRAIN_T (E.Other_Categories),
          Axle_Load        =>
            (if E.Axle_Load = 16#FF# then Def.Axle_Load
             else M_AXLELOADCAT_T (E.Axle_Load)),
          Airtight         => (if E.Airtight = 1 then 1 else Def.Airtight),
          Loading_Gauge    =>
            (if E.Loading_Gauge = 16#FF# then Def.Loading_Gauge
             else M_LOADINGGAUGE_T (E.Loading_Gauge))),
         F, D, Cs);
   end Train_Data_Of;

   --  4.4.15.1.1.3: the non-leading input lost in NL; 4.4.20.1.5:
   --  "Continue Shunting on desk closure" in SH; 5.4.3.2.1, A.3.4.1.2
   --  k): the desk closed during the start of mission; 5.4.3.2 S0: the
   --  start of mission engaged in SB with a desk open
   procedure Take_Desk (C : Context_T; M : Mode_T)
     with Global => (Output => NL_Lost,
                     In_Out => (NL_Input, Continue_On, Engaged,
                                Desk_Closed_Now, Driver_S, TRN_S,
                                Events, Event_N, EVC_Train_Data.State),
                     Input  => EVC_Driver_Requests.State)
   is
   begin
      --  4.4.15.1.1.3: the non-leading input lost while in NL
      NL_Lost := M = M_NL and then NL_Input and then not C.Non_Leading;
      NL_Input := C.Non_Leading;
      if NL_Lost then
         Put_Event (Event_NL_Lost, 0, 0);
      end if;

      --  4.4.20.1.5: "Continue Shunting on desk closure" in SH (4.7.2)
      if Maintain_Shunting_Selected and then M = M_SH
        and then not Continue_On
      then
         Continue_On := True;
         Put_Event (Event_Continue, 1, 0);
      end if;

      --  5.4.3.2.1, A.3.4.1.2 k): the desk closed during the start of
      --  mission
      if Engaged and then not C.Desk_Open then
         Desk_Closed_Now := True;
         if Driver_S = Valid then
            Driver_S := Invalid;
         end if;
         if TRN_S = Valid then
            TRN_S := Invalid;
         end if;
         EVC_Train_Data.Invalidate;
      end if;
      --  5.4.3.2 S0 (no communication session in levels 0, 1, NTC)
      if (M = M_SB and then C.Desk_Open) /= Engaged then
         Engaged := not Engaged;
         Put_Event (Event_SoM, (if Engaged then 1 else 0), 0);
      end if;
   end Take_Desk;

   --  4.7.2: the driver ID (DMI 11.3.3) and the train running number
   --  (A.3.11) entered in a mode where they may be
   --  @req 3.18.4.1.2, 3.18.4.1.3, 3.18.4.1.4, 3.18.4.5.2, 3.18.4.5.3
   --  @req 3.18.4.5.5
   --  NID_OPERATIONAL (7.5.1.98) as the digits of the train running
   --  number: BCD, left adjusted, F where there is no digit (as
   --  EVC_JRU_Records.TRN_Code writes it); a digit after an F, a value
   --  10 to 14 or no digit gives the length 0 (not valid, A.3.11)
   function TRN_Of (Code : NID_OPERATIONAL_T) return Text_T is
      --  the weight of the digit I of 8 (no exponentiation: the light
      --  runtime of the bench has no 64-bit power)
      Weight : constant array (1 .. 8) of NID_OPERATIONAL_T :=
        (16#1000_0000#, 16#100_0000#, 16#10_0000#, 16#1_0000#,
         16#1000#, 16#100#, 16#10#, 1);
      T    : Text_T;
      D    : NID_OPERATIONAL_T;
      Done : Boolean := False;
   begin
      for I in 1 .. 8 loop
         pragma Loop_Invariant (T.Length <= I - 1);
         D := (Code / Weight (I)) mod 16;
         if D = 16#F# then
            Done := True;
         elsif D > 9 or else Done then
            return (others => <>);
         else
            T.Length := T.Length + 1;
            T.Chars (T.Length) := Unsigned_8 (D) + 48;
         end if;
      end loop;
      return T;
   end TRN_Of;

   procedure Take_RBC_TRN (M : Mode_T)
     with Refined_Global => (Input  => EVC_Received.Store,
                             In_Out => (TRN_S, TRN_V, TRN_RBC, Events,
                                        Event_N))
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""Decode"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      R  : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      use type ETCS_Catalogue.Packet_Kind_T;
      P  : ETCS_Track_Packets.P140.Packet_T;
      OK : Boolean;
      T  : Text_T;
   begin
      if M not in M_SB | M_SM | M_FS | M_AD | M_LS | M_SR | M_OS | M_NL
                | M_UN | M_SN
      then
         return;
      end if;
      for I in 1 .. EVC_Received.Last_Packet_Count loop
         pragma Loop_Invariant (True);
         if EVC_Received.Last_Packet_Kind (I) = ETCS_Catalogue.Track_P140
         then
            EVC_Received.Open_Message_Packet (I, R);
            ETCS_Track_Packets.P140.Decode (R, P, OK);
            if OK then
               --  an RBC of X = 1: its F digits shifted right (6.6.3.2.3
               --  [10])
               if EVC_Received.Last_Version in 16 .. 17 then
                  P.NID_OPERATIONAL := EVC_Air_Gap.TRN_Of_X1
                    (P.NID_OPERATIONAL);
               end if;
               T := TRN_Of (P.NID_OPERATIONAL);
               if Valid_TRN (T) then
                  TRN_V := T;
                  TRN_S := Valid;
                  TRN_RBC := True;
                  Put_Event (Event_TRN, TRN_V.Length, 0);
               end if;
            end if;
         end if;
      end loop;
   end Take_RBC_TRN;

   procedure Take_Identity (C : Context_T; M : Mode_T)
     with Global => (In_Out => (Driver_S, Driver_V, TRN_S, TRN_V, TRN_N,
                                TRN_RBC, Proposal, Events, Event_N),
                     Input  => EVC_Driver_Requests.State)
   is
   begin
      --  the driver ID (4.7.2: SB, SH, SM, FS, AD, LS, SR, OS, NL, UN,
      --  SN), while running only if the national value permits it
      if Entered (EVC_Driver_Requests.Driver_ID) then
         if M in M_SB | M_SH | M_SM | M_FS | M_AD | M_LS | M_SR | M_OS
               | M_NL | M_UN | M_SN
           and then (C.Standstill or else C.ID_Running)
           and then Valid_Driver_ID (EVC_Driver_Requests.Driver_ID)
         then
            Driver_V := EVC_Driver_Requests.Driver_ID;
            Driver_S := Valid;
            Put_Event (Event_Driver_ID, Driver_V.Length, 0);
            Proposal := False;
         else
            Put_Event (Event_Refused, 0, 0);
         end if;
      end if;

      --  the train running number (4.7.2: SB, SM, FS, AD, LS, SR, OS,
      --  NL, UN, SN)
      if Entered (Train_Running_Number) then
         if M in M_SB | M_SM | M_FS | M_AD | M_LS | M_SR | M_OS | M_NL
               | M_UN | M_SN
           and then Valid_TRN (EVC_Driver_Requests.Train_Running_Number)
         then
            TRN_V := EVC_Driver_Requests.Train_Running_Number;
            TRN_S := Valid;
            TRN_N := True;
            TRN_RBC := False;
            Put_Event (Event_TRN, TRN_V.Length, 0);
            Proposal := False;
         else
            Put_Event (Event_Refused, 1, 0);
         end if;
      end if;
   end Take_Identity;

   --  The national SR values when SR is entered or Override activated:
   --  the SR distance supervised from here (4.4.11.1.3.1 a)
   --  @req 4.4.11.1.6.2
   procedure Start_National_SR (C : Context_T)
     with Global => (Output => (SR_V, SR_D, SR_Origin, SR_Driver,
                                SR_Nat_D, SR_Loop),
                     Input  => EVC_Odometry.State)
   is
   begin
      SR_Loop := (others => <>);
      SR_V := C.V_NVSTFF;
      SR_Origin := EVC_Odometry.Start_Virtual (C.D_NVSTFF, C.Sense);
      SR_Driver := False;
      SR_Nat_D := C.D_NVSTFF;
      if C.D_NVSTFF < Max_Cm then
         SR_D := SR_Origin;
      else
         SR_D := (others => <>);
      end if;
   end Start_National_SR;

   --  While in SR on the national values, new national values in force
   --  (packet 3 taken in SR) apply at once: the SR speed limit, and the
   --  end of the SR distance counted from where SR was entered or
   --  Override activated (4.4.11.1.3.1 a); the values entered by the
   --  driver stay (4.4.11.1.6.3, 4.4.11.1.6.4 a), and the RBC's distance
   --  takes precedence in EVC_Radio_Authority.SR_Distance_Of
   --  @req 4.4.11.1.3.1 a)
   procedure Take_National_SR (C : Context_T; M : Mode_T)
     with Global => (In_Out => (SR_V, SR_D, SR_Nat_D),
                     Input  => (SR_Origin, SR_Driver, SR_Loop))
   is
   begin
      if M = M_SR and then not SR_Driver then
         SR_V := C.V_NVSTFF;
         if C.D_NVSTFF /= SR_Nat_D and then not SR_Loop.Given then
            SR_Nat_D := C.D_NVSTFF;
            if C.D_NVSTFF < Max_Cm then
               SR_D := SR_Origin;
               SR_D.Active := True;
               SR_D.Distance := C.D_NVSTFF;
            else
               SR_D := (others => <>);
            end if;
         end if;
      end if;
   end Take_National_SR;

   --  DMI 11.3.9.6 a): the Train Data of an entry by train type are the
   --  type's own (decision: an index above the installation's types or
   --  data that differ from the type's are refused as an invalid entry);
   --  True for an entry item by item (index 0)
   --  @req 3.18.3.2
   function Type_Matches (E : Train_Entry_T) return Boolean is
     (E.Type_Index = 0
      or else (Natural (E.Type_Index) <= EVC_Train_Data.Driver_Type_Count
               and then Same_As_Type
                 (E, EVC_Train_Data.Driver_Type (Natural (E.Type_Index)))));

   --  4.7.2, DMI Table 33 #3: the Train Data entered at standstill;
   --  4.4.11.1.5: the SR speed limit and distance entered at standstill
   --  in SR
   --  @req 3.18.3.3
   procedure Take_Data (C : Context_T; M : Mode_T)
     with Global => (In_Out => (Train_Known, TD_Now, Cat_N, Proposal,
                                SR_V, SR_D,
                                SR_Driver, Events, Event_N,
                                EVC_Train_Data.State),
                     Input  => (EVC_Driver_Requests.State,
                                EVC_Odometry.State, EVC_Config.State))
   is
   begin
      --  the Train Data (4.7.2: SB, FS, AD, LS, SR, OS, UN, SN), at
      --  standstill (DMI Table 33 #3)
      if Entered (EVC_Driver_Requests.Train_Data) then
         declare
            D  : Train_Data_T;
            Cs : EVC_Train_Data.Categories_T;
            OK : Boolean;
            E  : constant Train_Entry_T := EVC_Driver_Requests.Train_Data;
         begin
            Train_Data_Of (E, EVC_Config.Current.Train, D, Cs, OK);
            OK := OK and then Type_Matches (E);
            --  3.18.3.5 b): not with a safe consist length in front of
            --  the engine
            if OK and then C.Standstill
              and then M in M_SB | M_FS | M_AD | M_LS | M_SR | M_OS | M_UN
                          | M_SN
              and then EVC_Train_Data.Entry_Possible
            then
               Cat_N := Train_Known
                 and then Categories_Differ (EVC_Train_Data.Categories, Cs);
               EVC_Train_Data.Set (D, Cs, Natural (E.Type_Index));
               Train_Known := True;
               TD_Now := True;
               Put_Event (Event_Train_Data,
                          Natural (E.Length_M) / 100,
                          Natural (E.Brake_Percentage) / 2);
               Proposal := False;
            else
               Put_Event (Event_Refused, 2, 0);
            end if;
         end;
      end if;

      --  4.4.11.1.5: the SR speed limit and distance, at standstill in SR
      if Entered (EVC_Driver_Requests.SR_Data) then
         declare
            E : constant SR_Entry_T := EVC_Driver_Requests.SR_Data;
         begin
            if M = M_SR and then C.Standstill
              and then E.Speed_Kmh in 5 .. 600
            then
               SR_V := Speed_Cms_T (Natural (E.Speed_Kmh) * 250 / 9);
               --  4.4.11.1.3.1 b): from the entry
               SR_D := EVC_Odometry.Start_Virtual
                 (Length_T (E.Distance_M) * 100, C.Sense);
               SR_Driver := True;
               Put_Event (Event_SR_Data, Natural (E.Speed_Kmh) / 5,
                          Natural'Min (Natural (E.Distance_M) / 100, 255));
            else
               Put_Event (Event_Refused, 3, 0);
            end if;
         end;
      end if;
   end Take_Data;

   --  5.4.3.2 S21: after 'Start' in level 2 the on-board waits for the
   --  RBC; E26, an SR authorisation (message 2), goes to S24: SR is
   --  proposed to the driver as in level 1 (S24, Take_Start), and the
   --  acknowledgement (E32) gives SR (4.6.3 [8]); E29, an MA allowing FS,
   --  changes the mode and so ends the wait. 5.11.2.2 S150 a), S160: the
   --  same in PT. The wait ends when the mode, the level or the desk
   --  changes (3.8.2.3: the request of Start ends with the desk closed).
   --  Decision: a message 2 without a 'Start' waiting
   --  proposes nothing (5.4.3.2 goes to S24 from S21 only); the
   --  authority half keeps its SR distance and list (4.4.11.1.6.4) and a
   --  later 'Start' waits at S21 again
   --  @req 5.4.3.2 S21, 5.4.3.2 S25, 5.11.2.2 S150, 5.11.2.2 S150 a)
   --  @req 5.11.2.2 S150 b), 5.11.2.2 S170, 5.4.5.1
   procedure Take_RBC_Answer (C : Context_T; M : Mode_T)
     with Global => (In_Out => (RBC_Wait, Proposal, Proposal_Mode,
                                Proposal_Level,
                                SR_After_Wait, SR_After_Wait_MAs,
                                Events, Event_N),
                     Input  => (Engaged, RBC_Wait_Count))
   is
   begin
      --  Decision, 5.4.3.2 E26 / E27: a message 2 and an
      --  MA with a mode profile taken in the same cycle: the MA wins (E26
      --  and E27 are alternatives from S21; the MA received supersedes the
      --  SR authorisation). The message 2 is counted when the ports are
      --  read and proposes SR below in that cycle, the MA is accepted after
      --  this evaluation (EVC_Core.Evaluate_Radio) and its acknowledgement
      --  request comes in the next cycle: then the SR proposal, not yet
      --  acknowledged, is withdrawn as an expired one is (Take_Start), and
      --  the mode profile's proposal stands (S25)
      if SR_After_Wait then
         SR_After_Wait := False;
         if Proposal and then Proposal_Mode = M_SR
           and then ((M = M_SB and then Engaged) or else M = M_PT)
           and then C.Profile_Ack and then C.Radio_MAs /= SR_After_Wait_MAs
         then
            Proposal := False;
         end if;
      end if;
      if not RBC_Wait then
         return;
      end if;
      --  5.4.5.1: the session lost after D11, the process goes to S10
      if not ((M = M_SB and then Engaged) or else M = M_PT)
        or else not C.Level_Valid or else C.Level /= L2
        or else not C.Desk_Open
        or else not C.In_Communication
      then
         RBC_Wait := False;
      elsif C.Profile_Ack then
         --  E27 -> S25 (5.4.3.2), S150 b) -> S170 (5.11.2.2): an MA with
         --  a mode profile OS / LS / SH at the train's position; the
         --  proposal is the acknowledgement EVC_Procedures asks
         --  (Profiles_Step, 5.7.4.1, 5.9.5.1, 5.19.5.1) and E33 / S180
         --  give the mode by 4.6.3 [15], [50] or the LS condition.
         --  The MA and a message 2 of the same cycle: the decision above
         RBC_Wait := False;
      elsif C.SR_Authorisations /= RBC_Wait_Count then
         RBC_Wait := False;
         Proposal := True;
         Proposal_Mode := M_SR;
         Proposal_Level := C.Level;
         SR_After_Wait := True;
         SR_After_Wait_MAs := C.Radio_MAs;
         Put_Event (Event_Proposed, Mode_T'Pos (M_SR), 0);
      end if;
   end Take_RBC_Answer;

   --  5.4.3.2 S20, 5.4.5.3 h), 4.4.14.1.6: 'Start' and the mode it
   --  proposes; 4.6.3 [8], [58], [60]: the driver's acknowledgement of
   --  the mode proposed
   procedure Take_Start (C : Context_T; M : Mode_T)
     with Global => (In_Out => (Proposal, Proposal_Mode, Proposal_Level,
                                Acked_Now,
                                Acked_M, RBC_Wait, RBC_Wait_Count,
                                Events, Event_N),
                     Input  => (Engaged, Driver_S, Train_Known,
                                EVC_Train_Data.State,
                                EVC_Driver_Requests.State))
   is
   begin
      --  'Start' (5.4.3.2 S20; 5.4.5.3 h: at S10 with valid Train Data,
      --  so a valid train running number, which S13 asks before S20, is
      --  not a condition; 4.4.14.1.6)
      if Start_Selected then
         if M = M_SB and then Engaged and then C.Standstill
           and then Driver_S = Valid
           and then Train_Known and then EVC_Train_Data.Valid
           and then C.Level_Valid
         then
            if C.Level = L2 and then C.In_Communication then
               --  5.4.5.3 h): level 2 with a session open, S21: the MA
               --  request (EVC_Radio_Authority), no mode proposed here
               --  (the SR authorisation or the MA decide, E26 / E27 /
               --  E29); the wait for the answer (Take_RBC_Answer)
               RBC_Wait := True;
               RBC_Wait_Count := C.SR_Authorisations;
               Put_Event (Event_Start, 1, 0);
            else
               Proposal := True;
               Proposal_Mode := (case C.Level is
                                    when L0      => M_UN,   -- S23
                                    when NTC     => M_SN,   -- S22
                                    when L1 | L2 => M_SR);  -- S24
               Proposal_Level := C.Level;
               Put_Event (Event_Start, 1, 0);
               Put_Event (Event_Proposed, Mode_T'Pos (Proposal_Mode), 0);
            end if;
         elsif M = M_PT and then C.Standstill and then C.Level_Valid
           and then C.Level = L1 and then EVC_Train_Data.Valid
         then
            Proposal := True;
            Proposal_Mode := M_SR;
            Proposal_Level := C.Level;
            Put_Event (Event_Start, 1, 0);
            Put_Event (Event_Proposed, Mode_T'Pos (M_SR), 0);
         elsif M = M_PT and then C.Standstill and then C.Level_Valid
           and then C.Level = L2 and then C.In_Communication
           and then EVC_Train_Data.Valid
         then
            --  5.11.2.2 S140 b), S150: the MA request is the authority
            --  half's (after message 6, D130); the wait for the answer
            RBC_Wait := True;
            RBC_Wait_Count := C.SR_Authorisations;
            Put_Event (Event_Start, 1, 0);
         else
            Put_Event (Event_Start, 0, 0);
         end if;
      end if;

      --  a proposal lives in SB (the start of mission engaged) and PT, in
      --  the level it was made for: the mode proposed is the level's
      --  (5.4.3.2 S20 a) to d), S22 to S24), and the level re-entered
      --  takes the procedure back to S2 (5.4.3.3, "Following S10 or S20:
      --  Driver chooses to re-enter the level"), whence 'Start' again
      if Proposal
        and then (not ((M = M_SB and then Engaged) or else M = M_PT)
                  or else not C.Level_Valid
                  or else C.Level /= Proposal_Level)
      then
         Proposal := False;
      end if;

      --  the driver's acknowledgement of the mode proposed (DMI ack kind
      --  1): 4.6.3 [8], [58], [60]
      if Proposal and then Mode_Acknowledged then
         Acked_Now := True;
         Acked_M := Proposal_Mode;
         Put_Event (Event_Acked, Mode_T'Pos (Proposal_Mode), 0);
      end if;
   end Take_Start;

   --  3.18.3.3.1: the Train Data entry after the start of mission, in the
   --  modes of 4.7.2 other than SB (in SB the standstill supervision of
   --  4.4.7.1.5 applies). The entry ends when the DMI reports the
   --  Train data window left without the data (action 22), and still at
   --  the next button of the Main window reported, the end of the
   --  mission or a mode without the entry.
   --  4.4.11.1.5.1, 4.4.11.1.5: the SR speed / distance entry, in SR,
   --  from the window opened (action 23) until the data are entered, the
   --  window is left (action 24) or SR is left. Decision: the entry is
   --  watched whatever the speed (the DMI offers the window only at
   --  standstill, DMI Table 34 #2)
   procedure Take_Data_Entry (M : Mode_T)
     with Global => (In_Out => (TD_Entry, SoM_TD_Entry, SR_Entry),
                     Input  => (Mission_On, Engaged,
                                EVC_Driver_Requests.State))
   is
      Entry_Mode : constant Boolean :=
        Mission_On
        and then M in M_FS | M_AD | M_LS | M_SR | M_OS | M_UN | M_SN;
   begin
      if not Engaged
        or else Entered (EVC_Driver_Requests.Train_Data)
        or else Selected (EVC_Driver_Requests.Main_Window_Button)
        or else Selected (EVC_Driver_Requests.Train_Data_Left)
      then
         SoM_TD_Entry := False;
      elsif Selected (EVC_Driver_Requests.Train_Data_Entry) then
         SoM_TD_Entry := True;
      end if;
      if not Entry_Mode
        or else Entered (EVC_Driver_Requests.Train_Data)
        or else Selected (EVC_Driver_Requests.Main_Window_Button)
        or else Selected (EVC_Driver_Requests.Train_Data_Left)
      then
         TD_Entry := False;
      elsif Selected (EVC_Driver_Requests.Train_Data_Entry) then
         TD_Entry := True;
      end if;
      if M /= M_SR
        or else Entered (EVC_Driver_Requests.SR_Data)
        or else Selected (EVC_Driver_Requests.SR_Data_Left)
      then
         SR_Entry := False;
      elsif Selected (EVC_Driver_Requests.SR_Data_Entry) then
         SR_Entry := True;
      end if;
   end Take_Data_Entry;

   procedure Evaluate (C : Context_T) is
      M : constant Mode_T := C.Mode;
   begin
      Event_N := 0;
      Acked_Now := False;
      Desk_Closed_Now := False;
      TD_Now := False;
      TRN_N := False;
      Cat_N := False;

      Take_Desk (C, M);
      Take_Identity (C, M);
      --  5.4.3.2 S1 -> D2: the driver ID entered or revalidated in SB
      --  during the start of mission
      D2_Now := Engaged and then M = M_SB
        and then Entered (EVC_Driver_Requests.Driver_ID)
        and then Driver_S = Valid;
      Take_Data (C, M);
      Take_National_SR (C, M);
      Take_Data_Entry (M);
      Take_RBC_Answer (C, M);
      Take_Start (C, M);
      SR_RBC_Seen := C.SR_Authorisations;
   end Evaluate;

   procedure Take_Loop_SR (S : Loop_SR_T; V : EVC_Odometry.Virtual_T;
                           M : Mode_T)
     with Refined_Global => (In_Out => (SR_D, SR_Loop, SR_Loop_After),
                             Input  => SR_RBC_Seen)
   is
   begin
      if M = M_SR then
         SR_D := V;
         SR_Loop := S;
         SR_Loop_After := SR_RBC_Seen;
      end if;
   end Take_Loop_SR;

   procedure Override_In_SR (C : Context_T) is
   begin
      Start_National_SR (C);
      Put_Event (Event_SR_Data,
                 Natural (C.V_NVSTFF) * 36 / 1000 / 5,
                 Natural (Length_T'Min (C.D_NVSTFF / 10_000, 255)));
   end Override_In_SR;

   procedure Set_For_Test (M : Mode_T; C : Context_T) is
   begin
      if M = M_SR then
         Start_National_SR (C);
      end if;
   end Set_For_Test;

   procedure Mode_Entered (From, To : Mode_T; C : Context_T) is
   begin
      Proposal := False;
      Acked_Now := False;
      --  4.4.20.1.7: one transition SH -> PS, inactive once SH is left
      if From = M_SH and then Continue_On then
         Continue_On := False;
         Put_Event (Event_Continue, 0, Mode_T'Pos (To));
      end if;
      --  5.4.3.2 S0 in the mode entered (5.4.3.2.1: the procedure ends
      --  with the transition to another mode than SB)
      if (To = M_SB and then C.Desk_Open) /= Engaged then
         Engaged := not Engaged;
         Put_Event (Event_SoM, (if Engaged then 1 else 0), 0);
      end if;

      --  4.10: the driver ID and the train running number are to be
      --  revalidated in SB, deleted in SL; the Train Data revalidated in
      --  SB, SH, SM and NL
      if To = M_SB then
         if Driver_S = Valid then
            Driver_S := Invalid;
         end if;
         if TRN_S = Valid then
            TRN_S := Invalid;
         end if;
      elsif To = M_SL then
         Driver_S := Unknown;
         Driver_V := (others => <>);
         TRN_S := Unknown;
         TRN_V := (others => <>);
      end if;
      if To in M_SB | M_SH | M_SM | M_NL then
         EVC_Train_Data.Invalidate;
      end if;

      --  5.5.2: the end of mission
      if (To = M_SB
          and then (From in M_FS | M_AD | M_LS | M_OS | M_SM | M_UN | M_NL
                          | M_SR | M_RV | M_SN
                    or else (From = M_PT and then Mission_On)))
        or else
         (To = M_SH
          and then (From in M_FS | M_AD | M_LS | M_OS | M_SR | M_SM | M_SN
                          | M_UN
                    or else (From = M_PT and then Mission_On)))
      then
         Put_Event (Event_EoM, Mode_T'Pos (To), Mode_T'Pos (From));
         Mission_On := False;
      end if;
      --  5.4.6.1: the start of a mission
      if Mission_Mode (To) and then not Mission_On then
         Mission_On := True;
         Put_Event (Event_Mission, Mode_T'Pos (To), Mode_T'Pos (From));
      end if;

      --  4.4.11.1.6.2: the national values when SR is entered, the SR
      --  distance from there (4.4.11.1.3.1 a); 4.10: deleted on leaving
      --  SR but in PT
      if To = M_SR then
         Start_National_SR (C);
      elsif To /= M_PT then
         SR_V := 0;
         SR_D := (others => <>);
         SR_Loop := (others => <>);
      end if;
   end Mode_Entered;

end EVC_Mission;
