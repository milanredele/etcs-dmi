--  ETCS on-board on the bench
--  The tunnel's byte stream (Bench_Tunnel's records) carried in UDP
--  datagrams: cut into pieces, one a datagram, each numbered and
--  checked, so that the receiver gets the stream in order or knows that
--  it lost it. A piece: the sequence u32 (0 at the sender's start, then
--  one more per piece), the length of its bytes u16, the bytes (at most
--  Max_Data: a piece fits Net_UDP.Max_Payload), the CRC-32 of
--  EVC_Config.CRC_32 over everything before it; little endian.
--
--  No retransmission: the bench runs in lock-step, where a piece lost,
--  repeated, overtaken or damaged is a fault of the bench to be seen,
--  not repaired. The receiver takes the pieces in their sequence; the
--  first one that is not the next whole and right one breaks the stream
--  for good (Broken, its reason and the sequence expected), nothing
--  after it being delivered: the turn waiting for it fails visibly.
--
--  Entry points: Put (bytes of the stream into the sender's piece),
--  Cut (the piece ready, as a datagram's payload) on the sender's side;
--  Take (a datagram's payload) on the receiver's, its bytes delivered by
--  the formal of Take_Generic. No I/O, no allocation: it builds for the
--  board's runtime.

with EVC_Bytes; use EVC_Bytes;
with Interfaces; use Interfaces;

package Bench_Pieces is

   Head_Length  : constant := 6;
   Check_Length : constant := 4;
   --  Net_UDP.Max_Payload (1472) less the head and the check
   Max_Data     : constant := 1_462;
   Max_Piece    : constant := Head_Length + Max_Data + Check_Length;

   type Sender_T is record
      Next   : Unsigned_32 := 0;
      Used   : Natural range 0 .. Max_Data := 0;
      --  no initial value: the first Used bytes are those put
      Data   : Byte_Array (1 .. Max_Data);
      Pieces : Natural := 0;
   end record;

   --  Bytes of the stream; Full when the piece holds Max_Data bytes
   --  and the rest of Data is left (Taken bytes taken): the caller cuts
   --  the piece and puts the rest
   procedure Put (S     : in out Sender_T;
                  Data  : Byte_Array;
                  Taken : out Natural);

   --  The piece of the bytes put since the last Cut, as a datagram's
   --  payload Piece (1 .. Length); Length 0 when none was put
   procedure Cut (S      : in out Sender_T;
                  Piece  : out Byte_Array;
                  Length : out Natural)
     with Pre => Piece'First = 1 and then Piece'Length >= Max_Piece;

   type Reason_T is
     (None,
      Short,       -- shorter than a head and a check
      Damaged,     -- the CRC-32 is wrong
      Bad_Length,  -- the length field is not the datagram's
      Repeated,    -- a sequence already taken
      Missing);    -- a sequence past the next one: pieces lost

   type Receiver_T is record
      Expected : Unsigned_32 := 0;
      Broken   : Boolean := False;
      Reason   : Reason_T := None;
      --  the sequence of the piece that broke the stream
      Got      : Unsigned_32 := 0;
      Pieces   : Natural := 0;
   end record;

   --  The piece's bytes when it is the next whole one (Ok), else the
   --  stream broken (R.Broken, R.Reason) and Ok False; once broken,
   --  never Ok again
   procedure Check (R     : in out Receiver_T;
                    Piece : Byte_Array;
                    Ok    : out Boolean)
     with Pre => Piece'First = 1;

   function Image (R : Receiver_T) return String;

end Bench_Pieces;
