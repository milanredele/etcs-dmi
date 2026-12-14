--  ETCS on-board (EVC)
--  The translations of the older layouts into the packets of the
--  current version (see the specification).

with ETCS_Track_Packets.P44_V1_0;
with ETCS_Track_Packets.P45_V1_0;
with ETCS_Track_Packets.P45_V2_0;
with ETCS_Track_Packets.P245_V2_3;
with ETCS_Track_Packets.P72_V2_0;
with ETCS_Track_Packets.P76_V2_0;
with ETCS_Track_Packets.P203_V1_0;
with ETCS_Track_Packets.P39_V1_0;
with ETCS_Track_Packets.P239_V1_0;
with ETCS_Track_Packets.P206_V1_0;
with ETCS_Track_Packets.P79_V1_0;
with ETCS_Track_Packets.P70_V1_0;
with ETCS_Track_Packets.P207_V1_0;
with Interfaces;
with ETCS_Train_Packets.P0_V1_0;
with ETCS_Train_Packets.P1_V1_0;
with ETCS_Train_Packets.P11_V1_0;
with EVC_Levels;

package body EVC_Air_Gap
  with SPARK_Mode => On
is

   package P70 renames ETCS_Track_Packets.P70;
   package O70 renames ETCS_Track_Packets.P70_V2_0;

   --  One item of the loop of packet 70, translated as its packet
   function To_Current (I : O70.D_SUITABILITY_Item)
                        return P70.D_SUITABILITY_Item
   is (D_SUITABILITY         => I.D_SUITABILITY,
       Q_SUITABILITY         => I.Q_SUITABILITY,
       Has_M_LINEGAUGE       => I.Has_M_LINEGAUGE,
       M_LINEGAUGE           => I.M_LINEGAUGE,
       Has_M_LINEAXLELOADCAT => I.Has_M_AXLELOADCAT,
       M_LINEAXLELOADCAT     => (if I.Has_M_AXLELOADCAT
                                 then Line_Of (I.M_AXLELOADCAT) else 0),
       Has_M_VOLTAGE         => I.Has_M_VOLTAGE,
       M_VOLTAGE             => I.M_VOLTAGE,
       Has_NID_CTRACTION     => I.Has_NID_CTRACTION,
       NID_CTRACTION         => I.NID_CTRACTION);

   function To_Current (O : O70.Packet_T) return P70.Packet_T is
      P : P70.Packet_T;
   begin
      P.Q_DIR := O.Q_DIR;
      P.L_PACKET := O.L_PACKET;
      P.Q_SCALE := O.Q_SCALE;
      P.Q_TRACKINIT := O.Q_TRACKINIT;
      P.Has_D_TRACKINIT := O.Has_D_TRACKINIT;
      P.D_TRACKINIT := O.D_TRACKINIT;
      P.Has_D_SUITABILITY := O.Has_D_SUITABILITY;
      P.D_SUITABILITY := O.D_SUITABILITY;
      P.Q_SUITABILITY := O.Q_SUITABILITY;
      P.Has_M_LINEGAUGE := O.Has_M_LINEGAUGE;
      P.M_LINEGAUGE := O.M_LINEGAUGE;
      P.Has_M_LINEAXLELOADCAT := O.Has_M_AXLELOADCAT;
      P.M_LINEAXLELOADCAT :=
        (if O.Has_M_AXLELOADCAT then Line_Of (O.M_AXLELOADCAT) else 0);
      P.Has_M_VOLTAGE := O.Has_M_VOLTAGE;
      P.M_VOLTAGE := O.M_VOLTAGE;
      P.Has_NID_CTRACTION := O.Has_NID_CTRACTION;
      P.NID_CTRACTION := O.NID_CTRACTION;
      P.N_ITER := O.N_ITER;
      for K in P.D_SUITABILITY_List'Range loop
         P.D_SUITABILITY_List (K) := To_Current (O.D_SUITABILITY_List (K));
      end loop;
      return P;
   end To_Current;

   procedure Decode_70 (R  : in out ETCS_Bits.Reader;
                        L  : ETCS_Catalogue.Layout_T;
                        P  : out ETCS_Track_Packets.P70.Packet_T;
                        OK : out Boolean)
   is
   begin
      case L is
         when ETCS_Catalogue.Current =>
            P70.Decode (R, P, OK);
         when ETCS_Catalogue.Track_P70_V2_0 =>
            declare
               O : O70.Packet_T;
            begin
               O70.Decode (R, O, OK);
               OK := OK and then O70.Valid (O);
               P := To_Current (O);
            end;
         when others =>
            P := (others => <>);
            OK := False;
      end case;
   end Decode_70;

   --  X = 2

   procedure Network_Type_Of_245
     (R : in out ETCS_Bits.Reader;
      T : in out ETCS_Variables.Q_NETWORKTYPE_T)
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""Decode"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      O  : ETCS_Track_Packets.P245_V2_3.Packet_T;
      OK : Boolean;
   begin
      ETCS_Track_Packets.P245_V2_3.Decode (R, O, OK);
      if OK and then ETCS_Track_Packets.P245_V2_3.Valid (O)
        and then O.Q_NETWORKTYPE in 1 | 2
      then
         T := O.Q_NETWORKTYPE;
      end if;
   end Network_Type_Of_245;

   --  6.6.3.2.3 [23]: the packet 45 of X = 1 that R reads, Level_2 its
   --  message's (Network_Context_T)
   procedure Decode_45_X1 (R       : in out ETCS_Bits.Reader;
                           Level_2 : Boolean;
                           P       : out ETCS_Track_Packets.P45.Packet_T;
                           OK      : out Boolean)
   is
      use type ETCS_Variables.NID_MN_T;
      O : ETCS_Track_Packets.P45_V1_0.Packet_T;
   begin
      P := (others => <>);
      ETCS_Track_Packets.P45_V1_0.Decode (R, O, OK);
      OK := OK and then ETCS_Track_Packets.P45_V1_0.Valid (O);
      P.Q_DIR := O.Q_DIR;
      P.L_PACKET := O.L_PACKET;
      if O.NID_MN /= X1_Special_MN then
         P.Q_NETWORKTYPE := 2;
         P.Has_NID_MN := True;
         P.NID_MN := O.NID_MN;
      elsif Level_2 then
         P.Q_NETWORKTYPE := 1;
      else
         P.Q_NETWORKTYPE := 0;
      end if;
   end Decode_45_X1;

   procedure Order_Level_2 (R     : in out ETCS_Bits.Reader;
                            P41   : Boolean;
                            Found : out Own_Table_T;
                            Q_DIR : out ETCS_Variables.Q_DIR_T)
   is
      pragma Warnings
        (GNATprove, Off, """Above_3"" is set by ""*"" but not used after*",
         Reason => "the table's origin is not asked here, only its levels");
      Above_3 : Boolean;
      OK      : Boolean;
      Has     : Boolean;
   begin
      Found := No_Order;
      if P41 then
         declare
            X : ETCS_Track_Packets.P41.Packet_T;
         begin
            Decode_41 (R, X, Above_3, OK);
            OK := OK and then ETCS_Track_Packets.P41.Valid (X);
            Q_DIR := X.Q_DIR;
            --  M_LEVELTR 3: level 2 (7.5.1.67; the 4 of an older sender
            --  read as 3, Level_Tr_Of)
            Has := X.M_LEVELTR = 3
              or else (for some I in 1 .. Natural (X.N_ITER) =>
                         X.M_LEVELTR_List (I).M_LEVELTR = 3);
         end;
      else
         declare
            X : ETCS_Track_Packets.P46.Packet_T;
         begin
            Decode_46 (R, X, Above_3, OK);
            OK := OK and then ETCS_Track_Packets.P46.Valid (X);
            Q_DIR := X.Q_DIR;
            Has := X.M_LEVELTR = 3
              or else (for some I in 1 .. Natural (X.N_ITER) =>
                         X.M_LEVELTR_List (I).M_LEVELTR = 3);
         end;
      end if;
      if OK then
         Found := (if Has then With_Level_2 else Without_Level_2);
      end if;
   end Order_Level_2;

   procedure Decode_45 (R  : in out ETCS_Bits.Reader;
                        L  : ETCS_Catalogue.Layout_T;
                        C  : Network_Context_T;
                        P  : out ETCS_Track_Packets.P45.Packet_T;
                        OK : out Boolean)
   is
      T : constant ETCS_Variables.Q_NETWORKTYPE_T := C.Type_245;
   begin
      case L is
         when ETCS_Catalogue.Current =>
            ETCS_Track_Packets.P45.Decode (R, P, OK);
         when ETCS_Catalogue.Track_P45_V1_0 =>
            Decode_45_X1 (R, C.Level_2, P, OK);
         when ETCS_Catalogue.Track_P45_V2_0 =>
            declare
               O : ETCS_Track_Packets.P45_V2_0.Packet_T;
            begin
               ETCS_Track_Packets.P45_V2_0.Decode (R, O, OK);
               OK := OK and then ETCS_Track_Packets.P45_V2_0.Valid (O);
               P := (Q_DIR         => O.Q_DIR,
                     L_PACKET      => O.L_PACKET,
                     Q_NETWORKTYPE => T,
                     Has_NID_MN    => T in 1 | 2,
                     NID_MN        => O.NID_MN,
                     others        => <>);
            end;
         when ETCS_Catalogue.Track_P245_V2_3 =>
            declare
               O : ETCS_Track_Packets.P245_V2_3.Packet_T;
            begin
               ETCS_Track_Packets.P245_V2_3.Decode (R, O, OK);
               OK := OK and then ETCS_Track_Packets.P245_V2_3.Valid (O)
                 and then O.Q_NETWORKTYPE = 0;
               P := (Q_DIR         => O.Q_DIR,
                     L_PACKET      => O.L_PACKET,
                     Q_NETWORKTYPE => 0,
                     others        => <>);
            end;
         when others =>
            P := (others => <>);
            OK := False;
      end case;
   end Decode_45;

   --  X = 1

   package P3 renames ETCS_Track_Packets.P3;
   package O3 renames ETCS_Track_Packets.P3_V1_0;
   use type ETCS_Variables.N_ITER_T;

   --  P the empty packet 3 (every component its default), written in
   --  place: an aggregate of the whole packet is a 4 KB temporary on a
   --  deep path of the stack
   procedure Clear_3 (P : out P3.Packet_T)
     with Post => True
   is
   begin
      for I in P.NID_C_List'Range loop
         P.NID_C_List (I) := 0;
      end loop;
      for I in P.V_NVKVINT_List'Range loop
         P.V_NVKVINT_List (I) := (others => <>);
      end loop;
      for I in P.Q_NVKVINTSET_List'Range loop
         P.Q_NVKVINTSET_List (I) := (others => <>);
      end loop;
      for I in P.L_NVKRINT_List'Range loop
         P.L_NVKRINT_List (I) := (others => <>);
      end loop;
      P.NID_PACKET := P3.NID;
      P.Q_DIR := 0;
      P.L_PACKET := 0;
      P.Q_SCALE := 0;
      P.D_VALIDNV := 0;
      P.NID_C := 0;
      P.N_ITER := 0;
      P.V_NVSHUNT := 0;
      P.V_NVSTFF := 0;
      P.V_NVONSIGHT := 0;
      P.V_NVLIMSUPERV := 0;
      P.V_NVUNFIT := 0;
      P.V_NVREL := 0;
      P.D_NVROLL := 0;
      P.Q_NVSBTSMPERM := 0;
      P.Q_NVEMRRLS := 0;
      P.Q_NVGUIPERM := 0;
      P.Q_NVSBFBPERM := 0;
      P.Q_NVINHSMICPERM := 0;
      P.V_NVALLOWOVTRP := 0;
      P.V_NVSUPOVTRP := 0;
      P.D_NVOVTRP := 0;
      P.T_NVOVTRP := 0;
      P.D_NVPOTRP := 0;
      P.M_NVCONTACT := 0;
      P.T_NVCONTACT := 0;
      P.M_NVDERUN := 0;
      P.D_NVSTFF := 0;
      P.Q_NVDRIVER_ADHES := 0;
      P.A_NVMAXREDADH1 := 0;
      P.A_NVMAXREDADH2 := 0;
      P.A_NVMAXREDADH3 := 0;
      P.Q_NVLOCACC := 0;
      P.M_NVAVADH := 0;
      P.M_NVEBCL := 0;
      P.Q_NVKINT := 0;
      P.Has_Q_NVKVINTSET := False;
      P.Q_NVKVINTSET := 0;
      P.Has_A_NVP12 := False;
      P.A_NVP12 := 0;
      P.A_NVP23 := 0;
      P.V_NVKVINT := 0;
      P.M_NVKVINT := 0;
      P.Has_M_NVKVINT_2 := False;
      P.M_NVKVINT_2 := 0;
      P.N_ITER_2 := 0;
      P.N_ITER_3 := 0;
      P.L_NVKRINT := 0;
      P.M_NVKRINT := 0;
      P.N_ITER_4 := 0;
      P.M_NVKTINT := 0;
   end Clear_3;

   procedure To_Current (O       : O3.Packet_T;
                         Country : ETCS_Variables.NID_C_T;
                         P       : out P3.Packet_T)
   is
   begin
      Clear_3 (P);
      P.Q_DIR := O.Q_DIR;
      P.L_PACKET := O.L_PACKET;
      P.Q_SCALE := O.Q_SCALE;
      P.D_VALIDNV := O.D_VALIDNV;
      if O.N_ITER = 0 then
         P.NID_C := Country;
      else
         P.NID_C := O.NID_C_List (1);
         P.N_ITER := O.N_ITER - 1;
         for K in 1 .. Natural (O.N_ITER) - 1 loop
            pragma Loop_Invariant (True);
            P.NID_C_List (K) := O.NID_C_List (K + 1);
         end loop;
      end if;
      P.V_NVSHUNT := O.V_NVSHUNT;
      P.V_NVSTFF := O.V_NVSTFF;
      P.V_NVONSIGHT := O.V_NVONSIGHT;
      P.V_NVLIMSUPERV := 20;
      P.V_NVUNFIT := O.V_NVUNFIT;
      P.V_NVREL := O.V_NVREL;
      P.D_NVROLL := O.D_NVROLL;
      P.Q_NVSBTSMPERM := O.Q_NVSBTSMPERM;
      P.Q_NVEMRRLS := O.Q_NVEMRRLS;
      P.V_NVALLOWOVTRP := O.V_NVALLOWOVTRP;
      P.V_NVSUPOVTRP := O.V_NVSUPOVTRP;
      P.D_NVOVTRP := O.D_NVOVTRP;
      P.T_NVOVTRP := O.T_NVOVTRP;
      P.D_NVPOTRP := O.D_NVPOTRP;
      P.M_NVCONTACT := O.M_NVCONTACT;
      P.T_NVCONTACT := O.T_NVCONTACT;
      P.M_NVDERUN := O.M_NVDERUN;
      P.D_NVSTFF := O.D_NVSTFF;
      P.Q_NVDRIVER_ADHES := O.Q_NVDRIVER_ADHES;
      P.Q_NVLOCACC := 12;
   end To_Current;

   procedure Decode_3 (R       : in out ETCS_Bits.Reader;
                       L       : ETCS_Catalogue.Layout_T;
                       Country : ETCS_Variables.NID_C_T;
                       P       : out ETCS_Track_Packets.P3.Packet_T;
                       OK      : out Boolean)
   is
   begin
      case L is
         when ETCS_Catalogue.Current =>
            P3.Decode (R, P, OK);
         when ETCS_Catalogue.Track_P3_V1_0 =>
            declare
               O : O3.Packet_T;
            begin
               O3.Decode (R, O, OK);
               OK := OK and then O3.Valid (O);
               To_Current (O, Country, P);
            end;
         when others =>
            Clear_3 (P);
            OK := False;
      end case;
   end Decode_3;

   --  X = 1, packet 27

   package P27 renames ETCS_Track_Packets.P27;
   package O27 renames ETCS_Track_Packets.P27_V1_0;

   --  Whether the specific SSP category C of X = 1 is a "Cant Deficiency"
   --  one of a category lower than or equal to Train_CD ({1})
   function Up_To (C        : ETCS_Variables.NC_DIFF_T;
                   Train_CD : ETCS_Variables.NC_CDTRAIN_T) return Boolean
   is (Category_Of (C).Defined and then not Category_Of (C).Other
       and then Natural (Category_Of (C).NC_CDDIFF) <= Natural (Train_CD));

   --  The Q_DIFF of the specific SSP category C of X = 1: 0 for a "Cant
   --  Deficiency" one, else 1 when it replaces the "Cant Deficiency" SSP
   --  (Replaces), 2 when not
   function Q_Of (C : ETCS_Variables.NC_DIFF_T; Replaces : Boolean)
                  return ETCS_Variables.Q_DIFF_T
   is (if not Category_Of (C).Other then 0
       elsif Replaces then 1 else 2);

   --  P the empty packet 27 (every component its default), written in
   --  place: an aggregate of the whole packet is a 6 KB temporary on the
   --  stack's deepest path
   procedure Clear_27 (P : out P27.Packet_T)
     with Post => True
   is
   begin
      for I in P.Q_DIFF_List'Range loop
         P.Q_DIFF_List (I) := (others => <>);
      end loop;
      for I in P.D_STATIC_List'Range loop
         P.D_STATIC_List (I) := (others => <>);
      end loop;
      P.NID_PACKET := P27.NID;
      P.Q_DIR := 0;
      P.L_PACKET := 0;
      P.Q_SCALE := 0;
      P.D_STATIC := 0;
      P.V_STATIC := 0;
      P.Q_FRONT := 0;
      P.N_ITER := 0;
      P.N_ITER_2 := 0;
   end Clear_27;

   procedure To_Current (O        : O27.Packet_T;
                         Train_CD : ETCS_Variables.NC_CDTRAIN_T;
                         P        : out P27.Packet_T)
   is
      Replaces : Boolean;
   begin
      Clear_27 (P);
      P.Q_DIR := O.Q_DIR;
      P.L_PACKET := O.L_PACKET;
      P.Q_SCALE := O.Q_SCALE;
      P.D_STATIC := O.D_STATIC;
      P.V_STATIC := O.V_STATIC;
      P.Q_FRONT := O.Q_FRONT;
      P.N_ITER := O.N_ITER;
      Replaces := (for all K in 1 .. Natural (O.N_ITER) =>
                     not Up_To (O.NC_DIFF_List (K).NC_DIFF, Train_CD));
      for K in 1 .. Natural (O.N_ITER) loop
         declare
            C : constant ETCS_Variables.NC_DIFF_T :=
              O.NC_DIFF_List (K).NC_DIFF;
         begin
            P.Q_DIFF_List (K) :=
              (Q_DIFF        => Q_Of (C, Replaces),
               Has_NC_CDDIFF => not Category_Of (C).Other,
               NC_CDDIFF     => Category_Of (C).NC_CDDIFF,
               Has_NC_DIFF   => Category_Of (C).Other,
               NC_DIFF       => Category_Of (C).NC_DIFF,
               V_DIFF        => O.NC_DIFF_List (K).V_DIFF);
         end;
      end loop;
      P.N_ITER_2 := O.N_ITER_2;
      for J in 1 .. Natural (O.N_ITER_2) loop
         declare
            I : O27.D_STATIC_Item renames O.D_STATIC_List (J);
         begin
            P.D_STATIC_List (J).D_STATIC := I.D_STATIC;
            P.D_STATIC_List (J).V_STATIC := I.V_STATIC;
            P.D_STATIC_List (J).Q_FRONT := I.Q_FRONT;
            P.D_STATIC_List (J).N_ITER := I.N_ITER;
            Replaces := (for all K in 1 .. Natural (I.N_ITER) =>
                           not Up_To (I.NC_DIFF_List (K).NC_DIFF, Train_CD));
            for K in 1 .. Natural (I.N_ITER) loop
               declare
                  C : constant ETCS_Variables.NC_DIFF_T :=
                    I.NC_DIFF_List (K).NC_DIFF;
               begin
                  P.D_STATIC_List (J).Q_DIFF_List (K) :=
                    (Q_DIFF        => Q_Of (C, Replaces),
                     Has_NC_CDDIFF => not Category_Of (C).Other,
                     NC_CDDIFF     => Category_Of (C).NC_CDDIFF,
                     Has_NC_DIFF   => Category_Of (C).Other,
                     NC_DIFF       => Category_Of (C).NC_DIFF,
                     V_DIFF        => I.NC_DIFF_List (K).V_DIFF);
               end;
            end loop;
         end;
      end loop;
   end To_Current;

   function Undefined_27 (O : O27.Packet_T) return Boolean is
     ((for some K in 1 .. Natural (O.N_ITER) =>
         not Category_Of (O.NC_DIFF_List (K).NC_DIFF).Defined)
      or else
        (for some J in 1 .. Natural (O.N_ITER_2) =>
           (for some K in 1 .. Natural (O.D_STATIC_List (J).N_ITER) =>
              not Category_Of
                (O.D_STATIC_List (J).NC_DIFF_List (K).NC_DIFF).Defined)));

   procedure Decode_27 (R        : in out ETCS_Bits.Reader;
                        L        : ETCS_Catalogue.Layout_T;
                        Train_CD : ETCS_Variables.NC_CDTRAIN_T;
                        P        : out ETCS_Track_Packets.P27.Packet_T;
                        OK       : out Boolean)
   is
   begin
      case L is
         when ETCS_Catalogue.Current =>
            P27.Decode (R, P, OK);
         when ETCS_Catalogue.Track_P27_V1_0 =>
            declare
               O : O27.Packet_T;
            begin
               O27.Decode (R, O, OK);
               OK := OK and then not Undefined_27 (O);
               To_Current (O, Train_CD, P);
               OK := OK and then P27.Valid (P);
            end;
         when others =>
            Clear_27 (P);
            OK := False;
      end case;
   end Decode_27;

   --  X = 1, packet 80

   package P80 renames ETCS_Track_Packets.P80;
   package O80 renames ETCS_Track_Packets.P80_V1_0;
   use type ETCS_Variables.M_MAMODE_T;

   function To_Current (O : O80.Packet_T) return P80.Packet_T is
      P : P80.Packet_T;
   begin
      P.Q_DIR := O.Q_DIR;
      P.L_PACKET := O.L_PACKET;
      P.Q_SCALE := O.Q_SCALE;
      P.D_MAMODE := O.D_MAMODE;
      P.M_MAMODE := O.M_MAMODE;
      P.V_MAMODE := O.V_MAMODE;
      P.L_MAMODE := O.L_MAMODE;
      P.L_ACKMAMODE := O.L_ACKMAMODE;
      P.Q_MAMODE := 1;
      P.N_ITER := O.N_ITER;
      for K in 1 .. Natural (O.N_ITER) loop
         P.D_MAMODE_List (K) :=
           (D_MAMODE    => O.D_MAMODE_List (K).D_MAMODE,
            M_MAMODE    => O.D_MAMODE_List (K).M_MAMODE,
            V_MAMODE    => O.D_MAMODE_List (K).V_MAMODE,
            L_MAMODE    => O.D_MAMODE_List (K).L_MAMODE,
            L_ACKMAMODE => O.D_MAMODE_List (K).L_ACKMAMODE,
            Q_MAMODE    => 1);
      end loop;
      return P;
   end To_Current;

   --  Whether the packet 80 of X = 1 holds an M_MAMODE that 6.5.1.5.28
   --  does not define, in the profile or the items its N_ITER counts
   function Undefined_80 (O : O80.Packet_T) return Boolean is
     (O.M_MAMODE > 1
      or else (for some K in 1 .. Natural (O.N_ITER) =>
                 O.D_MAMODE_List (K).M_MAMODE > 1));

   procedure Decode_80 (R  : in out ETCS_Bits.Reader;
                        L  : ETCS_Catalogue.Layout_T;
                        P  : out ETCS_Track_Packets.P80.Packet_T;
                        OK : out Boolean)
   is
   begin
      case L is
         when ETCS_Catalogue.Current =>
            P80.Decode (R, P, OK);
         when ETCS_Catalogue.Track_P80_V1_0 =>
            declare
               O : O80.Packet_T;
            begin
               O80.Decode (R, O, OK);
               OK := OK and then not Undefined_80 (O);
               P := To_Current (O);
               OK := OK and then P80.Valid (P);
            end;
         when others =>
            P := (others => <>);
            OK := False;
      end case;
   end Decode_80;

   --  X = 1, packet 203

   package O203 renames ETCS_Track_Packets.P203_V1_0;

   --  The braking values of O in P (the same variables, the item types
   --  of each package)
   procedure Braking_Of_203 (O : O203.Packet_T; P : in out P3.Packet_T) is
   begin
      P.Q_DIR := O.Q_DIR;
      P.Q_NVGUIPERM := O.Q_NVGUIPERM;
      P.Q_NVSBFBPERM := O.Q_NVSBFBPERM;
      P.Q_NVINHSMICPERM := O.Q_NVINHSMICPERM;
      P.A_NVMAXREDADH1 := O.A_NVMAXREDADH1;
      P.A_NVMAXREDADH2 := O.A_NVMAXREDADH2;
      P.A_NVMAXREDADH3 := O.A_NVMAXREDADH3;
      P.M_NVAVADH := O.M_NVAVADH;
      P.M_NVEBCL := O.M_NVEBCL;
      P.Q_NVKINT := O.Q_NVKINT;
      P.Has_Q_NVKVINTSET := O.Has_Q_NVKVINTSET;
      P.Q_NVKVINTSET := O.Q_NVKVINTSET;
      P.Has_A_NVP12 := O.Has_A_NVP12;
      P.A_NVP12 := O.A_NVP12;
      P.A_NVP23 := O.A_NVP23;
      P.V_NVKVINT := O.V_NVKVINT;
      P.M_NVKVINT := O.M_NVKVINT;
      P.Has_M_NVKVINT_2 := O.Has_M_NVKVINT_2;
      P.M_NVKVINT_2 := O.M_NVKVINT_2;
      P.N_ITER_2 := O.N_ITER_2;
      for K in P.V_NVKVINT_List'Range loop
         pragma Loop_Invariant (True);
         P.V_NVKVINT_List (K) :=
           (V_NVKVINT       => O.V_NVKVINT_List (K).V_NVKVINT,
            M_NVKVINT       => O.V_NVKVINT_List (K).M_NVKVINT,
            Has_M_NVKVINT_2 => O.V_NVKVINT_List (K).Has_M_NVKVINT_2,
            M_NVKVINT_2     => O.V_NVKVINT_List (K).M_NVKVINT_2);
      end loop;
      P.N_ITER_3 := O.N_ITER_3;
      for K in P.Q_NVKVINTSET_List'Range loop
         pragma Loop_Invariant (True);
         declare
            S : O203.Q_NVKVINTSET_Item renames O.Q_NVKVINTSET_List (K);
            T : P3.Q_NVKVINTSET_Item renames P.Q_NVKVINTSET_List (K);
         begin
            T.Q_NVKVINTSET := S.Q_NVKVINTSET;
            T.Has_A_NVP12 := S.Has_A_NVP12;
            T.A_NVP12 := S.A_NVP12;
            T.A_NVP23 := S.A_NVP23;
            T.V_NVKVINT := S.V_NVKVINT;
            T.M_NVKVINT := S.M_NVKVINT;
            T.Has_M_NVKVINT_2 := S.Has_M_NVKVINT_2;
            T.M_NVKVINT_2 := S.M_NVKVINT_2;
            T.N_ITER := S.N_ITER;
            for M in T.V_NVKVINT_List'Range loop
               pragma Loop_Invariant (True);
               T.V_NVKVINT_List (M) :=
                 (V_NVKVINT       => S.V_NVKVINT_List (M).V_NVKVINT,
                  M_NVKVINT       => S.V_NVKVINT_List (M).M_NVKVINT,
                  Has_M_NVKVINT_2 => S.V_NVKVINT_List (M).Has_M_NVKVINT_2,
                  M_NVKVINT_2     => S.V_NVKVINT_List (M).M_NVKVINT_2);
            end loop;
         end;
      end loop;
      P.L_NVKRINT := O.L_NVKRINT;
      P.M_NVKRINT := O.M_NVKRINT;
      P.N_ITER_4 := O.N_ITER_4;
      for K in P.L_NVKRINT_List'Range loop
         pragma Loop_Invariant (True);
         P.L_NVKRINT_List (K) :=
           (L_NVKRINT => O.L_NVKRINT_List (K).L_NVKRINT,
            M_NVKRINT => O.L_NVKRINT_List (K).M_NVKRINT);
      end loop;
      P.M_NVKTINT := O.M_NVKTINT;
   end Braking_Of_203;

   procedure Decode_203 (R  : in out ETCS_Bits.Reader;
                         P  : out ETCS_Track_Packets.P3.Packet_T;
                         OK : out Boolean)
   is
      O : O203.Packet_T;
   begin
      O203.Decode (R, O, OK);
      OK := OK and then O203.Valid (O);
      Clear_3 (P);
      Braking_Of_203 (O, P);
   end Decode_203;

   --  X = 2, the text packets

   package P73 renames ETCS_Track_Packets.P73;
   package P74 renames ETCS_Track_Packets.P74;
   package O72 renames ETCS_Track_Packets.P72_V2_0;
   package O76 renames ETCS_Track_Packets.P76_V2_0;

   --  The two levels of a text packet in the coding before 4.0.0 as
   --  those of 7.5.1.66; OK false for a spare code
   procedure Translate_Levels
     (L1, L2 : in out ETCS_Variables.M_LEVELTEXTDISPLAY_T;
      OK     : in out Boolean)
   is
   begin
      if Old_Level_Text_Valid (L1) and then Old_Level_Text_Valid (L2) then
         L1 := Level_Text_Of (L1);
         L2 := Level_Text_Of (L2);
      else
         OK := False;
      end if;
   end Translate_Levels;

   procedure Decode_73 (R          : in out ETCS_Bits.Reader;
                        L          : ETCS_Catalogue.Layout_T;
                        Old_Coding : Boolean;
                        P          : out ETCS_Track_Packets.P73.Packet_T;
                        OK         : out Boolean)
   is
   begin
      case L is
         when ETCS_Catalogue.Current =>
            P73.Decode (R, P, OK);
            if OK and then Old_Coding then
               Translate_Levels
                 (P.M_LEVELTEXTDISPLAY, P.M_LEVELTEXTDISPLAY_2, OK);
            end if;
         when ETCS_Catalogue.Track_P72_V2_0 =>
            declare
               O : O72.Packet_T;
            begin
               O72.Decode (R, O, OK);
               OK := OK and then Old_Mode_Text_Valid (O.M_MODETEXTDISPLAY)
                 and then Old_Mode_Text_Valid (O.M_MODETEXTDISPLAY_2);
               P := (NID_PACKET => P73.NID, Q_DIR => O.Q_DIR,
                     L_PACKET => O.L_PACKET, Q_SCALE => O.Q_SCALE,
                     Q_TEXTCLASS => O.Q_TEXTCLASS,
                     Q_TEXTDISPLAY => O.Q_TEXTDISPLAY,
                     D_TEXTDISPLAY => O.D_TEXTDISPLAY,
                     M_MODETEXTDISPLAY => O.M_MODETEXTDISPLAY,
                     M_LEVELTEXTDISPLAY => O.M_LEVELTEXTDISPLAY,
                     Has_NID_NTC => O.Has_NID_NTC, NID_NTC => O.NID_NTC,
                     L_TEXTDISPLAY => O.L_TEXTDISPLAY,
                     T_TEXTDISPLAY => O.T_TEXTDISPLAY,
                     M_MODETEXTDISPLAY_2 => O.M_MODETEXTDISPLAY_2,
                     M_LEVELTEXTDISPLAY_2 => O.M_LEVELTEXTDISPLAY_2,
                     Has_NID_NTC_2 => O.Has_NID_NTC_2,
                     NID_NTC_2 => O.NID_NTC_2,
                     Q_TEXTCONFIRM => O.Q_TEXTCONFIRM,
                     Has_Q_CONFTEXTDISPLAY => O.Has_Q_CONFTEXTDISPLAY,
                     Q_CONFTEXTDISPLAY => O.Q_CONFTEXTDISPLAY,
                     Q_TEXTREPORT => O.Q_TEXTREPORT,
                     Has_NID_TEXTMESSAGE => O.Has_NID_TEXTMESSAGE,
                     NID_TEXTMESSAGE => O.NID_TEXTMESSAGE,
                     NID_C => O.NID_C, NID_RBC => O.NID_RBC,
                     L_TEXT => O.L_TEXT,
                     X_TEXT_List => P73.X_TEXT_Array (O.X_TEXT_List));
               Translate_Levels
                 (P.M_LEVELTEXTDISPLAY, P.M_LEVELTEXTDISPLAY_2, OK);
               --  the other variables by the tables of 4.0.0, the same
               --  as those of 2.0, 2.1 for them
               OK := OK and then P73.Valid (P);
            end;
         when ETCS_Catalogue.Track_P72_V1_0 =>
            declare
               O : ETCS_Track_Packets.P72_V1_0.Packet_T;
            begin
               ETCS_Track_Packets.P72_V1_0.Decode (R, O, OK);
               --  the modes, the levels and Q_TEXTCONFIRM by the tables
               --  of 1.0, 1.1 (6.5.1.5.29, 6.5.1.5.27.4, 6.5.1.5.35),
               --  the other variables by those of 4.0.0
               OK := OK and then ETCS_Track_Packets.P72_V1_0.Valid (O);
               To_Current (O, P);
               Translate_Levels
                 (P.M_LEVELTEXTDISPLAY, P.M_LEVELTEXTDISPLAY_2, OK);
            end;
         when others =>
            P := (others => <>);
            OK := False;
      end case;
   end Decode_73;

   procedure Decode_74 (R          : in out ETCS_Bits.Reader;
                        L          : ETCS_Catalogue.Layout_T;
                        Old_Coding : Boolean;
                        P          : out ETCS_Track_Packets.P74.Packet_T;
                        OK         : out Boolean)
   is
   begin
      case L is
         when ETCS_Catalogue.Current =>
            P74.Decode (R, P, OK);
            if OK and then Old_Coding then
               Translate_Levels
                 (P.M_LEVELTEXTDISPLAY, P.M_LEVELTEXTDISPLAY_2, OK);
            end if;
         when ETCS_Catalogue.Track_P76_V2_0 =>
            declare
               O : O76.Packet_T;
            begin
               O76.Decode (R, O, OK);
               OK := OK and then Old_Mode_Text_Valid (O.M_MODETEXTDISPLAY)
                 and then Old_Mode_Text_Valid (O.M_MODETEXTDISPLAY_2);
               P := (NID_PACKET => P74.NID, Q_DIR => O.Q_DIR,
                     L_PACKET => O.L_PACKET, Q_SCALE => O.Q_SCALE,
                     Q_TEXTCLASS => O.Q_TEXTCLASS,
                     Q_TEXTDISPLAY => O.Q_TEXTDISPLAY,
                     D_TEXTDISPLAY => O.D_TEXTDISPLAY,
                     M_MODETEXTDISPLAY => O.M_MODETEXTDISPLAY,
                     M_LEVELTEXTDISPLAY => O.M_LEVELTEXTDISPLAY,
                     Has_NID_NTC => O.Has_NID_NTC, NID_NTC => O.NID_NTC,
                     L_TEXTDISPLAY => O.L_TEXTDISPLAY,
                     T_TEXTDISPLAY => O.T_TEXTDISPLAY,
                     M_MODETEXTDISPLAY_2 => O.M_MODETEXTDISPLAY_2,
                     M_LEVELTEXTDISPLAY_2 => O.M_LEVELTEXTDISPLAY_2,
                     Has_NID_NTC_2 => O.Has_NID_NTC_2,
                     NID_NTC_2 => O.NID_NTC_2,
                     Q_TEXTCONFIRM => O.Q_TEXTCONFIRM,
                     Has_Q_CONFTEXTDISPLAY => O.Has_Q_CONFTEXTDISPLAY,
                     Q_CONFTEXTDISPLAY => O.Q_CONFTEXTDISPLAY,
                     Q_TEXTREPORT => O.Q_TEXTREPORT,
                     Has_NID_TEXTMESSAGE => O.Has_NID_TEXTMESSAGE,
                     NID_TEXTMESSAGE => O.NID_TEXTMESSAGE,
                     NID_C => O.NID_C, NID_RBC => O.NID_RBC,
                     Q_TEXT => O.Q_TEXT);
               Translate_Levels
                 (P.M_LEVELTEXTDISPLAY, P.M_LEVELTEXTDISPLAY_2, OK);
               OK := OK and then P74.Valid (P);
            end;
         when others =>
            P := (others => <>);
            OK := False;
      end case;
   end Decode_74;

   --  X = 1, packet 72

   procedure To_Current (O : ETCS_Track_Packets.P72_V1_0.Packet_T;
                         P : out ETCS_Track_Packets.P73.Packet_T)
   is
   begin
      P := (others => <>);
      P.NID_PACKET := P73.NID;
      P.Q_DIR := O.Q_DIR;
      P.L_PACKET := O.L_PACKET;
      P.Q_SCALE := O.Q_SCALE;
      P.Q_TEXTCLASS := O.Q_TEXTCLASS;
      P.Q_TEXTDISPLAY := O.Q_TEXTDISPLAY;
      P.D_TEXTDISPLAY := O.D_TEXTDISPLAY;
      P.M_MODETEXTDISPLAY := O.M_MODETEXTDISPLAY;
      P.M_LEVELTEXTDISPLAY := O.M_LEVELTEXTDISPLAY;
      P.Has_NID_NTC := O.Has_NID_NTC;
      P.NID_NTC := O.NID_NTC;
      P.L_TEXTDISPLAY := O.L_TEXTDISPLAY;
      P.T_TEXTDISPLAY := O.T_TEXTDISPLAY;
      P.M_MODETEXTDISPLAY_2 := O.M_MODETEXTDISPLAY_2;
      P.M_LEVELTEXTDISPLAY_2 := O.M_LEVELTEXTDISPLAY_2;
      P.Has_NID_NTC_2 := O.Has_NID_NTC_2;
      P.NID_NTC_2 := O.NID_NTC_2;
      P.Q_TEXTCONFIRM := O.Q_TEXTCONFIRM;
      P.Has_Q_CONFTEXTDISPLAY := O.Q_TEXTCONFIRM /= 0;
      P.Q_CONFTEXTDISPLAY := 0;
      P.Q_TEXTREPORT := 0;
      P.Has_NID_TEXTMESSAGE := False;
      P.L_TEXT := O.L_TEXT;
      P.X_TEXT_List := P73.X_TEXT_Array (O.X_TEXT_List);
   end To_Current;

   --  the older versions, M_LEVELTR

   procedure Decode_41 (R       : in out ETCS_Bits.Reader;
                        P       : out ETCS_Track_Packets.P41.Packet_T;
                        Above_3 : out Boolean;
                        OK      : out Boolean) is
   begin
      ETCS_Track_Packets.P41.Decode (R, P, OK);
      Above_3 := P.M_LEVELTR = 4;
      if P.M_LEVELTR not in 3 | 4 then
         for I in 1 .. Natural (P.N_ITER) loop
            pragma Loop_Invariant (True);
            if P.M_LEVELTR_List (I).M_LEVELTR in 3 | 4 then
               Above_3 := P.M_LEVELTR_List (I).M_LEVELTR = 4;
               exit;
            end if;
         end loop;
      end if;
      P.M_LEVELTR := Level_Tr_Of (P.M_LEVELTR);
      for I in P.M_LEVELTR_List'Range loop
         pragma Loop_Invariant
           (P.M_LEVELTR /= 4
            and then (for all J in P.M_LEVELTR_List'First .. I - 1 =>
                        P.M_LEVELTR_List (J).M_LEVELTR /= 4));
         P.M_LEVELTR_List (I).M_LEVELTR :=
           Level_Tr_Of (P.M_LEVELTR_List (I).M_LEVELTR);
      end loop;
   end Decode_41;

   procedure Decode_46 (R  : in out ETCS_Bits.Reader;
                        P       : out ETCS_Track_Packets.P46.Packet_T;
                        Above_3 : out Boolean;
                        OK      : out Boolean) is
   begin
      ETCS_Track_Packets.P46.Decode (R, P, OK);
      Above_3 := P.M_LEVELTR = 4;
      if P.M_LEVELTR not in 3 | 4 then
         for I in 1 .. Natural (P.N_ITER) loop
            pragma Loop_Invariant (True);
            if P.M_LEVELTR_List (I).M_LEVELTR in 3 | 4 then
               Above_3 := P.M_LEVELTR_List (I).M_LEVELTR = 4;
               exit;
            end if;
         end loop;
      end if;
      P.M_LEVELTR := Level_Tr_Of (P.M_LEVELTR);
      for I in P.M_LEVELTR_List'Range loop
         pragma Loop_Invariant
           (P.M_LEVELTR /= 4
            and then (for all J in P.M_LEVELTR_List'First .. I - 1 =>
                        P.M_LEVELTR_List (J).M_LEVELTR /= 4));
         P.M_LEVELTR_List (I).M_LEVELTR :=
           Level_Tr_Of (P.M_LEVELTR_List (I).M_LEVELTR);
      end loop;
   end Decode_46;

   --  to an RBC of X = 1, packets 0 and 1

   package T0 renames ETCS_Train_Packets.P0;
   package T1 renames ETCS_Train_Packets.P1;
   package Q0 renames ETCS_Train_Packets.P0_V1_0;
   package Q1 renames ETCS_Train_Packets.P1_V1_0;
   use type ETCS_Variables.M_LEVEL_T;

   --  M_LEVEL, [1b] of 6.6.3.4.5 (by analogy [1b] of 6.6.5.3.7, [1a] of
   --  6.6.5.5.6 and 6.6.5.6.3; 2.1 as 2.0, 6.6.5.4.6 [1]): the level 2
   --  (3) sent to an RBC of 1.0 to 2.3 as 4 when the stored table of
   --  priority comes from an order with M_LEVELTR 4 above 3 ({1},
   --  EVC_Levels.Priority_Table_T Above_3), else as 3
   function Old_Level (L       : ETCS_Variables.M_LEVEL_T;
                       Version : ETCS_Variables.M_VERSION_T)
     return ETCS_Variables.M_LEVEL_T
   is (if L = 3 and then Version in 16 | 17 | 32 .. 35
         and then EVC_Levels.Table.Above_3
       then 4
       else L)
     with Global => EVC_Levels.State;

   --  The packet 0 of 1.0 .. 2.1 for P, written in place
   procedure To_Old (P       : T0.Packet_T;
                     Version : ETCS_Variables.M_VERSION_T;
                     O       : out Q0.Packet_T)
     with Pre => Mode_Sendable (P.M_MODE)
   is
   begin
      O := (NID_PACKET     => P.NID_PACKET,
            L_PACKET       => P.L_PACKET,
            Q_SCALE        => P.Q_SCALE,
            NID_C          => P.NID_C,
            NID_BG         => P.NID_BG,
            D_LRBG         => P.D_LRBG,
            Q_DIRLRBG      => P.Q_DIRLRBG,
            Q_DLRBG        => P.Q_DLRBG,
            L_DOUBTOVER    => P.L_DOUBTOVER,
            L_DOUBTUNDER   => P.L_DOUBTUNDER,
            Q_INTEGRITY    => P.Q_INTEGRITY,
            Has_L_TRAININT => P.Has_L_TRAININT,
            L_TRAININT     => P.L_TRAININT,
            V_TRAIN        => Old_Speed (P.V_TRAIN, Version),
            Q_DIRTRAIN     => P.Q_DIRTRAIN,
            M_MODE         => Old_Mode (P.M_MODE, Version),
            M_LEVEL        => Old_Level (P.M_LEVEL, Version),
            Has_NID_NTC    => P.Has_NID_NTC,
            NID_NTC        => P.NID_NTC);
   end To_Old;

   --  The packet 1 of 1.0 .. 2.1 for P, written in place
   procedure To_Old (P       : T1.Packet_T;
                     Version : ETCS_Variables.M_VERSION_T;
                     O       : out Q1.Packet_T)
     with Pre => Mode_Sendable (P.M_MODE)
   is
   begin
      O := (NID_PACKET     => P.NID_PACKET,
            L_PACKET       => P.L_PACKET,
            Q_SCALE        => P.Q_SCALE,
            NID_C          => P.NID_C,
            NID_BG         => P.NID_BG,
            NID_C_PRVLRBG  => P.NID_C_PRVLRBG,
            NID_BG_PRVLRBG => P.NID_BG_PRVLRBG,
            D_LRBG         => P.D_LRBG,
            Q_DIRLRBG      => P.Q_DIRLRBG,
            Q_DLRBG        => P.Q_DLRBG,
            L_DOUBTOVER    => P.L_DOUBTOVER,
            L_DOUBTUNDER   => P.L_DOUBTUNDER,
            Q_INTEGRITY    => P.Q_INTEGRITY,
            Has_L_TRAININT => P.Has_L_TRAININT,
            L_TRAININT     => P.L_TRAININT,
            V_TRAIN        => Old_Speed (P.V_TRAIN, Version),
            Q_DIRTRAIN     => P.Q_DIRTRAIN,
            M_MODE         => Old_Mode (P.M_MODE, Version),
            M_LEVEL        => Old_Level (P.M_LEVEL, Version),
            Has_NID_NTC    => P.Has_NID_NTC,
            NID_NTC        => P.NID_NTC);
   end To_Old;

   procedure Encode_0 (P       : ETCS_Train_Packets.P0.Packet_T;
                       Known   : Boolean;
                       Version : ETCS_Variables.M_VERSION_T;
                       W       : in out ETCS_Bits.Writer;
                       OK      : out Boolean)
   is
   begin
      if not Known then
         T0.Encode (P, W, OK);
      elsif Four_Bit_Mode (Version) then
         if Mode_Sendable (P.M_MODE) then
            declare
               O : Q0.Packet_T;
            begin
               To_Old (P, Version, O);
               Q0.Encode (O, W, OK);
            end;
         else
            OK := False;
         end if;
      elsif Old_Speed (P.V_TRAIN, Version) /= P.V_TRAIN
        or else Old_Level (P.M_LEVEL, Version) /= P.M_LEVEL
      then
         declare
            C : T0.Packet_T := P;
         begin
            C.V_TRAIN := Old_Speed (P.V_TRAIN, Version);
            C.M_LEVEL := Old_Level (P.M_LEVEL, Version);
            T0.Encode (C, W, OK);
         end;
      else
         T0.Encode (P, W, OK);
      end if;
   end Encode_0;

   procedure Encode_1 (P       : ETCS_Train_Packets.P1.Packet_T;
                       Known   : Boolean;
                       Version : ETCS_Variables.M_VERSION_T;
                       W       : in out ETCS_Bits.Writer;
                       OK      : out Boolean)
   is
   begin
      if not Known then
         T1.Encode (P, W, OK);
      elsif Four_Bit_Mode (Version) then
         if Mode_Sendable (P.M_MODE) then
            declare
               O : Q1.Packet_T;
            begin
               To_Old (P, Version, O);
               Q1.Encode (O, W, OK);
            end;
         else
            OK := False;
         end if;
      elsif Old_Speed (P.V_TRAIN, Version) /= P.V_TRAIN
        or else Old_Level (P.M_LEVEL, Version) /= P.M_LEVEL
      then
         declare
            C : T1.Packet_T := P;
         begin
            C.V_TRAIN := Old_Speed (P.V_TRAIN, Version);
            C.M_LEVEL := Old_Level (P.M_LEVEL, Version);
            T1.Encode (C, W, OK);
         end;
      else
         T1.Encode (P, W, OK);
      end if;
   end Encode_1;

   --  to an RBC of X = 1, packet 11

   package T11 renames ETCS_Train_Packets.P11;
   package Q11 renames ETCS_Train_Packets.P11_V1_0;

   --  The packet 11 of X = 1 for P and the train running number TRN,
   --  written in place
   procedure To_Old (P   : T11.Packet_T;
                     TRN : ETCS_Variables.NID_OPERATIONAL_T;
                     O   : out Q11.Packet_T)
     with Pre => Axle_Sendable (P.M_AXLELOADCAT)
   is
   begin
      O := (others => <>);
      O.L_PACKET := P.L_PACKET;
      O.NID_OPERATIONAL := TRN;
      O.NC_TRAIN := Old_Categories (P.NC_CDTRAIN, P.NC_TRAIN);
      O.L_TRAIN := P.L_TRAIN;
      O.V_MAXTRAIN := P.V_MAXTRAIN;
      O.M_LOADINGGAUGE := 0;
      O.M_AXLELOAD := Old_Axle_Load (P.M_AXLELOADCAT);
      O.M_AIRTIGHT := P.M_AIRTIGHT;
      O.N_ITER := 0;
      O.N_ITER_2 := P.N_ITER_2;
      O.NID_NTC_List := Q11.NID_NTC_Array (P.NID_NTC_List);
   end To_Old;

   procedure Encode_11 (P       : ETCS_Train_Packets.P11.Packet_T;
                        Known   : Boolean;
                        Version : ETCS_Variables.M_VERSION_T;
                        TRN     : ETCS_Variables.NID_OPERATIONAL_T;
                        W       : in out ETCS_Bits.Writer;
                        OK      : out Boolean)
   is
   begin
      if not Known or else not Old_Train_Data (Version) then
         T11.Encode (P, W, OK);
      elsif Axle_Sendable (P.M_AXLELOADCAT) then
         declare
            O : Q11.Packet_T;
         begin
            To_Old (P, TRN, O);
            Q11.Encode (O, W, OK);
         end;
      else
         OK := False;
      end if;
   end Encode_11;

   --  X = 1, packets 39 and 239

   procedure Decode_39 (R        : in out ETCS_Bits.Reader;
                        L        : ETCS_Catalogue.Layout_T;
                        With_239 : Boolean;
                        P        : out ETCS_Track_Packets.P39.Packet_T;
                        OK       : out Boolean)
   is
      use type ETCS_Variables.M_VOLTAGE_T;
   begin
      case L is
         when ETCS_Catalogue.Current =>
            ETCS_Track_Packets.P39.Decode (R, P, OK);
         when ETCS_Catalogue.Track_P39_V1_0 =>
            declare
               O : ETCS_Track_Packets.P39_V1_0.Packet_T;
               T : Traction_Of_T;
            begin
               ETCS_Track_Packets.P39_V1_0.Decode (R, O, OK);
               T := Traction_Table (O.M_TRACTION);
               P := (others => <>);
               P.Q_DIR := O.Q_DIR;
               P.L_PACKET := O.L_PACKET;
               P.Q_SCALE := O.Q_SCALE;
               P.D_TRACTION := O.D_TRACTION;
               P.M_VOLTAGE := T.M_VOLTAGE;
               P.Has_NID_CTRACTION := T.M_VOLTAGE /= 0;
               P.NID_CTRACTION := T.NID_CTRACTION;
               OK := OK and then T.Listed and then not With_239
                 and then ETCS_Track_Packets.P39.Valid (P);
            end;
         when ETCS_Catalogue.Track_P239_V1_0 =>
            declare
               O : ETCS_Track_Packets.P239_V1_0.Packet_T;
            begin
               ETCS_Track_Packets.P239_V1_0.Decode (R, O, OK);
               P := (others => <>);
               P.Q_DIR := O.Q_DIR;
               P.L_PACKET := O.L_PACKET;
               P.Q_SCALE := O.Q_SCALE;
               P.D_TRACTION := O.D_TRACTION;
               P.M_VOLTAGE := O.M_VOLTAGE;
               P.Has_NID_CTRACTION := O.Has_NID_CTRACTION;
               P.NID_CTRACTION := O.NID_CTRACTION;
               OK := OK and then ETCS_Track_Packets.P39.Valid (P);
            end;
         when others =>
            P := (others => <>);
            OK := False;
      end case;
   end Decode_39;

   --  X = 1, packets 206 and 68

   procedure Decode_68 (R        : in out ETCS_Bits.Reader;
                        L        : ETCS_Catalogue.Layout_T;
                        X1       : Boolean;
                        With_206 : Boolean;
                        P        : out ETCS_Track_Packets.P68.Packet_T;
                        OK       : out Boolean)
   is
      use type ETCS_Variables.M_TRACKCOND_T;
      subtype Cond_T is ETCS_Variables.M_TRACKCOND_T;
   begin
      case L is
         when ETCS_Catalogue.Current =>
            ETCS_Track_Packets.P68.Decode (R, P, OK);
            if X1 then
               OK := OK and then not With_206;
               if P.M_TRACKCOND in 1 | 2 then
                  P.M_TRACKCOND := 0;
               end if;
               for K in 1 .. Natural (P.N_ITER) loop
                  pragma Loop_Invariant (True);
                  if P.D_TRACKCOND_List (K).M_TRACKCOND in 1 | 2 then
                     P.D_TRACKCOND_List (K).M_TRACKCOND := 0;
                  end if;
               end loop;
            end if;
         when ETCS_Catalogue.Track_P206_V1_0 =>
            declare
               O : ETCS_Track_Packets.P206_V1_0.Packet_T;
            begin
               ETCS_Track_Packets.P206_V1_0.Decode (R, O, OK);
               P := (others => <>);
               P.Q_DIR := O.Q_DIR;
               P.L_PACKET := O.L_PACKET;
               P.Q_SCALE := O.Q_SCALE;
               P.Q_TRACKINIT := O.Q_TRACKINIT;
               P.Has_D_TRACKINIT := O.Has_D_TRACKINIT;
               P.D_TRACKINIT := O.D_TRACKINIT;
               P.Has_D_TRACKCOND := O.Has_D_TRACKCOND;
               P.D_TRACKCOND := O.D_TRACKCOND;
               P.L_TRACKCOND := O.L_TRACKCOND;
               P.M_TRACKCOND := Cond_T (O.M_TRACKCONDBC);
               P.N_ITER := O.N_ITER;
               for K in P.D_TRACKCOND_List'Range loop
                  pragma Loop_Invariant (True);
                  P.D_TRACKCOND_List (K) :=
                    (D_TRACKCOND => O.D_TRACKCOND_List (K).D_TRACKCOND,
                     L_TRACKCOND => O.D_TRACKCOND_List (K).L_TRACKCOND,
                     M_TRACKCOND =>
                       Cond_T (O.D_TRACKCOND_List (K).M_TRACKCONDBC));
               end loop;
               OK := OK and then ETCS_Track_Packets.P68.Valid (P);
            end;
         when others =>
            P := (others => <>);
            OK := False;
      end case;
   end Decode_68;

   --  X = 1, packet 79

   procedure Decode_79 (R  : in out ETCS_Bits.Reader;
                        L  : ETCS_Catalogue.Layout_T;
                        P  : out ETCS_Track_Packets.P79.Packet_T;
                        OK : out Boolean)
   is
   begin
      case L is
         when ETCS_Catalogue.Current =>
            ETCS_Track_Packets.P79.Decode (R, P, OK);
         when ETCS_Catalogue.Track_P79_V1_0 =>
            declare
               O : ETCS_Track_Packets.P79_V1_0.Packet_T;
            begin
               ETCS_Track_Packets.P79_V1_0.Decode (R, O, OK);
               P := (others => <>);
               P.Q_DIR := O.Q_DIR;
               P.L_PACKET := O.L_PACKET;
               P.Q_SCALE := O.Q_SCALE;
               P.Q_NEWCOUNTRY := O.Q_NEWCOUNTRY;
               P.Has_NID_C := O.Has_NID_C;
               P.NID_C := O.NID_C;
               P.NID_BG := O.NID_BG;
               P.D_POSOFF := O.D_POSOFF;
               P.Q_MPOSITION := O.Q_MPOSITION;
               P.M_POSITION := Position_Of (O.M_POSITION);
               P.N_ITER := O.N_ITER;
               for K in P.Q_NEWCOUNTRY_List'Range loop
                  pragma Loop_Invariant (True);
                  P.Q_NEWCOUNTRY_List (K) :=
                    (Q_NEWCOUNTRY => O.Q_NEWCOUNTRY_List (K).Q_NEWCOUNTRY,
                     Has_NID_C    => O.Q_NEWCOUNTRY_List (K).Has_NID_C,
                     NID_C        => O.Q_NEWCOUNTRY_List (K).NID_C,
                     NID_BG       => O.Q_NEWCOUNTRY_List (K).NID_BG,
                     D_POSOFF     => O.Q_NEWCOUNTRY_List (K).D_POSOFF,
                     Q_MPOSITION  => O.Q_NEWCOUNTRY_List (K).Q_MPOSITION,
                     M_POSITION   =>
                       Position_Of (O.Q_NEWCOUNTRY_List (K).M_POSITION));
               end loop;
               OK := OK and then ETCS_Track_Packets.P79.Valid (P);
            end;
         when others =>
            P := (others => <>);
            OK := False;
      end case;
   end Decode_79;

   --  X = 1, packets 70 and 207

   package O207 renames ETCS_Track_Packets.P207_V1_0;
   package Q70 renames ETCS_Track_Packets.P70_V1_0;

   --  One item of the loop of packet 207 of X = 1 as one of packet 70
   function To_Current (I : O207.D_SUITABILITY_Item)
                        return P70.D_SUITABILITY_Item
   is (D_SUITABILITY         => I.D_SUITABILITY,
       Q_SUITABILITY         => I.Q_SUITABILITY,
       Has_M_LINEGAUGE       => I.Has_M_LINEGAUGE,
       M_LINEGAUGE           => I.M_LINEGAUGE,
       Has_M_LINEAXLELOADCAT => I.Has_M_AXLELOADCAT,
       M_LINEAXLELOADCAT     => (if I.Has_M_AXLELOADCAT
                                 then Line_Of (I.M_AXLELOADCAT) else 0),
       Has_M_VOLTAGE         => I.Has_M_VOLTAGE,
       M_VOLTAGE             => I.M_VOLTAGE,
       Has_NID_CTRACTION     => I.Has_NID_CTRACTION,
       NID_CTRACTION         => I.NID_CTRACTION);

   --  6.6.3.2.3 [18]: the packet 207 of X = 1 as a packet 70, written in
   --  place
   procedure To_Current (O : O207.Packet_T; P : out P70.Packet_T) is
   begin
      P := (others => <>);
      P.Q_DIR := O.Q_DIR;
      P.L_PACKET := O.L_PACKET;
      P.Q_SCALE := O.Q_SCALE;
      P.Q_TRACKINIT := O.Q_TRACKINIT;
      P.Has_D_TRACKINIT := O.Has_D_TRACKINIT;
      P.D_TRACKINIT := O.D_TRACKINIT;
      P.Has_D_SUITABILITY := O.Has_D_SUITABILITY;
      P.D_SUITABILITY := O.D_SUITABILITY;
      P.Q_SUITABILITY := O.Q_SUITABILITY;
      P.Has_M_LINEGAUGE := O.Has_M_LINEGAUGE;
      P.M_LINEGAUGE := O.M_LINEGAUGE;
      P.Has_M_LINEAXLELOADCAT := O.Has_M_AXLELOADCAT;
      P.M_LINEAXLELOADCAT :=
        (if O.Has_M_AXLELOADCAT then Line_Of (O.M_AXLELOADCAT) else 0);
      P.Has_M_VOLTAGE := O.Has_M_VOLTAGE;
      P.M_VOLTAGE := O.M_VOLTAGE;
      P.Has_NID_CTRACTION := O.Has_NID_CTRACTION;
      P.NID_CTRACTION := O.NID_CTRACTION;
      P.N_ITER := O.N_ITER;
      for K in P.D_SUITABILITY_List'Range loop
         pragma Loop_Invariant (True);
         P.D_SUITABILITY_List (K) := To_Current (O.D_SUITABILITY_List (K));
      end loop;
   end To_Current;

   --  One element of a packet 70 of X = 1: its distance, Q_SUITABILITY
   --  and M_TRACTION (meaningful when Q_SUITABILITY is 2)
   type Old_Element_T is record
      D : ETCS_Variables.D_SUITABILITY_T := 0;
      Q : ETCS_Variables.Q_SUITABILITY_T := 0;
      T : ETCS_Variables.M_TRACTION_T := 0;
   end record;

   --  Element E of O: 0 the packet's own, 1 .. N_ITER those of its loop
   function Element (O : Q70.Packet_T; E : Natural) return Old_Element_T is
     (if E = 0 then (O.D_SUITABILITY, O.Q_SUITABILITY, O.M_TRACTION)
      else (O.D_SUITABILITY_List (E).D_SUITABILITY,
            O.D_SUITABILITY_List (E).Q_SUITABILITY,
            O.D_SUITABILITY_List (E).M_TRACTION))
     with Pre => E <= Q70.D_SUITABILITY_Array'Last;

   --  6.6.3.2.3 [11], [12]: the packet 70 of X = 1 as a packet 70, written
   --  in place; OK false when it is rejected (see Decode_70_X1)
   procedure To_Current (O  : Q70.Packet_T;
                         P  : out P70.Packet_T;
                         OK : out Boolean)
   is
      use type ETCS_Variables.Q_TRACKINIT_T;
      use type ETCS_Variables.Q_SUITABILITY_T;
      use type ETCS_Variables.M_VOLTAGE_T;
      Max  : constant Natural :=
        Natural (ETCS_Variables.D_SUITABILITY_T'Last);
      N    : Natural := 0;
      Dist : Natural := 0;
   begin
      P := (others => <>);
      P.Q_DIR := O.Q_DIR;
      P.L_PACKET := O.L_PACKET;
      P.Q_SCALE := O.Q_SCALE;
      P.Q_TRACKINIT := O.Q_TRACKINIT;
      OK := True;
      if O.Q_TRACKINIT = 1 then
         P.Has_D_TRACKINIT := True;
         P.D_TRACKINIT := O.D_TRACKINIT;
         return;
      end if;
      P.Has_D_SUITABILITY := True;
      for E in 0 .. Natural (O.N_ITER) loop
         pragma Loop_Invariant (N <= E and then Dist <= E * Max);
         declare
            X : constant Old_Element_T := Element (O, E);
            T : constant Traction_Of_T := Traction_Table (X.T);
         begin
            Dist := Dist + Natural (X.D);
            if X.Q = 2 and then T.Listed then
               if Dist > Max then
                  OK := False;
                  return;
               end if;
               if N = 0 then
                  P.D_SUITABILITY := ETCS_Variables.D_SUITABILITY_T (Dist);
                  P.Q_SUITABILITY := 2;
                  P.Has_M_VOLTAGE := True;
                  P.M_VOLTAGE := T.M_VOLTAGE;
                  P.Has_NID_CTRACTION := T.M_VOLTAGE /= 0;
                  P.NID_CTRACTION := T.NID_CTRACTION;
               else
                  P.D_SUITABILITY_List (N) :=
                    (D_SUITABILITY     =>
                       ETCS_Variables.D_SUITABILITY_T (Dist),
                     Q_SUITABILITY     => 2,
                     Has_M_VOLTAGE     => True,
                     M_VOLTAGE         => T.M_VOLTAGE,
                     Has_NID_CTRACTION => T.M_VOLTAGE /= 0,
                     NID_CTRACTION     => T.NID_CTRACTION,
                     others            => <>);
                  P.N_ITER := ETCS_Variables.N_ITER_T (N);
               end if;
               N := N + 1;
               Dist := 0;
            end if;
         end;
      end loop;
      OK := N > 0;
   end To_Current;

   procedure Decode_70_X1 (R        : in out ETCS_Bits.Reader;
                           L        : ETCS_Catalogue.Layout_T;
                           With_207 : Boolean;
                           P        : out ETCS_Track_Packets.P70.Packet_T;
                           OK       : out Boolean)
   is
      Taken : Boolean;
   begin
      case L is
         when ETCS_Catalogue.Track_P70_V1_0 =>
            declare
               O : Q70.Packet_T;
            begin
               Q70.Decode (R, O, OK);
               To_Current (O, P, Taken);
               OK := OK and then Taken and then not With_207
                 and then P70.Valid (P);
            end;
         when ETCS_Catalogue.Track_P207_V1_0 =>
            declare
               O : O207.Packet_T;
            begin
               O207.Decode (R, O, OK);
               To_Current (O, P);
               OK := OK and then P70.Valid (P);
            end;
         when others =>
            P := (others => <>);
            OK := False;
      end case;
   end Decode_70_X1;

   --  X = 1, packet 51

   --  6.6.3.2.3 [5]: each M_AXLELOAD of X = 1, decoded in the field
   --  M_AXLELOADCAT of P, as its category, in place
   procedure Translate_Axle_Loads (P : in out ETCS_Track_Packets.P51.Packet_T)
   is
      function Cat (C : ETCS_Variables.M_AXLELOADCAT_T)
                    return ETCS_Variables.M_AXLELOADCAT_T
      is (Axle_Category_Of (ETCS_Variables.M_AXLELOAD_T (C)));
   begin
      for K in P.M_AXLELOADCAT_List'Range loop
         pragma Loop_Invariant (True);
         P.M_AXLELOADCAT_List (K).M_AXLELOADCAT :=
           Cat (P.M_AXLELOADCAT_List (K).M_AXLELOADCAT);
      end loop;
      for K in P.D_AXLELOAD_List'Range loop
         pragma Loop_Invariant (True);
         for M in P.D_AXLELOAD_List (K).M_AXLELOADCAT_List'Range loop
            pragma Loop_Invariant (True);
            P.D_AXLELOAD_List (K).M_AXLELOADCAT_List (M).M_AXLELOADCAT :=
              Cat (P.D_AXLELOAD_List (K).M_AXLELOADCAT_List (M)
                     .M_AXLELOADCAT);
         end loop;
      end loop;
   end Translate_Axle_Loads;

   procedure Decode_51 (R  : in out ETCS_Bits.Reader;
                        L  : ETCS_Catalogue.Layout_T;
                        P  : out ETCS_Track_Packets.P51.Packet_T;
                        OK : out Boolean)
   is
      use type Interfaces.Unsigned_64;
      package P51 renames ETCS_Track_Packets.P51;
      Start : constant Natural := ETCS_Bits.Position (R);
      NID, Dir, Length, Scale, Init : Interfaces.Unsigned_64;
   begin
      case L is
         when ETCS_Catalogue.Current =>
            P51.Decode (R, P, OK);
         when ETCS_Catalogue.Track_P51_V1_0 =>
            ETCS_Bits.Read (R, 8, NID);
            ETCS_Bits.Read (R, 2, Dir);
            ETCS_Bits.Read (R, 13, Length);
            ETCS_Bits.Read (R, 2, Scale);
            ETCS_Bits.Read (R, 1, Init);
            if Init = 1 then
               P := (others => <>);
               P.Q_DIR := ETCS_Variables.To_Q_DIR (Dir);
               P.L_PACKET := ETCS_Variables.To_L_PACKET (Length);
               P.Q_SCALE := ETCS_Variables.To_Q_SCALE (Scale);
               P.Q_TRACKINIT := 1;
               P.Has_D_TRACKINIT := True;
               P.D_TRACKINIT := 0;
               OK := not ETCS_Bits.Failed (R) and then NID = 51
                 and then Length = 26;
            else
               ETCS_Bits.Seek (R, Start);
               P51.Decode (R, P, OK);
               Translate_Axle_Loads (P);
            end if;
            OK := OK and then P51.Valid (P);
         when others =>
            P := (others => <>);
            OK := False;
      end case;
   end Decode_51;

   --  X = 1, packet 44

   procedure Decode_44 (R  : in out ETCS_Bits.Reader;
                        L  : ETCS_Catalogue.Layout_T;
                        P  : out ETCS_Track_Packets.P44.Packet_T;
                        OK : out Boolean)
   is
      use type ETCS_Variables.NID_XUSER_T;
   begin
      case L is
         when ETCS_Catalogue.Current =>
            ETCS_Track_Packets.P44.Decode (R, P, OK);
         when ETCS_Catalogue.Track_P44_V1_0 =>
            declare
               O : ETCS_Track_Packets.P44_V1_0.Packet_T;
            begin
               ETCS_Track_Packets.P44_V1_0.Decode (R, O, OK);
               P := (others => <>);
               P.Q_DIR := O.Q_DIR;
               P.L_PACKET := O.L_PACKET;
               P.NID_XUSER := O.NID_XUSER;
               P.Raw_Bits := O.Raw_Bits;
               P.Raw := O.Raw;
               if O.NID_XUSER = 13 or else O.NID_XUSER = 39 then
                  P.NID_XUSER := 102;
                  P.Has_NID_NTC := True;
                  P.NID_NTC := (if O.NID_XUSER = 13 then 28 else 11);
               end if;
               OK := OK and then ETCS_Track_Packets.P44.Valid (P);
            end;
         when others =>
            P := (others => <>);
            OK := False;
      end case;
   end Decode_44;

   function TRN_Of_X1 (Code : ETCS_Variables.NID_OPERATIONAL_T)
     return ETCS_Variables.NID_OPERATIONAL_T
   is
      use type Interfaces.Unsigned_32;
      V : constant Interfaces.Unsigned_32 := Interfaces.Unsigned_32 (Code);
      R : Interfaces.Unsigned_32 := 0;
      D : Interfaces.Unsigned_32;
      N : Natural := 0;
   begin
      --  the significant digits, the leftmost first
      for I in reverse 0 .. 7 loop
         pragma Loop_Invariant (N <= 7 - I);
         D := Interfaces.Shift_Right (V, 4 * I) and 15;
         if D /= 15 then
            R := R * 16 + D;
            N := N + 1;
         end if;
      end loop;
      --  then the digits F
      for J in N + 1 .. 8 loop
         pragma Loop_Invariant (True);
         R := R * 16 + 15;
      end loop;
      return ETCS_Variables.NID_OPERATIONAL_T (R);
   end TRN_Of_X1;

end EVC_Air_Gap;
