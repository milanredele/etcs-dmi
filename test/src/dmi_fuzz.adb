--  ETCS DMI
--  Robustness fuzzer: feeds the DMI core with pseudo random protocol
--  messages, pointer events and ticks and renders after every step.
--  Nothing the EVC or the touch screen can send may raise: the embedded
--  and WebAssembly runtimes cannot propagate exceptions, so every raise
--  there stops the display (PLAN.md §7 P0).
--
--  Three kinds of messages are generated: fields inside their documented
--  domains, the documented length with random bytes, and random length
--  with random bytes. Every exception is caught here (native runtime),
--  reported once per distinct site with the message that triggered it,
--  and the DMI is re-initialised.
--
--  A last phase feeds the link's receiving end (DMI_Link_End) with link
--  frames of such messages, bit flips, cut frames, repeated and dropped
--  frames, random bytes, in random pieces of a stream or as datagrams.
--
--  Usage:  obj/dmi_fuzz [steps [seed]]      default 60000 steps, seed 1
--  Exit status 1 when anything raised.

pragma Ada_2012;
with Ada.Command_Line;
with Ada.Exceptions;
with Ada.Streams;  use Ada.Streams;
with Ada.Text_IO;  use Ada.Text_IO;
with DMI_Core;
with DMI_Link_End;
with DMI_Link_Frame;
with DMI_Protocol; use DMI_Protocol;
with DMI_Texts;
with Interfaces;   use Interfaces;

procedure DMI_Fuzz is

   ---------------------------------------------------------------------
   -- Pseudo random numbers (xorshift32): reproducible from the seed
   ---------------------------------------------------------------------

   State : Unsigned_32 := 1;

   function Next return Unsigned_32 is
   begin
      State := State xor Shift_Left (State, 13);
      State := State xor Shift_Right (State, 17);
      State := State xor Shift_Left (State, 5);
      return State;
   end Next;

   -- uniform in Low .. High
   function Pick (Low, High : Natural) return Natural is
     (Low + Natural (Next mod Unsigned_32 (High - Low + 1)));

   function Chance (Percent : Natural) return Boolean is
     (Pick (1, 100) <= Percent);

   ---------------------------------------------------------------------
   -- Message under construction
   ---------------------------------------------------------------------

   Buffer : Stream_Element_Array (1 .. 512);
   Last   : Stream_Element_Offset := 0;

   procedure U8 (V : Natural) is
      Offset : Stream_Element_Offset := Last + 1;
   begin
      Put_U8 (Buffer, Offset, Unsigned_8 (V mod 256));
      Last := Offset - 1;
   end U8;

   procedure U16 (V : Natural) is
      Offset : Stream_Element_Offset := Last + 1;
   begin
      Put_U16 (Buffer, Offset, Unsigned_16 (V mod 65536));
      Last := Offset - 1;
   end U16;

   procedure U32 (V : Unsigned_32) is
      Offset : Stream_Element_Offset := Last + 1;
   begin
      Put_U32 (Buffer, Offset, V);
      Last := Offset - 1;
   end U32;

   procedure Random_Bytes (Count : Natural) is
   begin
      for I in 1 .. Count loop
         U8 (Pick (0, 255));
      end loop;
   end Random_Bytes;

   -- a value that is usually in the domain and sometimes at its edges
   function Speed return Natural is
     (case Pick (1, 10) is
         when 1      => 0,
         when 2      => 400,
         when others => Pick (0, 400));

   function Optional (Low, High, None : Natural) return Natural is
     (if Chance (40) then None else Pick (Low, High));

   ---------------------------------------------------------------------
   -- In-domain generators, one per message (see dmi_protocol.ads)
   ---------------------------------------------------------------------

   EVC_Types : constant array (1 .. 16) of Msg_Type_T :=
     (MSG_SPEED_STATE, MSG_MODE_LEVEL, MSG_TEXT, MSG_TEXT_REMOVE,
      MSG_TRACK_COND, MSG_PLANNING, MSG_STATUS, MSG_ONBOARD, MSG_ATO,
      MSG_SYSTEM_STATUS, MSG_RADIO_NETWORKS, MSG_SYSTEM_VERSION,
      MSG_VBC_LIST, MSG_RBC_CONTACT, MSG_TRAIN_TYPES, MSG_STORED_VALUES);

   procedure Build_In_Domain (The_Type : Msg_Type_T) is
   begin
      Last := 0;
      if The_Type = MSG_SPEED_STATE then
         for I in 1 .. 6 loop
            U16 (Speed);
         end loop;
         U32 (Unsigned_32 (Pick (0, 90_000)));
         U8 (Pick (0, 2));
         U8 (Pick (0, 3));
         U8 (Pick (0, 7));
         U8 (Pick (0, 4));   -- status
         U8 (Pick (0, 255)); -- mrdt
      elsif The_Type = MSG_MODE_LEVEL then
         U8 (Pick (0, 17));
         U8 (Pick (0, 5));
         U8 (Optional (5, 12, 16#FF#));
         U8 (Optional (2, 5, 16#FF#));
         U8 (Pick (0, 1));
         U8 (Pick (0, 1));
         U8 (Pick (0, 1));
         U16 (Optional (0, 400, 16#FFFF#));
         --  the National System's name (8.2.3.2.9): mostly none (the 9
         --  byte form), else a name of any byte up to two beyond the
         --  limit, now and then a length that does not match
         if Chance (50) then
            declare
               Length : constant Natural := Pick (0, Mode_Level_Name_Max + 2);
            begin
               U8 (Length);
               for I in 1 .. Length loop
                  U8 (Pick (0, 255));
               end loop;
               if Chance (5) and then Last > 0 then
                  Last := Last - 1;
               elsif Chance (5) then
                  U8 (Pick (0, 255));
               end if;
            end;
         end if;
      elsif The_Type = MSG_TEXT then
         declare
            -- up to the greatest length, any byte, words of any width
            Length : constant Natural := Pick (0, 255);
         begin
            U16 (Pick (0, 20));
            U8 (Pick (0, 15));
            U8 (Pick (0, 23));
            U8 (Pick (0, 59));
            U8 (Length);
            for I in 1 .. Length loop
               U8 (if Pick (0, 5) = 0 then Character'Pos (' ')
                   else Pick (0, 255));
            end loop;
         end;
      elsif The_Type = MSG_TEXT_REMOVE then
         U16 (Pick (0, 20));
      elsif The_Type = MSG_TRACK_COND then
         declare
            Count : constant Natural := Pick (0, 8);
         begin
            U8 (Count);
            for I in 1 .. Count loop
               U8 (Pick (0, 255));
               U8 (Pick (1, 38));
            end loop;
         end;
      elsif The_Type = MSG_PLANNING then
         declare
            Count : Natural;
            Dist  : Natural;
         begin
            U16 (Pick (0, 65_534));
            U16 (Optional (0, 40_000, 16#FFFF#));
            U16 (Optional (0, 40_000, 16#FFFF#));
            U16 (Speed);
            Count := Pick (0, 12);
            U8 (Count);
            Dist := 0;
            for I in 1 .. Count loop
               U16 (Dist);
               U8 (Pick (0, 255));
               Dist := Natural'Min (Dist + Pick (1, 6_000), 65_000);
            end loop;
            Count := Pick (0, 14);
            U8 (Count);
            Dist := 0;
            for I in 1 .. Count loop
               Dist := Natural'Min (Dist + Pick (1, 6_000), 65_000);
               U16 (Dist);
               U16 (if Chance (10) then 16#8000# else Speed);
            end loop;
            Count := Pick (0, 16);
            U8 (Count);
            for I in 1 .. Count loop
               U8 (Pick (1, 37));
               U16 (Pick (0, 40_000));
            end loop;
         end;
      elsif The_Type = MSG_STATUS then
         U8 (Pick (0, 3));
         U8 (Pick (0, 2));
         U8 (Pick (0, 1));
         U8 (Pick (0, 1));
         U8 (Pick (0, 1));
         U8 (Pick (0, 2));
         U16 (Optional (0, 400, 16#FFFF#));
         U16 (Optional (0, 400, 16#FFFF#));   -- tti, tenths
         U8 (Pick (0, 30));                   -- t_disp_tti, 0 keeps
         U8 (Pick (0, 2));
         U32 (Unsigned_32 (Pick (0, 90_000)));
         U32 (if Chance (30) then 16#FFFF_FFFF#
              else Unsigned_32 (Pick (0, 9_999_999)));
         U8 (Pick (0, 23));
         U8 (Pick (0, 59));
         U8 (Pick (0, 59));
      elsif The_Type = MSG_ONBOARD then
         U8 (Pick (0, 255));   -- data status bits
         U8 (Pick (0, 4));     -- session, one code beyond the documented
         U8 (Pick (0, 255));   -- what the RBC answered
         U8 (Pick (0, 255));   -- the vehicle
         U8 (Pick (0, 255));   -- national values
         U8 (Pick (0, 3));     -- start of mission, one code beyond
         U8 (Pick (0, 6));     -- waiting, one code beyond
         U8 (Pick (0, 1));     -- start pending
         U8 (Pick (0, 255));   -- radio data, every bit field value
         U8 (Pick (0, 3));     -- radio_wait, one code beyond
         U8 (Pick (0, 2));     -- answer, one code beyond
      elsif The_Type = MSG_ATO then
         declare
            -- mostly a name that fits, sometimes one byte too long
            Length : constant Natural :=
              (if Chance (5) then ATO_Max_Name + 1
               else Pick (0, ATO_Max_Name));
            Count  : constant Natural := Pick (0, 12);
         begin
            U8 (Pick (0, 3));     -- selector, one code beyond
            U8 (Pick (0, 6));     -- status, one code beyond
            U8 (Pick (0, 1));     -- warning
            U8 (Pick (0, 2));     -- location, one code beyond
            U8 (Pick (0, 4));     -- accuracy, one code beyond
            U16 (if Chance (10) then Pick (5_999, 6_001)
                 else Optional (0, 5_999, 16#FFFF#));
            U8 (Pick (0, 1));     -- train hold
            U8 (Pick (0, 8));     -- doors, one code beyond
            U8 (Pick (0, 4));     -- skip, one code beyond
            U16 (if Chance (10) then Pick (399, 401)
                 else Optional (0, 400, 16#FFFF#));
            U8 (Pick (0, 1));     -- coasting
            U8 (Optional (0, 24, 16#FF#));
            U8 (Pick (0, 60));
            U8 (Pick (0, 60));
            U8 (Length);
            for I in 1 .. Length loop
               U8 (Pick (0, 255));
            end loop;
            U8 (Count);
            for I in 1 .. Count loop
               U16 (Pick (0, 40_000));
            end loop;
         end;
      elsif The_Type = MSG_SYSTEM_STATUS then
         -- the catalogue, one number on each side of it, and now and
         -- then any byte; the three events and one beyond
         U8 (if Chance (90) then Pick (0, 39) else Pick (0, 255));
         U8 (if Chance (90) then Pick (0, 3) else Pick (0, 255));
      elsif The_Type = MSG_RADIO_NETWORKS then
         declare
            --  up to two networks beyond the limit, names of every
            --  length up to two beyond the limit (0 is not allowed)
            Count : constant Natural := Pick (0, Radio_Networks_Max + 2);
         begin
            U8 (Count);
            for I in 1 .. Count loop
               declare
                  Length : constant Natural :=
                    (if Chance (5) then Pick (0, Radio_Network_Name_Max + 2)
                     else Pick (1, Radio_Network_Name_Max));
               begin
                  U8 (Length);
                  for C in 1 .. Length loop
                     U8 (Pick (0, 255));
                  end loop;
               end;
            end loop;
            --  now and then one byte too few or too many
            if Chance (5) and then Last > 0 then
               Last := Last - 1;
            elsif Chance (5) then
               U8 (Pick (0, 255));
            end if;
         end;
      elsif The_Type = MSG_TRAIN_TYPES then
         declare
            --  up to two types beyond the limit, names of every length
            --  up to two beyond the limit (0 is not allowed), any Train
            --  Data
            Count : constant Natural := Pick (0, Train_Types_Max + 2);
         begin
            U8 (Count);
            for I in 1 .. Count loop
               declare
                  Length : constant Natural :=
                    (if Chance (5) then Pick (0, Train_Type_Name_Max + 2)
                     else Pick (1, Train_Type_Name_Max));
               begin
                  U8 (Length);
                  for C in 1 .. Length + Stored_Train_Length loop
                     U8 (Pick (0, 255));
                  end loop;
               end;
            end loop;
            --  now and then one byte too few or too many
            if Chance (5) and then Last > 0 then
               Last := Last - 1;
            elsif Chance (5) then
               U8 (Pick (0, 255));
            end if;
         end;
      elsif The_Type = MSG_SYSTEM_VERSION then
         --  M_VERSION's X and Y and one beyond each, now and then any byte
         U8 (if Chance (90) then Pick (0, 8) else Pick (0, 255));
         U8 (if Chance (90) then Pick (0, 16) else Pick (0, 255));
      elsif The_Type = MSG_VBC_LIST then
         declare
            --  up to two VBCs beyond the limit, codes up to 2**24 and
            --  now and then any u32
            Count : constant Natural := Pick (0, VBC_List_Max + 2);
         begin
            U8 (Count);
            for I in 1 .. Count loop
               U32 (if Chance (5) then Next
                    else Unsigned_32 (Pick (0, VBC_Code_Max + 1)));
            end loop;
            if Chance (5) and then Last > 0 then
               Last := Last - 1;
            elsif Chance (5) then
               U8 (Pick (0, 255));
            end if;
         end;
      elsif The_Type = MSG_STORED_VALUES then
         --  the short or the long form, text lengths up to one beyond
         --  16, train_valid 0 .. 2, any Train Data, a train type up to
         --  beyond the types received; now and then a byte too few
         declare
            Long : constant Boolean := Chance (70);
         begin
            for Text in 1 .. (if Long then 3 else 2) loop
               if Text = 3 then
                  U8 (Pick (0, 2));
                  for I in 1 .. Stored_Train_Length loop
                     U8 (Pick (0, 255));
                  end loop;
               end if;
               U8 (Pick (0, Stored_Text_Max + 1));
               for I in 1 .. Stored_Text_Max loop
                  U8 (Pick (32, 126));
               end loop;
            end loop;
            if Long then
               U8 (Pick (0, Train_Types_Max + 2));
            end if;
            if Chance (5) and then Last > 0 then
               Last := Last - 1;
            end if;
         end;
      elsif The_Type = MSG_RBC_CONTACT then
         --  known 0 .. 2, an id up to one beyond A.3.11, a phone length
         --  up to one beyond 16 and its bytes, now and then not a digit
         declare
            Len : constant Natural := Pick (0, RBC_Phone_Max + 1);
         begin
            U8 (Pick (0, 2));
            U32 (Unsigned_32 (Pick (0, 16_777_215)));
            U8 (Len);
            for I in 1 .. RBC_Phone_Max loop
               U8 (if I > Len then 0
                   elsif Chance (5) then Pick (0, 255) else Pick (48, 57));
            end loop;
            if Chance (5) and then Last > 0 then
               Last := Last - 1;
            end if;
         end;
      end if;
   end Build_In_Domain;

   function Documented_Length (The_Type : Msg_Type_T) return Natural is
     (if    The_Type = MSG_SPEED_STATE then Speed_State_Length
      elsif The_Type = MSG_MODE_LEVEL  then Mode_Level_Length
      elsif The_Type = MSG_TEXT_REMOVE then Text_Remove_Length
      elsif The_Type = MSG_STATUS      then Status_Length
      elsif The_Type = MSG_ONBOARD     then Onboard_Length
      elsif The_Type = MSG_SYSTEM_STATUS then System_Status_Length
      elsif The_Type = MSG_SYSTEM_VERSION then System_Version_Length
      elsif The_Type = MSG_POINTER     then Pointer_Length
      elsif The_Type = MSG_DESK_INPUT  then Desk_Input_Length
      else  Pick (0, 120)); -- variable length messages

   ---------------------------------------------------------------------
   -- Failure bookkeeping: one report per distinct raise site
   ---------------------------------------------------------------------

   Max_Sites : constant := 64;
   subtype Site_Text is String (1 .. 120);
   type Site_T is record
      Text  : Site_Text := (others => ' ');
      Count : Natural := 0;
   end record;
   Sites      : array (1 .. Max_Sites) of Site_T;
   Site_Count : Natural := 0;
   Raised     : Natural := 0;

   Hex : constant String := "0123456789abcdef";

   procedure Report (Where    : String;
                     E        : Ada.Exceptions.Exception_Occurrence;
                     The_Type : Msg_Type_T;
                     With_Msg : Boolean;
                     Step     : Natural) is
      Info : constant String :=
        Where & ": " & Ada.Exceptions.Exception_Name (E) & " "
        & Ada.Exceptions.Exception_Message (E);
      Key  : Site_Text := (others => ' ');
   begin
      Raised := Raised + 1;
      Key (1 .. Natural'Min (Info'Length, Key'Length)) :=
        Info (Info'First .. Info'First + Natural'Min (Info'Length, Key'Length) - 1);
      for I in 1 .. Site_Count loop
         if Sites (I).Text = Key then
            Sites (I).Count := Sites (I).Count + 1;
            return;
         end if;
      end loop;
      if Site_Count < Max_Sites then
         Site_Count := Site_Count + 1;
         Sites (Site_Count) := (Text => Key, Count => 1);
      end if;
      Put_Line ("RAISED at step" & Natural'Image (Step) & " in " & Info);
      if With_Msg then
         Put ("   last message: type" & Msg_Type_T'Image (The_Type)
              & " length" & Stream_Element_Offset'Image (Last) & " :");
         for I in 1 .. Stream_Element_Offset'Min (Last, 48) loop
            Put (' ' & Hex (Natural (Buffer (I)) / 16 + 1)
                 & Hex (Natural (Buffer (I)) mod 16 + 1));
         end loop;
         New_Line;
      end if;
   end Report;

   ---------------------------------------------------------------------

   -- After a raise the host puts the DMI into its failure presentation;
   -- that path must never raise itself. Then start over.
   procedure Contain_And_Restart (Step : Natural) is
   begin
      DMI_Core.Enter_Failure;
      DMI_Core.Render;
      DMI_Core.Initialise;
   exception
      when E : others =>
         Report ("failure presentation", E, 0, False, Step);
         DMI_Core.Initialise;
   end Contain_And_Restart;

   --  The link phase: the DMI's end of the link, its frames to DMI_Core
   procedure To_DMI (Frame : Stream_Element_Array; Sent_Ms : Unsigned_64) is
      pragma Unreferenced (Sent_Ms);
   begin
      if Frame'Length >= Header_Length then
         DMI_Core.Handle_Message
           (Msg_Type_T (Frame (Frame'First)),
            Frame (Frame'First + Header_Length .. Frame'Last));
      end if;
   end To_DMI;

   Gaps_Told : Natural := 0;
   procedure Missed (Lost : Positive) is
      pragma Unreferenced (Lost);
   begin
      Gaps_Told := Gaps_Told + 1;
      DMI_Core.Request_Picture;
   end Missed;

   Restarts_Told : Natural := 0;
   procedure Restarted is
   begin
      Restarts_Told := Restarts_Told + 1;
      DMI_Core.Request_Picture;
   end Restarted;

   package Link_End is new DMI_Link_End
     (DMI => 1, Role => DMI_Link_Frame.Follower,
      Capacity => 1024, Handle => To_DMI, Missed => Missed,
      Restarted => Restarted);

   Steps    : Natural := 60_000;
   The_Type : Msg_Type_T := 0;
   Outbox   : Stream_Element_Array (1 .. DMI_Core.Outbox_Size);
   Out_Last : Stream_Element_Offset;

begin
   if Ada.Command_Line.Argument_Count >= 1 then
      Steps := Natural'Value (Ada.Command_Line.Argument (1));
   end if;
   if Ada.Command_Line.Argument_Count >= 2 then
      State := Unsigned_32'Value (Ada.Command_Line.Argument (2));
      if State = 0 then
         State := 1;
      end if;
   end if;

   DMI_Core.Initialise;

   for Step in 1 .. Steps loop
      -- 0. every 5000 steps the next language (DMI 5.5), so that every
      --    text of every table is drawn; the Language window reached by
      --    the random touches changes it as well
      if Step mod 5000 = 0 then
         DMI_Texts.Select_Language
           (if DMI_Texts."=" (DMI_Texts.Selected, DMI_Texts.Language_T'Last)
            then DMI_Texts.Language_T'First
            else DMI_Texts.Language_T'Succ (DMI_Texts.Selected));
      end if;

      -- 1. one stimulus
      declare
         Kind : constant Natural := Pick (1, 100);
      begin
         if Kind <= 45 then
            The_Type := EVC_Types (Pick (EVC_Types'First, EVC_Types'Last));
            Build_In_Domain (The_Type);
         elsif Kind <= 60 then
            -- documented length, random content
            The_Type := EVC_Types (Pick (EVC_Types'First, EVC_Types'Last));
            Last := 0;
            Random_Bytes (Documented_Length (The_Type));
         elsif Kind <= 70 then
            -- any type, any length, any content
            The_Type := Msg_Type_T (Pick (0, 255));
            Last := 0;
            Random_Bytes (Pick (0, 300));
         elsif Kind > 94 then
            -- the desk keys of the DMI unit: mostly the defined inputs
            -- going down and up, sometimes any byte or a wrong length.
            -- Held down, the isolation key needs 2 s of ticks before an
            -- up activates it, which the random ticks provide.
            The_Type := MSG_DESK_INPUT;
            Last := 0;
            U8 (if Chance (90) then Pick (0, 3) else Pick (0, 255));
            U8 (if Chance (90) then Pick (0, 1) else Pick (0, 255));
            if Chance (5) then
               Last := Last - 1;
            elsif Chance (5) then
               U8 (Pick (0, 255));
            end if;
         else
            -- touch screen: mostly on the screen, sometimes anywhere
            The_Type := MSG_POINTER;
            Last := 0;
            U8 (if Chance (95) then Pick (0, 2) else Pick (0, 255));
            if Chance (95) then
               U16 (Pick (0, 639));
               U16 (Pick (0, 479));
            else
               U16 (Pick (0, 65_535));
               U16 (Pick (0, 65_535));
            end if;
         end if;
         begin
            DMI_Core.Handle_Message (The_Type, Buffer (1 .. Last));
         exception
            when E : others =>
               Report ("Handle_Message", E, The_Type, True, Step);
               Contain_And_Restart (Step);
         end;
      end;

      -- 2. time passes; now and then long enough for the link supervision,
      -- now and then a host's step near Natural'Last after a short one
      begin
         if Chance (1) then
            DMI_Core.Tick (Pick (1, 200));
            DMI_Core.Tick (Natural'Last - Pick (0, 200));
         else
            DMI_Core.Tick (if Chance (2) then 1_000 else Pick (0, 200));
         end if;
      exception
         when E : others =>
            Report ("Tick", E, The_Type, True, Step);
            Contain_And_Restart (Step);
      end;

      -- 3. the picture
      begin
         DMI_Core.Render;
      exception
         when E : others =>
            Report ("Render", E, The_Type, True, Step);
            Contain_And_Restart (Step);
      end;

      -- 4. what the DMI wants to send
      begin
         DMI_Core.Take_Outbox (Outbox, Out_Last);
      exception
         when E : others =>
            Report ("Take_Outbox", E, The_Type, False, Step);
            Contain_And_Restart (Step);
      end;
   end loop;

   -- 5. the link: link frames of in-domain messages from a sender of the
   --    DMI of cab A (now and then of cab B), damaged on their way
   declare
      Epoch  : Unsigned_32 := 1;
      Sender : DMI_Link_Frame.Sender_T := DMI_Link_Frame.Start (1, Epoch);
      Other  : DMI_Link_Frame.Sender_T := DMI_Link_Frame.Start (2, Epoch);
      Frame  : Stream_Element_Array (1 .. 1024);
      Wire   : Stream_Element_Array (1 .. 2048);
      W_Last : Stream_Element_Offset;
      Held   : Stream_Element_Array (1 .. 2048) := (others => 0);
      H_Last : Stream_Element_Offset := 0;
   begin
      for Step in 1 .. Steps / 4 loop
         The_Type := EVC_Types (Pick (EVC_Types'First, EVC_Types'Last));
         Build_In_Domain (The_Type);
         Frame (1) := Stream_Element (The_Type);
         for K in 0 .. 3 loop
            Frame (Stream_Element_Offset (2 + K)) := Stream_Element
              (Shift_Right (Unsigned_32 (Last), 8 * K) and 16#FF#);
         end loop;
         Frame (Header_Length + 1 .. Header_Length + Last) := Buffer (1 .. Last);
         if Chance (2) then
            DMI_Link_Frame.Encode
              (Other, Frame (1 .. Header_Length + Last), Wire, W_Last);
         elsif Chance (1) then
            --  a restart, now and then with an epoch not newer
            Epoch := Epoch + Unsigned_32 (Pick (0, 3)) - 1;
            Sender := DMI_Link_Frame.Start (1, Epoch);
            DMI_Link_Frame.Set_Time (Sender, Unsigned_64 (Pick (0, 1_000_000)));
            DMI_Link_Frame.Encode
              (Sender, Frame (1 .. Header_Length + Last), Wire, W_Last);
         else
            DMI_Link_Frame.Encode
              (Sender, Frame (1 .. Header_Length + Last), Wire, W_Last);
         end if;
         if Chance (10) then
            -- bit flips
            for F in 1 .. Pick (1, 3) loop
               declare
                  At_B : constant Stream_Element_Offset :=
                    Stream_Element_Offset (Pick (1, Natural (W_Last)));
               begin
                  Wire (At_B) := Wire (At_B) xor Stream_Element (2 ** Pick (0, 7));
               end;
            end loop;
         end if;
         if Chance (5) then
            W_Last := Stream_Element_Offset (Pick (0, Natural (W_Last)));
         end if;
         if Chance (3) then
            -- random bytes before the frame
            for K in 1 .. Pick (1, 64) loop
               exit when W_Last >= Wire'Last;
               Wire (2 .. W_Last + 1) := Wire (1 .. W_Last);
               Wire (1) := Stream_Element (Pick (0, 255));
               W_Last := W_Last + 1;
            end loop;
         end if;
         begin
            if Chance (5) then
               null; -- lost
            elsif Chance (5) and then H_Last > 0 then
               -- an older frame delivered late, then this one
               Link_End.Receive (Held (1 .. H_Last));
               Link_End.Receive (Wire (1 .. W_Last));
            elsif Chance (10) then
               Link_End.Receive_Datagram (Wire (1 .. W_Last));
            else
               -- the stream in random pieces
               declare
                  First : Stream_Element_Offset := 1;
                  Size  : Stream_Element_Offset;
               begin
                  while First <= W_Last loop
                     Size := Stream_Element_Offset'Min
                       (W_Last - First + 1,
                        Stream_Element_Offset (Pick (1, 64)));
                     Link_End.Receive (Wire (First .. First + Size - 1));
                     First := First + Size;
                  end loop;
               end;
            end if;
            if Chance (5) then
               Link_End.Reset_Receiver;
            elsif Chance (1) then
               --  the DMI started again: the next frame taken whatever it is
               Link_End.Restart_Follower;
            end if;
            DMI_Core.Tick (Pick (0, 200));
            DMI_Core.Take_Outbox (Outbox, Out_Last);
         exception
            when E : others =>
               Report ("Link", E, The_Type, True, Step);
               Contain_And_Restart (Step);
         end;
         if Chance (20) then
            Held (1 .. W_Last) := Wire (1 .. W_Last);
            H_Last := W_Last;
         end if;
      end loop;
      declare
         C : constant DMI_Link_Frame.Counters_T := Link_End.Counters;
      begin
         Put_Line ("link:" & Natural'Image (Steps / 4) & " frames sent,"
                   & Natural'Image (C.Accepted) & " taken,"
                   & Natural'Image (C.Corrupted) & " corrupted,"
                   & Natural'Image (C.Stale) & " stale,"
                   & Natural'Image (C.Foreign) & " foreign,"
                   & Natural'Image (C.Lost) & " lost in"
                   & Natural'Image (Gaps_Told) & " gaps told,"
                   & Natural'Image (C.Restarts) & " restarts");
      end;
   end;

   New_Line;
   for I in 1 .. Site_Count loop
      Put_Line (Natural'Image (Sites (I).Count) & " x  " & Sites (I).Text);
   end loop;
   Put_Line ("steps:" & Natural'Image (Steps) & "  raised:"
             & Natural'Image (Raised) & "  distinct sites:"
             & Natural'Image (Site_Count));
   Ada.Command_Line.Set_Exit_Status
     (if Raised = 0 then Ada.Command_Line.Success
      else Ada.Command_Line.Failure);
end DMI_Fuzz;
