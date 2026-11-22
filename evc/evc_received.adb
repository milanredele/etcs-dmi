--  ETCS on-board (EVC)
--  What the on-board received from the track, implementation.

with EVC_Air_Gap;

package body EVC_Received
  with SPARK_Mode => On,
       Refined_State => (Store => (Telegram,
                                   Telegram_Kept,
                                   Refused,
                                   Message,
                                   Message_Kept,
                                   Telegram_Counts,
                                   Message_Counts,
                                   Message_Version,
                                   Message_Sender,
                                   Loop_Msg,
                                   Loop_Kept,
                                   Loop_Counts))
is

   type Telegram_Counts_T is array (ETCS_Telegram.Status_T) of Natural;
   type Message_Counts_T is array (ETCS_Message.Status_T) of Natural;
   type Loop_Counts_T is array (ETCS_Loop_Message.Status_T) of Natural;

   --  the last loop message parsed (its header whenever it was read),
   --  held when Loop_Kept
   Loop_Msg    : ETCS_Loop_Message.Message_T;
   Loop_Kept   : Boolean := False;
   Loop_Counts : Loop_Counts_T := (others => 0);

   Telegram        : ETCS_Telegram.Telegram_T;
   Telegram_Kept   : Boolean := False;
   Refused         : ETCS_Telegram.Header_T := (others => <>);
   Message         : ETCS_Message.Message_T;
   Message_Kept    : Boolean := False;
   Telegram_Counts : Telegram_Counts_T := (others => 0);
   Message_Counts  : Message_Counts_T := (others => 0);
   --  the M_VERSION code by which Message was read
   Message_Version : Natural := 48;
   --  the sender Message was read as (the peer of its session)
   Message_Sender  : ETCS_Catalogue.Sender_T := ETCS_Catalogue.RBC;

   function Last_Old_Level_Coding return Boolean is
     (ETCS_Packet_Index.Old_Level_Coding (Message_Version, Message_Sender))
     with Refined_Global => (Message_Version, Message_Sender);

   function Last_Version return Natural is (Message_Version)
     with Refined_Global => Message_Version;

   function Telegram_Count (S : ETCS_Telegram.Status_T) return Natural is
     (Telegram_Counts (S))
     with Refined_Global => Telegram_Counts;

   function Message_Count (S : ETCS_Message.Status_T) return Natural is
     (Message_Counts (S))
     with Refined_Global => Message_Counts;

   function Has_Telegram return Boolean is (Telegram_Kept)
     with Refined_Global => Telegram_Kept;

   function Has_Message return Boolean is (Message_Kept)
     with Refined_Global => Message_Kept;

   function Refused_Header return ETCS_Telegram.Header_T is (Refused)
     with Refined_Global => Refused;

   function Last_Telegram return ETCS_Telegram.Telegram_T is (Telegram)
     with Refined_Global => Telegram;

   function Last_Message return ETCS_Message.Message_T is (Message)
     with Refined_Global => Message;

   function Last_Kind return ETCS_Message_Catalogue.Message_Kind_T is
     (Message.Kind)
     with Refined_Global => Message;

   function Last_Field (I : ETCS_Message_Catalogue.Field_Index_T)
     return Interfaces.Unsigned_64
   is (Message.Values (I))
     with Refined_Global => Message;

   function Last_Value (Var : ETCS_Variables.Variable_T)
     return Interfaces.Unsigned_64
   is (ETCS_Message.Value (Message, Var))
     with Refined_Global => Message;

   function Last_Packet_Count return Natural is (Message.Count)
     with Refined_Global => Message;
   function Last_Unknown_Packets return Natural is (Message.Unknown)
     with Refined_Global => Message;

   --  A packet in an older layout that is not translated (a number its
   --  version does not list is Not_In_Version)
   use type ETCS_Catalogue.Layout_T;

   function Untranslated (E : ETCS_Packet_Index.Entry_T) return Boolean is
     (E.Layout /= ETCS_Catalogue.Not_In_Version
      and then not EVC_Air_Gap.Translated (E.Layout));

   function Last_Telegram_Unusable return Boolean is
     ((Telegram.Unknown > 0
       and then not Higher_Y (Natural (Telegram.Header.M_VERSION)))
      or else (for some I in 1 .. Telegram.Count =>
                 Untranslated (Telegram.Index (I))))
     with Refined_Global => Telegram;

   function Last_Message_Unusable (Version : Natural) return Boolean is
     ((Message.Unknown > 0 and then not Higher_Y (Version))
      or else (for some I in 1 .. Message.Count =>
                 Untranslated (Message.Index (I))))
     with Refined_Global => Message;

   function Last_Telegram_Header return ETCS_Telegram.Header_T is
     (Telegram.Header)
     with Refined_Global => Telegram;

   function Last_Packet_Kind (I : Positive)
     return ETCS_Catalogue.Packet_Kind_T
   is (Message.Index (I).Kind)
     with Refined_Global => Message;

   function Last_Packet_Layout (I : Positive)
     return ETCS_Catalogue.Layout_T
   is (Message.Index (I).Layout)
     with Refined_Global => Message;

   procedure Copy_Message (M : out ETCS_Message.Message_T)
     with Refined_Global => Message
   is
   begin
      M := Message;
   end Copy_Message;

   procedure Count (Counter : in out Natural) is
   begin
      if Counter < Natural'Last then
         Counter := Counter + 1;
      end if;
   end Count;

   procedure Clear
     with Refined_Global => (Output => (Telegram, Telegram_Kept, Refused,
                                        Message,
                                        Message_Kept, Telegram_Counts,
                                        Message_Counts, Message_Version,
                                        Message_Sender, Loop_Msg, Loop_Kept,
                                        Loop_Counts))
   is
   begin
      --  (built in place, not in a local copied: every component of the
      --  two types has a default expression)
      Telegram := (others => <>);
      Telegram_Kept := False;
      Refused := (others => <>);
      Message := (others => <>);
      Message_Kept := False;
      Message_Version := 48;
      Message_Sender := ETCS_Catalogue.RBC;
      Telegram_Counts := (others => 0);
      Message_Counts := (others => 0);
      Loop_Msg := (others => <>);
      Loop_Kept := False;
      Loop_Counts := (others => 0);
   end Clear;

   procedure Receive_Telegram (Payload : EVC_Bytes.Byte_Array;
                               Status  : out ETCS_Telegram.Status_T)
     with Refined_Global => (In_Out   => (Telegram, Telegram_Kept,
                                          Refused, Telegram_Counts),
                             Proof_In => Message_Kept)
   is
      Bits : constant Natural :=
        Natural (EVC_Bytes.Get_U16 (Payload, Payload'First));
      T    : ETCS_Telegram.Telegram_T;
   begin
      ETCS_Telegram.Parse
        (Payload (Payload'First + 2 .. Payload'Last), Bits, T, Status);
      Count (Telegram_Counts (Status));
      if Status = ETCS_Telegram.Accepted then
         Telegram := T;
         Telegram_Kept := True;
      elsif Header_Read (Status) then
         Refused := T.Header;
      end if;
   end Receive_Telegram;

   procedure Receive_Message (Payload : EVC_Bytes.Byte_Array;
                              Status  : out ETCS_Message.Status_T;
                              Version : Natural := 48;
                              Sender  : ETCS_Catalogue.Sender_T :=
                                ETCS_Catalogue.RBC)
     with Refined_Global => (In_Out   => (Message, Message_Kept,
                                          Message_Counts, Message_Version,
                                          Message_Sender),
                             Proof_In => Telegram_Kept)
   is
      M : ETCS_Message.Message_T;
   begin
      --  8.5.3, 7.4.2 by the peer of the session: what only an RIU sends
      --  (message 37, packet 143, 7.4.2.37.1) is rejected from an RBC as
      --  Wrong_Sender, what only an RBC sends from an RIU
      ETCS_Message.Parse (Payload, ETCS_Catalogue.Track_To_Train,
                          Sender, M, Status, Version);
      Count (Message_Counts (Status));
      if Status = ETCS_Message.Accepted then
         Message := M;
         Message_Kept := True;
         Message_Version := Version;
         Message_Sender := Sender;
      end if;
   end Receive_Message;

   procedure Open_Telegram_Packet (I : Positive;
                                   R : in out ETCS_Bits.Reader)
     with Refined_Global => Telegram
   is
   begin
      ETCS_Telegram.Open_Packet (Telegram, I, R);
   end Open_Telegram_Packet;

   procedure Open_Message_Packet (I : Positive;
                                  R : in out ETCS_Bits.Reader)
     with Refined_Global => Message
   is
   begin
      ETCS_Message.Open_Packet (Message, I, R);
   end Open_Message_Packet;

   function Has_Loop_Message return Boolean is (Loop_Kept)
     with Refined_Global => Loop_Kept;

   function Loop_Count (S : ETCS_Loop_Message.Status_T) return Natural is
     (Loop_Counts (S))
     with Refined_Global => Loop_Counts;

   function Loop_Header return ETCS_Loop_Message.Header_T is
     (Loop_Msg.Header)
     with Refined_Global => Loop_Msg;

   function Loop_Packet_Count return Natural is
     (if Loop_Kept then Loop_Msg.Count else 0)
     with Refined_Global => (Loop_Msg, Loop_Kept);

   function Loop_Packet (I : Positive) return ETCS_Packet_Index.Entry_T is
     (Loop_Msg.Index (I))
     with Refined_Global => (Input => Loop_Msg, Proof_In => Loop_Kept);

   --  The loop message parsed is unusable as a whole (the spec)
   function Loop_Unusable return Boolean is
     ((Loop_Msg.Unknown > 0
       and then not Higher_Y (Natural (Loop_Msg.Header.M_VERSION)))
      or else (for some I in 1 .. Loop_Msg.Count =>
                 Untranslated (Loop_Msg.Index (I))))
     with Global => Loop_Msg;

   procedure Receive_Loop_Message (Payload : EVC_Bytes.Byte_Array;
                                   Status  : out ETCS_Loop_Message.Status_T)
     with Refined_Global => (Output   => (Loop_Msg, Loop_Kept),
                             In_Out   => Loop_Counts,
                             Proof_In => (Telegram_Kept, Message_Kept))
   is
      Bits : constant Natural :=
        Natural (EVC_Bytes.Get_U16 (Payload, Payload'First));
   begin
      ETCS_Loop_Message.Parse
        (Payload (Payload'First + 2 .. Payload'Last), Bits, Loop_Msg, Status);
      if Status = ETCS_Loop_Message.Accepted and then Loop_Unusable then
         Status := ETCS_Loop_Message.Unusable;
      end if;
      Count (Loop_Counts (Status));
      Loop_Kept := Status = ETCS_Loop_Message.Accepted;
   end Receive_Loop_Message;

   procedure Drop_Loop_Message
     with Refined_Global => (In_Out   => Loop_Kept,
                             Proof_In => (Telegram_Kept, Message_Kept))
   is
   begin
      if Loop_Kept then
         Loop_Kept := False;
      end if;
   end Drop_Loop_Message;

   procedure Open_Loop_Packet (I : Positive; R : in out ETCS_Bits.Reader)
     with Refined_Global => (Input => Loop_Msg, Proof_In => Loop_Kept)
   is
   begin
      ETCS_Loop_Message.Open_Packet (Loop_Msg, I, R);
   end Open_Loop_Packet;

end EVC_Received;
