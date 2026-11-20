--  ETCS on-board (EVC)
--  One passage over a balise group, implementation.

package body EVC_Balise_Groups
  with SPARK_Mode => On
is

   use type ETCS_Telegram.Header_T;

   --  3.16.2.4.8.1: the telegram T with default balise information of a
   --  duplicated pair, the only one of the pair read so far to have it:
   --  any other information it includes is ignored, its packets 254
   --  are kept for the message (3.16.2.4.9)
   procedure Keep_Default (T : in out ETCS_Telegram.Telegram_T)
     with Post => T.Header = T.Header'Old and then T.Count <= T.Count'Old
   is
      N : ETCS_Telegram.Packet_Count_T := 0;
   begin
      for K in 1 .. T.Count loop
         pragma Loop_Invariant
           (N < K and then T.Count = T.Count'Loop_Entry
            and then T.Header = T.Header'Loop_Entry);
         if T.Index (K).NID = 254 then
            N := N + 1;
            T.Index (N) := T.Index (K);
         end if;
      end loop;
      T.Count := N;
      T.Unknown := 0;
   end Keep_Default;

   procedure Start (P : out Passage_T;
                    T : ETCS_Telegram.Telegram_T;
                    R : Reading_T)
   is
   begin
      --  component by component: the aggregate of the whole passage,
      --  which reads the parameters, was built in a temporary (4.6 KB)
      --  and copied
      P.Open := True;
      P.Id := Identity (T.Header);
      P.N_TOTAL := T.Header.N_TOTAL;
      P.Linked := T.Header.Q_LINK = 1;
      P.Count := 1;
      P.Detected := 0;
      P.Detected_X := 0;
      for I in Slot_T loop
         pragma Loop_Invariant
           (P.Open and then P.Count = 1
            and then P.Id = Identity (T.Header));
         P.Readings (I) := R;
         P.Telegrams (I) := T;
      end loop;
      if R.Decoded and then R.M_DUP in 1 .. 2 and then Has_Default (T) then
         Keep_Default (P.Telegrams (1));
      end if;
   end Start;

   procedure Detect (P : in out Passage_T; X : Dist_T) is
   begin
      if not P.Open then
         P.Open := True;
         P.Id := Unknown_Identity;
         P.N_TOTAL := 0;
         P.Linked := False;
         P.Count := 0;
         P.Detected := 0;
      end if;
      if P.Count + P.Detected < Max_Balises then
         P.Detected := P.Detected + 1;
      end if;
      P.Detected_X := X;
   end Detect;

   --  The telegram T left out of the message: its header kept, its
   --  packets dropped
   procedure Drop_Packets (T : in out ETCS_Telegram.Telegram_T)
     with Post => T.Count = 0
   is
   begin
      T.Count := 0;
      T.Unknown := 0;
   end Drop_Packets;

   procedure Add (P : in out Passage_T;
                  T : ETCS_Telegram.Telegram_T;
                  R : Reading_T)
   is
      --  the default balise information of the new telegram is the only
      --  one of its pair read so far (3.16.2.4.8.1)
      Alone : Boolean := Has_Default (T) and then R.M_DUP in 1 .. 2;
   begin
      P.Count := P.Count + 1;
      P.Readings (P.Count) := R;
      P.Telegrams (P.Count) := T;
      if not R.Decoded then
         return;
      end if;
      for I in 1 .. P.Count - 1 loop
         pragma Loop_Invariant
           (P.Open and then P.Count = P.Count'Loop_Entry
            and then P.Id = P.Id'Loop_Entry);
         if P.Readings (I).Decoded and then Paired (P, I, P.Count)
           and then Has_Default (P.Telegrams (I)) = Has_Default (T)
         then
            --  3.16.2.4.8.2: both or none with default balise
            --  information, the last received composes the message
            Drop_Packets (P.Telegrams (I));
            Alone := False;
         end if;
      end loop;
      if Alone then
         Keep_Default (P.Telegrams (P.Count));
      end if;
   end Add;

   function Geometry (P : Passage_T) return Geometry_T is
      G      : Geometry_T;
      First  : Slot_T := 1;   -- the lowest balise number read
      Last   : Slot_T := 1;   -- the highest
      Ref_1  : Natural := 0;  -- balise 1
      Ref_2  : Natural := 0;  -- balise 2, duplicate of balise 1
   begin
      for I in 1 .. P.Count loop
         pragma Loop_Invariant (First <= P.Count and then Last <= P.Count);
         pragma Loop_Invariant (Ref_1 <= P.Count and then Ref_2 <= P.Count);
         if P.Readings (I).N_PIG < P.Readings (First).N_PIG then
            First := I;
         end if;
         if P.Readings (I).N_PIG > P.Readings (Last).N_PIG then
            Last := I;
         end if;
         if P.Readings (I).N_PIG = 0 and then Ref_1 = 0 then
            Ref_1 := I;
         end if;
         --  M_DUP 2: "this balise is a duplicate of the previous balise"
         if P.Readings (I).N_PIG = 1 and then P.Readings (I).M_DUP = 2
           and then Ref_2 = 0
         then
            Ref_2 := I;
         end if;
      end loop;

      if Ref_1 /= 0 then
         G.Has_Reference := True;
         G.Reference := P.Readings (Ref_1);
      elsif Ref_2 /= 0 then
         G.Has_Reference := True;
         G.Reference := P.Readings (Ref_2);
         G.Duplicate_Reference := True;
      end if;

      --  3.4.2.2.2: nominal is the direction of increasing numbers
      declare
         A : constant Reading_T := P.Readings (First);
         B : constant Reading_T := P.Readings (Last);
      begin
         if A.N_PIG /= B.N_PIG and then A.X /= B.X then
            G.Orientation := (if B.X > A.X then Plus else Minus);
         end if;
      end;

      --  the order of passing, else the movement at the detection
      declare
         A : constant Reading_T := P.Readings (1);
         B : constant Reading_T := P.Readings (P.Count);
      begin
         if B.X > A.X then
            G.Crossing := Plus;
         elsif B.X < A.X then
            G.Crossing := Minus;
         else
            G.Crossing := B.Motion;
         end if;
         G.Last_X := B.X;
      end;
      return G;
   end Geometry;

end EVC_Balise_Groups;
