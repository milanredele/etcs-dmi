--  ETCS on-board (EVC)
--  The bounded queue of the outputs, implementation.

pragma Unevaluated_Use_Of_Old (Allow);

with EVC_DMI_Port;

package body EVC_Outbox
  with SPARK_Mode => On,
       Refined_State => (Queue => (Data, Count, Dropped_Count,
                                   Kept, Kept_Count, Lost_Count, Msg,
                                   Status_N, Status_List,
                                   Taken_N, Taken_Starts,
                                   Snap, Snap_N, Walk_N, Walk_At, Put_At,
                                   Len_Of, Image, Image_N, Log_N, Log_At,
                                   Log_NIDs, Log_Len, Stop_Len,
                                   Held_N, Held_Upto, Held_Heads,
                                   First_W, First_H),
                        Command => (Cmd_Held, Cmd_Payload, Cmd_At))
is

   --  What the last Keep_JRU_Records walked: the bytes of the queue
   --  (Snap (1 .. Snap_N)), the first byte of each record (Walk_At) and
   --  the place of its bytes in the queue after it (Put_At)
   Snap   : Byte_Array (1 .. Queue_Size) := (others => 0)
     with Ghost;
   Snap_N : Natural range 0 .. Queue_Size := 0
     with Ghost;
   Walk_N : Natural range 0 .. Max_Walk := 0
     with Ghost;
   Walk_At : array (1 .. Max_Walk + 1) of Positive range 1 .. Queue_Size + 1
     := (others => 1)
     with Ghost;
   Put_At  : array (1 .. Max_Walk + 1) of Positive range 1 .. Queue_Size + 1
     := (others => 1)
     with Ghost;
   Len_Of  : array (1 .. Max_Walk) of Natural := (others => 0)
     with Ghost;

   --  The queue as the last Keep_JRU_Records left it (Image (1 ..
   --  Image_N)), the records Flush_JRU wrote since (Log_At, Log_NIDs) and
   --  the length of the message the last Flush_JRU had no room for
   Image   : Byte_Array (1 .. Queue_Size) := (others => 0)
     with Ghost;
   Image_N : Natural range 0 .. Queue_Size := 0
     with Ghost;
   Log_N    : Natural range 0 .. Max_Log := 0
     with Ghost;
   Log_At   : array (1 .. Max_Log + 1) of Positive range 1 .. Queue_Size + 1
     := (others => 1)
     with Ghost;
   Log_NIDs : Byte_Array (1 .. Max_Log) := (others => 0)
     with Ghost;
   Log_Len  : array (1 .. Max_Log) of Natural := (others => 0)
     with Ghost;
   Stop_Len : Natural range 0 .. EVC_JRU_Messages.Max_Length := 0
     with Ghost;

   --  The first byte of each record the last Take wrote (Taken_Start)
   Taken_N      : Natural range 0 .. Max_Taken := 0
     with Ghost;
   Taken_Starts : array (1 .. Max_Taken) of Positive := (others => 1)
     with Ghost;

   Data          : Byte_Array (1 .. Queue_Size) := (others => 0);
   Count         : Natural range 0 .. Queue_Size := 0;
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

   --  The headers held for the messages kept: the group G the entries
   --  of Kept before the byte Held_Upto (G) + 1 and after those of the
   --  group G - 1, with the header of the flush that left them
   Max_Held   : constant := 32;
   Held_N     : Natural range 0 .. Max_Held := 0;
   Held_Upto  : array (1 .. Max_Held) of Natural range 0 .. JRU_Capacity :=
     (others => 0);
   Held_Heads : array (1 .. Max_Held) of EVC_JRU_Messages.Header_T :=
     (others => (others => <>));
   --  Whether the last Flush_JRU wrote a record, the header of its first
   First_W : Boolean := False
     with Ghost;
   First_H : EVC_JRU_Messages.Header_T := (others => <>)
     with Ghost;

   --  The TIU command record held, and the bytes of Data queued before
   --  the first one not taken (its place in the order of the records)
   Cmd_Held    : Boolean := False;
   Cmd_Payload : TIU_Output_T := (others => 0);
   Cmd_At      : Natural range 0 .. Queue_Size := 0;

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
                                        Kept_Count, Lost_Count, Held_N,
                                        Status_N,
                                        Cmd_Held, Cmd_At))
   is
   begin
      Cmd_Held := False;
      Cmd_At := 0;
      Status_N := 0;
      Count := 0;
      Dropped_Count := 0;
      Kept_Count := 0;
      Held_N := 0;
      Lost_Count := 0;
   end Clear;

   function Queue_Byte (I : Positive) return Byte is
     (if I <= Queue_Size then Data (I) else 0)
     with Refined_Global => Data;

   function Queue_Bytes return Byte_Array is (Data (1 .. Count))
     with Refined_Global => (Data, Count);

   function Snapshot_Bytes return Byte_Array is (Snap (1 .. Snap_N))
     with Refined_Global => (Snap, Snap_N);

   function Walk_Count return Natural is (Walk_N)
     with Refined_Global => Walk_N;

   function Walk_Start (J : Positive) return Positive is (Walk_At (J))
     with Refined_Global => (Input => Walk_At, Proof_In => Walk_N);

   function Kept_Start (J : Positive) return Positive is (Put_At (J))
     with Refined_Global => (Input => Put_At, Proof_In => Walk_N);

   function Image_Bytes return Byte_Array is (Image (1 .. Image_N))
     with Refined_Global => (Image, Image_N);

   function Image_Byte (I : Positive) return Byte is
     (if I <= Queue_Size then Image (I) else 0)
     with Refined_Global => Image;

   function Log_Count return Natural is (Log_N)
     with Refined_Global => Log_N;

   function Log_Start (J : Positive) return Positive is (Log_At (J))
     with Refined_Global => (Input => Log_At, Proof_In => Log_N);

   function Log_NID (J : Positive) return Byte is (Log_NIDs (J))
     with Refined_Global => (Input => Log_NIDs, Proof_In => Log_N);

   function Log_Length (J : Positive) return Natural is (Log_Len (J))
     with Refined_Global => (Input => Log_Len, Proof_In => Log_N);

   function Log_List return Byte_Array is (Log_NIDs (1 .. Log_N))
     with Refined_Global => (Log_NIDs, Log_N);

   function Stopped_Length return Natural is (Stop_Len)
     with Refined_Global => Stop_Len;

   --  The Length bytes at Data (From) moved to Data (To), forward; the
   --  bytes before To and from From + Length on as they were
   procedure Copy_Record (From, To : Positive; Length : Natural)
     with Global => (In_Out => Data),
          Pre  => To <= From and then Length <= Queue_Size
                  and then From <= Queue_Size - Length + 1,
          Post => (for all I in 0 .. Length - 1 =>
                     Data (To + I) = Data'Old (From + I))
                  and then (for all K in 1 .. To - 1 =>
                              Data (K) = Data'Old (K))
                  and then (for all K in From + Length .. Queue_Size =>
                              Data (K) = Data'Old (K))
   is
   begin
      Data (To .. To + Length - 1) := Data (From .. From + Length - 1);
   end Copy_Record;

   --  The walk of the records of Snap (1 .. Snap_N) from its first byte:
   --  record J at Walk_At (J), Len_Of (J) bytes, its bytes kept at
   --  Put_At (J) when its port is JRU; the walk stops where the next
   --  record is not whole
   procedure Walk_Snapshot
     with Ghost,
          Global => (Input  => (Snap, Snap_N),
                     Output => (Walk_N, Walk_At, Put_At, Len_Of)),
          Post => Walk_At (1) = 1 and then Put_At (1) = 1
                  and then
                  (for all J in 1 .. Walk_N =>
                     Len_Of (J) = Record_Length (Snapshot_Bytes, Walk_At (J))
                     and then Len_Of (J) >= Record_Header
                     and then Walk_At (J) + Len_Of (J) <= Snap_N + 1)
                  and then
                  (for all J in 1 .. Walk_N =>
                     Walk_At (J + 1) = Walk_At (J) + Len_Of (J))
                  and then
                  (for all J in 1 .. Walk_N =>
                     Put_At (J + 1)
                     = Put_At (J) + (if Snap (Walk_At (J)) = Port_T'Pos (JRU)
                                     then Len_Of (J) else 0))
                  and then
                  (for all J in 1 .. Walk_N + 1 => Put_At (J) <= Walk_At (J))
                  and then
                  (Record_Length (Snapshot_Bytes, Walk_At (Walk_N + 1)) = 0
                   or else
                   Record_Length (Snapshot_Bytes, Walk_At (Walk_N + 1))
                   > Snap_N + 1 - Walk_At (Walk_N + 1))
   is
      R      : Positive := 1;
      P      : Positive := 1;
      Length : Natural;
   begin
      Walk_N := 0;
      Walk_At := (others => 1);
      Put_At := (others => 1);
      Len_Of := (others => 0);
      loop
         pragma Loop_Invariant (P <= R and then R <= Snap_N + 1);
         pragma Loop_Invariant (Walk_N * Record_Header <= R - 1);
         pragma Loop_Invariant
           (Walk_At (1) = 1 and then Put_At (1) = 1
            and then Walk_At (Walk_N + 1) = R
            and then Put_At (Walk_N + 1) = P);
         pragma Loop_Invariant
           (for all J in 1 .. Walk_N =>
              Len_Of (J) = Record_Length (Snapshot_Bytes, Walk_At (J))
              and then Len_Of (J) >= Record_Header
              and then Walk_At (J) + Len_Of (J) <= R);
         pragma Loop_Invariant
           (for all J in 1 .. Walk_N =>
              Walk_At (J + 1) = Walk_At (J) + Len_Of (J));
         pragma Loop_Invariant
           (for all J in 1 .. Walk_N =>
              Put_At (J + 1)
              = Put_At (J) + (if Snap (Walk_At (J)) = Port_T'Pos (JRU)
                              then Len_Of (J) else 0));
         pragma Loop_Invariant
           (for all J in 1 .. Walk_N + 1 => Put_At (J) <= Walk_At (J));
         pragma Loop_Variant (Increases => R);
         Length := Record_Length (Snapshot_Bytes, R);
         exit when Length = 0 or else Length > Snap_N + 1 - R;
         if Snap (R) = Port_T'Pos (JRU) then
            P := P + Length;
         end if;
         R := R + Length;
         Walk_N := Walk_N + 1;
         Len_Of (Walk_N) := Length;
         Walk_At (Walk_N + 1) := R;
         Put_At (Walk_N + 1) := P;
      end loop;
   end Walk_Snapshot;

   procedure Keep_JRU_Records
     with Refined_Global => (In_Out => (Data, Count, Log_At),
                             Output => (Dropped_Count, Status_N,
                                        Cmd_Held, Cmd_At,
                                        Snap, Snap_N, Walk_N, Walk_At,
                                        Put_At, Len_Of, Image, Image_N,
                                        Log_N))
   is
      JRU_Port : constant Byte := Port_T'Pos (JRU);
      R      : Positive := 1;  -- the record read starts at Data (R)
      W      : Natural := 0;   -- the bytes of the records kept
      Length : Natural;        -- of the record at Data (R), its header too
      K      : Natural := 0    -- the records walked
        with Ghost;
   begin
      Snap := Data;
      Snap_N := Count;
      Walk_Snapshot;
      loop
         pragma Loop_Invariant (Count = Count'Loop_Entry);
         pragma Loop_Invariant
           (K <= Walk_N and then R = Walk_At (K + 1)
            and then W + 1 = Put_At (K + 1) and then R <= Count + 1);
         pragma Loop_Invariant
           (for all I in R .. Count => Data (I) = Snap (I));
         pragma Loop_Invariant
           (for all J in 1 .. K =>
              (if Snap (Walk_At (J)) = JRU_Port
               then Put_At (J) + Len_Of (J) <= W + 1
                    and then
                    (for all I in 0 .. Len_Of (J) - 1 =>
                       Data (Put_At (J) + I) = Snap (Walk_At (J) + I))));
         pragma Loop_Variant (Increases => R);
         exit when Count - (R - 1) < Record_Header;
         Length := Record_Header + Natural (Data (R + 1))
                   + 256 * Natural (Data (R + 2));
         exit when Length > Count - (R - 1);
         pragma Assert (Length = Record_Length (Snapshot_Bytes, R));
         pragma Assert (K < Walk_N and then Length = Len_Of (K + 1));
         if Data (R) = JRU_Port then
            Copy_Record (R, W + 1, Length);
            W := W + Length;
         end if;
         R := R + Length;
         K := K + 1;
      end loop;
      pragma Assert (K = Walk_N);
      pragma Assert
        (for all J in 1 .. Walk_N =>
           Is_JRU (Snapshot_Bytes, Walk_At (J))
           = (Snap (Walk_At (J)) = JRU_Port));
      pragma Assert (Walked (Snapshot_Bytes));
      Count := W;
      Image := Data;
      Image_N := Count;
      Log_N := 0;
      Log_At (1) := Count + 1;
      pragma Assert (Image_Bytes'Length = Kept_Start (Walk_Count + 1) - 1);
      pragma Assert
        (for all J in 1 .. Walk_N =>
           (if Is_JRU (Snapshot_Bytes, Walk_At (J))
            then (for all I in 0 .. Len_Of (J) - 1 =>
                    Image_Byte (Put_At (J) + I)
                    = Snapshot_Bytes (Walk_At (J) + I))));
      pragma Assert (JRU_Records_Of (Snapshot_Bytes));
      Dropped_Count := 0;
      Status_N := 0;
      Cmd_Held := False;
      Cmd_At := 0;
   end Keep_JRU_Records;

   function JRU_Kept return Natural is (Kept_Count)
     with Refined_Global => Kept_Count;

   function Held_Covers return Boolean is
     (Kept_Count = 0
      or else (Held_N > 0 and then Held_Upto (Held_N) >= Kept_Count))
     with Refined_Global => (Kept_Count, Held_N, Held_Upto);

   function First_Held return Boolean is
     (Held_N > 0 and then Held_Upto (1) > 0)
     with Refined_Global => (Held_N, Held_Upto);

   function First_Held_Head return EVC_JRU_Messages.Header_T is
     (Held_Heads (1))
     with Refined_Global => Held_Heads;

   function First_Written return Boolean is (First_W)
     with Refined_Global => First_W;

   function First_Head return EVC_JRU_Messages.Header_T is (First_H)
     with Refined_Global => First_H;

   function Headers_Held (Was_Held : Boolean;
                          Was_Head : EVC_JRU_Messages.Header_T)
                          return Boolean
     with Refined_Global => (Kept_Count, Held_N, Held_Upto, First_W, First_H)
   is
   begin
      return Held_Covers
        and then (if First_Written and then Was_Held
                  then EVC_JRU_Messages."=" (First_Head, Was_Head));
   end Headers_Held;

   function JRU_Lost return Natural is (Lost_Count)
     with Refined_Global => Lost_Count;

   procedure Put (Port : Port_T; Payload : Byte_Array)
     with Refined_Global => (In_Out => (Data, Count, Dropped_Count,
                                        Status_N, Status_List)),
          Refined_Post =>
            (if Payload'Length <= Capacity - Record_Header
               and then Count'Old <= Capacity - Record_Header - Payload'Length
             then Count = Count'Old + Record_Header + Payload'Length
                  and then Data (Count'Old + 1) = Port_T'Pos (Port)
                  and then Data (Count'Old + 2) = Byte (Payload'Length mod 256)
                  and then Data (Count'Old + 3) = Byte (Payload'Length / 256)
                  and then (for all I in 1 .. Count'Old =>
                              Data (I) = Data'Old (I))
             else Count = Count'Old and then Data = Data'Old)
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

   --  A record of the port JRU in the queue up to Queue_Size, the room
   --  kept for a failure's own records beyond Capacity included
   procedure Put_Room (Payload : Byte_Array)
     with Global => (In_Out => (Data, Count)),
          Pre  => Payload'Length <= Queue_Size
                  and then Count
                           <= Queue_Size - Record_Header - Payload'Length,
          Post => Count = Count'Old + Record_Header + Payload'Length
                  and then Data (Count'Old + 1) = Port_T'Pos (JRU)
                  and then Data (Count'Old + 2) = Byte (Payload'Length mod 256)
                  and then Data (Count'Old + 3) = Byte (Payload'Length / 256)
                  and then (for all I in 1 .. Count'Old =>
                              Data (I) = Data'Old (I))
   is
      Length : constant Natural := Payload'Length;
   begin
      Data (Count + 1) := Port_T'Pos (JRU);
      Data (Count + 2) := Byte (Length mod 256);
      Data (Count + 3) := Byte (Length / 256);
      Data (Count + Record_Header + 1 .. Count + Record_Header + Length) :=
        Payload;
      Count := Count + Record_Header + Length;
   end Put_Room;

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
                  and then Taken_Starts (1)
                           = (if Taken_N'Old = 0 then At_Byte
                              else Taken_Starts'Old (1))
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
     with Refined_Global => (In_Out => (Kept, Kept_Count, Lost_Count)),
          Refined_Post   => Kept_Count >= Kept_Count'Old
                            and then (if Kept_Count'Old = 0
                                      then Kept_Count >= Kept_Header
                                           and then Kept (1) = NID
                                           and then
                                           Natural (Kept (10))
                                           + 256 * Natural (Kept (11))
                                           <= 8 * Data'Length
                                              + 64 * EVC_JRU_Messages
                                                       .Max_Fields)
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
      pragma Assert (Bits <= D_Bits + 64 * Max_Fields);
      if Kept_Count > JRU_Capacity - Kept_Header - (Bits + 7) / 8 then
         if Lost_Count < Natural'Last then
            Lost_Count := Lost_Count + 1;
         end if;
         return;
      end if;
      for I in 0 .. 7 loop
         pragma Loop_Invariant (True);
         Kept (Kept_Count + 2 + I) :=
           Byte (Shift_Right (Clock_Ms, 8 * I) and 16#FF#);
      end loop;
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
      --  the length and the NID last: the bits above are written after
      --  the entry's head
      Kept (Kept_Count + 10) := Byte (Bits mod 256);
      Kept (Kept_Count + 11) := Byte (Bits / 256);
      Kept (Kept_Count + 1) := NID;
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
                  and then 8 * Length
                           <= EVC_JRU_Messages.Max_Header_Bits
                              + Natural (Kept (At_Byte + 10))
                              + 256 * Natural (Kept (At_Byte + 11)) + 7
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
      pragma Assert (Pos = Start + Last
                     and then Start <= EVC_JRU_Messages.Max_Header_Bits
                     and then Last <= Bits);
      Length := (Pos + 7) / 8;
      Put_Length (Msg, Length);
   end Build_JRU;

   --  The record of the message NID just put ends the records written
   --  since the last Keep_JRU_Records (while the log has room)
   procedure Log_Record (NID : Byte; Length : Natural)
     with Ghost,
          Global => (Input => Count,
                     In_Out => (Log_N, Log_At, Log_NIDs, Log_Len)),
          Post => (if Log_N'Old < Max_Log
                   then Log_N = Log_N'Old + 1
                        and then Log_NIDs (Log_N) = NID
                        and then Log_Len (Log_N) = Length
                        and then (for all J in 1 .. Log_N - 1 =>
                                    Log_Len (J) = Log_Len'Old (J))
                        and then Log_At (Log_N + 1) = Count + 1
                        and then (for all J in 1 .. Log_N =>
                                    Log_At (J) = Log_At'Old (J))
                        and then (for all J in 1 .. Log_N - 1 =>
                                    Log_NIDs (J) = Log_NIDs'Old (J))
                   else Log_N = Log_N'Old and then Log_At = Log_At'Old
                        and then Log_NIDs = Log_NIDs'Old
                        and then Log_Len = Log_Len'Old)
   is
   begin
      if Log_N < Max_Log then
         Log_N := Log_N + 1;
         Log_NIDs (Log_N) := NID;
         Log_Len (Log_N) := Length;
         Log_At (Log_N + 1) := Count + 1;
      end if;
   end Log_Record;

   --  The messages kept after the last group held are held with the
   --  header H, as a group of their own while one is free; with every
   --  group in use they are lost, counted
   procedure Hold (H : EVC_JRU_Messages.Header_T)
     with Global => (In_Out => (Held_N, Held_Upto, Held_Heads,
                                Kept_Count, Lost_Count)),
          Post => Kept_Count <= Kept_Count'Old
                  and then (if Held_N'Old < Max_Held
                            then Kept_Count = Kept_Count'Old)
                  and then (Kept_Count = 0
                            or else (Held_N > 0
                                     and then Held_Upto (Held_N)
                                              >= Kept_Count))
   is
      Last : constant Natural :=
        (if Held_N = 0 then 0 else Held_Upto (Held_N));
   begin
      if Kept_Count <= Last then
         return;
      elsif Held_N < Max_Held then
         Held_N := Held_N + 1;
         Held_Upto (Held_N) := Kept_Count;
         Held_Heads (Held_N) := H;
      else
         if Lost_Count < Natural'Last then
            Lost_Count := Lost_Count + 1;
         end if;
         Kept_Count := Last;
      end if;
   end Hold;

   --  A record written by Flush_JRU with the header Head: the first one
   --  of the flush notes it
   procedure Note_First (Head : EVC_JRU_Messages.Header_T)
     with Ghost,
          Global => (In_Out => (First_W, First_H)),
          Post => First_W
                  and then (if First_W'Old
                            then EVC_JRU_Messages."=" (First_H, First_H'Old)
                            else EVC_JRU_Messages."=" (First_H, Head))
   is
   begin
      if not First_W then
         First_H := Head;
         First_W := True;
      end if;
   end Note_First;

   --  The first Done bytes of Kept written: the groups held after them
   --  stay, their ends moved by Done
   procedure Drop_Held (Done : Natural)
     with Global => (In_Out => (Held_N, Held_Upto, Held_Heads))
   is
      K : Natural := 0;
   begin
      for G in 1 .. Held_N loop
         pragma Loop_Invariant (K < G);
         if Held_Upto (G) > Done then
            K := K + 1;
            Held_Upto (K) := Held_Upto (G) - Done;
            Held_Heads (K) := Held_Heads (G);
         end if;
      end loop;
      Held_N := K;
   end Drop_Held;

   procedure Flush_JRU (H           : EVC_JRU_Messages.Header_T;
                        UTC_Known   : Boolean;
                        UTC_Seconds : Unsigned_32)
     with Refined_Global => (In_Out   => (Data, Count, Dropped_Count,
                                          Kept, Kept_Count, Lost_Count, Msg,
                                          Status_N, Status_List,
                                          Log_N, Log_At, Log_NIDs, Log_Len,
                                          Held_N, Held_Upto, Held_Heads,
                                          First_H),
                             Output   => (Stop_Len, First_W),
                             Proof_In => (Image, Image_N, Snap, Snap_N,
                                          Walk_N, Walk_At, Put_At))
   is
      Done   : Natural := 0;   -- bytes of Kept written
      Size   : Natural;        -- of the entry at Kept (Done + 1)
      Length : Natural;
      Full   : Boolean := False;
      G      : Positive := 1;  -- the group held of that entry, if any
      Head   : EVC_JRU_Messages.Header_T;
      Before   : Natural
        with Ghost;
      --  the first group held at the start, and its header
      Held0  : constant Boolean := First_Held
        with Ghost;
      Head0  : constant EVC_JRU_Messages.Header_T := First_Held_Head
        with Ghost;
   begin
      Stop_Len := 0;
      First_W := False;
      while Kept_Count - Done >= Kept_Header loop
         pragma Loop_Invariant (Done <= Kept_Count);
         pragma Loop_Invariant (if not First_W then Done = 0);
         pragma Loop_Invariant (Kept_Count = Kept_Count'Loop_Entry);
         pragma Loop_Invariant
           (Count >= Count'Loop_Entry
            and then (for all I in 1 .. Count'Loop_Entry =>
                        Data (I) = Data'Loop_Entry (I)));
         pragma Loop_Invariant (Log_N >= Log_N'Loop_Entry);
         pragma Loop_Invariant
           (if Log_N'Loop_Entry * Record_Header <= Count'Loop_Entry
            then Log_N * Record_Header <= Count);
         pragma Loop_Invariant (not Full);
         pragma Loop_Invariant (G in 1 .. Held_N + 1);
         pragma Loop_Invariant (if not First_W then G = 1);
         pragma Loop_Invariant
           (if First_W and then Held_N > 0 and then Held_Upto (1) > 0
            then EVC_JRU_Messages."=" (First_H, Held_Heads (1)));
         pragma Loop_Variant (Increases => Done);
         Size := Kept_Header
                 + (Natural (Kept (Done + 10))
                    + 256 * Natural (Kept (Done + 11)) + 7) / 8;
         exit when Size > Kept_Count - Done;
         --  the header held with the entry, else the one of this cycle
         if G <= Held_N and then Done >= Held_Upto (G) then
            G := G + 1;
         end if;
         Head := (if G <= Held_N then Held_Heads (G) else H);
         Build_JRU (Done, Head, UTC_Known, UTC_Seconds, Length);
         if Length > Capacity - Record_Header
           or else Count > Capacity - Record_Header - Length
         then
            Stop_Len := Length;
            Full := True;
            exit;
         end if;
         Before := Count;
         pragma Assert
           (Msg (1 .. Length)'Length = Length
            and then Length <= Capacity - Record_Header
            and then Before <= Capacity - Record_Header - Length);
         Put (JRU, Msg (1 .. Length));
         pragma Assert (Count = Before + Record_Header + Length);
         pragma Assert
           (Natural (Data (Before + 2))
            + 256 * Natural (Data (Before + 3)) = Length);
         Log_Record (Kept (Done + 1), Record_Header + Length);
         Note_First (Head);
         Done := Done + Size;
      end loop;
      --  an entry not whole (Put_JRU leaves none) cannot be written
      if not Full and then Done < Kept_Count then
         if Lost_Count < Natural'Last then
            Lost_Count := Lost_Count + 1;
         end if;
         Done := Kept_Count;
      end if;
      pragma Assert
        (if First_W and then Held0
         then EVC_JRU_Messages."=" (First_H, Head0));
      if Done > 0 then
         Kept (1 .. Kept_Count - Done) := Kept (Done + 1 .. Kept_Count);
         Kept_Count := Kept_Count - Done;
         Drop_Held (Done);
      end if;
      Hold (H);
      pragma Assert (Held_Covers);
      pragma Assert
        (if First_W and then Held0
         then EVC_JRU_Messages."=" (First_H, Head0));
   end Flush_JRU;

   function Grown_From (B : Byte_Array) return Boolean is
   begin
      return Used >= B'Length
        and then (for all I in 1 .. B'Length => Queue_Byte (I) = B (I));
   end Grown_From;

   function Kept_As (Snap, Image : Byte_Array;
                     Image_In, Records, Within : Boolean) return Boolean is
   begin
      return Snapshot_Bytes = Snap
        and then Image_Bytes = Image
        and then JRU_Records_Kept = Records
        and then (if Image_In then Image_In_Queue)
        and then (if Within then Log_Within);
   end Kept_As;

   function Log_After (Before  : Byte_Array;
                       Written : Boolean;
                       NID     : Byte) return Boolean is
   begin
      return Log_Count >= Before'Length
        and then Log_Count - Before'Length = Boolean'Pos (Written)
        and then (for all J in 1 .. Before'Length => Log_NID (J) = Before (J))
        and then (if Written then Log_NID (Log_Count) = NID);
   end Log_After;

   procedure Flush_Message (NID         : Byte;
                            Clock_Ms    : Unsigned_64;
                            Fields      : EVC_JRU_Messages.Fields_T;
                            H           : EVC_JRU_Messages.Header_T;
                            UTC_Known   : Boolean;
                            UTC_Seconds : Unsigned_32)
     with Refined_Global => (In_Out   => (Data, Count, Dropped_Count,
                                          Kept, Kept_Count, Lost_Count, Msg,
                                          Status_N, Status_List,
                                          Log_N, Log_At, Log_NIDs, Log_Len,
                                          Stop_Len, Held_N, Held_Upto,
                                          Held_Heads),
                             Proof_In => (Image, Image_N, Snap, Snap_N,
                                          Walk_N, Walk_At, Put_At))
   is
      No_Data : constant Byte_Array (1 .. 0) := (others => 0);
      Waiting : constant Boolean := Kept_Count /= 0;
      Length  : Natural;
      Before  : Natural
        with Ghost;
   begin
      Put_JRU (NID, Clock_Ms, Fields, No_Data);
      --  a message that waits keeps the header H of its event
      if Waiting then
         if Held_N < Max_Held then
            Hold (H);
         end if;
         return;
      end if;
      --  the message alone in the kept buffer, its entry at Kept (1)
      Held_N := 0;
      Build_JRU (0, H, UTC_Known, UTC_Seconds, Length);
      if Length > Capacity - Record_Header
        or else Count > Capacity - Record_Header - Length
      then
         Stop_Len := Length;
         Hold (H);
         return;
      end if;
      Before := Count;
      Put (JRU, Msg (1 .. Length));
      pragma Assert (Count = Before + Record_Header + Length);
      Log_Record (Kept (1), Record_Header + Length);
      Kept_Count := 0;
   end Flush_Message;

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

   procedure Drop_Kept
     with Refined_Global => (In_Out   => (Kept_Count, Lost_Count),
                             Output   => Held_N,
                             Input    => Kept,
                             Proof_In => (Data, Count, Image, Image_N, Snap,
                                          Snap_N, Walk_N, Walk_At, Put_At,
                                          Log_N))
   is
      Done : Natural := 0;   -- bytes of Kept counted
      Size : Positive;       -- of the entry at Kept (Done + 1)
   begin
      while Done < Kept_Count loop
         pragma Loop_Invariant (Lost_Count >= Lost_Count'Loop_Entry);
         pragma Loop_Invariant
           (if Done > 0 and then Lost_Count'Loop_Entry < Natural'Last
            then Lost_Count > Lost_Count'Loop_Entry);
         pragma Loop_Variant (Increases => Done);
         Size := (if Kept_Count - Done >= Kept_Header
                  then Kept_Header
                       + (Natural (Kept (Done + 10))
                          + 256 * Natural (Kept (Done + 11)) + 7) / 8
                  else Kept_Count - Done);
         if Lost_Count < Natural'Last then
            Lost_Count := Lost_Count + 1;
         end if;
         Done := Done + Natural'Min (Size, Kept_Count - Done);
      end loop;
      Kept_Count := 0;
      Held_N := 0;
   end Drop_Kept;

   --  After the room's write from the queue whose bytes were B, the log
   --  whose NIDs were L and the ghosts of Kept_As as they were: B the
   --  first bytes, the records kept as they were, one record more in the
   --  log, NID's, where the log was within its records
   function Room_Written (B, L, Snap, Image : Byte_Array;
                          Image_In, Records, Within : Boolean;
                          NID : Byte) return Boolean
     with Ghost,
          Pre  => B'First = 1 and then L'First = 1,
          Post => Room_Written'Result
                  = (Grown_From (B)
                     and then Kept_As (Snap, Image, Image_In, Records, Within)
                     and then (if Within then Log_After (L, True, NID)));
   function Room_Written (B, L, Snap, Image : Byte_Array;
                          Image_In, Records, Within : Boolean;
                          NID : Byte) return Boolean is
   begin
      return Grown_From (B)
        and then Kept_As (Snap, Image, Image_In, Records, Within)
        and then (if Within then Log_After (L, True, NID));
   end Room_Written;

   --  The message built in Msg (1 .. Length), of the entry at Kept (1),
   --  written as a record in the queue up to Queue_Size and logged
   procedure Write_Room (Length : Natural)
     with Pre  => Length <= Msg'Length
                  and then Count <= Queue_Size - Record_Header - Length,
          Post => Count = Count'Old + Record_Header + Length
                  and then Room_Written (Queue_Bytes'Old, Log_List'Old,
                                         Snapshot_Bytes'Old, Image_Bytes'Old,
                                         Image_In_Queue'Old,
                                         JRU_Records_Kept'Old,
                                         Log_Within'Old, Kept (1))
   is
   begin
      Put_Room (Msg (1 .. Length));
      Log_Record (Kept (1), Record_Header + Length);
   end Write_Room;

   procedure Flush_Failure_Message (NID         : Byte;
                                    Clock_Ms    : Unsigned_64;
                                    Fields      : EVC_JRU_Messages.Fields_T;
                                    H           : EVC_JRU_Messages.Header_T;
                                    UTC_Known   : Boolean;
                                    UTC_Seconds : Unsigned_32)
     with Refined_Global => (In_Out   => (Data, Count, Kept, Kept_Count,
                                          Lost_Count, Msg, Log_N, Log_At,
                                          Log_NIDs, Log_Len),
                             Input    => (Image, Image_N, Snap, Snap_N,
                                          Walk_N, Walk_At, Put_At))
   is
      No_Data : constant Byte_Array (1 .. 0) := (others => 0);
      Length  : Natural;
      --  the queue's ghosts at the start, for the postcondition's terms
      --  one by one
      Q0 : constant Byte_Array := Queue_Bytes with Ghost;
      L0 : constant Byte_Array := Log_List with Ghost;
      S0 : constant Byte_Array := Snapshot_Bytes with Ghost;
      M0 : constant Byte_Array := Image_Bytes with Ghost;
      R0 : constant Boolean := JRU_Records_Kept with Ghost;
      I0 : constant Boolean := Image_In_Queue with Ghost;
      W0 : constant Boolean := Log_Within with Ghost;
      U0 : constant Natural := Used with Ghost;
   begin
      --  the message alone in the kept buffer, its entry at Kept (1)
      Put_JRU (NID, Clock_Ms, Fields, No_Data);
      --  kept whole: the kept buffer was empty (Pre)
      if Kept_Count >= Kept_Header then
         Build_JRU (0, H, UTC_Known, UTC_Seconds, Length);
         pragma Assert (8 * Length <= 8 * (Failure_Record - Record_Header));
         pragma Assert (Length <= Failure_Record - Record_Header);
         if Count <= Queue_Size - Record_Header - Length then
            Write_Room (Length);
         elsif Lost_Count < Natural'Last then
            Lost_Count := Lost_Count + 1;
         end if;
      end if;
      Kept_Count := 0;
      pragma Assert (Snapshot_Bytes = S0);
      pragma Assert (Image_Bytes = M0);
      pragma Assert (JRU_Records_Kept = R0);
      pragma Assert (if I0 then Image_In_Queue);
      pragma Assert (if W0 then Log_Within);
      pragma Assert (Grown_From (Q0));
      pragma Assert (Used <= U0 + Failure_Record);
      pragma Assert
        (if U0 <= Queue_Size - Failure_Record and then W0
         then Log_After (L0, True, NID));
   end Flush_Failure_Message;

end EVC_Outbox;
