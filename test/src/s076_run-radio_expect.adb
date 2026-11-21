--  ETCS on-board (EVC)
--  The SUBSET-076 runner: an RTM expectation step (host only).
--
--  Judged against the RTM outputs of the step's observation window
--  (S076_Bench.Radio), in any session:
--
--  expect RTM connect / no-connect            a request to set up a safe
--                                             radio connection (or none)
--  expect RTM disconnect / no-disconnect      a request to release it
--  expect RTM registration / no-registration  a request to register to a
--                                             radio network; NID_MN when
--                                             the line gives a number
--  expect RTM message N [packets p ...] F=v   a message N that decodes as
--                                             a train to track message
--                                             (ETCS_Message.Parse) with
--                                             each packet named ("0/1":
--                                             either) and each field
--                                             named with a value (decimal,
--                                             or a bit pattern of 0, 1 and
--                                             x): a field of packet 0, 1
--                                             or 4 (Packet_Field), else
--                                             the message's own; any
--                                             message N of the window
--  expect RTM no-message N                    no message N
--
--  The radio infill request (153) is read as its receiver, an RIU,
--  and its group and Q_INFILL compared with the step's own message
--  block (Infill_Mismatch); SA-PERMISSION is not in the port. The failure signatures name the message and what is
--  missing only, so that the report counts the sequences waiting for
--  each message of the on-board.

with ETCS_Bits;
with ETCS_Catalogue;
with ETCS_Message;
with ETCS_Train_Packets.P0;
with ETCS_Train_Packets.P0_V1_0;
with ETCS_Train_Packets.P1;
with ETCS_Train_Packets.P1_V1_0;
with ETCS_Train_Packets.P11_V1_0;
with ETCS_Train_Packets.P4;
with ETCS_Train_Packets.P10;
with ETCS_Variables;

separate (S076_Run)
function Radio_Expect (St : Step_T) return Judgement_T is
   use type EVC_Ports.RTM_Request_T;
   use type ETCS_Message.Status_T;
   Kind : constant String := W (3);
   Neg  : constant Boolean := Starts (Kind, "no-");
   Base : constant String :=
     (if Neg then Kind (Kind'First + 3 .. Kind'Last) else Kind);

   --  a request of the window; for a negative, one made after the
   --  window's input took effect (Input_Ms): the set-up requests the
   --  bench's Testab repeats on the way to the input's place are the
   --  input's window but not its effect (4060300_10 step 48, the
   --  requests of 110 s and 150 s on the way to the desk closure at
   --  550 m; 3050300_05 step 52, every 40 s on the way to the border)
   function Request_Seen (Code : Natural) return Natural is
   begin
      for I in 1 .. B.Radio_Count loop
         if B.Radio (I).Is_Request and then B.Radio (I).Code = Code
           and then not (Neg and then B.Radio (I).At_Ms <= Input_Ms)
         then
            return I;
         end if;
      end loop;
      return 0;
   end Request_Seen;

   function Request (R : EVC_Ports.RTM_Request_T; What : String)
     return Judgement_T
   is
      Found : constant Natural :=
        Request_Seen (EVC_Ports.RTM_Request_T'Pos (R) + 1);

      --  The digits of the NID_RADIO of request I (bytes 5 to 12 after
      --  the code, BCD up to the first F: EVC_Ports, request 1)
      function Phone_Of (I : Positive) return String is
         S : String (1 .. 16);
         N : Natural := 0;
         D : Natural;
      begin
         for K in 0 .. 15 loop
            D := Natural (B.Radio (I).Data (5 + K / 2));
            D := (if K mod 2 = 0 then D / 16 else D mod 16);
            exit when D > 9;
            N := N + 1;
            S (N) := Character'Val (48 + D);
         end loop;
         return S (1 .. N);
      end Phone_Of;
   begin
      if Neg and then R = EVC_Ports.Request_Set_Up
        and then Length (Replaced_Phone) > 0
        and then Has (Image (St.Comment), "previously stored")
      then
         --  4080453_01 steps 86 and 140: "No communication session shall
         --  be established with the previously stored RBC Info: NOT
         --  (NID_RADIO=<previously stored>)", after the driver entered
         --  another contact (RBC_Data_Entry): a request with the new
         --  NID_RADIO is the next step's
         declare
            Seen : Unbounded_String;
         begin
            for I in 1 .. B.Radio_Count loop
               if B.Radio (I).Is_Request and then B.Radio (I).Code = 1 then
                  if Phone_Of (I) = To_String (Replaced_Phone) then
                     return Fail ("RTM a request connect with the replaced"
                                  & " NID_RADIO "
                                  & To_String (Replaced_Phone));
                  end if;
                  Seen := Seen & " " & Phone_Of (I);
               end if;
            end loop;
            return Pass ("RTM no request connect with the replaced"
                         & " NID_RADIO " & To_String (Replaced_Phone)
                         & " (requests:" & To_String (Seen) & ")");
         end;
      elsif Neg then
         return Check (Found = 0, "RTM no request " & What, "one");
      elsif Found = 0 then
         return Fail ("not requested");
      end if;
      if R = EVC_Ports.Request_Registration then
         for K in 4 .. Line.Count loop
            declare
               Wd : constant String := W (K);
            begin
               if Starts (Wd, "NID_MN=")
                 and then Wd'Length > 7
                 and then (for all C of Wd (Wd'First + 7 .. Wd'Last) =>
                             C in '0' .. '9')
               then
                  declare
                     D : constant B.Radio_Out_T := B.Radio (Found);
                     V : constant Natural :=
                       (if D.Length >= 3
                        then Natural (D.Data (1)) * 65536
                             + Natural (D.Data (2)) * 256
                             + Natural (D.Data (3))
                        else 0);
                  begin
                     if V /= Natural'Value (Wd (Wd'First + 7 .. Wd'Last))
                     then
                        return Fail ("NID_MN="
                                     & Wd (Wd'First + 7 .. Wd'Last)
                                     & ", got" & Natural'Image (V));
                     end if;
                  end;
               end if;
            end;
         end loop;
      end if;
      return Pass ("RTM request " & What);
   end Request;

   --  Value matches the expected text: decimal, or a pattern of 0, 1, x
   --  (the most significant bit first, as wide as the pattern); Bits: the
   --  field is a set of bits, its 0/1 text always a pattern (the reason
   --  16 of Q_MARQSTREASON is written 10000); Width: the variable's
   --  length, a text of 0 and 1 exactly as long is a pattern too
   --  (Q_STATUSLRBG=10 is 2, unknown, 7.5.1.137: as decimal it would
   --  exceed the variable)
   function Matches (Value : Unsigned_64; Text : String;
                     Judged : out Boolean;
                     Bits   : Boolean := False;
                     Width  : Natural := 0) return Boolean
   is
      T : constant String :=
        (if Text'Length >= 2 and then Text (Text'First) = '<'
           and then Text (Text'Last) = '>'
         then Text (Text'First + 1 .. Text'Last - 1) else Text);
   begin
      Judged := T'Length > 0;
      if not Judged then
         return True;
      elsif (for all C of T => C in '0' .. '1' | 'x' | 'X')
        and then (Bits
                  or else (T'Length > 1 and then T'Length = Width)
                  or else (T'Length > 1 and then (T (T'First) = '0'
                                                  or else Has (T, "x"))))
      then
         for K in T'Range loop
            declare
               Bit : constant Unsigned_64 :=
                 Shift_Right (Value, T'Last - K) and 1;
            begin
               if (T (K) = '0' and then Bit /= 0)
                 or else (T (K) = '1' and then Bit /= 1)
               then
                  return False;
               end if;
            end;
         end loop;
         return True;
      elsif (for all C of T => C in '0' .. '9') and then T'Length <= 18 then
         return Value = Unsigned_64'Value (T);
      end if;
      Judged := False;
      return True;
   end Matches;

   --  A field of a packet of M by name: the position report (0, 1) and
   --  the error report (4) of the train to track messages, the packets
   --  the sequences name with a field (M_ERROR, V_TRAIN, M_LEVEL), the
   --  Train Data (11) in the layout of X = 1, and the safe consist
   --  length of messages 131 and 133 (10);
   --  Found False for another field or packet
   procedure Packet_Field (M     : ETCS_Message.Message_T;
                           Name  : String;
                           Got   : out Unsigned_64;
                           Found : out Boolean)
   is
      P0 : ETCS_Train_Packets.P0.Packet_T;
      P1 : ETCS_Train_Packets.P1.Packet_T;
      O0 : ETCS_Train_Packets.P0_V1_0.Packet_T;
      O1 : ETCS_Train_Packets.P1_V1_0.Packet_T;
      O11 : ETCS_Train_Packets.P11_V1_0.Packet_T;
      P4 : ETCS_Train_Packets.P4.Packet_T;
      P10 : ETCS_Train_Packets.P10.Packet_T;
      OK : Boolean;
      procedure Take (V : Unsigned_64) is
      begin
         Got := V;
         Found := True;
      end Take;
   begin
      Got := 0;
      Found := False;
      for I in 1 .. M.Count loop
         declare
            Rd : ETCS_Bits.Reader (ETCS_Message.Max_Bytes);
         begin
            ETCS_Message.Open_Packet (M, I, Rd);
            case M.Index (I).NID is
               when 0 =>
                  if M.Index (I).Layout in ETCS_Catalogue.Train_P0_V1_0 then
                     ETCS_Train_Packets.P0_V1_0.Decode (Rd, O0, OK);
                     P0 := (V_TRAIN => O0.V_TRAIN, M_LEVEL => O0.M_LEVEL,
                            M_MODE => ETCS_Variables.M_MODE_T (O0.M_MODE),
                            others => <>);
                  else
                     ETCS_Train_Packets.P0.Decode (Rd, P0, OK);
                  end if;
                  if not OK then
                     null;
                  elsif Same (Name, "V_TRAIN") then
                     Take (Unsigned_64 (P0.V_TRAIN));
                  elsif Same (Name, "M_LEVEL") then
                     Take (Unsigned_64 (P0.M_LEVEL));
                  elsif Same (Name, "M_MODE") then
                     Take (Unsigned_64 (P0.M_MODE));
                  end if;
               when 1 =>
                  if M.Index (I).Layout in ETCS_Catalogue.Train_P1_V1_0 then
                     ETCS_Train_Packets.P1_V1_0.Decode (Rd, O1, OK);
                     P1 := (V_TRAIN => O1.V_TRAIN, M_LEVEL => O1.M_LEVEL,
                            M_MODE => ETCS_Variables.M_MODE_T (O1.M_MODE),
                            others => <>);
                  else
                     ETCS_Train_Packets.P1.Decode (Rd, P1, OK);
                  end if;
                  if not OK then
                     null;
                  elsif Same (Name, "V_TRAIN") then
                     Take (Unsigned_64 (P1.V_TRAIN));
                  elsif Same (Name, "M_LEVEL") then
                     Take (Unsigned_64 (P1.M_LEVEL));
                  elsif Same (Name, "M_MODE") then
                     Take (Unsigned_64 (P1.M_MODE));
                  end if;
               when 11 =>
                  if M.Index (I).Layout in ETCS_Catalogue.Train_P11_V1_0 then
                     ETCS_Train_Packets.P11_V1_0.Decode (Rd, O11, OK);
                     if not OK then
                        null;
                     elsif Same (Name, "NID_OPERATIONAL") then
                        Take (Unsigned_64 (O11.NID_OPERATIONAL));
                     elsif Same (Name, "NC_TRAIN") then
                        Take (Unsigned_64 (O11.NC_TRAIN));
                     elsif Same (Name, "L_TRAIN") then
                        Take (Unsigned_64 (O11.L_TRAIN));
                     elsif Same (Name, "V_MAXTRAIN") then
                        Take (Unsigned_64 (O11.V_MAXTRAIN));
                     elsif Same (Name, "M_LOADINGGAUGE") then
                        Take (Unsigned_64 (O11.M_LOADINGGAUGE));
                     elsif Same (Name, "M_AXLELOAD") then
                        Take (Unsigned_64 (O11.M_AXLELOAD));
                     elsif Same (Name, "M_AIRTIGHT") then
                        Take (Unsigned_64 (O11.M_AIRTIGHT));
                     end if;
                  end if;
               when 4 =>
                  ETCS_Train_Packets.P4.Decode (Rd, P4, OK);
                  if OK and then Same (Name, "M_ERROR") then
                     Take (Unsigned_64 (P4.M_ERROR));
                  end if;
               when 10 =>
                  ETCS_Train_Packets.P10.Decode (Rd, P10, OK);
                  if not OK then
                     null;
                  elsif Same (Name, "Q_SAFECONSISTLENGTH") then
                     Take (Unsigned_64 (P10.Q_SAFECONSISTLENGTH));
                  elsif not P10.Has_L_CONSISTFRONTENGINENOM then
                     null;
                  elsif Same (Name, "L_CONSISTFRONTENGINENOM") then
                     Take (Unsigned_64 (P10.L_CONSISTFRONTENGINENOM));
                  elsif Same (Name, "L_CONSISTFRONTENGINEMIN") then
                     Take (Unsigned_64 (P10.L_CONSISTFRONTENGINEMIN));
                  elsif Same (Name, "L_CONSISTFRONTENGINEMAX") then
                     Take (Unsigned_64 (P10.L_CONSISTFRONTENGINEMAX));
                  elsif Same (Name, "L_CONSISTREARENGINENOM") then
                     Take (Unsigned_64 (P10.L_CONSISTREARENGINENOM));
                  elsif Same (Name, "L_CONSISTREARENGINEMIN") then
                     Take (Unsigned_64 (P10.L_CONSISTREARENGINEMIN));
                  elsif Same (Name, "L_CONSISTREARENGINEMAX") then
                     Take (Unsigned_64 (P10.L_CONSISTREARENGINEMAX));
                  end if;
               when others =>
                  null;
            end case;
         end;
         exit when Found;
      end loop;
   end Packet_Field;

   --  The expectation against output Found of the window, message Nid
   --  The radio infill request M (153) against the step's own message
   --  block, read the same way (3.9.3.11 c): NID_C and NID_BG of the
   --  next main signal balise group, and Q_INFILL): the first field
   --  that differs as "NAME=expected", "" when none does or the step has
   --  no block that decodes. Decision (a defect of SUBSET-076, as the
   --  159's packet 2): a block whose NID_C and NID_BG are not the next
   --  main signal balise group of any packet 133 given before the step
   --  (3.9.3.8 b), 3.9.3.11 c)) has that pair not judged, a gap noted
   --  with what it names (Group_Defect), the rest judged (3090300_03
   --  step 58 names the order's group 2 where the packet 133 of BG2d
   --  names 3, as 3090300_01 step 58 has it for the same order). A
   --  field the step's line names (FIELD=value) is judged by the line,
   --  not by the block (3090300_08 step 63: the line "Q_INFILL=1
   --  NID_BG=<BGa>" at the group missed, the block Q_INFILL 0 and
   --  NID_BG 0)
   function Infill_Mismatch (M : ETCS_Message.Message_T; Version : Natural)
                            return String is
      use type ETCS_Variables.Variable_T;

      --  "" when the group C, BG is the next main signal balise group
      --  of a packet 133 of a telegram given before the step (its
      --  second NID_C and NID_BG, 7.4.2.39), else what it is: "the
      --  order's group" (the group of a telegram with a packet 133),
      --  "the LRBG" (Lrbg, NID_C * 2**14 + NID_BG, -1 for none),
      --  "another country", or "another group"
      function Group_Defect (C, BG : Natural; Lrbg : Integer) return String
      is
         Order_Group, Country : Boolean := False;
      begin
         for T in 1 .. Seq.Telegram_Count loop
            declare
               G : S076_Sequences.Telegram_T renames Seq.Telegrams (T);

               function Get (At_Bit, Width : Natural) return Natural is
                  V : Natural := 0;
               begin
                  for K in At_Bit .. At_Bit + Width - 1 loop
                     V := V * 2;
                     if K / 8 + 1 <= G.Data'Last
                       and then (Shift_Right (G.Data (K / 8 + 1), 7 - K mod 8)
                                 and 1) = 1
                     then
                        V := V + 1;
                     end if;
                  end loop;
                  return V;
               end Get;

               At_Bit : Natural := 50;   -- after the header, 7.4.1.1
            begin
               if G.Step < St.Number and then G.Has_Bits
                 and then not G.Loop_Tag
               then
                  while At_Bit + 23 <= G.Bits and then Get (At_Bit, 8) /= 255
                  loop
                     if Get (At_Bit, 8) = 133 and then At_Bit + 153 <= G.Bits
                     then
                        if Get (At_Bit + 129, 10) = C then
                           Country := True;
                           if Get (At_Bit + 139, 14) = BG then
                              return "";
                           end if;
                        end if;
                        if G.NID_C = C and then G.NID_BG = BG then
                           Order_Group := True;
                        end if;
                     end if;
                     exit when Get (At_Bit + 10, 13) = 0;
                     At_Bit := At_Bit + Get (At_Bit + 10, 13);
                  end loop;
               end if;
            end;
         end loop;
         if Order_Group then
            return "the order's group";
         elsif Lrbg = C * 16384 + BG then
            return "the LRBG";
         elsif not Country then
            return "another country";
         end if;
         return "another group";
      end Group_Defect;

      function Named_On_Line (V : ETCS_Variables.Variable_T) return Boolean
      is (for some F in 5 .. Line.Count =>
            Starts (W (F), ETCS_Variables.Variable_T'Image (V) & "="));
   begin
      for I in 1 .. Seq.Message_Count loop
         if Seq.Messages (I).Step = St.Number
           and then Seq.Messages (I).NID = 153
           and then Seq.Messages (I).Has_Bits
         then
            declare
               E      : ETCS_Message.Message_T;
               Status : ETCS_Message.Status_T;
               Data   : B.Byte_Array (1 .. (Seq.Messages (I).Bits + 7) / 8);
               LRBG   : Unsigned_64;
               Has_LRBG : Boolean;
            begin
               for K in Data'Range loop
                  Data (K) := Seq.Messages (I).Data (K);
               end loop;
               ETCS_Message.Parse (Data, ETCS_Catalogue.Train_To_Track,
                                   ETCS_Catalogue.RIU, E, Status, Version);
               if Status /= ETCS_Message.Accepted then
                  Note_Gap ("153 block of the step does not decode");
                  return "";
               end if;
               Packet_Field (E, "NID_LRBG", LRBG, Has_LRBG);
               declare
                  Defect : constant String :=
                    Group_Defect
                      (Natural (ETCS_Message.Value (E, ETCS_Variables.NID_C)),
                       Natural (ETCS_Message.Value (E, ETCS_Variables.NID_BG)),
                       (if Has_LRBG then Integer (LRBG) else -1));
                  Unplaced : constant Boolean := Defect /= "";
                  Names : constant array (1 .. 3) of ETCS_Variables.Variable_T
                    := (ETCS_Variables.Q_INFILL, ETCS_Variables.NID_C,
                        ETCS_Variables.NID_BG);
               begin
                  if Unplaced then
                     Note_Gap ("153.NID_C/NID_BG (SUBSET-076 defect, 3.9.3.11"
                               & " c): the block names " & Defect & ")");
                  end if;
                  for N of Names loop
                     if (N = ETCS_Variables.Q_INFILL or else not Unplaced)
                       and then not Named_On_Line (N)
                       and then ETCS_Message.Value (M, N)
                                /= ETCS_Message.Value (E, N)
                     then
                        return ETCS_Variables.Variable_T'Image (N) & "="
                          & Img (Natural (ETCS_Message.Value (E, N)));
                     end if;
                  end loop;
               end;
            end;
            return "";
         end if;
      end loop;
      return "";
   end Infill_Mismatch;

   function One (Nid : String; Found : Positive) return Judgement_T is
      M      : ETCS_Message.Message_T;
      Status : ETCS_Message.Status_T;
   begin
      declare
         D : constant B.Radio_Out_T := B.Radio (Found);
      begin
         --  the 153 goes to an RIU only, and is read as its receiver
         ETCS_Message.Parse (D.Data (1 .. D.Length),
                             ETCS_Catalogue.Train_To_Track,
                             (if Nid = "153" then ETCS_Catalogue.RIU
                              else ETCS_Catalogue.RBC),
                             M, Status, D.Version);
      end;
      --  a message read whole in the layout of the RBC's version (Old_Layout:
      --  132, 150, 159 of an older one) is judged by that layout's fields
      --  (ETCS_Message.Value) and its packets
      if Status not in ETCS_Message.Accepted | ETCS_Message.Old_Layout then
         return Fail (Nid & " does not decode ("
                      & ETCS_Message.Status_T'Image (Status) & ")");
      end if;
      declare
         K : Positive := 5;
      begin
         --  packets p ... (up to the first FIELD=value)
         if Line.Count >= 5 and then Same (W (5), "packets") then
            K := 6;
            while K <= Line.Count
              and then Ada.Strings.Fixed.Index (W (K), "=") = 0
            loop
               declare
                  Alts : constant String := W (K);
                  Any  : Boolean := False;
                  From : Positive := Alts'First;
               begin
                  --  a defect of SUBSET-076: the 6060 family's step of the
                  --  159 to an RBC of 1.0, 1.1 or 2.0 lists the packet 2
                  --  of the 3.0 wording of 3.5.3.7 d) where 6.6.3.4.1.1,
                  --  6.6.3.4.5 [6] and 6.6.5.3.7 [2] put the packet 3, and
                  --  the step's own comment says "P#3 replaces P#2":
                  --  that packet number is not judged, the rest is
                  if Nid = "159" and then Alts = "2"
                    and then B.Radio (Found).Version in 16 | 17 | 32
                  then
                     Note_Gap ("159 packet 2 to an RBC of M_VERSION"
                               & Natural'Image (B.Radio (Found).Version)
                               & " (SUBSET-076 defect, 6.6.3.4.5 [6])");
                     Any := True;
                  end if;
                  for P in Alts'First .. Alts'Last + 1 loop
                     if P > Alts'Last or else Alts (P) = '/' then
                        if P > From
                          and then (for all C of Alts (From .. P - 1) =>
                                      C in '0' .. '9')
                          and then P - From <= 3
                        then
                           for J in 1 .. M.Count loop
                              if Natural (M.Index (J).NID)
                                 = Natural'Value (Alts (From .. P - 1))
                              then
                                 Any := True;
                              end if;
                           end loop;
                        else
                           Any := True;   -- not a number: not judged
                        end if;
                        From := P + 1;
                     end if;
                  end loop;
                  if not Any then
                     return Fail (Nid & ": packet "
                                  & Alts & " missing");
                  end if;
               end;
               K := K + 1;
            end loop;
         end if;
         --  FIELD=value of the message's own variables
         for F in K .. Line.Count loop
            declare
               Wd : constant String := W (F);
               Eq : constant Natural := Ada.Strings.Fixed.Index (Wd, "=");
               Var : ETCS_Variables.Variable_T;
               Known : Boolean := False;
               Judged : Boolean;
            begin
               if Eq > Wd'First then
                  for V in ETCS_Variables.Variable_T loop
                     if Same (ETCS_Variables.Variable_T'Image (V),
                              Wd (Wd'First .. Eq - 1))
                     then
                        Var := V;
                        Known := True;
                     end if;
                  end loop;
                  if Known then
                     declare
                        Got : Unsigned_64;
                        In_Packet : Boolean;
                     begin
                        --  a packet's field, else the message's own
                        Packet_Field (M, Wd (Wd'First .. Eq - 1),
                                      Got, In_Packet);
                        if not In_Packet then
                           Got := ETCS_Message.Value (M, Var);
                        end if;
                        if not Matches
                                 (Got, Wd (Eq + 1 .. Wd'Last), Judged,
                                  Bits => ETCS_Variables."="
                                            (Var,
                                             ETCS_Variables.Q_MARQSTREASON),
                                  Width => Natural
                                    (ETCS_Variables.Bits (Var)))
                        then
                           return Fail (Nid & ": "
                                        & Wd (Wd'First .. Eq - 1) & "="
                                        & Wd (Eq + 1 .. Wd'Last));
                        elsif not Judged then
                           Note_Gap (Nid & "." & Wd (Wd'First .. Eq - 1));
                        end if;
                     end;
                  else
                     Note_Gap (Nid & "." & Wd (Wd'First .. Eq - 1));
                  end if;
               end if;
            end;
         end loop;
      end;
      if Nid = "153" then
         declare
            Differs : constant String :=
              Infill_Mismatch (M, B.Radio (Found).Version);
         begin
            if Differs /= "" then
               return Fail (Nid & ": " & Differs);
            end if;
         end;
      end if;
      return Pass ("RTM message " & Nid);
   end One;

   --  Every message Nid of the window is a candidate: the first that
   --  meets the expectation passes it, else the first one's failure
   --  (a 136 by its period may come before the one of the event); only
   --  those of the session the step's comment names (Named_Session),
   --  not for a JRU record judged by its message
   function Message (Nid : String) return Judgement_T is
      First : Judgement_T;
      Seen  : Boolean := False;
   begin
      Expect_Session :=
        (if Judging_JRU then 0 else Named_Session (Image (St.Comment)));
      --  "no message after the timer": watched for one period of the
      --  timer from its expiry, so that a sending the timer would repeat
      --  is seen (3080200_03 step 87: the 132 of 130000 ms after the
      --  T_CYCRQST expiring at 122000 ms)
      if Neg and then Timer_Expiry_Ms >= B.Window_Ms then
         while B.Now_Ms < Timer_Expiry_Ms + Timer_Period_Ms loop
            Wait_Cycle;
         end loop;
      end if;
      for I in 1 .. B.Radio_Count loop
         if not B.Radio (I).Is_Request and then Img (B.Radio (I).Code) = Nid
           and then (Expect_Session = 0
                     or else B.Radio (I).Session = Expect_Session)
           --  B270: a message sent before the window's input (kept listed
           --  for the positive expectations, Keep_Radio) is no answer to
           --  it: 4080428_01 step 134, the 136 of step 129 before the 38;
           --  nor is one sent before the expiry of the timer of the
           --  window's input (Timer_Expiry_Ms): 4100103_26 step 163, "no
           --  136 after T_CYCLOC", the 136 of 117500 ms at the timer's
           --  start, 10 s before its expiry
           and then not (Neg and then B.Radio (I).At_Ms
                                      < Unsigned_64'Max
                                          (Unsigned_64'Max (B.Window_Ms,
                                                            Group_Input_Ms),
                                           Timer_Expiry_Ms))
           --  a sending an earlier step matched is no candidate
           --  (S076_Run.Matched)
           and then (Neg or else Judging_JRU
                     or else not Was_Matched (B.Radio (I)))
         then
            if Neg then
               return Check (False, "RTM no message " & Nid, "sent");
            end if;
            declare
               J : constant Judgement_T := One (Nid, I);
            begin
               if J.Verdict = Passed and then Judging_JRU then
                  return J;
               elsif J.Verdict = Passed then
                  Matched_Last := Matched_Last mod Max_Matched + 1;
                  Matched (Matched_Last) :=
                    (Session => B.Radio (I).Session,
                     Code    => B.Radio (I).Code,
                     At_Ms   => B.Radio (I).At_Ms);
                  return Pass ("RTM message " & Nid & " sent at t="
                               & Unsigned_64'Image (B.Radio (I).At_Ms)
                               & " ms (session"
                               & Natural'Image (B.Radio (I).Session) & ")");
               elsif not Seen then
                  First := J;
                  Seen := True;
               end if;
            end;
         end if;
      end loop;
      if Neg then
         return Check (True, "RTM no message " & Nid, "sent");
      elsif not Seen and then Expect_Session > 0 then
         return Fail (Nid & " not sent to session"
                      & Natural'Image (Expect_Session) & " ("
                      & (if Expect_Session = RBC_Accepting then "Accepting"
                         else "Handing Over") & " RBC)");
      elsif not Seen then
         return Fail (Nid & " not sent");
      end if;
      return First;
   end Message;
begin
   if Same (Base, "connect") then
      return Request (EVC_Ports.Request_Set_Up, "connect");
   elsif Same (Base, "disconnect") then
      return Request (EVC_Ports.Request_Release, "disconnect");
   elsif Same (Base, "registration") then
      return Request (EVC_Ports.Request_Registration, "registration");
   elsif Same (Base, "message") and then Line.Count >= 4 then
      return Message (W (4));
   end if;
   return NJ (R_Not_Modelled, "RTM " & Kind & " (not in the port)");
end Radio_Expect;
