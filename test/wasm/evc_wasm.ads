--  ETCS DMI test simulator
--  WebAssembly host interface of the EVC / track / train simulator. The
--  page steps the model and moves protocol frames between this module
--  and the DMI module through its simulated wire; the driver desk is
--  local to the simulator.

with Interfaces; use Interfaces;
with System;

package EVC_Wasm is

   -- Back to the start of the mission
   procedure Reset
     with Export, Convention => C, Link_Name => "evc_reset";

   -- Receive path (frames from the DMI): the host writes up to
   -- Rx_Capacity bytes at Rx_Buffer and calls Receive with the count
   function Rx_Buffer return System.Address
     with Export, Convention => C, Link_Name => "evc_rx_buffer";
   function Rx_Capacity return Unsigned_32
     with Export, Convention => C, Link_Name => "evc_rx_capacity";
   procedure Receive (Length : Unsigned_32)
     with Export, Convention => C, Link_Name => "evc_receive";

   -- Driver desk: traction/brake demand in -100 .. 100, automatic
   -- driving overrides the demand while enabled
   procedure Set_Desk (Demand : Integer_32; Auto_Drive : Integer_32)
     with Export, Convention => C, Link_Name => "evc_set_desk";

   -- Advance the simulation by Dt_Ms milliseconds; the messages for
   -- the DMI and the visualisation are queued for Transmit
   procedure Step (Dt_Ms : Unsigned_32)
     with Export, Convention => C, Link_Name => "evc_step";

   -- Transmit path: Transmit fills Tx_Buffer with the queued protocol
   -- frames and returns the byte count
   function Tx_Buffer return System.Address
     with Export, Convention => C, Link_Name => "evc_tx_buffer";
   function Transmit return Unsigned_32
     with Export, Convention => C, Link_Name => "evc_transmit";


   -- The link to the on-board (DMI_Link_Frame), the page's wire: Link_Receive
   -- takes Length bytes of the wire at Rx_Buffer (link frames, in any
   -- pieces); Link_Wrap puts the whole protocol frames of Length bytes at
   -- Rx_Buffer as link frames at Link_Tx_Buffer and returns their byte
   -- count; Link_Count the receiving end's counter Kind: 0 taken,
   -- 1 corrupted, 2 malformed, 3 oversized, 4 foreign, 5 stale, 6 lost,
   -- 7 gaps, 8 restarts
   procedure Link_Receive (Length : Unsigned_32)
     with Export, Convention => C, Link_Name => "evc_link_receive";
   function Link_Wrap (Length : Unsigned_32) return Unsigned_32
     with Export, Convention => C, Link_Name => "evc_link_wrap";
   function Link_Tx_Buffer return System.Address
     with Export, Convention => C, Link_Name => "evc_link_tx_buffer";
   function Link_Count (Kind : Unsigned_32) return Unsigned_32
     with Export, Convention => C, Link_Name => "evc_link_count";

end EVC_Wasm;
