with Ada.Streams;   use Ada.Streams;
with DMI_Core;
with DMI_Protocol;  use DMI_Protocol;
with Interfaces;    use Interfaces;

package body DMI_Light_Pictures is

   --  MSG_MODE_LEVEL: Mode and Level (Mode_T'Pos, Level_T'Pos), nothing
   --  to acknowledge or announced, no LSSMA
   procedure Send_Mode_Level (Mode, Level : Unsigned_8) is
      P : Stream_Element_Array (1 .. Mode_Level_Length);
      O : Stream_Element_Offset := P'First;
   begin
      Put_U8 (P, O, Mode);
      Put_U8 (P, O, Level);
      Put_U8 (P, O, 16#FF#);     --  no mode to acknowledge
      Put_U8 (P, O, 16#FF#);     --  no level announced
      Put_U8 (P, O, 0);
      Put_U8 (P, O, 0);
      Put_U8 (P, O, 0);
      Put_U16 (P, O, 16#FFFF#);  --  no LSSMA
      DMI_Core.Handle_Message (MSG_MODE_LEVEL, P);
   end Send_Mode_Level;

   --  MSG_ONBOARD: the on-board state an EVC sends with a mode; Data its
   --  first byte (4: the level valid), SOM the start of mission's step
   --  (2: the Start Up dialogue sequence engaged)
   procedure Send_Onboard (Data : Unsigned_8; SOM : Unsigned_8 := 0) is
      P : Stream_Element_Array (1 .. Onboard_Length);
      O : Stream_Element_Offset := P'First;
   begin
      Put_U8 (P, O, Data);
      Put_U8 (P, O, 0);          --  no session
      Put_U8 (P, O, 0);          --  rbc
      Put_U8 (P, O, 1 + 2 + 32); --  standstill, override speed, position
      Put_U8 (P, O, 2 + 16);     --  adhesion modifiable, override allowed
      Put_U8 (P, O, SOM);
      for I in 1 .. 5 loop       --  waiting .. answer
         Put_U8 (P, O, 0);
      end loop;
      DMI_Core.Handle_Message (MSG_ONBOARD, P);
   end Send_Onboard;

   --  MSG_SPEED_STATE in ceiling speed monitoring, no release speed
   procedure Send_Speed_State
     (V_Cur, V_Perm, V_Sbi, V_Wsl : Unsigned_16;
      D_Target                    : Unsigned_32;
      Dial_Range                  : Unsigned_8)
   is
      P : Stream_Element_Array (1 .. Speed_State_Length);
      O : Stream_Element_Offset := P'First;
   begin
      Put_U16 (P, O, V_Cur);
      Put_U16 (P, O, V_Perm);
      Put_U16 (P, O, 0);         --  v_target
      Put_U16 (P, O, 0);         --  v_release
      Put_U16 (P, O, V_Sbi);
      Put_U16 (P, O, V_Wsl);
      Put_U32 (P, O, D_Target);
      Put_U8 (P, O, 0);          --  CSM
      Put_U8 (P, O, Dial_Range);
      Put_U8 (P, O, 0);          --  flags
      Put_U8 (P, O, 0);          --  NoS
      Put_U8 (P, O, 0);          --  mrdt
      DMI_Core.Handle_Message (MSG_SPEED_STATE, P);
   end Send_Speed_State;

   --  MSG_PLANNING: the MA at 2500 m, three gradients, three speed
   --  changes, two orders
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

   --  MSG_TEXT: a text of the first group (class 2, system), at 10:MM
   procedure Send_Text (ID : Unsigned_16; Text : String; MM : Unsigned_8) is
      P : Stream_Element_Array
        (1 .. Text_Header_Length + Stream_Element_Offset (Text'Length));
      O : Stream_Element_Offset := P'First;
   begin
      Put_U16 (P, O, ID);
      Put_U8 (P, O, 2 * 4 + 2);  --  class 2, first group
      Put_U8 (P, O, 10);
      Put_U8 (P, O, MM);
      Put_U8 (P, O, Unsigned_8 (Text'Length));
      for C of Text loop
         Put_U8 (P, O, Character'Pos (C));
      end loop;
      DMI_Core.Handle_Message (MSG_TEXT, P);
   end Send_Text;

   procedure Prepare (Picture : Picture_T) is
   begin
      case Picture is
         when Planning_FS =>
            Send_Mode_Level (2, 4);    --  FS, level 1
            Send_Onboard (4);
            Send_Speed_State (100, 140, 155, 145, 2500, 2);
            Send_Planning;
         when Driver_ID =>
            Send_Mode_Level (1, 0);    --  SB, level unknown
            Send_Onboard (0, SOM => 2);
            Send_Speed_State (0, 0, 0, 0, 0, 1);
         when Messages_Full =>
            Send_Mode_Level (2, 4);
            Send_Onboard (4);
            Send_Speed_State (0, 40, 55, 45, 0, 1);
            Send_Planning;
            Send_Text (2, "Balise read error", 6);
            Send_Text (3, "Communication error", 7);
            Send_Text (4, "Trackside malfunction", 8);
            Send_Text (5, "Runaway movement", 9);
            Send_Text (6, "No track description", 10);
      end case;
   end Prepare;

end DMI_Light_Pictures;
