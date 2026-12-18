package body GT9271_Report is

   use Interfaces;

   function Parse (Data : Byte_Array) return Report_T is
      R      : Report_T;
      Status : Unsigned_8;
      Told   : Natural;
      Whole  : Natural;
      At_B   : Natural;

      function U16 (I : Natural) return Natural is
        (Natural (Data (I)) + 256 * Natural (Data (I + 1)));
   begin
      if Data'Length = 0 then
         return R;
      end if;
      Status := Data (Data'First);
      R.Ready := (Status and 16#80#) /= 0;
      if not R.Ready then
         return R;
      end if;
      Told := Natural (Status and 16#0F#);
      Whole := (Data'Length - 1) / Point_Size;
      R.Count := Natural'Min (Max_Points, Natural'Min (Told, Whole));
      for K in 1 .. R.Count loop
         At_B := Data'First + 1 + (K - 1) * Point_Size;
         R.Points (K) :=
           (Id   => Natural (Data (At_B) and 16#0F#),
            X    => U16 (At_B + 1),
            Y    => U16 (At_B + 3),
            Size => U16 (At_B + 5));
      end loop;
      return R;
   end Parse;

   function Parse_Config (Data : Byte_Array) return Config_T is
      C : Config_T;
      F : constant Natural := Data'First;

      function U16 (I : Natural) return Natural is
        (Natural (Data (I)) + 256 * Natural (Data (I + 1)));
   begin
      if Data'Length < Config_Size then
         return C;
      end if;
      C.Valid := True;
      C.Version := Data (F);
      C.X_Max := U16 (F + 1);
      C.Y_Max := U16 (F + 3);
      C.Max_Points := Natural (Data (F + 5) and 16#0F#);
      C.Switch_1 := Data (F + 6);
      return C;
   end Parse_Config;

end GT9271_Report;
