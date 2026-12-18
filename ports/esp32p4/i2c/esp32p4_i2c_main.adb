--  ETCS DMI
--  Copyright (C) 2026  Milan Redele
--
--  This program is free software: you can redistribute it and/or modify
--  it under the terms of the GNU General Public License as published by
--  the Free Software Foundation, either version 3 of the License, or
--  (at your option) any later version.
--
--  This program is distributed in the hope that it will be useful,
--  but WITHOUT ANY WARRANTY; without even the implied warranty of
--  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
--  GNU General Public License for more details.
--
--  You should have received a copy of the GNU General Public License
--  along with this program.  If not, see <https://www.gnu.org/licenses/>.

--  What answers on the kit's I2C bus, read only but for the panel's
--  power and backlight: the bus started at 100 kHz (ESP32P4_I2C), every
--  address 0x08 .. 0x77 addressed and those that acknowledge printed;
--  the codec ES8311 at 0x18 identified and one register of its written
--  and read back; the panel's microcontroller at 0x45 (its identifier,
--  size and version registers read, ESP32P4_Panel_Power's start
--  sequence written, the bus scanned again); the touch IC at 0x5D or
--  0x14 (its product identifier, its configuration with the resolution,
--  its status); the backlight on at a tenth for two seconds, off, read
--  back each time; then, the backlight on again, the touch polled every
--  17 ms for ten seconds, each report through GT9271_Report.Parse and
--  ESP32P4_Panel.To_DMI printed; the backlight off; idle. The lines on
--  UART0 start with "i2c:". The core's clock first (ESP32P4_CPU_Clock)
--  and the box's clock (ESP32P4_Clock); the waits by ESP32P4_Delay on
--  the box's clock, five of 100 ms printed at the start.

with Interfaces;          use Interfaces;
with ESP32P4_Board;       use ESP32P4_Board;
with ESP32P4_Clock;
with ESP32P4_CPU_Clock;
with ESP32P4_Delay;       use ESP32P4_Delay;
with ESP32P4_I2C;         use ESP32P4_I2C;
with ESP32P4_I2C_Plan;    use ESP32P4_I2C_Plan;
with ESP32P4_Panel;
with ESP32P4_Panel_Power; use ESP32P4_Panel_Power;
with GT9271_Report;
with Mem_C;
pragma Unreferenced (Mem_C);  --  memcpy and memset, ahead of the runtime's

procedure ESP32P4_I2C_Main is

   Codec_Address : constant := 16#18#;
   Backlight_Percent : constant := 10;
   Poll_Ms       : constant := 17;
   Poll_Seconds  : constant := 10;

   Found  : array (Address_T) of Boolean := (others => False);
   Result : Result_T;
   None   : constant Byte_Array (1 .. 0) := (others => 0);

   Line : String (1 .. 600);
   Last : Natural := 0;

   procedure Add (S : String) is
      N : constant Natural := Natural'Min (S'Length, Line'Last - Last);
   begin
      Line (Last + 1 .. Last + N) := S (S'First .. S'First + N - 1);
      Last := Last + N;
   end Add;

   procedure Flush is
   begin
      Put_Line ("i2c: " & Line (1 .. Last));
      Last := 0;
   end Flush;

   function H2 (B : Unsigned_8) return String is
      Digits_16 : constant String := "0123456789abcdef";
   begin
      return "0x" & Digits_16 (Natural (B / 16) + 1)
        & Digits_16 (Natural (B mod 16) + 1);
   end H2;

   function Dec (N : Natural) return String is (Image (Unsigned_64 (N)));

   function Name (R : Result_T) return String is
     (case R is
         when OK               => "ok",
         when No_Acknowledge   => "no acknowledge",
         when ESP32P4_I2C.Time_Out => "time-out",
         when Arbitration_Lost => "arbitration lost",
         when Bus_Busy         => "bus busy",
         when Hung             => "hung",
         when Short_Read       => "short read",
         when Not_Started      => "not started",
         when Bad_Length       => "bad length");

   procedure Add_Bytes (Data : Byte_Array) is
   begin
      for B of Data loop
         Add (" " & H2 (B));
      end loop;
   end Add_Bytes;

   procedure Add_Result (R : Result_T) is
   begin
      if R /= OK then
         Add (" (" & Name (R) & ", int_raw " & Hex (Last_Interrupts)
              & ", sr " & Hex (Last_Status) & ")");
      end if;
   end Add_Result;

   procedure Scan (Label : String) is
      Count : Natural := 0;
      R     : Result_T;
   begin
      Add (Label & " 0x08..0x77:");
      for A in Address_T range 16#08# .. 16#77# loop
         Write (A, None, R);
         Found (A) := R = OK;
         if R = OK then
            Count := Count + 1;
            Add (" " & H2 (A));
         elsif R /= No_Acknowledge then
            Add (" " & H2 (A) & "?" & Name (R));
         end if;
      end loop;
      Add (" (" & Dec (Count) & " answered)");
      Flush;
   end Scan;

   --  the panel's microcontroller: a register as a write of its number,
   --  a wait, a read of one byte (ESP32P4_Panel_Power, RPI-REG)
   procedure Panel_Read (Reg : Unsigned_8; Value : out Unsigned_8;
                         R : out Result_T) is
      One : Byte_Array (0 .. 0);
   begin
      Value := 0;
      Write (ESP32P4_Panel_Power.Address, (0 => Reg), R);
      if R = OK then
         Wait_Ms (Read_Wait_Ms);
         Read (ESP32P4_Panel_Power.Address, One, R);
         Value := One (0);
      end if;
   end Panel_Read;

   procedure Panel_Write (Reg, Value : Unsigned_8; R : out Result_T) is
   begin
      Write (ESP32P4_Panel_Power.Address, (Reg, Value), R);
   end Panel_Write;

   procedure Panel_Lines (Lines : Unsigned_16; R : out Result_T) is
   begin
      Panel_Write (Reg_TP, TP_Byte (Lines), R);
      if R = OK then
         Panel_Write (Reg_LCD, LCD_Byte (Lines), R);
      end if;
   end Panel_Lines;

   procedure Show_Panel_Register (Label : String; Reg : Unsigned_8) is
      V : Unsigned_8;
      R : Result_T;
   begin
      Panel_Read (Reg, V, R);
      Add (" " & Label & " " & H2 (V));
      Add_Result (R);
   end Show_Panel_Register;

   procedure Backlight (Percent : Natural; Lines : Unsigned_16) is
      R : Result_T;
   begin
      Panel_Lines (Lines, R);
      if R = OK then
         Panel_Write (Reg_PWM, PWM_Byte (Percent), R);
      end if;
      Add ("backlight " & Dec (Percent) & " % (0x96 := "
           & H2 (PWM_Byte (Percent)) & ", 0x95 := " & H2 (LCD_Byte (Lines))
           & "):");
      Add_Result (R);
      Show_Panel_Register ("read back 0x96", Reg_PWM);
      Show_Panel_Register ("0x95", Reg_LCD);
      Flush;
   end Backlight;

   Touch   : Address_T := 0;
   Has_Touch : Boolean := False;

   procedure Codec is
      Id   : Byte_Array (0 .. 2) := (others => 0);
      Was, Back, After : Byte_Array (0 .. 0);
      Probe_Reg : constant Unsigned_8 := 16#17#;
      Probe     : constant Unsigned_8 := 16#5A#;
      R    : Result_T;
   begin
      --  one register a transaction: on the chip a read of three from
      --  0xFD gave 0x83 0xff 0xff (2026-12-18), the codec does not step
      --  its register's number on a read
      for K in Id'Range loop
         Write_Read (Codec_Address, (0 => 16#FD# + Unsigned_8 (K)),
                     Id (K .. K), R);
         exit when R /= OK;
      end loop;
      Add ("codec " & H2 (Codec_Address)
           & " chip id 1, 2 and version (0xfd, 0xfe, 0xff):");
      Add_Bytes (Id);
      Add_Result (R);
      Flush;
      Write_Read (Codec_Address, (0 => Probe_Reg), Was, R);
      if R = OK then
         Write (Codec_Address, (Probe_Reg, Probe), R);
      end if;
      if R = OK then
         Write_Read (Codec_Address, (0 => Probe_Reg), Back, R);
      end if;
      if R = OK then
         Write (Codec_Address, (Probe_Reg, Was (0)), R);
      end if;
      if R = OK then
         Write_Read (Codec_Address, (0 => Probe_Reg), After, R);
      end if;
      --  the bus's rate seen from the core: a write of one byte and a
      --  read of 32 after a repeated start are 315 bit times on the
      --  wire (35 bytes of 9 bits; the starts and the stop's few aside)
      declare
         Many  : Byte_Array (0 .. 31);
         Begun : constant Unsigned_64 := Cycles;
         Took  : Unsigned_64;
         Rr    : Result_T;
      begin
         Write_Read (Codec_Address, (0 => 16#00#), Many, Rr);
         Took := Cycles - Begun;
         Add ("a write of 1 and a read of 32 bytes took " & Image (Took)
              & " cycles = " & Image (Took / (Core_Hz / 1_000_000))
              & " us at the core's " & Image (Core_Hz / 1_000_000)
              & " MHz: about " & Image (315 * Core_Hz / 1000
                                        / Unsigned_64'Max (Took, 1))
              & " kbit/s");
         Add_Result (Rr);
         Flush;
      end;
      Add ("codec register " & H2 (Probe_Reg) & " was " & H2 (Was (0))
           & ", wrote " & H2 (Probe) & ", read " & H2 (Back (0))
           & ", restored " & H2 (After (0)));
      Add_Result (R);
      if R = OK and then Back (0) = Probe and then After (0) = Was (0) then
         Add (": written and read back");
      end if;
      Flush;
   end Codec;

   procedure Identify_Touch is
      Id     : Byte_Array (0 .. GT9271_Report.Product_Id_Size - 1);
      Config : Byte_Array (0 .. GT9271_Report.Config_Size - 1);
      Status : Byte_Array (0 .. 0);
      C      : GT9271_Report.Config_T;
      R      : Result_T;
   begin
      Has_Touch := True;
      if Found (16#5D#) then
         Touch := 16#5D#;
      elsif Found (16#14#) then
         Touch := 16#14#;
      else
         Has_Touch := False;
         Add ("no touch IC at 0x5d or 0x14");
         Flush;
         return;
      end if;
      Write_Read (Touch, (16#81#, 16#40#), Id, R);
      Add ("touch " & H2 (Touch) & " product id """);
      for K in 0 .. 3 loop
         if Id (K) in 16#20# .. 16#7E# then
            Add ((1 => Character'Val (Id (K))));
         else
            Add ("\" & H2 (Id (K)));
         end if;
      end loop;
      Add (""" firmware " & H2 (Id (5)) & H2 (Id (4)) (3 .. 4) & ":");
      Add_Bytes (Id);
      Add_Result (R);
      Flush;
      Write_Read (Touch, (16#80#, 16#47#), Config, R);
      C := GT9271_Report.Parse_Config (GT9271_Report.Byte_Array (Config));
      Add ("touch config version " & H2 (C.Version) & " resolution "
           & Dec (C.X_Max) & " x " & Dec (C.Y_Max) & ", points "
           & Dec (C.Max_Points) & ", switch " & H2 (C.Switch_1) & ":");
      Add_Bytes (Config);
      Add_Result (R);
      Flush;
      Write_Read (Touch, (16#81#, 16#4E#), Status, R);
      Add ("touch status " & H2 (Status (0)));
      Add_Result (R);
      if R = OK and then (Status (0) and 16#80#) = 0 then
         Add (": no report ready");
      end if;
      Flush;
   end Identify_Touch;

   Reports, Empty_Reports, Failures : Natural := 0;

   --  one poll: the status; when ready, its points (four at most a
   --  transaction), the report parsed and printed, the status cleared
   procedure Poll_Touch is
      Status : Byte_Array (0 .. 0);
      Buffer : Byte_Array
        (0 .. GT9271_Report.Max_Points * GT9271_Report.Point_Size) :=
        (others => 0);
      Told, Done, Part : Natural;
      Rep    : GT9271_Report.Report_T;
      P      : ESP32P4_Panel.Point_T;
      R      : Result_T;
   begin
      Write_Read (Touch, (16#81#, 16#4E#), Status, R);
      if R /= OK then
         Failures := Failures + 1;
         return;
      end if;
      if (Status (0) and 16#80#) = 0 then
         return;
      end if;
      Buffer (0) := Status (0);
      Told := Natural'Min (Natural (Status (0) and 16#0F#),
                           GT9271_Report.Max_Points);
      Done := 0;
      while Done < Told and then R = OK loop
         Part := Natural'Min (4, Told - Done);
         declare
            Reg : constant Natural := GT9271_Report.Status_Register + 1
                                        + Done * GT9271_Report.Point_Size;
            Got : Byte_Array (0 .. Part * GT9271_Report.Point_Size - 1);
         begin
            Write_Read (Touch, (Unsigned_8 (Reg / 256),
                                Unsigned_8 (Reg mod 256)), Got, R);
            Buffer (1 + Done * GT9271_Report.Point_Size ..
                      (Done + Part) * GT9271_Report.Point_Size) := Got;
         end;
         Done := Done + Part;
      end loop;
      Write (Touch, (16#81#, 16#4E#, 0), R);
      Rep := GT9271_Report.Parse
        (GT9271_Report.Byte_Array
           (Buffer (0 .. Done * GT9271_Report.Point_Size)));
      if Rep.Count = 0 then
         Empty_Reports := Empty_Reports + 1;
         return;
      end if;
      Reports := Reports + 1;
      Add ("touch report, status " & H2 (Status (0)) & ", "
           & Dec (Rep.Count) & " point(s):");
      for K in 1 .. Rep.Count loop
         P := ESP32P4_Panel.To_DMI
           (ESP32P4_Panel.Default_Placement,
            Rep.Points (K).X, Rep.Points (K).Y);
         Add (" id " & Dec (Rep.Points (K).Id) & " x "
              & Dec (Rep.Points (K).X) & " y " & Dec (Rep.Points (K).Y)
              & " size " & Dec (Rep.Points (K).Size) & " -> DMI ");
         if P.Inside then
            Add ("(" & Dec (P.X) & ", " & Dec (P.Y) & ")");
         else
            Add ("outside");
         end if;
      end loop;
      Flush;
   end Poll_Touch;

   procedure Touch_Phase is
      Next : Unsigned_64 := ESP32P4_Clock.Milliseconds;
      Polls : constant Natural := Poll_Seconds * 1000 / Poll_Ms;
   begin
      Add ("polling the touch every " & Dec (Poll_Ms) & " ms for "
           & Dec (Poll_Seconds) & " s");
      Flush;
      for N in 1 .. Polls loop
         Poll_Touch;
         Next := Next + Poll_Ms;
         while ESP32P4_Clock.Milliseconds < Next loop
            null;
         end loop;
      end loop;
      Add ("touch polled " & Dec (Polls) & " times: " & Dec (Reports)
           & " report(s) with points, " & Dec (Empty_Reports)
           & " without, " & Dec (Failures) & " failed read(s)");
      Flush;
   end Touch_Phase;

   T : Timing_T;
   R : Result_T;
   Lines : Unsigned_16;
begin
   Stop_Boot_Watchdogs;
   ESP32P4_CPU_Clock.Start;
   Put_Line (ESP32P4_CPU_Clock.Report);
   ESP32P4_Clock.Start;
   Put_Line ("etcs-dmi esp32p4: i2c, the core at "
             & Image (Core_Hz / 1_000_000) & " MHz by the "
             & ESP32P4_Clock.Source);
   --  the waits by the box's clock: five of 100 ms, each line stamped
   --  by the reader on the PC (board.sh --times)
   for N in 1 .. 5 loop
      declare
         Begun : constant Unsigned_64 := Cycles;
      begin
         Wait_Ms (100);
         Put_Line ("i2c: a wait of 100 ms took " & Image (Cycles - Begun)
                   & " cycles");
      end;
   end loop;
   Start (100_000, Result);
   T := ESP32P4_I2C.Timing;
   Add ("started: I2C0 from XTAL_CLK " & Dec (Crystal_Hz) & " Hz / "
        & Dec (T.Div_Num + 1) & " = I2C_SCLK " & Dec (T.Sclk_Hz)
        & " Hz, SCL " & Dec (Bus_Hz (T)) & " Hz, "
        & Dec (Slowest_Hz (T)) & " with the whole rise (low "
        & Dec (T.Low_Period)
        & ", high " & Dec (T.High_Period) & ", wait " & Dec (T.Wait_High)
        & ", filter " & Dec (T.Filter) & ", time-out " & Dec (T.Time_Out)
        & "): " & Name (Result));
   Flush;
   if Result /= OK then
      Idle;
   end if;

   Scan ("scan");
   if Found (Codec_Address) then
      Codec;
   else
      Add ("no codec at 0x18");
      Flush;
   end if;

   if Found (ESP32P4_Panel_Power.Address) then
      Add ("panel 0x45:");
      Show_Panel_Register ("id (0x98)", Reg_ID);
      Show_Panel_Register ("size (0x97)", Reg_Size);
      Show_Panel_Register ("version (0x99)", Reg_Version);
      Show_Panel_Register ("tp (0x94)", Reg_TP);
      Show_Panel_Register ("lcd (0x95)", Reg_LCD);
      Show_Panel_Register ("pwm (0x96)", Reg_PWM);
      Flush;
      Add ("panel start sequence:");
      for S of Start_Sequence loop
         Panel_Lines (S.Lines, R);
         Add (" " & H2 (TP_Byte (S.Lines)) & H2 (LCD_Byte (S.Lines)) (3 .. 4)
              & " " & Dec (S.Wait_Ms) & " ms");
         Add_Result (R);
         Wait_Ms (S.Wait_Ms);
      end loop;
      Add (";");
      Show_Panel_Register ("read back tp", Reg_TP);
      Show_Panel_Register ("lcd", Reg_LCD);
      Flush;
      Scan ("scan after the panel's start");
   else
      Add ("no panel microcontroller at 0x45: the panel is not attached");
      Flush;
   end if;

   Identify_Touch;

   if Found (ESP32P4_Panel_Power.Address) then
      Lines := Start_Sequence (Start_Sequence'Last).Lines;
      Backlight (Backlight_Percent, Lit);
      Wait_Ms (2000);
      Backlight (0, Lines);
      Wait_Ms (500);
      Backlight (Backlight_Percent, Lit);
      Add ("the backlight lit at " & Dec (Backlight_Percent)
           & " % for the touch's " & Dec (Poll_Seconds) & " s");
      Flush;
   end if;

   if Has_Touch then
      Touch_Phase;
   elsif Found (ESP32P4_Panel_Power.Address) then
      Wait_Ms (Poll_Seconds * 1000);
   end if;

   if Found (ESP32P4_Panel_Power.Address) then
      Backlight (0, Start_Sequence (Start_Sequence'Last).Lines);
   end if;
   Put_Line ("i2c: done");
   Idle;
end ESP32P4_I2C_Main;
