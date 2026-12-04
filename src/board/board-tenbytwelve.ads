with Interfaces;

package Board.TenByTwelve is
   type Square is private;
   type Square_Index is range 0 .. 119;
   type Repr is array (Square_Index) of Square;

   --  Compute the index into the board given the File and Rank.
   function To_Index (File : File_Type; Rank : Rank_Type) return Square_Index;
   function Start_Position return Repr;
   
   Empty     : constant Square;
   Off_Board : constant Square;

   function Pack
     (Kind       : Piece_Type;
      Color      : Color_Type := Black;
      Has_Moved  : Boolean := False;
      Can_Castle : Boolean := False) return Square;

    function Kind_Of (P : Square) return Piece_Type;

    function Color_Of (P : Square) return Color_Type;

    function Has_Moved (P : Square) return Boolean;

    function Can_Castle (P : Square) return Boolean;

   function Project(B : Repr) return View;

private
   subtype Raw_Square is Interfaces.Unsigned_8;
   type Square is new Raw_Square;

   --  Square values
   --  #FF the border (off board locations)
   Off_Board : constant Square := 16#FF#;
   Empty     : constant Square := 16#00#;

   --  Bits in other values
   --
   --  7 => Color of peace (1 white, 0 black)
   --  6 => Not used
   --  5 => Not used
   --  4 => flag castle (only for kings)
   --  3 => flag piece has moved
   --  2-0 Piece type
   --  1 => pawn
   --  2 => knight
   --  3 => bishop
   --  4 => rook
   --  5 => queen
   --  6 => king
   --  7 => not used
   --  0 => empty square

   --  Bit masks
   Color_Mask  : constant Square := 16#80#;
   Castle_Mask : constant Square := 16#10#;
   Moved_Mask  : constant Square := 16#08#;
   Piece_Mask  : constant Square := 16#07#;

end Board.TenByTwelve;
