with Interfaces;               use Interfaces;
with System;
with System.Machine_Code;

package body ESP32P4_Board is

   --  TRM Table 9.3-2: the peripherals' base addresses
   UART0_Base : constant := 16#500C_A000#;
   TIMG0_Base : constant := 16#500C_2000#;
   LP_WDT_Base : constant := 16#5011_6000#;

   --  The key that opens a watchdog's registers (TRM 19.2.2.3)
   WDT_Key : constant Unsigned_32 := 16#50D8_3AA1#;

   --  UART_FIFO_REG: a byte written is queued for sending (the manual
   --  names the field read-only; Espressif's own driver writes it so)
   UART0_FIFO : Unsigned_32
     with Import, Volatile, Address => System'To_Address (UART0_Base);

   --  UART_STATUS_REG: UART_TXFIFO_CNT in bits 23:16
   UART0_Status : Unsigned_32
     with Import, Volatile,
          Address => System'To_Address (UART0_Base + 16#1C#);

   --  TIMG_WDTCONFIG0_REG and TIMG_WDTWPROTECT_REG of timer group 0
   MWDT0_Config0 : Unsigned_32
     with Import, Volatile,
          Address => System'To_Address (TIMG0_Base + 16#48#);
   MWDT0_Protect : Unsigned_32
     with Import, Volatile,
          Address => System'To_Address (TIMG0_Base + 16#64#);

   --  RTC_WDT_CONFIG0_REG, RTC_WDT_WPROTECT_REG, RTC_WDT_SWD_CONFIG_REG,
   --  RTC_WDT_SWD_WPROTECT_REG of the LP watchdog
   RWDT_Config0 : Unsigned_32
     with Import, Volatile, Address => System'To_Address (LP_WDT_Base);
   RWDT_Protect : Unsigned_32
     with Import, Volatile,
          Address => System'To_Address (LP_WDT_Base + 16#18#);
   SWD_Config : Unsigned_32
     with Import, Volatile,
          Address => System'To_Address (LP_WDT_Base + 16#1C#);
   SWD_Protect : Unsigned_32
     with Import, Volatile,
          Address => System'To_Address (LP_WDT_Base + 16#20#);

   WDT_Enable          : constant Unsigned_32 := 2**31;
   MWDT_Flashboot      : constant Unsigned_32 := 2**14;
   MWDT_Conf_Update    : constant Unsigned_32 := 2**22;
   RWDT_Flashboot      : constant Unsigned_32 := 2**12;
   SWD_Auto_Feed       : constant Unsigned_32 := 2**18;

   --  A margin below the 128 bytes of the transmit FIFO (its depth from
   --  memory, not from the manual)
   FIFO_Room : constant Unsigned_32 := 120;

   procedure Stop_Boot_Watchdogs is
   begin
      MWDT0_Protect := WDT_Key;
      MWDT0_Config0 := MWDT0_Config0
                         and not (WDT_Enable or MWDT_Flashboot);
      MWDT0_Config0 := MWDT0_Config0 or MWDT_Conf_Update;
      MWDT0_Protect := 0;

      RWDT_Protect := WDT_Key;
      RWDT_Config0 := RWDT_Config0 and not (WDT_Enable or RWDT_Flashboot);
      RWDT_Protect := 0;

      SWD_Protect := WDT_Key;
      SWD_Config := SWD_Config or SWD_Auto_Feed;
      SWD_Protect := 0;
   end Stop_Boot_Watchdogs;

   procedure Put (Text : String) is
   begin
      for C of Text loop
         while Shift_Right (UART0_Status, 16) mod 2**8 >= FIFO_Room loop
            null;
         end loop;
         UART0_FIFO := Character'Pos (C);
      end loop;
   end Put;

   --  The text and the line's end put apart: no frame of dynamic size
   procedure Put_Line (Text : String) is
      CR_LF : constant String := (ASCII.CR, ASCII.LF);
   begin
      Put (Text);
      Put (CR_LF);
   end Put_Line;

   function Hex (Value : Unsigned_32) return String is
      Digits_Of : constant String := "0123456789abcdef";
      S : String (1 .. 10) := "0x00000000";
      V : Unsigned_32 := Value;
   begin
      for I in reverse 3 .. 10 loop
         S (I) := Digits_Of (Natural (V mod 16) + 1);
         V := V / 16;
      end loop;
      return S;
   end Hex;

   function Image (Value : Unsigned_64) return String is
      S : String (1 .. 20);
      F : Natural := S'Last + 1;
      V : Unsigned_64 := Value;
   begin
      loop
         F := F - 1;
         S (F) := Character'Val (Character'Pos ('0') + Natural (V mod 10));
         V := V / 10;
         exit when V = 0;
      end loop;
      return S (F .. S'Last);
   end Image;

   ROM_SP : Unsigned_32
     with Import, Volatile, External_Name => "esp32p4_rom_sp";

   function ROM_Stack_Pointer return Unsigned_32 is (ROM_SP);

   procedure Idle is
   begin
      loop
         System.Machine_Code.Asm ("wfi", Volatile => True);
      end loop;
   end Idle;

   --  LP_SYSTEM_SYS_CTRL_REG ([TRM] Register 22.102, p. 1765; the LP
   --  System Registers at 0x5011_0000, Table 9.3-2): SYS_SW_RST bit 1
   --  (write only), FORCE_DOWNLOAD_BOOT bit 2 (kept 0: the ROM boots from
   --  the flash again)
   LP_System_Sys_Ctrl : Unsigned_32
     with Import, Volatile, Address => System'To_Address (16#5011_0008#);
   Sys_SW_Rst          : constant Unsigned_32 := 2**1;
   Force_Download_Boot : constant Unsigned_32 := 2**2;

   --  After the transmit FIFO is empty, the last character still in the
   --  shift register: 87 us at 115 200 bit/s; this many turns of an empty
   --  loop are at least 2 ms at 40 MHz and 0.25 ms at 320 MHz
   Drain_Turns : constant := 80_000;

   --  The polls of UART0's FIFO before the reset goes on without its
   --  last bytes: at least 25 ms at 320 MHz (a peripheral read takes
   --  several cycles), more than the 11 ms of a full FIFO at 115 200
   --  bit/s
   Drain_Polls : constant := 1_000_000;

   procedure Restart is
      pragma Suppress (All_Checks);
   begin
      for I in 1 .. Drain_Polls loop
         exit when Shift_Right (UART0_Status, 16) mod 2**8 = 0;
      end loop;
      for I in 1 .. Drain_Turns loop
         System.Machine_Code.Asm ("nop", Volatile => True);
      end loop;
      loop
         LP_System_Sys_Ctrl :=
           (LP_System_Sys_Ctrl and not Force_Download_Boot) or Sys_SW_Rst;
      end loop;
   end Restart;

   --  The runtime's last chance handler (an exception with no handler)
   procedure Last_Chance (Msg : System.Address; Line : Integer)
     with Export, Convention => C,
          External_Name => "__gnat_last_chance_handler", No_Return;

   --  The line is put in pieces and the number's digits from a buffer of
   --  fixed size: no secondary stack (a failed check of the secondary
   --  stack itself comes here) and no frame of dynamic size, so that the
   --  stack tool bounds the handler. Its checks are suppressed: a failed
   --  one would call the handler again.
   procedure Last_Chance (Msg : System.Address; Line : Integer) is
      pragma Suppress (All_Checks);
      --  the source file's name, a C string, at most 64 characters
      Name : String (1 .. 64)
        with Import, Address => Msg;
      Last  : Natural := 0;
      Digit : String (1 .. 10);
      First : Natural := Digit'Last + 1;
      Rest  : Unsigned_32 :=
        (if Line < 0 then -Unsigned_32'Mod (Line) else Unsigned_32'Mod (Line));
      CR_LF : constant String := (ASCII.CR, ASCII.LF);
   begin
      while Last < Name'Last and then Name (Last + 1) /= ASCII.NUL loop
         Last := Last + 1;
      end loop;
      loop
         First := First - 1;
         Digit (First) :=
           Character'Val (Character'Pos ('0') + Natural (Rest mod 10));
         Rest := Rest / 10;
         exit when Rest = 0;
      end loop;
      Put ("esp32p4: last chance handler: ");
      Put (Name (1 .. Last));
      Put (":");
      Put (Digit (First .. Digit'Last));
      Put (CR_LF);
      Put ("esp32p4: restart");
      Put (CR_LF);
      Restart;
   end Last_Chance;

   --  A core exception, entered from the start's vector (mtvec) on a
   --  fresh stack at the stack's top with mcause, mepc and mtval
   procedure Exception_Entry (Cause, PC, Value : Unsigned_32)
     with Export, Convention => C, External_Name => "esp32p4_trap",
          No_Return;

   --  The line put in pieces, the digits from a buffer of fixed size, no
   --  secondary stack and no call but Put's and Restart's, as the last
   --  chance handler's: the line, then the restart (the user's decision
   --  of 2026-12-18: a restart on every halt of the box, a trap included)
   procedure Exception_Entry (Cause, PC, Value : Unsigned_32) is
      pragma Suppress (All_Checks);
      Digits_Of : constant String := "0123456789abcdef";
      CR_LF     : constant String := (ASCII.CR, ASCII.LF);
      S         : String (1 .. 10) := "0x00000000";

      procedure Put_Hex (V : Unsigned_32) is
         R : Unsigned_32 := V;
      begin
         for I in reverse 3 .. 10 loop
            S (I) := Digits_Of (Natural (R mod 16) + 1);
            R := R / 16;
         end loop;
         Put (S);
      end Put_Hex;
   begin
      Put ("esp32p4: core exception, mcause ");
      Put_Hex (Cause);
      Put (" mepc ");
      Put_Hex (PC);
      Put (" mtval ");
      Put_Hex (Value);
      Put (CR_LF);
      Put ("esp32p4: restart");
      Put (CR_LF);
      Restart;
   end Exception_Entry;

end ESP32P4_Board;
