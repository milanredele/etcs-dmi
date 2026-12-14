--  ETCS on-board (EVC)
--  The installation configuration of the on-board, implementation.

package body EVC_Config
  with SPARK_Mode => On,
       Refined_State => (State => (Cfg, Is_Loaded, Refused, Pending,
                                   Last, Gam, Sets_In))
is

   --  The configuration in use is always valid
   subtype Valid_Config_T is Config_T
     with Dynamic_Predicate => Valid (Valid_Config_T);

   Cfg       : Valid_Config_T := Default;
   Is_Loaded : Boolean := False;
   Refused   : Natural := 0;
   Pending   : Boolean := False;
   Last      : Status_T := Accepted;
   --  the gamma train of the image loaded (No_Gamma for a lambda train;
   --  its defaults are No_Gamma's: no initial value, so that it is not
   --  a second copy of No_Gamma in the flash)
   Gam       : Gamma_T;
   --  the Train Data sets of the image loaded (none before version 5)
   Sets_In   : Train_Set_Table_T := No_Train_Sets;

   function Current return Config_T is (Cfg)
     with Refined_Global => Cfg;
   function Current_Radio return Radio_Config_T is (Cfg.Radio)
     with Refined_Global => Cfg;
   function Current_Zones return Zone_Table_T is (Cfg.Zones)
     with Refined_Global => Cfg;
   function Service_Brake_Interface return Boolean is
     (Cfg.Supervision.Service_Brake_Command)
     with Refined_Global => Cfg;
   function Loop_To_Front (S : Sense_T) return Antenna_Offset_T is
     (if not Cfg.Loop_Own
      then (if S = Plus then Cfg.Antenna_To_Cab_A else Cfg.Antenna_To_Cab_B)
      elsif S = Plus then Cfg.Loop_To_Cab_A
      else Cfg.Loop_To_Cab_B)
     with Refined_Global => Cfg;
   function Loaded return Boolean is (Is_Loaded)
     with Refined_Global => Is_Loaded;
   function Rejections return Natural is (Refused)
     with Refined_Global => Refused;
   function Report_Pending return Boolean is (Pending)
     with Refined_Global => Pending;
   function Last_Status return Status_T is (Last)
     with Refined_Global => Last;
   function Train_Set_Count return Natural is (Sets_In.Count)
     with Refined_Global => Sets_In;
   function Train_Set (I : Positive) return Train_Set_T is (Sets_In.Sets (I))
     with Refined_Global => Sets_In;

   --  The image

   Magic : constant Byte_Array (1 .. 4) :=
     (16#45#, 16#56#, 16#43#, 16#46#);   -- "EVCF"

   --  The reflected polynomial 16#EDB8_8320# applied to each byte value
   --  over its eight bits, the remainder of the bitwise division
   --  (evc_test's Scenario_Config_CRC_Table checks CRC_32 against the
   --  bitwise loop on every one-byte buffer, which is every entry, and
   --  over random buffers)
   CRC_Table : constant array (Byte) of Unsigned_32 :=
     (16#0000_0000#, 16#7707_3096#, 16#EE0E_612C#, 16#9909_51BA#,
      16#076D_C419#, 16#706A_F48F#, 16#E963_A535#, 16#9E64_95A3#,
      16#0EDB_8832#, 16#79DC_B8A4#, 16#E0D5_E91E#, 16#97D2_D988#,
      16#09B6_4C2B#, 16#7EB1_7CBD#, 16#E7B8_2D07#, 16#90BF_1D91#,
      16#1DB7_1064#, 16#6AB0_20F2#, 16#F3B9_7148#, 16#84BE_41DE#,
      16#1ADA_D47D#, 16#6DDD_E4EB#, 16#F4D4_B551#, 16#83D3_85C7#,
      16#136C_9856#, 16#646B_A8C0#, 16#FD62_F97A#, 16#8A65_C9EC#,
      16#1401_5C4F#, 16#6306_6CD9#, 16#FA0F_3D63#, 16#8D08_0DF5#,
      16#3B6E_20C8#, 16#4C69_105E#, 16#D560_41E4#, 16#A267_7172#,
      16#3C03_E4D1#, 16#4B04_D447#, 16#D20D_85FD#, 16#A50A_B56B#,
      16#35B5_A8FA#, 16#42B2_986C#, 16#DBBB_C9D6#, 16#ACBC_F940#,
      16#32D8_6CE3#, 16#45DF_5C75#, 16#DCD6_0DCF#, 16#ABD1_3D59#,
      16#26D9_30AC#, 16#51DE_003A#, 16#C8D7_5180#, 16#BFD0_6116#,
      16#21B4_F4B5#, 16#56B3_C423#, 16#CFBA_9599#, 16#B8BD_A50F#,
      16#2802_B89E#, 16#5F05_8808#, 16#C60C_D9B2#, 16#B10B_E924#,
      16#2F6F_7C87#, 16#5868_4C11#, 16#C161_1DAB#, 16#B666_2D3D#,
      16#76DC_4190#, 16#01DB_7106#, 16#98D2_20BC#, 16#EFD5_102A#,
      16#71B1_8589#, 16#06B6_B51F#, 16#9FBF_E4A5#, 16#E8B8_D433#,
      16#7807_C9A2#, 16#0F00_F934#, 16#9609_A88E#, 16#E10E_9818#,
      16#7F6A_0DBB#, 16#086D_3D2D#, 16#9164_6C97#, 16#E663_5C01#,
      16#6B6B_51F4#, 16#1C6C_6162#, 16#8565_30D8#, 16#F262_004E#,
      16#6C06_95ED#, 16#1B01_A57B#, 16#8208_F4C1#, 16#F50F_C457#,
      16#65B0_D9C6#, 16#12B7_E950#, 16#8BBE_B8EA#, 16#FCB9_887C#,
      16#62DD_1DDF#, 16#15DA_2D49#, 16#8CD3_7CF3#, 16#FBD4_4C65#,
      16#4DB2_6158#, 16#3AB5_51CE#, 16#A3BC_0074#, 16#D4BB_30E2#,
      16#4ADF_A541#, 16#3DD8_95D7#, 16#A4D1_C46D#, 16#D3D6_F4FB#,
      16#4369_E96A#, 16#346E_D9FC#, 16#AD67_8846#, 16#DA60_B8D0#,
      16#4404_2D73#, 16#3303_1DE5#, 16#AA0A_4C5F#, 16#DD0D_7CC9#,
      16#5005_713C#, 16#2702_41AA#, 16#BE0B_1010#, 16#C90C_2086#,
      16#5768_B525#, 16#206F_85B3#, 16#B966_D409#, 16#CE61_E49F#,
      16#5EDE_F90E#, 16#29D9_C998#, 16#B0D0_9822#, 16#C7D7_A8B4#,
      16#59B3_3D17#, 16#2EB4_0D81#, 16#B7BD_5C3B#, 16#C0BA_6CAD#,
      16#EDB8_8320#, 16#9ABF_B3B6#, 16#03B6_E20C#, 16#74B1_D29A#,
      16#EAD5_4739#, 16#9DD2_77AF#, 16#04DB_2615#, 16#73DC_1683#,
      16#E363_0B12#, 16#9464_3B84#, 16#0D6D_6A3E#, 16#7A6A_5AA8#,
      16#E40E_CF0B#, 16#9309_FF9D#, 16#0A00_AE27#, 16#7D07_9EB1#,
      16#F00F_9344#, 16#8708_A3D2#, 16#1E01_F268#, 16#6906_C2FE#,
      16#F762_575D#, 16#8065_67CB#, 16#196C_3671#, 16#6E6B_06E7#,
      16#FED4_1B76#, 16#89D3_2BE0#, 16#10DA_7A5A#, 16#67DD_4ACC#,
      16#F9B9_DF6F#, 16#8EBE_EFF9#, 16#17B7_BE43#, 16#60B0_8ED5#,
      16#D6D6_A3E8#, 16#A1D1_937E#, 16#38D8_C2C4#, 16#4FDF_F252#,
      16#D1BB_67F1#, 16#A6BC_5767#, 16#3FB5_06DD#, 16#48B2_364B#,
      16#D80D_2BDA#, 16#AF0A_1B4C#, 16#3603_4AF6#, 16#4104_7A60#,
      16#DF60_EFC3#, 16#A867_DF55#, 16#316E_8EEF#, 16#4669_BE79#,
      16#CB61_B38C#, 16#BC66_831A#, 16#256F_D2A0#, 16#5268_E236#,
      16#CC0C_7795#, 16#BB0B_4703#, 16#2202_16B9#, 16#5505_262F#,
      16#C5BA_3BBE#, 16#B2BD_0B28#, 16#2BB4_5A92#, 16#5CB3_6A04#,
      16#C2D7_FFA7#, 16#B5D0_CF31#, 16#2CD9_9E8B#, 16#5BDE_AE1D#,
      16#9B64_C2B0#, 16#EC63_F226#, 16#756A_A39C#, 16#026D_930A#,
      16#9C09_06A9#, 16#EB0E_363F#, 16#7207_6785#, 16#0500_5713#,
      16#95BF_4A82#, 16#E2B8_7A14#, 16#7BB1_2BAE#, 16#0CB6_1B38#,
      16#92D2_8E9B#, 16#E5D5_BE0D#, 16#7CDC_EFB7#, 16#0BDB_DF21#,
      16#86D3_D2D4#, 16#F1D4_E242#, 16#68DD_B3F8#, 16#1FDA_836E#,
      16#81BE_16CD#, 16#F6B9_265B#, 16#6FB0_77E1#, 16#18B7_4777#,
      16#8808_5AE6#, 16#FF0F_6A70#, 16#6606_3BCA#, 16#1101_0B5C#,
      16#8F65_9EFF#, 16#F862_AE69#, 16#616B_FFD3#, 16#166C_CF45#,
      16#A00A_E278#, 16#D70D_D2EE#, 16#4E04_8354#, 16#3903_B3C2#,
      16#A767_2661#, 16#D060_16F7#, 16#4969_474D#, 16#3E6E_77DB#,
      16#AED1_6A4A#, 16#D9D6_5ADC#, 16#40DF_0B66#, 16#37D8_3BF0#,
      16#A9BC_AE53#, 16#DEBB_9EC5#, 16#47B2_CF7F#, 16#30B5_FFE9#,
      16#BDBD_F21C#, 16#CABA_C28A#, 16#53B3_9330#, 16#24B4_A3A6#,
      16#BAD0_3605#, 16#CDD7_0693#, 16#54DE_5729#, 16#23D9_67BF#,
      16#B366_7A2E#, 16#C461_4AB8#, 16#5D68_1B02#, 16#2A6F_2B94#,
      16#B40B_BE37#, 16#C30C_8EA1#, 16#5A05_DF1B#, 16#2D02_EF8D#);

   function CRC_32 (Data : Byte_Array) return Unsigned_32 is
      C : Unsigned_32 := 16#FFFF_FFFF#;
   begin
      for I in Data'Range loop
         pragma Loop_Invariant (True);
         C := Shift_Right (C, 8)
              xor CRC_Table (Byte (C and 16#FF#) xor Data (I));
      end loop;
      return C xor 16#FFFF_FFFF#;
   end CRC_32;

   --  The interface codes of the image
   function Interface_Code (I : Special_Brake_Interface_T) return Byte is
     (Byte (Special_Brake_Interface_T'Pos (I)));

   --  The decoder of the train of format version 2: Pos the offset of
   --  the next field, Last the offset of the CRC; S stays Accepted while
   --  every field read lies before the CRC and inside its range.
   subtype Field_Status_T is Status_T
     with Static_Predicate => Field_Status_T in Accepted | Bad_Length
                                                | Bad_Field;

   --  The field of Size bytes (1 or 2) at Pos, of range 0 .. Max, into V
   --  (0 once S is not Accepted)
   procedure Get (Bytes : Byte_Array;
                  Pos   : in out Natural;
                  Last  : Natural;
                  Size  : Positive;
                  Max   : Natural;
                  V     : out Natural;
                  S     : in out Field_Status_T)
     with Global => null,
          Pre  => Last <= Bytes'Length and then Pos <= Last
                  and then Size <= 2,
          Post => Pos in Pos'Old .. Last and then V <= Max
   is
   begin
      V := 0;
      if S /= Accepted then
         return;
      elsif Last - Pos < Size then
         S := Bad_Length;
         return;
      end if;
      V := (if Size = 1 then Natural (Bytes (Bytes'First + Pos))
            else Natural (Get_U16 (Bytes, Bytes'First + Pos)));
      Pos := Pos + Size;
      if V > Max then
         S := Bad_Field;
         V := 0;
      end if;
   end Get;

   --  A curve at Pos (a count byte, then the steps of speed and
   --  deceleration, the speeds strictly rising), of Min_Count to
   --  Max_Curve_Steps steps, into C
   --  @req 3.13.2.2.3.1.1, 3.13.2.2.3.1.2, 3.13.2.2.3.1.4
   procedure Get_Curve (Bytes     : Byte_Array;
                        Pos       : in out Natural;
                        Last      : Natural;
                        Min_Count : Natural;
                        C         : out Decel_Curve_T;
                        S         : in out Field_Status_T)
     with Global => null,
          Pre  => Last <= Bytes'Length and then Pos <= Last,
          Post => Pos in Pos'Old .. Last
   is
      Start        : constant Natural := Pos;
      N, Speed, De : Natural;
   begin
      C := No_Decel_Curve;
      Get (Bytes, Pos, Last, 1, Max_Curve_Steps, N, S);
      if S = Accepted and then N < Min_Count then
         S := Bad_Field;
      end if;
      for K in 1 .. N loop
         pragma Loop_Invariant (Pos in Start .. Last);
         Get (Bytes, Pos, Last, 2, Speed_Cms_T'Last, Speed, S);
         Get (Bytes, Pos, Last, 2, Decel_Mms2_T'Last, De, S);
         if S = Accepted and then K > 1
           and then Speed <= C.Steps (K - 1).Speed
         then
            S := Bad_Field;
         end if;
         C.Steps (K) := (Speed => Speed, Decel => De);
      end loop;
      C.Count := (if S = Accepted then N else 0);
   end Get_Curve;

   --  A set of correction factors: Kdry_rst by M_NVEBCL, then Kwet_rst,
   --  8 factors each, into Kdry and Kwet
   --  @req 3.13.2.2.9.1.1, 3.13.2.2.9.1.3, 3.13.2.2.9.1.5
   procedure Get_Factors (Bytes : Byte_Array;
                          Pos   : in out Natural;
                          Last  : Natural;
                          Kdry  : in out Kdry_T;
                          Kwet  : out Factor_Steps_T;
                          S     : in out Field_Status_T)
     with Global => null,
          Pre  => Last <= Bytes'Length and then Pos <= Last,
          Post => Pos in Pos'Old .. Last
   is
      Start : constant Natural := Pos;
      V     : Natural;
   begin
      for EBCL in 0 .. 9 loop
         pragma Loop_Invariant (Pos in Start .. Last);
         for K in 1 .. Max_Curve_Steps loop
            pragma Loop_Invariant (Pos in Start .. Last);
            Get (Bytes, Pos, Last, 2, Factor_Milli_T'Last, V, S);
            Kdry (EBCL) (K) := V;
         end loop;
      end loop;
      for K in 1 .. Max_Curve_Steps loop
         pragma Loop_Invariant (Pos in Start .. Last);
         Get (Bytes, Pos, Last, 2, Factor_Milli_T'Last, V, S);
         Kwet (K) := V;
      end loop;
   end Get_Factors;

   --  The two sets of three normal service models with their pivots, if
   --  given, into X
   --  @req 3.13.2.2.3.1.9, 3.13.2.2.3.1.10
   procedure Get_Normal_Service (Bytes : Byte_Array;
                                 Pos   : in out Natural;
                                 Last  : Natural;
                                 X     : in out Train_Data_Extra_T;
                                 S     : in out Field_Status_T)
     with Global => null,
          Pre  => Last <= Bytes'Length and then Pos <= Last,
          Post => Pos in Pos'Old .. Last
   is
      Start    : constant Natural := Pos;
      Given, V : Natural;
   begin
      Get (Bytes, Pos, Last, 1, 1, Given, S);
      if Given = 1 then
         Get (Bytes, Pos, Last, 2, Decel_Mms2_T'Last, V, S);
         X.A_SB01 := V;
         Get (Bytes, Pos, Last, 2, Decel_Mms2_T'Last, V, S);
         X.A_SB12 := V;
         for N in 0 .. 2 loop
            pragma Loop_Invariant (Pos in Start .. Last);
            Get_Curve (Bytes, Pos, Last, 0, X.Normal_Service_G (N), S);
         end loop;
         for N in 0 .. 2 loop
            pragma Loop_Invariant (Pos in Start .. Last);
            Get_Curve (Bytes, Pos, Last, 0, X.Normal_Service_P (N), S);
         end loop;
      end if;
   end Get_Normal_Service;

   --  The models and brake times by combination of the special brakes in
   --  use, if given, into X; with Sets (an image of version 7), a set of
   --  correction factors for each of their models after them
   --  @req 3.13.2.2.3.1.7, 3.13.2.2.3.2.8, 3.13.2.2.9.1.2
   procedure Get_Combinations (Bytes : Byte_Array;
                               Pos   : in out Natural;
                               Last  : Natural;
                               Sets  : Boolean;
                               X     : in out Train_Data_Extra_T;
                               S     : in out Field_Status_T)
     with Global => null,
          Pre  => Last <= Bytes'Length and then Pos <= Last,
          Post => Pos in Pos'Old .. Last
   is
      Start  : constant Natural := Pos;
      By     : Natural;
      R, B   : Natural;
   begin
      Get (Bytes, Pos, Last, 1, 1, By, S);
      X.By_Combination := By = 1;
      if By /= 1 then
         return;
      end if;
      for C in Brake_Combination_T loop
         pragma Loop_Invariant (Pos in Start .. Last);
         Get_Curve (Bytes, Pos, Last, 1, X.A_Emergency_Combination (C), S);
      end loop;
      for C in Brake_Combination_T loop
         pragma Loop_Invariant (Pos in Start .. Last);
         Get_Curve (Bytes, Pos, Last, 1, X.A_Service_Combination (C), S);
      end loop;
      for C in Combination_T loop
         pragma Loop_Invariant (Pos in Start .. Last);
         Get (Bytes, Pos, Last, 2, 60_000, R, S);
         Get (Bytes, Pos, Last, 2, 60_000, B, S);
         X.T_Emergency_Combination (C) := (React => R, Build_Up => B);
      end loop;
      for C in Combination_T loop
         pragma Loop_Invariant (Pos in Start .. Last);
         Get (Bytes, Pos, Last, 2, 60_000, R, S);
         Get (Bytes, Pos, Last, 2, 60_000, B, S);
         X.T_Service_Combination (C) := (React => R, Build_Up => B);
      end loop;
      if Sets then
         for C in Brake_Combination_T loop
            pragma Loop_Invariant (Pos in Start .. Last);
            Get_Factors (Bytes, Pos, Last, X.Rst_Combination (C).Kdry,
                         X.Rst_Combination (C).Kwet, S);
         end loop;
         X.Rst_By_Combination := True;
      end if;
   end Get_Combinations;

   --  3.13.2.2.9.2.1, 3.13.2.2.9.2.2: a correction factor for gradient on
   --  the normal service deceleration, Kn+ or Kn-, at Pos: a curve of
   --  Get_Curve (up to Max_Curve_Steps steps) in the range from 0 to
   --  10 m/s2; decision: "it shall be possible to define up to five
   --  steps" is a capability (8 >= 5), read as 3.13.2.2.3.1.2 is for the
   --  deceleration models, so a sixth to eighth step is taken
   Max_Kn_Mms2 : constant := 10_000;
   procedure Get_Kn (Bytes : Byte_Array;
                     Pos   : in out Natural;
                     Last  : Natural;
                     C     : out Decel_Curve_T;
                     S     : in out Field_Status_T)
     with Global => null,
          Pre  => Last <= Bytes'Length and then Pos <= Last,
          Post => Pos in Pos'Old .. Last
   is
   begin
      Get_Curve (Bytes, Pos, Last, 0, C, S);
      if S = Accepted
        and then (for some K in 1 .. C.Count =>
                    C.Steps (K).Decel > Max_Kn_Mms2)
      then
         S := Bad_Field;
         C := No_Decel_Curve;
      end if;
   end Get_Kn;

   --  The gamma train of an image of format version 2 whose CRC is at
   --  Last into G, and the status of its fields; Sets: an image of
   --  version 7 (the sets of correction factors by combination); Kn+
   --  and Kn- by Get_Kn, as a lambda train's
   --  @req 3.13.2.2.3.2.2, 3.13.2.2.3.2.5, 3.13.2.2.9.2.1
   --  @req 3.13.2.2.9.2.2
   --  @req 3.13.2.2.10.1, 3.18.3.2 c), 3.18.3.2 c) 4th bullet
   --  @req 3.18.3.2 c) 5th bullet
   procedure Get_Gamma (Bytes : Byte_Array;
                        Last  : Natural;
                        Sets  : Boolean;
                        G     : out Gamma_T;
                        S     : out Field_Status_T)
     with Global => null,
          Pre  => Last <= Bytes'Length and then Last >= 34
   is
      Pos : Natural := 34;
      V   : Natural;
   begin
      G := No_Gamma;
      S := Accepted;
      Get (Bytes, Pos, Last, 2, 60_000, V, S);
      G.Extra.T_Brake_Emergency_React := V;
      Get (Bytes, Pos, Last, 2, 60_000, V, S);
      G.T_Brake_Emergency := V;
      Get (Bytes, Pos, Last, 2, 60_000, V, S);
      G.Extra.T_Brake_Service_React := V;
      Get (Bytes, Pos, Last, 2, 60_000, V, S);
      G.T_Brake_Service := V;
      Get_Curve (Bytes, Pos, Last, 1, G.A_Brake_Emergency, S);
      Get_Curve (Bytes, Pos, Last, 1, G.A_Brake_Service, S);
      Get_Curve (Bytes, Pos, Last, 0, G.A_Brake_Normal, S);
      Get_Factors (Bytes, Pos, Last, G.Extra.Kdry_Rst, G.Extra.Kwet_Rst, S);
      Get_Kn (Bytes, Pos, Last, G.Extra.Kn_Plus, S);
      Get_Kn (Bytes, Pos, Last, G.Extra.Kn_Minus, S);
      Get (Bytes, Pos, Last, 1, 100, V, S);
      G.Extra.M_Rotating_Nom := V;
      Get_Normal_Service (Bytes, Pos, Last, G.Extra, S);
      Get_Combinations (Bytes, Pos, Last, Sets, G.Extra, S);
      if S = Accepted and then Pos /= Last then
         S := Bad_Length;
      end if;
   end Get_Gamma;

   --  The status of the gamma train of an image of format version 2
   --  whose CRC is at Last (Sets as Get_Gamma)
   function Gamma_Status (Bytes : Byte_Array; Last : Natural;
                          Sets  : Boolean)
     return Field_Status_T
     with Pre => Last <= Bytes'Length and then Last >= 34
   is
      G : Gamma_T;
      S : Field_Status_T;
   begin
      Get_Gamma (Bytes, Last, Sets, G, S);
      --  (Get_Gamma refuses an emergency model without a step already)
      return (if S = Accepted and then G.A_Brake_Emergency.Count = 0
              then Bad_Field else S);
   end Gamma_Status;

   --  The train of the conversion model of an image of format version 8
   --  whose CRC is at Last: Kn+, Kn- and the normal service sets into X
   --  (its other fields kept), and the status of its fields; Kn+ and Kn-
   --  by Get_Kn
   --  @req 3.13.2.2.3.1.9 a), 3.13.2.2.3.1.9 b), 3.13.2.2.9.2.1
   --  @req 3.13.2.2.9.2.2
   procedure Get_Lambda (Bytes : Byte_Array;
                         Last  : Natural;
                         X     : in out Train_Data_Extra_T;
                         S     : out Field_Status_T)
     with Global => null,
          Pre  => Last <= Bytes'Length and then Last >= 34
   is
      Pos : Natural := 34;
   begin
      S := Accepted;
      Get_Kn (Bytes, Pos, Last, X.Kn_Plus, S);
      Get_Kn (Bytes, Pos, Last, X.Kn_Minus, S);
      Get_Normal_Service (Bytes, Pos, Last, X, S);
      if S = Accepted and then Pos /= Last then
         S := Bad_Length;
      end if;
   end Get_Lambda;

   --  The status of the train of the conversion model of an image of
   --  format version 8 whose CRC is at Last
   function Lambda_Status (Bytes : Byte_Array; Last : Natural)
     return Field_Status_T
     with Pre => Last <= Bytes'Length and then Last >= 34
   is
      X : Train_Data_Extra_T;
      S : Field_Status_T;
   begin
      pragma Warnings
        (GNATprove, Off, """X"" is set by ""Get_Lambda"" but not used*",
         Reason => "the fields are checked here, Load_Gamma takes them");
      Get_Lambda (Bytes, Last, X, S);
      pragma Warnings
        (GNATprove, On, """X"" is set by ""Get_Lambda"" but not used*");
      return S;
   end Lambda_Status;

   --  The length L is that of an image of the format Version; every
   --  format's image holds the version 1 fields (the postcondition, on
   --  which the reads of Decoded rest without unfolding the formats)
   --  (by tables of the bounds, not a chain of cases: the reads of
   --  Decoded after the check prove without splitting on the versions)
   type Bounds_T is array (1 .. Format_Version) of Natural;
   Min_Length : constant Bounds_T :=
     (Image_Length, Min_Image_V2_Length, Min_Image_V3_Length,
      Min_Image_V4_Length, Min_Image_V5_Length, Min_Image_V6_Length,
      Min_Image_V7_Length, Min_Image_V8_Length);
   Max_Length : constant Bounds_T :=
     (Image_Length, Max_Image_V2_Length, Max_Image_V3_Length,
      Max_Image_V4_Length, Max_Image_V5_Length, Max_Image_V6_Length,
      Max_Image_Length, Max_Image_Length);
   function Length_OK (Version, L : Natural) return Boolean is
     (Version in Bounds_T'Range
      and then L in Min_Length (Version) .. Max_Length (Version))
     with Post => (if Length_OK'Result then L >= Image_Length);

   --  The Train Data sets of an image of format version 5 at Offset (see
   --  the layout in the spec); the entries after the count are not read
   --  @req 3.18.3.2
   procedure Get_Sets (Bytes  : Byte_Array;
                       Offset : Natural;
                       T      : out Train_Set_Table_T;
                       S      : out Field_Status_T)
     with Global => null,
          Pre  => Bytes'Length >= Sets_Image_Length
                  and then Offset <= Bytes'Length - Sets_Image_Length,
          Post => (if S = Accepted then Sets_Valid (T))
   is
      N : constant Byte := Bytes (Bytes'First + Offset);
   begin
      T := No_Train_Sets;
      S := Accepted;
      if N > Train_Sets_Max then
         S := Bad_Field;
         return;
      end if;
      for I in 1 .. Natural (N) loop
         pragma Loop_Invariant (T.Count = I - 1 and then Sets_Valid (T));
         declare
            P     : constant Positive :=
              Bytes'First + Offset + 1 + Set_Image_Length * (I - 1);
            Num   : constant Byte := Bytes (P);
            Name  : constant Byte_Array (1 .. Train_Type_Name_Max) :=
              Bytes (P + 2 .. P + 17);
            Len   : constant Byte := Bytes (P + 18);
            Train : constant Unsigned_16 := Get_U16 (Bytes, P + 19);
            Speed : constant Unsigned_16 := Get_U16 (Bytes, P + 22);
            Set   : Train_Set_T;
         begin
            if (Num > Configuration_Max and then Num /= 255)
              or else Bytes (P + 1) > 1
              or else (for some C of Name => C not in 32 .. 126)
              or else Len not in 1 .. Train_Type_Name_Max
              or else Train not in 1 .. 4_095
              or else Bytes (P + 21) not in 10 .. 250
              or else Speed not in 5 .. 600
              or else Bytes (P + 24) > 10 or else Bytes (P + 25) > 7
              or else Bytes (P + 26) > 12 or else Bytes (P + 27) > 1
              or else Bytes (P + 28) > 4
              or else (Num /= 255
                       and then (for some J in 1 .. T.Count =>
                                   T.Sets (J).Configuration = Natural (Num)))
            then
               T := No_Train_Sets;
               S := Bad_Field;
               return;
            end if;
            Set.Configuration :=
              (if Num = 255 then No_Configuration else Natural (Num));
            Set.Driver_Key := Bytes (P + 1) = 1;
            for K in Name'Range loop
               pragma Loop_Invariant (True);
               Set.Data.Name (K) := Character'Val (Name (K));
            end loop;
            Set.Data.Name_Length := Natural (Len);
            Set.Data.Length_M := Natural (Train);
            Set.Data.Brake_Percentage := Natural (Bytes (P + 21));
            Set.Data.Max_Speed_Kmh := Natural (Speed);
            Set.Data.Cant_Deficiency := NC_CDTRAIN_T (Bytes (P + 24));
            Set.Data.Other := NC_TRAIN_T (Bytes (P + 25));
            Set.Data.Axle_Load := M_AXLELOADCAT_T (Bytes (P + 26));
            Set.Data.Airtight := M_AIRTIGHT_T (Bytes (P + 27));
            Set.Data.Loading_Gauge := M_LOADINGGAUGE_T (Bytes (P + 28));
            T.Sets (I) := Set;
            T.Count := I;
         end;
      end loop;
   end Get_Sets;

   --  Bytes hold the L bytes of an image whose length L is that of the
   --  format Version, so the version 1 fields (the postcondition, the
   --  fact the reads of Decoded rest on, stated on Bytes)
   function Fits (Bytes : Byte_Array; Version, L : Natural) return Boolean
   is (Length_OK (Version, L) and then Bytes'Length >= L)
     with Post => (if Fits'Result then Bytes'Length >= Image_Length);

   --  The zones of an image of format version 3 at Offset: the count,
   --  then Zone_Max entries of a u16 first NID_C, a u16 last NID_C, a
   --  u16 standard offset + 720 minutes and a u8 summer-time rule (0
   --  none, 1 EU); the entries after the count are not read
   procedure Get_Zones (Bytes  : Byte_Array;
                        Offset : Natural;
                        Z      : out Zone_Table_T;
                        S      : out Field_Status_T)
     with Global => null,
          Pre  => Bytes'Length >= Zone_Image_Length
                  and then Offset <= Bytes'Length - Zone_Image_Length,
          Post => (if S = Accepted
                   then (for all I in 1 .. Z.Count =>
                           Z.Zones (I).First <= Z.Zones (I).Last))
   is
      N : constant Byte := Bytes (Bytes'First + Offset);
   begin
      Z := No_Zones;
      S := Accepted;
      if N > Zone_Max then
         S := Bad_Field;
         return;
      end if;
      for I in 1 .. Natural (N) loop
         declare
            P    : constant Positive := Bytes'First + Offset + 1 + 7 * (I - 1);
            Lo   : constant Unsigned_16 := Get_U16 (Bytes, P);
            Hi   : constant Unsigned_16 := Get_U16 (Bytes, P + 2);
            Off  : constant Unsigned_16 := Get_U16 (Bytes, P + 4);
            Rule : constant Byte := Bytes (P + 6);
         begin
            if Hi > 1_023 or else Lo > Hi or else Off > 1_560
              or else Rule > 1
            then
               Z := No_Zones;
               S := Bad_Field;
               return;
            end if;
            Z.Zones (I) :=
              (First      => NID_C_T (Lo),
               Last       => NID_C_T (Hi),
               Offset_Min => Integer (Off) - 720,
               Summer     => (if Rule = 1 then EU_Summer else No_Summer));
            Z.Count := I;
         end;
         pragma Loop_Invariant
           (Z.Count = I
            and then (for all J in 1 .. I =>
                        Z.Zones (J).First <= Z.Zones (J).Last));
      end loop;
   end Get_Zones;

   --  The train of an image of format version 2 of length L into T: the
   --  model, the special brakes, the gamma train (its status) or the CRC
   --  (Sets as Get_Gamma), or with Lambda_Data (an image of version 8)
   --  the data of a train of the conversion model (their status)
   procedure Get_Train (Bytes       : Byte_Array;
                        L           : Natural;
                        Sets        : Boolean;
                        Lambda_Data : Boolean;
                        T           : in out Fixed_Train_T;
                        S           : out Field_Status_T)
     with Global => null,
          Pre  => L in Min_Image_V2_Length .. Bytes'Length
   is
      Model    : constant Byte := Bytes (Bytes'First + 32);
      Brakes   : constant Byte := Bytes (Bytes'First + 33);
   begin
      if Model > 1 or else Brakes > 15 then
         S := Bad_Field;
         return;
      end if;
      T.Model := (if Model = 1 then Gamma else Lambda);
      T.Has_Regenerative := (Brakes and 1) /= 0;
      T.Has_Eddy_Current := (Brakes and 2) /= 0;
      T.Has_Magnetic_Shoe := (Brakes and 4) /= 0;
      T.Has_Electro_Pneumatic := (Brakes and 8) /= 0;
      S := (if T.Model = Gamma then Gamma_Status (Bytes, L - 4, Sets)
            elsif Lambda_Data then Lambda_Status (Bytes, L - 4)
            elsif L /= Min_Image_V2_Length then Bad_Length
            else Accepted);
   end Get_Train;

   --  The bytes of an image of format version Version between its
   --  train (the gamma train included) and the CRC: the zones of
   --  versions 3 on, the traction cut-off time of versions 4 on, the
   --  Train Data sets of versions 5 on and the loop antenna of versions
   --  6 on
   function Tail_Length (Version : Natural) return Natural is
     ((if Version >= 3 then Zone_Image_Length else 0)
      + (if Version >= 4 then Traction_Image_Length else 0)
      + (if Version >= 5 then Sets_Image_Length else 0)
      + (if Version >= 6 then Loop_Image_Length else 0));

   --  The train of an image of format version 2 to 8 of length L, the
   --  zones of versions 3 on after the train, the traction cut-off
   --  time of versions 4 on after the zones, and the Train Data sets
   --  of versions 5 on after it (checked here, taken by Load), before
   --  the CRC or the loop antenna of versions 6 on (Get_Loop)
   --  @req 3.18.3.2 c) 1st bullet
   procedure Get_Tail (Bytes   : Byte_Array;
                       Version : Natural;
                       L       : Natural;
                       T       : in out Fixed_Train_T;
                       Z       : out Zone_Table_T;
                       S       : out Field_Status_T)
     with Global => null,
          Pre  => Version in 2 .. 8 and then L <= Bytes'Length
                  and then Length_OK (Version, L),
          Post => (if S = Accepted
                   then (for all I in 1 .. Z.Count =>
                           Z.Zones (I).First <= Z.Zones (I).Last))
   is
      --  the bytes between the traction cut-off time and the CRC
      Sets  : constant Natural :=
        (if Version >= 5 then Sets_Image_Length else 0)
        + (if Version >= 6 then Loop_Image_Length else 0);
      V     : Unsigned_16;
      Table : Train_Set_Table_T;
   begin
      Z := No_Zones;
      if Version = 2 then
         Get_Train (Bytes, L, False, False, T, S);
         return;
      end if;
      Get_Train (Bytes, L - Tail_Length (Version), Version >= 7,
                 Version = 8, T, S);
      if S = Accepted then
         Get_Zones (Bytes, L - 4 - Tail_Length (Version), Z, S);
      end if;
      if S = Accepted and then Version >= 4 then
         V := Get_U16 (Bytes, Bytes'First + (L - 6 - Sets));
         if V > Max_Traction_Cut_Off_Ms then
            Z := No_Zones;
            S := Bad_Field;
         else
            T.T_Traction_Cut_Off := Time_Ms_T (V);
         end if;
      end if;
      if S = Accepted and then Version >= 5 then
         pragma Warnings
           (GNATprove, Off, """Table"" is set by ""Get_Sets"" but not used*",
            Reason => "the sets are checked here, Load_Sets takes them");
         Get_Sets (Bytes, L - 4 - Sets, Table, S);
         pragma Warnings
           (GNATprove, On, """Table"" is set by ""Get_Sets"" but not used*");
         if S /= Accepted then
            Z := No_Zones;
         end if;
      end if;
   end Get_Tail;

   --  The header of an image: the magic, the format version and the
   --  length L (8 bytes), and the CRC of the bytes before it at L - 4;
   --  Accepted when all hold, so that the L bytes of a format's length
   --  are there (the postcondition: all that a reader after it needs)
   procedure Get_Header (Bytes   : Byte_Array;
                         Version : out Natural;
                         L       : out Natural;
                         S       : out Status_T)
     with Global => null,
          Post => S in Accepted .. Bad_CRC
                  and then (if S = Accepted
                            then Version in 1 .. Format_Version
                                 and then Length_OK (Version, L)
                                 and then L <= Bytes'Length
                                 and then Bytes'Length >= Image_Length)
   is
   begin
      Version := 0;
      L := 0;
      S := Truncated;
      if Bytes'Length < 8 then
         return;
      end if;
      if Bytes (Bytes'First .. Bytes'First + 3) /= Magic then
         S := Bad_Magic;
         return;
      end if;
      Version := Natural (Get_U16 (Bytes, Bytes'First + 4));
      L := Natural (Get_U16 (Bytes, Bytes'First + 6));
      if Version not in 1 .. Format_Version then
         S := Bad_Version;
      elsif not Length_OK (Version, L) then
         S := Bad_Length;
      elsif Fits (Bytes, Version, L) then
         S := (if CRC_32 (Bytes (Bytes'First .. Bytes'First + (L - 5)))
                    = Get_U32 (Bytes, Bytes'First + (L - 4))
               then Accepted else Bad_CRC);
      end if;
   end Get_Header;

   --  The version 1 fields of an image (offsets 8 to 31) into C: the
   --  supervision options and the antenna offsets; Bad_Field, C
   --  unchanged, when one is out of its range
   procedure Get_Fixed (Bytes : Byte_Array;
                        C     : in out Config_T;
                        S     : out Field_Status_T)
     with Pre => Bytes'Length >= Image_Length
   is

      --  the byte at Offset of the image
      function At_Offset (Offset : Natural) return Byte is
        (Bytes (Bytes'First + Offset))
        with Pre => Bytes'Length >= Image_Length
                    and then Offset < Image_Length;

      function U16 (Offset : Natural) return Unsigned_16 is
        (Get_U16 (Bytes, Bytes'First + Offset))
        with Pre => Bytes'Length >= Image_Length
                    and then Offset < Image_Length - 1;

      function U32 (Offset : Natural) return Unsigned_32 is
        (Get_U32 (Bytes, Bytes'First + Offset))
        with Pre => Bytes'Length >= Image_Length
                    and then Offset < Image_Length - 3;

      --  a flag: 0 or 1
      function Flag_OK (Offset : Natural) return Boolean is
        (At_Offset (Offset) <= 1)
        with Pre => Bytes'Length >= Image_Length
                    and then Offset < Image_Length;

      function Flag (Offset : Natural) return Boolean is
        (At_Offset (Offset) = 1)
        with Pre => Bytes'Length >= Image_Length
                    and then Offset < Image_Length;

      function Interface_Of (Offset : Natural)
        return Special_Brake_Interface_T
      is (Special_Brake_Interface_T'Val (At_Offset (Offset)))
        with Pre => Bytes'Length >= Image_Length
                    and then Offset < Image_Length
                    and then At_Offset (Offset) <= 3;
   begin
      if not (Flag_OK (8) and then Flag_OK (9) and then Flag_OK (10)
              and then Flag_OK (11) and then Flag_OK (18)
              and then Flag_OK (19)
              and then U16 (12) in 1_000 .. 5_000
              and then At_Offset (14) <= 3 and then At_Offset (15) <= 3
              and then At_Offset (16) <= 3 and then At_Offset (17) <= 3
              and then U32 (20) <= Unsigned_32 (Antenna_Offset_T'Last)
              and then U32 (24) <= Unsigned_32 (Antenna_Offset_T'Last))
      then
         S := Bad_Field;
         return;
      end if;
      C.Supervision :=
        (Service_Brake_Command       => Flag (8),
         Service_Brake_Feedback      => Flag (9),
         Feedback_From_Cylinder      => Flag (10),
         Traction_Cut_Off            => Flag (11),
         K1_Milli                    => Positive (U16 (12)),
         Special_Brakes              =>
           (Regenerative      => Interface_Of (14),
            Eddy_Current      => Interface_Of (15),
            Magnetic_Shoe     => Interface_Of (16),
            Electro_Pneumatic => Interface_Of (17)),
         Additional_Brake_Allowed    => Flag (18),
         Regenerative_Needs_Catenary => Flag (19));
      C.Antenna_To_Cab_A := Antenna_Offset_T (U32 (20));
      C.Antenna_To_Cab_B := Antenna_Offset_T (U32 (24));
      S := Accepted;
   end Get_Fixed;

   --  The Euroloop antenna of an image of format version 6 or 7 of
   --  length L
   --  (from cab A at L - 12, from cab B at L - 8) into C with Loop_Own;
   --  Bad_Field, C unchanged, when one is out of Antenna_Offset_T
   --  @req 3.4.5.1.6
   procedure Get_Loop (Bytes : Byte_Array;
                       L     : Natural;
                       C     : in out Config_T;
                       S     : out Field_Status_T)
     with Global => null,
          Pre  => (Length_OK (6, L) or else Length_OK (7, L)
                   or else Length_OK (8, L))
                  and then L <= Bytes'Length
   is
      A : constant Unsigned_32 := Get_U32 (Bytes, Bytes'First + (L - 12));
      B : constant Unsigned_32 := Get_U32 (Bytes, Bytes'First + (L - 8));
   begin
      if A > Unsigned_32 (Antenna_Offset_T'Last)
        or else B > Unsigned_32 (Antenna_Offset_T'Last)
      then
         S := Bad_Field;
         return;
      end if;
      S := Accepted;
      C.Loop_Own := True;
      C.Loop_To_Cab_A := Antenna_Offset_T (A);
      C.Loop_To_Cab_B := Antenna_Offset_T (B);
   end Get_Loop;

   --  The header, the version 1 fields, the parts of the later formats,
   --  each by its reader; then Table 3 over the whole
   function Decoded (Bytes : Byte_Array) return Decoded_T is
      R : Decoded_T := (Status => Truncated, Config => Default);
      C : Config_T;
      --  the format version and the length of the header
      Version, L : Natural;
   begin
      Get_Header (Bytes, Version, L, R.Status);
      if R.Status = Accepted then
         Get_Fixed (Bytes, C, R.Status);
      end if;
      if R.Status = Accepted and then Version >= 2 then
         Get_Tail (Bytes, Version, L, C.Train, C.Zones, R.Status);
      end if;
      if R.Status = Accepted and then Version >= 6 then
         Get_Loop (Bytes, L, C, R.Status);
      end if;
      if R.Status /= Accepted then
         return R;
      end if;

      --  3.13.2.2.6.1 Table 3
      if not Valid (C) then
         R.Status := Table_3_Violated;
         return R;
      end if;
      return (Status => Accepted, Config => C);
   end Decoded;

   procedure Decode (Bytes  : Byte_Array;
                     Config : out Config_T;
                     OK     : out Boolean)
   is
      R : constant Decoded_T := Decoded (Bytes);
   begin
      Config := R.Config;
      OK := R.Status = Accepted;
   end Decode;

   function Encode (C : Config_T) return Image_T is
      Image : Image_T := (others => 0);

      procedure Put_U16 (Offset : Natural; V : Unsigned_16)
        with Pre => Offset < Image_Length - 1
      is
      begin
         Image (Offset + 1) := Byte_Of (Unsigned_64 (V), 0);
         Image (Offset + 2) := Byte_Of (Unsigned_64 (V), 1);
      end Put_U16;

      procedure Put_U32 (Offset : Natural; V : Unsigned_32)
        with Pre => Offset < Image_Length - 3
      is
      begin
         for N in 0 .. 3 loop
            --  not unrolled by the proof, nothing needed after the loop
            pragma Loop_Invariant (True);
            Image (Offset + 1 + N) := Byte_Of (Unsigned_64 (V), N);
         end loop;
      end Put_U32;

      function Flag (B : Boolean) return Byte is (if B then 1 else 0);

      S : Onboard_Config_T renames C.Supervision;
   begin
      Image (1 .. 4) := Magic;
      --  the format version 1
      Put_U16 (4, 1);
      Put_U16 (6, Image_Length);
      Image (9) := Flag (S.Service_Brake_Command);
      Image (10) := Flag (S.Service_Brake_Feedback);
      Image (11) := Flag (S.Feedback_From_Cylinder);
      Image (12) := Flag (S.Traction_Cut_Off);
      Put_U16 (12, Unsigned_16 (S.K1_Milli));
      Image (15) := Interface_Code (S.Special_Brakes (Regenerative));
      Image (16) := Interface_Code (S.Special_Brakes (Eddy_Current));
      Image (17) := Interface_Code (S.Special_Brakes (Magnetic_Shoe));
      Image (18) := Interface_Code (S.Special_Brakes (Electro_Pneumatic));
      Image (19) := Flag (S.Additional_Brake_Allowed);
      Image (20) := Flag (S.Regenerative_Needs_Catenary);
      Put_U32 (20, Unsigned_32 (C.Antenna_To_Cab_A));
      Put_U32 (24, Unsigned_32 (C.Antenna_To_Cab_B));
      Put_U32 (28, 0);   -- reserved
      Put_U32 (CRC_Offset, CRC_32 (Image (1 .. CRC_Offset)));
      return Image;
   end Encode;

   --  The encoder of the train of format version 2: Pos the offset of the
   --  next field; a field that would reach the CRC's 4 bytes at the end
   --  of the longest image is left out (never with the counts of the
   --  types: the longest image is their sum)

   --  V (clamped to Size bytes) at Pos
   procedure Put (Image : in out Max_Image_T;
                  Pos   : in out Natural;
                  Size  : Positive;
                  V     : Natural)
     with Global => null,
          Pre  => Size <= 2 and then Pos <= Max_Image_V2_Length - 4,
          Post => Pos in Pos'Old .. Max_Image_V2_Length - 4
   is
      W : constant Unsigned_64 :=
        Unsigned_64 (Natural'Min (V, (if Size = 1 then 255 else 65_535)));
   begin
      if Pos + Size > Max_Image_V2_Length - 4 then
         return;
      end if;
      Image (Pos + 1) := Byte_Of (W, 0);
      if Size = 2 then
         Image (Pos + 2) := Byte_Of (W, 1);
      end if;
      Pos := Pos + Size;
   end Put;

   --  The curve C at Pos
   procedure Put_Curve (Image : in out Max_Image_T;
                        Pos   : in out Natural;
                        C     : Decel_Curve_T)
     with Global => null,
          Pre  => Pos <= Max_Image_V2_Length - 4,
          Post => Pos in Pos'Old .. Max_Image_V2_Length - 4
   is
      Start : constant Natural := Pos;
   begin
      Put (Image, Pos, 1, C.Count);
      for K in 1 .. C.Count loop
         pragma Loop_Invariant (Pos in Start .. Max_Image_V2_Length - 4);
         Put (Image, Pos, 2, C.Steps (K).Speed);
         Put (Image, Pos, 2, C.Steps (K).Decel);
      end loop;
   end Put_Curve;

   --  The models and brake times by combination of X at Pos
   procedure Put_Combinations (Image : in out Max_Image_T;
                               Pos   : in out Natural;
                               X     : Train_Data_Extra_T)
     with Global => null,
          Pre  => Pos <= Max_Image_V2_Length - 4,
          Post => Pos in Pos'Old .. Max_Image_V2_Length - 4
   is
      Start : constant Natural := Pos;
   begin
      for C in Brake_Combination_T loop
         pragma Loop_Invariant (Pos in Start .. Max_Image_V2_Length - 4);
         Put_Curve (Image, Pos, X.A_Emergency_Combination (C));
      end loop;
      for C in Brake_Combination_T loop
         pragma Loop_Invariant (Pos in Start .. Max_Image_V2_Length - 4);
         Put_Curve (Image, Pos, X.A_Service_Combination (C));
      end loop;
      for C in Combination_T loop
         pragma Loop_Invariant (Pos in Start .. Max_Image_V2_Length - 4);
         Put (Image, Pos, 2, X.T_Emergency_Combination (C).React);
         Put (Image, Pos, 2, X.T_Emergency_Combination (C).Build_Up);
      end loop;
      for C in Combination_T loop
         pragma Loop_Invariant (Pos in Start .. Max_Image_V2_Length - 4);
         Put (Image, Pos, 2, X.T_Service_Combination (C).React);
         Put (Image, Pos, 2, X.T_Service_Combination (C).Build_Up);
      end loop;
   end Put_Combinations;

   --  The normal service sets of X at Pos, given when one of their
   --  curves has a step
   procedure Put_Normal_Service (Image : in out Max_Image_T;
                                 Pos   : in out Natural;
                                 X     : Train_Data_Extra_T)
     with Global => null,
          Pre  => Pos <= Max_Image_V2_Length - 4,
          Post => Pos in Pos'Old .. Max_Image_V2_Length - 4
   is
      Start : constant Natural := Pos;
      Sets  : constant Boolean :=
        (for some N in 0 .. 2 =>
           X.Normal_Service_G (N).Count > 0
           or else X.Normal_Service_P (N).Count > 0);
   begin
      Put (Image, Pos, 1, (if Sets then 1 else 0));
      if Sets then
         Put (Image, Pos, 2, X.A_SB01);
         Put (Image, Pos, 2, X.A_SB12);
         for N in 0 .. 2 loop
            pragma Loop_Invariant (Pos in Start .. Max_Image_V2_Length - 4);
            Put_Curve (Image, Pos, X.Normal_Service_G (N));
         end loop;
         for N in 0 .. 2 loop
            pragma Loop_Invariant (Pos in Start .. Max_Image_V2_Length - 4);
            Put_Curve (Image, Pos, X.Normal_Service_P (N));
         end loop;
      end if;
   end Put_Normal_Service;

   --  The rest of the gamma train G after its models at Pos: the
   --  factors, Kn, the rotating mass, the normal service sets (given
   --  when one of their curves has a step), the combinations
   procedure Put_Extra (Image : in out Max_Image_T;
                        Pos   : in out Natural;
                        X     : Train_Data_Extra_T)
     with Global => null,
          Pre  => Pos <= Max_Image_V2_Length - 4,
          Post => Pos in Pos'Old .. Max_Image_V2_Length - 4
   is
      Start : constant Natural := Pos;
   begin
      for EBCL in 0 .. 9 loop
         pragma Loop_Invariant (Pos in Start .. Max_Image_V2_Length - 4);
         for K in 1 .. Max_Curve_Steps loop
            pragma Loop_Invariant (Pos in Start .. Max_Image_V2_Length - 4);
            Put (Image, Pos, 2, X.Kdry_Rst (EBCL) (K));
         end loop;
      end loop;
      for K in 1 .. Max_Curve_Steps loop
         pragma Loop_Invariant (Pos in Start .. Max_Image_V2_Length - 4);
         Put (Image, Pos, 2, X.Kwet_Rst (K));
      end loop;
      Put_Curve (Image, Pos, X.Kn_Plus);
      Put_Curve (Image, Pos, X.Kn_Minus);
      Put (Image, Pos, 1, X.M_Rotating_Nom);
      Put_Normal_Service (Image, Pos, X);
      Put (Image, Pos, 1, (if X.By_Combination then 1 else 0));
      if X.By_Combination then
         Put_Combinations (Image, Pos, X);
      end if;
   end Put_Extra;

   procedure Encode_V2 (C      : Config_T;
                        G      : Gamma_T;
                        Image  : out Max_Image_T;
                        Length : out Natural)
   is
      V1  : constant Image_T := Encode (C);
      T   : Fixed_Train_T renames C.Train;
      Pos : Natural := 34;
      CRC : Unsigned_32;
   begin
      Image := (others => 0);
      Image (1 .. CRC_Offset) := V1 (1 .. CRC_Offset);
      Image (5) := 2;
      Image (33) := (if T.Model = Gamma then 1 else 0);
      Image (34) := Byte ((if T.Has_Regenerative then 1 else 0)
                          + (if T.Has_Eddy_Current then 2 else 0)
                          + (if T.Has_Magnetic_Shoe then 4 else 0)
                          + (if T.Has_Electro_Pneumatic then 8 else 0));
      if T.Model = Gamma then
         Put (Image, Pos, 2, G.Extra.T_Brake_Emergency_React);
         Put (Image, Pos, 2, G.T_Brake_Emergency);
         Put (Image, Pos, 2, G.Extra.T_Brake_Service_React);
         Put (Image, Pos, 2, G.T_Brake_Service);
         Put_Curve (Image, Pos, G.A_Brake_Emergency);
         Put_Curve (Image, Pos, G.A_Brake_Service);
         Put_Curve (Image, Pos, G.A_Brake_Normal);
         Put_Extra (Image, Pos, G.Extra);
      end if;
      Length := Pos + 4;
      Image (7) := Byte_Of (Unsigned_64 (Length), 0);
      Image (8) := Byte_Of (Unsigned_64 (Length), 1);
      CRC := CRC_32 (Image (1 .. Pos));
      for N in 0 .. 3 loop
         pragma Loop_Invariant (True);
         Image (Pos + 1 + N) := Byte_Of (Unsigned_64 (CRC), N);
      end loop;
   end Encode_V2;

   procedure Encode_V3 (C      : Config_T;
                        G      : Gamma_T;
                        Image  : out Max_Image_T;
                        Length : out Natural)
   is
      Pos : Natural;
      CRC : Unsigned_32;
   begin
      Encode_V2 (C, G, Image, Length);
      --  the zones in place of the CRC of version 2
      Pos := Length - 4;
      Image (5) := 3;
      Image (Pos + 1 .. Pos + Zone_Image_Length) := (others => 0);
      Image (Pos + 1) := Byte (C.Zones.Count);
      for I in 1 .. C.Zones.Count loop
         pragma Loop_Invariant (True);
         declare
            Z : Zone_T renames C.Zones.Zones (I);
            P : constant Natural := Pos + 1 + 7 * (I - 1);
            O : constant Unsigned_64 := Unsigned_64 (Z.Offset_Min + 720);
         begin
            Image (P + 1) := Byte_Of (Unsigned_64 (Z.First), 0);
            Image (P + 2) := Byte_Of (Unsigned_64 (Z.First), 1);
            Image (P + 3) := Byte_Of (Unsigned_64 (Z.Last), 0);
            Image (P + 4) := Byte_Of (Unsigned_64 (Z.Last), 1);
            Image (P + 5) := Byte_Of (O, 0);
            Image (P + 6) := Byte_Of (O, 1);
            Image (P + 7) := (if Z.Summer = EU_Summer then 1 else 0);
         end;
      end loop;
      Pos := Pos + Zone_Image_Length;
      Length := Pos + 4;
      Image (7) := Byte_Of (Unsigned_64 (Length), 0);
      Image (8) := Byte_Of (Unsigned_64 (Length), 1);
      CRC := CRC_32 (Image (1 .. Pos));
      for N in 0 .. 3 loop
         pragma Loop_Invariant (True);
         Image (Pos + 1 + N) := Byte_Of (Unsigned_64 (CRC), N);
      end loop;
   end Encode_V3;

   procedure Encode_V4 (C      : Config_T;
                        G      : Gamma_T;
                        Image  : out Max_Image_T;
                        Length : out Natural)
   is
      Pos : Natural;
      CRC : Unsigned_32;
      V   : constant Unsigned_64 :=
        Unsigned_64 (Natural'Min (Natural (C.Train.T_Traction_Cut_Off),
                                  Max_Traction_Cut_Off_Ms));
   begin
      Encode_V3 (C, G, Image, Length);
      --  the traction cut-off time in place of the CRC of version 3
      Pos := Length - 4;
      Image (5) := 4;
      Image (Pos + 1) := Byte_Of (V, 0);
      Image (Pos + 2) := Byte_Of (V, 1);
      Pos := Pos + Traction_Image_Length;
      Length := Pos + 4;
      Image (7) := Byte_Of (Unsigned_64 (Length), 0);
      Image (8) := Byte_Of (Unsigned_64 (Length), 1);
      CRC := CRC_32 (Image (1 .. Pos));
      for N in 0 .. 3 loop
         pragma Loop_Invariant (True);
         Image (Pos + 1 + N) := Byte_Of (Unsigned_64 (CRC), N);
      end loop;
   end Encode_V4;

   procedure Encode_V5 (C      : Config_T;
                        G      : Gamma_T;
                        T      : Train_Set_Table_T;
                        Image  : out Max_Image_T;
                        Length : out Natural)
   is
      Pos : Natural;
      CRC : Unsigned_32;
   begin
      Encode_V4 (C, G, Image, Length);
      --  the sets in place of the CRC of version 4
      Pos := Length - 4;
      Image (5) := 5;
      Image (Pos + 1 .. Pos + Sets_Image_Length) := (others => 0);
      Image (Pos + 1) := Byte (T.Count);
      for I in 1 .. T.Count loop
         pragma Loop_Invariant (Pos = Length - 4);
         declare
            S : Train_Set_T renames T.Sets (I);
            P : constant Positive := Pos + 2 + Set_Image_Length * (I - 1);
         begin
            Image (P) :=
              (if S.Configuration > Configuration_Max then 255
               else Byte (S.Configuration));
            Image (P + 1) := (if S.Driver_Key then 1 else 0);
            for K in 1 .. Train_Type_Name_Max loop
               pragma Loop_Invariant (True);
               Image (P + 1 + K) :=
                 Byte (Character'Pos (S.Data.Name (K)) mod 256);
            end loop;
            Image (P + 18) := Byte (S.Data.Name_Length);
            Image (P + 19) := Byte_Of (Unsigned_64 (S.Data.Length_M), 0);
            Image (P + 20) := Byte_Of (Unsigned_64 (S.Data.Length_M), 1);
            Image (P + 21) := Byte (S.Data.Brake_Percentage);
            Image (P + 22) := Byte_Of (Unsigned_64 (S.Data.Max_Speed_Kmh), 0);
            Image (P + 23) := Byte_Of (Unsigned_64 (S.Data.Max_Speed_Kmh), 1);
            Image (P + 24) := Byte (S.Data.Cant_Deficiency);
            Image (P + 25) := Byte (S.Data.Other mod 256);
            Image (P + 26) := Byte (S.Data.Axle_Load);
            Image (P + 27) := Byte (S.Data.Airtight);
            Image (P + 28) := Byte (S.Data.Loading_Gauge);
         end;
      end loop;
      Pos := Pos + Sets_Image_Length;
      Length := Pos + 4;
      Image (7) := Byte_Of (Unsigned_64 (Length), 0);
      Image (8) := Byte_Of (Unsigned_64 (Length), 1);
      CRC := CRC_32 (Image (1 .. Pos));
      for N in 0 .. 3 loop
         pragma Loop_Invariant (True);
         Image (Pos + 1 + N) := Byte_Of (Unsigned_64 (CRC), N);
      end loop;
   end Encode_V5;

   procedure Encode_V6 (C      : Config_T;
                        G      : Gamma_T;
                        T      : Train_Set_Table_T;
                        Image  : out Max_Image_T;
                        Length : out Natural)
   is
      Pos : Natural;
      CRC : Unsigned_32;
   begin
      Encode_V5 (C, G, T, Image, Length);
      --  the loop antenna in place of the CRC of version 5
      Pos := Length - 4;
      Image (5) := 6;
      for N in 0 .. 3 loop
         pragma Loop_Invariant (Pos = Length - 4);
         Image (Pos + 1 + N) := Byte_Of (Unsigned_64 (C.Loop_To_Cab_A), N);
         Image (Pos + 5 + N) := Byte_Of (Unsigned_64 (C.Loop_To_Cab_B), N);
      end loop;
      Pos := Pos + Loop_Image_Length;
      Length := Pos + 4;
      Image (7) := Byte_Of (Unsigned_64 (Length), 0);
      Image (8) := Byte_Of (Unsigned_64 (Length), 1);
      CRC := CRC_32 (Image (1 .. Pos));
      for N in 0 .. 3 loop
         pragma Loop_Invariant (True);
         Image (Pos + 1 + N) := Byte_Of (Unsigned_64 (CRC), N);
      end loop;
   end Encode_V6;

   --  The factor V of 2 bytes at P, P + 1
   procedure Put_Factor (Image : in out Max_Image_T;
                         P     : Positive;
                         V     : Factor_Milli_T)
     with Global => null,
          Pre  => P < Max_Image_Length
   is
   begin
      Image (P) := Byte_Of (Unsigned_64 (V), 0);
      Image (P + 1) := Byte_Of (Unsigned_64 (V), 1);
   end Put_Factor;

   procedure Encode_V7 (C      : Config_T;
                        G      : Gamma_T;
                        T      : Train_Set_Table_T;
                        Image  : out Max_Image_T;
                        Length : out Natural)
   is
      X   : Train_Data_Extra_T renames G.Extra;
      --  the end of the gamma train, where the zones of version 3 begin
      E   : Natural;
      P   : Positive;
      CRC : Unsigned_32;
   begin
      Encode_V6 (C, G, T, Image, Length);
      Image (5) := 7;
      if C.Train.Model = Gamma and then X.By_Combination then
         --  the sets between the brake times by combination and the zones
         E := Length - 4 - Tail_Length (6);
         Image (E + 1 + Rst_Image_Length .. Length - 4 + Rst_Image_Length) :=
           Image (E + 1 .. Length - 4);
         for Comb in Brake_Combination_T loop
            pragma Loop_Invariant (E = Length - 4 - Tail_Length (6));
            for EBCL in 0 .. 9 loop
               pragma Loop_Invariant (E = Length - 4 - Tail_Length (6));
               for K in 1 .. Max_Curve_Steps loop
                  pragma Loop_Invariant (E = Length - 4 - Tail_Length (6));
                  P := E + 1 + Rst_Set_Image_Length * Comb
                       + 2 * (Max_Curve_Steps * EBCL + K - 1);
                  Put_Factor
                    (Image, P,
                     (if X.Rst_By_Combination
                      then X.Rst_Combination (Comb).Kdry (EBCL) (K)
                      else X.Kdry_Rst (EBCL) (K)));
               end loop;
            end loop;
            for K in 1 .. Max_Curve_Steps loop
               pragma Loop_Invariant (E = Length - 4 - Tail_Length (6));
               P := E + 1 + Rst_Set_Image_Length * Comb
                    + 2 * (Max_Curve_Steps * 10 + K - 1);
               Put_Factor
                 (Image, P,
                  (if X.Rst_By_Combination
                   then X.Rst_Combination (Comb).Kwet (K)
                   else X.Kwet_Rst (K)));
            end loop;
         end loop;
         Length := Length + Rst_Image_Length;
         Image (7) := Byte_Of (Unsigned_64 (Length), 0);
         Image (8) := Byte_Of (Unsigned_64 (Length), 1);
      end if;
      CRC := CRC_32 (Image (1 .. Length - 4));
      for N in 0 .. 3 loop
         pragma Loop_Invariant (True);
         Image (Length - 3 + N) := Byte_Of (Unsigned_64 (CRC), N);
      end loop;
   end Encode_V7;

   procedure Encode_V8 (C      : Config_T;
                        G      : Gamma_T;
                        T      : Train_Set_Table_T;
                        Image  : out Max_Image_T;
                        Length : out Natural)
   is
      --  what follows the train of the conversion model, the CRC aside
      --  (Tail_Length (8), static for the frame)
      Tail_8 : constant := Zone_Image_Length + Traction_Image_Length
                           + Sets_Image_Length + Loop_Image_Length;
      Tail   : Byte_Array (1 .. Tail_8);
      Pos    : Natural := 34;
      CRC    : Unsigned_32;
   begin
      Encode_V7 (C, G, T, Image, Length);
      Image (5) := 8;
      if C.Train.Model = Lambda
        and then Length = Min_Image_V2_Length + Tail_8
      then
         Tail := Image (35 .. 34 + Tail_8);
         Put_Curve (Image, Pos, G.Extra.Kn_Plus);
         Put_Curve (Image, Pos, G.Extra.Kn_Minus);
         Put_Normal_Service (Image, Pos, G.Extra);
         Image (Pos + 1 .. Pos + Tail_8) := Tail;
         Length := Pos + Tail_8 + 4;
         Image (7) := Byte_Of (Unsigned_64 (Length), 0);
         Image (8) := Byte_Of (Unsigned_64 (Length), 1);
      end if;
      CRC := CRC_32 (Image (1 .. Length - 4));
      for N in 0 .. 3 loop
         pragma Loop_Invariant (True);
         Image (Length - 3 + N) := Byte_Of (Unsigned_64 (CRC), N);
      end loop;
   end Encode_V8;

   --  The years of the clock: the seconds since 2000 of an Unsigned_32
   --  end in 2136
   subtype Year_T is Natural range 2000 .. 2137;

   --  The days from 2000-01-01 to the first of January of Y: the leap
   --  years from 2000 to Y - 1 (every fourth, not a hundredth, a
   --  four hundredth)
   function Days_Before_Year (Y : Year_T) return Natural is
     (365 * (Y - 2000) + (Y - 2000 + 3) / 4 - (Y - 2000 + 99) / 100
      + (Y - 2000 + 399) / 400)
     with Global => null;

   function Leap (Y : Year_T) return Boolean is
     (Y mod 4 = 0 and then (Y mod 100 /= 0 or else Y mod 400 = 0))
     with Global => null;

   --  The year of the day Days since 2000-01-01: the estimate of four
   --  years in 1461 days is exact up to 2100 and one day late at most
   --  after it, which one step either way corrects
   function Year_Of (Days : Natural) return Year_T
     with Global => null,
          Pre  => Days <= 49_710
   is
      Y : Year_T := 2000 + (4 * Days) / 1461;
   begin
      if Y > 2000 and then Days_Before_Year (Y) > Days then
         Y := Y - 1;
      end if;
      if Y < Year_T'Last and then Days_Before_Year (Y + 1) <= Days then
         Y := Y + 1;
      end if;
      return Y;
   end Year_Of;

   function EU_Summer_Time (UTC : Unsigned_32) return Boolean is
      Days   : constant Natural := Natural (UTC / 86_400);
      Y      : constant Year_T := Year_Of (Days);
      --  the 31st of March and of October, days since 2000-01-01
      Mar_31 : constant Natural :=
        Days_Before_Year (Y) + 89 + (if Leap (Y) then 1 else 0);
      Oct_31 : constant Natural := Mar_31 + 214;
      --  the last Sunday on or before them: 2000-01-01 was a Saturday,
      --  so the day N is (N + 6) mod 7 days after a Sunday
      Start  : constant Unsigned_64 :=
        Unsigned_64 (Mar_31 - (Mar_31 + 6) mod 7) * 86_400 + 3_600;
      Stop   : constant Unsigned_64 :=
        Unsigned_64 (Oct_31 - (Oct_31 + 6) mod 7) * 86_400 + 3_600;
   begin
      return Unsigned_64 (UTC) >= Start and then Unsigned_64 (UTC) < Stop;
   end EU_Summer_Time;

   function Zone_Offset (Z     : Zone_Table_T;
                         NID_C : NID_C_T;
                         UTC   : Unsigned_32) return Zone_Offset_T
   is
   begin
      for I in 1 .. Z.Count loop
         pragma Loop_Invariant (True);
         if NID_C in Z.Zones (I).First .. Z.Zones (I).Last then
            return (Found   => True,
                    Minutes => Z.Zones (I).Offset_Min
                      + (if Z.Zones (I).Summer = EU_Summer
                           and then EU_Summer_Time (UTC)
                         then 60 else 0));
         end if;
      end loop;
      return (Found => False, Minutes => 0);
   end Zone_Offset;

   --  The configuration in use

   procedure Count_Refusal
     with Global => (In_Out => Refused)
   is
   begin
      if Refused < Natural'Last then
         Refused := Refused + 1;
      end if;
   end Count_Refusal;

   --  The gamma train of an accepted image (a gamma train of version 2),
   --  or the data of a train of the conversion model of an image of
   --  version 8 in Gam.Extra, else none
   procedure Load_Gamma (Bytes : Byte_Array; Model : Brake_Model_T)
     with Global => (Output => Gam)
   is
      L : Natural;
      V : Natural;
      S : Field_Status_T;
   begin
      Gam := No_Gamma;
      if Bytes'Length < Min_Image_V2_Length then
         return;
      end if;
      L := Natural (Get_U16 (Bytes, Bytes'First + 6));
      V := Natural (Get_U16 (Bytes, Bytes'First + 4));
      if Model = Lambda and then V /= 8 then
         return;
      end if;
      --  what versions 3 to 8 carry between the train and the CRC
      if V in 3 .. 8 and then Length_OK (V, L) then
         L := L - Tail_Length (V);
      end if;
      if L in Min_Image_V2_Length .. Bytes'Length then
         if Model = Lambda then
            Get_Lambda (Bytes, L - 4, Gam.Extra, S);
         else
            Get_Gamma (Bytes, L - 4, V >= 7, Gam, S);
         end if;
         if S /= Accepted then
            Gam := No_Gamma;
         end if;
      end if;
   end Load_Gamma;

   --  The Train Data sets of an accepted image of version 5 on, else
   --  none
   procedure Load_Sets (Bytes : Byte_Array)
     with Global => (Output => Sets_In)
   is
      L : Natural;
      S : Field_Status_T;
      --  the loop antenna of versions 6 on between the sets and the CRC
      After : Natural := 0;
   begin
      Sets_In := No_Train_Sets;
      if Bytes'Length < Min_Image_V5_Length
        or else Get_U16 (Bytes, Bytes'First + 4) not in 5 .. 8
      then
         return;
      end if;
      if Get_U16 (Bytes, Bytes'First + 4) >= 6 then
         After := Loop_Image_Length;
      end if;
      L := Natural (Get_U16 (Bytes, Bytes'First + 6));
      if L in Min_Image_V5_Length + After .. Bytes'Length then
         Get_Sets (Bytes, L - 4 - After - Sets_Image_Length, Sets_In, S);
         if S /= Accepted then
            Sets_In := No_Train_Sets;
         end if;
      end if;
   end Load_Sets;

   function Set_Of_Configuration (N : Natural) return Natural
     with Refined_Global => Sets_In
   is
   begin
      for I in 1 .. Sets_In.Count loop
         pragma Loop_Invariant (True);
         if N /= No_Configuration
           and then Sets_In.Sets (I).Configuration = N
         then
            return I;
         end if;
      end loop;
      return 0;
   end Set_Of_Configuration;

   procedure Gamma_Models (D : in out Train_Data_T) is
   begin
      D.A_Brake_Emergency := Gam.A_Brake_Emergency;
      D.A_Brake_Service := Gam.A_Brake_Service;
      D.A_Brake_Normal := Gam.A_Brake_Normal;
      D.T_Brake_Emergency := Gam.T_Brake_Emergency;
      D.T_Brake_Service := Gam.T_Brake_Service;
   end Gamma_Models;

   procedure Gamma_Extra (X : out Train_Data_Extra_T) is
   begin
      X := Gam.Extra;
   end Gamma_Extra;

   procedure Lambda_Extra (X : in out Train_Data_Extra_T) is
   begin
      if Cfg.Train.Model = Lambda then
         X.Kn_Plus := Gam.Extra.Kn_Plus;
         X.Kn_Minus := Gam.Extra.Kn_Minus;
         X.A_SB01 := Gam.Extra.A_SB01;
         X.A_SB12 := Gam.Extra.A_SB12;
         X.Normal_Service_G := Gam.Extra.Normal_Service_G;
         X.Normal_Service_P := Gam.Extra.Normal_Service_P;
      end if;
   end Lambda_Extra;

   procedure Load (Bytes : Byte_Array) is
      R : constant Decoded_T := Decoded (Bytes);
   begin
      if R.Status = Accepted then
         Cfg := R.Config;
         Is_Loaded := True;
         Load_Gamma (Bytes, R.Config.Train.Model);
         Load_Sets (Bytes);
      else
         Count_Refusal;
      end if;
      Pending := True;
      Last := R.Status;
   end Load;

   procedure Refuse (Why : Status_T) is
   begin
      Count_Refusal;
      Pending := True;
      Last := Why;
   end Refuse;

   procedure Set_Radio_For_Test (R : Radio_Config_T) is
   begin
      Cfg.Radio := R;
   end Set_Radio_For_Test;

   procedure Set_Voltages_For_Test (V : Natural) is
   begin
      Cfg.Train.Voltages := V;
   end Set_Voltages_For_Test;

   procedure Set_Loop_Antenna_For_Test (Own                : Boolean;
                                        To_Cab_A, To_Cab_B : Antenna_Offset_T)
   is
   begin
      Cfg.Loop_Own := Own;
      Cfg.Loop_To_Cab_A := To_Cab_A;
      Cfg.Loop_To_Cab_B := To_Cab_B;
   end Set_Loop_Antenna_For_Test;

   procedure Report_Taken is
   begin
      Pending := False;
   end Report_Taken;

end EVC_Config;
