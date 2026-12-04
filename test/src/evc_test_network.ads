--  ETCS on-board (EVC)
--  Phase E5 (e5/registration-2): the radio network registration of
--  EVC_Sessions.Network beyond its first round, driven through the
--  ports: the list of GSM-R networks (3.18.4.3.6.2), the registration
--  awaited at 5.4.3.2 S4 and its time (A.3.1), the Radio data window
--  outside the start of mission (5.10.3.15.2 b), the acceptance of the
--  Radio Network transition order (4.8.3, 4.8.4).
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

package EVC_Test_Network is

   --  3.18.4.3.6.2: MSG_RADIO_NETWORKS when the driver elects to modify
   --  the GSM-R network, the default and the stored network
   procedure Scenario_RBC_Contact_To_DMI;
   procedure Scenario_Network_List;

   --  5.4.3.2 S4: the registration awaited for the time of A.3.1 (E6 /
   --  E7), A42 "registration failed" and the end of the wait, A43 the
   --  driver's network restarts it
   procedure Scenario_Network_S4_Timeout;

   --  3.5.6.1.3, 3.5.6.7 a) b), 5.4.3.2 S4 E61 / E62 / E71 / E72 -> A42:
   --  the FRMCS on-board's report on the RTM port (events 7, 8), the
   --  wait of S4 and its time from the FRMCS detection, "FRMCS network
   --  registration failed"
   procedure Scenario_Network_FRMCS;

   --  5.4.3.2 D7 -> S4 without a known RBC contact (the position and
   --  level 2 valid at D2): the wait of S4 ends at the time of A.3.1 by
   --  E72, E71 and E7 as when the session is being opened, A42 entry 33
   --  or 34
   procedure Scenario_Network_S4_Without_Contact;

   --  A.3.4.1.2 k): the desk closed and opened again during the start of
   --  mission after the driver elected the mission with only one radio
   --  system (5.4.3.2 S5): the choice is deleted (A.3.4 column k), the
   --  start of mission reaches S4 again and its wait ends by E72 at once,
   --  the time since the latest GSM-R order elapsed: entry 33 again, S5
   --  offered again with no value
   procedure Scenario_Network_One_Radio_Desk_Closed;

   --  5.4.3.2 S3 E4 -> A41 -> D8: the driver's Radio Network type naming
   --  FRMCS while the FRMCS on-board is not registered; the wait until
   --  the time of A.3.1 from its detection, entry 33, the wait ended
   procedure Scenario_Network_Type_At_S3;

   --  e5/registration-3: packet 45 by radio (message 24) filtered by
   --  4.8.3 / 4.8.4 (EVC_Radio_Acceptance), 4.8.4 [1], [2], [13]
   procedure Scenario_Network_Radio_Order;

   --  5.4.5.3 j) 2nd bullet: in level 1 at S10 and S20 the Radio data
   --  re-entered: the Radio Network taken, the RBC contact not
   procedure Scenario_Network_Level_1;

   --  5.4.3.2 S3 E17 -> A43: the mission with only one radio system
   --  elected at S3, the system not registered reported to the driver
   --  (entry 33 or 34) once, unless A29 or A41 already displayed it
   procedure Scenario_Network_A43_One_Radio;

   --  5.4.3.2 S3 E5 -> A31 with the Radio Network not registered: the
   --  opening of the session awaited (MSG_ONBOARD waiting 2), S4 being
   --  reached from D7 only; after S4's time-out (A42, D9 -> S10) in the
   --  same start of mission, the opening begun from S3 again waiting 2
   procedure Scenario_Network_S3_Opening;

   --  5.4.3.2 S3 E5 -> A31 registered, the registration lost before the
   --  safe radio connection is set up: the request repeated on each
   --  failure EURORADIO indicates (3.5.3.7 a), not held back by 3.5.6.7,
   --  an order from trackside only), MSG_ONBOARD waiting 2, then after
   --  the number of A.3.1 D31 failed: A32, S10, waiting 0. Beside it
   --  A31 by D7 with the registration lost: S4's handling as before
   procedure Scenario_Network_S3_Registration_Lost;

   --  5.4.3.2 S3, its third sub-condition: both radio systems installed,
   --  the Radio Network type FRMCS+GSM-R, the mission with only one
   --  radio system elected (E17) and the elected system's registration
   --  then lost: the RBC data validated at S3 (E5) are taken whatever
   --  the registration, A31, the set-up request repeated on each failure
   --  (3.5.3.7 a)), after the number of A.3.1 D31 failed: A32, S10
   procedure Scenario_Network_S3_One_Radio;

   --  5.4.3.2 S3, the option of the EIRENE short number "only if the
   --  Radio Network type is FRMCS+GSM-R or GSM-R, and if at least one
   --  GSM-R Mobile Terminal is registered": not taken with the type FRMCS
   --  and FRMCS alone registered (the RBC data entered then taken), nor
   --  with the mission with one radio system elected and no mobile
   --  registered; taken with the mobile registered
   procedure Scenario_Network_S3_Short_Number;

end EVC_Test_Network;
