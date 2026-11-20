--  ETCS on-board (EVC)
--  The Euroradio message, implementation.

package body ETCS_Message
  with SPARK_Mode => On
is

   -----------
   -- Value --
   -----------

   function Value (M : Message_T; Var : Variable_T) return Unsigned_64 is
   begin
      if M.Layout in Old_Message_T then
         for I in 1 .. Layout_Field_Count (M.Layout) loop
            pragma Loop_Invariant (True);  --  nothing needed after the loop
            if Layout_Fields (M.Layout) (I) = Var then
               return M.Values (I);
            end if;
         end loop;
      elsif M.Kind /= Unknown then
         for I in 1 .. Field_Count (M.Kind) loop
            pragma Loop_Invariant (True);  --  nothing needed after the loop
            if Fields (M.Kind) (I) = Var then
               return M.Values (I);
            end if;
         end loop;
      end if;
      return 0;
   end Value;

   --  The packet E is the one of Rule. A packet in a translated layout of
   --  an older version by the packet of 4.0.0 it is read as: 6.5.2.3.1.1.2
   --  and .3 give the packets 73 and 74 the numbers 72 and 76 for 2.0 and
   --  2.1, whose list of the common optional packets (6.5.2.3.1.2.1) names
   --  72 and 76 where 8.4.4.4.1.1 names 73 and 74; any other packet by the
   --  number received
   function Matches (Rule : Rule_T; E : Entry_T) return Boolean is
     (if E.Layout in Old_Layout_T and then E.Kind /= Unknown
      then Natural (Rule.First) = ETCS_Catalogue.NID_Of (E.Kind)
           or else Natural (Rule.Second) = ETCS_Catalogue.NID_Of (E.Kind)
      else Natural (Rule.First) = Natural (E.NID)
           or else Natural (Rule.Second) = Natural (E.NID));

   -----------
   -- Parse --
   -----------

   procedure Parse (Data      : Byte_Array;
                    Direction : Direction_T;
                    Sender    : Sender_T;
                    M         : out Message_T;
                    Status    : out Status_T;
                    Version   : Natural := 48)
   is
      R         : Reader (Max_Bytes);
      V         : Unsigned_64;
      E         : Entry_T;
      Result    : Scan_Result_T;
      K         : Message_Kind_T;
      First     : Rule_Index_T;
      Last      : Natural;
      Mandatory : Natural;   -- the next rule to look at as mandatory
      Expect    : Natural;   -- the rule of the next packet, 0 if optional
      Found     : Natural;
      Optionals : Boolean := False;
      Repeat    : Boolean;
      ML        : Message_Layout_T;
      --  a train to track message in a layout of an older version
      Own       : Boolean;

      --  Rule J of the message, in its own layout when Own
      function Rule (J : Positive) return Rule_T is
        (if Own
         then (if J <= Total_Layout_Rules then Layout_Rules (J)
               else Layout_Rules (1))
         else (if J <= Total_Rules then Rules (J) else Rules (1)));
   begin
      M := (Direction => Direction,
            Kind      => Unknown,
            Layout    => Current,
            Values    => (others => 0),
            Index     => (others => (others => <>)),
            Data      => (others => 0),
            others    => 0);
      if Data'Length > Max_Bytes then
         Status := Bad_Length;
         return;
      end if;
      Load (R, Data, 8 * Data'Length);
      M.Data (1 .. Data'Length) := Data;
      M.Length := Data'Length;

      --  NID_MESSAGE, L_MESSAGE (8.4.4.2)
      Read (R, 8, V);
      M.Values (1) := V;
      K := Kind (Direction, Natural (V));
      Read (R, 10, V);
      M.Values (2) := V;
      if Failed (R) then
         Status := Truncated;
         return;
      end if;
      if Natural (V) /= Data'Length then
         Status := Bad_Length;
         return;
      end if;
      if K = Unknown then
         Status := Unknown_Message;
         return;
      end if;
      --  6.5.1.6, 6.5.2.3: the message in the version of the session
      ML := Message_Layout (Direction, Natural (M.Values (1)), Version);
      if ML = Not_In_Version then
         Status := Unknown_Message;
         return;
      end if;
      Own := ML in Old_Message_T
               and then ML not in Track_M15_V1_0 | Track_M34_V1_0;
      M.Kind := K;
      if Own then
         M.Layout := ML;
      end if;
      --  8.5.3 "Transmitted by" (8.5.2 "Transmitted to")
      if not (if Own then Layout_Sent_By (ML) (Sender)
              else Sent_By (K) (Sender))
      then
         Status := Wrong_Sender;
         return;
      end if;

      --  the other variables of the message, header included: in its own
      --  layout when Own (Layout_Fields); messages 15 and 34 of X = 1 are
      --  those of 4.0.0 without D_REF (6.6.3.3.2 [1]: D_REF set to 0)
      if Own then
         for I in 3 .. Layout_Field_Count (ML) loop
            pragma Loop_Invariant (Limit (R) = 8 * Data'Length);
            Read (R, Bits (Layout_Fields (ML) (I)), V);
            M.Values (I) := V;
         end loop;
      else
         for I in 3 .. Field_Count (K) loop
            pragma Loop_Invariant (Limit (R) = 8 * Data'Length);
            if ML /= Current and then Fields (K) (I) = D_REF then
               M.Values (I) := 0;
            else
               Read (R, Bits (Fields (K) (I)), V);
               M.Values (I) := V;
            end if;
         end loop;
      end if;
      --  6.6.3.3.2 [2]: messages 40 and 41 of X = 1 taken as received with
      --  NID_LRBG = 16777215 (NID_C 1023, NID_BG 16383)
      if Version / 16 = 1 and then K in Track_M40 | Track_M41 then
         M.Values (5) := 1023;
         M.Values (6) := 16383;
      end if;
      if Failed (R) then
         Status := Truncated;
         return;
      end if;
      --  3.16.1.1.1: no spare value, by the tables of the version
      --  (6.5.1.5.34.4 for the 147 to an RBC of X = 1)
      if Own then
         for I in 1 .. Layout_Field_Count (ML) loop
            pragma Loop_Invariant (True);  --  nothing needed after the loop
            if not Valid_Code (Layout_Fields (ML) (I), M.Values (I),
                               Version)
            then
               Status := Invalid_Value;
               return;
            end if;
         end loop;
      else
         for I in 1 .. Field_Count (K) loop
            pragma Loop_Invariant (True);  --  nothing needed after the loop
            if not Valid_Code (Fields (K) (I), M.Values (I), Version) then
               Status := Invalid_Value;
               return;
            end if;
         end loop;
      end if;

      --  the rules of its packets, of its own layout when Own
      if Own then
         First := Layout_First_Rule (ML);
         Last := Natural'Min (First + Layout_Rule_Count (ML) - 1,
                              Total_Layout_Rules);
      else
         First := First_Rule (K);
         Last := Natural'Min (First + Rule_Count (K) - 1, Total_Rules);
      end if;
      for J in First .. Last loop
         if Rule (J).Optional then
            Optionals := True;
         end if;
      end loop;

      Mandatory := First;
      for Step in 1 .. Max_Packets + 1 loop
         pragma Loop_Invariant (M.Kind = K and then M.Length = Data'Length);
         pragma Loop_Invariant (Limit (R) = 8 * M.Length);
         pragma Loop_Invariant (M.Unknown <= M.Count);
         pragma Loop_Invariant (M.Old_Layouts <= M.Count);
         pragma Loop_Invariant (M.Ignored <= M.Count);
         pragma Loop_Invariant (Mandatory >= First);
         pragma Loop_Invariant
           (for all I in 1 .. M.Count =>
              M.Index (I).Length > 0
              and then M.Index (I).Offset + M.Index (I).Length
                       <= Position (R));
         Expect :=
           (if Mandatory <= Last and then not Rule (Mandatory).Optional
            then Mandatory else 0);
         --  what is left is the padding (8.4.4.5)
         if Remaining (R) < 8 then
            Status := (if Expect /= 0 then Missing_Packet
                      elsif Own then Old_Layout else Accepted);
            return;
         end if;
         Scan (Direction, Version, R, E, Result, Sender => Sender);
         case Result is
            when End_Of_Data =>
               --  packet 255 is not a packet of radio messages
               Status := Packet_Not_Allowed;
               return;
            when Truncated =>
               Status := Truncated;
               return;
            when Bad_Length | Undecodable =>
               Status := Packet_Structure;
               return;
            when Invalid_Value =>
               Status := Invalid_Value;
               return;
            when Scanned =>
               --  7.4.2 "Transmitted by", 7.4.3 "Transmitted to"
               if E.Kind /= Unknown
                 and then not ETCS_Catalogue.Sent_By (E.Kind) (Sender)
               then
                  Status := Wrong_Sender;
                  return;
               end if;
               if Expect /= 0 then
                  --  8.4.1.2: the mandatory packets in their order
                  if not Matches (Rule (Expect), E) then
                     Status := Missing_Packet;
                     return;
                  end if;
                  Repeat := Rule (Expect).Repeat;
                  Mandatory := Mandatory + 1;
               else
                  Found := 0;
                  for J in First .. Last loop
                     if Rule (J).Optional
                       and then Matches (Rule (J), E)
                       and then Rule (J).From (Sender)
                       --  6.5.2.3.1.2.1: no packet 67 among the common
                       --  optional packets of an RBC of 2.0 or 2.1
                       and then not (Direction = Track_To_Train
                                     and then Sender = RBC
                                     and then Version in 32 .. 33
                                     and then E.NID = 67)
                     then
                        Found := J;
                        exit;
                     end if;
                  end loop;
                  if Found /= 0 then
                     Repeat := Rule (Found).Repeat;
                  elsif E.Kind = Unknown and then Optionals then
                     Repeat := True;
                  else
                     Status := Packet_Not_Allowed;
                     return;
                  end if;
               end if;
               --  8.4.1.5: one instance in a train to track message,
               --  unless the rule allows several. Decision: in a track
               --  to train message a second instance is indexed and taken
               --  by the readers in its order (8.4.1.4 is a trackside
               --  requirement, 9.4.8, and no criterion of 3.16.1.1)
               if not Repeat and then Direction = Train_To_Track then
                  for I in 1 .. M.Count loop
                     if M.Index (I).NID = E.NID then
                        Status := Duplicate_Packet;
                        return;
                     end if;
                  end loop;
               end if;
               if M.Count = Max_Packets then
                  Status := Too_Many_Packets;
                  return;
               end if;
               M.Count := M.Count + 1;
               M.Index (M.Count) := E;
               case E.Layout is
                  when Current =>
                     null;
                  when Old_Layout_T =>
                     M.Old_Layouts := M.Old_Layouts + 1;
                  when Not_In_Version =>
                     if Version / 16 = 1 and then E.NID = 76 then
                        --  6.6.3.1.1.1: no consistency error, ignored
                        M.Ignored := M.Ignored + 1;
                     else
                        M.Unknown := M.Unknown + 1;
                     end if;
               end case;
         end case;
      end loop;
      Status := Too_Many_Packets;
   end Parse;

   -----------------
   -- Open_Packet --
   -----------------

   procedure Open_Packet (M : Message_T; I : Positive; R : in out Reader) is
      E : constant Entry_T := M.Index (I);
   begin
      Load (R, M.Data (1 .. M.Length), 8 * M.Length);
      Seek (R, E.Offset);
      Set_Limit (R, E.Offset + E.Length);
   end Open_Packet;

   ------------------
   -- Write_Fields --
   ------------------

   procedure Write_Fields (W      : in out Writer;
                           Kind   : Known_Message_T;
                           Values : Value_Array;
                           OK     : out Boolean)
   is
   begin
      Write (W, 8, Unsigned_64 (ETCS_Message_Catalogue.NID_Of (Kind)));
      Write (W, 10, 0);
      for I in 3 .. Field_Count (Kind) loop
         pragma Loop_Invariant (True);  --  nothing needed after the loop
         Write (W, Bits (Fields (Kind) (I)), Values (I));
      end loop;
      OK := not Failed (W);
   end Write_Fields;

   procedure Write_Fields (W       : in out Writer;
                           Kind    : Known_Message_T;
                           Values  : Value_Array;
                           Version : Natural;
                           Own     : Value_Array;
                           OK      : out Boolean)
   is
      ML : constant Message_Layout_T :=
        Message_Layout (Train_To_Track, ETCS_Message_Catalogue.NID_Of (Kind),
                        Version);
      Var : Variable_T;
      Val : Unsigned_64;
   begin
      if ML not in Old_Message_T then
         Write_Fields (W, Kind, Values, OK);
         return;
      end if;
      Write (W, 8, Unsigned_64 (Layout_NID (ML)));
      Write (W, 10, 0);
      for I in 3 .. Layout_Field_Count (ML) loop
         pragma Loop_Invariant (True);  --  nothing needed after the loop
         Var := Layout_Fields (ML) (I);
         Val := Own (I);
         for J in 3 .. Field_Count (Kind) loop
            pragma Loop_Invariant (True);  --  nothing needed after the loop
            if Fields (Kind) (J) = Var then
               Val := Values (J);
               exit;
            end if;
         end loop;
         Write (W, Bits (Var), Val);
      end loop;
      OK := not Failed (W);
   end Write_Fields;

   ------------
   -- Finish --
   ------------

   procedure Finish (W : in out Writer; OK : out Boolean) is
   begin
      if Position (W) mod 8 /= 0 then
         Fill (W, 8 - Position (W) mod 8, One => False);
      end if;
      OK := not Failed (W)
        and then Position (W) mod 8 = 0
        and then Position (W) / 8 <= Max_Bytes;
      if OK then
         Patch (W, 8, 10, Unsigned_64 (Position (W) / 8));
         OK := not Failed (W);
      end if;
   end Finish;

end ETCS_Message;
