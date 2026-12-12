--  ETCS on-board (EVC)
--  The driver's requests and entries from the DMI, implementation.

package body EVC_Driver_Requests
  with SPARK_Mode => On,
       Refined_State => (State => (Latched, Now, Ignored_N, S2_Playing))
is

   MSG_DRIVER_ACTION : constant Byte := 16#40#;
   MSG_DRIVER_DATA   : constant Byte := 16#41#;
   MSG_STATUS_ENDED  : constant Byte := 16#42#;
   MSG_SOUND         : constant Byte := 16#61#;
   Header_Length     : constant := 5;
   --  The largest frame the DMI port accepts (EVC_DMI_Port)
   Max_Frame         : constant := 512;

   type Selected_Array is array (Action_T) of Boolean;
   type Arg_Array is array (Action_T) of Unsigned_16;
   type Ack_Array is array (Ack_Kind_T) of Boolean;
   type Ack_Id_Array is array (Ack_Kind_T) of Unsigned_16;
   type Entered_Array is array (Data_Kind_T) of Boolean;
   type Data_Bytes_Array is array (Data_Kind_T) of Byte;
   type Code_Array is array (Data_Kind_T) of Unsigned_32;
   type Text_Ack_Array is array (1 .. Max_Text_Acks) of Unsigned_16;
   type Status_End_Array is array (1 .. Max_Status_Ends) of Byte;
   type Sound_Array is array (1 .. Max_Sounds) of Byte range 0 .. 7;

   type Requests_T is record
      Selected : Selected_Array := (others => False);
      Args     : Arg_Array := (others => 0);
      Acks     : Ack_Array := (others => False);
      Ack_Ids  : Ack_Id_Array := (others => 0);
      Entered  : Entered_Array := (others => False);
      Driver   : Text_T;
      TRN      : Text_T;
      GSMR     : Text_T;
      Train    : Train_Entry_T;
      SR       : SR_Entry_T;
      RBC      : Bytes_23_T := (others => 0);
      Bytes    : Data_Bytes_Array := (others => 0);
      Codes    : Code_Array := (others => 0);
      Text_N   : Natural range 0 .. Max_Text_Acks := 0;
      Texts    : Text_Ack_Array := (others => 0);
      End_N    : Natural range 0 .. Max_Status_Ends := 0;
      Ends     : Status_End_Array := (others => 0);
      Sound_N  : Natural range 0 .. Max_Sounds := 0;
      Sounds   : Sound_Array := (others => 0);
   end record;

   --  S2 started and not stopped by the DMI (14.3.3.2: S2 plays as long
   --  as the Warning status is active)
   S2_Playing : Boolean := False;

   None : constant Requests_T := (others => <>);

   Latched   : Requests_T := None;
   Now       : Requests_T := None;
   Ignored_N : Natural := 0;

   --  Queries

   function Selected (A : Action_T) return Boolean is (Now.Selected (A))
     with Refined_Global => Now;
   function Argument (A : Action_T) return Unsigned_16 is (Now.Args (A))
     with Refined_Global => Now;
   function Acknowledged (K : Ack_Kind_T) return Boolean is (Now.Acks (K))
     with Refined_Global => Now;
   function Ack_Id (K : Ack_Kind_T) return Unsigned_16 is (Now.Ack_Ids (K))
     with Refined_Global => Now;
   function Entered (K : Data_Kind_T) return Boolean is (Now.Entered (K))
     with Refined_Global => Now;
   function Driver_ID return Text_T is (Now.Driver)
     with Refined_Global => Now;
   function Train_Running_Number return Text_T is (Now.TRN)
     with Refined_Global => Now;
   function GSMR_Network return Text_T is (Now.GSMR)
     with Refined_Global => Now;
   function Train_Data return Train_Entry_T is (Now.Train)
     with Refined_Global => Now;
   function SR_Data return SR_Entry_T is (Now.SR)
     with Refined_Global => Now;
   function RBC_Data return Bytes_23_T is (Now.RBC)
     with Refined_Global => Now;
   function Data_Byte (K : Data_Kind_T) return Byte is (Now.Bytes (K))
     with Refined_Global => Now;
   function VBC_Code (K : Data_Kind_T) return Unsigned_32 is (Now.Codes (K))
     with Refined_Global => Now;
   function Text_Ack_Count return Natural is (Now.Text_N)
     with Refined_Global => Now;
   function Status_End_Count return Natural is (Now.End_N);

   function Status_End (I : Positive) return Byte is (Now.Ends (I));

   function Sound_Count return Natural is (Now.Sound_N)
     with Refined_Global => Now;

   function Sound_Status (I : Positive) return Byte is (Now.Sounds (I))
     with Refined_Global => Now;

   function Text_Ack (I : Positive) return Unsigned_16 is (Now.Texts (I))
     with Refined_Global => Now;

   function Text_Acknowledged (Id : Unsigned_16) return Boolean
     with Refined_Global => Now
   is
   begin
      for I in 1 .. Now.Text_N loop
         --  not unrolled by the proof, nothing needed after the loop
         pragma Loop_Invariant (True);
         if Now.Texts (I) = Id then
            return True;
         end if;
      end loop;
      return False;
   end Text_Acknowledged;

   function Isolation_Latched return Boolean is (Latched.Selected (Isolate))
     with Refined_Global => Latched;
   function Ignored return Natural is (Ignored_N)
     with Refined_Global => Ignored_N;

   procedure Clear is
   begin
      Latched := None;
      Now := None;
      Ignored_N := 0;
      S2_Playing := False;
   end Clear;

   procedure Receive_Isolation (Frame : Byte_Array; Taken : out Boolean) is
   begin
      --  MSG_DRIVER_ACTION, its length 3, action Isolate, any argument
      Taken := Frame'Length = Header_Length + 3
        and then Frame (Frame'First) = MSG_DRIVER_ACTION
        and then Get_U32 (Frame, Frame'First + 1) = 3
        and then Frame (Frame'First + Header_Length)
                   = Action_T'Pos (Isolate);
      if Taken then
         Latched.Selected (Isolate) := True;
         Latched.Args (Isolate) :=
           Get_U16 (Frame, Frame'First + Header_Length + 1);
      end if;
   end Receive_Isolation;

   procedure Take is
   begin
      Now := Latched;
      Latched := None;
   end Take;

   procedure Refuse_Level is
   begin
      Now.Selected (Level) := False;
      Now.Args (Level) := 0;
   end Refuse_Level;

   procedure Refuse_Driver is
   begin
      Now.Selected := (others => False);
      Now.Args := (others => 0);
      Now.Acks := (others => False);
      Now.Ack_Ids := (others => 0);
      Now.Entered := (others => False);
      Now.Text_N := 0;
   end Refuse_Driver;

   --  A frame ignored (counted)
   procedure Ignore
     with Global => (In_Out => Ignored_N)
   is
   begin
      if Ignored_N < Natural'Last then
         Ignored_N := Ignored_N + 1;
      end if;
   end Ignore;

   --  A text entry: len u8 and len bytes at Frame (P .. Last)
   procedure Take_Text (Frame : Byte_Array;
                        P     : Positive;
                        Last  : Natural;
                        T     : out Text_T;
                        OK    : out Boolean)
     with Global => null,
          Pre    => P >= Frame'First and then P <= Last
                    and then Last = Frame'Last
   is
      Len : constant Natural := Natural (Frame (P));
   begin
      T := (others => <>);
      OK := Len <= Max_Text and then Last - P = Len;
      if OK then
         T.Length := Len;
         for I in 1 .. Len loop
            T.Chars (I) := Frame (P + I);
         end loop;
      end if;
   end Take_Text;

   --  MSG_DRIVER_ACTION: the body of N bytes at Frame (P ..), an action
   --  and its argument or an acknowledgement, latched
   procedure Take_Action (Frame : Byte_Array; P, N : Positive)
     with Global => (In_Out => Latched),
          Pre    => Frame'Length in Header_Length + 1 .. Max_Frame
                    and then P = Frame'First + Header_Length
                    and then N = Frame'Length - Header_Length,
          Post   => (if Latched.Selected (Isolate)'Old
                     then Latched.Selected (Isolate))
   is
   begin
      --  action u8, arg u16; action 2: kind u16, id u16
      if N = 3 and then Frame (P) <= Action_T'Pos (Action_T'Last)
        and then Frame (P) /= 2
      then
         declare
            A : constant Action_T := Action_T'Val (Frame (P));
         begin
            Latched.Selected (A) := True;
            Latched.Args (A) := Get_U16 (Frame, P + 1);
         end;
      elsif N = 5 and then Frame (P) = 2
        and then Get_U16 (Frame, P + 1) <= 6
      then
         declare
            K : constant Ack_Kind_T :=
              Ack_Kind_T'Val (Get_U16 (Frame, P + 1));
         begin
            Latched.Selected (Acknowledge) := True;
            Latched.Args (Acknowledge) := Get_U16 (Frame, P + 1);
            Latched.Acks (K) := True;
            Latched.Ack_Ids (K) := Get_U16 (Frame, P + 3);
            if K in Fixed_Text | Plain_Text
              and then Latched.Text_N < Max_Text_Acks
            then
               Latched.Text_N := Latched.Text_N + 1;
               Latched.Texts (Latched.Text_N) := Get_U16 (Frame, P + 3);
            end if;
         end;
      end if;
   end Take_Action;

   --  MSG_DRIVER_DATA: the body of N bytes at Frame (P ..), a data entry
   --  latched if it is well formed, else ignored
   procedure Take_Data (Frame : Byte_Array; P, N : Positive)
     with Global => (In_Out => (Latched, Ignored_N)),
          Pre    => Frame'Length in Header_Length + 1 .. Max_Frame
                    and then P = Frame'First + Header_Length
                    and then N = Frame'Length - Header_Length,
          Post   => (if Latched.Selected (Isolate)'Old
                     then Latched.Selected (Isolate))
   is
   begin
      if Frame (P) > 10 then
         Ignore;
         return;
      end if;
      declare
         K  : constant Data_Kind_T := Data_Kind_T'Val (Frame (P));
         OK : Boolean := False;
         T  : Text_T;
      begin
         case K is
            when Driver_ID =>
               if N >= 2 then
                  Take_Text (Frame, P + 1, Frame'Last, T, OK);
                  if OK then
                     Latched.Driver := T;
                  end if;
               end if;
            when Train_Running_Number =>
               if N >= 2 then
                  Take_Text (Frame, P + 1, Frame'Last, T, OK);
                  if OK then
                     Latched.TRN := T;
                  end if;
               end if;
            when GSMR_Network =>
               if N >= 2 then
                  Take_Text (Frame, P + 1, Frame'Last, T, OK);
                  if OK then
                     Latched.GSMR := T;
                  end if;
               end if;
            when Train_Data =>
               --  the short form without the train type: index 0
               OK := N in 13 | 14;
               if OK then
                  Latched.Train :=
                    (Length_M         => Get_U16 (Frame, P + 1),
                     Brake_Percentage => Get_U16 (Frame, P + 3),
                     Max_Speed_Kmh    => Get_U16 (Frame, P + 5),
                     Cant_Deficiency  => Frame (P + 7),
                     Other_Categories => Get_U16 (Frame, P + 8),
                     Axle_Load        => Frame (P + 10),
                     Airtight         => Frame (P + 11),
                     Loading_Gauge    => Frame (P + 12),
                     Type_Index       =>
                       (if N = 14 then Frame (P + 13) else 0));
               end if;
            when SR_Data =>
               OK := N = 5;
               if OK then
                  Latched.SR :=
                    (Speed_Kmh  => Get_U16 (Frame, P + 1),
                     Distance_M => Get_U16 (Frame, P + 3));
               end if;
            when RBC_Data =>
               --  the kind and 22 bytes (dmi_protocol.ads
               --  Driver_Data_RBC_Length 23, as the DMI sends it); the
               --  23rd byte of Bytes_23_T stays 0
               OK := N = 23;
               if OK then
                  Latched.RBC := (others => 0);
                  for I in 1 .. 22 loop
                     Latched.RBC (I) := Frame (P + I);
                  end loop;
               end if;
            when Radio_Network_Type | One_Radio_System =>
               OK := N = 2;
               if OK then
                  Latched.Bytes (K) := Frame (P + 1);
               end if;
            when Set_VBC | Remove_VBC =>
               OK := N = 5;
               if OK then
                  Latched.Codes (K) := Get_U32 (Frame, P + 1);
               end if;
            when Language =>
               OK := N = 3;
               if OK then
                  Latched.Bytes (K) := Frame (P + 1);
                  Latched.Codes (K) :=
                    Unsigned_32 (Frame (P + 1))
                    + 256 * Unsigned_32 (Frame (P + 2));
               end if;
         end case;
         if OK then
            Latched.Entered (K) := True;
         else
            Ignore;
         end if;
      end;
   end Take_Data;

   --  A sound the DMI reports (MSG_SOUND 1 to 4): S2's state followed, a
   --  start latched with DMI_SOUND_STATUS. decision: the click (0) is
   --  not recorded, the record's three bits (SUBSET-027 4.2.4.22) are
   --  the sounds of ERA_ERTMS_015560 14.3; the S2 stop writes no record,
   --  4.3.1.1 writes 22 when the playing of a sound is started
   procedure Take_Sound (Sound : Byte)
     with Global => (In_Out => (Latched, S2_Playing)),
          Pre  => Sound in 1 .. 4,
          Post => Latched.Selected = Latched.Selected'Old
   is
      Status : Byte range 0 .. 7;
   begin
      if Sound = 4 then
         S2_Playing := False;
         return;
      end if;
      if Sound = 3 then
         S2_Playing := True;
      end if;
      Status := (if S2_Playing then 4 else 0)
                or (case Sound is when 1 => 1, when 2 => 2, when others => 0);
      if Latched.Sound_N < Max_Sounds then
         Latched.Sound_N := Latched.Sound_N + 1;
         Latched.Sounds (Latched.Sound_N) := Status;
      end if;
   end Take_Sound;

   procedure Receive (Frame : Byte_Array) is
   begin
      if Frame'Length < Header_Length + 1
        or else Frame'Length > Max_Frame
        or else Get_U32 (Frame, Frame'First + 1)
                  /= Unsigned_32 (Frame'Length - Header_Length)
      then
         return;
      end if;
      declare
         P : constant Positive := Frame'First + Header_Length;
         N : constant Positive := Frame'Length - Header_Length;
      begin
         if Frame (Frame'First) = MSG_DRIVER_ACTION then
            Take_Action (Frame, P, N);
         elsif Frame (Frame'First) = MSG_DRIVER_DATA then
            Take_Data (Frame, P, N);
         elsif Frame (Frame'First) = MSG_STATUS_ENDED and then N = 1
           and then Latched.End_N < Max_Status_Ends
         then
            Latched.End_N := Latched.End_N + 1;
            Latched.Ends (Latched.End_N) := Frame (P);
         elsif Frame (Frame'First) = MSG_SOUND and then N = 1
           and then Frame (P) in 1 .. 4
         then
            Take_Sound (Frame (P));
         end if;
      end;
   end Receive;

end EVC_Driver_Requests;
