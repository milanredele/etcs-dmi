--  ETCS on-board (EVC)
--  The juridical recording in the message format of SUBSET-027 4.2
--  (EVC_JRU_Messages, EVC_Outbox.Put_JRU / Flush_JRU): the header and
--  every message of an event of the on-board, encoded and read back;
--  the header the on-board captures with the UTC time.
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

package EVC_Test_JRU is

   procedure Scenario_JRU_Format;
   procedure Scenario_JRU_On_Board;
   procedure Scenario_JRU_Entry_Type;
   procedure Scenario_JRU_To_RBC;
   procedure Scenario_JRU_Track_Conditions;
   procedure Scenario_JRU_General;
   procedure Scenario_JRU_Train_Data;
   procedure Scenario_JRU_Driver_Choices;
   procedure Scenario_JRU_Commands;
   procedure Scenario_JRU_LSSMA;
   procedure Scenario_JRU_Failure;
   procedure Scenario_JRU_Failure_Kept;
   procedure Scenario_JRU_Brake_Status;
   procedure Scenario_JRU_Symbols;
   procedure Scenario_JRU_Sound_Status;
   procedure Scenario_JRU_Traction_Status;
   procedure Scenario_JRU_Failure_Complete;
   procedure Scenario_JRU_Failure_Events;
   procedure Scenario_JRU_Held_Header;
   procedure Scenario_JRU_Failure_Room;
   procedure Scenario_JRU_Held_Many;
   procedure Scenario_JRU_Power_Up_Brake;

   --  Put_Bits, Get_Bits and Copy_Bits against the bit-by-bit routines
   --  they replaced, kept here as the specification: random positions,
   --  widths, values and buffers, reads beyond the end included
   procedure Scenario_JRU_Bits_Equal;

end EVC_Test_JRU;
