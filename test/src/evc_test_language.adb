with EVC_JRU_Messages;
with EVC_Test_Support;  use EVC_Test_Support;
with Ada.Text_IO;
with ETCS_Bits;
with ETCS_Catalogue;
with ETCS_Language_Random;
with ETCS_Message;
with ETCS_Message_Catalogue;
with ETCS_Telegram;
with ETCS_Track_Packets.P0;
with ETCS_Track_Packets.P140;
with ETCS_Track_Packets.P21;
with ETCS_Track_Packets.P27;
with ETCS_Track_Packets.P27_V1_0;
with ETCS_Track_Packets.P2;
with ETCS_Track_Packets.P245_V2_3;
with ETCS_Track_Packets.P3_V1_0;
with ETCS_Track_Packets.P41;
with ETCS_Track_Packets.P45;
with ETCS_Track_Packets.P72_V1_0;
with ETCS_Track_Packets.P72_V2_0;
with ETCS_Track_Packets.P5;
with ETCS_Track_Packets.P65;
with ETCS_Track_Packets.P73;
with ETCS_Train_Packets.P0;
with ETCS_Train_Packets.P4;
with ETCS_Variables;
with EVC_Air_Gap;
with EVC_Bytes;
with EVC_Core;
with EVC_Ports;
with EVC_Received;
with EVC_System_Version;
with Interfaces;

package body EVC_Test_Language is

   package Cat renames ETCS_Catalogue;
   package Tel renames ETCS_Telegram;
   package Msg renames ETCS_Message;
   package MCat renames ETCS_Message_Catalogue;
   package Rnd renames ETCS_Language_Random;
   package T0 renames ETCS_Track_Packets.P0;
   package T2 renames ETCS_Track_Packets.P2;
   package T5 renames ETCS_Track_Packets.P5;
   package T21 renames ETCS_Track_Packets.P21;
   package T45 renames ETCS_Track_Packets.P45;
   package T65 renames ETCS_Track_Packets.P65;
   package T73 renames ETCS_Track_Packets.P73;
   package T140 renames ETCS_Track_Packets.P140;
   package R0 renames ETCS_Train_Packets.P0;
   package R4 renames ETCS_Train_Packets.P4;

   use type EVC_Bytes.Byte_Array;
   use type Cat.Packet_Kind_T;
   use type Cat.Layout_T;
   use type MCat.Message_Kind_T;
   use type MCat.Message_Layout_T;
   use type Tel.Status_T;
   use type Tel.Header_T;
   use type Msg.Status_T;
   use type Rnd.Result_T;
   use type Rnd.Count_Mode_T;
   use type T5.Packet_T;
   use type T21.Packet_T;
   use type T65.Packet_T;
   use type R0.Packet_T;
   use type ETCS_Variables.M_VERSION_T;
   use type ETCS_Variables.NID_PACKET_T;
   use type ETCS_Variables.NID_BG_T;
   use type ETCS_Variables.Q_LINKREACTION_T;
   use type ETCS_Variables.D_LRBG_T;
   use type ETCS_Variables.NID_C_T;
   use type ETCS_Variables.Q_SCALE_T;
   use type ETCS_Variables.L_DOUBTOVER_T;
   use type ETCS_Variables.L_DOUBTUNDER_T;
   use type ETCS_Variables.Q_DIRLRBG_T;
   use type ETCS_Variables.Q_DLRBG_T;
   use type ETCS_Variables.Q_DIRTRAIN_T;
   use type ETCS_Variables.V_TRAIN_T;
   use type ETCS_Variables.M_MODE_T;
   use type ETCS_Variables.M_LEVEL_T;
   use type ETCS_Variables.Q_INTEGRITY_T;
   use Ada.Text_IO;
   use EVC_Ports;
   use Interfaces;

   ---------------------------------------------------------------------
   --  E1: the ERTMS/ETCS language (evc/language)
   ---------------------------------------------------------------------



   --  Bit N (0 first) of Data
   function Bit_Of (Data : Byte_Array; N : Natural) return Natural is
     (Natural (Shift_Right (Data (Data'First + N / 8), 7 - N mod 8) and 1));

   --  Overwrite Bits bits of Data from bit Offset on with Value
   procedure Set_Bits (Data   : in out Byte_Array;
                       Offset : Natural;
                       Bits   : Positive;
                       Value  : Unsigned_64)
   is
   begin
      for I in 0 .. Bits - 1 loop
         declare
            N    : constant Natural := Offset + I;
            Mask : constant Byte := Shift_Left (1, 7 - N mod 8);
            J    : constant Positive := Data'First + N / 8;
         begin
            if (Shift_Right (Value, Bits - 1 - I) and 1) = 1 then
               Data (J) := Data (J) or Mask;
            else
               Data (J) := Data (J) and not Mask;
            end if;
         end;
      end loop;
   end Set_Bits;


   --  A telegram header: version 3.0, first balise of a group of two
   function Header (Version : ETCS_Variables.M_VERSION_T := 48)
     return Tel.Header_T
   is (Q_UPDOWN  => 1,
       M_VERSION => Version,
       Q_MEDIA   => 0,
       N_PIG     => 0,
       N_TOTAL   => 1,
       M_DUP     => 0,
       M_MCOUNT  => 7,
       NID_C     => 123,
       NID_BG    => 4567,
       Q_LINK    => 1);

   --  Sample packets
   function Linking return T5.Packet_T is
      L : T5.Packet_T;
   begin
      L.Q_DIR := 1;
      L.Q_SCALE := 1;
      L.D_LINK := 1500;
      L.Q_NEWCOUNTRY := 1;
      L.Has_NID_C := True;
      L.NID_C := 99;
      L.NID_BG := 321;
      L.Q_LINKORIENTATION := 1;
      L.Q_LINKREACTION := 2;
      L.Q_LOCACC := 12;
      L.N_ITER := 2;
      L.D_LINK_List (1).D_LINK := 800;
      L.D_LINK_List (1).NID_BG := 322;
      L.D_LINK_List (1).Q_LINKREACTION := 1;
      L.D_LINK_List (1).Q_LOCACC := 5;
      L.D_LINK_List (2).D_LINK := 32767;
      L.D_LINK_List (2).Q_NEWCOUNTRY := 1;
      L.D_LINK_List (2).Has_NID_C := True;
      L.D_LINK_List (2).NID_C := 1023;
      L.D_LINK_List (2).NID_BG := 16383;
      L.D_LINK_List (2).Q_LINKORIENTATION := 1;
      L.D_LINK_List (2).Q_LOCACC := 63;
      return L;
   end Linking;

   function Gradient (Q_DIR : ETCS_Variables.Q_DIR_T := 1)
     return T21.Packet_T
   is
      G : T21.Packet_T;
   begin
      G.Q_DIR := Q_DIR;
      G.Q_SCALE := 1;
      G.D_GRADIENT := 100;
      G.Q_GDIR := 1;
      G.G_A := 5;
      G.N_ITER := 1;
      G.D_GRADIENT_List (1).D_GRADIENT := 200;
      G.D_GRADIENT_List (1).G_A := 255;
      return G;
   end Gradient;

   function TSR (Id    : ETCS_Variables.NID_TSR_T;
                 V_TSR : ETCS_Variables.V_TSR_T := 16) return T65.Packet_T
   is
      T : T65.Packet_T;
   begin
      T.Q_DIR := 2;
      T.Q_SCALE := 1;
      T.NID_TSR := Id;
      T.D_TSR := 1000;
      T.L_TSR := 500;
      T.Q_FRONT := 1;
      T.V_TSR := V_TSR;
      return T;
   end TSR;

   function Position_Report return R0.Packet_T is
      P : R0.Packet_T;
   begin
      P.Q_SCALE := 1;
      P.NID_C := 123;
      P.NID_BG := 4567;
      P.D_LRBG := 250;
      P.Q_DIRLRBG := 1;
      P.Q_DLRBG := 1;
      P.L_DOUBTOVER := 10;
      P.L_DOUBTUNDER := 12;
      P.Q_INTEGRITY := 1;
      P.Has_L_TRAININT := True;
      P.L_TRAININT := 400;
      P.V_TRAIN := 16;
      P.Q_DIRTRAIN := 1;
      P.M_MODE := 0;
      P.M_LEVEL := 2;
      return P;
   end Position_Report;

   --  Appending packets; every encode must succeed
   procedure Put_VBC_Marker (W : in out Writer_T) is
      M  : T0.Packet_T;
      OK : Boolean;
   begin
      M.NID_VBCMK := 17;
      T0.Encode (M, W, OK);
      Encodes_OK := Encodes_OK and then OK;
   end Put_VBC_Marker;

   procedure Put_Version_Order
     (W       : in out Writer_T;
      Version : ETCS_Variables.M_VERSION_T := 48)
   is
      V  : T2.Packet_T;
      OK : Boolean;
   begin
      V.Q_DIR := 2;
      V.M_VERSION := Version;
      T2.Encode (V, W, OK);
      Encodes_OK := Encodes_OK and then OK;
   end Put_Version_Order;

   procedure Put_Error (W : in out Writer_T; Error : Natural) is
      E  : R4.Packet_T;
      OK : Boolean;
   begin
      E.M_ERROR := ETCS_Variables.M_ERROR_T (Error);
      R4.Encode (E, W, OK);
      Encodes_OK := Encodes_OK and then OK;
   end Put_Error;

   --  A random valid packet of a kind (the generated test helper)
   procedure Put_Random (W : in out Writer_T; Kind : Cat.Known_Kind_T) is
      OK : Boolean;
   begin
      Rnd.Write_Random (Kind, Rnd.Min_Values, Rnd.One_Item, W, OK);
      Encodes_OK := Encodes_OK and then OK;
   end Put_Random;

   --  A packet of an NID_PACKET no catalogue has, with the standard
   --  header and Extra bits of data
   procedure Put_Unknown (W     : in out Writer_T;
                          NID   : Natural;
                          Track : Boolean;
                          Extra : Natural)
   is
   begin
      ETCS_Bits.Write (W, 8, Unsigned_64 (NID));
      if Track then
         ETCS_Bits.Write (W, 2, 1);
      end if;
      ETCS_Bits.Write
        (W, 13, Unsigned_64 ((if Track then 23 else 21) + Extra));
      ETCS_Bits.Fill (W, Extra, One => True);
   end Put_Unknown;

   function Telegram_Status (W : Writer_T) return Tel.Status_T is
      T      : Tel.Telegram_T;
      Status : Tel.Status_T;
   begin
      Tel.Parse (ETCS_Bits.Data (W), ETCS_Bits.Position (W), T, Status);
      return Status;
   end Telegram_Status;

   --  Every packet of the catalogue: encode, decode, compare. The
   --  boundaries (every value at its minimum or its maximum, loops of 0,
   --  1 and the maximum items) and random valid packets (the property
   --  test); then every condition must have been met holding and not,
   --  every loop with 0, 1 and (outermost loops) the maximum items.
   procedure Scenario_Packet_Round_Trips is
      Random_Trips : constant := 400;
      Result       : Rnd.Result_T;
      Bits         : Natural;
      Trips        : Natural := 0;
      Too_Long     : Natural := 0;

      --  One round trip of a kind of 4.0.0 (Old False) or of a layout of
      --  older system versions, by its position in its type
      procedure Trip (Old   : Boolean;
                      Index : Natural;
                      V     : Rnd.Value_Mode_T;
                      C     : Rnd.Count_Mode_T) is
      begin
         if Old then
            Rnd.Round_Trip_Layout (Cat.Layout_T'Val (Index), V, C,
                                   Result, Bits);
         else
            Rnd.Round_Trip (Cat.Packet_Kind_T'Val (Index), V, C,
                            Result, Bits);
         end if;
         Trips := Trips + 1;
      end Trip;

      procedure Run (Old : Boolean; Index : Natural; Name, Title : String)
      is
         Bad : Natural := 0;
      begin
         for V in Rnd.Min_Values .. Rnd.Max_Values loop
            for C in Rnd.No_Items .. Rnd.Max_Items loop
               Trip (Old, Index, V, C);
               if Result = Rnd.Too_Long and then C = Rnd.Max_Items then
                  Too_Long := Too_Long + 1;
               elsif Result /= Rnd.Passed then
                  Bad := Bad + 1;
                  Put_Line ("  " & Name & " " & Rnd.Value_Mode_T'Image (V)
                            & " " & Rnd.Count_Mode_T'Image (C) & ": "
                            & Rnd.Result_T'Image (Result));
               end if;
            end loop;
         end loop;
         for I in 1 .. Random_Trips loop
            Trip (Old, Index, Rnd.Random_Values, Rnd.Random_Items);
            if Result = Rnd.Too_Long then
               Too_Long := Too_Long + 1;
            elsif Result /= Rnd.Passed then
               Bad := Bad + 1;
               if Bad <= 3 then
                  Put_Line ("  " & Name & " random: "
                            & Rnd.Result_T'Image (Result));
               end if;
            end if;
         end loop;
         Check (Bad = 0, "round trip " & Name & " " & Title
                & ": boundaries and" & Img (Random_Trips) & " random");
      end Run;
   begin
      Rnd.Reset (20260927);
      Rnd.Clear_Coverage;
      for K in Cat.Known_Kind_T loop
         Run (False, Cat.Packet_Kind_T'Pos (K), Cat.Known_Kind_T'Image (K),
              Cat.Name (K));
      end loop;
      --  the layouts of the system versions before 3.0 (chapter 6)
      for L in Cat.Old_Layout_T loop
         Run (True, Cat.Layout_T'Pos (L), Cat.Old_Layout_T'Image (L),
              Cat.Layout_Name (L) & " (" & Cat.Layout_Clause (L) & ")");
      end loop;
      for C in 1 .. Rnd.Condition_Count loop
         Check (Rnd.Condition_Seen (C, True)
                and then Rnd.Condition_Seen (C, False),
                "round trip, condition held and not: "
                & Rnd.Condition_Name (C));
      end loop;
      for L in 1 .. Rnd.Loop_Count loop
         Check (Rnd.Loop_Seen (L, Rnd.None)
                and then Rnd.Loop_Seen (L, Rnd.One)
                and then (Rnd.Loop_Depth (L) > 1
                          or else Rnd.Loop_Seen (L, Rnd.Maximum)),
                "round trip, loop of 0, 1 and the maximum items: "
                & Rnd.Loop_Name (L));
      end loop;
      Put_Line ("  round trips:" & Img (Trips) & ", longer than a packet"
                & " can be (encode refuses):" & Img (Too_Long));
      --  The layout of a packet number by the M_VERSION code (SUBSET-026
      --  6.5.1.5.2, 6.5.2.3.1.1.1, 6.5.2.3.14.1, 6.5.2.3.16.1, 6.5.1.5.2.1,
      --  6.5.2.3.2.1, 6.5.2.3.3.1; 1.0 = 16, 2.0 = 32, 2.3 = 35, 3.0 = 48)
      declare
         T : constant Cat.Direction_T := Cat.Track_To_Train;
         R : constant Cat.Direction_T := Cat.Train_To_Track;
      begin
         Check (Cat.Layout (T, 80, 16) = Cat.Track_P80_V1_0
                and then Cat.Layout (T, 80, 17) = Cat.Track_P80_V1_0
                and then Cat.Layout (T, 80, 32) = Cat.Current
                and then Cat.Layout (T, 80, 48) = Cat.Current,
                "layout: packet 80 of X = 1 by 6.5.1.5.18, of 2.0 and 3.0"
                & " that of 4.0.0");
         Check (Cat.Layout (T, 72, 16) = Cat.Track_P72_V1_0
                and then Cat.Layout (T, 72, 33) = Cat.Track_P72_V2_0
                and then Cat.Layout (T, 72, 34) = Cat.Not_In_Version
                and then Cat.Layout (T, 73, 33) = Cat.Not_In_Version
                and then Cat.Layout (T, 73, 34) = Cat.Current
                and then Cat.Layout (T, 76, 32) = Cat.Track_P76_V2_0,
                "layout: packet 72 of X = 1 and of 2.0, 2.1 (packet 73"
                & " renumbered), packet 73 from 2.2 on");
         Check (Cat.Layout (T, 0, 16) = Cat.Not_In_Version
                and then Cat.Layout (T, 255, 16) = Cat.Not_In_Version
                and then Cat.Layout (T, 200, 17) = Cat.Track_P200_V1_0
                and then Cat.Layout (T, 200, 32) = Cat.Not_In_Version
                and then Cat.Layout (T, 245, 35) = Cat.Track_P245_V2_3
                and then Cat.Layout (T, 245, 34) = Cat.Not_In_Version
                and then Cat.Layout (T, 31, 34) = Cat.Not_In_Version
                and then Cat.Layout (T, 31, 35) = Cat.Current
                and then Cat.Layout (T, 45, 35) = Cat.Track_P45_V2_0,
                "layout: the packet lists of X = 1, 2.2 and 2.3");
         Check (Cat.Layout (R, 0, 33) = Cat.Train_P0_V1_0
                and then Cat.Layout (R, 0, 34) = Cat.Current
                and then Cat.Layout (R, 2, 32) = Cat.Not_In_Version
                and then Cat.Layout (R, 2, 33) = Cat.Current
                and then Cat.Layout (R, 3, 33) = Cat.Train_P3_V1_0
                and then Cat.Layout (R, 11, 16) = Cat.Train_P11_V1_0
                and then Cat.Layout (R, 5, 16) = Cat.Not_In_Version,
                "layout: train to track by the RBC's version");
         Check (Cat.Layout (T, 80, 18) = Cat.Not_In_Version
                and then Cat.Layout (T, 80, 0) = Cat.Not_In_Version
                and then Cat.Layout (T, 80, 63) = Cat.Current,
                "layout: 1.2 and 0.0 not in a version, 3.15 that of 4.0.0");
      end;
      declare
         use type MCat.Packet_NID_T;
         use type ETCS_Variables.Variable_T;
         T    : constant Cat.Direction_T := Cat.Track_To_Train;
         R    : constant Cat.Direction_T := Cat.Train_To_Track;
         M132 : constant MCat.Message_Layout_T :=
           MCat.Message_Layout (R, 132, 16);
         M159 : constant MCat.Message_Layout_T :=
           MCat.Message_Layout (R, 159, 33);
      begin
         Check (MCat.Message_Layout (T, 15, 16) = MCat.Track_M15_V1_0
                and then MCat.Message_Layout (T, 15, 32) = MCat.Current
                and then MCat.Message_Layout (T, 38, 17) = MCat.Not_In_Version
                and then MCat.Message_Layout (T, 38, 35) = MCat.Current
                and then MCat.Message_Layout (R, 150, 34) = MCat.Train_M150_V1_0
                and then MCat.Message_Layout (R, 150, 35) = MCat.Current
                and then MCat.Message_Layout (R, 159, 32) = MCat.Train_M159_V1_0
                and then MCat.Message_Layout (R, 159, 33) = MCat.Train_M159_V2_1
                and then MCat.Message_Layout (R, 131, 33) = MCat.Not_In_Version
                and then MCat.Message_Layout (R, 158, 33) = MCat.Current,
                "message layout: 15 of X = 1, 150 up to 2.2, 159 of 2.0 and"
                & " 2.1, the messages deleted (6.5.1.6.6.2.2 .. 6.5.1.6.9,"
                & " 6.5.2.3.7.1)");
         Check (M132 in MCat.Old_Message_T
                and then M159 in MCat.Old_Message_T
                and then MCat.Layout_Field_Count (M132) = 5
                and then MCat.Layout_Fields (M132) (5)
                  = ETCS_Variables.Q_TRACKDEL
                and then MCat.Layout_Rule_Count (M159) = 1
                and then MCat.Layout_Rules
                  (MCat.Layout_First_Rule (M159)).Second = 3,
                "message layout: 132 of X = 1 with Q_TRACKDEL (6.5.1.6.6.3),"
                & " 159 of 2.1 with packet 2 or 3 (6.5.2.3.3.3)");
      end;
   end Scenario_Packet_Round_Trips;

   --  The Eurobalise telegram (8.4.2)
   procedure Scenario_Telegram is
      W      : Writer_T;
      T      : Tel.Telegram_T;
      Status : Tel.Status_T;
      OK     : Boolean;
   begin
      --  a long telegram: packet 0, 5, 21, two 65 (8.4.1.4.2), 255, ones
      Tel.Write_Header (W, Header);
      Put_VBC_Marker (W);
      Put (W, Linking);
      Put (W, Gradient);
      Put (W, TSR (1));
      Put (W, TSR (2));
      Tel.Finish (W, Tel.Long_Bits, OK);
      Check (OK and then Encodes_OK and then ETCS_Bits.Position (W) = 830,
             "telegram: built, 830 user bits");
      Tel.Parse (ETCS_Bits.Data (W), ETCS_Bits.Position (W), T, Status);
      Check (Status = Tel.Accepted, "telegram: accepted, got "
             & Tel.Status_T'Image (Status));
      Check (T.Header = Header, "telegram: the header of 8.4.2.1");
      Check (T.Count = 5 and then T.Unknown = 0
             and then T.Index (1).Kind = Cat.Track_P0
             and then T.Index (2).NID = 5
             and then T.Index (3).NID = 21
             and then T.Index (4).NID = 65
             and then T.Index (5).NID = 65
             and then T.Index (1).Offset = Tel.Header_Bits
             and then T.Index (1).Length = 14,
             "telegram: index of the five packets");
      declare
         All_Ones : Boolean := True;
      begin
         for N in T.End_Bit + 8 .. 829 loop
            All_Ones := All_Ones and then Bit_Of (T.Data, N) = 1;
         end loop;
         Check (All_Ones, "telegram: ones after packet 255");
      end;
      --  decoded on demand from the index
      declare
         R  : Reader_T;
         L  : T5.Packet_T;
         G  : T21.Packet_T;
         S  : T65.Packet_T;
         Expected_L : T5.Packet_T := Linking;
         Expected_G : T21.Packet_T := Gradient;
         Expected_S : T65.Packet_T := TSR (2);
         OK_L, OK_G, OK_S : Boolean;
      begin
         Tel.Open_Packet (T, 2, R);
         T5.Decode (R, L, OK_L);
         Tel.Open_Packet (T, 3, R);
         T21.Decode (R, G, OK_G);
         Tel.Open_Packet (T, 5, R);
         T65.Decode (R, S, OK_S);
         Expected_L.L_PACKET := L.L_PACKET;
         Expected_G.L_PACKET := G.L_PACKET;
         Expected_S.L_PACKET := S.L_PACKET;
         Check (OK_L and then L = Expected_L
                and then Natural (L.L_PACKET) = T.Index (2).Length,
                "telegram: packet 5 decoded as encoded");
         Check (OK_G and then G = Expected_G,
                "telegram: packet 21 decoded as encoded");
         Check (OK_S and then S = Expected_S,
                "telegram: second packet 65 decoded as encoded");
      end;

      --  a short telegram (210 user bits)
      ETCS_Bits.Clear (W);
      Tel.Write_Header (W, Header);
      Put_Version_Order (W);
      Tel.Finish (W, Tel.Short_Bits, OK);
      Tel.Parse (ETCS_Bits.Data (W), ETCS_Bits.Position (W), T, Status);
      Check (OK and then Status = Tel.Accepted and then T.Bits = 210
             and then T.Count = 1 and then T.Index (1).NID = 2,
             "telegram: short telegram, 210 bits");
      ETCS_Bits.Clear (W);
      Tel.Write_Header (W, Header);
      Put (W, Linking);
      Put (W, Gradient);
      Put (W, Gradient (Q_DIR => 0));
      Tel.Finish (W, Tel.Short_Bits, OK);
      Check (not OK, "telegram: too much for a short telegram");

      --  an unknown packet is passed over by its L_PACKET
      ETCS_Bits.Clear (W);
      Tel.Write_Header (W, Header);
      Put_Unknown (W, 200, Track => True, Extra => 17);
      Put (W, Gradient);
      Tel.Finish (W, Tel.Long_Bits, OK);
      Tel.Parse (ETCS_Bits.Data (W), ETCS_Bits.Position (W), T, Status);
      Check (Status = Tel.Accepted and then T.Count = 2
             and then T.Unknown = 1
             and then T.Index (1).Kind = Cat.Unknown
             and then T.Index (1).Length = 40
             and then T.Index (2).Kind = Cat.Track_P21,
             "telegram: unknown packet 200 skipped by L_PACKET");
      declare
         R        : Reader_T;
         G        : T21.Packet_T;
         Expected : T21.Packet_T := Gradient;
      begin
         Tel.Open_Packet (T, 2, R);
         T21.Decode (R, G, OK);
         Expected.L_PACKET := G.L_PACKET;
         Check (OK and then G = Expected,
                "telegram: the packet after the unknown one decodes");
      end;

      --  the M_VERSION of 7.5.1.79: 1.0, 1.1, 2.0 .. 2.3 and 3.x
      for V in ETCS_Variables.M_VERSION_T loop
         ETCS_Bits.Clear (W);
         Tel.Write_Header (W, Header (V));
         Put (W, Gradient);
         Tel.Finish (W, Tel.Long_Bits, OK);
         Status := Telegram_Status (W);
         if V in 16 | 17 | 32 .. 35 | 48 .. 63 then
            Check (Status = Tel.Accepted,
                   "telegram: M_VERSION" & V'Image & " accepted");
         elsif V in 0 | 18 | 36 | 64 | 127 then
            Check (Status = Tel.Unsupported_Version,
                   "telegram: M_VERSION" & V'Image & " rejected");
         else
            Check (Status = Tel.Unsupported_Version,
                   "telegram: M_VERSION" & V'Image & " rejected");
         end if;
      end loop;

      --  the header of 8.4.2.1
      declare
         procedure Bad_Header (H : Tel.Header_T; What : String) is
         begin
            ETCS_Bits.Clear (W);
            Tel.Write_Header (W, H);
            Put (W, Gradient);
            Tel.Finish (W, Tel.Long_Bits, OK);
            Status := Telegram_Status (W);
            Check (Status = Tel.Bad_Header,
                   "telegram: bad header, " & What & ", got "
                   & Tel.Status_T'Image (Status));
         end Bad_Header;
         H : Tel.Header_T := Header;
      begin
         H.Q_UPDOWN := 0;
         Bad_Header (H, "down-link");
         H := Header;
         H.Q_MEDIA := 1;
         Bad_Header (H, "loop");
         H := Header;
         H.N_PIG := 2;
         Bad_Header (H, "N_PIG above N_TOTAL");
         H := Header;
         H.M_DUP := 3;
         Bad_Header (H, "M_DUP spare");
      end;

      --  no packet 255: the packets end at the end of the telegram, or
      --  7 bits before it
      declare
         procedure No_End (Left : Natural) is
         begin
            ETCS_Bits.Clear (W);
            Tel.Write_Header (W, Header);
            Put (W, Gradient);
            Put_Unknown (W, 200, Track => True,
                         Extra => Tel.Long_Bits - Left
                                  - ETCS_Bits.Position (W) - 23);
            ETCS_Bits.Fill (W, Left, One => True);
            Check (ETCS_Bits.Position (W) = Tel.Long_Bits
                   and then Telegram_Status (W) = Tel.No_End,
                   "telegram: no packet 255," & Left'Image & " bits left");
         end No_End;
      begin
         No_End (0);
         No_End (7);
      end;

      --  8.4.2.3: packet 0 is the first packet
      ETCS_Bits.Clear (W);
      Tel.Write_Header (W, Header);
      Put (W, Gradient);
      Put_VBC_Marker (W);
      Tel.Finish (W, Tel.Long_Bits, OK);
      Check (Telegram_Status (W) = Tel.Packet_Structure,
             "telegram: packet 0 not first");

      --  8.4.1.4 is a trackside rule (9.4.8): a packet type twice for one
      --  direction is indexed, both instances
      declare
         procedure Pair (A, B : ETCS_Variables.Q_DIR_T;
                         Expected : Tel.Status_T;
                         What : String) is
         begin
            ETCS_Bits.Clear (W);
            Tel.Write_Header (W, Header);
            Put (W, Gradient (A));
            Put (W, Gradient (B));
            Tel.Finish (W, Tel.Long_Bits, OK);
            Check (Telegram_Status (W) = Expected, "telegram: " & What);
            Tel.Parse (ETCS_Bits.Data (W), Tel.Long_Bits, T, Status);
            Check (T.Count = 2, "telegram: " & What & ", both indexed");
         end Pair;
      begin
         Pair (1, 1, Tel.Accepted, "packet 21 twice, nominal");
         Pair (1, 2, Tel.Accepted, "packet 21 nominal and both");
         Pair (1, 0, Tel.Accepted, "packet 21 nominal and reverse");
      end;

      --  more than Long_Bits, data shorter than the bits
      Check (Telegram_Status (W) = Tel.Accepted, "telegram: reference");
      declare
         D : constant Byte_Array := ETCS_Bits.Data (W);
      begin
         Tel.Parse (D, 831, T, Status);
         Check (Status = Tel.Too_Long, "telegram: 831 bits");
         Tel.Parse (D (D'First .. D'First + 10), 100, T, Status);
         Check (Status = Tel.Too_Long, "telegram: 100 bits in 11 bytes");
      end;
   end Scenario_Telegram;

   --  3.17.3.5 c), 6.6.3.1, 6.5.1.5, 6.5.2.3: a telegram of a version of
   --  the envelope is read by the packet list and the layouts of the
   --  version in its header; a packet in a layout of an older version
   --  is indexed with it, as the packet it becomes once translated
   procedure Scenario_Telegram_Versions is
      W      : Writer_T;
      T      : Tel.Telegram_T;
      Status : Tel.Status_T;
      OK     : Boolean;

      procedure Start (Version : ETCS_Variables.M_VERSION_T) is
      begin
         ETCS_Bits.Clear (W);
         Tel.Write_Header (W, Header (Version));
      end Start;

      procedure Parse_W is
      begin
         Tel.Finish (W, Tel.Long_Bits, OK);
         Tel.Parse (ETCS_Bits.Data (W), ETCS_Bits.Position (W), T, Status);
      end Parse_W;

      function Entry_Is (I : Positive; Kind : Cat.Packet_Kind_T;
                         Layout : Cat.Layout_T) return Boolean
      is (I <= T.Count and then T.Index (I).Kind = Kind
          and then T.Index (I).Layout = Layout);
   begin
      --  1.0: packet 5 as in 4.0.0, packet 3 in its layout of X = 1
      --  (6.5.1.5.4: no NID_C before the N_ITER)
      Start (16);
      Put (W, Linking);
      declare
         P : ETCS_Track_Packets.P3_V1_0.Packet_T;
      begin
         P.Q_DIR := 2;
         P.Q_SCALE := 1;
         ETCS_Track_Packets.P3_V1_0.Encode (P, W, OK);
      end;
      Parse_W;
      Check (Status = Tel.Accepted and then T.Count = 2
             and then Entry_Is (1, Cat.Track_P5, Cat.Current)
             and then Entry_Is (2, Cat.Track_P3, Cat.Track_P3_V1_0)
             and then T.Unknown = 0 and then T.Old_Layouts = 1,
             "telegram versions: 1.0, packet 5 read as in 4.0.0, packet 3 "
             & "indexed in its layout of X = 1 as a packet 3, got "
             & Tel.Status_T'Image (Status));

      --  1.1: the same, and 6.6.3.1.1.1: a packet 76 is no error, its
      --  content ignored
      Start (17);
      Put (W, Linking);
      Put_Unknown (W, 76, True, 40);
      Parse_W;
      Check (Status = Tel.Accepted and then T.Count = 2
             and then Entry_Is (2, Cat.Unknown, Cat.Not_In_Version)
             and then T.Unknown = 0 and then T.Ignored = 1,
             "telegram versions: 1.1, a packet 76 ignored (6.6.3.1.1.1), "
             & "got " & Tel.Status_T'Image (Status));

      --  2.1: a packet 72 of 2.0, 2.1 (6.5.2.3.1.1.2: the table of 73)
      Start (33);
      Put (W, Gradient);
      declare
         P : ETCS_Track_Packets.P72_V2_0.Packet_T;
      begin
         P.Q_DIR := 2;
         P.Q_SCALE := 1;
         ETCS_Track_Packets.P72_V2_0.Encode (P, W, OK);
      end;
      Put (W, TSR (3));
      Parse_W;
      Check (Status = Tel.Accepted and then T.Count = 3
             and then Entry_Is (1, Cat.Track_P21, Cat.Current)
             and then Entry_Is (2, Cat.Track_P73, Cat.Track_P72_V2_0)
             and then Entry_Is (3, Cat.Track_P65, Cat.Current)
             and then T.Old_Layouts = 1,
             "telegram versions: 2.1, packet 72 in its layout, the packets "
             & "around it as in 4.0.0, got " & Tel.Status_T'Image (Status));

      --  2.3: packet 245 (6.5.2.3), 2.2: packet 245 is not in the list
      Start (35);
      declare
         P : ETCS_Track_Packets.P245_V2_3.Packet_T;
      begin
         P.Q_DIR := 2;
         ETCS_Track_Packets.P245_V2_3.Encode (P, W, OK);
      end;
      Parse_W;
      Check (Status = Tel.Accepted and then T.Count = 1
             and then Entry_Is (1, Cat.Track_P45, Cat.Track_P245_V2_3),
             "telegram versions: 2.3, packet 245 in its layout, indexed as "
             & "the packet 45 it becomes (6.6.5.2.5), got "
             & Tel.Status_T'Image (Status));

      --  an old layout that does not decode in its L_PACKET
      Start (16);
      declare
         P : ETCS_Track_Packets.P3_V1_0.Packet_T;
         V : Writer_T;
      begin
         P.Q_DIR := 2;
         P.Q_SCALE := 1;
         ETCS_Track_Packets.P3_V1_0.Encode (P, V, OK);
         ETCS_Bits.Write (W, 8, 3);
         ETCS_Bits.Write (W, 2, 2);
         ETCS_Bits.Write (W, 13, Unsigned_64 (ETCS_Bits.Position (V) + 8));
         ETCS_Bits.Fill (W, ETCS_Bits.Position (V) + 8 - 23, One => False);
      end;
      Parse_W;
      Check (Status = Tel.Packet_Structure,
             "telegram versions: 1.0, a packet 3 longer than its layout is "
             & "a structure error, got " & Tel.Status_T'Image (Status));

      --  the versions read are the envelope of the on-board (6.4.2.2)
      --  with the codes 3.1 .. 3.15 under X = 3
      declare
         Same : Boolean := True;
         In_Envelope : Boolean;
      begin
         for V in ETCS_Variables.M_VERSION_T loop
            In_Envelope := V in 49 .. 63;
            for E of EVC_System_Version.Envelope loop
               In_Envelope := In_Envelope or else E = V;
            end loop;
            Same := Same and then Tel.Supported (V) = In_Envelope;
         end loop;
         Check (Same, "telegram versions: the versions read are those of "
                & "EVC_System_Version.Envelope and 3.1 .. 3.15");
      end;
   end Scenario_Telegram_Versions;

   --  A telegram cut at every bit, and L_PACKET made inconsistent
   procedure Scenario_Telegram_Damaged is
      W      : Writer_T;
      T      : Tel.Telegram_T;
      Status : Tel.Status_T;
      OK     : Boolean;
      Bits   : Natural;
      Wrong  : Natural := 0;
   begin
      Tel.Write_Header (W, Header);
      Put (W, Gradient);
      Put (W, Linking);
      Tel.Finish (W, Tel.Long_Bits, OK);
      Bits := ETCS_Bits.Position (W);
      Tel.Parse (ETCS_Bits.Data (W), Bits, T, Status);
      Check (OK and then Status = Tel.Accepted,
             "damaged: the whole telegram is accepted");
      declare
         Data : constant Byte_Array := ETCS_Bits.Data (W);
      begin
         --  every length but 210 is not a telegram (SUBSET-036 4.3.1.2);
         --  at 210 bits the packets go past the end
         for B in 0 .. Bits - 1 loop
            Tel.Parse (Data (Data'First .. Data'First + (B + 7) / 8 - 1), B,
                       T, Status);
            if Status /= (if B = Tel.Short_Bits then Tel.Truncated
                          else Tel.Bad_Length)
            then
               Wrong := Wrong + 1;
            end if;
         end loop;
         Check (Wrong = 0, "damaged: cut at every one of" & Img (Bits)
                & " bits, never accepted");

         --  L_PACKET of packet 21 (bits 60 .. 72) one more, one less,
         --  shorter than the header, beyond the telegram
         Tel.Parse (Data, Bits, T, Status);
         declare
            L : constant Unsigned_64 := Unsigned_64 (T.Index (1).Length);
            procedure Try (Value : Unsigned_64; Expected : Tel.Status_T) is
               D : Byte_Array := Data;
            begin
               Set_Bits (D, Tel.Header_Bits + 10, 13, Value);
               Tel.Parse (D, Bits, T, Status);
               Check (Status = Expected, "damaged: L_PACKET" & Value'Image
                      & " for" & L'Image & ", got "
                      & Tel.Status_T'Image (Status));
            end Try;
         begin
            Try (L + 1, Tel.Packet_Structure);
            Try (L - 1, Tel.Packet_Structure);
            Try (10, Tel.Packet_Structure);
            Try (8191, Tel.Truncated);
         end;
      end;
   end Scenario_Telegram_Damaged;

   --  A message: Write_Fields with values that fit every variable
   function Values_For (Kind : MCat.Known_Message_T) return Msg.Value_Array
   is
      use ETCS_Variables;
      V : Msg.Value_Array := (others => 0);
   begin
      for I in 3 .. MCat.Field_Count (Kind) loop
         V (I) :=
           (case MCat.Fields (Kind) (I) is
               when T_TRAIN    => 1000 + Unsigned_64 (I),
               when M_ACK      => 1,
               when NID_C      => 5,
               when NID_BG     => 77,
               when NID_ENGINE => 424242,
               when others     => Unsigned_64 (I mod 2));
      end loop;
      return V;
   end Values_For;

   procedure Start (W : in out Writer_T; Kind : MCat.Known_Message_T) is
      OK : Boolean;
   begin
      ETCS_Bits.Clear (W);
      Msg.Write_Fields (W, Kind, Values_For (Kind), OK);
      Encodes_OK := Encodes_OK and then OK;
   end Start;

   function Message_Status
     (W         : in out Writer_T;
      Direction : Cat.Direction_T := Cat.Track_To_Train;
      Sender    : Cat.Sender_T := Cat.RBC) return Msg.Status_T
   is
      M      : Msg.Message_T;
      Status : Msg.Status_T;
      OK     : Boolean;
   begin
      Msg.Finish (W, OK);
      Encodes_OK := Encodes_OK and then OK;
      Msg.Parse (ETCS_Bits.Data (W), Direction, Sender, M, Status);
      return Status;
   end Message_Status;

   --  6.6.3.1.1, 6.6.3.3.2: a radio message read by the version of the
   --  session of its RBC
   procedure Scenario_Message_Versions is
      type Natural_Array is array (Positive range <>) of Natural;
      type Kind_Array is array (Positive range <>) of MCat.Known_Message_T;
      Kinds_40_41 : constant Kind_Array := (MCat.Track_M40, MCat.Track_M41);
      W      : Writer_T;
      M      : Msg.Message_T;
      Status : Msg.Status_T;
      OK     : Boolean;

      procedure Parse_W (Version : Natural) is
      begin
         Msg.Finish (W, OK);
         Msg.Parse (ETCS_Bits.Data (W), Cat.Track_To_Train, Cat.RBC, M,
                    Status, Version);
      end Parse_W;

      procedure Message_24 is
         P : ETCS_Track_Packets.P3_V1_0.Packet_T;
      begin
         Start (W, MCat.Track_M24);
         P.Q_DIR := 2;
         P.Q_SCALE := 1;
         ETCS_Track_Packets.P3_V1_0.Encode (P, W, OK);
         Put_Random (W, Cat.Track_P57);
      end Message_24;
   begin
      --  message 24 of an RBC of 1.1: packet 3 of X = 1, packet 57
      Message_24;
      Parse_W (17);
      Check (Status = Msg.Accepted and then M.Count = 2
             and then M.Index (1).Kind = Cat.Track_P3
             and then M.Index (1).Layout = Cat.Track_P3_V1_0
             and then M.Index (2).Kind = Cat.Track_P57
             and then M.Index (2).Layout = Cat.Current
             and then M.Unknown = 0 and then M.Old_Layouts = 1,
             "message versions: message 24 of an RBC of 1.1, the packet 57 "
             & "indexed for its reader, the packet 3 of X = 1 too, got "
             & Msg.Status_T'Image (Status));
      Message_24;
      Parse_W (48);
      Check (Status /= Msg.Accepted,
             "message versions: the same bits from an RBC of 3.0 are not a "
             & "message of 4.0.0, got " & Msg.Status_T'Image (Status));

      --  6.6.3.3.2 [1]: message 15 of X = 1 has no D_REF: translated with
      --  D_REF 0; message 38 does not exist in 1.1 (6.5.1.6)
      for Version of Natural_Array'(17, 48) loop
         ETCS_Bits.Clear (W);
         ETCS_Bits.Write (W, 8, 15);
         --  98 bits (T_TRAIN, M_ACK, NID_LRBG, NID_EM, Q_SCALE, Q_DIR,
         --  D_EMERGENCYSTOP after the 18 of the header): 13 bytes
         ETCS_Bits.Write (W, 10, 13);
         ETCS_Bits.Write (W, 32, 1234);
         ETCS_Bits.Write (W, 1, 0);
         ETCS_Bits.Write (W, 10, 5);
         ETCS_Bits.Write (W, 14, 77);
         ETCS_Bits.Write (W, 4, 3);
         ETCS_Bits.Write (W, 2, 1);
         ETCS_Bits.Write (W, 2, 1);
         ETCS_Bits.Write (W, 15, 500);
         Parse_W (Version);
         if Version = 17 then
            Check (Status = Msg.Accepted
                   and then Msg.Value (M, ETCS_Variables.D_REF) = 0
                   and then Msg.Value (M, ETCS_Variables.NID_EM) = 3
                   and then Msg.Value (M, ETCS_Variables.Q_DIR) = 1
                   and then Msg.Value (M, ETCS_Variables.D_EMERGENCYSTOP)
                            = 500,
                   "message versions: message 15 of an RBC of 1.1 taken "
                   & "with D_REF 0 (6.6.3.3.2 [1]), got "
                   & Msg.Status_T'Image (Status));
         else
            Check (Status = Msg.Truncated,
                   "message versions: the same message 15 from an RBC of "
                   & "3.0 is too short for its D_REF, got "
                   & Msg.Status_T'Image (Status));
         end if;
      end loop;
      --  6.6.3.3.2 [2]: messages 40 and 41 of X = 1 as received with
      --  NID_LRBG 16777215
      for Kind of Kinds_40_41 loop
         for Version of Natural_Array'(17, 48) loop
            Start (W, Kind);
            Parse_W (Version);
            Check (Status = Msg.Accepted
                   and then Msg.Value (M, ETCS_Variables.NID_C)
                            = (if Version = 17 then 1023 else 5)
                   and then Msg.Value (M, ETCS_Variables.NID_BG)
                            = (if Version = 17 then 16383 else 77),
                   "message versions: message "
                   & MCat.Message_Kind_T'Image (Kind) & " of version"
                   & Natural'Image (Version) & ", NID_LRBG 16777215 for "
                   & "X = 1 only (6.6.3.3.2 [2]), got "
                   & Msg.Status_T'Image (Status));
         end loop;
      end loop;
      Start (W, MCat.Track_M38);
      Parse_W (17);
      Check (Status = Msg.Unknown_Message,
             "message versions: message 38 of an RBC of 1.1 does not exist "
             & "in X = 1 (6.5.1.6), got " & Msg.Status_T'Image (Status));
      Check (MCat.Message_Layout (Cat.Track_To_Train, 32, 16) = MCat.Current,
             "message versions: message 32, read before the version is "
             & "known, has the layout of 4.0.0 in X = 1 too");
   end Scenario_Message_Versions;

   --  The radio message (8.4.4) and the message list (8.5 to 8.7)
   procedure Scenario_Message is
      W      : Writer_T;
      M      : Msg.Message_T;
      Status : Msg.Status_T;
      OK     : Boolean;
      Track  : constant Cat.Direction_T := Cat.Track_To_Train;
      Train  : constant Cat.Direction_T := Cat.Train_To_Track;
   begin
      Check (MCat.Kind (Track, 24) = MCat.Track_M24
             and then MCat.Kind (Train, 136) = MCat.Train_M136
             and then MCat.Kind (Track, 1) = MCat.Unknown
             and then MCat.Kind (Train, 24) = MCat.Unknown,
             "message: the list of 8.5");
      --  constants of the generated catalogue: the compiler knows them
      pragma Warnings (Off, "condition*");
      Check (MCat.Field_Count (MCat.Track_M38) = 4
             and then MCat.Field_Count (MCat.Track_M24) = 6
             and then MCat.Field_Count (MCat.Train_M146) = 5,
             "message: 38 has no NID_LRBG (8.7.16), 146 two T_TRAIN");
      pragma Warnings (On, "condition*");

      --  24 General message: optional packets, 65 twice (8.4.1.4.2)
      Start (W, MCat.Track_M24);
      Put (W, Gradient);
      Put (W, TSR (1));
      Put (W, TSR (2));
      Put (W, Linking);
      Msg.Finish (W, OK);
      Msg.Parse (ETCS_Bits.Data (W), Track, Cat.RBC, M, Status);
      Check (OK and then Encodes_OK and then Status = Msg.Accepted,
             "message 24: accepted, got " & Msg.Status_T'Image (Status));
      Check (M.Kind = MCat.Track_M24 and then M.Count = 4
             and then M.Length = ETCS_Bits.Byte_Length (W)
             and then Msg.Value (M, ETCS_Variables.T_TRAIN) = 1003
             and then Msg.Value (M, ETCS_Variables.NID_BG) = 77
             and then Msg.Value (M, ETCS_Variables.L_MESSAGE)
                      = Unsigned_64 (M.Length),
             "message 24: header and index");
      declare
         R        : Reader_T;
         L        : T5.Packet_T;
         Expected : T5.Packet_T := Linking;
      begin
         Msg.Open_Packet (M, 4, R);
         T5.Decode (R, L, OK);
         Expected.L_PACKET := L.L_PACKET;
         Check (OK and then L = Expected, "message 24: packet 5 decoded");
      end;

      --  a packet an RBC does not send (12), one 24 may not carry (15),
      --  twice an optional packet without repeat: indexed, both (8.4.1.4
      --  is a trackside rule, 9.4.8)
      Start (W, MCat.Track_M24);
      Put_Random (W, Cat.Track_P12);
      Check (Message_Status (W) = Msg.Wrong_Sender,
             "message 24: packet 12 not from an RBC");
      Start (W, MCat.Track_M24);
      Put_Random (W, Cat.Track_P15);
      Check (Message_Status (W) = Msg.Packet_Not_Allowed,
             "message 24: packet 15 not allowed");
      Start (W, MCat.Track_M24);
      Put (W, Gradient);
      Put (W, Gradient);
      Check (Message_Status (W) = Msg.Accepted,
             "message 24: packet 21 twice, taken");
      --  an unknown packet: passed over where optional packets may come
      Start (W, MCat.Track_M24);
      Put_Unknown (W, 200, Track => True, Extra => 9);
      Put (W, Gradient);
      Msg.Finish (W, OK);
      Msg.Parse (ETCS_Bits.Data (W), Track, Cat.RBC, M, Status);
      Check (Status = Msg.Accepted and then M.Unknown = 1
             and then M.Count = 2,
             "message 24: unknown packet 200 passed over");
      Start (W, MCat.Track_M38);
      Put_Unknown (W, 200, Track => True, Extra => 9);
      Check (Message_Status (W) = Msg.Packet_Not_Allowed,
             "message 38: no packet at all");

      --  3 Movement Authority: packet 15 mandatory, first
      Start (W, MCat.Track_M3);
      Put (W, Gradient);
      Check (Message_Status (W) = Msg.Missing_Packet,
             "message 3: packet 15 missing");
      Start (W, MCat.Track_M3);
      Put_Random (W, Cat.Track_P15);
      Put (W, Gradient);
      Check (Message_Status (W) = Msg.Accepted,
             "message 3: packet 15, then 21");
      Start (W, MCat.Track_M3);
      Put (W, Gradient);
      Put_Random (W, Cat.Track_P15);
      Check (Message_Status (W) = Msg.Missing_Packet,
             "message 3: packet 15 not first");

      --  38: four fields, no packet
      Start (W, MCat.Track_M38);
      Msg.Finish (W, OK);
      Msg.Parse (ETCS_Bits.Data (W), Track, Cat.RBC, M, Status);
      Check (Status = Msg.Accepted and then M.Count = 0
             and then M.Length = 7
             and then Msg.Value (M, ETCS_Variables.NID_BG) = 0,
             "message 38: 7 bytes, no NID_LRBG");

      --  train to track: 136 with its position report and options
      Start (W, MCat.Train_M136);
      Put (W, Position_Report);
      Put_Error (W, 3);
      Put_Random (W, Cat.Train_P44);
      Put_Random (W, Cat.Train_P44);
      Msg.Finish (W, OK);
      Msg.Parse (ETCS_Bits.Data (W), Train, Cat.RBC, M, Status);
      Check (Status = Msg.Accepted and then M.Count = 4
             and then Msg.Value (M, ETCS_Variables.NID_ENGINE) = 424242,
             "message 136: packets 0, 4, 44 twice (8.4.1.5.1)");
      declare
         R        : Reader_T;
         P        : R0.Packet_T;
         Expected : R0.Packet_T := Position_Report;
      begin
         Msg.Open_Packet (M, 1, R);
         R0.Decode (R, P, OK);
         Expected.L_PACKET := P.L_PACKET;
         Check (OK and then P = Expected,
                "message 136: the position report decoded");
      end;
      Start (W, MCat.Train_M136);
      Put_Random (W, Cat.Train_P1);
      Check (Message_Status (W, Train) = Msg.Accepted,
             "message 136: packet 1 for the position report");
      Start (W, MCat.Train_M136);
      Put_Error (W, 3);
      Check (Message_Status (W, Train) = Msg.Missing_Packet,
             "message 136: no position report");
      Start (W, MCat.Train_M136);
      Put (W, Position_Report);
      Put_Error (W, 3);
      Put_Error (W, 4);
      Check (Message_Status (W, Train) = Msg.Duplicate_Packet,
             "message 136: packet 4 twice (8.4.1.5)");
      Start (W, MCat.Train_M146);
      Check (Message_Status (W, Train) = Msg.Accepted,
             "message 146: no position report (8.4.4.7.2)");
      Start (W, MCat.Train_M129);
      Put (W, Position_Report);
      Check (Message_Status (W, Train) = Msg.Missing_Packet,
             "message 129: packet 11 missing");

      --  L_MESSAGE, NID_MESSAGE, cut messages
      Start (W, MCat.Track_M24);
      Put (W, Gradient);
      Put (W, Linking);
      Msg.Finish (W, OK);
      declare
         Data  : constant Byte_Array := ETCS_Bits.Data (W);
         Wrong : Natural := 0;
         Cut   : Natural := 0;
      begin
         declare
            D : Byte_Array := Data;
         begin
            Set_Bits (D, 8, 10, Unsigned_64 (D'Length + 1));
            Msg.Parse (D, Track, Cat.RBC, M, Status);
            Check (Status = Msg.Bad_Length, "message: L_MESSAGE too long");
            D := Data;
            Set_Bits (D, 0, 8, 1);
            Msg.Parse (D, Track, Cat.RBC, M, Status);
            Check (Status = Msg.Unknown_Message, "message: NID_MESSAGE 1");
         end;
         for K in 0 .. Data'Length - 1 loop
            declare
               D : Byte_Array := Data (Data'First .. Data'First + K - 1);
            begin
               if K >= 3 then
                  Set_Bits (D, 8, 10, Unsigned_64 (K));
               end if;
               Msg.Parse (D, Track, Cat.RBC, M, Status);
               if Status = Msg.Accepted then
                  --  only where a packet ends on the cut
                  Cut := Cut + 1;
                  if M.Count >= 2 then
                     Wrong := Wrong + 1;
                  end if;
               end if;
            end;
         end loop;
         --  a cut just after a packet (padding below 8 bits) is a
         --  shorter message, with fewer packets
         Check (Wrong = 0, "message: cut at every one of"
                & Img (Data'Length) & " bytes, never whole ("
                & Img (Cut) & " cuts after a packet)");
      end;
   end Scenario_Message;

   --  8.4.2 and SUBSET-036 4.3.1.2: a telegram has 210 or 830 user bits
   procedure Scenario_Telegram_Length is
      W      : Writer_T;
      T      : Tel.Telegram_T;
      Status : Tel.Status_T;
      OK     : Boolean;
   begin
      Tel.Write_Header (W, Header);
      Put_Version_Order (W);
      Tel.Finish (W, Tel.Short_Bits, OK);
      declare
         Data : constant Byte_Array := ETCS_Bits.Data (W);
      begin
         for Bits in 209 .. 211 loop
            Tel.Parse (Data, Bits, T, Status);
            Check (Status = (if Bits = 210 then Tel.Accepted
                             else Tel.Bad_Length),
                   "length: short telegram read as" & Img (Bits)
                   & " bits, got " & Tel.Status_T'Image (Status));
         end loop;
      end;
      ETCS_Bits.Clear (W);
      Tel.Write_Header (W, Header);
      Put (W, Linking);
      Tel.Finish (W, Tel.Long_Bits, OK);
      declare
         Data : constant Byte_Array := ETCS_Bits.Data (W);
      begin
         for Bits in 829 .. 830 loop
            Tel.Parse (Data, Bits, T, Status);
            Check (Status = (if Bits = 830 then Tel.Accepted
                             else Tel.Bad_Length),
                   "length: long telegram read as" & Img (Bits)
                   & " bits, got " & Tel.Status_T'Image (Status));
         end loop;
      end;
      --  the builder: 210 or 830 only
      for Bits in 209 .. 211 loop
         ETCS_Bits.Clear (W);
         Tel.Write_Header (W, Header);
         Tel.Finish (W, Bits, OK);
         Check (OK = (Bits = 210), "length: Finish at" & Img (Bits)
                & " bits " & (if OK then "builds" else "refuses"));
      end loop;
      ETCS_Bits.Clear (W);
      Tel.Write_Header (W, Header);
      Tel.Finish (W, 300, OK);
      Check (not OK, "length: Finish at 300 bits refuses");
   end Scenario_Telegram_Length;

   --  SUBSET-026 3.16.1.1.1: a spare value of a variable is not
   --  compliant, the telegram or message is rejected (Invalid_Value).
   --  Spare values above the largest one (Q_SCALE 7.5.1.129, V_TSR
   --  7.5.1.173, Q_LINKREACTION 7.5.1.117, Q_DIR 7.5.1.103), between the
   --  defined ones (M_MODETEXTDISPLAY 7.5.1.73, M_VERSION 7.5.1.79), of
   --  bitsets (M_LINEGAUGE 7.5.1.67.1, M_LINEAXLELOADCAT 7.5.1.67.2,
   --  NC_TRAIN 7.5.1.84) and of BCD numbers (NID_MN 7.5.1.91.1,
   --  NID_OPERATIONAL 7.5.1.92, NID_RADIO 7.5.1.95)
   procedure Scenario_Spare_Values is
      use ETCS_Variables;
      W  : Writer_T;
      OK : Boolean;

      --  A long telegram of one packet written by Put_It
      generic
         with procedure Put_It (W : in out Writer_T);
      function Telegram_Of return Tel.Status_T;
      function Telegram_Of return Tel.Status_T is
      begin
         ETCS_Bits.Clear (W);
         Tel.Write_Header (W, Header);
         Put_It (W);
         Tel.Finish (W, Tel.Long_Bits, OK);
         return Telegram_Status (W);
      end Telegram_Of;

      procedure Expect (Status   : Tel.Status_T;
                        Expected : Tel.Status_T;
                        What     : String) is
      begin
         Check (Status = Expected, "spare: " & What & ", got "
                & Tel.Status_T'Image (Status));
      end Expect;

      --  the packet under test, set before each Telegram_Of
      G    : T21.Packet_T;
      L    : T5.Packet_T;
      S    : T65.Packet_T;
      Text : T73.Packet_T;
      Net  : T45.Packet_T;
      Ver  : M_VERSION_T;

      procedure Put_G (W : in out Writer_T) is
      begin
         Put (W, G);
      end Put_G;
      procedure Put_L (W : in out Writer_T) is
      begin
         Put (W, L);
      end Put_L;
      procedure Put_S (W : in out Writer_T) is
      begin
         Put (W, S);
      end Put_S;
      procedure Put_Text (W : in out Writer_T) is
         Done : Boolean;
      begin
         T73.Encode (Text, W, Done);
         Encodes_OK := Encodes_OK and then Done;
      end Put_Text;
      procedure Put_Net (W : in out Writer_T) is
         Done : Boolean;
      begin
         T45.Encode (Net, W, Done);
         Encodes_OK := Encodes_OK and then Done;
      end Put_Net;
      procedure Put_Ver (W : in out Writer_T) is
      begin
         Put_Version_Order (W, Ver);
      end Put_Ver;
      procedure Put_Unknown_Dir (W : in out Writer_T) is
      begin
         ETCS_Bits.Write (W, 8, 200);
         ETCS_Bits.Write (W, 2, 3);        -- Q_DIR spare
         ETCS_Bits.Write (W, 13, 40);
         ETCS_Bits.Fill (W, 17, One => True);
      end Put_Unknown_Dir;

      function G_Status is new Telegram_Of (Put_G);
      function L_Status is new Telegram_Of (Put_L);
      function S_Status is new Telegram_Of (Put_S);
      function Text_Status is new Telegram_Of (Put_Text);
      function Net_Status is new Telegram_Of (Put_Net);
      function Ver_Status is new Telegram_Of (Put_Ver);
      function Unknown_Status is new Telegram_Of (Put_Unknown_Dir);

      --  Valid_Code through a variable, so that the compiler does not
      --  fold the constants
      Code : Unsigned_64;
      function Valid (Var : Variable_T; Value : Unsigned_64) return Boolean
      is
      begin
         Code := Value;
         return Valid_Code (Var, Code);
      end Valid;

      type U64_Array is array (Positive range <>) of Unsigned_64;
   begin
      Encodes_OK := True;
      --  above the largest value, in the packet, in a loop item
      G := Gradient;
      Expect (G_Status, Tel.Accepted, "packet 21, Q_SCALE 1");
      G.Q_SCALE := 3;
      Expect (G_Status, Tel.Invalid_Value, "packet 21, Q_SCALE 3");
      G := Gradient (Q_DIR => 3);
      Expect (G_Status, Tel.Invalid_Value, "packet 21, Q_DIR 3");
      S := TSR (1, V_TSR => 120);
      Expect (S_Status, Tel.Accepted, "packet 65, V_TSR 120 (600 km/h)");
      S := TSR (1, V_TSR => 121);
      Expect (S_Status, Tel.Invalid_Value, "packet 65, V_TSR 121");
      L := Linking;
      L.D_LINK_List (2).Q_LINKREACTION := 3;
      Expect (L_Status, Tel.Invalid_Value,
              "packet 5, Q_LINKREACTION 3 in the second item");
      L := Linking;
      L.D_LINK_List (3).Q_LINKREACTION := 3;
      Expect (L_Status, Tel.Accepted,
              "packet 5, Q_LINKREACTION 3 after the last item (not sent)");
      Expect (Unknown_Status, Tel.Invalid_Value,
              "unknown packet 200, Q_DIR 3");

      --  between the defined values
      Text.Q_DIR := 1;
      for V in M_MODETEXTDISPLAY_T loop
         Text.M_MODETEXTDISPLAY := V;
         Expect (Text_Status,
                 (if V in 9 .. 11 | 13 then Tel.Invalid_Value
                  else Tel.Accepted),
                 "packet 73, M_MODETEXTDISPLAY" & V'Image);
      end loop;
      Text.M_MODETEXTDISPLAY := 0;
      Text.M_MODETEXTDISPLAY_2 := 13;
      Expect (Text_Status, Tel.Invalid_Value,
              "packet 73, the second M_MODETEXTDISPLAY 13");
      for V in M_VERSION_T range 16 .. 50 loop
         Ver := V;
         Expect (Ver_Status,
                 (if V in 18 .. 31 | 36 .. 47 then Tel.Invalid_Value
                  else Tel.Accepted),
                 "packet 2, M_VERSION" & V'Image);
      end loop;

      --  BCD: NID_MN of packet 45, present when Q_NETWORKTYPE is 1 or 2
      Net.Q_DIR := 1;
      Net.Q_NETWORKTYPE := 1;
      Net.Has_NID_MN := True;
      Net.NID_MN := 16#123456#;
      Expect (Net_Status, Tel.Accepted, "packet 45, NID_MN 123456");
      Net.NID_MN := 16#1234FF#;
      Expect (Net_Status, Tel.Accepted, "packet 45, NID_MN 1234FF");
      Net.NID_MN := 16#FFFFFF#;
      Expect (Net_Status, Tel.Accepted,
              "packet 45, NID_MN FFFFFF (no digit, not spare)");
      Net.NID_MN := 16#12A456#;
      Expect (Net_Status, Tel.Invalid_Value, "packet 45, NID_MN digit A");
      Net.NID_MN := 16#1234E5#;
      Expect (Net_Status, Tel.Invalid_Value, "packet 45, NID_MN digit E");
      Net.NID_MN := 16#12F456#;
      Expect (Net_Status, Tel.Invalid_Value,
              "packet 45, NID_MN a digit after F");
      Net.Q_NETWORKTYPE := 0;
      Net.Has_NID_MN := False;
      Expect (Net_Status, Tel.Accepted,
              "packet 45, NID_MN absent (Q_NETWORKTYPE 0)");

      --  the other codes, by the variables
      Check (Valid (NID_OPERATIONAL, 16#1234_5678#)
             and then Valid (NID_OPERATIONAL, 16#1234_FFFF#)
             and then Valid (NID_OPERATIONAL, 16#9FFF_FFFF#)
             and then not Valid (NID_OPERATIONAL, 16#FFFF_FFFF#)
             and then not Valid (NID_OPERATIONAL, 16#1234_B678#)
             and then not Valid (NID_OPERATIONAL, 16#1234_F678#),
             "spare: NID_OPERATIONAL, digits A .. E, F only at the end,"
             & " FFFF FFFF");
      Check (Valid (NID_RADIO, 16#FFFF_FFFF_FFFF_FFFF#)
             and then Valid (NID_RADIO, 16#0036_1234_5678_FFFF#)
             and then Valid (NID_RADIO, 16#9999_9999_9999_9999#)
             and then not Valid (NID_RADIO, 16#0036_1234_5678_FFFE#)
             and then not Valid (NID_RADIO, 16#C036_1234_5678_FFFF#)
             and then not Valid (NID_RADIO, 16#F036_1234_5678_FFFF#),
             "spare: NID_RADIO, digits A .. E not used, FFFF FFFF FFFF"
             & " FFFF the short number");
      Check (not Valid (M_LINEGAUGE, 0) and then Valid (M_LINEGAUGE, 1)
             and then Valid (M_LINEGAUGE, 15)
             and then not Valid (M_LINEGAUGE, 16)
             and then not Valid (M_LINEGAUGE, 128),
             "spare: M_LINEGAUGE 0 and bits 4 .. 7");
      Check (not Valid (M_LINEAXLELOADCAT, 0)
             and then Valid (M_LINEAXLELOADCAT, 8191)
             and then not Valid (M_LINEAXLELOADCAT, 8192)
             and then not Valid (M_LINEAXLELOADCAT, 32768),
             "spare: M_LINEAXLELOADCAT 0 and bits 13 .. 15");
      Check (Valid (NC_TRAIN, 0) and then Valid (NC_TRAIN, 7)
             and then not Valid (NC_TRAIN, 8)
             and then not Valid (NC_TRAIN, 16384),
             "spare: NC_TRAIN bits 3 .. 14");
      Check (not Valid (M_MODE, 18) and then Valid (M_MODE, 17)
             and then not Valid (V_TSR, 127) and then Valid (T_TRAIN, 0)
             and then not Valid (Q_SCALE, 4),
             "spare: above the largest value, and a code wider than the"
             & " variable");

      --  a message variable: M_VERSION of message 32, Q_SCALE of 2
      declare
         V : Msg.Value_Array := Values_For (MCat.Track_M32);
      begin
         for Version in Unsigned_64 range 17 .. 49 loop
            V (7) := Version;
            ETCS_Bits.Clear (W);
            Msg.Write_Fields (W, MCat.Track_M32, V, OK);
            Check (Message_Status (W)
                   = (if Version in 18 .. 31 | 36 .. 47
                      then Msg.Invalid_Value else Msg.Accepted),
                   "spare: message 32, M_VERSION" & Version'Image);
         end loop;
         V := Values_For (MCat.Track_M2);
         V (7) := 3;
         ETCS_Bits.Clear (W);
         Msg.Write_Fields (W, MCat.Track_M2, V, OK);
         Check (Message_Status (W) = Msg.Invalid_Value,
                "spare: message 2, Q_SCALE 3");
      end;
      --  a packet of a message: NID_OPERATIONAL of packet 140 in 24
      declare
         P : T140.Packet_T;
      begin
         P.Q_DIR := 1;
         for Id of U64_Array'(16#1234_FFFF#, 16#FFFF_FFFF#, 16#12D4_FFFF#)
         loop
            P.NID_OPERATIONAL := NID_OPERATIONAL_T (Id);
            Start (W, MCat.Track_M24);
            T140.Encode (P, W, OK);
            Encodes_OK := Encodes_OK and then OK;
            Check (Message_Status (W)
                   = (if Id = 16#1234_FFFF# then Msg.Accepted
                      else Msg.Invalid_Value),
                   "spare: message 24, packet 140, NID_OPERATIONAL"
                   & Id'Image);
         end loop;
      end;
      Check (Encodes_OK, "spare: every packet encodes");
   end Scenario_Spare_Values;

   --  7.4.2 "Transmitted by", 8.5.3: what the sender may send. The
   --  packets a balise does not transmit (13 by a loop; 15, 57, 58, 63,
   --  64, 140 by an RBC; 143 by an RIU) are rejected in a telegram and
   --  accepted in a radio message of their sender; message 37 comes
   --  from an RIU only
   procedure Scenario_Senders is
      W      : Writer_T;
      OK     : Boolean;
      Status : Msg.Status_T;
      type Kind_Array is array (Positive range <>) of Cat.Known_Kind_T;
      Not_Balise : constant Kind_Array :=
        (Cat.Track_P13, Cat.Track_P15, Cat.Track_P57, Cat.Track_P58,
         Cat.Track_P63, Cat.Track_P64, Cat.Track_P140, Cat.Track_P143);
   begin
      Encodes_OK := True;
      for K of Not_Balise loop
         ETCS_Bits.Clear (W);
         Tel.Write_Header (W, Header);
         Put_Random (W, K);
         Tel.Finish (W, Tel.Long_Bits, OK);
         Check (OK and then Telegram_Status (W) = Tel.Wrong_Sender,
                "sender: packet" & Cat.NID_Of (K)'Image
                & " in a balise telegram rejected");
      end loop;
      ETCS_Bits.Clear (W);
      Tel.Write_Header (W, Header);
      Put_Random (W, Cat.Track_P5);
      Tel.Finish (W, Tel.Long_Bits, OK);
      Check (Telegram_Status (W) = Tel.Accepted,
             "sender: packet 5 (any sender) in a balise telegram");

      --  15 first in message 3, then 57, 58, 64, 140; 63 in 2
      Start (W, MCat.Track_M3);
      for K of Not_Balise (2 .. 7) loop
         if K /= Cat.Track_P63 then
            Put_Random (W, K);
         end if;
      end loop;
      Status := Message_Status (W);
      Check (Status = Msg.Accepted,
             "sender: packets 15, 57, 58, 64, 140 in message 3 from an"
             & " RBC, got " & Msg.Status_T'Image (Status));
      Start (W, MCat.Track_M2);
      Put_Random (W, Cat.Track_P63);
      Check (Message_Status (W) = Msg.Accepted,
             "sender: packet 63 in message 2 from an RBC");
      Start (W, MCat.Track_M24);
      Put_Random (W, Cat.Track_P143);
      Check (Message_Status (W, Sender => Cat.RIU) = Msg.Accepted,
             "sender: packet 143 in message 24 from an RIU");
      Start (W, MCat.Track_M24);
      Put_Random (W, Cat.Track_P143);
      Check (Message_Status (W) = Msg.Wrong_Sender,
             "sender: packet 143 in message 24 from an RBC");
      Start (W, MCat.Track_M24);
      Put_Random (W, Cat.Track_P57);
      Check (Message_Status (W, Sender => Cat.RIU) = Msg.Wrong_Sender,
             "sender: packet 57 in message 24 from an RIU");
      Start (W, MCat.Track_M24);
      Put_Random (W, Cat.Track_P13);
      Check (Message_Status (W) = Msg.Wrong_Sender,
             "sender: packet 13 (a loop's) in message 24 from an RBC");

      --  8.5.3: message 37 (infill MA) by an RIU only
      Start (W, MCat.Track_M37);
      Put_Random (W, Cat.Track_P136);
      Put_Random (W, Cat.Track_P12);
      Check (Message_Status (W, Sender => Cat.RIU) = Msg.Accepted,
             "sender: message 37 from an RIU");
      Start (W, MCat.Track_M37);
      Put_Random (W, Cat.Track_P136);
      Put_Random (W, Cat.Track_P12);
      Check (Message_Status (W) = Msg.Wrong_Sender,
             "sender: message 37 from an RBC");
      Start (W, MCat.Track_M3);
      Put_Random (W, Cat.Track_P15);
      Check (Message_Status (W, Sender => Cat.RIU) = Msg.Wrong_Sender,
             "sender: message 3 from an RIU");
      --  train to track: the receiver (8.5.2), message 153 to an RIU
      Start (W, MCat.Train_M153);
      Put (W, Position_Report);
      Check (Message_Status (W, Cat.Train_To_Track, Cat.RBC)
             = Msg.Wrong_Sender,
             "sender: message 153 (radio infill request) to an RBC");
      Check (Encodes_OK, "sender: every packet encodes");
   end Scenario_Senders;

   --  The core: telegrams and messages through the BTM and RTM ports
   procedure Scenario_Received is
      W      : Writer_T;
      OK     : Boolean;
      Before : Natural;
      Id     : constant Unsigned_64 :=
        ETCS_Variables.Balise_Group_Identity (123, 4567);

      function JRU_Event (Event : Natural) return Natural is
      begin
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = JRU and then Byte_At (I, 1) = Event then
               return I;
            end if;
         end loop;
         return 0;
      end JRU_Event;

      function Rejected_Telegrams return Natural is
         N : Natural := 0;
      begin
         for S in Tel.Status_T loop
            if S /= Tel.Accepted then
               N := N + EVC_Received.Telegram_Count (S);
            end if;
         end loop;
         return N;
      end Rejected_Telegrams;
   begin
      EVC_Core.Initialise;
      Reset_Capture;
      EVC_Core.Tick (100);
      Take;
      Check (not EVC_Received.Has_Telegram
             and then not EVC_Received.Has_Message,
             "received: nothing after power-up");

      --  a telegram
      Tel.Write_Header (W, Header);
      Put (W, Linking);
      Put (W, Gradient);
      Tel.Finish (W, Tel.Long_Bits, OK);
      Input (BTM, BTM_Of (ETCS_Bits.Data (W), ETCS_Bits.Position (W)));
      Check (not EVC_Received.Has_Telegram,
             "received: the telegram waits for the cycle");
      EVC_Core.Tick (100);
      Take;
      Check (EVC_Received.Has_Telegram
             and then EVC_Received.Telegram_Count (Tel.Accepted) = 1
             and then EVC_Received.Last_Telegram.Count = 2
             and then EVC_Received.Last_Telegram.Header = Header,
             "received: the telegram is kept");
      declare
         I : constant Natural := JRU_Event (2);
      begin
         Check (I /= 0 and then JRU_NID (I) = EVC_JRU_Messages.NID_Telegram
                and then Byte_At (I, 2) = Natural (Id and 16#FF#)
                and then Byte_At (I, 3) = Natural (Shift_Right (Id, 8)
                                                    and 16#FF#)
                and then Byte_At (I, 4) = Natural (Shift_Right (Id, 16)),
                "received: JRU event 2, the balise group");
      end;
      declare
         R        : Reader_T;
         L        : T5.Packet_T;
         Expected : T5.Packet_T := Linking;
      begin
         EVC_Received.Open_Telegram_Packet (1, R);
         T5.Decode (R, L, OK);
         Expected.L_PACKET := L.L_PACKET;
         Check (OK and then L = Expected,
                "received: packet 1 of the telegram decodes on demand");
      end;

      --  a radio message
      Start (W, MCat.Track_M24);
      Put (W, TSR (5));
      Msg.Finish (W, OK);
      Input (RTM, ETCS_Bits.Data (W));
      EVC_Core.Tick (100);
      Take;
      Check (EVC_Received.Has_Message
             and then EVC_Received.Message_Count (Msg.Accepted) = 1
             and then EVC_Received.Last_Message.Kind = MCat.Track_M24
             and then EVC_Received.Last_Message.Count = 1,
             "received: the message is kept");
      declare
         I : constant Natural := JRU_Event (3);
      begin
         Check (I /= 0 and then Byte_At (I, 2) = 24
                and then Byte_At (I, 3) = ETCS_Bits.Byte_Length (W),
                "received: JRU event 3, NID_MESSAGE and L_MESSAGE");
      end;
      declare
         D    : constant Byte_Array := ETCS_Bits.Data (W);
         Same : Boolean := True;
      begin
         for K in D'Range loop
            Same := Same
              and then JRU_Field (3, 24 + 8 * (K - D'First), 8)
                       = Natural (D (K));
         end loop;
         Check (Same and then JRU_Field (3, 0, 24) = 0,
                "SUBSET-027 4.2.4.9: the message 9 carries the RBC (none: "
                & "NID_C 0, NID_RBC 0) and the message as received");
      end;
      Check_Golden ("received_telegram_message");

      --  rejections, counted by reason; the last accepted one stays
      ETCS_Bits.Clear (W);
      Tel.Write_Header (W, Header (18));
      Put (W, Gradient);
      Tel.Finish (W, Tel.Long_Bits, OK);
      Input (BTM, BTM_Of (ETCS_Bits.Data (W), ETCS_Bits.Position (W)));
      EVC_Core.Tick (100);
      Take;
      Check (EVC_Received.Telegram_Count (Tel.Unsupported_Version) = 1
             and then EVC_Received.Last_Telegram.Count = 2
             --  SUBSET-027 4.3.1.1: every telegram received is recorded
             and then JRU_Event (2) /= 0,
             "received: version 1.2 (not valid, 7.5.1.79) rejected and counted");
      Input (RTM, RTM_Payload (5, 5));
      EVC_Core.Tick (100);
      Check (EVC_Received.Message_Count (Msg.Truncated) = 1
             and then EVC_Received.Last_Message.Count = 1,
             "received: a message of 5 bytes, truncated");

      --  a long telegram cut at every bit from the header on, through
      --  the port: the port takes 210 bits only (a short telegram, whose
      --  packets then go past the end), the others are not of its shape
      ETCS_Bits.Clear (W);
      Tel.Write_Header (W, Header);
      Put (W, Gradient);
      Put (W, Linking);
      Tel.Finish (W, Tel.Long_Bits, OK);
      Before := Rejected_Telegrams;
      declare
         Data        : constant Byte_Array := ETCS_Bits.Data (W);
         Bits        : constant Natural := ETCS_Bits.Position (W);
         Port_Before : constant Natural := EVC_Core.Rejected (BTM);
      begin
         for B in Tel.Header_Bits .. Bits - 1 loop
            Input (BTM, BTM_Of (Data, B));
            EVC_Core.Tick (100);
            Take;
         end loop;
         Check (Rejected_Telegrams - Before = 1
                and then EVC_Received.Telegram_Count (Tel.Truncated) = 1
                and then EVC_Core.Rejected (BTM) - Port_Before
                         = Bits - Tel.Header_Bits - 1
                and then EVC_Received.Telegram_Count (Tel.Accepted) = 1,
                "received: cut at every bit from 50 to" & Img (Bits - 1)
                & ", every one rejected (210 by the parser, the others"
                & " by the port)");
      end;

      --  a spare value (3.16.1.1.1), and what only an RIU sends: counted,
      --  not kept
      ETCS_Bits.Clear (W);
      Tel.Write_Header (W, Header);
      Put (W, TSR (7, V_TSR => 121));
      Tel.Finish (W, Tel.Long_Bits, OK);
      Input (BTM, BTM_Of (ETCS_Bits.Data (W), ETCS_Bits.Position (W)));
      Start (W, MCat.Track_M37);
      Put_Random (W, Cat.Track_P136);
      Put_Random (W, Cat.Track_P12);
      Msg.Finish (W, OK);
      Input (RTM, ETCS_Bits.Data (W));
      Start (W, MCat.Track_M24);
      Put (W, TSR (5, V_TSR => 127));
      Msg.Finish (W, OK);
      Input (RTM, ETCS_Bits.Data (W));
      EVC_Core.Tick (100);
      Take;
      Check (EVC_Received.Telegram_Count (Tel.Invalid_Value) = 1
             and then EVC_Received.Last_Telegram.Count = 2
             and then EVC_Received.Message_Count (Msg.Wrong_Sender) = 1
             and then EVC_Received.Message_Count (Msg.Invalid_Value) = 1
             and then EVC_Received.Last_Message.Kind = MCat.Track_M24
             and then EVC_Received.Last_Message.Count = 1
             --  a message and a telegram are recorded at reception, the
             --  refused ones too (3.16.3.1.1.2, SUBSET-027 4.3.1.1)
             and then JRU_Event (2) /= 0 and then JRU_Event (3) /= 0,
             "received: V_TSR spare in a telegram and in a message,"
             & " message 37 from the RBC session: counted, not kept");

      --  more than a balise group in one cycle
      ETCS_Bits.Clear (W);
      Tel.Write_Header (W, Header);
      Put (W, Gradient);
      Tel.Finish (W, Tel.Long_Bits, OK);
      for I in 1 .. 9 loop
         Input (BTM, BTM_Of (ETCS_Bits.Data (W), ETCS_Bits.Position (W)));
      end loop;
      EVC_Core.Tick (100);
      Take;
      Check (EVC_Core.Overflowed (BTM) = 1
             and then EVC_Received.Telegram_Count (Tel.Accepted) = 9,
             "received: 9 telegrams in a cycle, 8 kept, 1 dropped");
      EVC_Core.Initialise;
      Check (not EVC_Received.Has_Telegram
             and then EVC_Received.Telegram_Count (Tel.Accepted) = 0,
             "received: Initialise forgets");
   end Scenario_Received;


   --  SUBSET-026 3.16.1.1.1 with the tables of chapter 6: a variable
   --  whose table chapter 6 replaces is judged by the table of the
   --  sender's version, in a packet of the layout of 4.0.0 (M_LEVELTR of
   --  packet 41, M_LEVELTEXTDISPLAY of packet 73: 6.5.1.5.27.4, .5, for
   --  X = 2 by 6.5.2.3.9.2, 6.5.2.3.10.1; the scan by that table only
   --  where the reader translates the values) and in a layout of an older
   --  version (NC_DIFF of packet 27, 6.5.1.5.34; Q_TEXTCONFIRM and
   --  M_LEVELTEXTDISPLAY of packet 72, 6.5.1.5.35, 6.5.1.5.27.4): a value
   --  of X = 1 spare in 4.0.0 is valid in that version and the reverse
   procedure Scenario_Version_Tables is
      use ETCS_Variables;
      package T41 renames ETCS_Track_Packets.P41;
      package T27 renames ETCS_Track_Packets.P27_V1_0;
      package T72 renames ETCS_Track_Packets.P72_V1_0;
      W     : Writer_T;
      OK    : Boolean;
      Text  : T73.Packet_T;
      Order : T41.Packet_T;
      Speed : T27.Packet_T;
      Old   : T72.Packet_T;

      --  a long telegram of the version holding Text or Order
      function Status_Of (Version : M_VERSION_T; Is_Text : Boolean)
        return Tel.Status_T
      is
         Done : Boolean;
      begin
         ETCS_Bits.Clear (W);
         Tel.Write_Header (W, Header (Version));
         if Is_Text then
            T73.Encode (Text, W, Done);
         else
            T41.Encode (Order, W, Done);
         end if;
         Check (Done, "version tables: the packet encoded");
         Tel.Finish (W, Tel.Long_Bits, OK);
         return Telegram_Status (W);
      end Status_Of;

      --  a long telegram of 1.0 holding Old (Is_Text) or Speed, and
      --  whether the reader of the packet takes it (EVC_Air_Gap)
      procedure Old_Status (Is_Text : Boolean;
                            Status  : out Tel.Status_T;
                            Taken   : out Boolean)
      is
         Done : Boolean;
         R    : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
         P27  : ETCS_Track_Packets.P27.Packet_T;
         P73  : T73.Packet_T;
      begin
         ETCS_Bits.Clear (W);
         if Is_Text then
            T72.Encode (Old, W, Done);
         else
            T27.Encode (Speed, W, Done);
         end if;
         ETCS_Bits.Load (R, ETCS_Bits.Data (W), ETCS_Bits.Position (W));
         if Is_Text then
            EVC_Air_Gap.Decode_73 (R, Cat.Track_P72_V1_0, False, P73, Taken);
         else
            EVC_Air_Gap.Decode_27 (R, Cat.Track_P27_V1_0, 0, P27, Taken);
         end if;
         ETCS_Bits.Clear (W);
         Tel.Write_Header (W, Header (16));
         if Is_Text then
            T72.Encode (Old, W, Done);
         else
            T27.Encode (Speed, W, Done);
         end if;
         Check (Done, "version tables: the packet of 1.0 encoded, text "
                & Is_Text'Image & Old.M_LEVELTEXTDISPLAY'Image
                & Speed.NC_DIFF_List (1).NC_DIFF'Image);
         Tel.Finish (W, Tel.Long_Bits, OK);
         Status := Telegram_Status (W);
      end Old_Status;

      Status : Tel.Status_T;
      Taken  : Boolean;
   begin
      Text.Q_DIR := 1;
      Text.M_LEVELTEXTDISPLAY := 5;
      Check (Status_Of (34, True) = Tel.Accepted,
             "packet 73 of 2.2, M_LEVELTEXTDISPLAY 5 (6.5.1.5.27.4)");
      Check (Status_Of (48, True) = Tel.Invalid_Value,
             "packet 73 of 3.0, M_LEVELTEXTDISPLAY 5 spare (7.5.1.66)");
      Text.M_LEVELTEXTDISPLAY := 6;
      Check (Status_Of (35, True) = Tel.Invalid_Value,
             "packet 73 of 2.3, M_LEVELTEXTDISPLAY 6 spare (6.5.1.5.27.4)");
      --  M_LEVELTR 4 is defined in X = 2 (6.5.1.5.27.5 by 6.5.2.3.10.1)
      --  and translated by its reader (6.6.5.2.1): the scan judges it by
      --  the table of the telegram's version
      Order.Q_DIR := 1;
      Order.M_LEVELTR := 4;
      Check (T41.Valid (Order, 33) and then T41.Valid (Order, 16)
             and then not T41.Valid (Order, 48)
             and then not T41.Valid (Order),
             "packet 41, M_LEVELTR 4 valid in 2.1 and 1.0 (6.5.1.5.27.5), "
             & "spare in 3.0 (7.5.1.67)");
      Check (Status_Of (33, False) = Tel.Accepted,
             "packet 41 of 2.1, M_LEVELTR 4 (6.5.1.5.27.5): the telegram "
             & "used, the value translated by its reader (6.6.5.2.1)");
      Check (Status_Of (48, False) = Tel.Invalid_Value,
             "packet 41 of 3.0, M_LEVELTR 4 spare (7.5.1.67)");
      Order.M_LEVELTR := 5;
      Check (not T41.Valid (Order, 33),
             "packet 41 of 2.1, M_LEVELTR 5 spare (6.5.1.5.27.5)");

      --  the layouts of X = 1
      Check (T27.Valid (Speed) and then T72.Valid (Old),
             "version tables: the layouts of X = 1 valid at 0");
      for V in NC_DIFF_T loop
         Speed.N_ITER := 1;
         Speed.NC_DIFF_List (1).NC_DIFF := V;
         Check (T27.Valid (Speed) = (V <= 13),
                "packet 27 of 1.0, NC_DIFF" & V'Image & " (6.5.1.5.34)");
         Check (Is_Valid (V) = (V <= 2),
                "NC_DIFF" & V'Image & " of 4.0.0 (7.5.1.83)");
      end loop;
      for V in Q_TEXTCONFIRM_T loop
         Old.Q_TEXTCONFIRM := V;
         Check (T72.Valid (Old) = (V <= 2),
                "packet 72 of 1.0, Q_TEXTCONFIRM" & V'Image
                & " (6.5.1.5.35)");
         Check (Is_Valid (V),
                "Q_TEXTCONFIRM" & V'Image & " of 4.0.0 (7.5.1.138)");
      end loop;
      Old.Q_TEXTCONFIRM := 0;
      Old.M_LEVELTEXTDISPLAY := 5;
      Check (T72.Valid (Old),
             "packet 72 of 1.0, M_LEVELTEXTDISPLAY 5 (6.5.1.5.27.4)");

      --  3.16.1.1.1 for a translated layout of an older version: the scan
      --  judges it by the tables of its version, and its reader takes
      --  every value they define
      for V in M_LEVELTEXTDISPLAY_T loop
         Old.M_LEVELTEXTDISPLAY := V;
         --  1 (NTC) is followed by its NID_NTC in the layout
         Old.Has_NID_NTC := V = 1;
         Old_Status (True, Status, Taken);
         Check ((Status = Tel.Accepted) = (V <= 5) and then Taken = (V <= 5)
                and then (V <= 5 or else Status = Tel.Invalid_Value),
                "telegram of 1.0, packet 72 with M_LEVELTEXTDISPLAY" & V'Image
                & " (6.5.1.5.27.4): accepted and read, or Invalid_Value, got "
                & Status'Image & Taken'Image);
      end loop;
      Old.M_LEVELTEXTDISPLAY := 0;
      Old.Has_NID_NTC := False;
      for V in NC_DIFF_T loop
         Speed.N_ITER := 1;
         Speed.NC_DIFF_List (1).NC_DIFF := V;
         Old_Status (False, Status, Taken);
         Check ((Status = Tel.Accepted) = (V <= 13) and then Taken = (V <= 13)
                and then (V <= 13 or else Status = Tel.Invalid_Value),
                "telegram of 1.0, packet 27 with NC_DIFF" & V'Image
                & " (6.5.1.5.34): accepted and read, or Invalid_Value, got "
                & Status'Image & Taken'Image);
      end loop;
      Speed.N_ITER := 0;
      for V in M_MODETEXTDISPLAY_T loop
         Check (Is_Valid (V, 16) = (V not in 3 | 5 | 9 .. 13)
                and then Is_Valid (V, 33) = (V not in 3 | 5 | 9 .. 11 | 13)
                and then Is_Valid (V, 48) = (V not in 9 .. 11 | 13),
                "M_MODETEXTDISPLAY" & V'Image
                & " by 6.5.1.5.29, 6.5.2.3.1.1.4 and 7.5.1.73");
         --  the table of an RBC of 2.2 (6.5.2.3.6.2), a balise of 2.2
         --  and an RBC of 2.3 keeping 7.5.1.73
         Check (Is_Valid (V, 34, From_RBC) = (V not in 5 | 9 .. 11 | 13)
                and then Is_Valid (V, 34) = Is_Valid (V)
                and then Is_Valid (V, 35, From_RBC) = Is_Valid (V),
                "M_MODETEXTDISPLAY" & V'Image & " of an RBC of 2.2 by "
                & "6.5.2.3.6.2");
      end loop;
      Text.M_LEVELTEXTDISPLAY := 0;
      Text.M_MODETEXTDISPLAY := 5;
      Check (Status_Of (34, True) = Tel.Accepted,
             "packet 73 of a telegram of 2.2, M_MODETEXTDISPLAY 5 (7.5.1.73)");
      for S in Cat.Sender_T loop
         declare
            R     : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
            Done  : Boolean;
            Valid : Boolean;
         begin
            ETCS_Bits.Clear (W);
            T73.Encode (Text, W, Done);
            ETCS_Bits.Load (R, ETCS_Bits.Data (W), ETCS_Bits.Position (W));
            Cat.Check (Cat.Track_P73, 34, R, Done, Valid, S);
            Check (Done and then Valid = Cat."/=" (S, Cat.RBC),
                   "packet 73 of 2.2 from " & S'Image
                   & ", M_MODETEXTDISPLAY 5: spare for an RBC only "
                   & "(6.5.2.3.6.2)");
         end;
      end loop;
   end Scenario_Version_Tables;

   procedure Scenario_Version_Send_Tables is
      use ETCS_Variables;
      type Versions_T is array (1 .. 7) of Natural;
      Versions : constant Versions_T := (16, 17, 32, 33, 34, 35, 48);
      Wrong    : Natural := 0;

      procedure Expect (Got, Want : Boolean; What : String) is
      begin
         if Got /= Want then
            Wrong := Wrong + 1;
            if Wrong <= 4 then
               Check (False, "send tables: " & What & " valid " & Got'Image);
            end if;
         end if;
      end Expect;
   begin
      for V of Versions loop
         for X in M_ERROR_T loop
            Expect (Is_Valid (X, V),
                    X <= (if V <= 17 then 7 elsif V <= 33 then 8 else 10),
                    "M_ERROR" & X'Image & " in" & V'Image
                    & " (6.5.1.5.27.1, 6.5.2.3.5.1, 7.5.1.64)");
         end loop;
         for X in M_LEVEL_T loop
            Expect (Is_Valid (X, V), X <= (if V <= 35 then 4 else 3),
                    "M_LEVEL" & X'Image & " in" & V'Image
                    & " (6.5.1.5.27.3, 6.5.2.3.9.2, 7.5.1.65)");
         end loop;
         for X in M_LOADINGGAUGE_T loop
            Expect (Is_Valid (X, V), V <= 17 or else X <= 4,
                    "M_LOADINGGAUGE" & X'Image & " in" & V'Image
                    & " (6.5.1.5.27.2, 7.5.1.68)");
         end loop;
         for X in M_MODE_T loop
            for S in Sender_Kind_T loop
               Expect (Is_Valid (X, V, S),
                       X <= (if V = 34 and then S = From_RBC then 16 else 17),
                       "M_MODE" & X'Image & " in" & V'Image & " for "
                       & S'Image & " (6.5.2.3.6.1, 7.5.1.72)");
            end loop;
         end loop;
         for X in NC_TRAIN_T loop
            Expect (Is_Valid (X, V), X < (if V <= 17 then 16384 else 8),
                    "NC_TRAIN" & X'Image & " in" & V'Image
                    & " (6.5.1.5.34.1, 7.5.1.84)");
         end loop;
         for X in Q_EMERGENCYSTOP_T loop
            Expect (Is_Valid (X, V), V > 17 or else X <= 2,
                    "Q_EMERGENCYSTOP" & X'Image & " in" & V'Image
                    & " (6.5.1.5.34.4, 7.5.1.107)");
         end loop;
         for X in V_TRAIN_T loop
            Expect (Is_Valid (X, V),
                    X <= 120 or else (V > 34 and then X = 127),
                    "V_TRAIN" & X'Image & " in" & V'Image
                    & " (6.5.1.5.35.2, 6.5.2.3.8.2, 7.5.1.172)");
         end loop;
      end loop;
      Check (Wrong = 0, "send tables: M_ERROR, M_LEVEL, M_LOADINGGAUGE, "
             & "M_MODE, NC_TRAIN, Q_EMERGENCYSTOP, V_TRAIN by the version "
             & "of the receiver, code by code, wrong" & Wrong'Image);
      declare
         P  : ETCS_Train_Packets.P0.Packet_T;
         P4 : ETCS_Train_Packets.P4.Packet_T;
      begin
         P.M_LEVEL := 4;
         Check (ETCS_Train_Packets.P0.Valid (P, 34, From_RBC)
                and then ETCS_Train_Packets.P0.Valid (P, 35, From_RBC)
                and then not ETCS_Train_Packets.P0.Valid (P, 48, From_RBC),
                "send tables: packet 0 with M_LEVEL 4 valid for an RBC of "
                & "2.2 and 2.3 (6.5.2.3.9.2), not of 3.0");
         P.M_LEVEL := 3;
         P.M_MODE := M_MODE_Supervised_Manoeuvre;
         Check (not ETCS_Train_Packets.P0.Valid (P, 34, From_RBC)
                and then ETCS_Train_Packets.P0.Valid (P, 34, From_RIU)
                and then ETCS_Train_Packets.P0.Valid (P, 35, From_RBC),
                "send tables: packet 0 with M_MODE 17 spare for an RBC of "
                & "2.2 only (6.5.2.3.6.1)");
         P.M_MODE := M_MODE_Full_Supervision;
         P.V_TRAIN := V_TRAIN_Standstill;
         Check (not ETCS_Train_Packets.P0.Valid (P, 34, From_RBC)
                and then ETCS_Train_Packets.P0.Valid (P, 35, From_RBC),
                "send tables: packet 0 with V_TRAIN 127 spare for 2.2 "
                & "(6.5.2.3.8.2), the standstill for 2.3");
         P4.M_ERROR := 8;
         Check (not ETCS_Train_Packets.P4.Valid (P4, 16)
                and then ETCS_Train_Packets.P4.Valid (P4, 33),
                "send tables: packet 4 with M_ERROR 8 spare for 1.0 "
                & "(6.5.1.5.27.1), valid for 2.1 (6.5.2.3.5.1)");
         P4.M_ERROR := 9;
         Check (not ETCS_Train_Packets.P4.Valid (P4, 32)
                and then ETCS_Train_Packets.P4.Valid (P4, 34),
                "send tables: packet 4 with M_ERROR 9 spare for 2.0, valid "
                & "for 2.2 (7.5.1.64)");
      end;
   end Scenario_Version_Send_Tables;

   --  6.5.1.5.34.4, 7.5.1.107: the message 147 read as the on-board
   --  writes it (Write_Fields, Encode_0 by the version) to an RBC of the
   --  M_VERSION code Version, its Q_EMERGENCYSTOP judged by that version
   procedure Scenario_Version_Message_Fields is
      type Natural_Array is array (Positive range <>) of Natural;
      W      : Writer_T;
      M      : Msg.Message_T;
      Status : Msg.Status_T;
      OK     : Boolean;

      function Status_Of (Q : Unsigned_64; Version : Natural)
        return Msg.Status_T
      is
         V : Msg.Value_Array := (others => 0);
      begin
         V (5) := 3;
         V (6) := Q;
         ETCS_Bits.Clear (W);
         Msg.Write_Fields (W, MCat.Train_M147, V, Version, (others => 0),
                           OK);
         EVC_Air_Gap.Encode_0 ((others => <>), True,
                               ETCS_Variables.M_VERSION_T (Version), W, OK);
         Msg.Finish (W, OK);
         Msg.Parse (ETCS_Bits.Data (W), Cat.Train_To_Track, Cat.RBC, M,
                    Status, Version);
         return Status;
      end Status_Of;
   begin
      for Version in 16 .. 17 loop
         Status := Status_Of (3, Version);
         Check (Status = Msg.Invalid_Value,
                "message fields: a 147 with Q_EMERGENCYSTOP 3 to an RBC "
                & "of" & Version'Image & " is spare (6.5.1.5.34.4), got "
                & Msg.Status_T'Image (Status));
         Status := Status_Of (2, Version);
         Check (Status = Msg.Accepted and then M.Values (6) = 2,
                "message fields: a 147 with Q_EMERGENCYSTOP 2 to an RBC "
                & "of" & Version'Image & " valid, got "
                & Msg.Status_T'Image (Status));
      end loop;
      for Version of Natural_Array'(32, 35, 48) loop
         Status := Status_Of (3, Version);
         Check (Status = Msg.Accepted and then M.Values (6) = 3,
                "message fields: a 147 with Q_EMERGENCYSTOP 3 to an RBC "
                & "of" & Version'Image & " valid (7.5.1.107), got "
                & Msg.Status_T'Image (Status));
      end loop;
   end Scenario_Version_Message_Fields;

   --  6.5.2.3.1.2.1, 7.3.3.4: the common optional packets of a message of
   --  an RBC of 2.0 or 2.1 have no packet 67: a message 3 with one is
   --  refused as a packet the message does not allow (reported as an
   --  inconsistent message); from an RBC of 2.2 or 3.0 it is taken
   procedure Scenario_Packet_67_By_Version is
      type Natural_Array is array (Positive range <>) of Natural;
      W      : Writer_T;
      M      : Msg.Message_T;
      Status : Msg.Status_T;
      OK     : Boolean;
   begin
      for Version of Natural_Array'(32, 33, 34, 48) loop
         Start (W, MCat.Track_M3);
         Put_Random (W, Cat.Track_P15);
         Put_Random (W, Cat.Track_P67);
         Msg.Finish (W, OK);
         Msg.Parse (ETCS_Bits.Data (W), Cat.Track_To_Train, Cat.RBC, M,
                    Status, Version);
         Check (OK
                  and then (if Version <= 33
                            then Status = Msg.Packet_Not_Allowed
                            else Status = Msg.Accepted),
                "packet 67: a message 3 with a packet 67 from an RBC of"
                & Version'Image
                & (if Version <= 33 then " not allowed (6.5.2.3.1.2.1)"
                   else " taken (8.4.4.4.1.1)")
                & ", got " & Msg.Status_T'Image (Status));
      end loop;
   end Scenario_Packet_67_By_Version;

   procedure Scenario_Bits_Read_Equal is
      Length : constant := 16;
      Data   : EVC_Bytes.Byte_Array (1 .. Length);
      Reads  : Natural := 0;
      Bad    : Natural := 0;
      Seed   : Unsigned_32 := 16#9E37_79B9#;

      --  bit N of Data, 0 the most significant bit of its first byte
      function Ref_Bit (N : Natural) return Unsigned_64 is
        (Unsigned_64 (Shift_Right (Data (1 + N / 8), 7 - N mod 8) and 1));
   begin
      for I in Data'Range loop
         Seed := Seed * 1_664_525 + 1_013_904_223;
         Data (I) := EVC_Bytes.Byte (Shift_Right (Seed, 24));
      end loop;
      for Start in 0 .. 8 * Length - 1 loop
         for W in 1 .. Natural'Min (64, 8 * Length - Start) loop
            declare
               R    : ETCS_Bits.Reader (Length);
               V    : Unsigned_64;
               Ref  : Unsigned_64 := 0;
               Left : Natural := Start;
            begin
               ETCS_Bits.Load (R, Data, 8 * Length);
               while Left > 0 loop
                  ETCS_Bits.Read (R, Natural'Min (Left, 64), V);
                  Left := Left - Natural'Min (Left, 64);
               end loop;
               ETCS_Bits.Read (R, W, V);
               for K in 0 .. W - 1 loop
                  Ref := Shift_Left (Ref, 1) or Ref_Bit (Start + K);
               end loop;
               Reads := Reads + 1;
               if V /= Ref or else ETCS_Bits.Failed (R)
                 or else ETCS_Bits.Position (R) /= Start + W
               then
                  Bad := Bad + 1;
               end if;
               --  one bit past the end: failed, 0, the position kept
               if Start + W = 8 * Length then
                  ETCS_Bits.Read (R, 1, V);
                  if V /= 0 or else not ETCS_Bits.Failed (R)
                    or else ETCS_Bits.Position (R) /= Start + W
                  then
                     Bad := Bad + 1;
                  end if;
               end if;
            end;
         end loop;
      end loop;
      Check (Bad = 0, "ETCS_Bits.Read reads what the bit-by-bit reading "
             & "read (7.3.2.10), fails past the end: differing"
             & Bad'Image & " of" & Reads'Image);
   end Scenario_Bits_Read_Equal;

end EVC_Test_Language;
