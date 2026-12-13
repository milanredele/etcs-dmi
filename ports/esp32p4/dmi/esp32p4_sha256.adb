with Interfaces; use Interfaces;

package body ESP32P4_SHA256 is

   type Words is array (Natural range <>) of Unsigned_32;
   type Bytes is array (Natural range <>) of Unsigned_8;

   K : constant Words (0 .. 63) :=
     (16#428a2f98#, 16#71374491#, 16#b5c0fbcf#, 16#e9b5dba5#,
      16#3956c25b#, 16#59f111f1#, 16#923f82a4#, 16#ab1c5ed5#,
      16#d807aa98#, 16#12835b01#, 16#243185be#, 16#550c7dc3#,
      16#72be5d74#, 16#80deb1fe#, 16#9bdc06a7#, 16#c19bf174#,
      16#e49b69c1#, 16#efbe4786#, 16#0fc19dc6#, 16#240ca1cc#,
      16#2de92c6f#, 16#4a7484aa#, 16#5cb0a9dc#, 16#76f988da#,
      16#983e5152#, 16#a831c66d#, 16#b00327c8#, 16#bf597fc7#,
      16#c6e00bf3#, 16#d5a79147#, 16#06ca6351#, 16#14292967#,
      16#27b70a85#, 16#2e1b2138#, 16#4d2c6dfc#, 16#53380d13#,
      16#650a7354#, 16#766a0abb#, 16#81c2c92e#, 16#92722c85#,
      16#a2bfe8a1#, 16#a81a664b#, 16#c24b8b70#, 16#c76c51a3#,
      16#d192e819#, 16#d6990624#, 16#f40e3585#, 16#106aa070#,
      16#19a4c116#, 16#1e376c08#, 16#2748774c#, 16#34b0bcb5#,
      16#391c0cb3#, 16#4ed8aa4a#, 16#5b9cca4f#, 16#682e6ff3#,
      16#748f82ee#, 16#78a5636f#, 16#84c87814#, 16#8cc70208#,
      16#90befffa#, 16#a4506ceb#, 16#bef9a3f7#, 16#c67178f2#);

   --  The compression of one 64-byte block into the state H
   procedure Compress (H : in out Words; Block : Bytes) is
      W : Words (0 .. 63);
      A, B, C, D, E, F, G, HH, T1, T2, S0, S1 : Unsigned_32;
   begin
      for I in 0 .. 15 loop
         W (I) := Shift_Left (Unsigned_32 (Block (Block'First + 4 * I)), 24)
           or Shift_Left (Unsigned_32 (Block (Block'First + 4 * I + 1)), 16)
           or Shift_Left (Unsigned_32 (Block (Block'First + 4 * I + 2)), 8)
           or Unsigned_32 (Block (Block'First + 4 * I + 3));
      end loop;
      for I in 16 .. 63 loop
         S0 := Rotate_Right (W (I - 15), 7) xor Rotate_Right (W (I - 15), 18)
           xor Shift_Right (W (I - 15), 3);
         S1 := Rotate_Right (W (I - 2), 17) xor Rotate_Right (W (I - 2), 19)
           xor Shift_Right (W (I - 2), 10);
         W (I) := W (I - 16) + S0 + W (I - 7) + S1;
      end loop;
      A := H (0); B := H (1); C := H (2); D := H (3);
      E := H (4); F := H (5); G := H (6); HH := H (7);
      for I in 0 .. 63 loop
         S1 := Rotate_Right (E, 6) xor Rotate_Right (E, 11)
           xor Rotate_Right (E, 25);
         T1 := HH + S1 + ((E and F) xor ((not E) and G)) + K (I) + W (I);
         S0 := Rotate_Right (A, 2) xor Rotate_Right (A, 13)
           xor Rotate_Right (A, 22);
         T2 := S0 + ((A and B) xor (A and C) xor (B and C));
         HH := G; G := F; F := E; E := D + T1;
         D := C; C := B; B := A; A := T1 + T2;
      end loop;
      H (0) := H (0) + A; H (1) := H (1) + B; H (2) := H (2) + C;
      H (3) := H (3) + D; H (4) := H (4) + E; H (5) := H (5) + F;
      H (6) := H (6) + G; H (7) := H (7) + HH;
   end Compress;

   function Digest (Addr : System.Address; Length : Natural) return String
   is
      Data : constant Bytes (0 .. Length - 1)
        with Import, Address => Addr;
      H : Words (0 .. 7) :=
        (16#6a09e667#, 16#bb67ae85#, 16#3c6ef372#, 16#a54ff53a#,
         16#510e527f#, 16#9b05688c#, 16#1f83d9ab#, 16#5be0cd19#);
      Full : constant Natural := Length / 64;
      Tail : Bytes (0 .. 127) := (others => 0);
      Rest : constant Natural := Length mod 64;
      Last : Natural;
      Bits : constant Unsigned_64 := Unsigned_64 (Length) * 8;
      Hex_Digits : constant String := "0123456789abcdef";
      Result : String (1 .. 64);
   begin
      for N in 0 .. Full - 1 loop
         Compress (H, Data (64 * N .. 64 * N + 63));
      end loop;
      for I in 0 .. Rest - 1 loop
         Tail (I) := Data (64 * Full + I);
      end loop;
      Tail (Rest) := 16#80#;
      Last := (if Rest < 56 then 63 else 127);
      for I in 0 .. 7 loop
         Tail (Last - I) := Unsigned_8 (Shift_Right (Bits, 8 * I) and 16#FF#);
      end loop;
      Compress (H, Tail (0 .. 63));
      if Last = 127 then
         Compress (H, Tail (64 .. 127));
      end if;
      for I in 0 .. 7 loop
         for J in 0 .. 7 loop
            Result (8 * I + J + 1) :=
              Hex_Digits (Natural (Shift_Right (H (I), 28 - 4 * J)
                                     and 16#F#) + 1);
         end loop;
      end loop;
      return Result;
   end Digest;

end ESP32P4_SHA256;
