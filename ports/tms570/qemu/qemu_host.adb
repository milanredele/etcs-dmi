with System.Storage_Elements;

package body Qemu_Host is

   use Ada.Streams;
   use Interfaces;

   SYS_OPEN   : constant := 16#01#;
   SYS_CLOSE  : constant := 16#02#;
   SYS_WRITE0 : constant := 16#04#;
   SYS_WRITE  : constant := 16#05#;
   SYS_READ   : constant := 16#06#;
   Mode_RB    : constant := 1;
   Mode_WB    : constant := 5;

   type Block_T is array (1 .. 3) of Unsigned_32;

   function Semihost (Op : Unsigned_32; Arg : System.Address)
                      return Integer_32
     with Import, Convention => C, External_Name => "qemu_semihost";

   procedure Qemu_Exit (Status : Unsigned_32)
     with Import, Convention => C, External_Name => "qemu_exit",
          No_Return;

   function Qemu_Stack_Used return Unsigned_32
     with Import, Convention => C, External_Name => "qemu_stack_used";

   procedure Qemu_Stack_Refill
     with Import, Convention => C, External_Name => "qemu_stack_refill";

   function Qemu_Cycles_Start return Unsigned_32
     with Import, Convention => C, External_Name => "qemu_cycles_start";

   function Qemu_Cycles return Unsigned_32
     with Import, Convention => C, External_Name => "qemu_cycles";

   --  The runtime's last chance handler (an exception with no handler)
   procedure Last_Chance (Msg : System.Address; Line : Integer)
     with Export, Convention => C,
          External_Name => "__gnat_last_chance_handler", No_Return;

   Handle : Integer_32 := -1;
   Input  : Integer_32 := -1;

   function Addr (A : System.Address) return Unsigned_32 is
     (Unsigned_32 (System.Storage_Elements.To_Integer (A)));

   procedure Create (Name : String; OK : out Boolean) is
      Z : aliased constant String := Name & ASCII.NUL;
      B : aliased constant Block_T :=
        (Addr (Z'Address), Mode_WB, Unsigned_32 (Name'Length));
   begin
      Handle := Semihost (SYS_OPEN, B'Address);
      OK := Handle /= -1;
   end Create;

   procedure Write (Data : Stream_Element_Array) is
   begin
      Write_At (Data'Address, Natural (Data'Length));
   end Write;

   procedure Write_At (Addr : System.Address; Length : Natural) is
      B : aliased Block_T;
      Ignore : Integer_32;
   begin
      if Handle /= -1 and then Length > 0 then
         B := (Unsigned_32 (Handle), Qemu_Host.Addr (Addr),
               Unsigned_32 (Length));
         Ignore := Semihost (SYS_WRITE, B'Address);
      end if;
   end Write_At;

   procedure Open_Input (Name : String; OK : out Boolean) is
      Z : aliased constant String := Name & ASCII.NUL;
      B : aliased constant Block_T :=
        (Addr (Z'Address), Mode_RB, Unsigned_32 (Name'Length));
   begin
      Input := Semihost (SYS_OPEN, B'Address);
      OK := Input /= -1;
   end Open_Input;

   procedure Read_At (Addr : System.Address; Length : Natural;
                      Got : out Natural) is
      B : aliased Block_T;
      Left : Integer_32;
   begin
      Got := 0;
      if Input /= -1 and then Length > 0 then
         B := (Unsigned_32 (Input), Qemu_Host.Addr (Addr),
               Unsigned_32 (Length));
         --  SYS_READ answers the bytes not read
         Left := Semihost (SYS_READ, B'Address);
         if Left in 0 .. Integer_32 (Length) then
            Got := Length - Natural (Left);
         end if;
      end if;
   end Read_At;

   procedure Put_Line (Text : String) is
      Z : aliased constant String := Text & ASCII.LF & ASCII.NUL;
      Ignore : Integer_32;
   begin
      Ignore := Semihost (SYS_WRITE0, Z'Address);
   end Put_Line;

   procedure Finish (Status : Natural) is
      B : aliased Block_T;
      Ignore : Integer_32;
   begin
      if Handle /= -1 then
         B := (Unsigned_32 (Handle), 0, 0);
         Ignore := Semihost (SYS_CLOSE, B'Address);
         Handle := -1;
      end if;
      Qemu_Exit (Unsigned_32 (Status));
   end Finish;

   function Stack_Used return Natural is (Natural (Qemu_Stack_Used));

   procedure Refill_Stack is
   begin
      Qemu_Stack_Refill;
   end Refill_Stack;

   function Start_Cycles return Boolean is (Qemu_Cycles_Start = 1);

   function Cycles return Unsigned_32 is (Qemu_Cycles);

   procedure Last_Chance (Msg : System.Address; Line : Integer) is
      Ignore : Integer_32;
   begin
      Ignore := Semihost (SYS_WRITE0, Msg);
      Put_Line (": exception at line" & Integer'Image (Line));
      Qemu_Exit (3);
   end Last_Chance;

end Qemu_Host;
