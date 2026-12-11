--  The DMI on a bare core, as a host of DMI_Core does it: Initialise, the
--  protocol messages of the scenario of dmi_test whose frame is the
--  golden test/golden/planning_fs.sha256 (DMI_Test_Planning.
--  Scenario_Planning up to its first frame: FS in level 1, the speed dial
--  at 100 of 140 km/h, the planning area with gradients, speed drops and
--  two orders), one Tick of the 50 ms cycle and one Render, then the
--  frame out to the file frame.bin on the PC's side and the counters of
--  the Tick and the Render on the emulator's standard output
--  (ports/dmi/run.sh compares the frame with the golden).

with Ada.Streams;   use Ada.Streams;
with DMI_Core;
with DMI_Protocol;  use DMI_Protocol;
with DMI_Sounds;
with Display.Screen;
with General_Parameters;
with Interfaces;    use Interfaces;
with Target_Host;

procedure DMI_Light_Main is

   --  The messages of Test_Support's EVC, byte for byte: the mode and
   --  level (FS, level 1), the on-board state its EVC sends with a mode,
   --  the speeds, the planning data
   procedure Send_Mode_Level is
      P : Stream_Element_Array (1 .. Mode_Level_Length);
      O : Stream_Element_Offset := P'First;
   begin
      Put_U8 (P, O, 2);          --  FS
      Put_U8 (P, O, 4);          --  level 1
      Put_U8 (P, O, 16#FF#);     --  no mode to acknowledge
      Put_U8 (P, O, 16#FF#);     --  no level announced
      Put_U8 (P, O, 0);
      Put_U8 (P, O, 0);
      Put_U8 (P, O, 0);
      Put_U16 (P, O, 16#FFFF#);  --  no LSSMA
      DMI_Core.Handle_Message (MSG_MODE_LEVEL, P);
   end Send_Mode_Level;

   procedure Send_Onboard is
      P : Stream_Element_Array (1 .. Onboard_Length);
      O : Stream_Element_Offset := P'First;
   begin
      Put_U8 (P, O, 4);          --  data: the level valid
      Put_U8 (P, O, 0);          --  no session
      Put_U8 (P, O, 0);          --  rbc
      Put_U8 (P, O, 1 + 2 + 32); --  standstill, override speed, position
      Put_U8 (P, O, 2 + 16);     --  adhesion modifiable, override allowed
      for I in 1 .. 6 loop       --  SOM .. answer
         Put_U8 (P, O, 0);
      end loop;
      DMI_Core.Handle_Message (MSG_ONBOARD, P);
   end Send_Onboard;

   procedure Send_Speed_State is
      P : Stream_Element_Array (1 .. Speed_State_Length);
      O : Stream_Element_Offset := P'First;
   begin
      Put_U16 (P, O, 100);       --  v_cur
      Put_U16 (P, O, 140);       --  v_perm
      Put_U16 (P, O, 0);         --  v_target
      Put_U16 (P, O, 0);         --  v_release
      Put_U16 (P, O, 155);       --  v_sbi
      Put_U16 (P, O, 145);       --  v_wsl
      Put_U32 (P, O, 2500);      --  d_target
      Put_U8 (P, O, 0);          --  CSM
      Put_U8 (P, O, 2);          --  dial range 250
      Put_U8 (P, O, 0);          --  flags
      Put_U8 (P, O, 0);          --  NoS
      Put_U8 (P, O, 0);          --  mrdt
      DMI_Core.Handle_Message (MSG_SPEED_STATE, P);
   end Send_Speed_State;

   procedure Send_Planning is
      type Triple is array (1 .. 3) of Natural;
      Gradients : constant array (1 .. 3) of Integer := (12, -5, 0);
      Grad_At   : constant array (1 .. 3) of Natural := (0, 800, 1800);
      Speeds    : constant array (1 .. 3) of Triple :=
        ((1000, 70, 0), (1700, 40, 0), (2500, 0, 1));
      P : Stream_Element_Array (1 .. 11 + 3 * 3 + 3 * 4 + 2 * 3);
      O : Stream_Element_Offset := P'First;
   begin
      Put_U16 (P, O, 2500);      --  MA
      Put_U16 (P, O, 1200);      --  indication
      Put_U16 (P, O, 16#FFFF#);  --  no advice
      Put_U16 (P, O, 140);       --  ceiling
      Put_U8 (P, O, 3);
      for I in Gradients'Range loop
         Put_U16 (P, O, Unsigned_16 (Grad_At (I)));
         Put_U8 (P, O, (if Gradients (I) < 0
                        then Unsigned_8 (256 + Gradients (I))
                        else Unsigned_8 (Gradients (I))));
      end loop;
      Put_U8 (P, O, 3);
      for S of Speeds loop
         Put_U16 (P, O, Unsigned_16 (S (1)));
         Put_U16 (P, O, Unsigned_16 (S (2))
                          or (if S (3) /= 0 then 16#8000# else 0));
      end loop;
      Put_U8 (P, O, 2);
      Put_U8 (P, O, 2);
      Put_U16 (P, O, 600);
      Put_U8 (P, O, 5);
      Put_U16 (P, O, 1500);
      DMI_Core.Handle_Message (MSG_PLANNING, P);
   end Send_Planning;

   Outbox : Stream_Element_Array (1 .. 4096);
   Last   : Stream_Element_Offset;
   Sound  : DMI_Sounds.Sound_T;
   OK     : Boolean;
   T0, T1, T2, T3, S0, S1 : Unsigned_64;
begin
   Target_Host.Start_Counter;
   S0 := Target_Host.Counter;
   Target_Host.Spin (1_000_000);
   S1 := Target_Host.Counter;

   DMI_Core.Initialise;
   General_Parameters.EVC_Link_Timeout_Ms := 0;
   Send_Mode_Level;
   Send_Onboard;
   Send_Speed_State;
   Send_Planning;
   while DMI_Sounds.Pop (Sound) loop
      null;
   end loop;

   T0 := Target_Host.Counter;
   DMI_Core.Tick (50);
   T1 := Target_Host.Counter;
   DMI_Core.Take_Outbox (Outbox, Last, With_Sounds => False);
   T2 := Target_Host.Counter;
   DMI_Core.Render;
   T3 := Target_Host.Counter;

   Target_Host.Create ("frame.bin", OK);
   if not OK then
      Target_Host.Put_Line ("frame.bin not created");
      Target_Host.Finish (1);
   end if;
   Target_Host.Write_At (Display.Screen.Frame_Address,
                         Display.Screen.Frame_Size);
   Target_Host.Put_Line ("spin 2000000 instructions: "
                         & Target_Host.Image (S1 - S0));
   Target_Host.Put_Line ("tick: " & Target_Host.Image (T1 - T0));
   Target_Host.Put_Line ("render: " & Target_Host.Image (T3 - T2));
   Target_Host.Put_Line ("stack: "
                         & Target_Host.Image
                             (Unsigned_64 (Target_Host.Stack_Used)));
   Target_Host.Finish (0);
end DMI_Light_Main;
