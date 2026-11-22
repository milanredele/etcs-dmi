--  ETCS on-board (EVC)
--  The Euroloop: the loop message on the LTM port (EVC_Ports), its
--  parser (ETCS_Loop_Message), its store (EVC_Received) and its juridical
--  record (SUBSET-027 4.2.4.7, EVC_Core.Inputs.Read_Loop_Messages).

package EVC_Test_Loop is

   --  8.4.3.1, SUBSET-027 4.2.4.7, 3.17.3.6 b), c), 3.17.3.11 a),
   --  3.16.1.4: a loop message of 3.0 recorded whole and held for its
   --  cycle with its header, also with Q_MEDIA 0 or Q_UPDOWN 0 (B6084);
   --  one of 4.0 recorded, not held, no reaction; an unknown packet of
   --  3.1 passed over, of 3.0 the message not held; a packet a loop does
   --  not send, a truncated message, no packet 255 refused; a length the
   --  port refuses not recorded; a message of 2.0 with a packet in its
   --  translated older layout held
   procedure Scenario_Loop_Message;

end EVC_Test_Loop;
