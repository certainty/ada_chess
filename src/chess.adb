package body Chess
   with SPARK_Mode => On
is

   procedure Offset_Square
     (S      : Square_Type;
      DF     : Integer;
      DR     : Integer;
      Result : out Square_Type;
      Valid  : out Boolean)
   is
      New_File_Idx : constant Integer := File_Type'Pos (S.File) + DF;
      New_Rank     : constant Integer := Natural (S.Rank) + DR;
   begin
      Result := S;
      Valid := False;
      if New_File_Idx >= 0 and New_File_Idx <= 7
        and New_Rank >= 1 and New_Rank <= 8
      then
         Result := (File => File_Type'Val (New_File_Idx),
                    Rank => Rank_Type (New_Rank));
         Valid := True;
      end if;
   end Offset_Square;

   ---------------------------------------------------------------------------
   -- Character <-> piece mapping
   ---------------------------------------------------------------------------

   procedure Char_To_Piece
     (C       : Character;
      Piece   : out Piece_Type;
      Success : out Boolean)
   is
   begin
      Success := True;
      case C is
         when 'P' => Piece := WHT (Pawn);
         when 'N' => Piece := WHT (Knight);
         when 'B' => Piece := WHT (Bishop);
         when 'R' => Piece := WHT (Rook);
         when 'Q' => Piece := WHT (Queen);
         when 'K' => Piece := WHT (King);
         when 'p' => Piece := BLK (Pawn);
         when 'n' => Piece := BLK (Knight);
         when 'b' => Piece := BLK (Bishop);
         when 'r' => Piece := BLK (Rook);
         when 'q' => Piece := BLK (Queen);
         when 'k' => Piece := BLK (King);
         when others =>
            Piece := WHT (Pawn);
            Success := False;
      end case;
   end Char_To_Piece;

   function Piece_To_Char (Piece : Piece_Type) return Character is
      Base : constant Character :=
        (case Piece.Kind is
            when Pawn   => 'P',
            when Knight => 'N',
            when Bishop => 'B',
            when Rook   => 'R',
            when Queen  => 'Q',
            when King   => 'K');
   begin
      if Piece.Color = Light then
         return Base;
      else
         return Character'Val (Character'Pos (Base) + 32);  -- to lowercase
      end if;
   end Piece_To_Char;

   procedure Char_To_File
     (C       : Character;
      F       : out File_Type;
      Success : out Boolean)
   is
   begin
      Success := True;
      case C is
         when 'a' | 'A' => F := File_Type'Val (0);
         when 'b' | 'B' => F := File_Type'Val (1);
         when 'c' | 'C' => F := File_Type'Val (2);
         when 'd' | 'D' => F := File_Type'Val (3);
         when 'e' | 'E' => F := File_Type'Val (4);
         when 'f' | 'F' => F := File_Type'Val (5);
         when 'g' | 'G' => F := File_Type'Val (6);
         when 'h' | 'H' => F := File_Type'Val (7);
         when others =>
            F := File_Type'Val (0);
            Success := False;
      end case;
   end Char_To_File;

end Chess;
