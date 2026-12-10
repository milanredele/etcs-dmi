--  ETCS DMI
--  WebAssembly host interface of the DMI. The browser page owns time and
--  the wire: it copies received bytes into the receive buffer and calls
--  Receive, advances the DMI with Tick, asks for a Render and reads the
--  frame buffer in place; driver actions and sounds are collected with
--  Transmit. Nothing here knows about sockets or the EVC.

with Interfaces; use Interfaces;
with System;

package DMI_Wasm is

   -- Power-up state
   procedure Initialise
     with Export, Convention => C, Link_Name => "dmi_initialise";

   -- Receive path: the host writes up to Rx_Capacity bytes at Rx_Buffer
   -- and calls Receive with the count; complete protocol frames are
   -- applied, partial ones wait for the rest
   function Rx_Buffer return System.Address
     with Export, Convention => C, Link_Name => "dmi_rx_buffer";
   function Rx_Capacity return Unsigned_32
     with Export, Convention => C, Link_Name => "dmi_rx_capacity";
   procedure Receive (Length : Unsigned_32)
     with Export, Convention => C, Link_Name => "dmi_receive";

   -- Advance time dependent behaviour (flashing, buttons, EVC link
   -- supervision) by Dt_Ms milliseconds
   procedure Tick (Dt_Ms : Unsigned_32)
     with Export, Convention => C, Link_Name => "dmi_tick";

   -- Draw the screen into the frame buffer: Frame_Width * Frame_Height
   -- colour indices, row major, one byte each, at Frame_Address
   procedure Render
     with Export, Convention => C, Link_Name => "dmi_render";
   function Frame_Address return System.Address
     with Export, Convention => C, Link_Name => "dmi_frame";
   function Frame_Width return Unsigned_32
     with Export, Convention => C, Link_Name => "dmi_frame_width";
   function Frame_Height return Unsigned_32
     with Export, Convention => C, Link_Name => "dmi_frame_height";

   -- Transmit path: Transmit fills Tx_Buffer with the pending outbound
   -- protocol frames (driver actions and data for the EVC, sounds for
   -- the display unit) and returns the byte count
   function Tx_Buffer return System.Address
     with Export, Convention => C, Link_Name => "dmi_tx_buffer";
   function Transmit return Unsigned_32
     with Export, Convention => C, Link_Name => "dmi_transmit";

   -- Containment: the wasm runtime cannot propagate exceptions, a raise
   -- inside the DMI traps. The host catches the trap, calls Enter_Failure
   -- and renders once more to get the failure picture (8.2.3.1.2.1).
   procedure Enter_Failure
     with Export, Convention => C, Link_Name => "dmi_enter_failure";
   function Failed return Integer_32
     with Export, Convention => C, Link_Name => "dmi_failed";

   -- 1 while the EVC is considered failed (silent beyond the timeout)
   function Link_Lost return Integer_32
     with Export, Convention => C, Link_Name => "dmi_link_lost";

   -- The sub-level window currently on top of the stack (DMI_Windows,
   -- chapters 10 and 11): DMI_Windows.Window_ID_T'Pos, -1 when none is
   -- open (the default window). Read only, for a test harness that
   -- wants to assert the window a touch was meant to reach instead of
   -- trusting its coordinates blindly (test/wasm/screenshots.js); no
   -- behaviour of the DMI itself depends on this export.
   function Window_Top return Integer_32
     with Export, Convention => C, Link_Name => "dmi_window_top";


   -- The link to the on-board (DMI_Link_Frame), the page's wire: Link_Receive
   -- takes Length bytes of the wire at Rx_Buffer (link frames, in any
   -- pieces); Link_Wrap puts the whole protocol frames of Length bytes at
   -- Rx_Buffer as link frames at Link_Tx_Buffer and returns their byte
   -- count; Link_Count the receiving end's counter Kind: 0 taken,
   -- 1 corrupted, 2 malformed, 3 oversized, 4 foreign, 5 stale, 6 lost,
   -- 7 gaps, 8 restarts
   procedure Link_Receive (Length : Unsigned_32)
     with Export, Convention => C, Link_Name => "dmi_link_receive";
   function Link_Wrap (Length : Unsigned_32) return Unsigned_32
     with Export, Convention => C, Link_Name => "dmi_link_wrap";
   function Link_Tx_Buffer return System.Address
     with Export, Convention => C, Link_Name => "dmi_link_tx_buffer";
   function Link_Count (Kind : Unsigned_32) return Unsigned_32
     with Export, Convention => C, Link_Name => "dmi_link_count";

end DMI_Wasm;
