--  ETCS on-board on the bench, the board's side
--  The board's side linked as a program for the target, the measure of
--  its size (ports/bench/bench_board.gpr, ports/tms570/build.sh): the
--  on-board behind the joined board (Bench_Target), its reader a
--  receive buffer. The Ethernet driver that feeds it is not here: this
--  program is linked, not run.

with Bench_Target;
with Net_Box;
with Net_Wire;

procedure Bench_Board_Main is

   Rx : constant Net_Wire.Octets (1 .. 64) := (others => 0);
   Config : constant Net_Box.Config_T := (others => <>);

begin
   Bench_Target.Board.Start (Config, 1);
   loop
      Bench_Target.Board.Receive_Frame (Rx);
   end loop;
end Bench_Board_Main;
