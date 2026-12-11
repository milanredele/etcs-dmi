with System.Storage_Elements;

package body Target_Host is

   use Interfaces;

   SYS_OPEN   : constant := 16#01#;
   SYS_CLOSE  : constant := 16#02#;
   SYS_WRITE0 : constant := 16#04#;
   SYS_WRITE  : constant := 16#05#;
   Mode_WB    : constant := 5;

   type Block_T is array (1 .. 3) of Unsigned_32;

   function Semihost (Op : Unsigned_32; Arg : System.Address)
                      return Integer_32
     with Import, Convention => C, External_Name => "dmi_semihost";

   procedure Target_Exit (Status : Unsigned_32)
     with Import, Convention => C, External_Name => "dmi_exit",
          No_Return;

   procedure Counter_Start
     with Import, Convention => C, External_Name => "dmi_counter_start";

   function Counter_Value return Unsigned_64
     with Import, Convention => C, External_Name => "dmi_counter";

   procedure Spin_Loop (Count : Unsigned_32)
     with Import, Convention => C, External_Name => "dmi_spin";

   function Target_Stack_Used return Unsigned_32
     with Import, Convention => C, External_Name => "dmi_stack_used";

   --  The runtime's last chance handler (an exception with no handler)
   procedure Last_Chance (Msg : System.Address; Line : Integer)
     with Export, Convention => C,
          External_Name => "__gnat_last_chance_handler", No_Return;

   Handle : Integer_32 := -1;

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

   procedure Write_At (Addr : System.Address; Length : Natural) is
      B : aliased Block_T;
      Ignore : Integer_32;
   begin
      if Handle /= -1 and then Length > 0 then
         B := (Unsigned_32 (Handle), Target_Host.Addr (Addr),
               Unsigned_32 (Length));
         Ignore := Semihost (SYS_WRITE, B'Address);
      end if;
   end Write_At;

   procedure Put_Line (Text : String) is
      Z : aliased constant String := Text & ASCII.LF & ASCII.NUL;
      Ignore : Integer_32;
   begin
      Ignore := Semihost (SYS_WRITE0, Z'Address);
   end Put_Line;

   function Image (N : Unsigned_64) return String is
      Buffer : String (1 .. 20);
      First  : Positive := Buffer'Last;
      Rest   : Unsigned_64 := N;
   begin
      loop
         Buffer (First) := Character'Val (Character'Pos ('0') + Rest mod 10);
         Rest := Rest / 10;
         exit when Rest = 0;
         First := First - 1;
      end loop;
      return Buffer (First .. Buffer'Last);
   end Image;

   procedure Finish (Status : Natural) is
      H : aliased constant Unsigned_32 := Unsigned_32 (Handle);
      Ignore : Integer_32;
   begin
      if Handle /= -1 then
         Ignore := Semihost (SYS_CLOSE, H'Address);
      end if;
      Target_Exit (Unsigned_32 (Status));
   end Finish;

   procedure Start_Counter is
   begin
      Counter_Start;
   end Start_Counter;

   function Counter return Unsigned_64 is (Counter_Value);

   procedure Spin (Count : Unsigned_32) is
   begin
      Spin_Loop (Count);
   end Spin;

   function Stack_Used return Natural is (Natural (Target_Stack_Used));

   procedure Last_Chance (Msg : System.Address; Line : Integer) is
      pragma Unreferenced (Msg);
   begin
      Put_Line ("last chance handler, line"
                & Image (Unsigned_64 (abs Line)));
      Finish (3);
   end Last_Chance;

end Target_Host;
