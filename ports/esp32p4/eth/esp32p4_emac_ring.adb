package body ESP32P4_EMAC_Ring is

   --  A descriptor written for the DMA: DES1 .. DES7 first, DES0 (with
   --  its OWN bit) last, so the DMA never sees its own descriptor half
   --  written (57.4.3.1, TDES0[31])
   procedure Store_Rx (Table : in out Rx_Table_T; I : Rx_Index;
                       D : Descriptor_T) is
   begin
      for W in 1 .. 7 loop
         Table (I) (W) := D (W);
      end loop;
      Table (I) (0) := D (0);
   end Store_Rx;

   procedure Store_Tx (Table : in out Tx_Table_T; I : Tx_Index;
                       D : Descriptor_T) is
   begin
      for W in 1 .. 7 loop
         Table (I) (W) := D (W);
      end loop;
      Table (I) (0) := D (0);
   end Store_Tx;

   function Rx_Verdict (DES0 : Unsigned_32) return Rx_Verdict_T is
      --  FL, RDES0[29:16]: at most 16383, checked before any use
      FL : constant Natural := Natural (Shift_Right (DES0, 16) and 16#3FFF#);
      --  the frame without its FCS
      N  : constant Integer := FL - FCS_Length;
   begin
      if (DES0 and Own) /= 0 then
         return (Kind => Pending, Length => 0);
      elsif (DES0 and Rx_FS) = 0 or else (DES0 and Rx_LS) = 0 then
         return (Kind => Split, Length => 0);
      elsif (DES0 and Rx_ES) /= 0 then
         return (Kind => Error, Length => 0);
      elsif N > Max_Frame then
         return (Kind => Too_Long, Length => 0);
      elsif N < Min_Frame then
         return (Kind => Too_Short, Length => 0);
      else
         return (Kind => Whole, Length => N);
      end if;
   end Rx_Verdict;

   function Rx_Descriptor (Buffer, Next : Unsigned_32) return Descriptor_T is
     (0 => Own, 1 => Rx_RCH or Buffer_Size, 2 => Buffer, 3 => Next,
      others => 0);

   function Tx_Descriptor
     (Buffer, Next : Unsigned_32; Length : Positive) return Descriptor_T is
     (0 => Own or Tx_LS or Tx_FS or Tx_TCH, 1 => Unsigned_32 (Length),
      2 => Buffer, 3 => Next, others => 0);

   function Tx_Idle (Buffer, Next : Unsigned_32) return Descriptor_T is
     (0 => Tx_TCH, 2 => Buffer, 3 => Next, others => 0);

   procedure Init_Rx
     (Table   : in out Rx_Table_T;
      State   : in out Ring_State_T;
      Buffers : Rx_Addresses_T;
      Descs   : Rx_Addresses_T) is
   begin
      for I in Rx_Index loop
         Store_Rx (Table, I,
                   Rx_Descriptor (Buffers (I), Descs ((I + 1) mod Rx_Count)));
      end loop;
      State.Rx_Next := 0;
   end Init_Rx;

   procedure Init_Tx
     (Table   : in out Tx_Table_T;
      State   : in out Ring_State_T;
      Buffers : Tx_Addresses_T;
      Descs   : Tx_Addresses_T) is
   begin
      for I in Tx_Index loop
         Store_Tx (Table, I,
                   Tx_Idle (Buffers (I), Descs ((I + 1) mod Tx_Count)));
      end loop;
      State.Tx_Next := 0;
   end Init_Tx;

   procedure Take_Rx
     (Table      : in out Rx_Table_T;
      Buffers    : Rx_Buffers_T;
      Addresses  : Rx_Addresses_T;
      Descs      : Rx_Addresses_T;
      State      : in out Ring_State_T;
      Frame      : out Buffer_T;
      Length     : out Natural;
      Got        : out Boolean;
      Given_Back : out Natural)
   is
      C : Counters_T renames State.Counters;
   begin
      Frame := (others => 0);
      Length := 0;
      Got := False;
      Given_Back := 0;
      for Step in Rx_Index loop
         declare
            I : constant Rx_Index := State.Rx_Next;
            V : constant Rx_Verdict_T := Rx_Verdict (Table (I) (0));
         begin
            exit when V.Kind = Pending;
            case V.Kind is
               when Whole =>
                  for B in 0 .. V.Length - 1 loop
                     Frame (B) := Buffers (I) (B);
                  end loop;
                  Length := V.Length;
                  if Length < Min_Wire then
                     Length := Min_Wire;
                     C.Rx_Padded := C.Rx_Padded + 1;
                  end if;
                  Got := True;
                  C.Rx_Frames := C.Rx_Frames + 1;
               when Error     => C.Rx_Errors := C.Rx_Errors + 1;
               when Too_Long  => C.Rx_Too_Long := C.Rx_Too_Long + 1;
               when Too_Short => C.Rx_Too_Short := C.Rx_Too_Short + 1;
               when Split     => C.Rx_Split := C.Rx_Split + 1;
               when Pending   => null;
            end case;
            Store_Rx (Table, I, Rx_Descriptor
                        (Addresses (I), Descs ((I + 1) mod Rx_Count)));
            Given_Back := Given_Back + 1;
            State.Rx_Next := (I + 1) mod Rx_Count;
            exit when Got;
         end;
      end loop;
   end Take_Rx;

   procedure Put_Tx
     (Table     : in out Tx_Table_T;
      Buffers   : in out Tx_Buffers_T;
      Addresses : Tx_Addresses_T;
      Descs     : Tx_Addresses_T;
      State     : in out Ring_State_T;
      Frame     : Buffer_T;
      Length    : Natural;
      Sent      : out Boolean)
   is
      C    : Counters_T renames State.Counters;
      I    : constant Tx_Index := State.Tx_Next;
      DES0 : constant Unsigned_32 := Table (I) (0);
   begin
      Sent := False;
      if Length not in Min_Frame .. Max_Frame then
         C.Tx_Refused := C.Tx_Refused + 1;
         return;
      elsif (DES0 and Own) /= 0 then
         C.Tx_Full := C.Tx_Full + 1;
         return;
      end if;
      --  the descriptor's last frame, as the DMA left it
      if (DES0 and Tx_ES) /= 0 then
         C.Tx_Errors := C.Tx_Errors + 1;
      end if;
      for B in 0 .. Length - 1 loop
         Buffers (I) (B) := Frame (B);
      end loop;
      Store_Tx (Table, I, Tx_Descriptor
                  (Addresses (I), Descs ((I + 1) mod Tx_Count), Length));
      State.Tx_Next := (I + 1) mod Tx_Count;
      C.Tx_Frames := C.Tx_Frames + 1;
      Sent := True;
   end Put_Tx;

end ESP32P4_EMAC_Ring;
