--  ETCS on-board on the bench, the board's side
--  Bench_Board on the target: implementation.

package body Bench_Target is

   --  no initial value: in .bss, not in the image of initialised data
   Tx : Net_Wire.Octets (1 .. 4_096)
     with Volatile;
   Tx_Used : Natural range 0 .. Tx'Length - 1 := 0;

   procedure Send_Frame (Frame : Net_Wire.Octets) is
   begin
      for B of Frame loop
         Tx (Tx_Used + 1) := B;
         Tx_Used := (Tx_Used + 1) mod Tx'Length;
      end loop;
   end Send_Frame;

end Bench_Target;
