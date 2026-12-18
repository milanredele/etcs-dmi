--  ETCS on-board (EVC): scenarios of a received movement authority that
--  would shorten the stored one on the paths into the stores that the
--  scenarios of the loop (EVC_Test_EOLM.Scenario_Loop_Room), the balise
--  group and the released set (EVC_Test_Profiles.Scenario_Store_Full)
--  leave: the message of a radio infill unit, an infill MA that cannot
--  be joined, a radio message released from the transition buffer. The
--  room of the profile stores is counted after the shortening's deletion
--  (3.8.5.1.5); a shortening left unstored brings the service brake, read
--  on the train interface's output, and at standstill the MA shortened
--  to the train (decision: the user, 2026-12-17)

package EVC_Test_Shortening is

   --  3.8.5.1.5, 3.9.3.14: a message 37 of a radio infill unit whose MA
   --  shortens the stored one and whose route suitability datum has room
   --  only after the deletion: taken, the same stores and EOA as when it
   --  fits at once; with no room after the deletion: refused with the
   --  service brake; an extending one without room: ignored, no brake, no
   --  report (the radio infill unit is not informed)
   procedure Scenario_Infill_Room;

   --  3.8.5.1 b): an infill MA of a radio infill unit that cannot be
   --  joined because the sections kept and its own exceed the store
   --  (EVC_Movement_Authority.Joinable): refused, and with a shortening
   --  the service brake; the control, an extending one, refused with no
   --  brake
   procedure Scenario_Infill_Not_Joinable;

   --  4.8.5.5, 3.16.1.1, 3.16.3.1.1.2, 3.8.5.1.5: a message 3 of the RBC
   --  kept in the transition buffer for an announced level 2 and released
   --  at the transition: room only after its shortening's deletion, taken;
   --  without room, refused and the RBC informed (M_ERROR 3), with a
   --  shortening also the service brake in the cycle after the release
   procedure Scenario_Released_Room;

   --  3.16.1.1, 3.16.3.1.1.2, 3.8.5.1.5: the same message 3 received in
   --  level 2 with the train moving: taken after the deletion; without
   --  room refused with M_ERROR 3, with a shortening also the service
   --  brake in the message's cycle and at standstill the MA shortened
   procedure Scenario_Radio_Moving;

   --  3.16.1.4, 3.12.4.3: a radio message with more mode profiles than
   --  the store holds refused as a whole, with a shortening the brake
   procedure Scenario_Radio_Mode_Room;

   --  3.8.5.1.5, 3.7.2.3: a group's MA that shortens a limit of
   --  authority (3.8.5.2.4), its room there only after its deletion,
   --  which runs first, and the MA then not covered by the gradients:
   --  left unstored, the service brake (Note_Unstored); the control, the
   --  gradients covering it: stored, no brake
   procedure Scenario_Unstored;

   --  The scenarios above in order
   procedure Run_All;

end EVC_Test_Shortening;
