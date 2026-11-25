--  ETCS on-board (EVC)
--  The bounded queue of the outputs, implementation.

with EVC_DMI_Port;

package body EVC_Outbox
  with SPARK_Mode => On,
       Refined_State => (Queue => (Data, Count, Dropped_Count,
                                   Kept, Kept_Count, Lost_Count, Msg,
                                   Status_N, Status_List,
                                   Taken_N, Taken_Starts),
                        Command => (Cmd_Held, Cmd_Payload, Cmd_At))
is

   --  The first byte of each record the last Take wrote (Taken_Start)
   Taken_N      : Natural range 0 .. Max_Taken := 0
     with Ghost;
   Taken_Starts : array (1 .. Max_Taken) of Positive := (others => 1)
     with Ghost;

   Data          : Byte_Array (1 .. Capacity) := (others => 0);
   Count         : Natural range 0 .. Capacity := 0;
   Dropped_Count : Natural := 0;

   Status_N    : Natural range 0 .. Max_Status := 0;
   Status_List : array (1 .. Max_Status) of Status_Event_T :=
     (others => (others => 0));

   --  The juridical messages kept, each: NID_MESSAGE u8, the time of its
   --  event u64 (little endian), the length in bits of its complementary
   --  part u16, that part bit-packed
   Kept_Header : constant := 11;
   Kept        : Byte_Array (1 .. JRU_Capacity) := (others => 0);
   Kept_Count  : Natural range 0 .. JRU_Capacity := 0;
   Lost_Count  : Natural := 0;
   --  The message Flush_JRU builds
   Msg : Byte_Array (1 .. EVC_JRU_Messages.Max_Length) := (others => 0);

   --  The TIU command record held, and the bytes of Data queued before
   --  the first one not taken (its place in the order of the records)
   Cmd_Held    : Boolean := False;
   Cmd_Payload : TIU_Output_T := (others => 0);
   Cmd_At      : Natural range 0 .. Capacity := 0;

   function Taken_Count return Natural is (Taken_N)
     with Refined_Global => Taken_N;
   function Taken_Start (J : Positive) return Positive is (Taken_Starts (J))
     with Refined_Global => (Input => Taken_Starts, Proof_In => Taken_N);

   function Used return Natural is (Count)
     with Refined_Global => Count;

   function Dropped return Natural is (Dropped_Count)
     with Refined_Global => Dropped_Count;

   function Status_Count return Natural is (Status_N)
     with Refined_Global => Status_N;

   function Status_Event (I : Positive) return Status_Event_T is
     (Status_List (I))
     with Refined_Global => (Input => Status_List, Proof_In => Status_N);

   procedure Clear_Status
     with Refined_Global => (Output => Status_N)
   is
   begin
      Status_N := 0;
   end Clear_Status;

   function TIU_Command_Held return Boolean is (Cmd_Held)
     with Refined_Global => Cmd_Held;

   function TIU_Command return TIU_Output_T is (Cmd_Payload)
     with Refined_Global => Cmd_Payload;

   procedure Clear
     with Refined_Global => (Output => (Count, Dropped_Count,
                                        Kept_Count, Lost_Count, Status_N,
                                        Cmd_Held, Cmd_At))
   is
   begin
      Cmd_Held := False;
      Cmd_At := 0;
      Status_N := 0;
      Count := 0;
      Dropped_Count := 0;
      Kept_Count := 0;
      Lost_Count := 0;
   end Clear;

   function JRU_Kept return Natural is (Kept_Count)
     with Refined_Global => Kept_Count;

   function JRU_Lost return Natural is (Lost_Count)
     with Refined_Global => Lost_Count;

   procedure Put (Port : Port_T; Payload : Byte_Array)
     with Refined_Global => (In_Out => (Data, Count, Dropped_Count,
                                        Status_N, Status_List))
   is
      Length : constant Natural := Payload'Length;
   begin
      if Port = DMI
        and then Length = EVC_DMI_Port.System_Status_Frame_T'Length
        and then Payload (Payload'First) = EVC_DMI_Port.MSG_SYSTEM_STATUS
        and then Status_N < Max_Status
      then
         Status_N := Status_N + 1;
         Status_List (Status_N) :=
           (Entry_Number => Payload (Payload'Last - 1),
            Event        => Payload (Payload'Last));
      end if;
      if Length > Capacity - Record_Header
        or else Count > Capacity - Record_Header - Length
      then
         if Dropped_Count < Natural'Last then
            Dropped_Count := Dropped_Count + 1;
         end if;
         return;
      end if;
      Data (Count + 1) := Port_T'Pos (Port);
      Data (Count + 2) := Byte (Length mod 256);
      Data (Count + 3) := Byte (Length / 256);
      Data (Count + Record_Header + 1 .. Count + Record_Header + Length) :=
        Payload;
      Count := Count + Record_Header + Length;
   end Put;

   procedure Put_TIU_Command (Payload : TIU_Output_T)
     with Refined_Global => (Input  => Count,
                             In_Out => (Cmd_Held, Cmd_At),
                             Output => Cmd_Payload)
   is
   begin
      if not Cmd_Held then
         Cmd_Held := True;
         Cmd_At := Count;
      end if;
      Cmd_Payload := Payload;
   end Put_TIU_Command;

   --  Taken_Start of one more record of Buffer, at At_Byte, where the
   --  last one ends; the starts before it kept
   procedure Append_Start (Buffer : Byte_Array; At_Byte : Positive)
     with Ghost,
          Global => (In_Out => (Taken_N, Taken_Starts)),
          Pre  => Taken_N < Max_Taken
                  and then
                  (for all J in 1 .. Taken_N =>
                     Record_Length (Buffer, Taken_Starts (J))
                     = (if J < Taken_N
                        then Taken_Starts (J + 1) - Taken_Starts (J)
                        else At_Byte - Taken_Starts (J))),
          Post => Taken_N = Taken_N'Old + 1
                  and then Taken_Starts (Taken_N) = At_Byte
                  and then (for all J in 1 .. Taken_N'Old =>
                              Taken_Starts (J) = Taken_Starts'Old (J))
                  and then
                  (for all J in 1 .. Taken_N - 1 =>
                     Record_Length (Buffer, Taken_Starts (J))
                     = Taken_Starts (J + 1) - Taken_Starts (J))
   is
   begin
      Taken_N := Taken_N + 1;
      Taken_Starts (Taken_N) := At_Byte;
   end Append_Start;

   procedure Take (Buffer : out Byte_Array; Last : out Natural)
     with Refined_Global => (In_Out => (Data, Count, Cmd_Held, Cmd_At,
                                        Taken_Starts),
                             Output => Taken_N,
                             Input  => Cmd_Payload)
   is
      Taken   : Natural := 0;  -- bytes moved from Data to Buffer
      Written : Natural := 0;  -- bytes written to Buffer
      Cmd_Out : Boolean := False;  -- the command record written
      Cmd_Pos : Positive := Buffer'First with Ghost;  -- where it was written
      Cmd_J   : Positive := 1 with Ghost;  -- which record of Buffer it is
      Length  : Natural;       -- of the record at Data (Taken + 1)
   begin
      Buffer := (others => 0);
      Taken_N := 0;
      loop
         pragma Loop_Invariant (Taken <= Count);
         pragma Loop_Invariant (Written <= Buffer'Length);
         pragma Loop_Invariant
           (Written = Taken + (if Cmd_Out then TIU_Command_Room else 0));
         pragma Loop_Invariant (Count = Count'Loop_Entry);
         pragma Loop_Invariant (if Cmd_Out then Cmd_Held);
         --  the records written are whole, one after the other
         pragma Loop_Invariant (Taken_N * Record_Header <= Written);
         pragma Loop_Invariant
           (if Taken_N = 0 then Written = 0
            else Taken_Starts (1) = Buffer'First);
         pragma Loop_Invariant
           (for all J in 1 .. Taken_N =>
              Taken_Starts (J) >= Buffer'First
              and then Taken_Starts (J) - Buffer'First + 2 < Written);
         pragma Loop_Invariant
           (for all J in 1 .. Taken_N =>
              Record_Length (Buffer, Taken_Starts (J))
              = (if J < Taken_N then Taken_Starts (J + 1) - Taken_Starts (J)
                 else Written - (Taken_Starts (J) - Buffer'First)));
         pragma Loop_Invariant
           (if Cmd_Out then Cmd_J <= Taken_N
                            and then Taken_Starts (Cmd_J) = Cmd_Pos);
         --  the command record written stays in Buffer below Written
         pragma Loop_Invariant
           (if Cmd_Out
            then Cmd_Pos >= Buffer'First
                 and then Written - (Cmd_Pos - Buffer'First)
                          >= TIU_Command_Room
                 and then Buffer (Cmd_Pos) = Port_T'Pos (TIU)
                 and then Buffer (Cmd_Pos + 1) = TIU_Output_Length
                 and then Buffer (Cmd_Pos + 2) = 0
                 and then (for all K in 1 .. TIU_Output_Length =>
                             Buffer (Cmd_Pos + (Record_Header - 1) + K)
                             = Cmd_Payload (K)));
         pragma Loop_Variant (Increases => Written);
         --  one record an iteration: the command record at its place
         --  among the others, else the next record of the queue
         if Cmd_Held and then not Cmd_Out and then Cmd_At <= Taken then
            exit when TIU_Command_Room > Buffer'Length - Written;
            Length := TIU_Command_Room;
            Cmd_Pos := Buffer'First + Written;
            Buffer (Buffer'First + Written) := Port_T'Pos (TIU);
            Buffer (Buffer'First + Written + 1) := TIU_Output_Length;
            Buffer (Buffer'First + Written + 2) := 0;
            Buffer (Buffer'First + Written + Record_Header
                    .. Buffer'First + Written + (TIU_Command_Room - 1)) :=
              Cmd_Payload;
            Cmd_J := Taken_N + 1;
            Cmd_Out := True;
         else
            exit when Count - Taken < Record_Header;
            Length := Record_Header
                      + Natural (Data (Taken + 2))
                      + 256 * Natural (Data (Taken + 3));
            --  a record that does not fit stays queued, and so do those
            --  behind it: the order of the outputs is kept
            exit when Length > Count - Taken
              or else Length > Buffer'Length - Written;
            Buffer (Buffer'First + Written
                    .. Buffer'First + (Written + Length - 1))
              := Data (Taken + 1 .. Taken + Length);
            Taken := Taken + Length;
         end if;
         --  the records before it are below Written, as they were
         pragma Assert
           (for all J in 1 .. Taken_N =>
              Record_Length (Buffer, Taken_Starts (J))
              = (if J < Taken_N then Taken_Starts (J + 1) - Taken_Starts (J)
                 else Written - (Taken_Starts (J) - Buffer'First)));
         pragma Assert
           (Record_Length (Buffer, Buffer'First + Written) = Length);
         --  every record holds at least its header: the count of records
         --  stays within the bytes written (the invariant below, kept
         --  linear and local for the provers)
         pragma Assert (Length >= Record_Header);
         Append_Start (Buffer, Buffer'First + Written);
         Written := Written + Length;
         pragma Assert (Taken_N * Record_Header <= Written);
      end loop;
      Last := Buffer'First - 1 + Written;
      if Taken > 0 then
         Data (1 .. Count - Taken) := Data (Taken + 1 .. Count);
         Count := Count - Taken;
      end if;
      if Cmd_Out then
         Cmd_Held := False;
         Cmd_At := 0;
      elsif Cmd_At > Taken then
         Cmd_At := Cmd_At - Taken;
      else
         Cmd_At := 0;
      end if;
   end Take;

   procedure Put_JRU (NID      : Byte;
                      Clock_Ms : Unsigned_64;
                      Fields   : EVC_JRU_Messages.Fields_T;
                      Data     : Byte_Array;
                      Data_Bits : Natural := Natural'Last)
     with Refined_Global => (In_Out => (Kept, Kept_Count, Lost_Count))
   is
      use EVC_JRU_Messages;
      D_Bits : constant Natural := Natural'Min (Data_Bits, 8 * Data'Length);
      Bits : Natural := D_Bits;
      Pos  : Natural;
   begin
      for I in Fields'Range loop
         pragma Loop_Invariant (Bits <= D_Bits + 64 * (I - 1));
         Bits := Bits + Fields (I).Bits;
      end loop;
      if Kept_Count > JRU_Capacity - Kept_Header - (Bits + 7) / 8 then
         if Lost_Count < Natural'Last then
            Lost_Count := Lost_Count + 1;
         end if;
         return;
      end if;
      Kept (Kept_Count + 1) := NID;
      for I in 0 .. 7 loop
         pragma Loop_Invariant (True);
         Kept (Kept_Count + 2 + I) :=
           Byte (Shift_Right (Clock_Ms, 8 * I) and 16#FF#);
      end loop;
      Kept (Kept_Count + 10) := Byte (Bits mod 256);
      Kept (Kept_Count + 11) := Byte (Bits / 256);
      Pos := 8 * (Kept_Count + Kept_Header);
      for I in Fields'Range loop
         pragma Loop_Invariant (Pos <= 8 * Kept'Length);
         if Fields (I).Bits > 0
           and then Pos <= 8 * Kept'Length - Fields (I).Bits
         then
            Put_Bits (Kept, Pos, Fields (I).Value, Fields (I).Bits);
         end if;
      end loop;
      for K in 0 .. D_Bits - 1 loop
         pragma Loop_Invariant (Pos <= 8 * Kept'Length);
         if Pos < 8 * Kept'Length then
            Put_Bits (Kept, Pos, Get_Bits (Data, K, 1), 1);
         end if;
      end loop;
      Kept_Count := Kept_Count + Kept_Header + (Bits + 7) / 8;
   end Put_JRU;

   --  The message of the kept entry at Kept (At_Byte + 1) in Msg (1 ..
   --  Length), with H and the time of its event
   procedure Build_JRU (At_Byte     : Natural;
                        H           : EVC_JRU_Messages.Header_T;
                        UTC_Known   : Boolean;
                        UTC_Seconds : Unsigned_32;
                        Length      : out Natural)
     with Global => (Input => Kept, Output => Msg),
          Pre  => At_Byte <= JRU_Capacity - Kept_Header,
          Post => Length <= Msg'Length
   is
      use EVC_JRU_Messages;
      Bits  : constant Natural :=
        Natural (Kept (At_Byte + 10)) + 256 * Natural (Kept (At_Byte + 11));
      Clock : Unsigned_64 := 0;
      Head  : Header_T := H;
      Pos   : Natural := 0;
      From  : constant Natural := 8 * (At_Byte + Kept_Header);
      Start : Natural;
      Last  : Natural;
   begin
      for I in reverse 0 .. 7 loop
         pragma Loop_Invariant (True);
         Clock := Clock * 256 + Unsigned_64 (Kept (At_Byte + 2 + I));
      end loop;
      if UTC_Known then
         Set_Time (Head, UTC_Seconds,
                   Natural (Clock mod Unsigned_64 (Natural'Last)));
      end if;
      Msg := (others => 0);
      Put_Header (Msg, Pos, Kept (At_Byte + 1), Head);
      Start := Pos;
      Last := Natural'Min (Bits, 8 * Msg'Length - Start);
      for I in 0 .. Last - 1 loop
         pragma Loop_Invariant (Pos = Start + I);
         Put_Bits (Msg, Pos, Get_Bits (Kept, From + I, 1), 1);
      end loop;
      Length := (Pos + 7) / 8;
      Put_Length (Msg, Length);
   end Build_JRU;

   procedure Flush_JRU (H           : EVC_JRU_Messages.Header_T;
                        UTC_Known   : Boolean;
                        UTC_Seconds : Unsigned_32)
     with Refined_Global => (In_Out => (Data, Count, Dropped_Count,
                                        Kept, Kept_Count, Msg,
                                        Status_N, Status_List))
   is
      Done   : Natural := 0;   -- bytes of Kept written
      Size   : Natural;        -- of the entry at Kept (Done + 1)
      Length : Natural;
   begin
      while Kept_Count - Done >= Kept_Header loop
         pragma Loop_Invariant (Done <= Kept_Count);
         pragma Loop_Invariant (Kept_Count = Kept_Count'Loop_Entry);
         pragma Loop_Variant (Increases => Done);
         Size := Kept_Header
                 + (Natural (Kept (Done + 10))
                    + 256 * Natural (Kept (Done + 11)) + 7) / 8;
         exit when Size > Kept_Count - Done;
         Build_JRU (Done, H, UTC_Known, UTC_Seconds, Length);
         exit when Length > Capacity - Record_Header
           or else Count > Capacity - Record_Header - Length;
         Put (JRU, Msg (1 .. Length));
         Done := Done + Size;
      end loop;
      if Done > 0 then
         Kept (1 .. Kept_Count - Done) := Kept (Done + 1 .. Kept_Count);
         Kept_Count := Kept_Count - Done;
      end if;
   end Flush_JRU;

   procedure Put_JRU_Sent (Mark     : Natural;
                           Clock_Ms : Unsigned_64;
                           RBCs     : RBC_Ids_T;
                           RIUs     : RIU_Sessions_T := (others => False))
     with Refined_Global => (Input  => (Data, Count),
                             In_Out => (Kept, Kept_Count, Lost_Count))
   is
      Pos    : Natural := Mark;   -- the record at Data (Pos + 1)
      Length : Natural;           -- its payload
      F      : EVC_JRU_Messages.Fields_T := EVC_JRU_Messages.No_Fields;
   begin
      while Pos < Count and then Count - Pos > Record_Header loop
         pragma Loop_Invariant (Pos < Count);
         pragma Loop_Variant (Increases => Pos);
         Length := Natural (Data (Pos + 2)) + 256 * Natural (Data (Pos + 3));
         exit when Length > Count - Pos - Record_Header;
         if Data (Pos + 1) = Port_T'Pos (RTM)
           and then Length in 3 .. Max_Embedded + 2
           and then Data (Pos + Record_Header + 1) = RTM_Tag_Message
           and then Data (Pos + Record_Header + 2) in 1 .. RTM_Max_Sessions
         then
            F (1) := (Value => Unsigned_64 (Shift_Right
                        (RBCs (RTM_Session_T
                           (Data (Pos + Record_Header + 2))), 14)
                        and 1023),
                      Bits  => 10);
            F (2) := (Value => Unsigned_64
                        (RBCs (RTM_Session_T
                           (Data (Pos + Record_Header + 2))) and 16383),
                      Bits  => 14);
            Put_JRU ((if RIUs (RTM_Session_T
                            (Data (Pos + Record_Header + 2)))
                      then EVC_JRU_Messages.NID_To_RIU
                      else EVC_JRU_Messages.NID_To_RBC), Clock_Ms, F,
                     Data (Pos + Record_Header + 3
                           .. Pos + Record_Header + Length));
         end if;
         Pos := Pos + Record_Header + Length;
      end loop;
   end Put_JRU_Sent;

end EVC_Outbox;
