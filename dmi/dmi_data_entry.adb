--  ETCS DMI
--  Data entry engine implementation (DMI 10.3, 10.4).

pragma Ada_2012;
with Display.Draw;
with Display.Screen;
with DMI_Data_Format;
with DMI_Flash;
with DMI_Texts;
with Font;
with General_Parameters;
with Symbol;

with DMI_Image;

package body DMI_Data_Entry is

   use Display;

   --  The D/F/G column, origin of the half grid array layouts (Table 22)
   Column_Origin : constant Position_T := Get_Area (D).Position; -- (334, 15)
   Column_Width  : constant := 306;

   --  Origin of the total grid array layouts (Tables 23, 24, 29): the
   --  whole grid, the Z and Y strips excluded
   Grid_Origin : constant Position_T := (0, Get_Area (Z).Height); -- (0, 15)
   Grid_Width  : constant := 640;
   Grid_Height : constant := 450;

   Title_Height : constant := 24; -- 5.3.1.2.2

   --  Button indices towards DMI_Core, through DMI_Windows
   Key_First  : constant := 1;   -- Table 25, keyboard keys 1 .. 12
   Key_Last   : constant := 12;
   Key_Delete : constant := 10;  -- 10.3.5.15
   Key_Zero   : constant := 11;
   Key_Dot    : constant := 12;
   --  the label and the data part of input field I (10.3.1.26, 10.3.1.22)
   Label_First : constant := 13;
   Data_First  : constant := Label_First + Max_Fields;
   --  'Yes' of the '[Window Title] entry complete?' question (Table 24)
   Yes_Button   : constant := Data_First + Max_Fields;
   --  Tables 22 and 23: [Previous] and [Next] when several windows hold
   --  the input fields of the same topic
   Prev_Button  : constant := Yes_Button + 1;
   Next_Button  : constant := Yes_Button + 2;
   Button_Total : constant := Next_Button;

   --  Validation window (10.3.5.18): key 7 is 'No', key 8 is 'Yes'
   Key_No  : constant := 7;
   Key_Yes : constant := 8;

   ---------------------------------------------------------------------
   --  State
   ---------------------------------------------------------------------

   --  The six states of Figure 97 as three flags: 'selected' is
   --  Index = Current, Has_Value says whether a data value is displayed
   --  (10.3.5.9), Editing whether what is displayed is the value of the
   --  pressed key(s), and Accepted whether the driver accepted the value
   --  during this data entry / validation process (10.3.1.15, 10.3.3.5)
   --  10.3.4: the outcome of the last data check of this input field,
   --  which is what its echo text shows instead of the data value
   type Check_State_T is
     (No_Check,
      Technical_Range,       -- 10.3.4.2.2: '++++' in red
      Technical_Resolution,  -- 10.3.4.3.2: '++++' in red
      Operational_Range,     -- 10.3.4.5.2: '++++' in yellow
      Failed_Technical_Cross,    -- 10.3.4.4.2: '????' in red
      Failed_Operational_Cross); -- 10.3.4.6.2: '????' in yellow

   type Field_State_T is record
      Value     : DMI_Driver_Data.Text_Value_T;
      Has_Value : Boolean := False;
      Editing   : Boolean := False;
      Accepted  : Boolean := False;
      Check     : Check_State_T := No_Check;
      --  10.3.2.5: multi-tap. Tap_Key is the keyboard key whose
      --  characters the last position of the value is cycling through
      --  (0: none, the cursor stands on the next position), Tap_Char the
      --  character of that key currently displayed and Tap_Ms the time
      --  since the last press on it.
      Tap_Key   : Natural := 0;
      Tap_Char  : Positive := 1;
      Tap_Ms    : Natural := 0;
      --  10.3.5.19: which predefined choice the value stands for
      Choice    : Natural := 0;
   end record;

   --  10.3.2.5 a: the cursor jumps to the next position 2 s after the
   --  entry was displayed
   Tap_Timeout_Ms : constant := 2000;

   No_Field : constant Field_State_T := (others => <>);

   type Field_State_List_T is array (Field_Index_T) of Field_State_T;

   Def       : Window_Def_T;
   Open_Flag : Boolean := False;
   Current   : Field_Index_T := 1;
   Fields    : Field_State_List_T;
   Completed : Boolean := False;

   --  10.3.4.4.4 / 10.3.4.6.4: the cross-check rule the 'Yes' button of
   --  the '[Window Title] entry complete?' question last failed
   Cross_Failed : Cross_Kind_T := No_Cross;

   --  10.3.5.19: the group of predefined choices the dedicated keyboard
   --  of the selected input field currently shows, 1 .. Key_Pages
   Key_Page : Positive := 1;

   --  Tables 22 and 23: the window of the topic [Previous] / [Next] last
   --  asked for, 0 when nothing is pending (Take_Page_Request)
   Page_Request : Natural := 0;

   ---------------------------------------------------------------------
   --  Helpers
   ---------------------------------------------------------------------

   function Pad (S : Wide_String) return Label_T is
      Result : Label_T := (others => ' ');
      Last   : constant Natural := Natural'Min (S'Length, Max_Label);
   begin
      Result (1 .. Last) := S (S'First .. S'First + Last - 1);
      return Result;
   end Pad;

   function Trim (S : Wide_String) return Wide_String is
      Last : Natural := S'Last;
   begin
      while Last >= S'First and then S (Last) = ' ' loop
         Last := Last - 1;
      end loop;
      return S (S'First .. Last);
   end Trim;

   procedure Set_Text (V : in out DMI_Driver_Data.Text_Value_T;
                       S : Wide_String) is
      Last : constant Natural :=
        Natural'Min (S'Length, DMI_Driver_Data.Max_Field_Len);
   begin
      V.Length := Last;
      V.Text := (others => ' ');
      V.Text (1 .. Last) := S (S'First .. S'First + Last - 1);
   end Set_Text;

   --  The window buttons are registered as BTN_Menu_1 .. BTN_Menu_n by
   --  DMI_Core, in the order of the indices used here
   function Pressed (Index : Positive) return Boolean is
     (Index <= Button_Total
      and then DMI_Buttons.Is_Pressed
        (DMI_Buttons.Button_ID_T'Val
           (DMI_Buttons.Button_ID_T'Pos (DMI_Buttons.BTN_Menu_1)
            + Index - 1)));

   function Window_Title (Text : Wide_String) return Label_T is (Pad (Text));

   function Echo
     (Label    : Wide_String;
      Value    : DMI_Driver_Data.Text_Value_T;
      Accepted : Boolean := True;
      Group    : Boolean := True) return Echo_Item_T is
     ((Label => Pad (Label), Value => Value, Accepted => Accepted,
       Group => Group));

   function Field
     (Label    : Wide_String;
      Max_Len  : Natural;
      Keyboard : Keyboard_T := Numeric;
      Proposed : DMI_Driver_Data.Text_Value_T := (0, (others => ' '));
      Technical   : Check_Rule_T := No_Rule;
      Operational : Check_Rule_T := No_Rule;
      Choices     : Choice_Set_T := No_Choices;
      Proposed_Choice : Natural := 0;
      Echo_Line   : Natural := 0)
      return Field_Def_T is
   begin
      return (Label    => Pad (Label),
              Keyboard => Keyboard,
              Max_Len  => Natural'Min (Max_Len, DMI_Driver_Data.Max_Field_Len),
              Proposed => Proposed,
              Technical => Technical,
              Operational => Operational,
              Choices     => Choices,
              Proposed_Choice => Proposed_Choice,
              Echo_Line   => Echo_Line);
   end Field;

   function Yes_No_Value (Choice : Natural)
                          return DMI_Driver_Data.Text_Value_T is
      Result : DMI_Driver_Data.Text_Value_T;
   begin
      case Choice is
         when No_Choice  => Set_Text (Result, DMI_Texts.Text (DMI_Texts.No));
         when Yes_Choice => Set_Text (Result, DMI_Texts.Text (DMI_Texts.Yes));
         when others     => null;
      end case;
      return Result;
   end Yes_No_Value;

   procedure Add_Choice (Set     : in out Choice_Set_T;
                         Label   : Wide_String;
                         Enabled : Boolean := True) is
      Last : constant Natural :=
        Natural'Min (Label'Length, Max_Choice_Label);
   begin
      if Set.Count = Max_Choices then
         return;  -- total: a full set takes no further choice
      end if;
      Set.Count := Set.Count + 1;
      Set.List (Set.Count).Label := (others => ' ');
      Set.List (Set.Count).Label (1 .. Last) :=
        Label (Label'First .. Label'First + Last - 1);
      Set.List (Set.Count).Enabled := Enabled;
   end Add_Choice;

   ---------------------------------------------------------------------
   --  Opening and result
   ---------------------------------------------------------------------

   procedure Open (Definition : Window_Def_T) is
   begin
      Def := Definition;
      Open_Flag := True;
      Completed := False;
      Cross_Failed := No_Cross;
      Page_Request := 0;
      --  10.3.5.19: the dedicated keyboard starts on its first group of
      --  predefined choices
      Key_Page := 1;
      --  10.3.1.23: the first input field is selected, the others are not
      Current := 1;
      DMI_Flash.Restart_Cursor;
      for I in Field_Index_T loop
         Fields (I) := No_Field;
         Fields (I).Value := Def.Fields (I).Proposed;
         --  a proposed value is a data value that the driver has not
         --  accepted yet (Figure 97)
         Fields (I).Has_Value := Def.Fields (I).Proposed.Length > 0;
         Fields (I).Choice := Def.Fields (I).Proposed_Choice;
      end loop;
   end Open;

   function Take_Completion return Boolean is
      Result : constant Boolean := Completed;
   begin
      Completed := False;
      return Result;
   end Take_Completion;

   function Take_Page_Request return Natural is
      Result : constant Natural := Page_Request;
   begin
      Page_Request := 0;
      return Result;
   end Take_Page_Request;

   function Value (Index : Field_Index_T)
                   return DMI_Driver_Data.Text_Value_T is
     (Fields (Index).Value);

   function Choice_Number (Index : Field_Index_T) return Natural is
     (Fields (Index).Choice);

   function Accepted (Index : Field_Index_T) return Boolean is
     (Fields (Index).Accepted);

   function Has_Value (Index : Field_Index_T) return Boolean is
     (Fields (Index).Has_Value);

   function Number (Index : Field_Index_T) return Natural is
      V      : DMI_Driver_Data.Text_Value_T renames Fields (Index).Value;
      Result : Natural := 0;
   begin
      for I in 1 .. V.Length loop
         if V.Text (I) in '0' .. '9' then
            Result := Result * 10
              + (Wide_Character'Pos (V.Text (I)) - Wide_Character'Pos ('0'));
            --  8 digits is the longest numeric data of chapter 11 (the
            --  train running number, SUBSET-026 7.5.1.92)
            if Result > 99_999_999 then
               return 99_999_999;
            end if;
         end if;
      end loop;
      return Result;
   end Number;

   ---------------------------------------------------------------------
   --  Geometry
   ---------------------------------------------------------------------

   --  10.3.5.3 / 10.4.1.1: the window covers the A/B/C/D/E/F/G area
   function On_Total_Grid return Boolean is (Def.Layout /= Half_Grid);

   function Covered_Area return Display.Area_T is
     (if On_Total_Grid then (Grid_Origin, Grid_Width, Grid_Height)
      else (Column_Origin, Column_Width, Grid_Height));

   --  Table 25: 12 keys of 102x50 in three columns from y 200 of D/F/G
   function Key_Area (Index : Positive) return Area_T is
     ((Column_Origin + (((Index - 1) mod 3) * 102,
                        200 + ((Index - 1) / 3) * 50),
       102, 50));

   --  10.3.1.7 / 10.3.5.5: a window with a single input field has no
   --  label area, the data part covers the width of the whole field
   function Has_Label_Area return Boolean is
     (Def.Field_Count > 1 or else (Def.Labelled and then Def.Field_Count = 1));

   --  Table 22 (half grid array) / Table 23 (total grid array). The Y
   --  locations of Table 23 are read from Figure 100: the first input
   --  field of a total grid array window sits at the top of the D/F/G
   --  column, as the input field of the validation window does in Table
   --  29, and the fourth one ends where Table 25 starts the keyboard.
   --  With the Y locations 50 .. 200 printed in Table 23 the fourth
   --  input field and the first keyboard row would overlap.
   function Field_Top (Index : Positive) return Natural is
     (case Def.Layout is
         when Half_Grid  => 50,
         when Total_Grid => (Index - 1) * 50,
         when Validation => 0);

   function Label_Area (Index : Positive) return Area_T is
     ((Column_Origin + (0, Field_Top (Index)), 204, 50));

   function Data_Area (Index : Positive) return Area_T is
     (if Has_Label_Area
      then (Column_Origin + (204, Field_Top (Index)), 102, 50)
      else (Column_Origin + (0, Field_Top (Index)), Column_Width, 50));

   function Field_Area (Index : Positive) return Area_T is
     (if Has_Label_Area
      then (Column_Origin + (0, Field_Top (Index)), Column_Width, 50)
      else Data_Area (Index));

   --  Table 24: the question and the 'Yes' button in the A/B/C/E column
   Question_Area : constant Area_T := (Grid_Origin + (0, 350), 334, 50);
   Yes_Area      : constant Area_T := (Grid_Origin + (0, 400), 334, 50);

   --  10.3.5.9: 'Yes' is enabled when every input field of the topic
   --  displays a data value
   function All_Fields_Have_Values return Boolean is
   begin
      for I in 1 .. Def.Field_Count loop
         if not Fields (I).Has_Value then
            return False;
         end if;
      end loop;
      return Def.Field_Count > 0;
   end All_Fields_Have_Values;

   ---------------------------------------------------------------------
   --  Dedicated keyboard with predefined choices (10.3.5.19)
   ---------------------------------------------------------------------

   --  The [More] button of the key 12, present only when more than 12
   --  predefined choices exist
   Key_More : constant := 12;

   function Choice_Count return Choice_Count_T is
     (Def.Fields (Current).Choices.Count);

   --  With at most 12 choices the keys carry them one by one (Table 38
   --  reserves the keys 1, 2 and 4 for the levels 1, 2 and 0, so a gap
   --  in the list is a key that is not there). Beyond that the key 12 is
   --  the [More] button and the keys 1 to 11 carry a group of 11.
   function Key_Pages return Positive is
     (if Choice_Count <= Key_Last then 1
      else (Choice_Count + Key_Last - 2) / (Key_Last - 1));

   --  The predefined choice the key Index currently carries, 0 for none
   function Choice_Of_Key (Index : Positive) return Natural is
   begin
      if Choice_Count = 0 or else Index not in Key_First .. Key_Last then
         return 0;
      elsif Choice_Count <= Key_Last then
         return (if Index <= Choice_Count then Index else 0);
      elsif Index = Key_More then
         return 0;  -- the [More] button carries no choice
      end if;
      declare
         Number : constant Natural :=
           (Key_Page - 1) * (Key_Last - 1) + Index;
      begin
         return (if Number <= Choice_Count then Number else 0);
      end;
   end Choice_Of_Key;

   function Choice_Key_Enabled (Index : Positive) return Boolean is
      Number : constant Natural := Choice_Of_Key (Index);
   begin
      --  10.3.5.19: the key 12 is the [More] button when the list needs
      --  more than one group
      if Index = Key_More and then Key_Pages > 1 then
         return True;
      end if;
      --  An empty label is a key that is not there (Table 38); a choice
      --  the on-board does not offer is disabled (11.3.2.7, 11.3.2.8)
      return Number > 0
        and then Trim (Def.Fields (Current).Choices.List (Number).Label) /= ""
        and then Def.Fields (Current).Choices.List (Number).Enabled;
   end Choice_Key_Enabled;

   ---------------------------------------------------------------------

   function Button_Count return Natural is (Button_Total);

   --  Tables 22 and 23 put [Previous] and [Next] right of [Close], at
   --  the same place on the half and on the total grid array
   function Nav_Area (Index : Positive) return Area_T is
     ((Column_Origin + ((if Index = Prev_Button then 82 else 164), 400),
       82, 50));

   function Button_Area (Index : Positive) return Display.Area_T is
   begin
      if Index in Key_First .. Key_Last then
         --  Table 29 places the 'No' and 'Yes' keys of the validation
         --  window where Table 25 places the keys 7 and 8 (10.3.5.18)
         return Key_Area (Index);
      elsif Index in Label_First .. Label_First + Max_Fields - 1 then
         return Label_Area (Index - Label_First + 1);
      elsif Index in Data_First .. Data_First + Max_Fields - 1 then
         return Data_Area (Index - Data_First + 1);
      elsif Index = Yes_Button then
         --  10.3.5.8: the sensitive area of 'Yes' covers the question
         return (Question_Area.Position, 334, 100);
      elsif Index in Prev_Button | Next_Button then
         return Nav_Area (Index);
      end if;
      return ((0, 0), 0, 0);
   end Button_Area;

   ---------------------------------------------------------------------
   --  Alphanumeric keyboard (10.3.5.17)
   ---------------------------------------------------------------------

   --  10.3.5.17: the keys 1 to 11 hold the alphanumeric characters
   --  '1', '2/a/b/c', ..., '9/w/x/y/z', the [delete] and the number '0'.
   --  The characters of one key in the order the clause lists them: the
   --  number first, then its letters (implementation choice, the clause
   --  gives no other order). SUBSET-026 A.3.11 limits a Driver ID to the
   --  characters '0' to '9' and 'a' to 'z', which is exactly this set.
   Max_Key_Chars : constant := 5;
   subtype Key_Chars_T is Wide_String (1 .. Max_Key_Chars);

   Alnum_Keys : constant array (1 .. 11) of Key_Chars_T :=
     ("1    ", "2abc ", "3def ", "4ghi ", "5jkl ", "6mno ",
      "7pqrs", "8tuv ", "9wxyz", "     ",        -- key 10 is [delete]
      "0    ");

   --  How many characters the key carries
   function Alnum_Count (Index : Positive) return Natural is
      Result : Natural := 0;
   begin
      if Index not in Alnum_Keys'Range then
         return 0;
      end if;
      for C of Alnum_Keys (Index) loop
         exit when C = ' ';
         Result := Result + 1;
      end loop;
      return Result;
   end Alnum_Count;

   --  10.3.5.15 / 10.3.5.17: the keys 1 to 11 hold '1' to '9' (with
   --  their letters on an alphanumeric keyboard), the [delete] and the
   --  number '0'; the key 12 shows the '.' button as disabled
   function Key_Enabled (Index : Positive) return Boolean is
     (case Def.Fields (Current).Keyboard is
         when Numeric | Alphanumeric => Index /= Key_Dot,
         --  10.3.5.18: a dedicated keyboard limited to a 'No'/'Yes'
         --  choice has the key 7 as 'No' and the key 8 as 'Yes'
         when Yes_No  => Index in Key_No | Key_Yes,
         --  10.3.5.19: predefined choices and the [More] button
         when Dedicated => Choice_Key_Enabled (Index));

   function Button_Enabled (Index : Positive) return Boolean is
   begin
      if Index in Key_First .. Key_Last then
         return Key_Enabled (Index);
      elsif Index in Label_First .. Label_First + Max_Fields - 1 then
         --  10.3.1.26: the label part selects the input field; a single
         --  input field has no label part (10.3.1.7)
         return Has_Label_Area
           and then Index - Label_First + 1 <= Def.Field_Count;
      elsif Index in Data_First .. Data_First + Max_Fields - 1 then
         if Index - Data_First + 1 > Def.Field_Count then
            return False;
         end if;
         --  10.3.4.2.4, 10.3.4.3.4: the [Enter] button, which is the
         --  data field of the selected input field, is disabled until
         --  the state of the input field switches to 'value of pressed
         --  key(s)'. The data part of another input field still selects
         --  it, which is no navigation button.
         return Index - Data_First + 1 /= Current
           or else Fields (Current).Check not in Technical_Range
                                               | Technical_Resolution;
      elsif Index = Yes_Button then
         --  Table 24 objects exist on the total grid array only;
         --  10.3.5.9 / Table 50 S3-1: every input field of the topic, on
         --  this window and on the others, displays a data value;
         --  10.3.4.4.4: disabled while a technical cross-check fails
         return Def.Layout = Total_Grid
           and then All_Fields_Have_Values
           and then Def.Topic_Complete
           and then Cross_Failed /= Technical_Cross;
      elsif Index in Prev_Button | Next_Button then
         --  Tables 22 and 23: the buttons exist only when several
         --  windows hold the input fields of the topic; 5.3.1.1.9: the
         --  scrolling between them is not circular
         return Def.Page_Count > 1
           and then (if Index = Prev_Button then Def.Page > 1
                     else Def.Page < Def.Page_Count);
      end if;
      return False;
   end Button_Enabled;

   function Button_Kind (Index : Positive) return DMI_Buttons.Kind_T is
   begin
      --  10.3.5.13: the buttons of the keyboard are down-type buttons.
      --  5.3.2.7.2 gives [Delete] the repeat function; 5.3.2.6.5 leaves
      --  it optional for the other keys, and a key that enters one
      --  single character does not repeat here: holding it would fill
      --  the input field with that character (implementation choice).
      --  A data key of the alphanumeric keyboard that carries several
      --  characters does repeat: 10.3.2.5 b asks for another character
      --  of the same key when the key is held.
      if Index in Key_First .. Key_Last then
         if Index = Key_Delete
           and then Def.Fields (Current).Keyboard /= Yes_No
         then
            return DMI_Buttons.Down_Repeat_Type;
         elsif Def.Fields (Current).Keyboard = Alphanumeric
           and then Alnum_Count (Index) > 1
         then
            return DMI_Buttons.Down_Repeat_Type;
         end if;
         return DMI_Buttons.Down_Type;
      end if;
      --  5.3.2.7.3, 10.3.4.5.5: the [Enter] button is up-type unless an
      --  operational data check rule is not satisfied, where it becomes
      --  a delay-type button so that the driver can overrule it
      if Index = Data_First + Current - 1
        and then Fields (Current).Check = Operational_Range
      then
         return DMI_Buttons.Delay_Type;
      end if;
      --  10.3.4.6.4: likewise the 'Yes' button of the question
      if Index = Yes_Button and then Cross_Failed = Operational_Cross then
         return DMI_Buttons.Delay_Type;
      end if;
      --  10.3.5.11 / 10.3.1.26: up-type otherwise
      return DMI_Buttons.Up_Type;
   end Button_Kind;

   ---------------------------------------------------------------------
   --  Behaviour
   ---------------------------------------------------------------------

   ---------------------------------------------------------------------
   --  Data checks (10.3.4)
   ---------------------------------------------------------------------

   --  10.3.4.2: the value of an input field is out of its technical
   --  permitted range
   function In_Range (Rule : Check_Rule_T; Val : Natural) return Boolean is
     (not Rule.Defined or else (Val >= Rule.Min and then Val <= Rule.Max));

   --  10.3.4.3: the value does not match its technical resolution
   function Matches_Resolution (Rule : Check_Rule_T;
                                Val  : Natural) return Boolean is
     (not Rule.Defined or else Rule.Resolution <= 1
      or else Val mod Rule.Resolution = 0);

   --  Figure 98: the checks of one input field, in sequence, when the
   --  driver accepts its value. No_Check means every rule is satisfied.
   function Check_Field (Index : Field_Index_T) return Check_State_T is
      F   : Field_Def_T renames Def.Fields (Index);
      Val : constant Natural := Number (Index);
   begin
      if not In_Range (F.Technical, Val) then
         return Technical_Range;
      elsif not Matches_Resolution (F.Technical, Val) then
         return Technical_Resolution;
      --  10.3.4.5.1: the operational check runs only when the technical
      --  one, if any, is satisfied
      elsif not In_Range (F.Operational, Val) then
         return Operational_Range;
      end if;
      return No_Check;
   end Check_Field;

   function Rule_Holds (Rule : Cross_Rule_T) return Boolean is
     (Rule.A > Def.Field_Count or else Rule.B > Def.Field_Count
      or else (case Rule.Relation is
                  when Not_Greater => Number (Rule.A) <= Number (Rule.B),
                  when Not_Less    => Number (Rule.A) >= Number (Rule.B)));

   --  10.3.4.4.1 / 10.3.4.6.1: on a valid activation of the 'Yes'
   --  button the cross-check rules are executed in sequence, the
   --  technical ones first and the operational ones only if every
   --  technical one is satisfied. The first failing rule marks the input
   --  fields it concerns; No_Cross means all rules are satisfied.
   function Run_Cross_Checks (Kind : Cross_Kind_T) return Boolean is
      Mark : constant Check_State_T :=
        (if Kind = Technical_Cross then Failed_Technical_Cross
         else Failed_Operational_Cross);
   begin
      for R of Cross_Rules loop
         if R.Kind = Kind and then not Rule_Holds (R) then
            Fields (R.A).Check := Mark;
            Fields (R.B).Check := Mark;
            return False;
         end if;
      end loop;
      return True;
   end Run_Cross_Checks;

   --  10.3.1.21, 10.3.1.24: the entered value replaces the current data
   --  value, the input field goes to the 'accepted' state and the next
   --  input field of the topic is selected. A window on the half grid
   --  array has no 'Yes' button (Table 24 belongs to the total grid
   --  array), so accepting its single value completes the entry
   --  (10.6.1.2 a read for a topic with one input field; this is what
   --  Tables 49 and 50 expect of the Driver ID and train running number
   --  windows).
   procedure Accept_Value is
      S : Field_State_T renames Fields (Current);
   begin
      if S.Value.Length = 0 then
         return; -- nothing to accept
      end if;
      if S.Check = Operational_Range then
         --  10.3.4.5.6: a valid activation of the delay-type [Enter]
         --  makes the entered value permitted
         S.Check := No_Check;
      else
         S.Check := Check_Field (Current);
         if S.Check /= No_Check then
            --  10.3.4.2.3, 10.3.4.3.3, 10.3.4.5.3: the input field stays
            --  selected and still shows the entered data value
            return;
         end if;
      end if;
      S.Has_Value := True;
      S.Editing := False;
      S.Accepted := True;
      S.Tap_Key := 0;  -- 10.3.2.5: the value is accepted, nothing cycles
      --  10.3.4.4.4: a modified data value re-enables the 'Yes' button
      Cross_Failed := No_Cross;
      for I in Field_Index_T loop
         if Fields (I).Check in Failed_Technical_Cross
                              | Failed_Operational_Cross
         then
            Fields (I).Check := No_Check;
         end if;
      end loop;
      if Def.Layout /= Total_Grid then
         --  10.6.1.3 a for the validation window; a half grid array
         --  window has no 'Yes' button either
         Completed := True;
      elsif Def.Field_Count > 0 then
         --  10.3.1.25: the list of input fields is circular
         Current := (if Current < Def.Field_Count then Current + 1 else 1);
         DMI_Flash.Restart_Cursor;
      end if;
   end Accept_Value;

   --  10.3.1.26: the driver selects a specific input field by activating
   --  its label or data part
   procedure Select_Field (Index : Field_Index_T) is
   begin
      if Index = Current or else Index > Def.Field_Count then
         return;
      end if;
      --  10.3.1.20: an input field left while a value was entered or
      --  modified without accepting it loses the entered value and its
      --  current data value (Figure 97: 'Not Selected IF / No data
      --  value')
      if Fields (Current).Editing then
         Fields (Current) := No_Field;
      end if;
      --  10.3.2.5: the cursor leaves the input field, so the character
      --  under the last data key is no longer being selected there
      Fields (Current).Tap_Key := 0;
      Current := Index;
      --  10.3.5.12: the window presents the keyboard of the selected
      --  input field, a dedicated one on its first group of choices
      Key_Page := 1;
      DMI_Flash.Restart_Cursor;
   end Select_Field;

   procedure Key_Pressed (Index : Positive) is
      S : Field_State_T renames Fields (Current);
      F : Field_Def_T renames Def.Fields (Current);

      procedure Append (C : Wide_Character) is
      begin
         if S.Value.Length < F.Max_Len then
            S.Value.Length := S.Value.Length + 1;
            S.Value.Text (S.Value.Length) := C;
         end if;
      end Append;

      --  10.3.2.5 with 10.3.5.17: a data key of the alphanumeric
      --  keyboard allows entering various characters.
      --  b) the same data key again within the 2 s delay-time, or the
      --     key held (which is its repeat function, see Button_Kind),
      --     selects another character under that key; the list is
      --     circular (implementation choice, the clause is silent about
      --     what follows the last character).
      --  c) another data key within the 2 s makes the cursor jump to the
      --     next position directly, which is what appending does.
      procedure Alnum_Key_Pressed (Key : Positive) is
         Count : constant Natural := Alnum_Count (Key);
      begin
         if Key = Key_Delete then
            if S.Value.Length > 0 then
               S.Value.Length := S.Value.Length - 1;
            end if;
            S.Tap_Key := 0;
            return;
         end if;
         if Count = 0 then
            return;  -- no character under this key
         end if;
         if S.Tap_Key = Key and then S.Value.Length > 0 then
            S.Tap_Char := (if S.Tap_Char < Count then S.Tap_Char + 1 else 1);
            S.Value.Text (S.Value.Length) := Alnum_Keys (Key) (S.Tap_Char);
         else
            declare
               Before : constant Natural := S.Value.Length;
            begin
               Append (Alnum_Keys (Key) (1));
               if S.Value.Length = Before then
                  --  the input field is full: nothing was displayed, so
                  --  there is no character to cycle through either
                  S.Tap_Key := 0;
                  return;
               end if;
            end;
            S.Tap_Char := 1;
         end if;
         --  a key with one single character has nothing to select next
         S.Tap_Key := (if Count > 1 then Key else 0);
         S.Tap_Ms := 0;
      end Alnum_Key_Pressed;
   begin
      --  10.3.5.19: the [More] button is no data key, it only shows the
      --  next group of predefined choices; the list is circular
      if F.Keyboard = Dedicated and then Index = Key_More
        and then Key_Pages > 1
      then
         Key_Page := (if Key_Page < Key_Pages then Key_Page + 1 else 1);
         return;
      end if;
      --  10.3.1.19: after the first press on a data key the value
      --  corresponding to the pressed key is displayed instead of the
      --  data value. [Delete] deletes "the just entered character"
      --  (5.3.2.7.1 e), so with no entry of its own it has nothing to
      --  delete; Figure 97 has it leave the data value all the same
      --  ("one key of the keyboard pressed"), and the field then shows
      --  an empty entry (implementation choice). 10.3.3.5: the value of
      --  the pressed key is not accepted by the driver, so its echo is
      --  grey until [Enter] accepts it.
      if not S.Editing then
         S.Value.Length := 0;
         S.Editing := True;
         S.Has_Value := False;
         S.Accepted := False;
         S.Tap_Key := 0;
         S.Choice := 0;
      end if;
      --  Figure 98: a key press takes the input field back to 'Selected
      --  IF / value of pressed key(s)', where [Enter] is enabled and
      --  up-type again (10.3.4.2.4, 10.3.4.3.4, 10.3.4.5.4)
      S.Check := No_Check;
      case F.Keyboard is
         when Numeric =>
            case Index is
               when 1 .. 9 =>
                  Append
                    (Wide_Character'Val (Wide_Character'Pos ('0') + Index));
               when Key_Zero =>
                  Append ('0');
               when Key_Delete =>
                  if S.Value.Length > 0 then
                     S.Value.Length := S.Value.Length - 1;
                  end if;
               when others =>
                  null;
            end case;
         when Alphanumeric =>
            Alnum_Key_Pressed (Index);
         when Yes_No =>
            --  10.3.5.18: a key of a dedicated keyboard carries the
            --  whole predefined choice, not one character
            if Index = Key_No then
               S.Value := Yes_No_Value (No_Choice);
               S.Choice := No_Choice;
            elsif Index = Key_Yes then
               S.Value := Yes_No_Value (Yes_Choice);
               S.Choice := Yes_Choice;
            end if;
         when Dedicated =>
            --  10.3.5.19: the key carries one predefined choice, which
            --  becomes the whole value of the input field
            declare
               Number : constant Natural := Choice_Of_Key (Index);
            begin
               if Number > 0 then
                  Set_Text (S.Value, Trim (F.Choices.List (Number).Label));
                  S.Choice := Number;
               end if;
            end;
      end case;
      --  10.3.2.4: the cursor jumps to the next position as soon as the
      --  entry is echoed
      DMI_Flash.Restart_Cursor;
   end Key_Pressed;

   procedure Press (Index : Positive) is
   begin
      if not Open_Flag or else not Button_Enabled (Index) then
         return;
      end if;
      if Index in Key_First .. Key_Last then
         Key_Pressed (Index);
      elsif Index in Label_First .. Label_First + Max_Fields - 1 then
         Select_Field (Index - Label_First + 1);
      elsif Index in Data_First .. Data_First + Max_Fields - 1 then
         --  10.3.1.22: the [Enter] button of the selected input field is
         --  its data field; the data part of another input field selects
         --  it (10.3.1.26)
         if Index - Data_First + 1 = Current then
            Accept_Value;
         else
            Select_Field (Index - Data_First + 1);
         end if;
      elsif Index = Yes_Button then
         --  10.3.5.7: the driver confirms the data entry complete
         if Cross_Failed = Operational_Cross then
            --  10.3.4.6.5: a valid activation of the delay-type 'Yes'
            --  makes the values concerned permitted
            Cross_Failed := No_Cross;
            for I in Field_Index_T loop
               if Fields (I).Check = Failed_Operational_Cross then
                  Fields (I).Check := No_Check;
               end if;
            end loop;
            Completed := True;
         elsif not Run_Cross_Checks (Technical_Cross) then
            Cross_Failed := Technical_Cross;
         elsif not Run_Cross_Checks (Operational_Cross) then
            Cross_Failed := Operational_Cross;
         else
            Completed := True;
         end if;
      elsif Index in Prev_Button | Next_Button then
         --  Tables 22 and 23: the driver scrolls between the windows
         --  holding the input fields of the same topic; the caller opens
         --  the window asked for (Take_Page_Request)
         Page_Request :=
           (if Index = Prev_Button then Def.Page - 1 else Def.Page + 1);
      end if;
   end Press;

   --  10.3.2.5 a: 2 s after the entry of a character of a multi-tap key
   --  was displayed, the cursor jumps to the next position of the input
   --  field, which ends the selection under that key. Only the selected
   --  input field can have one pending: the cursor is in it.
   procedure Tick (Dt_Ms : Natural) is
      S : Field_State_T renames Fields (Current);
   begin
      if not Open_Flag or else S.Tap_Key = 0 then
         return;
      end if;
      --  clamped, so that any tick length is total
      S.Tap_Ms := (if Dt_Ms > Tap_Timeout_Ms - S.Tap_Ms then Tap_Timeout_Ms
                   else S.Tap_Ms + Dt_Ms);
      if S.Tap_Ms >= Tap_Timeout_Ms then
         S.Tap_Key := 0;
         --  the cursor moved: it is visible where the driver looks
         DMI_Flash.Restart_Cursor;
      end if;
   end Tick;

   ---------------------------------------------------------------------
   --  Rendering
   ---------------------------------------------------------------------

   --  5.3.1.2.1 g / 11.3.9.3: the sequence number of the current window
   --  and the total number of windows of the topic, between brackets
   function Title_Text return Wide_String is
      Page_Img  : constant Wide_String := DMI_Image.Image (Def.Page);
      Total_Img : constant Wide_String := DMI_Image.Image (Def.Page_Count);
   begin
      if Def.Page_Count = 1 then
         return Trim (Def.Title);
      end if;
      return Trim (Def.Title) & " (" & Page_Img (2 .. Page_Img'Last)
        & "/" & Total_Img (2 .. Total_Img'Last) & ")";
   end Title_Text;

   procedure Draw_Title is
      --  Table 22: 306 cells over the D/F/G column; Tables 23 and 29:
      --  334 cells over the A/B/C/E column, right aligned (10.3.5.4,
      --  10.4.1.4)
      Total : constant Boolean := On_Total_Grid;
      The_Area : constant Area_T :=
        (if Total then (Grid_Origin, 334, Title_Height)
         else (Column_Origin, Column_Width, Title_Height));
   begin
      Screen.Fill_Area (The_Area, General_Parameters.BLACK);
      --  5.1.3.2: an indent of 3 cells from the limit of the area
      Draw.Draw_String
        (Pen_X      => (if Total then The_Area.Position.X + The_Area.Width - 3
                        else The_Area.Position.X + 3),
         Pen_Y      => The_Area.Position.Y + Title_Height - 6,
         The_String => Title_Text,
         The_Size   => 12,
         The_Color  => General_Parameters.GREY,
         The_Alignment => (if Total then Draw.Right else Draw.Left));
   end Draw_Title;

   procedure Draw_Labelled_Button (The_Area : Area_T;
                                   Label    : Wide_String;
                                   Enabled  : Boolean;
                                   Is_Down  : Boolean;
                                   The_Size : Font.Size_T := 12) is
   begin
      if not Is_Down then
         Draw.Draw_Button_Frame (The_Area);
      end if;
      --  5.3.2.5.5 / 10.2.1.4: disabled labels in dark grey
      Draw.Draw_String
        (Pen_X => The_Area.Position.X + The_Area.Width / 2,
         Pen_Y => The_Area.Position.Y + The_Area.Height / 2
                    + Natural (The_Size) / 2,
         The_String => Label,
         The_Size => The_Size,
         The_Color => (if Enabled then General_Parameters.GREY
                       else General_Parameters.DARK_GREY),
         The_Alignment => Draw.Center);
   end Draw_Labelled_Button;

   --  5.3.2.7.1 e: the [Delete] button uses the symbol NA21
   procedure Draw_Delete_Key (The_Area : Area_T; Is_Down : Boolean) is
      W : constant Natural := Symbol.NA_21.Width;
      H : constant Natural := Symbol.NA_21.Height;
   begin
      if not Is_Down then
         Draw.Draw_Button_Frame (The_Area);
      end if;
      --  5.1.6.3: a symbol is centred in its area
      Draw.Draw_Symbol
        (Symbol.NA_21,
         The_Area.Position + ((The_Area.Width - W) / 2,
                              (The_Area.Height - H) / 2));
   end Draw_Delete_Key;

   --  5.1.2.1.5: the dot character of a keyboard is presented in bold
   --  style, drawn with the bold font (Font.FreeSansBold_12) like the
   --  first group text messages (8.2.3.4.7 c).
   procedure Draw_Dot_Key (The_Area : Area_T;
                           Enabled  : Boolean;
                           Is_Down  : Boolean) is
      Ink : constant General_Parameters.Color :=
        (if Enabled then General_Parameters.GREY
         else General_Parameters.DARK_GREY);
      --  5.1.2.2.3 h: the '.' is not a keyboard number, so 12 cells
      Pen_Y : constant Natural :=
        The_Area.Position.Y + The_Area.Height / 2 + 6;
      Pen_X : constant Natural := The_Area.Position.X + The_Area.Width / 2;
   begin
      if not Is_Down then
         Draw.Draw_Button_Frame (The_Area);
      end if;
      Draw.Draw_String (Pen_X, Pen_Y, ".", 12, Ink, Draw.Center,
                        Bold => True);
   end Draw_Dot_Key;

   --  10.3.5.17: the label of an alphanumeric data key separates the
   --  number from the letters with a space character, e.g. '2 abc'.
   --  5.1.2.2.3 a gives the number 16 cells and g the letters 10; both
   --  sit on the same base line, as Figure 116 shows them.
   procedure Draw_Alnum_Key (The_Area : Area_T;
                             Key      : Positive;
                             Is_Down  : Boolean) is
      Chars   : constant Key_Chars_T := Alnum_Keys (Key);
      Count   : constant Natural := Alnum_Count (Key);
      Number  : constant Wide_String := Chars (1 .. 1);
      Letters : constant Wide_String := " " & Chars (2 .. Count);
      Ink     : constant General_Parameters.Color :=
        (if Key_Enabled (Key) then General_Parameters.GREY
         else General_Parameters.DARK_GREY);
      Width   : constant Natural :=
        Draw.String_Advance (Number, 16) + Draw.String_Width (Letters, 10);
      Pen_X   : constant Natural :=
        The_Area.Position.X + (The_Area.Width - Width) / 2;
      Pen_Y   : constant Natural :=
        The_Area.Position.Y + The_Area.Height / 2 + 8;
   begin
      if not Is_Down then
         Draw.Draw_Button_Frame (The_Area);
      end if;
      Draw.Draw_String (Pen_X, Pen_Y, Number, 16, Ink);
      Draw.Draw_String
        (Pen_X + Draw.String_Advance (Number, 16), Pen_Y, Letters, 10, Ink);
   end Draw_Alnum_Key;

   --  10.3.5.19: one key of a dedicated keyboard. A predefined choice
   --  can be longer than the 102 cells of the key ('Non slippery rail',
   --  Table 43), and Figure 127 shows it on two lines; the label is
   --  broken at the last space that still fits (implementation choice,
   --  the specification only shows the result). An empty label is a key
   --  that is not there at all (Table 38 key 3, Figure 115).
   procedure Draw_Choice_Key (Key : Positive) is
      The_Area : constant Area_T := Key_Area (Key);
      Enabled  : constant Boolean := Choice_Key_Enabled (Key);
      Is_Down  : constant Boolean := Pressed (Key);
      Number   : constant Natural := Choice_Of_Key (Key);
      Room     : constant Natural := The_Area.Width - 6;

      procedure Line (Text : Wide_String; Offset : Integer) is
      begin
         Draw.Draw_String
           (Pen_X => The_Area.Position.X + The_Area.Width / 2,
            Pen_Y => The_Area.Position.Y + The_Area.Height / 2 + Offset,
            The_String => Text,
            The_Size => 12,
            --  5.3.2.5.5 / 10.2.1.4: a disabled label is dark grey
            The_Color => (if Enabled then General_Parameters.GREY
                          else General_Parameters.DARK_GREY),
            The_Alignment => Draw.Center);
      end Line;
   begin
      --  10.3.5.19: the key 12 is the [More] button beyond 12 choices
      if Key = Key_More and then Key_Pages > 1 then
         if not Is_Down then
            Draw.Draw_Button_Frame (The_Area);
         end if;
         Line (DMI_Texts.Text (DMI_Texts.More), 6);
         return;
      end if;
      if Number = 0
        or else Trim (Def.Fields (Current).Choices.List (Number).Label) = ""
      then
         return;  -- no button on this key
      end if;
      if not Is_Down then
         Draw.Draw_Button_Frame (The_Area);
      end if;
      declare
         Label : constant Wide_String :=
           Trim (Def.Fields (Current).Choices.List (Number).Label);
         Cut   : Natural := 0;
      begin
         if Draw.String_Width (Label, 12) <= Room then
            Line (Label, 6);
            return;
         end if;
         for I in Label'Range loop
            if Label (I) = ' '
              and then Draw.String_Width (Label (Label'First .. I - 1), 12)
                         <= Room
            then
               Cut := I;
            end if;
         end loop;
         if Cut = 0 then
            Line (Label, 6);  -- no break point: one line, clipped
         else
            --  5.1.3.3: the two lines stay centred in the 50 cell key
            Line (Label (Label'First .. Cut - 1), -3);
            Line (Label (Cut + 1 .. Label'Last), 15);
         end if;
      end;
   end Draw_Choice_Key;

   --  Tables 22 and 23 with 5.3.2.7.7: [Previous] (NA18, NA19 when
   --  disabled) and [Next] (NA17, NA18.2 when disabled)
   procedure Draw_Nav_Buttons is
   begin
      if Def.Page_Count = 1 then
         return;
      end if;
      for Index in Prev_Button .. Next_Button loop
         declare
            The_Area : constant Area_T := Nav_Area (Index);
            Enabled  : constant Boolean := Button_Enabled (Index);
            The_Symbol : constant Symbol.T :=
              (if Index = Prev_Button then
                 (if Enabled then Symbol.NA_18 else Symbol.NA_19)
               else (if Enabled then Symbol.NA_17 else Symbol.NA_18_2));
         begin
            --  5.3.2.5.5 a: the disabled button keeps its border
            if not (Enabled and then Pressed (Index)) then
               Draw.Draw_Button_Frame (The_Area);
            end if;
            Draw.Draw_Symbol
              (The_Symbol,
               The_Area.Position
                 + ((The_Area.Width - The_Symbol.Width) / 2,
                    (The_Area.Height - The_Symbol.Height) / 2));
         end;
      end loop;
   end Draw_Nav_Buttons;

   --  5.1.3.3: a text is vertically centred in its area; the pen is on
   --  the base line of the 12 cell characters
   function Base_Y (The_Area : Area_T) return Natural is
     (The_Area.Position.Y + The_Area.Height / 2 + 6);

   --  5.1.3.5: the line spacing of 12 cell characters
   Line_Spacing : constant := 24;

   --  The base line of line number Line of Count lines, the block of
   --  lines centred in the data area as a single line is (5.1.3.3)
   function Base_Y (The_Area : Area_T;
                    Line     : Positive;
                    Count    : Positive) return Natural is
     (Base_Y (The_Area) - (Count - 1) * Line_Spacing / 2
      + (Line - 1) * Line_Spacing);

   ---------------------------------------------------------------------
   --  Grouping of the displayed value (10.3.2.6 with 5.1.5, GEN-6)
   ---------------------------------------------------------------------

   --  10.3.2.6: the rules of 5.1.5 apply as soon as the 6th character of
   --  an alphanumeric or numeric data is entered, i.e. a single space
   --  splits the data into two groups of at most 5 characters and a line
   --  break follows every 8 characters. 5.1.5.2.2: a data limited to
   --  dedicated values is not such a data, so the choice of a dedicated
   --  keyboard is displayed as it is.
   function Grouping_Applies (Index : Field_Index_T) return Boolean is
     (Def.Fields (Index).Keyboard not in Yes_No | Dedicated);

   function Display_Lines (Index : Field_Index_T)
                           return DMI_Data_Format.Grouped_T is
      State  : Field_State_T renames Fields (Index);
      Result : DMI_Data_Format.Grouped_T;
   begin
      if Grouping_Applies (Index) then
         return DMI_Data_Format.Grouped
           (State.Value.Text (1 .. State.Value.Length));
      end if;
      Result.Count := 1;
      Result.Lines (1).Length :=
        Natural'Min (State.Value.Length, DMI_Data_Format.Max_Line_Len);
      Result.Lines (1).Text (1 .. Result.Lines (1).Length) :=
        State.Value.Text (1 .. Result.Lines (1).Length);
      return Result;
   end Display_Lines;

   --  Where the data character number Position (1 based) of a value of
   --  Len characters is displayed: the text line it is on and how many
   --  characters of that line come before it, the group space of 5.1.5.1
   --  included. Total for any Position, also one past the value.
   procedure Char_Place (Len      : Natural;
                         Position : Positive;
                         Line     : out Positive;
                         Before   : out Natural) is
      Per_Line : constant := DMI_Data_Format.Max_Chars_Per_Line;
      In_Line  : constant Positive := (Position - 1) mod Per_Line + 1;
      Rest     : Integer;
      Taken    : Natural;
   begin
      Line := (Position - 1) / Per_Line + 1;
      --  the characters of the value that are displayed on that line;
      --  a line past the value holds none (total, never negative)
      Rest := Integer (Len) - (Line - 1) * Per_Line;
      Taken := (if Rest <= 0 then 0
                else Natural'Min (Per_Line, Natural (Rest)));
      Before := In_Line - 1;
      --  5.1.5.1: the space sits after the first group
      if Taken > 5 and then In_Line > (Taken + 1) / 2 then
         Before := Before + 1;
      end if;
   end Char_Place;

   --  The text lines the data area of an input field needs: the lines of
   --  the grouped value, and one more when the cursor already stands at
   --  the start of the next one (a value of exactly 8, 16, ...
   --  characters that may still grow).
   function Field_Line_Count (Index : Field_Index_T) return Positive is
      State  : Field_State_T renames Fields (Index);
      Blocks : constant DMI_Data_Format.Grouped_T := Display_Lines (Index);
      Count  : Positive := Positive'Max (1, Blocks.Count);
      Line   : Positive;
      Before : Natural;
   begin
      if Index = Current and then State.Editing and then State.Tap_Key = 0
        and then State.Value.Length < Def.Fields (Index).Max_Len
      then
         Char_Place (State.Value.Length, State.Value.Length + 1,
                     Line, Before);
         Count := Positive'Max (Count, Line);
      end if;
      return Count;
   end Field_Line_Count;

   --  10.3.2.1 to 10.3.2.3: an underscore below the position of the next
   --  character, flashing at 2 Hz. The next character goes after what
   --  the driver entered; when the input field still shows a data value
   --  the next key replaces it (10.3.1.19), so the cursor stands at the
   --  first position (implementation choice, the clause is silent).
   --  10.3.2.5 a: while a character under a multi-tap key is still being
   --  selected, the cursor has not jumped yet and stands below that
   --  character. A full input field keeps the cursor after its last
   --  character: there is no next position (implementation choice).
   procedure Draw_Cursor (Index : Field_Index_T; Count : Positive) is
      The_Data : constant Area_T := Data_Area (Index);
      State    : Field_State_T renames Fields (Index);
      Blocks   : constant DMI_Data_Format.Grouped_T := Display_Lines (Index);
      Shown    : constant Natural :=
        (if State.Editing then State.Value.Length else 0);
      Tapping  : constant Boolean := State.Tap_Key /= 0 and then Shown > 0;
      Full     : constant Boolean :=
        not Tapping and then Shown >= Def.Fields (Index).Max_Len
        and then Shown > 0;
      Place    : constant Positive :=
        (if Tapping then Shown elsif Full then Shown else Shown + 1);
      Line     : Positive;
      Before   : Natural;
      Cell     : Natural := Draw.String_Advance ("0", 12);
      X, Y     : Natural;
   begin
      Char_Place (Shown, Place, Line, Before);
      if Tapping or else Full then
         --  below the character itself, which is one display character
         --  wide, or after it when the field is full
         if Line <= Blocks.Count then
            Cell := Draw.String_Advance
              (Blocks.Lines (Line).Text (Before + 1 .. Before + 1), 12);
         end if;
         if Full then
            Before := Before + 1;
            Cell := Draw.String_Advance ("0", 12);
         end if;
      end if;
      X := The_Data.Position.X + 10;
      if Line <= Blocks.Count then
         X := X + Draw.String_Advance
           (Blocks.Lines (Line).Text (1 .. Before), 12);
      end if;
      Y := Base_Y (The_Data, Natural'Min (Line, Count), Count) + 2;
      if not DMI_Flash.Cursor_Visible
        or else X + Cell > The_Data.Position.X + The_Data.Width
      then
         return;
      end if;
      Screen.Fill_Area (((X, Y), Cell, 1),
                        (if Index = Current then General_Parameters.BLACK
                         else General_Parameters.GREY));
   end Draw_Cursor;

   procedure Draw_Entry_Field (Index : Field_Index_T) is
      use General_Parameters;
      The_Data  : constant Area_T := Data_Area (Index);
      Selected  : constant Boolean := Index = Current;
      State     : Field_State_T renames Fields (Index);
      --  Table 21: the background of the data area and the colour of the
      --  data value follow the state of the input field (10.3.1.13 to
      --  10.3.1.15)
      Back      : constant Color :=
        (if Selected then MEDIUM_GREY else DARK_GREY);
      Ink       : constant Color :=
        (if Selected then BLACK
         elsif State.Accepted then WHITE
         else GREY);
   begin
      if Has_Label_Area then
         --  10.3.1.12: grey text on a dark grey background; 10.3.1.10:
         --  right aligned with an indent of 10 cells
         Screen.Fill_Area (Label_Area (Index), DARK_GREY);
         Draw.Draw_String
           (Pen_X => Label_Area (Index).Position.X + 204 - 10,
            Pen_Y => Label_Area (Index).Position.Y + 50 / 2 + 6,
            The_String => Trim (Def.Fields (Index).Label),
            The_Size => 12,
            The_Color => GREY,
            The_Alignment => Draw.Right);
      end if;
      Screen.Fill_Area (The_Data, Back);
      --  5.1.1.1.4: the input field has a medium grey border
      Draw.Draw_Input_Field_Frame (Field_Area (Index));
      --  10.3.1.11: the data value is left aligned with an indent of 10;
      --  10.3.2.6 with 5.1.5: in groups of at most 5 characters, a line
      --  break every 8 (GEN-6)
      declare
         Blocks : constant DMI_Data_Format.Grouped_T := Display_Lines (Index);
         Count  : constant Positive := Field_Line_Count (Index);
      begin
         if not Grouping_Applies (Index) then
            --  5.1.5.2.2: a predefined choice is one line, whatever its
            --  length ('Non slippery rail'), and is not cut to a group line
            Draw.Draw_String
              (Pen_X => The_Data.Position.X + 10,
               Pen_Y => Base_Y (The_Data, 1, 1),
               The_String => State.Value.Text (1 .. State.Value.Length),
               The_Size => 12,
               The_Color => Ink);
         end if;
         for Line in 1 .. (if Grouping_Applies (Index) then Blocks.Count
                           else 0) loop
            exit when Line > Count;
            Draw.Draw_String
              (Pen_X => The_Data.Position.X + 10,
               Pen_Y => Base_Y (The_Data, Line, Count),
               The_String =>
                 Blocks.Lines (Line).Text (1 .. Blocks.Lines (Line).Length),
               The_Size => 12,
               The_Color => Ink);
         end loop;
         --  10.3.2.1: the cursor marks the position of the next
         --  character; a dedicated keyboard enters whole choices
         if Selected
           and then Def.Fields (Index).Keyboard not in Yes_No | Dedicated
         then
            Draw_Cursor (Index, Count);
         end if;
      end;
   end Draw_Entry_Field;

   --  10.3.5.7, Table 24: the question and the 'Yes' button, only on the
   --  total grid array
   procedure Draw_Entry_Complete is
      use General_Parameters;
      Enabled : constant Boolean := Button_Enabled (Yes_Button);
   begin
      --  The text and the label are centred in their 334 cell area as
      --  Figure 100 shows them (implementation choice: 5.1.3.1 would
      --  left align them, the figure is the only statement about this
      --  object's layout).
      Draw.Draw_String
        (Pen_X => Question_Area.Position.X + Question_Area.Width / 2,
         Pen_Y => Question_Area.Position.Y + Question_Area.Height / 2 + 6,
         The_String => DMI_Texts.Text (DMI_Texts.Entry_Complete_Before)
                         & Trim (Def.Title)
                         & DMI_Texts.Text (DMI_Texts.Entry_Complete_After),
         The_Size => 12,
         The_Color => GREY,
         The_Alignment => Draw.Center);
      --  10.3.5.10: black label, dark grey background when disabled and
      --  medium grey when enabled, the border of an input field
      Screen.Fill_Area (Yes_Area, (if Enabled then MEDIUM_GREY
                                   else DARK_GREY));
      Draw.Draw_Input_Field_Frame (Yes_Area);
      Draw.Draw_String
        (Pen_X => Yes_Area.Position.X + Yes_Area.Width / 2,
         Pen_Y => Yes_Area.Position.Y + Yes_Area.Height / 2 + 6,
         The_String => DMI_Texts.Text (DMI_Texts.Yes),
         The_Size => 12,
         The_Color => BLACK,
         The_Alignment => Draw.Center);
   end Draw_Entry_Complete;

   --  10.3.3: the echo texts of the input fields, in the A/B/C/E area.
   --  10.3.3.7 / 10.3.3.9: right and left of the X position 204 with an
   --  indent of 5; 10.3.3.8 / 10.3.3.10: the first one 112 cells below
   --  the top of the area; 5.1.3.5: line spacing 2 x 12 cells.
   --  10.3.3.3 with 5.1.5: the data part of an echo text displays the
   --  data value, so it is grouped like the input field it echoes
   --  (GEN-6). Line is the first text line the echo uses and is advanced
   --  by the lines it took: 10.3.3.8 fixes the position of the first
   --  echo text, 10.3.3.6 the order of the following ones.
   procedure Draw_Echo_Line (Line     : in out Positive;
                             Label    : Wide_String;
                             Val      : Wide_String;
                             Accepted : Boolean;
                             Check    : Check_State_T := No_Check;
                             Group    : Boolean := True) is
      use General_Parameters;
      Y : constant Natural := Grid_Origin.Y + 112 + (Line - 1) * 24;
      --  10.3.3.5: white once the driver accepted the value
      Ink : constant Color := (if Accepted then WHITE else GREY);
      --  10.3.3.4: an inconsistent data value gives way to the type of
      --  the inconsistency (10.3.4.2.2, 10.3.4.3.2, 10.3.4.5.2 in red or
      --  yellow '++++'; 10.3.4.4.2, 10.3.4.6.2 '????')
      Data_Ink : constant Color :=
        (case Check is
            when No_Check => Ink,
            when Technical_Range | Technical_Resolution
               | Failed_Technical_Cross => RED,
            when Operational_Range | Failed_Operational_Cross => YELLOW);
      --  the data value, or the type of its inconsistency, drawn where
      --  it is (no copy of a string of a length known at run time)
      procedure Put_Data (Data_Text : Wide_String) is
      begin
         Draw.Draw_String
           (Pen_X => 204 + 5, Pen_Y => Y,
            The_String => Data_Text, The_Size => 12, The_Color => Data_Ink);
      end Put_Data;
      --  a check outcome is not a data value and is not grouped
      Blocks : constant DMI_Data_Format.Grouped_T :=
        (if Check = No_Check and then Group
         then DMI_Data_Format.Grouped (Val)
         else (Count => 0, Lines => (others => <>)));
   begin
      Draw.Draw_String
        (Pen_X => 204 - 5, Pen_Y => Y,
         The_String => Label, The_Size => 12, The_Color => Ink,
         The_Alignment => Draw.Right);
      if Blocks.Count = 0 then
         case Check is
            when No_Check =>
               Put_Data (Val);
            when Technical_Range | Technical_Resolution
               | Operational_Range =>
               Put_Data ("++++");
            when Failed_Technical_Cross | Failed_Operational_Cross =>
               Put_Data ("????");
         end case;
         Line := Line + 1;
      else
         for Row in 1 .. Blocks.Count loop
            Draw.Draw_String
              (Pen_X => 204 + 5, Pen_Y => Y + (Row - 1) * 24,
               The_String =>
                 Blocks.Lines (Row).Text (1 .. Blocks.Lines (Row).Length),
               The_Size => 12, The_Color => Data_Ink);
         end loop;
         Line := Line + Blocks.Count;
      end if;
   end Draw_Echo_Line;

   procedure Draw_Echo_Texts is
      Line : Positive := 1;
   begin
      if Def.Echo_Count > 0 then
         --  10.4.1.5: the echo texts of the topic being validated;
         --  10.3.3.1 with 11.3.9.3: a topic spread over several windows
         --  echoes all of its input fields on each of them, and the
         --  lines fed by an input field of this window follow it live
         for I in 1 .. Def.Echo_Count loop
            declare
               Live : Field_Count_T := 0;
            begin
               for F in 1 .. Def.Field_Count loop
                  if Def.Fields (F).Echo_Line = I then
                     Live := F;
                  end if;
               end loop;
               if Live > 0 then
                  Draw_Echo_Line
                    (Line, Trim (Def.Echo (I).Label),
                     Fields (Live).Value.Text (1 .. Fields (Live).Value.Length),
                     Fields (Live).Accepted, Fields (Live).Check,
                     Group => Grouping_Applies (Live));
               else
                  Draw_Echo_Line
                    (Line, Trim (Def.Echo (I).Label),
                     Def.Echo (I).Value.Text (1 .. Def.Echo (I).Value.Length),
                     Def.Echo (I).Accepted,
                     Group => Def.Echo (I).Group);
               end if;
            end;
         end loop;
      else
         for I in 1 .. Def.Field_Count loop
            Draw_Echo_Line
              (Line, Trim (Def.Fields (I).Label),
               Fields (I).Value.Text (1 .. Fields (I).Value.Length),
               Fields (I).Accepted, Fields (I).Check,
               Group => Grouping_Applies (I));
         end loop;
      end if;
   end Draw_Echo_Texts;

   procedure Draw_Data_Entry is
   begin
      for I in 1 .. Def.Field_Count loop
         Draw_Entry_Field (I);
      end loop;

      for Key in Key_First .. Key_Last loop
         declare
            --  10.3.5.15: '1' to '9', the [delete], '0' and the disabled
            --  '.'; 10.3.5.18: the 'No' and 'Yes' keys of a dedicated
            --  keyboard limited to that choice
            --  10.3.5.19: a dedicated keyboard with predefined choices
            --  draws its own keys (Draw_Choice_Key)
            Dedicated_Keys : constant Boolean :=
              Def.Fields (Current).Keyboard = Dedicated;
            Numeric_Keys : constant Boolean :=
              Def.Fields (Current).Keyboard not in Yes_No | Dedicated;
            Label : constant Wide_String :=
              (if not Numeric_Keys then
                 (case Key is
                     when Key_No  => DMI_Texts.Text (DMI_Texts.No),
                     when Key_Yes => DMI_Texts.Text (DMI_Texts.Yes),
                     when others  => "")
               else
                 (case Key is
                     when 1 .. 9     => DMI_Image.Image (Key) (2 .. 2) & "",
                     when Key_Zero   => "0",
                     when Key_Dot    => ".",
                     when others     => ""));
            --  5.1.2.2.3 a: the numbers of a numeric keyboard are 16
            --  cells high; everything else is 12 (5.1.2.2.3 h)
            Size : constant Font.Size_T :=
              (if Numeric_Keys and then Key in 1 .. 9 | Key_Zero then 16
               else 12);
         begin
            if Dedicated_Keys then
               Draw_Choice_Key (Key);
            elsif Numeric_Keys and then Key = Key_Delete then
               Draw_Delete_Key (Key_Area (Key), Pressed (Key));
            elsif Numeric_Keys and then Key = Key_Dot then
               --  5.1.2.1.5: the '.' of a keyboard is in bold style
               Draw_Dot_Key (Key_Area (Key), Key_Enabled (Key),
                             Pressed (Key));
            elsif Def.Fields (Current).Keyboard = Alphanumeric
              and then Alnum_Count (Key) > 1
            then
               --  10.3.5.17 with 5.1.2.2.3 a and g
               Draw_Alnum_Key (Key_Area (Key), Key, Pressed (Key));
            elsif Label /= "" then
               Draw_Labelled_Button (Key_Area (Key), Label,
                                     Enabled => Key_Enabled (Key),
                                     Is_Down => Pressed (Key),
                                     The_Size => Size);
            end if;
         end;
      end loop;

      --  10.3.5.6 / 10.4.1.5: the values are echoed on the A/B/C/E area
      if On_Total_Grid and then Def.Echo_Texts then
         Draw_Echo_Texts;
      end if;
      if Def.Layout = Total_Grid then
         Draw_Entry_Complete;
      end if;
      --  Tables 22 and 23: [Previous] and [Next] right of [Close]
      Draw_Nav_Buttons;
   end Draw_Data_Entry;

   procedure Render is
   begin
      if not Open_Flag then
         return;
      end if;
      Draw_Title;
      Draw_Data_Entry;
   end Render;

end DMI_Data_Entry;
