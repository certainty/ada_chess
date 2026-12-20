------------------------------------------------------------------------------
-- Polyglot opening book reader.
-- Ported from Haskell Chess/Polyglot.hs.
--
-- Reads Polyglot .bin opening books: a sequence of 16-byte entries
-- (key: Word64, move: Word16, weight: Word16, learn: Word32, all
-- big-endian) sorted by key. Lookups use binary search on the key.
--
-- Polyglot move encoding (16 bits):
--   bits 0-5   = to-square index   (a1 = 0 .. h8 = 63)
--   bits 6-11  = from-square index
--   bits 12-14 = promotion (0 = none, 1 = knight, 2 = bishop,
--                            3 = rook, 4 = queen)
-- Castling is encoded as the king capturing its own rook (e1h1, e1a1,
-- e8h8, e8a8); Decode_Book_Move normalizes these to the king's
-- destination square (e1g1, e1c1, e8g8, e8c8).
------------------------------------------------------------------------------

with Interfaces;
with Chess.Engine;

package Chess.Polyglot
   with SPARK_Mode => Off  -- Randomize uses Float_Random, not SPARK-friendly
is
   use Chess.Engine;

   -- One 16-byte book entry, decoded from big-endian bytes.
   type Book_Entry is record
      Key      : Interfaces.Unsigned_64;
      Raw_Move : Interfaces.Unsigned_16;
      Weight   : Interfaces.Unsigned_16;
      Learn    : Interfaces.Unsigned_32;
   end record;

   -- Maximum number of entries we can hold (fixed-size, no heap).
   Max_Book_Entries : constant := 100_000;

   type Book_Entry_Array is array (Natural range <>) of Book_Entry;

   -- An opening book loaded into memory.
   type Book_Data is record
      Entries : Book_Entry_Array (0 .. Max_Book_Entries - 1);
      Count   : Natural;
      Valid   : Boolean;
   end record;

   -- Decode a raw 16-bit Polyglot move into a Move_Type.
   -- Returns False for null move (a1a1) or invalid promotion codes.
   -- Castling encodings (king captures own rook: e1h1, e1a1, e8h8, e8a8)
   -- are normalized to the king's destination (e1g1, e1c1, e8g8, e8c8).
   procedure Decode_Book_Move
     (Raw     : Interfaces.Unsigned_16;
      M       : out Move_Type;
      Success : out Boolean);

   -- Encode a Move_Type as a raw 16-bit Polyglot move.
   -- Returns False for promotions to king or pawn.
   procedure Encode_Book_Move
     (M       : Move_Type;
      Raw     : out Interfaces.Unsigned_16;
      Success : out Boolean);

   -- Look up a book move for a position. When Randomize is False,
   -- the highest-weight move wins (deterministic). When Randomize is
   -- True, a move is picked at random with probability proportional
   -- to its weight, giving varied openings across games. Weight 0
   -- entries are always skipped. Returns False if not in book.
   procedure Lookup_Book_Move
     (Pos       : Position_Type;
      Book      : Book_Data;
      M         : out Move_Type;
      Success   : out Boolean;
      Randomize : Boolean := False);

   -- Load a Polyglot .bin book file. Returns False on error.
   -- Note: This procedure uses file I/O and is NOT SPARK-mode.
   procedure Read_Book
     (Path    : String;
      Book    : out Book_Data;
      Success : out Boolean);

end Chess.Polyglot;
