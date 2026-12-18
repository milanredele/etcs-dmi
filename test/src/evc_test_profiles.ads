--  ETCS on-board (EVC)
--  phase E3 (profiles): the stored information -- SSP, gradients,
--  TSR, MA, timers, national values, track conditions, and the
--  seams of the two halves of E3.
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

package EVC_Test_Profiles is

      procedure Scenario_E3_Protocol;
      procedure Scenario_SSP_Categories;
      procedure Scenario_SSP_Gradients;
      procedure Scenario_SSP_Zero_Length;
      procedure Scenario_Gradient_Zero_Length;
      procedure Scenario_SSP_Replacement;
      procedure Scenario_TSR;
      procedure Scenario_MA;
      procedure Scenario_Section_Timer;
      procedure Scenario_Section_Timer_Stopped;
      procedure Scenario_Overlap_Timer;
      procedure Scenario_End_Section_Timer;
      procedure Scenario_LOA_Timer;
      procedure Scenario_MA_Shortening;
      procedure Scenario_NV_Shortening;
      procedure Scenario_National_Values;
      procedure Scenario_National_Values_Kept;
      procedure Scenario_Track_Conditions;
      procedure Scenario_Other_Profiles;
      procedure Scenario_Mode_Profile_Roll_Back;
      --  ERA_ERTMS_015560 5.4.1.9, 5.4.1.9.1: a text to be acknowledged
      --  held behind the acknowledgement of a mode asked
      procedure Scenario_Text_Behind_Mode_Ack;
      --  5.4.1.9.1 6): a text to be acknowledged held behind the
      --  acknowledgement of a brake's release asked before it
      procedure Scenario_Text_Behind_Brake_Ack;

   --  5.4.1.9.1 3) before 6): a text to be acknowledged and the
   --  acknowledgement of a brake's release asked in the same cycle: the
   --  text is sent in that cycle, the request waits in the DMI's queue
   procedure Scenario_Text_Brake_Ack_Same_Cycle;
   procedure Scenario_Text_Held_Before_Brake_Ack;
   --  DMI 5.4.1.9: a text shown, then the brake's release request, then
   --  a second text: the request waits only for the first
   procedure Scenario_Text_After_Brake_Request;
      procedure Scenario_Track_Condition_Roll_Back;
      procedure Scenario_MA_Timers_Roll_Back;
      procedure Scenario_LX_Roll_Back;
      procedure Scenario_Mode_Profile_Relocated;
      --  A.3.5.1 4th bullet over a relocation: an LS profile's beginning
      --  passed, the relocation puts the max safe front end in rear of it
      procedure Scenario_LS_Profile_Relocated;
      procedure Scenario_Track_Condition_Relocated;
      procedure Scenario_LX_Relocated;
      procedure Scenario_Route_Suitability;
      procedure Scenario_Rear_Deletion;
      procedure Scenario_Snapshot_Seams;
      --  A.3.5.1 12th bullet over a relocation: the End Section timer's
      --  start location passed, the relocation puts the front in rear of it
      procedure Scenario_MA_Timers_Relocated;
      --  8.4.1.3.1, 3.6.2.3.1: the packets after a packet 136 referred to
      --  the next main signal's group by the linking, relocated at its
      --  passage
      procedure Scenario_Infill_Origin;
      --  8.4.1.4.4, 8.4.1.4 not judged: two packets 136 naming different
      --  groups, in one telegram or in two: the later names the group
      procedure Scenario_Infill_Named_Twice;
      --  3.8.5.1 b), 3.8.5.1.2: an infill MA replaces the MA from the next
      --  main signal's group on
      procedure Scenario_Infill_MA;

      --  3.8.5.1 b), 3.8.4.2.2: an infill MA that cannot be joined to the
      --  stored MA is refused and the stored MA kept; a cut End Section
      --  keeps its section timer
      procedure Scenario_Infill_MA_Refused;

      --  3.8.4.6.2, 4.8.4.1.1: infill information rejected outside FS, AD
      --  and LS; 3.8.4.6.5 a): the infill sections' timers from the
      --  passage over the infill group
      procedure Scenario_Infill_Modes;

      --  3.12.4.3.1 a) to c): the mode profiles of an infill MA
      procedure Scenario_Infill_Mode_Profiles;

      --  3.12.4.3.1, 3.16.1.4: an infill MA whose mode profiles do not
      --  fit beside the kept ones refused as a whole
      procedure Scenario_Infill_Mode_Room;

      --  4.8.4.1.1: a linking after a packet 136 is infill information,
      --  rejected outside FS, AD and LS
      procedure Scenario_Infill_Linking;

   --  4.8.3 [1], 4.8.5.6 b), 8.4.1.3.1: infill information kept in the
   --  balise transition buffer, released referred to the next main
   --  signal's group
   procedure Scenario_Infill_Buffer;
   --  3.8.4.6.4: an infill MA whose next main signal's group the linking
   --  does not hold is not evaluated
   procedure Scenario_Infill_MA_Unlinked;
   --  3.11.6.2: the signalling related speed restriction of an infill MA
   --  from the next main signal's group on
   procedure Scenario_Infill_V_Main;
   --  3.13.5.3: the reduced adhesion of a trackside area ends at its end
   --  plus the train length
   procedure Scenario_Adhesion_End;
   --  3.12.1.2.1, 3.12.1.2.1.3, 3.13.5.1: a special brake inhibition area
   --  is ignored once the min safe rear end has passed its end, a
   --  powerless section once the min safe front end has
   procedure Scenario_Inhibition_End;
   --  A profile store filled beyond its room: no element dropped
   --  silently
   procedure Scenario_Store_Full;

end EVC_Test_Profiles;
