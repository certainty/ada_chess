------------------------------------------------------------------------------
-- Zobrist/Polyglot hashing for chess positions.
-- Ported from Haskell Chess.Polyglot.Random and Chess.Engine.zobristHash.
------------------------------------------------------------------------------

with Chess.Engine.Bitboards;

with Interfaces;  use Interfaces;

package body Chess.Engine.Zobrist
   with SPARK_Mode => On
is
   use Chess.Engine.Bitboards;

   ---------------------------------------------------------------------------
   -- Piece index into the Polyglot table: kindIndex * 2 + colorIndex
   -- kindIndex: Pawn=0, Knight=1, Bishop=2, Rook=3, Queen=4, King=5
   -- colorIndex: Dark=0, Light=1
   ---------------------------------------------------------------------------

   function Piece_Index (Color : Color_Type; Kind : Kind_Type) return Natural is
      Kind_Idx : constant Natural :=
        (case Kind is
            when Pawn   => 0,
            when Knight => 1,
            when Bishop => 2,
            when Rook   => 3,
            when Queen  => 4,
            when King   => 5);
      Color_Idx : constant Natural :=
        (case Color is when Dark => 0, when Light => 1);
   begin
      return Kind_Idx * 2 + Color_Idx;
   end Piece_Index;

   ---------------------------------------------------------------------------
   -- XOR all set bits of a bitboard into the hash, using the given
   -- piece index base (64 * pieceIndex).
   ---------------------------------------------------------------------------

   procedure Xor_Piece_Bits
     (BB        : Bitboard;
      Base_Idx  : Natural;
      Acc       : in out Unsigned_64)
   is
      Idx : Natural;
      B   : Bitboard := BB;
   begin
      while B /= 0 loop
         Idx := Bitscan_Forward (B);
         Acc := Acc xor Polyglot_Random (Base_Idx + Idx);
         B := Clear_Lowest_Bit (B);
      end loop;
   end Xor_Piece_Bits;

   ---------------------------------------------------------------------------
   -- Compute the Zobrist/Polyglot hash of a position.
   ---------------------------------------------------------------------------

   function Hash (Pos : Position_Type) return Unsigned_64 is
      Result    : Unsigned_64 := 0;
      Ep_File   : Natural;
      Ep_Rank   : Natural;
      Push_Rank : Integer;
      Mover     : Color_Type;
      Adj_File  : Integer;
      Check_Sq  : Square_Type;
      Piece     : Piece_Type;
      Found     : Boolean;
      Can_Cap   : Boolean := False;
   begin
      -- Piece-square hashes: for each color, each piece kind, each square
      Xor_Piece_Bits (Pos.Light.Pawns,   64 * Piece_Index (Light, Pawn),   Result);
      Xor_Piece_Bits (Pos.Light.Knights, 64 * Piece_Index (Light, Knight), Result);
      Xor_Piece_Bits (Pos.Light.Bishops, 64 * Piece_Index (Light, Bishop), Result);
      Xor_Piece_Bits (Pos.Light.Rooks,   64 * Piece_Index (Light, Rook),   Result);
      Xor_Piece_Bits (Pos.Light.Queens,  64 * Piece_Index (Light, Queen),  Result);
      Xor_Piece_Bits (Pos.Light.King,    64 * Piece_Index (Light, King),   Result);

      Xor_Piece_Bits (Pos.Dark.Pawns,   64 * Piece_Index (Dark, Pawn),   Result);
      Xor_Piece_Bits (Pos.Dark.Knights, 64 * Piece_Index (Dark, Knight), Result);
      Xor_Piece_Bits (Pos.Dark.Bishops, 64 * Piece_Index (Dark, Bishop), Result);
      Xor_Piece_Bits (Pos.Dark.Rooks,   64 * Piece_Index (Dark, Rook),   Result);
      Xor_Piece_Bits (Pos.Dark.Queens,  64 * Piece_Index (Dark, Queen),  Result);
      Xor_Piece_Bits (Pos.Dark.King,    64 * Piece_Index (Dark, King),   Result);

      -- Castling rights (indices 768..771)
      if Pos.Castling.Light_Kingside then
         Result := Result xor Polyglot_Random (768);
      end if;
      if Pos.Castling.Light_Queenside then
         Result := Result xor Polyglot_Random (769);
      end if;
      if Pos.Castling.Dark_Kingside then
         Result := Result xor Polyglot_Random (770);
      end if;
      if Pos.Castling.Dark_Queenside then
         Result := Result xor Polyglot_Random (771);
      end if;

      -- En passant: hashed only if a pawn of the side to move can
      -- actually capture en passant (adjacent file check).
      if Pos.En_Passant_Valid then
         Ep_File := File_Type'Pos (Pos.En_Passant_Target.File);
         Ep_Rank := Natural (Pos.En_Passant_Target.Rank);
         Mover := Player_Color (Pos.Side_To_Move);

         -- The pushed pawn is one rank below the target for Light to move
         -- (Dark just pushed), one rank above for Dark to move.
         Push_Rank := (case Pos.Side_To_Move is
                          when Player_A => Integer (Ep_Rank) - 1,
                          when Player_B => Integer (Ep_Rank) + 1);

         if Push_Rank >= 1 and then Push_Rank <= 8 then
            -- Check adjacent files for a pawn of the side to move
            for DF in -1 .. 1 loop
               if DF /= 0 then
                  Adj_File := Integer (Ep_File) + DF;
                  if Adj_File >= 0 and then Adj_File <= 7 then
                     Check_Sq := (File => File_Type'Val (Adj_File),
                                  Rank => Rank_Type (Push_Rank));
                     Get_Square (Pos, Check_Sq, Piece, Found);
                     if Found
                       and then Piece.Color = Mover
                       and then Piece.Kind = Pawn
                     then
                        Can_Cap := True;
                     end if;
                  end if;
               end if;
            end loop;
         end if;

         if Can_Cap then
            Result := Result xor Polyglot_Random (772 + Ep_File);
         end if;
      end if;

      -- Side to move: hash when Light (Player_A) is to move
      if Pos.Side_To_Move = Player_A then
         Result := Result xor Polyglot_Random (780);
      end if;

      return Result;
   end Hash;

   ---------------------------------------------------------------------------
   -- Compute hash of current position and push it onto the history stack.
   ---------------------------------------------------------------------------

   procedure Push_History (Pos : in out Position_Type) is
   begin
      Pos.History (Pos.History_Count) := Hash (Pos);
      Pos.History_Count := Pos.History_Count + 1;
   end Push_History;

end Chess.Engine.Zobrist;
