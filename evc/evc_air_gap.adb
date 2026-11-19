--  ETCS on-board (EVC)
--  The translations of the older layouts into the packets of the
--  current version (see the specification).

with ETCS_Track_Packets.P45_V2_0;
with ETCS_Track_Packets.P245_V2_3;
with ETCS_Track_Packets.P203_V1_0;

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

   procedure Decode_45 (R  : in out ETCS_Bits.Reader;
                        L  : ETCS_Catalogue.Layout_T;
                        T  : ETCS_Variables.Q_NETWORKTYPE_T;
                        P  : out ETCS_Track_Packets.P45.Packet_T;
                        OK : out Boolean)
   is
   begin
      case L is
         when ETCS_Catalogue.Current =>
            ETCS_Track_Packets.P45.Decode (R, P, OK);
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

   function To_Current (O       : O3.Packet_T;
                        Country : ETCS_Variables.NID_C_T)
                        return P3.Packet_T
   is
      P : P3.Packet_T;
   begin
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
      return P;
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
               P := To_Current (O, Country);
            end;
         when others =>
            P := (others => <>);
            OK := False;
      end case;
   end Decode_3;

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
      P := (others => <>);
      Braking_Of_203 (O, P);
   end Decode_203;

end EVC_Air_Gap;
