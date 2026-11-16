--  ETCS on-board (EVC)
--  The air gap data of the older system versions (SUBSET-026 6.6.3,
--  6.6.5): what a telegram or a radio message of system version X = 1
--  or X = 2 carries is used as if it had been elaborated by the current
--  chapters 7 and 8 (6.6.3.1.2, 6.6.5.1.2).
--
--  The language reads a packet by the layout its sender's version gives
--  it (ETCS_Catalogue.Layout). This unit says which of those layouts the
--  readers of the stored information take: the current one, and an older
--  one once its translation into the packet of the current version is
--  here. A message that carries a packet in an older layout that is not
--  translated cannot be used in part: the whole message is rejected
--  (3.17.3.5 b), 3.16.1.1), by the units that receive it.
--
--  No state: functions of a layout and of the bits received.

with ETCS_Catalogue;

package EVC_Air_Gap
  with SPARK_Mode => On
is

   use type ETCS_Catalogue.Layout_T;

   --  Whether a packet received in the layout L reaches its readers as
   --  the packet of the current version: the current layout itself; an
   --  older layout when its translation is built (none yet)
   function Translated (L : ETCS_Catalogue.Layout_T) return Boolean is
     (L = ETCS_Catalogue.Current);

end EVC_Air_Gap;
