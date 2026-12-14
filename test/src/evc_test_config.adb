with EVC_Test_Support;  use EVC_Test_Support;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Streams;
with EVC_Braking;
with EVC_Bytes;
with EVC_Config;
with EVC_Core;
with EVC_Curves;
with EVC_DMI_Port;
with EVC_Distances;
with EVC_Fixed;
with EVC_PBD;
with EVC_Ports;
with EVC_Position;
with EVC_Profile;
with EVC_SDM;
with EVC_Stored_Information;
with EVC_Supervision_Input;
with EVC_Test_Modes;
with EVC_Train_Data;
with Interfaces;

package body EVC_Test_Config is

   package Pos renames EVC_Position;
   package SI renames EVC_Stored_Information;
   package SIn renames EVC_Supervision_Input;
   package SDM renames EVC_SDM;
   package CFG renames EVC_Config;

   use type EVC_Distances.Cm_T;
   use type EVC_Distances.Sense_T;
   use type EVC_Bytes.Byte_Array;
   use type SIn.Release_Speed_Kind_T;
   use type SIn.Brake_Inhibition_T;
   use type SIn.Onboard_Config_T;
   use type SIn.Brake_Model_T;
   use type SIn.Decel_Curve_T;
   use type SIn.Train_Data_Extra_T;
   use type SDM.Monitoring_T;
   use type CFG.Config_T;
   use type CFG.Status_T;
   use Ada.Streams;
   use EVC_Ports;
   use Interfaces;

   ---------------------------------------------------------------------


   function Status_Of (Image : Byte_Array) return CFG.Status_T is
     (CFG.Decoded (Image).Status);

   --  Image with its CRC made right again after a change of its bytes
   function Resealed (Image : Byte_Array) return Byte_Array is
      R : Byte_Array := Image;
      C : constant Unsigned_32 :=
        CFG.CRC_32 (R (R'First .. R'First + CFG.CRC_Offset - 1));
   begin
      for N in 0 .. 3 loop
         R (R'First + CFG.CRC_Offset + N) :=
           EVC_Bytes.Byte_Of (Unsigned_64 (C), N);
      end loop;
      return R;
   end Resealed;

   --  The bytes of a file (empty when it cannot be read)
   function File_Bytes (Path : String) return Byte_Array is
      package SIO renames Ada.Streams.Stream_IO;
      F : SIO.File_Type;
   begin
      if not Ada.Directories.Exists (Path) then
         return (1 .. 0 => 0);
      end if;
      SIO.Open (F, SIO.In_File, Path);
      declare
         Data : Stream_Element_Array
           (1 .. Stream_Element_Offset (SIO.Size (F)));
         Last : Stream_Element_Offset;
         R    : Byte_Array (1 .. Data'Length);
      begin
         SIO.Read (F, Data, Last);
         SIO.Close (F);
         for I in R'Range loop
            R (I) := Byte (Data (Stream_Element_Offset (I)));
         end loop;
         return R (1 .. Natural (Last));
      end;
   end File_Bytes;

   --  An image of version 2 of length L with its CRC made right again
   function Resealed_V2 (Image : Byte_Array; L : Natural) return Byte_Array
   is
      R : Byte_Array := Image;
      C : constant Unsigned_32 := CFG.CRC_32 (R (R'First .. R'First + L - 5));
   begin
      for N in 0 .. 3 loop
         R (R'First + L - 4 + N) := EVC_Bytes.Byte_Of (Unsigned_64 (C), N);
      end loop;
      return R;
   end Resealed_V2;

   --  A curve of N steps from Speed by 20 km/h (cm/s), the deceleration
   --  falling from Decel by 50 mm/s² a step
   function Curve (N : Natural; Speed, Decel : Natural)
     return SIn.Decel_Curve_T
   is
      R : SIn.Decel_Curve_T := (Count => N, Steps => (others => (0, 0)));
   begin
      for K in 1 .. N loop
         R.Steps (K) := (Speed => Speed + (K - 1) * 556,
                         Decel => Decel - (K - 1) * 50);
      end loop;
      return R;
   end Curve;

   --  A gamma train: two steps of emergency and service, Kdry 0.9, Kwet
   --  0.8, Kn, a rotating mass of 5 %; with the normal service sets and
   --  the models by combination if asked, at Steps steps each (Kn+ and
   --  Kn- too)
   function Gamma_Sample (Sets, By_Combination : Boolean;
                          Steps : Positive := 2) return CFG.Gamma_T
   is
      G : CFG.Gamma_T := CFG.No_Gamma;
   begin
      G.A_Brake_Emergency := Curve (Steps, 2_778, 900);
      G.A_Brake_Service := Curve (Steps, 2_778, 700);
      G.A_Brake_Normal := Curve ((if Steps > 2 then Steps else 1), 0, 500);
      G.T_Brake_Emergency := 2_000;
      G.T_Brake_Service := 3_000;
      G.Extra.T_Brake_Emergency_React := 500;
      G.Extra.T_Brake_Service_React := 700;
      G.Extra.Kdry_Rst := (others => (others => 900));
      G.Extra.Kwet_Rst := (others => 800);
      G.Extra.Kn_Plus :=
        Curve ((if Steps > 2 then Steps else 1), 0, 400);
      G.Extra.Kn_Minus :=
        Curve ((if Steps > 2 then Steps else 1), 0, 410);
      G.Extra.M_Rotating_Nom := 5;
      if Sets then
         G.Extra.A_SB01 := 600;
         G.Extra.A_SB12 := 800;
         for N in 0 .. 2 loop
            G.Extra.Normal_Service_G (N) := Curve (Steps, 1_000, 700 + N);
            G.Extra.Normal_Service_P (N) := Curve (Steps, 1_000, 800 + N);
         end loop;
      end if;
      if By_Combination then
         G.Extra.By_Combination := True;
         for C in SIn.Brake_Combination_T loop
            G.Extra.A_Emergency_Combination (C) :=
              Curve (Steps, 2_778, 900 + C * 10);
            G.Extra.A_Service_Combination (C) :=
              Curve (Steps, 2_778, 700 + C * 10);
         end loop;
         for C in SIn.Combination_T loop
            G.Extra.T_Emergency_Combination (C) := (400 + C, 2_000 + C);
            G.Extra.T_Service_Combination (C) := (600 + C, 3_000 + C);
         end loop;
      end if;
      return G;
   end Gamma_Sample;

   --  The image of format version 2: the lambda train, the gamma train
   --  (the round trip of Encode_V2 through a load), the length, the
   --  ranges of the new fields; a version 1 image stays accepted
   --  (Scenario_Config_Image)
   procedure Scenario_Config_Image_V2 is
      C    : CFG.Config_T := CFG.Default;
      G    : constant CFG.Gamma_T := Gamma_Sample (False, False);
      Img  : CFG.Max_Image_T;
      L    : Natural;
      D    : CFG.Decoded_T;
      X    : SIn.Train_Data_Extra_T;
      T    : SIn.Train_Data_T;
      All_OK : Boolean := True;

      --  the gamma image with Value at Offset (resealed) has status Want
      procedure Field (Offset : Natural; Value : Byte_Array;
                       Want   : CFG.Status_T; What : String)
      is
         I : Byte_Array := Img;
      begin
         I (Offset + 1 .. Offset + Value'Length) := Value;
         Check (Status_Of (Resealed_V2 (I, L)) = Want,
                "config image v2: " & What & " "
                & CFG.Status_T'Image (Status_Of (Resealed_V2 (I, L))));
      end Field;
   begin
      --  a lambda train with a regenerative and an Ep brake
      C.Train.Has_Regenerative := True;
      C.Train.Has_Electro_Pneumatic := True;
      CFG.Encode_V2 (C, CFG.No_Gamma, Img, L);
      D := CFG.Decoded (Img (1 .. L));
      Check (L = 38 and then Img (1 .. 8) = (16#45#, 16#56#, 16#43#, 16#46#,
                                             2, 0, 38, 0)
             and then Img (33 .. 34) = (0, 9)
             and then D.Status = CFG.Accepted and then D.Config = C,
             "config image v2: a lambda train, 38 bytes, the model and the "
             & "special brakes back");

      --  a gamma train
      C.Train.Model := SIn.Gamma;
      CFG.Encode_V2 (C, G, Img, L);
      D := CFG.Decoded (Img (1 .. L));
      Check (L = 34 + 8 + 9 + 9 + 5 + 160 + 16 + 5 + 5 + 3 + 4
             and then D.Status = CFG.Accepted and then D.Config = C,
             "config image v2: a gamma train of two steps, 258 bytes, "
             & "accepted" & Natural'Image (L) & " "
             & CFG.Status_T'Image (D.Status));
      EVC_Core.Initialise;
      EVC_Core.Configure (Img (1 .. L));
      CFG.Gamma_Extra (X);
      CFG.Gamma_Models (T);
      Check (EVC_Core.Configuration = C and then X = G.Extra
             and then T.A_Brake_Emergency = G.A_Brake_Emergency
             and then T.A_Brake_Service = G.A_Brake_Service
             and then T.A_Brake_Normal = G.A_Brake_Normal
             and then T.T_Brake_Emergency = G.T_Brake_Emergency
             and then T.T_Brake_Service = G.T_Brake_Service,
             "config image v2: the gamma train loaded is the one encoded "
             & "(3.18.3.2 c), 3.18.3.2.1)");

      --  the ranges of the new fields
      Field (32, (1 => 2), CFG.Bad_Field, "braking model 2");
      Field (33, (1 => 16), CFG.Bad_Field, "special brakes 16");
      Field (34, (16#61#, 16#EA#), CFG.Bad_Field, "T_brake_react 60.001 s");
      Field (34, (16#60#, 16#EA#), CFG.Accepted, "T_brake_react 60 s");
      Field (42, (1 => 0), CFG.Bad_Field, "no step of A_brake_emergency");
      Field (42, (1 => 9), CFG.Bad_Field, "9 steps of A_brake_emergency");
      Field (47, (16#AD#, 16#0A#), CFG.Bad_Field,
             "speeds of A_brake_emergency not rising");
      Field (45, (16#31#, 16#75#), CFG.Bad_Field, "a deceleration 30.001");
      Field (69, (16#D1#, 16#07#), CFG.Bad_Field, "Kdry_rst 2.001");
      Field (L - 7, (1 => 101), CFG.Bad_Field, "M_rotating_nom 101 %");
      Field (L - 6, (1 => 2), CFG.Bad_Field, "normal service sets 2");
      Field (L - 5, (1 => 2), CFG.Bad_Field, "by combination 2");
      Field (L - 5, (1 => 1), CFG.Bad_Length,
             "by combination without the models");

      --  the length
      for Bad in Natural range L - 1 .. L + 1 loop
         if Bad /= L then
            declare
               I : Byte_Array := Img;
            begin
               I (7) := Byte (Bad mod 256);
               I (8) := Byte (Bad / 256);
               I := Resealed_V2 (I, Bad);
               if Status_Of (I) /= CFG.Bad_Length then
                  All_OK := False;
               end if;
            end;
         end if;
      end loop;
      Check (All_OK, "config image v2: a length one short or one long of "
             & "the fields refused, bad length");
      Field (6, (37, 0), CFG.Bad_Length, "length 37");
      Field (6, (16#E1#, 16#04#), CFG.Bad_Length, "length 1249");
      Field (4, (9, 0), CFG.Bad_Version, "format version 9");
      All_OK := True;
      for K in 0 .. L - 1 loop
         if Status_Of (Img (1 .. K)) /= CFG.Truncated then
            All_OK := False;
         end if;
      end loop;
      Check (All_OK, "config image v2: every truncated image refused");
      Img (100) := Img (100) xor 1;
      Check (Status_Of (Img (1 .. L)) = CFG.Bad_CRC,
             "config image v2: a bit of Kdry flipped, bad CRC");

      --  the longest: every curve at 8 steps, Kn+ and Kn- too
      --  (3.13.2.2.9.2.2 read as a capability), the sets, the combinations
      CFG.Encode_V2 (C, Gamma_Sample (True, True, 8), Img, L);
      D := CFG.Decoded (Img);
      Check (L = CFG.Max_Image_V2_Length
             and then D.Status = CFG.Accepted and then D.Config = C,
             "config image v2: the longest image, 1248 bytes, accepted");
      EVC_Core.Configure (Img);
      CFG.Gamma_Extra (X);
      Check (X = Gamma_Sample (True, True, 8).Extra,
             "config image v2: the sets and the models by combination "
             & "loaded (3.13.2.2.3.1.7, 3.13.2.2.3.1.9, 3.13.2.2.3.2.8)");

      --  back to the default
      EVC_Core.Initialise;
      EVC_Core.Configure (CFG.Encode (CFG.Default));
      CFG.Gamma_Extra (X);
      Check (EVC_Core.Configuration = CFG.Default
             and then X = SIn.Train_Data_Extra_T'(others => <>),
             "config image v2: a version 1 image loaded, no gamma train");
   end Scenario_Config_Image_V2;

   --  The image: its layout, the CRC, the header, truncation, the ranges
   --  of the fields and Table 3 of 3.13.2.2.6.1
   procedure Scenario_Config_Image is
      use type SIn.Special_Brake_Interface_T;
      D        : constant CFG.Image_T := CFG.Encode (CFG.Default);
      Img      : Byte_Array (1 .. CFG.Image_Length);
      C        : CFG.Config_T;
      OK       : Boolean;
      All_OK   : Boolean := True;
      Legal    : Natural := 0;
      Illegal  : Natural := 0;
      Seed     : Unsigned_32 := 7;

      function Next (Modulus : Natural) return Natural is
      begin
         Seed := Seed * 1_103_515_245 + 12_345;
         return Natural (Shift_Right (Seed, 8) mod Unsigned_32 (Modulus));
      end Next;

      --  the image with Value at Offset (resealed) has the status Want
      procedure Field (Offset : Natural; Value : Byte_Array;
                       Want   : CFG.Status_T; What : String)
      is
         I : Byte_Array := D;
      begin
         I (Offset + 1 .. Offset + Value'Length) := Value;
         Check (Status_Of (Resealed (I)) = Want,
                "config image: " & What & " "
                & CFG.Status_T'Image (Status_Of (Resealed (I))));
      end Field;
   begin
      Check (CFG.CRC_32 ((16#31#, 16#32#, 16#33#, 16#34#, 16#35#, 16#36#,
                          16#37#, 16#38#, 16#39#)) = 16#CBF4_3926#,
             "config image: the CRC-32 of IEEE 802.3 (the check value of "
             & """123456789"")");
      Check (CFG.Valid (CFG.Default)
             and then CFG.Default.Supervision.Special_Brakes
                        (SIn.Magnetic_Shoe) = SIn.Emergency_Only,
             "config: the default is valid, its magnetic shoe brake "
             & "interface the emergency brake model only (Table 3)");
      CFG.Decode (D, C, OK);
      Check (OK and then C = CFG.Default,
             "config image: encoded and decoded, the default comes back");
      Check (D (1 .. 8) = (16#45#, 16#56#, 16#43#, 16#46#, 1, 0, 36, 0),
             "config image: magic EVCF, version 1, length 36");
      Check (File_Bytes ("test/wasm/onboard.cfg") = Byte_Array (D),
             "config image: test/wasm/onboard.cfg (test/tools/evc_config.py"
             & " of ports/hosted/evc.cfg) is the kernel's image of the "
             & "default");

      --  a block of flash: the image, then erased flash, at any index
      declare
         Block : Byte_Array (1_001 .. 1_256) := (others => 16#FF#);
      begin
         Block (1_001 .. 1_036) := D;
         Check (Status_Of (Block) = CFG.Accepted
                and then CFG.Decoded (Block).Config = CFG.Default,
                "config image: at the start of a larger block (a flash "
                & "section), at any index");
      end;

      --  the CRC
      Img := D;
      Img (21) := Img (21) xor 1;
      Check (Status_Of (Img) = CFG.Bad_CRC,
             "config image: a bit of the antenna flipped, bad CRC");
      Img := D;
      Img (36) := Img (36) xor 16#80#;
      Check (Status_Of (Img) = CFG.Bad_CRC,
             "config image: a bit of the CRC flipped, bad CRC");

      --  the header
      Field (4, (2, 0), CFG.Bad_Length, "format version 2 of 36 bytes refused");
      Field (4, (1, 1), CFG.Bad_Version, "format version 257 refused");
      Field (0, (1 => 16#46#), CFG.Bad_Magic, "magic FVCF refused");
      Field (6, (35, 0), CFG.Bad_Length, "length 35 refused");
      Field (6, (37, 0), CFG.Bad_Length, "length 37 refused");

      --  truncated: every shorter image
      for L in 0 .. CFG.Image_Length - 1 loop
         if Status_Of (D (1 .. L)) /= CFG.Truncated then
            All_OK := False;
         end if;
      end loop;
      Check (All_OK, "config image: every truncated image (0 to 35 bytes)"
             & " refused as truncated");

      --  the ranges of the fields, and their limits
      for Offset in 8 .. 11 loop
         Field (Offset, (1 => 2), CFG.Bad_Field,
                "flag at" & Natural'Image (Offset) & " = 2");
      end loop;
      Field (18, (1 => 2), CFG.Bad_Field, "additional brake flag = 2");
      Field (19, (1 => 16#FF#), CFG.Bad_Field, "catenary flag = 255");
      Field (12, (16#E7#, 16#03#), CFG.Bad_Field, "k1 0.999");
      Field (12, (16#89#, 16#13#), CFG.Bad_Field, "k1 5.001");
      Field (12, (16#E8#, 16#03#), CFG.Accepted, "k1 1.000");
      Field (12, (16#88#, 16#13#), CFG.Accepted, "k1 5.000");
      for Offset in 14 .. 17 loop
         Field (Offset, (1 => 4), CFG.Bad_Field,
                "special brake interface 4 at" & Natural'Image (Offset));
      end loop;
      Field (20, (16#A1#, 16#86#, 16#01#, 0), CFG.Bad_Field,
             "antenna to cab A 1000.01 m");
      Field (24, (16#A0#, 16#86#, 16#01#, 0), CFG.Accepted,
             "antenna to cab B 1000 m");
      Field (24, (0, 0, 0, 1), CFG.Bad_Field, "antenna to cab B 2**24 cm");
      Field (20, (0, 0, 0, 0), CFG.Accepted, "antenna to cab A 0");
      --  the reserved bytes 28 to 31: any value accepted
      Field (28, (16#FF#, 16#FF#), CFG.Accepted, "reserved bytes 28, 29");
      Field (30, (16#FF#, 16#FF#), CFG.Accepted, "reserved bytes 30, 31");

      --  3.13.2.2.6.1 Table 3, stated here again from the PDF (page 122
      --  of SUBSET-026-3): every combination of a brake and an interface
      All_OK := True;
      for B in SIn.Special_Brake_T loop
         for I in SIn.Special_Brake_Interface_T loop
            declare
               use type SIn.Special_Brake_T;
               Allowed : constant Boolean :=
                 (if B = SIn.Magnetic_Shoe
                  then I = SIn.No_Interface or else I = SIn.Emergency_Only
                  elsif B = SIn.Electro_Pneumatic
                  then I /= SIn.Emergency_Only
                  else True);
               X : CFG.Config_T := CFG.Default;
               R : CFG.Decoded_T;
            begin
               X.Supervision.Special_Brakes (B) := I;
               R := CFG.Decoded (CFG.Encode (X));
               if Allowed then
                  Legal := Legal + 1;
                  All_OK := All_OK and then CFG.Valid (X)
                            and then R.Status = CFG.Accepted
                            and then R.Config = X;
               else
                  Illegal := Illegal + 1;
                  All_OK := All_OK and then not CFG.Valid (X)
                            and then R.Status = CFG.Table_3_Violated
                            and then R.Config = CFG.Default;
               end if;
            end;
         end loop;
      end loop;
      Check (All_OK and then Legal = 13 and then Illegal = 3,
             "config: Table 3 (3.13.2.2.6.1), the 13 possibilities marked "
             & "accepted, the 3 others (magnetic shoe brake: service brake"
             & " model only, both models; Ep brake: emergency brake model "
             & "only) refused");

      --  random valid configurations: encoded and decoded
      All_OK := True;
      for K in 1 .. 500 loop
         declare
            X : CFG.Config_T;
            S : SIn.Onboard_Config_T renames X.Supervision;
         begin
            S.Service_Brake_Command := Next (2) = 1;
            S.Service_Brake_Feedback := Next (2) = 1;
            S.Feedback_From_Cylinder := Next (2) = 1;
            S.K1_Milli := 1_000 + Next (4_001);
            S.Traction_Cut_Off := Next (2) = 1;
            for B in SIn.Special_Brake_T loop
               loop
                  S.Special_Brakes (B) :=
                    SIn.Special_Brake_Interface_T'Val (Next (4));
                  exit when CFG.Table_3 (B, S.Special_Brakes (B));
               end loop;
            end loop;
            S.Additional_Brake_Allowed := Next (2) = 1;
            S.Regenerative_Needs_Catenary := Next (2) = 1;
            X.Antenna_To_Cab_A := CFG.Antenna_Offset_T (Next (100_001));
            X.Antenna_To_Cab_B := CFG.Antenna_Offset_T (Next (100_001));
            CFG.Decode (CFG.Encode (X), C, OK);
            All_OK := All_OK and then OK and then C = X;
         end;
      end loop;
      Check (All_OK, "config image: 500 random valid configurations "
             & "encoded and decoded");
      Scenario_Config_Image_V2;
   end Scenario_Config_Image;

   --  The B2, B3, B4 of the last JRU record of Event in the last Take,
   --  as B2 * 65536 + B3 * 256 + B4; -1 when there is none
   function JRU_Last_Of (Event : Natural) return Integer is
      R : Integer := -1;
   begin
      for I in 1 .. Rec_Count loop
         if Recs (I).Port = JRU and then Byte_At (I, 1) = Event then
            R := Byte_At (I, 2) * 65_536 + Byte_At (I, 3) * 256
                 + Byte_At (I, 4);
         end if;
      end loop;
      return R;
   end JRU_Last_Of;

   --  A gamma image loaded in No Power, then the driver's Train Data in
   --  Stand By (DMI Table 40: 200 m, 135 %, 160 km/h): the Train Data of
   --  a gamma train with the installation's models, the brake percentage
   --  kept but no model from it, the snapshot's Extra.Train the
   --  installation's (3.18.3.2 c) and its 4th and 5th bullets)
   procedure Config_Gamma_Train is
      C : CFG.Config_T := CFG.Default;
      G : constant CFG.Gamma_T := Gamma_Sample (True, False);
      Img : CFG.Max_Image_T;
      L : Natural;
   begin
      C.Train.Model := SIn.Gamma;
      CFG.Encode_V2 (C, G, Img, L);
      EVC_Core.Initialise;
      EVC_Core.Configure (Img (1 .. L));
      EVC_Test_Modes.Start_E4;
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                         (0, 4, 49, 50, 51, 52)));
      Stand_X (100);
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                         Byte_Array'(1 => 2) & U16 (200) & U16 (135)
                         & U16 (160) & Byte_Array'(1 => 2) & U16 (4)
                         & Byte_Array'(0, 0, 1)));
      Stand_X (200);
      declare
         D : constant SIn.Train_Data_T := EVC_Train_Data.Data;
      begin
         Check (EVC_Train_Data.Valid and then D.Model = SIn.Gamma
                and then D.Brake_Percentage = 135
                and then D.A_Brake_Emergency = G.A_Brake_Emergency
                and then D.A_Brake_Service = G.A_Brake_Service
                and then D.T_Brake_Emergency = G.T_Brake_Emergency
                and then not EVC_Braking.Conversion_Applicable (D),
                "configure: a gamma train's Train Data, the models of the "
                & "installation, 135 % kept but no conversion model "
                & "(3.18.3.2 c), 3.13.2.2.5.1)");
      end;
      Check (SI.Current.Train_Data.Model = SIn.Gamma
             and then SI.Current.Extra.Train = G.Extra,
             "configure: the snapshot's Extra.Train is the installation's: "
             & "Kdry, Kwet, Kn, the normal service sets, M_rotating_nom "
             & "(3.18.3.2 c) 4th and 5th bullets)");
      --  3.18.3.9: the default Train Data of Supervised Manoeuvre of a
      --  gamma installation carry its models
      EVC_Train_Data.Start_Manoeuvre_Set (CFG.Current.Train);
      declare
         D : constant SIn.Train_Data_T := EVC_Train_Data.Data;
      begin
         Check (EVC_Train_Data.Manoeuvre_Set and then not EVC_Train_Data.Valid
                and then D.Model = SIn.Gamma
                and then D.A_Brake_Emergency = G.A_Brake_Emergency
                and then D.A_Brake_Service = G.A_Brake_Service
                and then D.T_Brake_Emergency = G.T_Brake_Emergency
                and then D.T_Brake_Service = G.T_Brake_Service,
                "configure: the Supervised Manoeuvre default train of a "
                & "gamma installation with its models (3.18.3.9, "
                & "3.18.3.2 c))");
      end;
      EVC_Train_Data.End_Manoeuvre_Set;
   end Config_Gamma_Train;

   --  EVC_Core.Configure: accepted in No Power, kept over a power-up,
   --  refused in service or when invalid (the previous one stays), the
   --  JRU records
   procedure Scenario_Config_Core is
      C   : CFG.Config_T := CFG.Default;
      Bad : CFG.Config_T := CFG.Default;
      Rej : Natural;
      Event : constant := EVC_Ports.JRU_Configuration;
   begin
      EVC_Core.Initialise;
      Reset_Capture;
      Rej := CFG.Rejections;
      C.Antenna_To_Cab_A := 1_000;
      C.Antenna_To_Cab_B := 2_000;
      C.Supervision.Traction_Cut_Off := False;
      C.Supervision.K1_Milli := 2_700;
      EVC_Core.Configure (CFG.Encode (C));
      Check (EVC_Core.Configured and then EVC_Core.Configuration = C
             and then Pos.Front_Offset (EVC_Distances.Plus) = 1_000
             and then Pos.Front_Offset (EVC_Distances.Minus) = 2_000,
             "configure: an image given in No Power is the configuration,"
             & " the position takes its antenna");
      EVC_Core.Tick (100);
      Take;
      Check (JRU_Count (Event) = 1
             and then JRU_Last_Of (Event)
                        = 1 * 65_536 + 0 * 256 + Natural'Min (Rej, 255),
             "configure: JRU event 33, loaded");
      Check (SI.Current.Extra.Config = C.Supervision,
             "configure: the snapshot of the stored information carries "
             & "it (3.13.2.2.6 to 3.13.2.2.8)");
      EVC_Core.Tick (100);
      Take;
      Check (JRU_Count (Event) = 0, "configure: recorded once");

      --  in Stand By: refused
      EVC_Core.Configure (CFG.Encode (CFG.Default));
      Check (EVC_Core.Configuration = C and then CFG.Rejections = Rej + 1
             and then CFG.Last_Status = CFG.Refused_In_Service,
             "configure: refused in Stand By, the installation does not "
             & "change under a running on-board");
      EVC_Core.Tick (100);
      Take;
      Check (JRU_Last_Of (Event)
               = 2 * 65_536 + 8 * 256 + Natural'Min (Rej + 1, 255),
             "configure: JRU event 33, refused in service");

      --  a power-up keeps it
      EVC_Core.Initialise;
      Check (EVC_Core.Configured and then EVC_Core.Configuration = C
             and then Pos.Front_Offset (EVC_Distances.Plus) = 1_000,
             "configure: the configuration stays over a power-up");

      --  invalid images in No Power: refused, the previous one stays
      Bad.Supervision.Special_Brakes (SIn.Magnetic_Shoe) :=
        SIn.Emergency_And_Service;
      EVC_Core.Configure (CFG.Encode (Bad));
      Check (EVC_Core.Configuration = C
             and then CFG.Last_Status = CFG.Table_3_Violated
             and then CFG.Rejections = Rej + 2,
             "configure: an image against Table 3 is refused, the "
             & "previous configuration stays");
      EVC_Core.Configure (CFG.Encode (CFG.Default) (1 .. 20));
      Check (EVC_Core.Configuration = C
             and then CFG.Last_Status = CFG.Truncated,
             "configure: a truncated image is refused");
      Reset_Capture;
      EVC_Core.Tick (100);
      Take;
      Check (JRU_Count (Event) = 1
             and then JRU_Last_Of (Event)
                        = 2 * 65_536 + 1 * 256 + Natural'Min (Rej + 3, 255),
             "configure: JRU event 33, the last outcome (truncated) and "
             & "the refusals");

      Config_Gamma_Train;

      --  back to the default, for what follows
      EVC_Core.Initialise;
      EVC_Core.Configure (CFG.Encode (CFG.Default));
      Check (EVC_Core.Configuration = CFG.Default
             and then Pos.Front_Offset (EVC_Distances.Plus) = 300,
             "configure: the default again");
   end Scenario_Config_Core;

   --  A power-up with the configuration C and one cycle: the stored
   --  information puts it into its snapshot
   procedure Load_Config (C : CFG.Config_T) is
   begin
      EVC_Core.Initialise;
      EVC_Core.Configure (CFG.Encode (C));
      EVC_Core.Tick (100);
      Take;
      Check (EVC_Core.Configuration = C
             and then SI.Current.Extra.Config = C.Supervision,
             "configuration loaded and in the snapshot");
   end Load_Config;

   --  S with the configuration of the snapshot of the stored information
   function Configured (S : SIn.Snapshot_T) return SIn.Snapshot_T is
      R : SIn.Snapshot_T := S;
   begin
      R.Extra.Config := SI.Current.Extra.Config;
      return R;
   end Configured;

   --  One check per field of the configuration the supervision or the
   --  position reads: the field loaded by Configure changes what they do
   procedure Scenario_Config_Behaviour is
      use EVC_Fixed;
      Far : constant EVC_Distances.Dist_T := -EVC_Distances.Max_Cm + 1;
      SvL : constant EVC_Curves.Curve_T :=
        (EVC_Curves.EBD, 500_000, 0, 0, False);

      --  where the service brake is commanded approaching an EOA at
      --  120 km/h: the brake pressure Start_P kPa (TIU input 12) before
      --  target speed monitoring, TSM_P in it; the traction cut-off seen
      function SB_At (C      : CFG.Config_T;
                      Start_P, TSM_P : Natural;
                      TCO    : out Boolean) return Integer_64
      is
         S : SIn.Snapshot_T;
         X : Integer_64 := 0;
         V : constant SIn.Speed_Cms_T := Cms (120.0);
      begin
         TCO := False;
         Load_Config (C);
         S := Configured (Base_Snapshot);
         S.National.Q_NVSBFBPERM := True;
         Give_MA (S, 5_000, 200);
         Place (S, X, V);
         Sup_Start (S);
         Input (TIU, (12, Byte (Start_P / 4)));
         for Step in 1 .. 4_000 loop
            if Res.Monitoring = SDM.TSM then
               Input (TIU, (12, Byte (TSM_P / 4)));
            end if;
            X := X + Integer_64 (V) / 10;
            Move (X, V);
            Sup_Cycle;
            if Cmd.TCO
              or else (TIU_Out /= 16#FFFF# and then TIU_Out mod 8 >= 4)
            then
               TCO := True;
            end if;
            if Cmd.SB then
               return X;
            end if;
         end loop;
         return -1;
      end SB_At;

      --  the EBD 1 km before an SvL at 5000 m for a Gamma train whose
      --  special brakes add 0.3 m/s² to the emergency brake (every
      --  combination with one of them), with the brakes Active on the
      --  train interface and the inhibition areas of Areas
      function EBD_Speed (C          : CFG.Config_T;
                          Active     : EVC_Braking.Brakes_T;
                          Additional : Boolean := False;
                          Areas      : SIn.Inhibition_Areas_T :=
                            (others => <>);
                          Model      : out EVC_Braking.Model_T)
        return Speed_T
      is
         S : SIn.Snapshot_T;
         P : EVC_Profile.Profile_T;
      begin
         Load_Config (C);
         S := Configured (Case_Snapshot (Gamma_Train, Flat));
         S.Train_Data.Has_Regenerative := True;
         S.Train_Data.Has_Magnetic_Shoe := True;
         S.Extra.Train.By_Combination := True;
         for K in SIn.Brake_Combination_T loop
            S.Extra.Train.A_Emergency_Combination (K) :=
              S.Train_Data.A_Brake_Emergency;
            S.Extra.Train.A_Service_Combination (K) :=
              S.Train_Data.A_Brake_Service;
            if K /= 0 then
               for J in 1 .. 3 loop
                  S.Extra.Train.A_Emergency_Combination (K).Steps (J).Decel
                    := S.Train_Data.A_Brake_Emergency.Steps (J).Decel + 300;
               end loop;
            end if;
         end loop;
         S.Inhibitions := Areas;
         EVC_Braking.Build (S, Active, Additional, Model);
         EVC_Profile.Build (S, Model, Far, P);
         return EVC_Curves.Speed_At (Model, P, SvL, 400_000);
      end EBD_Speed;

      C     : CFG.Config_T;
      M     : EVC_Braking.Model_T;
      TCO   : array (1 .. 5) of Boolean;
      Plain, Pipe, Cyl_2, Cyl_4, No_TCO_At : Integer_64;
      None  : constant EVC_Braking.Brakes_T := (others => False);
      Shoe  : constant EVC_Braking.Brakes_T :=
        (SIn.Magnetic_Shoe => True, others => False);
      Regen : constant EVC_Braking.Brakes_T :=
        (SIn.Regenerative => True, others => False);
      Plain_V, V1, V2, V3 : Speed_T;
      Powerless : constant SIn.Inhibition_Areas_T :=
        (Count => 1,
         Areas => (1 => (SIn.Powerless_Section, 450_000, 470_000),
                   others => (SIn.Regenerative_Inhibited, 0, 0)));
   begin
      --  3.13.2.2.7.1: no service brake command, the emergency brake in
      --  its place (3.13.10.2.3)
      C := CFG.Default;
      C.Supervision.Service_Brake_Command := False;
      Load_Config (C);
      declare
         S : SIn.Snapshot_T := Configured (Base_Snapshot);
      begin
         Place (S, 100_000, Cms (148.0));
         Sup_Start (S);
         Check (Cmd.EB and then not Cmd.SB,
                "config behaviour: service brake command not implemented,"
                & " the emergency brake at 148 km/h in CSM (3.13.10.2.3)");
      end;
      Load_Config (CFG.Default);
      declare
         S : SIn.Snapshot_T := Configured (Base_Snapshot);
      begin
         Place (S, 100_000, Cms (148.0));
         Sup_Start (S);
         Check (Cmd.SB and then not Cmd.EB,
                "config behaviour: with the command, the service brake");
      end;

      --  3.13.2.2.7.2, 3.13.2.2.7.3, A.3.10.3: the feedback, from the
      --  brake pipe or from the cylinder with k1: the fictive pipe
      --  pressure 500 - p_cylinder / k1
      C := CFG.Default;
      C.Supervision.Service_Brake_Feedback := False;
      Plain := SB_At (C, 500, 400, TCO (1));
      C.Supervision.Service_Brake_Feedback := True;
      Pipe := SB_At (C, 500, 400, TCO (2));
      C.Supervision.Feedback_From_Cylinder := True;
      C.Supervision.K1_Milli := 2_000;
      Cyl_2 := SB_At (C, 0, 200, TCO (3));
      C.Supervision.K1_Milli := 4_000;
      Cyl_4 := SB_At (C, 0, 200, TCO (4));
      Check (TCO (1 .. 4) = (1 .. 4 => True),
             "config behaviour: the traction cut-off commanded at W "
             & "(3.13.2.2.8.1 implemented)");
      Check (Plain > 0 and then Pipe > Plain,
             "config behaviour: the service brake feedback (400 kPa) moves"
             & " the service brake from" & Integer_64'Image (Plain / 100)
             & " m to" & Integer_64'Image (Pipe / 100) & " m");
      Check (Cyl_2 = Pipe and then Cyl_4 > Plain and then Cyl_4 /= Cyl_2,
             "config behaviour: from the cylinder, 200 kPa with k1 2.0 is "
             & "the pipe at 400 kPa (" & Integer_64'Image (Cyl_2 / 100)
             & " m), with k1 4.0 at 450 kPa (" & Integer_64'Image
               (Cyl_4 / 100) & " m)");

      --  3.13.2.2.8.1: no traction cut-off command, no TCO on the TIU
      C := CFG.Default;
      C.Supervision.Traction_Cut_Off := False;
      No_TCO_At := SB_At (C, 500, 500, TCO (5));
      Check (No_TCO_At > 0 and then not TCO (5),
             "config behaviour: traction cut-off not implemented, no TCO "
             & "bit on the TIU output up to the service brake");

      --  3.13.2.2.6.1, Table 4: the magnetic shoe brake, emergency brake
      --  model only, counts when the train interface says it is active;
      --  without an interface it always counts; its status never counts
      --  for the service brake model
      Plain_V := EBD_Speed (CFG.Default, None, Model => M);
      Check (not M.Emergency_Brakes (SIn.Magnetic_Shoe)
             and then M.Service_Brakes (SIn.Magnetic_Shoe),
             "config behaviour: magnetic shoe brake, emergency brake model"
             & " only, not active: out of the emergency brake model only");
      V1 := EBD_Speed (CFG.Default, Shoe, Model => M);
      C := CFG.Default;
      C.Supervision.Special_Brakes (SIn.Magnetic_Shoe) := SIn.No_Interface;
      V2 := EBD_Speed (C, None, Model => M);
      Check (V1 > Plain_V and then V2 = V1
             and then M.Emergency_Brakes (SIn.Magnetic_Shoe),
             "config behaviour: the magnetic shoe brake raises the EBD 1 km"
             & " before the SvL from" & Img (Natural (Plain_V)) & " to"
             & Img (Natural (V1)) & " cm/s when the TIU reports it active "
             & "(Emergency_Only), always without an interface");
      --  the regenerative brake, service brake model only: its status
      --  does not count for the emergency brake model
      C := CFG.Default;
      C.Supervision.Special_Brakes (SIn.Regenerative) := SIn.Service_Only;
      V3 := EBD_Speed (C, None, Model => M);
      Check (V3 = V1 and then M.Emergency_Brakes (SIn.Regenerative)
             and then not M.Service_Brakes (SIn.Regenerative),
             "config behaviour: regenerative brake, service brake model "
             & "only: always in the emergency brake model");

      --  3.12.1.3.3: a powerless section inhibits the regenerative brake
      --  when it needs the catenary
      V1 := EBD_Speed (CFG.Default, Regen, Areas => Powerless, Model => M);
      C := CFG.Default;
      C.Supervision.Regenerative_Needs_Catenary := False;
      V2 := EBD_Speed (C, Regen, Areas => Powerless, Model => M);
      V3 := EBD_Speed (C, Regen, Model => M);
      Check (V1 < V2 and then V2 = V3,
             "config behaviour: the regenerative brake needs the catenary:"
             & " a powerless section 30 m before the SvL lowers the EBD "
             & "from" & Img (Natural (V2)) & " to" & Img (Natural (V1))
             & " cm/s; not needed, nothing changes");

      --  3.13.2.2.6.4, 3.13.6.2.1.6: the additional brake allowed selects
      --  A_NVMAXREDADH1 when it is active
      C := CFG.Default;
      C.Supervision.Additional_Brake_Allowed := True;
      V1 := EBD_Speed (C, None, Additional => True, Model => M);
      Check (M.Redadh = 100 * 1_000,
             "config behaviour: additional brake allowed and active: "
             & "A_NVMAXREDADH1 (1 m/s²)");
      V1 := EBD_Speed (CFG.Default, None, Additional => True, Model => M);
      Check (M.Redadh = 100 * 700 and then V1 > 0,
             "config behaviour: not allowed: A_NVMAXREDADH2 (0.7 m/s²)");

      --  the bytes 28 to 31 of every format are reserved: written as 0,
      --  read and ignored (the image of an earlier encoder with 2000 and
      --  100 there stays valid and gives the same configuration)
      declare
         Img : CFG.Image_T := CFG.Encode (CFG.Default);
         CRC : Unsigned_32;
         Got : CFG.Config_T;
         OK  : Boolean;
      begin
         Check (Img (29 .. 32) = (0, 0, 0, 0),
                "config image: the reserved bytes 28 to 31 written as 0");
         Img (29 .. 32) := (16#D0#, 16#07#, 100, 0);
         CRC := CFG.CRC_32 (Img (1 .. 32));
         for K in 0 .. 3 loop
            Img (33 + K) := Byte (Shift_Right (CRC, 8 * K) and 16#FF#);
         end loop;
         CFG.Decode (Img, Got, OK);
         Check (OK and then Got = CFG.Default,
                "config image: the reserved bytes read and ignored, an "
                & "image with 2000 and 100 there accepted as the default");
      end;

      --  3.6.1.3.4: the antenna, the front end of the engine against
      --  the LRBG of a passage, and the PBD's antenna (3.11.11)
      for A in 1 .. 2 loop
         C := CFG.Default;
         C.Antenna_To_Cab_A := (if A = 1 then 300 else 1_000);
         C.Antenna_To_Cab_B := 2_500;
         EVC_Core.Initialise;
         EVC_Core.Configure (CFG.Encode (C));
         Start_Track;
         Add_Group (Group (10, 100));
         Run_To (20_000);
         Check (Pos.LRBG.Valid and then Pos.LRBG.X = 10_000
                and then Pos.Estimated_Front = 10_000 + C.Antenna_To_Cab_A
                and then SI.PBD_Inputs.Antenna
                           = EVC_PBD.Antenna_T (C.Antenna_To_Cab_A)
                and then Pos.Front_Offset (EVC_Distances.Minus) = 2_500,
                "config behaviour: the LRBG at 100 m, the front end at"
                & EVC_Distances.Cm_T'Image (Pos.Estimated_Front)
                & " cm with the antenna" & EVC_Distances.Cm_T'Image
                  (C.Antenna_To_Cab_A) & " cm from cab A");
      end loop;

      --  back to the default, for what follows
      EVC_Core.Initialise;
      EVC_Core.Configure (CFG.Encode (CFG.Default));
   end Scenario_Config_Behaviour;

   procedure Scenario_Config_Zones is
      C   : CFG.Config_T := CFG.Default;
      G   : constant CFG.Gamma_T := Gamma_Sample (False, False);
      Img : CFG.Max_Image_T;
      L   : Natural;
      D   : CFG.Decoded_T;
      X   : SIn.Train_Data_Extra_T;
      Z   : CFG.Zone_Offset_T;
      --  the offset of the zones' count byte
      Z0  : Natural;
      use type CFG.Zone_Table_T;
      use type CFG.Fixed_Train_T;

      --  the image of version 3 with Value at Offset (resealed) has
      --  status Want
      procedure Field (Offset : Natural; Value : Byte_Array;
                       Want   : CFG.Status_T; What : String)
      is
         I : Byte_Array := Img (1 .. L);
      begin
         I (Offset + 1 .. Offset + Value'Length) := Value;
         Check (Status_Of (Resealed_V2 (I, L)) = Want,
                "config zones: " & What & " "
                & CFG.Status_T'Image (Status_Of (Resealed_V2 (I, L))));
      end Field;
   begin
      C.Zones.Count := 2;
      C.Zones.Zones (1) := (First => 200, Last => 210, Offset_Min => 60,
                            Summer => CFG.EU_Summer);
      C.Zones.Zones (2) := (First => 300, Last => 300, Offset_Min => -300,
                            Summer => CFG.No_Summer);
      CFG.Encode_V3 (C, CFG.No_Gamma, Img, L);
      D := CFG.Decoded (Img (1 .. L));
      Check (L = 38 + CFG.Zone_Image_Length
             and then Img (1 .. 8) = (16#45#, 16#56#, 16#43#, 16#46#,
                                      3, 0, Byte (L), 0)
             and then D.Status = CFG.Accepted and then D.Config = C,
             "config zones: an image of version 3 of a lambda train, the "
             & "zones between the train and the CRC, gives the "
             & "configuration back");
      Z0 := L - 4 - CFG.Zone_Image_Length;
      Check (Img (Z0 + 1 .. Z0 + 15)
               = (2, 200, 0, 210, 0, 12, 3, 1, 44, 1, 44, 1, 164, 1, 0),
             "config zones: the count, then NID_C first and last, the "
             & "offset + 720 min and the rule of each zone");
      Check (File_Bytes ("test/config/zones_v3.img")
               = Byte_Array (Img (1 .. L)),
             "config zones: test/config/zones_v3.img (test/tools/"
             & "evc_config.py of test/config/zones_v3.toml) is the "
             & "kernel's image of version 3 of these zones");
      Field (Z0, (1 => 9), CFG.Bad_Field, "more than 8 zones refused");
      Field (Z0 + 3, (100, 0), CFG.Bad_Field,
             "a zone ending before its start refused");
      Field (Z0 + 3, (0, 4), CFG.Bad_Field, "NID_C 1024 refused");
      Field (Z0 + 5, (25, 6), CFG.Bad_Field,
             "an offset beyond UTC+14:00 refused");
      Field (Z0 + 7, (1 => 2), CFG.Bad_Field, "an unknown rule refused");
      Field (Z0, (1 => 0), CFG.Accepted, "no zone accepted");

      CFG.Encode_V2 (C, CFG.No_Gamma, Img, L);
      D := CFG.Decoded (Img (1 .. L));
      Check (L = 38 and then D.Status = CFG.Accepted
             and then D.Config.Zones = CFG.No_Zones
             and then D.Config.Train = C.Train,
             "config zones: an image of version 2 has no zone");

      C.Train.Model := SIn.Gamma;
      CFG.Encode_V3 (C, G, Img, L);
      D := CFG.Decoded (Img (1 .. L));
      CFG.Load (Img (1 .. L));
      CFG.Gamma_Extra (X);
      Check (D.Status = CFG.Accepted and then D.Config = C
             and then CFG.Current = C and then X = G.Extra,
             "config zones: a gamma train of version 3 loads its train "
             & "and its zones");
      CFG.Load (CFG.Encode (CFG.Default));

      --  the EU summer time of 2026 (29 March, 25 October) and of the
      --  leap year 2024 (31 March), at 01:00 UTC, seconds since 2000
      Check (not CFG.EU_Summer_Time (828_061_199)
             and then CFG.EU_Summer_Time (828_061_200)
             and then CFG.EU_Summer_Time (846_205_199)
             and then not CFG.EU_Summer_Time (846_205_200)
             and then not CFG.EU_Summer_Time (765_161_999)
             and then CFG.EU_Summer_Time (765_162_000)
             and then not CFG.EU_Summer_Time (0)
             and then not CFG.EU_Summer_Time (Unsigned_32'Last),
             "config zones: the EU summer time from the last Sunday of "
             & "March to the last Sunday of October at 01:00 UTC");
      Z := CFG.Zone_Offset (C.Zones, 210, 836_179_200);
      Check (Z.Found and then Z.Minutes = 120
             and then CFG.Zone_Offset (C.Zones, 300, 836_179_200).Minutes
                      = -300
             and then not CFG.Zone_Offset (C.Zones, 211, 836_179_200).Found,
             "config zones: the offset of the zone of a NID_C on 1 July "
             & "2026, the summer time added by the EU rule only");
   end Scenario_Config_Zones;

   procedure Scenario_Config_Traction is
      C   : CFG.Config_T := CFG.Default;
      Img : CFG.Max_Image_T;
      L   : Natural;
      D   : CFG.Decoded_T;
   begin
      C.Train.T_Traction_Cut_Off := 2_500;
      CFG.Encode_V4 (C, CFG.No_Gamma, Img, L);
      D := CFG.Decoded (Img (1 .. L));
      Check (L = CFG.Min_Image_V4_Length and then Img (5) = 4
             and then Img (L - 5) = 196 and then Img (L - 4) = 9
             and then D.Status = CFG.Accepted
             and then D.Config.Train.T_Traction_Cut_Off = 2_500
             and then D.Config = C,
             "config traction: an image of version 4 carries the traction "
             & "cut-off time, a u16 in ms after the zones (3.13.2.2.2.1, "
             & "3.18.3.2 c)), and gives the configuration back");
      Check (File_Bytes ("test/config/traction_v4.img")
               = Byte_Array (Img (1 .. L)),
             "config traction: test/config/traction_v4.img (test/tools/"
             & "evc_config.py of test/config/traction_v4.toml) is the "
             & "kernel's image of version 4 of this time");
      declare
         I : Byte_Array := Img (1 .. L);
      begin
         I (L - 5 .. L - 4) := (17, 39);
         Check (Status_Of (Resealed_V2 (I, L)) = CFG.Bad_Field,
                "config traction: 10001 ms refused (at most "
                & "Max_Traction_Cut_Off_Ms)");
      end;
      CFG.Load (Img (1 .. L));
      Check (CFG.Current.Train.T_Traction_Cut_Off = 2_500,
             "config traction: loaded, the train's traction cut-off time");
      CFG.Encode_V3 (C, CFG.No_Gamma, Img, L);
      D := CFG.Decoded (Img (1 .. L));
      Check (D.Status = CFG.Accepted
             and then D.Config.Train.T_Traction_Cut_Off = 1_000,
             "config traction: an image of version 3 still accepted, the "
             & "default 1 s");
      CFG.Load (CFG.Encode (CFG.Default));
   end Scenario_Config_Traction;

   --  The sets of test/config/sets_v5.toml
   function Sample_Sets return CFG.Train_Set_Table_T is
      T : CFG.Train_Set_Table_T := CFG.No_Train_Sets;
   begin
      T.Count := 2;
      T.Sets (1) :=
        (Configuration => 5,
         Driver_Key    => False,
         Data          =>
           (Name             => "Freight 600 m   ",
            Name_Length      => 13,
            Length_M         => 600,
            Brake_Percentage => 80,
            Max_Speed_Kmh    => 100,
            Cant_Deficiency  => 0,
            Other            => 2,
            Axle_Load        => 6,
            Airtight         => 0,
            Loading_Gauge    => 2));
      T.Sets (2) :=
        (Configuration => CFG.No_Configuration,
         Driver_Key    => True,
         Data          => CFG.Default_Train_Types (2));
      return T;
   end Sample_Sets;

   procedure Scenario_Config_Sets is
      C   : CFG.Config_T := CFG.Default;
      T   : constant CFG.Train_Set_Table_T := Sample_Sets;
      Img : CFG.Max_Image_T;
      L   : Natural;
      D   : CFG.Decoded_T;
   begin
      C.Train.T_Traction_Cut_Off := 2_500;
      CFG.Encode_V5 (C, CFG.No_Gamma, T, Img, L);
      D := CFG.Decoded (Img (1 .. L));
      Check (L = CFG.Min_Image_V5_Length and then Img (5) = 5
             and then Img (L - 236) = 2 and then Img (L - 235) = 5
             and then Img (L - 206) = 255
             and then D.Status = CFG.Accepted and then D.Config = C,
             "config sets: an image of version 5 carries the Train Data "
             & "sets after the traction cut-off time (SUBSET-034 2.6.4.1) "
             & "and gives the configuration back");
      Check (File_Bytes ("test/config/sets_v5.img")
               = Byte_Array (Img (1 .. L)),
             "config sets: test/config/sets_v5.img (test/tools/"
             & "evc_config.py of test/config/sets_v5.toml) is the "
             & "kernel's image of version 5 of these sets");
      declare
         I : Byte_Array := Img (1 .. L);
      begin
         --  the second set given the configuration 5 too
         I (L - 206) := 5;
         Check (Status_Of (Resealed_V2 (I, L)) = CFG.Bad_Field,
                "config sets: a configuration number given to two sets "
                & "refused");
         I (L - 206) := 255;
         --  the first set's maximum speed 601 km/h
         I (L - 213 .. L - 212) := (89, 2);
         Check (Status_Of (Resealed_V2 (I, L)) = CFG.Bad_Field,
                "config sets: a set's maximum speed above 600 km/h "
                & "refused (A.3.11)");
         I (L - 213 .. L - 212) := (100, 0);
         I (L - 236) := 9;
         Check (Status_Of (Resealed_V2 (I, L)) = CFG.Bad_Field,
                "config sets: more than 8 sets refused");
         I (L - 236) := 2;
         I (L - 232) := 0;
         Check (Status_Of (Resealed_V2 (I, L)) = CFG.Bad_Field,
                "config sets: a name with a control character refused");
      end;
      CFG.Load (Img (1 .. L));
      Check (CFG.Train_Set_Count = 2
             and then CFG.Set_Of_Configuration (5) = 1
             and then CFG.Set_Of_Configuration (4) = 0
             and then CFG.Set_Of_Configuration (CFG.No_Configuration) = 0
             and then CFG."=" (CFG.Train_Set (1), T.Sets (1))
             and then CFG."=" (CFG.Train_Set (2), T.Sets (2))
             and then CFG.Current.Train.T_Traction_Cut_Off = 2_500,
             "config sets: loaded, the set of configuration 5 found by "
             & "its number, none for configuration 4 (SUBSET-034 2.6.4.4)");
      CFG.Encode_V4 (C, CFG.No_Gamma, Img, L);
      CFG.Load (Img (1 .. L));
      Check (CFG.Last_Status = CFG.Accepted and then CFG.Train_Set_Count = 0,
             "config sets: an image of version 4 still accepted, no set");
      --  a gamma train with the sets: its model data (3.13.2.2.3) read
      --  between the train's fixed part and the zones, the traction
      --  cut-off time and the sets
      declare
         G : constant CFG.Gamma_T := Gamma_Sample (False, False);
         X : SIn.Train_Data_Extra_T;
         M : SIn.Train_Data_T;
      begin
         C.Train.Model := SIn.Gamma;
         CFG.Encode_V5 (C, G, T, Img, L);
         D := CFG.Decoded (Img (1 .. L));
         EVC_Core.Initialise;
         EVC_Core.Configure (Img (1 .. L));
         CFG.Gamma_Extra (X);
         CFG.Gamma_Models (M);
         Check (D.Status = CFG.Accepted and then D.Config = C
                and then CFG.Train_Set_Count = 2
                and then X = G.Extra
                and then M.A_Brake_Emergency = G.A_Brake_Emergency
                and then M.A_Brake_Service = G.A_Brake_Service
                and then M.A_Brake_Normal = G.A_Brake_Normal
                and then M.T_Brake_Emergency = G.T_Brake_Emergency
                and then M.T_Brake_Service = G.T_Brake_Service,
                "config sets: the gamma train of an image of version 5 "
                & "loaded is the one encoded (3.13.2.2.3, 3.18.3.2 c)), "
                & "got " & CFG.Status_T'Image (D.Status) & " "
                & Boolean'Image (X = G.Extra));
         EVC_Core.Configure (CFG.Encode (CFG.Default));
      end;
      CFG.Load (CFG.Encode (CFG.Default));
   end Scenario_Config_Sets;

   --  3.4.5.1.6: the Euroloop antenna of the image of format version 6
   --  (the user's decision B6085: a configuration item of its own), 23 m
   --  from cab A and 5 m from cab B; an image of version 5 the balise
   --  antenna's
   procedure Scenario_Config_Loop is
      C   : CFG.Config_T := CFG.Default;
      T   : constant CFG.Train_Set_Table_T := Sample_Sets;
      Img : CFG.Max_Image_T;
      L   : Natural;
      D   : CFG.Decoded_T;
   begin
      C.Train.T_Traction_Cut_Off := 2_500;
      C.Loop_Own := True;
      C.Loop_To_Cab_A := 2_300;
      C.Loop_To_Cab_B := 500;
      CFG.Encode_V6 (C, CFG.No_Gamma, T, Img, L);
      D := CFG.Decoded (Img (1 .. L));
      Check (L = CFG.Min_Image_V6_Length and then Img (5) = 6
             and then Img (L - 11 .. L - 4) = (16#FC#, 16#08#, 0, 0,
                                               16#F4#, 16#01#, 0, 0)
             and then D.Status = CFG.Accepted and then D.Config = C,
             "config loop: an image of version 6 carries the loop antenna "
             & "after the Train Data sets and gives the configuration "
             & "back, got " & CFG.Status_T'Image (D.Status));
      Check (File_Bytes ("test/config/loop_v6.img")
               = Byte_Array (Img (1 .. L)),
             "config loop: test/config/loop_v6.img (test/tools/"
             & "evc_config.py of test/config/loop_v6.toml) is the "
             & "kernel's image of version 6 of this loop antenna");
      CFG.Load (Img (1 .. L));
      Check (CFG.Last_Status = CFG.Accepted
             and then CFG.Loop_To_Front (EVC_Distances.Plus) = 2_300
             and then CFG.Loop_To_Front (EVC_Distances.Minus) = 500
             and then CFG.Train_Set_Count = 2
             and then CFG.Current.Train.T_Traction_Cut_Off = 2_500,
             "config loop: loaded, the loop antenna 23 m from the front "
             & "end at cab A, 5 m at cab B (3.4.5.1.6), the sets and the "
             & "traction cut-off time kept");
      declare
         I : Byte_Array := Img (1 .. L);
      begin
         --  the loop antenna to cab A 100001 cm
         I (L - 11 .. L - 8) := (16#A1#, 16#86#, 1, 0);
         Check (Status_Of (Resealed_V2 (I, L)) = CFG.Bad_Field,
                "config loop: a loop antenna to cab A above 1 km refused");
         I (L - 11 .. L - 8) := (16#FC#, 16#08#, 0, 0);
         I (L - 7 .. L - 4) := (16#A1#, 16#86#, 1, 0);
         Check (Status_Of (Resealed_V2 (I, L)) = CFG.Bad_Field,
                "config loop: a loop antenna to cab B above 1 km refused");
         I (L - 7 .. L - 4) := (16#F4#, 16#01#, 0, 0);
         --  the length one short of version 6
         I (7) := Byte ((L - 1) mod 256);
         I (8) := Byte ((L - 1) / 256);
         Check (Status_Of (Resealed_V2 (I (1 .. L - 1), L - 1))
                  = CFG.Bad_Length,
                "config loop: an image of version 6 cut short refused, "
                & "bad length");
         Check (Status_Of (Img (1 .. L - 1)) = CFG.Truncated,
                "config loop: an image of version 6 one byte short of its "
                & "length refused, truncated");
      end;
      --  an image of version 5: the balise antenna's
      C.Antenna_To_Cab_A := 400;
      C.Antenna_To_Cab_B := 1_600;
      CFG.Encode_V5 (C, CFG.No_Gamma, T, Img, L);
      CFG.Load (Img (1 .. L));
      Check (CFG.Last_Status = CFG.Accepted
             and then not CFG.Current.Loop_Own
             and then CFG.Loop_To_Front (EVC_Distances.Plus) = 400
             and then CFG.Loop_To_Front (EVC_Distances.Minus) = 1_600
             and then CFG.Train_Set_Count = 2,
             "config loop: an image of version 5 has no loop antenna of "
             & "its own, the balise antenna's taken");
      CFG.Load (CFG.Encode (CFG.Default));
   end Scenario_Config_Loop;

   --  3.13.2.2.9.1.2: the image of format version 7 carries a set of
   --  Kdry_rst and Kwet_rst for the model of each combination of special
   --  brakes (Rst_Image_Length bytes after the brake times by
   --  combination), each factor its own (Kdry 900 + 10 * combination +
   --  M_NVEBCL, Kwet 800 + combination + step); a load gives each set
   --  back. The image of version 6 of the same train, and an image of
   --  version 7 whose models are not by combination, give the one set for
   --  every combination
   procedure Scenario_Config_Brake_Factors is
      use type SIn.Combination_Rst_T;
      use type SIn.Kdry_T;
      use type SIn.Factor_Steps_T;
      use type SIn.Combination_Curves_T;
      C     : CFG.Config_T := CFG.Default;
      G     : CFG.Gamma_T := Gamma_Sample (False, True);
      Img   : CFG.Max_Image_T;
      L, L6 : Natural;
      X     : SIn.Train_Data_Extra_T;
   begin
      C.Train.Model := SIn.Gamma;
      C.Loop_Own := True;
      C.Loop_To_Cab_A := 2_300;
      C.Loop_To_Cab_B := 500;
      G.Extra.Rst_By_Combination := True;
      for Comb in SIn.Brake_Combination_T loop
         for EBCL in 0 .. 9 loop
            for K in 1 .. SIn.Max_Curve_Steps loop
               G.Extra.Rst_Combination (Comb).Kdry (EBCL) (K) :=
                 900 + 10 * Comb + EBCL;
            end loop;
         end loop;
         for K in 1 .. SIn.Max_Curve_Steps loop
            G.Extra.Rst_Combination (Comb).Kwet (K) := 800 + Comb + K;
         end loop;
      end loop;
      CFG.Encode_V6 (C, G, CFG.No_Train_Sets, Img, L6);
      CFG.Encode_V7 (C, G, CFG.No_Train_Sets, Img, L);
      Check (L = L6 + CFG.Rst_Image_Length and then Img (5) = 7
             and then Status_Of (Img (1 .. L)) = CFG.Accepted,
             "config brake factors: an image of version 7 of a gamma train "
             & "by combination," & Natural'Image (L) & " bytes, the sets "
             & "of 1408 bytes beyond version 6, accepted, got "
             & CFG.Status_T'Image (Status_Of (Img (1 .. L))));
      Check (File_Bytes ("test/config/brake_factors_v7.img")
               = Byte_Array (Img (1 .. L)),
             "config brake factors: test/config/brake_factors_v7.img "
             & "(test/tools/evc_config.py of test/config/"
             & "brake_factors_v7.toml) is the kernel's image of version 7");
      CFG.Load (Img (1 .. L));
      CFG.Gamma_Extra (X);
      Check (CFG.Last_Status = CFG.Accepted and then X.Rst_By_Combination
             and then X.Rst_Combination = G.Extra.Rst_Combination
             and then X.Kdry_Rst = G.Extra.Kdry_Rst
             and then X.Kwet_Rst = G.Extra.Kwet_Rst
             and then X.A_Emergency_Combination
                        = G.Extra.A_Emergency_Combination,
             "config brake factors: loaded, the set of each combination "
             & "given back, the models by combination and the one set "
             & "kept");
      declare
         I : Byte_Array := Img (1 .. L);
      begin
         --  Kwet_rst of step 8 of combination 7, the last factor before
         --  the zones, 2.001
         I (L - 305 .. L - 304) := (16#D1#, 16#07#);
         Check (Status_Of (Resealed_V2 (I, L)) = CFG.Bad_Field,
                "config brake factors: a Kwet_rst of 2.001 in the set of "
                & "combination 7 refused");
         I (L - 305 .. L - 304) := (16#D0#, 16#07#);
         Check (Status_Of (Resealed_V2 (I, L)) = CFG.Accepted,
                "config brake factors: a Kwet_rst of 2.000 accepted");
      end;
      --  the image of version 6 of the same train: one set
      CFG.Encode_V6 (C, G, CFG.No_Train_Sets, Img, L6);
      CFG.Load (Img (1 .. L6));
      CFG.Gamma_Extra (X);
      Check (CFG.Last_Status = CFG.Accepted and then X.By_Combination
             and then not X.Rst_By_Combination
             and then X.Kdry_Rst = G.Extra.Kdry_Rst,
             "config brake factors: an image of version 6 with the models "
             & "by combination reads as before, one set for every "
             & "combination");
      --  version 7, the models not by combination: no sets
      G.Extra.By_Combination := False;
      CFG.Encode_V6 (C, G, CFG.No_Train_Sets, Img, L6);
      CFG.Encode_V7 (C, G, CFG.No_Train_Sets, Img, L);
      CFG.Load (Img (1 .. L));
      CFG.Gamma_Extra (X);
      Check (L = L6 and then CFG.Last_Status = CFG.Accepted
             and then not X.By_Combination
             and then not X.Rst_By_Combination,
             "config brake factors: an image of version 7 without models "
             & "by combination has no sets, one set for the one model");
      CFG.Load (CFG.Encode (CFG.Default));
   end Scenario_Config_Brake_Factors;

   --  The data of a train of the conversion model of the sample
   --  test/config/lambda_v8.toml: Kn+ of two steps, Kn- 2 m/s², the
   --  normal service sets with A_SB01 0.6 and A_SB12 0.8 m/s²
   function Lambda_Sample return CFG.Gamma_T is
      G : CFG.Gamma_T := CFG.No_Gamma;
   begin
      G.Extra.Kn_Plus := (Count => 2,
                          Steps => (1 => (2_778, 1_000), 2 => (5_556, 900),
                                    others => (0, 0)));
      G.Extra.Kn_Minus := Curve (1, 0, 2_000);
      G.Extra.A_SB01 := 600;
      G.Extra.A_SB12 := 800;
      G.Extra.Normal_Service_G :=
        (Curve (1, 0, 500), Curve (1, 0, 550),
         (Count => 2, Steps => (1 => (1_000, 620), 2 => (2_000, 600),
                                others => (0, 0))));
      G.Extra.Normal_Service_P :=
        (Curve (1, 0, 700), Curve (1, 0, 750), Curve (1, 0, 800));
      return G;
   end Lambda_Sample;

   --  3.13.2.2.3.1.9, 3.13.2.2.9.2.1: the image of format version 8
   --  carries Kn+, Kn- and the normal service sets of a train of the
   --  conversion model (53 bytes of the sample after its special
   --  brakes), a load gives them back; a field out of its range or the
   --  three bytes missing refuse it; a lambda image of version 7 gives
   --  none of them; a gamma image of version 8 is the one of version 7
   procedure Scenario_Config_Lambda_Image is
      use type SIn.Normal_Service_Set_T;
      C     : CFG.Config_T := CFG.Default;
      G     : constant CFG.Gamma_T := Lambda_Sample;
      Img   : CFG.Max_Image_T;
      L, L7 : Natural;
      X     : SIn.Train_Data_Extra_T;
   begin
      C.Train.T_Traction_Cut_Off := 2_500;
      C.Loop_Own := True;
      C.Loop_To_Cab_A := 2_300;
      C.Loop_To_Cab_B := 500;
      CFG.Encode_V7 (C, G, Sample_Sets, Img, L7);
      CFG.Encode_V8 (C, G, Sample_Sets, Img, L);
      Check (L = L7 + 53 and then Img (5) = 8
             and then CFG.Decoded (Img (1 .. L)).Status = CFG.Accepted
             and then CFG.Decoded (Img (1 .. L)).Config = C,
             "config lambda: an image of version 8 of a lambda train,"
             & Natural'Image (L) & " bytes, 53 beyond version 7, accepted "
             & "with its configuration, got " & CFG.Status_T'Image
               (Status_Of (Img (1 .. L))));
      Check (File_Bytes ("test/config/lambda_v8.img")
               = Byte_Array (Img (1 .. L)),
             "config lambda: test/config/lambda_v8.img (test/tools/"
             & "evc_config.py of test/config/lambda_v8.toml) is the "
             & "kernel's image of version 8");
      CFG.Load (Img (1 .. L));
      CFG.Lambda_Extra (X);
      Check (CFG.Last_Status = CFG.Accepted
             and then X.Kn_Plus = G.Extra.Kn_Plus
             and then X.Kn_Minus = G.Extra.Kn_Minus
             and then X.A_SB01 = 600 and then X.A_SB12 = 800
             and then X.Normal_Service_G = G.Extra.Normal_Service_G
             and then X.Normal_Service_P = G.Extra.Normal_Service_P
             and then CFG.Train_Set_Count = 2
             and then CFG.Loop_To_Front (EVC_Distances.Plus) = 2_300,
             "config lambda: loaded, Kn+, Kn- and the normal service sets "
             & "given back (3.13.2.2.3.1.9, 3.13.2.2.9.2.1), the sets and "
             & "the loop antenna kept");
      declare
         I : Byte_Array := Img (1 .. L);
      begin
         --  the count of Kn- (offset 43, after the 9 bytes of Kn+) 9
         I (44) := 9;
         Check (Status_Of (Resealed_V2 (I, L)) = CFG.Bad_Field,
                "config lambda: Kn- of 9 steps refused");
         I (44) := 1;
         --  the flag of the normal service sets 2
         I (49) := 2;
         Check (Status_Of (Resealed_V2 (I, L)) = CFG.Bad_Field,
                "config lambda: a flag of the normal service sets of 2 "
                & "refused");
      end;
      --  3.13.2.2.9.2.1, 3.13.2.2.9.2.2: Kn+ and Kn- in the range from 0
      --  to 10 m/s2, up to eight steps (the capability of five, 8 >= 5)
      declare
         K  : CFG.Gamma_T := Lambda_Sample;
         KI : CFG.Max_Image_T;
         LK : Natural;
         function Kn_Status return CFG.Status_T is
         begin
            CFG.Encode_V8 (C, K, Sample_Sets, KI, LK);
            return Status_Of (KI (1 .. LK));
         end Kn_Status;
      begin
         K.Extra.Kn_Plus :=
           (Count => 5,
            Steps => (1 => (0, 10_000), 2 => (1_000, 0), 3 => (2_000, 500),
                      4 => (3_000, 9_999), 5 => (4_000, 10_000),
                      others => (0, 0)));
         Check (Kn_Status = CFG.Accepted,
                "config lambda: Kn+ of five steps up to 10 m/s2 accepted, got "
                & CFG.Status_T'Image (Kn_Status));
         K.Extra.Kn_Plus.Count := 6;
         K.Extra.Kn_Plus.Steps (6) := (5_000, 1_000);
         Check (Kn_Status = CFG.Accepted,
                "config lambda: Kn+ of six steps accepted (3.13.2.2.9.2.2), "
                & "got " & CFG.Status_T'Image (Kn_Status));
         K := Lambda_Sample;
         K.Extra.Kn_Minus.Steps (1).Decel := 10_001;
         Check (Kn_Status = CFG.Bad_Field,
                "config lambda: Kn- above 10 m/s2 refused (3.13.2.2.9.2.1), "
                & "got " & CFG.Status_T'Image (Kn_Status));
         K := Lambda_Sample;
         K.Extra.Kn_Plus.Steps (K.Extra.Kn_Plus.Count).Decel := 10_001;
         Check (Kn_Status = CFG.Bad_Field,
                "config lambda: Kn+ above 10 m/s2 in its last step refused "
                & "(3.13.2.2.9.2.1), got " & CFG.Status_T'Image (Kn_Status));
      end;
      --  the lambda image of version 7 relabelled 8: the three bytes
      --  missing
      CFG.Encode_V7 (C, G, Sample_Sets, Img, L7);
      declare
         I : Byte_Array := Img (1 .. L7);
      begin
         I (5) := 8;
         Check (Status_Of (Resealed_V2 (I, L7)) = CFG.Bad_Length,
                "config lambda: an image of version 8 without the data of "
                & "its lambda train refused, bad length");
      end;
      CFG.Load (Img (1 .. L7));
      X := (others => <>);
      CFG.Lambda_Extra (X);
      Check (CFG.Last_Status = CFG.Accepted and then L7 = CFG.Min_Image_V7_Length
             and then X = (others => <>),
             "config lambda: an image of version 7 of a lambda train reads "
             & "as before, without Kn or normal service sets");
      --  a gamma train: version 8 is version 7 but the version
      declare
         GG : constant CFG.Gamma_T := Gamma_Sample (True, True);
         I7 : CFG.Max_Image_T;
         Y  : SIn.Train_Data_Extra_T;
      begin
         C.Train.Model := SIn.Gamma;
         CFG.Encode_V7 (C, GG, Sample_Sets, I7, L7);
         CFG.Load (I7 (1 .. L7));
         CFG.Gamma_Extra (Y);
         CFG.Encode_V8 (C, GG, Sample_Sets, Img, L);
         CFG.Load (Img (1 .. L));
         CFG.Gamma_Extra (X);
         Check (X = Y and then X.Rst_By_Combination
                and then X.Kn_Minus = GG.Extra.Kn_Minus,
                "config lambda: the gamma train of version 8 is the one "
                & "of version 7");
         Y := X;
         CFG.Lambda_Extra (Y);
         Check (L = L7 and then Img (6 .. L - 4) = I7 (6 .. L7 - 4)
                and then CFG.Last_Status = CFG.Accepted and then Y = X,
                "config lambda: the image of version 8 of a gamma train is "
                & "the one of version 7 but the version, its data given "
                & "back as before, none taken as a lambda train's");
      end;
      --  3.13.2.2.9.2.1, 3.13.2.2.9.2.2: the range and the steps of Kn+
      --  and Kn- are the same for a gamma train, in every format version that carries it
      declare
         type Versions_T is array (1 .. 4) of Natural;
         Versions : constant Versions_T := (2, 4, 7, 8);
         K  : CFG.Gamma_T;
         KI : CFG.Max_Image_T;
         LK : Natural;
         function Kn_Status (V : Natural) return CFG.Status_T is
         begin
            case V is
               when 2 => CFG.Encode_V2 (C, K, KI, LK);
               when 4 => CFG.Encode_V4 (C, K, KI, LK);
               when 7 => CFG.Encode_V7 (C, K, Sample_Sets, KI, LK);
               when others => CFG.Encode_V8 (C, K, Sample_Sets, KI, LK);
            end case;
            return Status_Of (KI (1 .. LK));
         end Kn_Status;
      begin
         C.Train.Model := SIn.Gamma;
         for V of Versions loop
            K := Gamma_Sample (True, True, 5);
            K.Extra.Kn_Plus.Steps (5).Decel := 10_000;
            Check (Kn_Status (V) = CFG.Accepted,
                   "config lambda: a gamma train's Kn+ of five steps up to "
                   & "10 m/s2 accepted, version" & Natural'Image (V)
                   & ", got " & CFG.Status_T'Image (Kn_Status (V)));
            K.Extra.Kn_Plus.Count := 6;
            K.Extra.Kn_Plus.Steps (6) := (3_000, 100);
            Check (Kn_Status (V) = CFG.Accepted,
                   "config lambda: a gamma train's Kn+ of six steps accepted "
                   & "(3.13.2.2.9.2.2), version" & Natural'Image (V)
                   & ", got " & CFG.Status_T'Image (Kn_Status (V)));
            K := Gamma_Sample (True, True, 5);
            K.Extra.Kn_Minus.Steps (3).Decel := 10_001;
            Check (Kn_Status (V) = CFG.Bad_Field,
                   "config lambda: a gamma train's Kn- above 10 m/s2 refused "
                   & "(3.13.2.2.9.2.1), version" & Natural'Image (V)
                   & ", got " & CFG.Status_T'Image (Kn_Status (V)));
         end loop;
      end;
      CFG.Load (CFG.Encode (CFG.Default));
   end Scenario_Config_Lambda_Image;

   --  3.13.8.5.2, 3.13.9.3.5.4, 3.13.6.4.3: the guidance curve of a train
   --  of the conversion model (200 %, 100 km/h, -50 per mille before an
   --  EOA) from an image of version 8 with the normal service models
   --  0.6 m/s² and Kn- 2 m/s²: the driver's Train Data give the snapshot
   --  the image's data (EVC_Stored_Information.Build_Train), the
   --  Permitted limit is the GUI's where that is the nearer one, and Kn-
   --  moves it by the deceleration Kn- x 50 / 1000 = 0.1 m/s². Controls:
   --  the same train of an image of version 7, and with Q_NVGUIPERM 0:
   --  no guidance curve, the limit of the SBI
   procedure Scenario_Config_Lambda_GUI is
      EOA_M : constant := 7_000;
      V     : constant SIn.Speed_Cms_T := Cms (100.0);

      --  The metres before the EOA where the Overspeed of the train at V
      --  begins, from the snapshot's Extra.Train X, with or without GUI
      function P_Of (X : SIn.Train_Data_Extra_T; GUI : Boolean)
        return Integer
      is
         S : SIn.Snapshot_T := Base_Snapshot;

         function Over (D : Integer) return Boolean is
         begin
            Place (S, Integer_64 (EOA_M - D) * 100, V, 0);
            Sup_Start (S);
            for K in 1 .. 3 loop
               Sup_Cycle;
            end loop;
            return Speed_Frame.Status >= 2;
         end Over;

         Lo : Integer := 0;
         Hi : Integer := 6_000;
      begin
         S.Train_Data.Brake_Percentage := 200;
         S.Train_Data.Max_Speed := Cms (160.0);
         S.Extra.Train := X;
         S.National.Q_NVGUIPERM := GUI;
         S.Gradients := (Count => 1, Segments => (1 => (0, -50),
                                                 others => (0, 0)),
                         others => <>);
         Give_MA (S, EOA_M);
         if Over (Hi) or else not Over (Lo) then
            return -1;
         end if;
         while Hi - Lo > 1 loop
            if Over ((Lo + Hi) / 2) then
               Lo := (Lo + Hi) / 2;
            else
               Hi := (Lo + Hi) / 2;
            end if;
         end loop;
         return Lo;
      end P_Of;

      --  The image of version 8 (else 7) of the lambda train with Kn- of
      --  Kn_Minus mm/s² loaded in No Power, the driver's Train Data in
      --  Stand By (200 m, 200 %, 160 km/h): the snapshot's Extra.Train
      function Extra_Of (V8 : Boolean; Kn_Minus : Natural)
        return SIn.Train_Data_Extra_T
      is
         C   : constant CFG.Config_T := CFG.Default;
         G   : CFG.Gamma_T := CFG.No_Gamma;
         Img : CFG.Max_Image_T;
         L   : Natural;
      begin
         G.Extra.Kn_Minus := Curve (1, 0, Kn_Minus);
         G.Extra.Normal_Service_G := (others => Curve (1, 0, 600));
         G.Extra.Normal_Service_P := (others => Curve (1, 0, 600));
         if V8 then
            CFG.Encode_V8 (C, G, CFG.No_Train_Sets, Img, L);
         else
            CFG.Encode_V7 (C, G, CFG.No_Train_Sets, Img, L);
         end if;
         EVC_Core.Initialise;
         EVC_Core.Configure (Img (1 .. L));
         EVC_Test_Modes.Start_E4;
         Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                            (0, 4, 49, 50, 51, 52)));
         Stand_X (100);
         Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                            Byte_Array'(1 => 2) & U16 (200) & U16 (200)
                            & U16 (160) & Byte_Array'(1 => 2) & U16 (4)
                            & Byte_Array'(0, 0, 1)));
         Stand_X (200);
         Check (CFG.Last_Status = CFG.Accepted
                and then EVC_Train_Data.Valid
                and then SI.Current.Train_Data.Model = SIn.Lambda
                and then SI.Current.Train_Data.Brake_Percentage = 200
                and then SI.Current.Extra.Train
                  = (if V8 then G.Extra else (others => <>)),
                "lambda GUI: the snapshot of a lambda train of an image of "
                & "version" & (if V8 then " 8" else " 7") & " has "
                & (if V8 then "the image's Kn- and normal service sets"
                   else "no Kn and no normal service sets")
                & " (3.18.3.2 c), 3.13.6.4.2 b), e))");
         return SI.Current.Extra.Train;
      end Extra_Of;

      X2, X0, X7         : SIn.Train_Data_Extra_T;
      P2, P0, P7, P2_Off : Integer;
      Model              : EVC_Braking.Model_T;
      A2, A0             : LF;
   begin
      X2 := Extra_Of (True, 2_000);
      X0 := Extra_Of (True, 0);
      X7 := Extra_Of (False, 2_000);
      declare
         S : SIn.Snapshot_T := Base_Snapshot;
      begin
         S.Extra.Train := X2;
         EVC_Braking.Build (S, (others => False), False, Model);
         Check (Model.Valid and then Model.Has_Normal,
                "lambda GUI: the braking model of the lambda train of "
                & "version 8 has its normal service model (3.13.6.4.2 b))");
      end;
      P2 := P_Of (X2, True);
      P0 := P_Of (X0, True);
      P7 := P_Of (X7, True);
      P2_Off := P_Of (X2, False);
      --  3.13.9.3.5.4: dP = dGUI = V² / (2 A_normal_service), the
      --  deceleration of the GUI from its distance
      A2 := (27.7778 ** 2) / (2.0 * LF (Integer'Max (P2, 1)));
      A0 := (27.7778 ** 2) / (2.0 * LF (Integer'Max (P0, 1)));
      Check (P7 > 0 and then P2_Off = P7 and then P2 > P7 and then P0 > P2
             and then abs (A2 - A0 - 0.1) <= 0.005,
             "lambda GUI: the Permitted limit at 100 km/h" & P2'Image
             & " m before the EOA with Kn- 2 m/s2," & P0'Image
             & " m with Kn- 0 (the GUI's deceleration" & Img_LF (A2 - A0)
             & " m/s2 more, Kn- x 50 / 1000), the SBI's" & P7'Image
             & " m from an image of version 7 and" & P2_Off'Image
             & " m with Q_NVGUIPERM 0 (3.13.8.5.2, 3.13.9.3.5.4, "
             & "3.13.6.4.3)");
      CFG.Load (CFG.Encode (CFG.Default));
   end Scenario_Config_Lambda_GUI;

   --  3.13.2.2.9.2.2 read as a capability ("it shall be possible to
   --  define up to five steps", 8 >= 5, as 3.13.2.2.3.1.2 for the
   --  deceleration models): Kn+ and Kn- of six to eight steps loaded
   --  from the image of a lambda train (version 8) and of a gamma train
   --  (versions 2 and 8), the braking model the supervision builds from
   --  them takes the last step's value at a speed in it and the one
   --  before below it. Controls: a step above 10 m/s2 refused
   --  (3.13.2.2.9.2.1); a ninth step cannot be written (the count byte is
   --  read in 0 .. Max_Curve_Steps: 9 refused)
   procedure Scenario_Config_Kn_Steps is
      C   : CFG.Config_T := CFG.Default;
      K   : CFG.Gamma_T;
      Img : CFG.Max_Image_T;
      L   : Natural;

      --  Kn+ of N steps 1000 mm/s2 x J, Kn- 500 x J + 100, step J up to
      --  (J - 1) x 20 km/h, the last open ended
      function Kn (N : Natural; Plus : Boolean) return SIn.Decel_Curve_T
      is
         R : SIn.Decel_Curve_T := (Count => N, Steps => (others => (0, 0)));
      begin
         for J in 1 .. N loop
            R.Steps (J) := (Speed => (J - 1) * 556,
                            Decel => (if Plus then 1_000 * J
                                      else 500 * J + 100));
         end loop;
         return R;
      end Kn;

      procedure Encode (Model : SIn.Brake_Model_T; V : Natural) is
      begin
         C.Train.Model := Model;
         case V is
            when 2 => CFG.Encode_V2 (C, K, Img, L);
            when others => CFG.Encode_V8 (C, K, Sample_Sets, Img, L);
         end case;
      end Encode;

      procedure One (Model : SIn.Brake_Model_T; V, N : Natural) is
         What  : constant String :=
           "config Kn steps: " & SIn.Brake_Model_T'Image (Model)
           & " version" & V'Image & "," & N'Image & " steps";
         X     : SIn.Train_Data_Extra_T;
         S     : SIn.Snapshot_T := Base_Snapshot;
         M     : EVC_Braking.Model_T;
         Last  : constant EVC_Fixed.Speed_T :=
           EVC_Fixed.Speed_T ((N - 1) * 556 + 278);
         Below : constant EVC_Fixed.Speed_T :=
           EVC_Fixed.Speed_T ((N - 2) * 556 - 278);
      begin
         K := (if Model = SIn.Gamma then Gamma_Sample (True, True, 2)
               else Lambda_Sample);
         K.Extra.Kn_Plus := Kn (N, True);
         K.Extra.Kn_Minus := Kn (N, False);
         Encode (Model, V);
         Check (Status_Of (Img (1 .. L)) = CFG.Accepted,
                What & ": accepted (3.13.2.2.9.2.2), got "
                & CFG.Status_T'Image (Status_Of (Img (1 .. L))));
         CFG.Load (Img (1 .. L));
         if Model = SIn.Gamma then
            CFG.Gamma_Extra (X);
         else
            X := (others => <>);
            CFG.Lambda_Extra (X);
         end if;
         Check (CFG.Last_Status = CFG.Accepted
                and then X.Kn_Plus = K.Extra.Kn_Plus
                and then X.Kn_Minus = K.Extra.Kn_Minus,
                What & ": loaded, Kn+ and Kn- given back");
         S.Extra.Train := X;
         EVC_Braking.Build (S, (others => False), False, M);
         Check (EVC_Braking.Value_At (M.Kn_Plus, Last) = EVC_Fixed.Num (100_000 * N)
                and then EVC_Braking.Value_At (M.Kn_Minus, Last)
                           = EVC_Fixed.Num (100 * (500 * N + 100))
                and then EVC_Braking.Value_At (M.Kn_Plus, Below)
                           = EVC_Fixed.Num (100_000 * (N - 1)),
                What & ": the braking model's Kn+ at"
                & Last'Image & " cm/s the last step's"
                & EVC_Braking.Value_At (M.Kn_Plus, Last)'Image
                & ", Kn-" & EVC_Braking.Value_At (M.Kn_Minus, Last)'Image
                & ", Kn+ below it the step before's"
                & EVC_Braking.Value_At (M.Kn_Plus, Below)'Image
                & " (10 um/s2)");
         K.Extra.Kn_Plus.Steps (N).Decel := 10_001;
         Encode (Model, V);
         Check (Status_Of (Img (1 .. L)) = CFG.Bad_Field,
                What & ": the last step of Kn+ at 10.001 m/s2 refused "
                & "(3.13.2.2.9.2.1), got "
                & CFG.Status_T'Image (Status_Of (Img (1 .. L))));
      end One;
   begin
      for N in 6 .. 8 loop
         One (SIn.Lambda, 8, N);
         One (SIn.Gamma, 2, N);
         One (SIn.Gamma, 8, N);
      end loop;
      --  a ninth step: the count byte of Kn+ (offset 34 of the lambda
      --  train's image of version 8) at 9
      K := Lambda_Sample;
      K.Extra.Kn_Plus := Kn (8, True);
      Encode (SIn.Lambda, 8);
      declare
         I : Byte_Array := Img (1 .. L);
      begin
         Check (I (35) = 8, "config Kn steps: the count byte of Kn+ at 8");
         I (35) := 9;
         Check (Status_Of (Resealed_V2 (I, L)) = CFG.Bad_Field,
                "config Kn steps: a count of 9 steps of Kn+ refused (the "
                & "count byte read in 0 .. Max_Curve_Steps)");
      end;
      CFG.Load (CFG.Encode (CFG.Default));
   end Scenario_Config_Kn_Steps;

   --  The CRC-32 of IEEE 802.3 bit by bit: the specification the
   --  on-board's table-driven CRC_32 is held to
   function Bitwise_CRC_32 (Data : EVC_Bytes.Byte_Array) return Unsigned_32
   is
      C : Unsigned_32 := 16#FFFF_FFFF#;
   begin
      for I in Data'Range loop
         C := C xor Unsigned_32 (Data (I));
         for K in 1 .. 8 loop
            if (C and 1) = 1 then
               C := Shift_Right (C, 1) xor 16#EDB8_8320#;
            else
               C := Shift_Right (C, 1);
            end if;
         end loop;
      end loop;
      return C xor 16#FFFF_FFFF#;
   end Bitwise_CRC_32;

   procedure Scenario_Config_CRC_Table is
      Seed : Unsigned_32 := 16#9E37_79B9#;
      Bad  : Natural := 0;
      Empty : EVC_Bytes.Byte_Array (1 .. 0);
   begin
      --  every one-byte buffer: CRC_32 ((B)) is the complement of
      --  16#00FF_FFFF# xor the table's entry 16#FF# xor B, so the 256
      --  values check the 256 entries
      for B in Unsigned_8 loop
         if CFG.CRC_32 ((1 => B)) /= Bitwise_CRC_32 ((1 => B)) then
            Bad := Bad + 1;
         end if;
      end loop;
      Check (Bad = 0, "CRC_32 equals the bitwise CRC-32 on all 256 "
             & "one-byte buffers (every table entry): differing"
             & Bad'Image);
      Check (CFG.CRC_32 (Empty) = 0
             and then CFG.CRC_32 ((16#31#, 16#32#, 16#33#, 16#34#, 16#35#,
                                   16#36#, 16#37#, 16#38#, 16#39#))
                      = 16#CBF4_3926#,
             "CRC_32 of nothing is 0 and of ""123456789"" the check value "
             & "of IEEE 802.3, CBF43926");
      Bad := 0;
      for Round in 1 .. 2_000 loop
         Seed := Seed * 1_664_525 + 1_013_904_223;
         declare
            Data : EVC_Bytes.Byte_Array
              (5 .. 4 + Natural (Shift_Right (Seed, 20) mod 1600));
         begin
            for I in Data'Range loop
               Seed := Seed * 1_664_525 + 1_013_904_223;
               Data (I) := Unsigned_8 (Shift_Right (Seed, 24));
            end loop;
            if CFG.CRC_32 (Data) /= Bitwise_CRC_32 (Data) then
               Bad := Bad + 1;
            end if;
         end;
      end loop;
      Check (Bad = 0, "CRC_32 equals the bitwise CRC-32 on 2000 random "
             & "buffers of 0 to 1599 bytes: differing" & Bad'Image);
   end Scenario_Config_CRC_Table;

   procedure Scenario_Config_No_Gamma is
      use type CFG.Gamma_T;
      Defaults : constant CFG.Gamma_T := (others => <>);
   begin
      Check (CFG.No_Gamma = Defaults,
             "No_Gamma (static aggregate) equals Gamma_T's defaults");
      Check (CFG.No_Gamma.Extra = SIn.Train_Data_Extra_T'(others => <>)
             and then CFG.No_Gamma.A_Brake_Normal = SIn.No_Decel_Curve,
             "No_Gamma's Extra and curves equal their types' defaults");
   end Scenario_Config_No_Gamma;

end EVC_Test_Config;
