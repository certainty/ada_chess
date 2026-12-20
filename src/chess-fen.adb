------------------------------------------------------------------------------
-- FEN parsing body. Reference: Haskell Chess/FEN.hs (fenToPosition).
--
-- Fixed-size buffers only (no heap allocation). Errors are reported
-- through a package-level buffer read by Last_Error.
------------------------------------------------------------------------------

with Chess.Engine.Bitboards;

package body Chess.FEN
   with SPARK_Mode => Off  -- Position_To_FEN builds strings, not SPARK-friendly
is
   use Chess.Engine.Bitboards;

   ---------------------------------------------------------------------------
   -- Error reporting
   ---------------------------------------------------------------------------

   Max_Error_Length : constant := 256;

   Error_Buf : String (1 .. Max_Error_Length) := (others => ' ');
   Error_Len : Natural range 0 .. Max_Error_Length := 0;

   procedure Set_Error (Msg : String) is
      L : Natural;
   begin
      L := (if Msg'Length < Max_Error_Length
            then Msg'Length
            else Max_Error_Length);
      Error_Buf := [others => ' '];
      if L > 0 then
         Error_Buf (1 .. L) := Msg (Msg'First .. Msg'First + L - 1);
      end if;
      Error_Len := L;
   end Set_Error;

   function Last_Error return String is
     (Error_Buf (1 .. Error_Len));

   ---------------------------------------------------------------------------
   -- Field splitting (equivalent of Haskell's `words`)
   ---------------------------------------------------------------------------

   Max_Fields    : constant := 6;
   Max_Field_Len : constant := 128;

   type Field_Type is record
      Data : String (1 .. Max_Field_Len);
      Len  : Natural range 0 .. Max_Field_Len;
   end record;

   Empty_Field : constant Field_Type :=
     (Data => [others => ' '], Len => 0);

   type Field_List is array (1 .. Max_Fields) of Field_Type;

   function Field_Image (F : Field_Type) return String is
     (F.Data (1 .. F.Len));

   function Is_Separator (C : Character) return Boolean is
     (C = ' ' or C = ASCII.HT or C = ASCII.LF or C = ASCII.CR);

   procedure Split_Fields
     (Input    : String;
      Fields   : out Field_List;
      Count    : out Natural;
      Too_Long : out Boolean)
   is
      I     : Natural := Input'First;
      Start : Natural;
      Len   : Natural;
   begin
      Fields   := [others => Empty_Field];
      Count    := 0;
      Too_Long := False;

      while I <= Input'Last loop
         -- Skip separators between fields.
         while I <= Input'Last and then Is_Separator (Input (I)) loop
            I := I + 1;
         end loop;
         exit when I > Input'Last;

         -- Find the end of the current field.
         Start := I;
         while I <= Input'Last and then not Is_Separator (Input (I)) loop
            I := I + 1;
         end loop;
         Len := I - Start;

         if Len > Max_Field_Len then
            Too_Long := True;
            Len := Max_Field_Len;
         end if;

         if Count < Max_Fields then
            Count := Count + 1;
            Fields (Count).Data (1 .. Len) :=
              Input (Start .. Start + Len - 1);
            Fields (Count).Len := Len;
         else
            -- Keep counting so the error message reports the true count.
            Count := Count + 1;
         end if;
      end loop;
   end Split_Fields;

   ---------------------------------------------------------------------------
   -- Field 2: side to move ('w' = Light/Player_A, 'b' = Dark/Player_B)
   ---------------------------------------------------------------------------

   procedure Parse_Side
     (F       : Field_Type;
      Side    : out Player_Type;
      Success : out Boolean)
   is
      S : constant String := Field_Image (F);
   begin
      if S = "w" then
         Side    := Player_A;
         Success := True;
      elsif S = "b" then
         Side    := Player_B;
         Success := True;
      else
         Side    := Player_A;
         Success := False;
         Set_Error ("invalid side to move: '" & S &
                    "' (expected ""w"" or ""b"")");
      end if;
   end Parse_Side;

   ---------------------------------------------------------------------------
   -- Field 3: castling rights ('-' or a subset of KQkq)
   ---------------------------------------------------------------------------

   procedure Parse_Castling
     (F       : Field_Type;
      Rights  : out Castling_Rights_Type;
      Success : out Boolean)
   is
      S : constant String := Field_Image (F);
   begin
      Rights  := No_Castling_Rights;
      Success := True;

      if S = "-" then
         return;
      end if;

      for I in S'Range loop
         case S (I) is
            when 'K' => Rights.Light_Kingside  := True;
            when 'Q' => Rights.Light_Queenside := True;
            when 'k' => Rights.Dark_Kingside   := True;
            when 'q' => Rights.Dark_Queenside  := True;
            when others =>
               Rights  := No_Castling_Rights;
               Success := False;
               Set_Error ("invalid castling rights character '" &
                          S (I) & "'");
               return;
         end case;
      end loop;
   end Parse_Castling;

   ---------------------------------------------------------------------------
   -- Field 4: en passant target square ('-' or a square like 'e3').
   -- Taken unconditionally, exactly as recorded in the string.
   ---------------------------------------------------------------------------

   procedure Parse_En_Passant
     (F       : Field_Type;
      Valid   : out Boolean;
      Target  : out Square_Type;
      Success : out Boolean)
   is
      S : constant String := Field_Image (F);
   begin
      Valid   := False;
      Target  := (File => A, Rank => 1);
      Success := True;

      if S = "-" then
         return;
      end if;

      if S'Length = 2
        and then S (S'First) in 'a' .. 'h'
        and then S (S'First + 1) in '1' .. '8'
      then
         Valid  := True;
         Target :=
           (File => File_Type'Val
              (Character'Pos (S (S'First)) - Character'Pos ('a')),
            Rank => Rank_Type
              (Character'Pos (S (S'First + 1)) - Character'Pos ('0')));
      else
         Success := False;
         Set_Error ("invalid en passant field: '" & S & "'");
      end if;
   end Parse_En_Passant;

   ---------------------------------------------------------------------------
   -- Field 5: halfmove clock (non-negative integer)
   ---------------------------------------------------------------------------

   procedure Parse_Halfmove
     (F       : Field_Type;
      Clock   : out Natural;
      Success : out Boolean)
   is
      S : constant String := Field_Image (F);
      V : Natural := 0;
      D : Natural;
   begin
      Clock   := 0;
      Success := True;

      if S'Length = 0 then
         Success := False;
         Set_Error ("invalid halfmove clock: expected a non-negative integer");
         return;
      end if;

      for I in S'Range loop
         if S (I) not in '0' .. '9' then
            Success := False;
            Set_Error ("invalid halfmove clock: '" & S &
                       "' (expected a non-negative integer)");
            return;
         end if;
         D := Character'Pos (S (I)) - Character'Pos ('0');
         -- Guard against overflow before multiplying.
         if V > (Natural'Last - D) / 10 then
            Success := False;
            Set_Error ("halfmove clock out of range: '" & S & "'");
            return;
         end if;
         V := V * 10 + D;
      end loop;

      Clock := V;
   end Parse_Halfmove;

   ---------------------------------------------------------------------------
   -- Field 1: piece placement (ranks 8 down to 1, separated by '/').
   -- Digits 1-8 count empty squares; letters are pieces
   -- (uppercase = Light, lowercase = Dark).
   ---------------------------------------------------------------------------

   Max_Pieces : constant := 64;

   type Piece_Entry is record
      Sq    : Square_Type;
      Piece : Piece_Type;
   end record;

   type Piece_List is array (1 .. Max_Pieces) of Piece_Entry;

   procedure Parse_Placement
     (F       : Field_Type;
      Pieces  : out Piece_List;
      Count   : out Natural;
      Success : out Boolean)
   is
      S          : constant String := Field_Image (F);
      Idx        : Natural := S'First;
      Rank_Num   : Integer := 8;
      File_Idx   : Natural := 0;
      Rank_Count : Natural := 1;
      C          : Character;
      Piece      : Piece_Type;
      Piece_OK   : Boolean;
      Skip       : Natural;
   begin
      Pieces  := [others => (Sq    => (File => A, Rank => 1),
                             Piece => WHT (Pawn))];
      Count   := 0;
      Success := True;

      if S'Length = 0 then
         Success := False;
         Set_Error ("empty piece placement field");
         return;
      end if;

      -- Count the ranks up front; there must be exactly 8.
      for I in S'Range loop
         if S (I) = '/' then
            Rank_Count := Rank_Count + 1;
         end if;
      end loop;
      if Rank_Count /= 8 then
         Success := False;
         Set_Error ("piece placement must have 8 ranks, got" &
                    Natural'Image (Rank_Count));
         return;
      end if;

      while Idx <= S'Last loop
         C := S (Idx);

         if C = '/' then
            -- A rank must cover exactly 8 squares before the separator.
            if File_Idx /= 8 then
               Success := False;
               Set_Error ("rank" & Integer'Image (Rank_Num) & " covers" &
                          Natural'Image (File_Idx) & " squares, expected 8");
               return;
            end if;
            Rank_Num := Rank_Num - 1;
            File_Idx := 0;

         elsif C in '1' .. '8' then
            Skip := Character'Pos (C) - Character'Pos ('0');
            if File_Idx + Skip > 8 then
               Success := False;
               Set_Error ("rank" & Integer'Image (Rank_Num) &
                          " overflows past the h-file");
               return;
            end if;
            File_Idx := File_Idx + Skip;

         else
            Char_To_Piece (C, Piece, Piece_OK);
            if not Piece_OK then
               Success := False;
               Set_Error ("invalid piece character '" & C & "' in rank" &
                          Integer'Image (Rank_Num));
               return;
            end if;
            if File_Idx >= 8 then
               Success := False;
               Set_Error ("rank" & Integer'Image (Rank_Num) &
                          " overflows past the h-file");
               return;
            end if;
            if Count < Max_Pieces then
               Count := Count + 1;
               Pieces (Count) :=
                 (Sq    => (File => File_Type'Val (File_Idx),
                            Rank => Rank_Type (Rank_Num)),
                  Piece => Piece);
            end if;
            File_Idx := File_Idx + 1;
         end if;

         Idx := Idx + 1;
      end loop;

      -- The last rank has no trailing separator; check it here.
      if File_Idx /= 8 then
         Success := False;
         Set_Error ("rank" & Integer'Image (Rank_Num) & " covers" &
                    Natural'Image (File_Idx) & " squares, expected 8");
         return;
      end if;
   end Parse_Placement;

   ---------------------------------------------------------------------------
   -- Main entry point
   ---------------------------------------------------------------------------

   procedure Parse
     (Input   : String;
      Pos     : out Position_Type;
      Success : out Boolean)
   is
      Fields      : Field_List;
      Field_Count : Natural;
      Too_Long    : Boolean;

      Pieces      : Piece_List;
      Piece_Count : Natural;
      Side        : Player_Type;
      Rights      : Castling_Rights_Type;
      EP_Valid    : Boolean;
      EP_Target   : Square_Type;
      Clock       : Natural;
      OK          : Boolean;
   begin
      Success := False;
      Pos     := Empty_Position (Player_A);
      Set_Error ("");

      Split_Fields (Input, Fields, Field_Count, Too_Long);

      if Too_Long then
         Set_Error ("FEN field too long (max" &
                    Natural'Image (Max_Field_Len) & " characters)");
         return;
      end if;

      if Field_Count < 4 or Field_Count > 6 then
         Set_Error ("expected 4-6 FEN fields, got" &
                    Natural'Image (Field_Count) & ": '" & Input & "'");
         return;
      end if;

      -- Field 1: piece placement
      Parse_Placement (Fields (1), Pieces, Piece_Count, OK);
      if not OK then
         return;
      end if;

      -- Field 2: side to move
      Parse_Side (Fields (2), Side, OK);
      if not OK then
         return;
      end if;

      -- Field 3: castling rights
      Parse_Castling (Fields (3), Rights, OK);
      if not OK then
         return;
      end if;

      -- Field 4: en passant target
      Parse_En_Passant (Fields (4), EP_Valid, EP_Target, OK);
      if not OK then
         return;
      end if;

      -- Field 5: halfmove clock (defaults to 0 when omitted).
      -- Field 6: fullmove number — accepted but ignored.
      if Field_Count >= 5 then
         Parse_Halfmove (Fields (5), Clock, OK);
         if not OK then
            return;
         end if;
      else
         Clock := 0;
      end if;

      -- Build the position from the parsed fields.
      declare
         P : Position_Type := Empty_Position (Side);
      begin
         P.Castling          := Rights;
         P.En_Passant_Valid  := EP_Valid;
         P.En_Passant_Target := EP_Target;
         P.Halfmove_Clock    := Clock;

         for I in 1 .. Piece_Count loop
            Set_Piece (P, Pieces (I).Sq, Pieces (I).Piece);
         end loop;

         -- A legal position has exactly one king per side.
         if Popcount (P.Light.King) /= 1 then
            Set_Error ("Light must have exactly one king, found" &
                       Natural'Image (Popcount (P.Light.King)));
            return;
         end if;
         if Popcount (P.Dark.King) /= 1 then
            Set_Error ("Dark must have exactly one king, found" &
                       Natural'Image (Popcount (P.Dark.King)));
            return;
         end if;

         Pos     := P;
         Success := True;
      end;
   end Parse;

   ---------------------------------------------------------------------------
   -- FEN generation
   ---------------------------------------------------------------------------

   function Position_To_FEN (Pos : Position_Type) return String is
      Max_FEN : constant := 128;
      Result  : String (1 .. Max_FEN) := (others => ' ');
      Len     : Natural := 0;

      procedure Append_Char (C : Character) is
      begin
         Len := Len + 1;
         Result (Len) := C;
      end Append_Char;

      procedure Append_Str (S : String) is
      begin
         Result (Len + 1 .. Len + S'Length) := S;
         Len := Len + S'Length;
      end Append_Str;

      -- Render a square as two characters (e.g. "e4").
      procedure Append_Square (Sq : Square_Type) is
      begin
         Append_Char (Character'Val
           (Character'Pos ('a') + File_Type'Pos (Sq.File)));
         Append_Char (Character'Val
           (Character'Pos ('0') + Natural (Sq.Rank)));
      end Append_Square;
   begin
      -- Piece placement: rank 8 down to 1, files a to h.
      for R in reverse Rank_Type loop
         declare
            Empty_Run : Natural := 0;
         begin
            for F in File_Type loop
               declare
                  Sq    : constant Square_Type := (File => F, Rank => R);
                  Piece : Piece_Type;
                  Found : Boolean;
               begin
                  Get_Square (Pos, Sq, Piece, Found);
                  if Found then
                     if Empty_Run > 0 then
                        Append_Char (Character'Val
                          (Character'Pos ('0') + Empty_Run));
                        Empty_Run := 0;
                     end if;
                     declare
                        C : Character;
                     begin
                        case Piece.Kind is
                           when King   => C := 'k';
                           when Queen  => C := 'q';
                           when Bishop => C := 'b';
                           when Knight => C := 'n';
                           when Rook   => C := 'r';
                           when Pawn   => C := 'p';
                        end case;
                        if Piece.Color = Light then
                           C := Character'Val
                             (Character'Pos (C) - 32);  -- lowercase to uppercase
                        end if;
                        Append_Char (C);
                     end;
                  else
                     Empty_Run := Empty_Run + 1;
                  end if;
               end;
            end loop;
            if Empty_Run > 0 then
               Append_Char (Character'Val
                 (Character'Pos ('0') + Empty_Run));
            end if;
            if R > Rank_Type'First then
               Append_Char ('/');
            end if;
         end;
      end loop;

      -- Side to move.
      Append_Char (' ');
      Append_Char (if Pos.Side_To_Move = Player_A then 'w' else 'b');

      -- Castling rights.
      Append_Char (' ');
      declare
         Any : Boolean := False;
      begin
         if Pos.Castling.Light_Kingside then
            Append_Char ('K'); Any := True;
         end if;
         if Pos.Castling.Light_Queenside then
            Append_Char ('Q'); Any := True;
         end if;
         if Pos.Castling.Dark_Kingside then
            Append_Char ('k'); Any := True;
         end if;
         if Pos.Castling.Dark_Queenside then
            Append_Char ('q'); Any := True;
         end if;
         if not Any then
            Append_Char ('-');
         end if;
      end;

      -- En passant target.
      Append_Char (' ');
      if Pos.En_Passant_Valid then
         Append_Square (Pos.En_Passant_Target);
      else
         Append_Char ('-');
      end if;

      -- Halfmove clock.
      Append_Char (' ');
      declare
         Img : constant String := Natural'Image (Pos.Halfmove_Clock);
      begin
         Append_Str (Img (Img'First + 1 .. Img'Last));
      end;

      -- Fullmove number (not tracked, always 1).
      Append_Str (" 1");

      return Result (1 .. Len);
   end Position_To_FEN;

end Chess.FEN;
