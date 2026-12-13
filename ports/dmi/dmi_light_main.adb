--  The DMI on a bare core, as a host of DMI_Core does it: Initialise, the
--  protocol messages of the picture chosen by the build (DMI_Light_Choice,
--  ports/dmi/pictures/<name>; by default planning_fs, the picture of the
--  golden test/golden/planning_fs.sha256: DMI_Test_Planning.
--  Scenario_Planning up to its first frame: FS in level 1, the speed dial
--  at 100 of 140 km/h, the planning area with gradients, speed drops and
--  two orders), one Tick of the 50 ms cycle and one Render, then the
--  frame out to the file frame.bin on the PC's side and the counters of
--  the Tick and the Render on the emulator's standard output
--  (ports/dmi/run.sh compares the frame with the golden).

with Ada.Streams;   use Ada.Streams;
with DMI_Core;
with DMI_Light_Choice;
with DMI_Light_Pictures;
with DMI_Memset;
pragma Unreferenced (DMI_Memset);  --  linked in place of the runtime's memset
with DMI_Sounds;
with Display.Screen;
with General_Parameters;
with Interfaces;    use Interfaces;
with Target_Host;

procedure DMI_Light_Main is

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
   DMI_Light_Pictures.Prepare (DMI_Light_Choice.Picture);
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
