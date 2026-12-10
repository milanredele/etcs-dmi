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

--  The loop of Net_Loop on the target under QEMU: one line, "net_qemu:"
--  and the result's image, then the exit status 0 when every payload
--  crossed and none was wrong
with Net_Loop;
with Qemu_Host;

procedure Net_Qemu is
   Result : Net_Loop.Result_T;
begin
   Net_Loop.Run (Result);
   Qemu_Host.Put_Line ("net_qemu: loop " & Net_Loop.Image (Result));
   Qemu_Host.Finish
     (if Result.Crossed = Net_Loop.Expected and then Result.Wrong = 0
      then 0 else 1);
end Net_Qemu;
