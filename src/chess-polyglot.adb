------------------------------------------------------------------------------
-- Polyglot opening book reader.
-- Ported from Haskell Chess/Polyglot.hs.
--
-- The book is held in a fixed-size buffer (no heap): Read_Book loads at
-- most Max_Book_Entries entries from the file. Entries are kept in their
-- on-disk (key-sorted) order and searched with binary search.
------------------------------------------------------------------------------

with Ada.Streams;
with Ada.Streams.Stream_IO;
with Ada.Numerics.Float_Random;
with Ada.Calendar;
with Chess.Engine.Zobrist;

with Interfaces;  use Interfaces;

package body Chess.Polyglot
   with SPARK_Mode => Off  -- Randomize uses Float_Random
is

   -- Random generator for weighted book move selection. Seeded once
   -- from the clock on first use.
   Rand_Gen : Ada.Numerics.Float_Random.Generator;
   Rand_Seeded : Boolean := False;

   procedure Ensure_Rand_Seeded is
      use Ada.Calendar;
      -- Seconds since midnight, scaled by 1000 for sub-second variation.
      Secs : constant Integer := Integer (Seconds (Clock));
      Seed : constant Integer := (Secs * 1000) mod 2_000_000_000;
   begin
      if not Rand_Seeded then
         Ada.Numerics.Float_Random.Reset (Rand_Gen, Seed);
         Rand_Seeded := True;
      end if;
   end Ensure_Rand_Seeded;

   -- Null move placeholder used for out parameters on failure paths.
   Null_Move : constant Move_Type :=
     (Source    => (File => A, Rank => 1),
      Target    => (File => A, Rank => 1),
      Promotion => No_Promotion);

   ---------------------------------------------------------------------------
   -- Decode a raw 16-bit Polyglot move into a Move_Type.
   --
   -- Bit layout: bits 0-5 to-square, 6-11 from-square, 12-14 promotion
   -- (0 = none, 1 = knight, 2 = bishop, 3 = rook, 4 = queen).
   -- Returns False for the null move (from = to, also used for piece drops
   -- in Chess960 books) and for invalid promotion codes (5..7).
   -- Castling encodings (king captures own rook) are normalized to the
   -- king's destination square.
   ---------------------------------------------------------------------------

   procedure Decode_Book_Move
     (Raw     : Unsigned_16;
      M       : out Move_Type;
      Success : out Boolean)
   is
      To_Idx    : constant Natural := Natural (Raw and 16#003F#);
      From_Idx  : constant Natural :=
        Natural (Shift_Right (Raw, 6) and 16#003F#);
      Promo     : constant Unsigned_16 := Shift_Right (Raw, 12) and 16#0007#;
      From      : Square_Type;
      To        : Square_Type;
      Promo_Val : Promotion_Type;
   begin
      M       := Null_Move;
      Success := False;

      case Promo is
         when 0 => Promo_Val := No_Promotion;
         when 1 => Promo_Val := Promote_To_Knight;
         when 2 => Promo_Val := Promote_To_Bishop;
         when 3 => Promo_Val := Promote_To_Rook;
         when 4 => Promo_Val := Promote_To_Queen;
         when others =>
            -- Promotion codes 5..7 are invalid.
            return;
      end case;

      -- Null move (a1a1).
      if From_Idx = To_Idx then
         return;
      end if;

      From := Index_To_Square (From_Idx);
      To   := Index_To_Square (To_Idx);

      -- Normalize castling: king-captures-own-rook (e1h1, e1a1, e8h8,
      -- e8a8) becomes the king's destination (e1g1, e1c1, e8g8, e8c8).
      if Promo_Val = No_Promotion then
         if From = (File => E, Rank => 1)
           and then To = (File => H, Rank => 1)
         then
            To := (File => G, Rank => 1);
         elsif From = (File => E, Rank => 1)
           and then To = (File => A, Rank => 1)
         then
            To := (File => C, Rank => 1);
         elsif From = (File => E, Rank => 8)
           and then To = (File => H, Rank => 8)
         then
            To := (File => G, Rank => 8);
         elsif From = (File => E, Rank => 8)
           and then To = (File => A, Rank => 8)
         then
            To := (File => C, Rank => 8);
         end if;
      end if;

      M := (Source => From, Target => To, Promotion => Promo_Val);
      Success := True;
   end Decode_Book_Move;

   ---------------------------------------------------------------------------
   -- Encode a Move_Type as a raw 16-bit Polyglot move (the inverse of
   -- Decode_Book_Move for ordinary moves). The move is encoded as given;
   -- castling must already be in Polyglot's king-captures-rook form.
   --
   -- Promotion_Type has no king or pawn values, so every promotion is
   -- encodable and Success is always True (unlike the Haskell original,
   -- where Maybe PieceKind could hold King or Pawn).
   ---------------------------------------------------------------------------

   procedure Encode_Book_Move
     (M       : Move_Type;
      Raw     : out Unsigned_16;
      Success : out Boolean)
   is
      Promo_Code : Unsigned_16;
   begin
      case M.Promotion is
         when No_Promotion      => Promo_Code := 0;
         when Promote_To_Knight => Promo_Code := 1;
         when Promote_To_Bishop => Promo_Code := 2;
         when Promote_To_Rook   => Promo_Code := 3;
         when Promote_To_Queen  => Promo_Code := 4;
      end case;

      Raw := Unsigned_16 (Square_Index (M.Target))
        or Shift_Left (Unsigned_16 (Square_Index (M.Source)), 6)
        or Shift_Left (Promo_Code, 12);
      Success := True;
   end Encode_Book_Move;

   ---------------------------------------------------------------------------
   -- Look up the best book move for a position.
   --
   -- Among all entries matching the position's Polyglot key, entries with
   -- weight 0 are skipped (the Polyglot convention for "deleted" moves)
   -- and the move with the highest weight wins; ties are broken by book
   -- order. Returns False when the position is not in the book or no
   -- matching entry has a decodable move.
   ---------------------------------------------------------------------------

   procedure Lookup_Book_Move
     (Pos       : Position_Type;
      Book      : Book_Data;
      M         : out Move_Type;
      Success   : out Boolean;
      Randomize : Boolean := False)
   is
      Key       : constant Unsigned_64 := Chess.Engine.Zobrist.Hash (Pos);
      Count     : Natural;
      Lo        : Natural;
      Hi        : Natural;
      Mid       : Natural;
      Idx       : Natural;
      Decoded   : Move_Type;
      Ok        : Boolean;

      -- Candidate moves for weighted random selection.
      Max_Candidates : constant := 64;
      Cand_Moves     : array (1 .. Max_Candidates) of Move_Type;
      Cand_Weights   : array (1 .. Max_Candidates) of Natural;
      Cand_Count     : Natural := 0;
      Total_Weight   : Natural := 0;

      Best_Weight : Unsigned_16 := 0;
      Best_Move   : Move_Type := Null_Move;
      Found       : Boolean := False;
   begin
      M       := Null_Move;
      Success := False;

      if not Book.Valid then
         return;
      end if;

      -- Clamp to the fixed buffer size.
      if Book.Count > Max_Book_Entries then
         Count := Max_Book_Entries;
      else
         Count := Book.Count;
      end if;

      if Count = 0 then
         return;
      end if;

      -- Binary search: lower bound, the first index whose key >= Key.
      Lo := 0;
      Hi := Count;
      while Lo < Hi loop
         Mid := (Lo + Hi) / 2;
         if Book.Entries (Mid).Key < Key then
            Lo := Mid + 1;
         else
            Hi := Mid;
         end if;
      end loop;

      -- Scan all entries with the matching key.
      Idx := Lo;
      while Idx < Count
        and then Book.Entries (Idx).Key = Key
      loop
         if Book.Entries (Idx).Weight > 0 then
            Decode_Book_Move (Book.Entries (Idx).Raw_Move, Decoded, Ok);
            if Ok then
               if Randomize then
                  -- Collect candidates for weighted random selection.
                  if Cand_Count < Max_Candidates then
                     Cand_Count := Cand_Count + 1;
                     Cand_Moves (Cand_Count) := Decoded;
                     Cand_Weights (Cand_Count) :=
                       Natural (Book.Entries (Idx).Weight);
                     Total_Weight := Total_Weight
                       + Natural (Book.Entries (Idx).Weight);
                  end if;
               else
                  -- Deterministic: highest weight wins.
                  if not Found
                    or else Book.Entries (Idx).Weight > Best_Weight
                  then
                     Found       := True;
                     Best_Weight := Book.Entries (Idx).Weight;
                     Best_Move   := Decoded;
                  end if;
               end if;
            end if;
         end if;
         Idx := Idx + 1;
      end loop;

      if Randomize then
         if Cand_Count > 0 and then Total_Weight > 0 then
            Ensure_Rand_Seeded;
            declare
               R      : constant Float :=
                 Ada.Numerics.Float_Random.Random (Rand_Gen);
               Target : constant Natural :=
                 Natural (R * Float (Total_Weight));
               Acc    : Natural := 0;
            begin
               for I in 1 .. Cand_Count loop
                  Acc := Acc + Cand_Weights (I);
                  if Acc > Target then
                     M       := Cand_Moves (I);
                     Success := True;
                     return;
                  end if;
               end loop;
               -- Fallback: last candidate (shouldn't happen).
               M       := Cand_Moves (Cand_Count);
               Success := True;
            end;
         end if;
      elsif Found then
         M       := Best_Move;
         Success := True;
      end if;
   end Lookup_Book_Move;

   ---------------------------------------------------------------------------
   -- Load a Polyglot .bin book file into the fixed-size buffer.
   -- Returns False on error: file not found, size not a multiple of the
   -- 16-byte entry size, or a short read. If the file holds more than
   -- Max_Book_Entries entries, only the first Max_Book_Entries are loaded.
   --
   -- NOT SPARK-mode: this procedure does file I/O.
   ---------------------------------------------------------------------------

   procedure Read_Book
     (Path    : String;
      Book    : out Book_Data;
      Success : out Boolean)
     with SPARK_Mode => Off
   is
      -- Renamed (not use'd) because Chess.File_Type would clash with
      -- Ada.Streams.Stream_IO's declarations; the use type clauses make
      -- only the operators directly visible, not the type names.
      package SIO renames Ada.Streams.Stream_IO;

      use type Ada.Streams.Stream_Element_Offset;
      use type Ada.Streams.Stream_IO.Count;

      File : SIO.File_Type;
      Buf  : Ada.Streams.Stream_Element_Array (1 .. 16);
      Last : Ada.Streams.Stream_Element_Offset;
      N    : Natural := 0;

      -- Read a big-endian word of Len bytes starting at Buf (Off).
      function BE_Word
        (Off, Len : Ada.Streams.Stream_Element_Offset) return Unsigned_64
      is
         R : Unsigned_64 := 0;
      begin
         for I in 0 .. Len - 1 loop
            R := Shift_Left (R, 8) or Unsigned_64 (Buf (Off + I));
         end loop;
         return R;
      end BE_Word;
   begin
      Book := (Entries => [others =>
                 (Key => 0, Raw_Move => 0, Weight => 0, Learn => 0)],
              Count   => 0,
              Valid   => False);
      Success := False;

      begin
         SIO.Open (File, SIO.In_File, Path);
      exception
         when others =>
            -- File does not exist or cannot be opened.
            return;
      end;

      begin
         -- The file size must be a multiple of the 16-byte entry size.
         if SIO.Size (File) mod 16 /= 0 then
            SIO.Close (File);
            return;
         end if;

         while not SIO.End_Of_File (File)
           and then N < Max_Book_Entries
         loop
            SIO.Read (File, Buf, Last);
            if Last /= Buf'Last then
               -- Short read: corrupt file.
               SIO.Close (File);
               return;
            end if;
            Book.Entries (N) :=
              (Key      => BE_Word (1, 8),
               Raw_Move => Unsigned_16 (BE_Word (9, 2)),
               Weight   => Unsigned_16 (BE_Word (11, 2)),
               Learn    => Unsigned_32 (BE_Word (13, 4)));
            N := N + 1;
         end loop;

         SIO.Close (File);
      exception
         when others =>
            if SIO.Is_Open (File) then
               SIO.Close (File);
            end if;
            Book.Count := 0;
            Book.Valid := False;
            Success    := False;
            return;
      end;

      Book.Count := N;
      Book.Valid := True;
      Success    := True;
   end Read_Book;

end Chess.Polyglot;
