--  ETCS on-board (EVC)
--  The stored information kept over No Power (see the specification)

with ETCS_Variables;        use ETCS_Variables;
with EVC_Config;
with EVC_Distances;
with EVC_Location;
with EVC_Origins;
with EVC_Profiles;
with EVC_Supervision_Input; use EVC_Supervision_Input;

package body EVC_Retained
  with SPARK_Mode => On,
       Refined_State => (State => Store,
                         Sequence => (Last_Counter, Next_Slot))
is

   Store : Kept_T;

   --  the counter of the last image taken or given
   Last_Counter : Unsigned_32 := 0;
   --  the copy the next image taken overwrites
   Next_Slot    : Slot_T := First;

   function Other (C : Slot_T) return Slot_T is
     (if C = First then Second else First);

   function Next_Copy return Slot_T is (Next_Slot)
     with Refined_Global => Next_Slot;

   procedure Erase is
   begin
      Store := (others => <>);
   end Erase;

   function Saved return Boolean is (Store.Saved)
     with Refined_Global => Store;

   procedure Save (K : Kept_T) is
   begin
      Store := K;
   end Save;

   function Mark return Mark_T is (Store.Mark)
     with Refined_Global => Store;

   procedure Mark_Failure is
   begin
      Store.Mark := Failure_Mark;
   end Mark_Failure;

   procedure Mark_Isolation is
   begin
      Store.Mark := Isolation_Mark;
   end Mark_Isolation;

   procedure Mark_Fault is
   begin
      Store.Mark := Fault_Mark;
   end Mark_Fault;

   procedure Load (K : out Kept_T) is
   begin
      K := Store;
   end Load;

   --  The fields

   subtype LLI is Long_Long_Integer;

   Magic : constant Byte_Array (1 .. 4) :=
     (16#45#, 16#56#, 16#43#, 16#4B#);   -- "EVCK"

   --  Pos advanced by W bytes, saturated
   procedure Advance (Pos : in out Natural; W : Positive)
     with Global => null
   is
   begin
      Pos := (if Pos <= Natural'Last - W then Pos + W else Natural'Last);
   end Advance;

   --  V in W bytes (at most 8) at Pos, least significant first, in two's
   --  complement; nothing is written where B ends
   procedure Put_I (B : in out Byte_Array; Pos : in out Natural;
                    V : LLI; W : Positive)
     with Global => null
   is
      --  the bytes from the least significant, U shifted by one byte a
      --  step (a constant shift, not one of 8 * K bits)
      U : Unsigned_64 :=
        (if V >= 0 then Unsigned_64 (V)
         else Unsigned_64'Last - Unsigned_64 (-(V + 1)));
   begin
      for K in 0 .. Natural'Min (W, 8) - 1 loop
         pragma Loop_Invariant (True);
         if Pos in B'Range and then B'Last - Pos >= K then
            B (Pos + K) := Byte (U and 16#FF#);
         end if;
         U := Shift_Right (U, 8);
      end loop;
      Advance (Pos, W);
   end Put_I;

   --  The value of W bytes (at most 8) at Pos, sign extended when Lo is
   --  negative; Lo and OK False when it is not in Lo .. Hi or B ends
   procedure Get_I (B : Byte_Array; Pos : in out Natural; W : Positive;
                    Lo, Hi : LLI; V : out LLI; OK : in out Boolean)
     with Global => null,
          Pre => Lo <= Hi,
          Post => V in Lo .. Hi
   is
      N : constant Positive := Natural'Min (W, 8);
      U : Unsigned_64 := 0;
      S : LLI;
   begin
      V := Lo;
      if Pos in B'Range and then B'Last - Pos >= N - 1 then
         for K in 0 .. N - 1 loop
            pragma Loop_Invariant (True);
            U := U or Shift_Left (Unsigned_64 (B (Pos + K)), 8 * K);
         end loop;
         if Lo < 0 and then N < 8 and then B (Pos + (N - 1)) >= 16#80# then
            U := U or Shift_Left (Unsigned_64'Last, 8 * N);
         end if;
         S := (if U <= Unsigned_64 (LLI'Last) then LLI (U)
               else -LLI (Unsigned_64'Last - U) - 1);
         if S in Lo .. Hi then
            V := S;
         else
            OK := False;
         end if;
      else
         OK := False;
      end if;
      Advance (Pos, W);
   end Get_I;

   procedure Put_U64 (B : in out Byte_Array; Pos : in out Natural;
                      U : Unsigned_64)
     with Global => null
   is
   begin
      Put_I (B, Pos, (if U <= Unsigned_64 (LLI'Last) then LLI (U)
                      else -LLI (Unsigned_64'Last - U) - 1), 8);
   end Put_U64;

   procedure Get_U64 (B : Byte_Array; Pos : in out Natural;
                      U : out Unsigned_64; OK : in out Boolean)
     with Global => null
   is
      V : LLI;
   begin
      Get_I (B, Pos, 8, LLI'First, LLI'Last, V, OK);
      U := (if V >= 0 then Unsigned_64 (V)
            else Unsigned_64'Last - Unsigned_64 (-(V + 1)));
   end Get_U64;

   --  A count of at most 255, in one byte
   procedure Get_Small (B : Byte_Array; Pos : in out Natural; Max : Natural;
                        X : out Natural; OK : in out Boolean)
     with Global => null,
          Pre => Max <= 255,
          Post => X <= Max
   is
      V : LLI;
   begin
      Get_I (B, Pos, 1, 0, LLI (Max), V, OK);
      X := Natural (V);
   end Get_Small;

   generic
      type T is (<>);
      W : Positive;
   procedure Get_D (B : Byte_Array; Pos : in out Natural; X : out T;
                    OK : in out Boolean)
     with Global => null;

   procedure Get_D (B : Byte_Array; Pos : in out Natural; X : out T;
                    OK : in out Boolean)
   is
      V : LLI;
   begin
      Get_I (B, Pos, W, T'Pos (T'First), T'Pos (T'Last), V, OK);
      X := T'Val (V);
   end Get_D;

   procedure Get_Bool  is new Get_D (Boolean, 1);
   procedure Get_Level is new Get_D (Level_T, 1);
   procedure Get_Sense is new Get_D (EVC_Distances.Sense_T, 1);
   procedure Get_Dir   is new Get_D (EVC_Distances.Direction_T, 1);
   procedure Get_Net   is new Get_D (EVC_Config.Network_Type_T, 1);
   procedure Get_Kind  is new Get_D (EVC_Location.Item_Kind_T, 1);
   procedure Get_Use   is new Get_D (Redadh_Use_T, 1);
   procedure Get_From  is new Get_D (EVC_VBC.Origin_T, 1);
   procedure Get_Dist  is new Get_D (EVC_Distances.Dist_T, 6);
   procedure Get_Len   is new Get_D (EVC_Distances.Length_T, 6);
   procedure Get_Nat   is new Get_D (Natural, 4);
   procedure Get_C     is new Get_D (NID_C_T, 2);
   procedure Get_BG    is new Get_D (NID_BG_T, 2);
   procedure Get_RBC   is new Get_D (NID_RBC_T, 2);
   procedure Get_MN    is new Get_D (NID_MN_T, 3);
   procedure Get_Mark  is new Get_D (NID_VBCMK_T, 1);
   procedure Get_TVBC  is new Get_D (T_VBC_T, 1);
   procedure Get_Loop  is new Get_D (NID_LOOP_T, 2);
   procedure Get_Code  is new Get_D (Q_SSCODE_T, 1);
   procedure Get_LDir  is new Get_D (Q_LOOPDIR_T, 1);
   procedure Get_Speed is new Get_D (Speed_Cms_T, 2);
   procedure Get_Time  is new Get_D (EVC_Supervision_Input.Time_Ms_T, 3);
   procedure Get_Fact  is new Get_D (Factor_Milli_T, 2);
   procedure Get_Dec   is new Get_D (Decel_Mms2_T, 2);
   procedure Get_Orig  is new Get_D (EVC_Origins.Count_T, 1);
   procedure Get_Lang  is new Get_D (Language_T, 2);
   procedure Get_Kept_Mark is new Get_D (Mark_T, 1);

   --  The records, Put and Get in the same order

   procedure Put_Table (B : in out Byte_Array; Pos : in out Natural;
                        T : EVC_Levels.Priority_Table_T)
     with Global => null
   is
   begin
      Put_I (B, Pos, LLI (T.Count), 1);
      for I in T.List'Range loop
         pragma Loop_Invariant (True);
         Put_I (B, Pos, Level_T'Pos (T.List (I).Level), 1);
         Put_I (B, Pos, LLI (T.List (I).NTC), 1);
         Put_I (B, Pos, EVC_Distances.Length_T'Pos (T.List (I).Ack_Length), 6);
      end loop;
      Put_I (B, Pos, Boolean'Pos (T.Above_3), 1);
   end Put_Table;

   procedure Get_Table (B : Byte_Array; Pos : in out Natural;
                        T : in out EVC_Levels.Priority_Table_T;
                        OK : in out Boolean)
     with Global => null
   is
   begin
      Get_Small (B, Pos, EVC_Levels.Max_Priorities, T.Count, OK);
      for I in T.List'Range loop
         pragma Loop_Invariant (True);
         Get_Level (B, Pos, T.List (I).Level, OK);
         Get_Small (B, Pos, 255, T.List (I).NTC, OK);
         Get_Len (B, Pos, T.List (I).Ack_Length, OK);
      end loop;
      Get_Bool (B, Pos, T.Above_3, OK);
   end Get_Table;

   procedure Put_Anchor (B : in out Byte_Array; Pos : in out Natural;
                         A : EVC_Location.Anchor_T)
     with Global => null
   is
   begin
      Put_I (B, Pos, Boolean'Pos (A.Valid), 1);
      Put_I (B, Pos, NID_C_T'Pos (A.Id.NID_C), 2);
      Put_I (B, Pos, NID_BG_T'Pos (A.Id.NID_BG), 2);
      Put_I (B, Pos, EVC_Distances.Dist_T'Pos (A.X), 6);
      Put_I (B, Pos, EVC_Distances.Length_T'Pos (A.Low), 6);
      Put_I (B, Pos, EVC_Distances.Length_T'Pos (A.High), 6);
      Put_I (B, Pos, EVC_Distances.Length_T'Pos (A.Locacc), 6);
      Put_I (B, Pos, EVC_Distances.Direction_T'Pos (A.Orientation), 1);
      Put_I (B, Pos, EVC_Distances.Direction_T'Pos (A.Crossing), 1);
      Put_I (B, Pos, Boolean'Pos (A.Linked), 1);
      Put_I (B, Pos, Natural'Pos (A.Seq), 4);
   end Put_Anchor;

   procedure Get_Anchor (B : Byte_Array; Pos : in out Natural;
                         A : out EVC_Location.Anchor_T;
                         OK : in out Boolean)
     with Global => null
   is
   begin
      Get_Bool (B, Pos, A.Valid, OK);
      Get_C (B, Pos, A.Id.NID_C, OK);
      Get_BG (B, Pos, A.Id.NID_BG, OK);
      Get_Dist (B, Pos, A.X, OK);
      Get_Len (B, Pos, A.Low, OK);
      Get_Len (B, Pos, A.High, OK);
      Get_Len (B, Pos, A.Locacc, OK);
      Get_Dir (B, Pos, A.Orientation, OK);
      Get_Dir (B, Pos, A.Crossing, OK);
      Get_Bool (B, Pos, A.Linked, OK);
      Get_Nat (B, Pos, A.Seq, OK);
   end Get_Anchor;

   procedure Put_Position (B : in out Byte_Array; Pos : in out Natural;
                           P : EVC_Position.Kept_Position_T)
     with Global => null
   is
   begin
      Put_I (B, Pos, Boolean'Pos (P.Known), 1);
      Put_I (B, Pos, Boolean'Pos (P.Unlinked), 1);
      Put_Anchor (B, Pos, P.Ref);
      Put_I (B, Pos, EVC_Distances.Dist_T'Pos (P.Away), 6);
      Put_I (B, Pos, EVC_Distances.Sense_T'Pos (P.Orient), 1);
      Put_I (B, Pos, Boolean'Pos (P.Orient_Known), 1);
   end Put_Position;

   procedure Get_Position (B : Byte_Array; Pos : in out Natural;
                           P : out EVC_Position.Kept_Position_T;
                           OK : in out Boolean)
     with Global => null
   is
   begin
      Get_Bool (B, Pos, P.Known, OK);
      Get_Bool (B, Pos, P.Unlinked, OK);
      Get_Anchor (B, Pos, P.Ref, OK);
      Get_Dist (B, Pos, P.Away, OK);
      Get_Sense (B, Pos, P.Orient, OK);
      Get_Bool (B, Pos, P.Orient_Known, OK);
   end Get_Position;

   procedure Put_Radio (B : in out Byte_Array; Pos : in out Natural;
                        R : EVC_Radio.RBC_Contact_T;
                        N : EVC_Radio.Network_T)
     with Global => null
   is
   begin
      Put_I (B, Pos, Boolean'Pos (R.Known), 1);
      Put_I (B, Pos, Boolean'Pos (R.Valid), 1);
      Put_I (B, Pos, NID_C_T'Pos (R.RBC.NID_C), 2);
      Put_I (B, Pos, NID_RBC_T'Pos (R.RBC.NID_RBC), 2);
      Put_U64 (B, Pos, Unsigned_64 (R.Radio));
      Put_I (B, Pos, Boolean'Pos (N.Known), 1);
      Put_I (B, Pos, NID_MN_T'Pos (N.NID_MN), 3);
      Put_I (B, Pos, Boolean'Pos (N.Registered), 1);
      Put_I (B, Pos, Boolean'Pos (N.Type_Known), 1);
      Put_I (B, Pos, EVC_Config.Network_Type_T'Pos (N.Net_Type), 1);
   end Put_Radio;

   procedure Get_Radio (B : Byte_Array; Pos : in out Natural;
                        R : out EVC_Radio.RBC_Contact_T;
                        N : out EVC_Radio.Network_T;
                        OK : in out Boolean)
     with Global => null
   is
      U : Unsigned_64;
   begin
      Get_Bool (B, Pos, R.Known, OK);
      Get_Bool (B, Pos, R.Valid, OK);
      Get_C (B, Pos, R.RBC.NID_C, OK);
      Get_RBC (B, Pos, R.RBC.NID_RBC, OK);
      Get_U64 (B, Pos, U, OK);
      R.Radio := NID_RADIO_T (U);
      Get_Bool (B, Pos, N.Known, OK);
      Get_MN (B, Pos, N.NID_MN, OK);
      Get_Bool (B, Pos, N.Registered, OK);
      Get_Bool (B, Pos, N.Type_Known, OK);
      Get_Net (B, Pos, N.Net_Type, OK);
   end Get_Radio;

   procedure Put_Kv (B : in out Byte_Array; Pos : in out Natural;
                     S : Kv_Set_T)
     with Global => null
   is
   begin
      Put_I (B, Pos, LLI (S.Count), 1);
      for I in S.Steps'Range loop
         pragma Loop_Invariant (True);
         Put_I (B, Pos, Speed_Cms_T'Pos (S.Steps (I).Speed), 2);
         Put_I (B, Pos, Factor_Milli_T'Pos (S.Steps (I).Factor), 2);
      end loop;
   end Put_Kv;

   procedure Get_Kv (B : Byte_Array; Pos : in out Natural;
                     S : in out Kv_Set_T; OK : in out Boolean)
     with Global => null
   is
   begin
      Get_Small (B, Pos, Max_Kv_Steps, S.Count, OK);
      for I in S.Steps'Range loop
         pragma Loop_Invariant (True);
         Get_Speed (B, Pos, S.Steps (I).Speed, OK);
         Get_Fact (B, Pos, S.Steps (I).Factor, OK);
      end loop;
   end Get_Kv;

   procedure Put_Kr (B : in out Byte_Array; Pos : in out Natural;
                     S : Kr_Set_T)
     with Global => null
   is
   begin
      Put_I (B, Pos, LLI (S.Count), 1);
      for I in S.Steps'Range loop
         pragma Loop_Invariant (True);
         Put_I (B, Pos, EVC_Distances.Length_T'Pos (S.Steps (I).Length), 6);
         Put_I (B, Pos, Factor_Milli_T'Pos (S.Steps (I).Factor), 2);
      end loop;
   end Put_Kr;

   procedure Get_Kr (B : Byte_Array; Pos : in out Natural;
                     S : in out Kr_Set_T; OK : in out Boolean)
     with Global => null
   is
   begin
      Get_Small (B, Pos, Max_Kv_Steps, S.Count, OK);
      for I in S.Steps'Range loop
         pragma Loop_Invariant (True);
         Get_Len (B, Pos, S.Steps (I).Length, OK);
         Get_Fact (B, Pos, S.Steps (I).Factor, OK);
      end loop;
   end Get_Kr;

   procedure Put_Values (B : in out Byte_Array; Pos : in out Natural;
                         V : National_Values_T)
     with Global => null
   is
   begin
      Put_I (B, Pos, LLI (V.M_NVEBCL), 1);
      Put_I (B, Pos, Boolean'Pos (V.Q_NVGUIPERM), 1);
      Put_I (B, Pos, Boolean'Pos (V.Q_NVSBTSMPERM), 1);
      Put_I (B, Pos, Boolean'Pos (V.Q_NVINHSMICPERM), 1);
      Put_I (B, Pos, Boolean'Pos (V.Q_NVEMRRLS), 1);
      Put_I (B, Pos, Boolean'Pos (V.Q_NVSBFBPERM), 1);
      Put_I (B, Pos, Speed_Cms_T'Pos (V.V_NVREL), 2);
      Put_I (B, Pos, EVC_Distances.Length_T'Pos (V.D_NVROLL), 6);
      Put_I (B, Pos, Speed_Cms_T'Pos (V.V_NVALLOWOVTRP), 2);
      Put_I (B, Pos, Speed_Cms_T'Pos (V.V_NVSUPOVTRP), 2);
      Put_I (B, Pos, EVC_Distances.Length_T'Pos (V.D_NVOVTRP), 6);
      Put_I (B, Pos, EVC_Supervision_Input.Time_Ms_T'Pos (V.T_NVOVTRP), 3);
      Put_I (B, Pos, EVC_Distances.Length_T'Pos (V.D_NVPOTRP), 6);
      Put_I (B, Pos, Speed_Cms_T'Pos (V.V_NVSHUNT), 2);
      Put_I (B, Pos, Speed_Cms_T'Pos (V.V_NVSTFF), 2);
      Put_I (B, Pos, Speed_Cms_T'Pos (V.V_NVONSIGHT), 2);
      Put_I (B, Pos, Speed_Cms_T'Pos (V.V_NVLIMSUPERV), 2);
      Put_I (B, Pos, Speed_Cms_T'Pos (V.V_NVUNFIT), 2);
      Put_I (B, Pos, EVC_Distances.Length_T'Pos (V.D_NVSTFF), 6);
      Put_I (B, Pos, Factor_Milli_T'Pos (V.M_NVAVADH), 2);
      Put_I (B, Pos, Decel_Mms2_T'Pos (V.A_NVMAXREDADH1), 2);
      Put_I (B, Pos, Decel_Mms2_T'Pos (V.A_NVMAXREDADH2), 2);
      Put_I (B, Pos, Decel_Mms2_T'Pos (V.A_NVMAXREDADH3), 2);
      Put_I (B, Pos, Boolean'Pos (V.Q_NVDRIVER_ADHES), 1);
      Put_Kv (B, Pos, V.Kv_Int_Fresh);
      Put_Kv (B, Pos, V.Kv_Int_Passenger);
      Put_Kr (B, Pos, V.Kr_Int);
      Put_I (B, Pos, Factor_Milli_T'Pos (V.Kt_Int), 2);
      Put_Kv (B, Pos, V.Kv_Int_Passenger_B);
      Put_I (B, Pos, Decel_Mms2_T'Pos (V.A_NVP12), 2);
      Put_I (B, Pos, Decel_Mms2_T'Pos (V.A_NVP23), 2);
   end Put_Values;

   procedure Get_Values (B : Byte_Array; Pos : in out Natural;
                         V : in out National_Values_T; OK : in out Boolean)
     with Global => null
   is
   begin
      Get_Small (B, Pos, 9, V.M_NVEBCL, OK);
      Get_Bool (B, Pos, V.Q_NVGUIPERM, OK);
      Get_Bool (B, Pos, V.Q_NVSBTSMPERM, OK);
      Get_Bool (B, Pos, V.Q_NVINHSMICPERM, OK);
      Get_Bool (B, Pos, V.Q_NVEMRRLS, OK);
      Get_Bool (B, Pos, V.Q_NVSBFBPERM, OK);
      Get_Speed (B, Pos, V.V_NVREL, OK);
      Get_Len (B, Pos, V.D_NVROLL, OK);
      Get_Speed (B, Pos, V.V_NVALLOWOVTRP, OK);
      Get_Speed (B, Pos, V.V_NVSUPOVTRP, OK);
      Get_Len (B, Pos, V.D_NVOVTRP, OK);
      Get_Time (B, Pos, V.T_NVOVTRP, OK);
      Get_Len (B, Pos, V.D_NVPOTRP, OK);
      Get_Speed (B, Pos, V.V_NVSHUNT, OK);
      Get_Speed (B, Pos, V.V_NVSTFF, OK);
      Get_Speed (B, Pos, V.V_NVONSIGHT, OK);
      Get_Speed (B, Pos, V.V_NVLIMSUPERV, OK);
      Get_Speed (B, Pos, V.V_NVUNFIT, OK);
      Get_Len (B, Pos, V.D_NVSTFF, OK);
      Get_Fact (B, Pos, V.M_NVAVADH, OK);
      Get_Dec (B, Pos, V.A_NVMAXREDADH1, OK);
      Get_Dec (B, Pos, V.A_NVMAXREDADH2, OK);
      Get_Dec (B, Pos, V.A_NVMAXREDADH3, OK);
      Get_Bool (B, Pos, V.Q_NVDRIVER_ADHES, OK);
      Get_Kv (B, Pos, V.Kv_Int_Fresh, OK);
      Get_Kv (B, Pos, V.Kv_Int_Passenger, OK);
      Get_Kr (B, Pos, V.Kr_Int, OK);
      Get_Fact (B, Pos, V.Kt_Int, OK);
      Get_Kv (B, Pos, V.Kv_Int_Passenger_B, OK);
      Get_Dec (B, Pos, V.A_NVP12, OK);
      Get_Dec (B, Pos, V.A_NVP23, OK);
   end Get_Values;

   procedure Put_Countries (B : in out Byte_Array; Pos : in out Natural;
                            C : EVC_National_Values.Countries_T)
     with Global => null
   is
   begin
      for I in C'Range loop
         pragma Loop_Invariant (True);
         Put_I (B, Pos, NID_C_T'Pos (C (I)), 2);
      end loop;
   end Put_Countries;

   procedure Get_Countries (B : Byte_Array; Pos : in out Natural;
                            C : out EVC_National_Values.Countries_T;
                            OK : in out Boolean)
     with Global => null
   is
   begin
      for I in C'Range loop
         pragma Loop_Invariant (True);
         Get_C (B, Pos, C (I), OK);
      end loop;
   end Get_Countries;

   procedure Put_Part (B : in out Byte_Array; Pos : in out Natural;
                       P : EVC_National_Values.Part_Countries_T)
     with Global => null
   is
   begin
      Put_I (B, Pos, Boolean'Pos (P.Own), 1);
      Put_I (B, Pos, LLI (P.Count), 1);
      Put_Countries (B, Pos, P.Countries);
   end Put_Part;

   procedure Get_Part (B : Byte_Array; Pos : in out Natural;
                       P : out EVC_National_Values.Part_Countries_T;
                       OK : in out Boolean)
     with Global => null
   is
   begin
      Get_Bool (B, Pos, P.Own, OK);
      Get_Small (B, Pos, EVC_National_Values.Max_Countries, P.Count, OK);
      Get_Countries (B, Pos, P.Countries, OK);
   end Get_Part;

   procedure Put_National (B : in out Byte_Array; Pos : in out Natural;
                           S : EVC_National_Values.Set_T)
     with Global => null
   is
   begin
      Put_Values (B, Pos, S.Values);
      Put_I (B, Pos, LLI (S.M_NVCONTACT), 1);
      Put_I (B, Pos, EVC_Supervision_Input.Time_Ms_T'Pos (S.T_NVCONTACT), 3);
      Put_I (B, Pos, Boolean'Pos (S.M_NVDERUN), 1);
      Put_I (B, Pos, EVC_Distances.Length_T'Pos (S.Q_NVLOCACC), 6);
      for I in S.Redadh_Use'Range loop
         pragma Loop_Invariant (True);
         Put_I (B, Pos, Redadh_Use_T'Pos (S.Redadh_Use (I)), 1);
      end loop;
      Put_I (B, Pos, Boolean'Pos (S.From_Trackside), 1);
      Put_I (B, Pos, LLI (S.Country_Count), 1);
      Put_Countries (B, Pos, S.Countries);
      Put_Part (B, Pos, S.Limits_Of);
      Put_Part (B, Pos, S.Braking_Of);
   end Put_National;

   procedure Get_National (B : Byte_Array; Pos : in out Natural;
                           S : in out EVC_National_Values.Set_T;
                           OK : in out Boolean)
     with Global => null
   is
   begin
      Get_Values (B, Pos, S.Values, OK);
      Get_Small (B, Pos, 2, S.M_NVCONTACT, OK);
      Get_Time (B, Pos, S.T_NVCONTACT, OK);
      Get_Bool (B, Pos, S.M_NVDERUN, OK);
      Get_Len (B, Pos, S.Q_NVLOCACC, OK);
      for I in S.Redadh_Use'Range loop
         pragma Loop_Invariant (True);
         Get_Use (B, Pos, S.Redadh_Use (I), OK);
      end loop;
      Get_Bool (B, Pos, S.From_Trackside, OK);
      Get_Small (B, Pos, EVC_National_Values.Max_Countries,
                 S.Country_Count, OK);
      Get_Countries (B, Pos, S.Countries, OK);
      Get_Part (B, Pos, S.Limits_Of, OK);
      Get_Part (B, Pos, S.Braking_Of, OK);
   end Get_National;

   procedure Put_VBC (B : in out Byte_Array; Pos : in out Natural;
                      V : EVC_VBC.Kept_T)
     with Global => null
   is
   begin
      for I in V.Covers'Range loop
         pragma Loop_Invariant (True);
         Put_I (B, Pos, Boolean'Pos (V.Covers (I).Used), 1);
         Put_I (B, Pos, NID_C_T'Pos (V.Covers (I).NID_C), 2);
         Put_I (B, Pos, NID_VBCMK_T'Pos (V.Covers (I).Marker), 1);
         Put_I (B, Pos, T_VBC_T'Pos (V.Covers (I).T_VBC), 1);
         Put_U64 (B, Pos, V.Covers (I).Left);
         Put_U64 (B, Pos, V.Covers (I).End_UTC);
         Put_I (B, Pos, EVC_VBC.Origin_T'Pos (V.Covers (I).Origin), 1);
      end loop;
   end Put_VBC;

   procedure Get_VBC (B : Byte_Array; Pos : in out Natural;
                      V : in out EVC_VBC.Kept_T; OK : in out Boolean)
     with Global => null
   is
   begin
      for I in V.Covers'Range loop
         pragma Loop_Invariant (True);
         Get_Bool (B, Pos, V.Covers (I).Used, OK);
         Get_C (B, Pos, V.Covers (I).NID_C, OK);
         Get_Mark (B, Pos, V.Covers (I).Marker, OK);
         Get_TVBC (B, Pos, V.Covers (I).T_VBC, OK);
         Get_U64 (B, Pos, V.Covers (I).Left, OK);
         Get_U64 (B, Pos, V.Covers (I).End_UTC, OK);
         Get_From (B, Pos, V.Covers (I).Origin, OK);
      end loop;
   end Get_VBC;

   procedure Put_Item (B : in out Byte_Array; Pos : in out Natural;
                       I : EVC_Location.Item_T)
     with Global => null
   is
   begin
      Put_I (B, Pos, Boolean'Pos (I.Valid), 1);
      Put_I (B, Pos, EVC_Location.Item_Kind_T'Pos (I.Kind), 1);
      Put_Anchor (B, Pos, I.Ref);
      Put_I (B, Pos, EVC_Distances.Sense_T'Pos (I.Sense), 1);
      Put_I (B, Pos, EVC_Distances.Dist_T'Pos (I.D), 6);
      Put_I (B, Pos, Boolean'Pos (I.Last_C), 1);
      Put_I (B, Pos, Boolean'Pos (I.Last_C_Later), 1);
   end Put_Item;

   procedure Get_Item (B : Byte_Array; Pos : in out Natural;
                       I : out EVC_Location.Item_T; OK : in out Boolean)
     with Global => null
   is
   begin
      Get_Bool (B, Pos, I.Valid, OK);
      Get_Kind (B, Pos, I.Kind, OK);
      Get_Anchor (B, Pos, I.Ref, OK);
      Get_Sense (B, Pos, I.Sense, OK);
      Get_Dist (B, Pos, I.D, OK);
      Get_Bool (B, Pos, I.Last_C, OK);
      Get_Bool (B, Pos, I.Last_C_Later, OK);
   end Get_Item;

   procedure Put_Place (B : in out Byte_Array; Pos : in out Natural;
                        L : EVC_Profiles.Location_T)
     with Global => null
   is
   begin
      Put_I (B, Pos, EVC_Origins.Count_T'Pos (L.Origin), 1);
      Put_I (B, Pos, EVC_Distances.Dist_T'Pos (L.Offset), 6);
   end Put_Place;

   procedure Get_Place (B : Byte_Array; Pos : in out Natural;
                        L : out EVC_Profiles.Location_T;
                        OK : in out Boolean)
     with Global => null
   is
   begin
      Get_Orig (B, Pos, L.Origin, OK);
      Get_Dist (B, Pos, L.Offset, OK);
   end Get_Place;

   procedure Put_EOLM (B : in out Byte_Array; Pos : in out Natural;
                       E : EVC_Loop.Kept_EOLM_T)
     with Global => null
   is
   begin
      Put_I (B, Pos, Boolean'Pos (E.Known), 1);
      Put_I (B, Pos, NID_C_T'Pos (E.E.NID_C), 2);
      Put_I (B, Pos, NID_LOOP_T'Pos (E.E.NID_LOOP), 2);
      Put_I (B, Pos, Q_SSCODE_T'Pos (E.E.Q_SSCODE), 1);
      Put_I (B, Pos, Q_LOOPDIR_T'Pos (E.E.Q_LOOPDIR), 1);
      Put_Place (B, Pos, E.E.Start_At);
      Put_Place (B, Pos, E.E.End_At);
      Put_I (B, Pos, EVC_Distances.Sense_T'Pos (E.E.Sense), 1);
      Put_I (B, Pos, EVC_Distances.Direction_T'Pos (E.E.Group_Dir), 1);
      Put_I (B, Pos, NID_C_T'Pos (E.E.Group.NID_C), 2);
      Put_I (B, Pos, NID_BG_T'Pos (E.E.Group.NID_BG), 2);
      Put_I (B, Pos, Natural'Pos (E.E.Group_Seq), 4);
      Put_I (B, Pos, Boolean'Pos (E.Items.Used), 1);
      Put_Item (B, Pos, E.Items.Est);
      Put_Item (B, Pos, E.Items.Min);
      Put_Item (B, Pos, E.Items.Max);
      Put_I (B, Pos, Boolean'Pos (E.Entered), 1);
   end Put_EOLM;

   procedure Get_EOLM (B : Byte_Array; Pos : in out Natural;
                       E : out EVC_Loop.Kept_EOLM_T; OK : in out Boolean)
     with Global => null
   is
   begin
      Get_Bool (B, Pos, E.Known, OK);
      Get_C (B, Pos, E.E.NID_C, OK);
      Get_Loop (B, Pos, E.E.NID_LOOP, OK);
      Get_Code (B, Pos, E.E.Q_SSCODE, OK);
      Get_LDir (B, Pos, E.E.Q_LOOPDIR, OK);
      Get_Place (B, Pos, E.E.Start_At, OK);
      Get_Place (B, Pos, E.E.End_At, OK);
      Get_Sense (B, Pos, E.E.Sense, OK);
      Get_Dir (B, Pos, E.E.Group_Dir, OK);
      Get_C (B, Pos, E.E.Group.NID_C, OK);
      Get_BG (B, Pos, E.E.Group.NID_BG, OK);
      Get_Nat (B, Pos, E.E.Group_Seq, OK);
      Get_Bool (B, Pos, E.Items.Used, OK);
      Get_Item (B, Pos, E.Items.Est, OK);
      Get_Item (B, Pos, E.Items.Min, OK);
      Get_Item (B, Pos, E.Items.Max, OK);
      Get_Bool (B, Pos, E.Entered, OK);
   end Get_EOLM;

   procedure Put_Kept (B : in out Byte_Array; Pos : in out Natural;
                       K : Kept_T)
     with Global => null
   is
   begin
      Put_I (B, Pos, Boolean'Pos (K.Saved), 1);
      Put_I (B, Pos, Boolean'Pos (K.Level_Known), 1);
      Put_I (B, Pos, Level_T'Pos (K.Level), 1);
      Put_Table (B, Pos, K.Table);
      Put_I (B, Pos, Boolean'Pos (K.Order.Stored), 1);
      Put_I (B, Pos, Boolean'Pos (K.Order.Conditional), 1);
      Put_Table (B, Pos, K.Order.Table);
      Put_Position (B, Pos, K.Position);
      Put_Radio (B, Pos, K.RBC, K.Network);
      Put_I (B, Pos, Boolean'Pos (K.Version_Known), 1);
      Put_I (B, Pos, Natural'Pos (K.Operated_X), 4);
      Put_National (B, Pos, K.National);
      Put_VBC (B, Pos, K.VBC);
      Put_EOLM (B, Pos, K.EOLM);
      Put_I (B, Pos, Boolean'Pos (K.LS_Marker), 1);
      Put_I (B, Pos, LLI (K.Language), 2);
      Put_I (B, Pos, Mark_T'Pos (K.Mark), 1);
      Put_I (B, Pos, Boolean'Pos (K.Position_Valid), 1);
      Put_I (B, Pos, Boolean'Pos (K.Level_Valid), 1);
   end Put_Kept;

   procedure Get_Kept (B : Byte_Array; Pos : in out Natural;
                       K : in out Kept_T; OK : in out Boolean)
     with Global => null
   is
   begin
      Get_Bool (B, Pos, K.Saved, OK);
      Get_Bool (B, Pos, K.Level_Known, OK);
      Get_Level (B, Pos, K.Level, OK);
      Get_Table (B, Pos, K.Table, OK);
      Get_Bool (B, Pos, K.Order.Stored, OK);
      Get_Bool (B, Pos, K.Order.Conditional, OK);
      Get_Table (B, Pos, K.Order.Table, OK);
      Get_Position (B, Pos, K.Position, OK);
      Get_Radio (B, Pos, K.RBC, K.Network, OK);
      Get_Bool (B, Pos, K.Version_Known, OK);
      Get_Nat (B, Pos, K.Operated_X, OK);
      Get_National (B, Pos, K.National, OK);
      Get_VBC (B, Pos, K.VBC, OK);
      Get_EOLM (B, Pos, K.EOLM, OK);
      Get_Bool (B, Pos, K.LS_Marker, OK);
      Get_Lang (B, Pos, K.Language, OK);
      Get_Kept_Mark (B, Pos, K.Mark, OK);
      Get_Bool (B, Pos, K.Position_Valid, OK);
      Get_Bool (B, Pos, K.Level_Valid, OK);
   end Get_Kept;

   --  The image

   procedure Encode (K : Kept_T; Counter : Unsigned_32; Image : out Image_T)
   is
      Pos : Natural := Magic'Length + 1;
      CRC : Unsigned_32;
   begin
      Image := (others => 0);
      for I in Magic'Range loop
         pragma Loop_Invariant (True);
         Image (I) := Magic (I);
      end loop;
      Put_I (Image, Pos, Image_Version, 2);
      Put_I (Image, Pos, LLI (Counter), 4);
      Put_I (Image, Pos, Image_Length, 2);
      Put_Kept (Image, Pos, K);
      --  the CRC where the fields end; an image of another length is
      --  left without it, refused
      if Pos = Image_Length - 3 then
         CRC := EVC_Config.CRC_32 (Image (1 .. Image_Length - 4));
         for I in 0 .. 3 loop
            pragma Loop_Invariant (True);
            Image (Pos + I) := Byte_Of (Unsigned_64 (CRC), I);
         end loop;
      end if;
   end Encode;

   procedure Installation_Image (Image : out Image_T) is
      Empty : constant Kept_T := (others => <>);
   begin
      Encode (Empty, 0, Image);
   end Installation_Image;

   function Valid (Bytes : Byte_Array) return Boolean is
     (Bytes'Length = Image_Length
      and then (for all I in Magic'Range =>
                  Bytes (Bytes'First + I - 1) = Magic (I))
      and then Get_U16 (Bytes, Bytes'First + 4) = Image_Version
      and then Get_U16 (Bytes, Bytes'First + 10) = Image_Length
      and then Get_U32 (Bytes, Bytes'Last - 3)
                 = EVC_Config.CRC_32 (Bytes (Bytes'First .. Bytes'Last - 4)));

   function Counter_Of (Bytes : Byte_Array) return Unsigned_32 is
     (Get_U32 (Bytes, Bytes'First + 6));

   procedure Decode (Bytes : Byte_Array; K : in out Kept_T; OK : out Boolean)
   is
      Pos : Natural;
   begin
      OK := Valid (Bytes);
      if OK then
         Pos := Bytes'First + Header_Length;
         Get_Kept (Bytes, Pos, K, OK);
         --  every field read, none past the CRC
         OK := OK and then Pos = Bytes'Last - 3;
      end if;
   end Decode;

   function Choose (A, B : Byte_Array) return Copy_T is
     (if Valid (A) and then Valid (B) then
        (if Newer (Counter_Of (B), Counter_Of (A)) then Second else First)
      elsif Valid (A) then First
      elsif Valid (B) then Second
      else None);

   procedure Take (Image : out Image_T; Copy : out Copy_T)
     with Refined_Global => (Input  => Store,
                             In_Out => (Last_Counter, Next_Slot))
   is
   begin
      Last_Counter := Last_Counter + 1;
      Encode (Store, Last_Counter, Image);
      Copy := Next_Slot;
      Next_Slot := Other (Next_Slot);
   end Take;

   procedure Give (A, B : Byte_Array; Used : out Copy_T)
     with Refined_Global => (Output => Store,
                             In_Out => (Last_Counter, Next_Slot))
   is
      C  : constant Copy_T := Choose (A, B);
      OK : Boolean := False;
   begin
      Used := None;
      Store := (others => <>);
      case C is
         when None =>
            null;
         when First =>
            Last_Counter := Counter_Of (A);
            Decode (A, Store, OK);
            if OK then
               Used := First;
            elsif Valid (B) then
               Store := (others => <>);
               Decode (B, Store, OK);
               Used := (if OK then Second else None);
            end if;
         when Second =>
            Last_Counter := Counter_Of (B);
            Decode (B, Store, OK);
            if OK then
               Used := Second;
            elsif Valid (A) then
               Store := (others => <>);
               Decode (A, Store, OK);
               Used := (if OK then First else None);
            end if;
      end case;
      if not OK then
         Store := (others => <>);
      end if;
      --  the next image over the copy not used (the copy chosen and
      --  refused when none is used)
      case Used is
         when First | Second => Next_Slot := Other (Used);
         when None =>
            if C /= None then
               Next_Slot := C;
            end if;
      end case;
   end Give;

end EVC_Retained;
