--  ETCS on-board (EVC)
--  The stored information kept over No Power: SUBSET-026 4.10 (the
--  column NP of its table: "to be revalidated", the data become
--  invalid; "unchanged") and 4.11 (their status when No Power is left).
--
--  What is kept (4.10, column NP):
--    - the train position, "to be revalidated" (EVC_Position.Keep: the
--      LRBG, the distance of the train from it, the confidence interval,
--      the train orientation);
--    - the ERTMS/ETCS level and the table of priority of the trackside
--      supported levels, "to be revalidated";
--    - the RBC contact information, "to be revalidated"
--      (EVC_Radio.RBC_Contact_T, written by EVC_Sessions);
--    - 3.5.6.2: the Radio Network type and GSM-R network identity
--      (EVC_Radio.Network);
--    - 3.17.2.9: the system version operated (EVC_System_Version; lost,
--      the highest supported one, 3.17.2.9.1);
--    - 3.18.2.7: the national values applicable (EVC_National_Values;
--      the set not yet applicable is deleted, 3.18.2.9);
--    - 3.15.9.5: the Virtual Balise Covers (EVC_VBC, the time left of
--      their periods and the room each takes, the driver's or
--      trackside's: EVC_VBC.VBC_Max of them);
--    - the EOLM information, "to be revalidated" (EVC_Loop.Keep: the
--      EOLM and its loop area, kept with the train position only);
--  not kept: what 4.10 deletes in NP (Train Data, driver ID, train
--  running number, the MA and the track description, the RBC/RIU system
--  version, ...). Not kept yet: the radio system used ("unchanged"),
--  the not yet applicable table of priority, the order kept in SH, PS
--  or SM (4.11.1.4).
--
--  The store is written at the end of every cycle (Save, EVC_Core), so
--  that it holds the data of the last cycle before the power was lost,
--  and read at the power-up (Load, EVC_Core.Power_Up). Here it is a
--  memory that survives EVC_Core.Initialise, as the installation
--  configuration (EVC_Config) does: the state of the on-board within
--  one run of its host. Non-volatile memory with a CRC behind this
--  interface, for the target, is not there yet; Erase is
--  the empty store of a new on-board (EVC_Core.Initialise).

with EVC_Levels;
with EVC_Loop;
with EVC_Modes;    use EVC_Modes;
with EVC_National_Values;
with EVC_Position;
with EVC_Radio;
with EVC_VBC;

--  @req 4.11.1.1, 4.11.1.3
package EVC_Retained
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is

   --  @req 3.5.6.2
   type Kept_T is record
      --  something was saved since the store was erased
      Saved       : Boolean := False;
      Level_Known : Boolean := False;
      Level       : Level_T := L0;
      Table       : EVC_Levels.Priority_Table_T;
      --  4.11.1.4: the level transition order stored in SH, PS or SM and
      --  not evaluated when the power was lost
      --  @req 4.11.1.4
      Order       : EVC_Levels.Kept_Order_T;
      Position    : EVC_Position.Kept_Position_T;
      --  the RBC contact information (EVC_Radio.RBC_Contact_T: the
      --  type and its writer, EVC_Sessions, are EVC_Radio's); EVC_Core
      --  saves EVC_Radio.Contact here and restores it at the power-up
      RBC         : EVC_Radio.RBC_Contact_T;
      --  3.5.6.2: the Radio Network type and GSM-R
      --  network identity last received (EVC_Radio.Network)
      Network     : EVC_Radio.Network_T;
      --  3.17.2.9: the X of the system version operated
      Version_Known : Boolean := False;
      --  @req 3.17.2.9
      Operated_X    : Natural := 0;
      --  3.18.2.7: the national values applicable (the defaults when
      --  none was received)
      --  @req 3.18.2.7
      National      : EVC_National_Values.Set_T :=
        EVC_National_Values.Default_Set;
      --  3.15.9.5: the Virtual Balise Covers, applicable again
      --  @req 3.15.9.5
      VBC           : EVC_VBC.Kept_T;
      --  4.10 column NP, 4.11.1.1: the EOLM information, to be
      --  revalidated
      EOLM          : EVC_Loop.Kept_EOLM_T;
   end record;

   --  The empty store
   procedure Erase
     with Global => (Output => State),
          Post => not Saved;

   function Saved return Boolean
     with Global => State;

   procedure Save (K : Kept_T)
     with Global => (Output => State),
          Post => Saved = K.Saved;

   procedure Load (K : out Kept_T)
     with Global => (Input => State),
          Post => K.Saved = Saved;

end EVC_Retained;
