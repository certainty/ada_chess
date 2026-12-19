------------------------------------------------------------------------------
-- PGN (Portable Game Notation) parsing and replay.
-- Ported from Haskell Chess/PGN.hs. The parsec grammar is replaced by a
-- hand-rolled index-based tokenizer/parser over fixed-size buffers
-- (no heap allocation, no exceptions).
------------------------------------------------------------------------------

with Chess.SAN;

package body Chess.PGN
   with SPARK_Mode => On
is

   ---------------------------------------------------------------------------
   -- Character classification
   ---------------------------------------------------------------------------

   function Is_Space (C : Character) return Boolean is
     (C = ' ' or else C = ASCII.HT or else C = ASCII.LF or else C = ASCII.CR);

   function Is_Tag_Name_Char (C : Character) return Boolean is
     (C in 'a' .. 'z' or else C in 'A' .. 'Z' or else
      C in '0' .. '9' or else C = '_');

   -- Characters that terminate a SAN move token
   -- (Haskell tokenDelimiters = " \t\n\r.{};()$[]\"").
   function Is_Token_Delimiter (C : Character) return Boolean is
     (Is_Space (C) or else
      C = '.' or else C = '{' or else C = '}' or else C = ';' or else
      C = '(' or else C = ')' or else C = '$' or else C = '[' or else
      C = ']' or else C = '"');

   ---------------------------------------------------------------------------
   -- Parser helpers
   ---------------------------------------------------------------------------

   -- True if Input starting at Idx begins with the literal S.
   function Match_At
     (Input : String;
      Idx   : Natural;
      S     : String) return Boolean
   is
   begin
      if Idx > Input'Last then
         return False;
      end if;
      if Input'Last - Idx + 1 < S'Length then
         return False;
      end if;
      return Input (Idx .. Idx + S'Length - 1) = S;
   end Match_At;

   -- Skip inter-token noise: whitespace and comments.
   -- Success is False on an unterminated brace comment.
   procedure Skip_Noise
     (Input   : String;
      Idx     : in out Natural;
      Success : out Boolean)
   is
   begin
      Success := True;
      while Idx <= Input'Last loop
         if Is_Space (Input (Idx)) then
            Idx := Idx + 1;
         elsif Input (Idx) = '{' then
            -- Brace comment: skip to the closing '}' (may span lines).
            Idx := Idx + 1;
            while Idx <= Input'Last and then Input (Idx) /= '}' loop
               Idx := Idx + 1;
            end loop;
            if Idx > Input'Last then
               Success := False;
               return;
            end if;
            Idx := Idx + 1;
         elsif Input (Idx) = ';' then
            -- Semicolon comment: skip to the end of the line.
            while Idx <= Input'Last and then Input (Idx) /= ASCII.LF loop
               Idx := Idx + 1;
            end loop;
         else
            return;
         end if;
      end loop;
   end Skip_Noise;

   -- Parse one tag pair [Name "Value"] with Idx pointing at '['.
   -- Backslash escapes in the value are resolved (\" and \\).
   -- Advances Idx past ']'. Success is False on malformed input.
   -- Over-long names/values are truncated to the buffer size.
   procedure Parse_Tag_Pair
     (Input     : String;
      Idx       : in out Natural;
      Name      : out String;
      Name_Len  : out Natural;
      Value     : out String;
      Value_Len : out Natural;
      Success   : out Boolean)
   is
      C       : Character;
      Closed  : Boolean;
   begin
      Success   := False;
      Name      := (others => ' ');
      Name_Len  := 0;
      Value     := (others => ' ');
      Value_Len := 0;

      Idx := Idx + 1;  -- past '['

      -- Tag name: one or more alphanumeric or '_' characters.
      while Idx <= Input'Last
        and then Is_Tag_Name_Char (Input (Idx))
      loop
         if Name_Len < Name'Length then
            Name_Len := Name_Len + 1;
            Name (Name'First + Name_Len - 1) := Input (Idx);
         end if;
         Idx := Idx + 1;
      end loop;
      if Name_Len = 0 then
         return;
      end if;

      -- Optional spaces between name and value.
      while Idx <= Input'Last and then Input (Idx) = ' ' loop
         Idx := Idx + 1;
      end loop;

      -- Opening quote.
      if Idx > Input'Last or else Input (Idx) /= '"' then
         return;
      end if;
      Idx := Idx + 1;

      -- Tag value up to the closing quote; backslash escapes the
      -- following character.
      Closed := False;
      while Idx <= Input'Last loop
         C := Input (Idx);
         if C = '"' then
            Idx := Idx + 1;
            Closed := True;
            exit;
         elsif C = '\' then
            if Idx + 1 > Input'Last then
               return;  -- dangling backslash
            end if;
            if Value_Len < Value'Length then
               Value_Len := Value_Len + 1;
               Value (Value'First + Value_Len - 1) := Input (Idx + 1);
            end if;
            Idx := Idx + 2;
         else
            if Value_Len < Value'Length then
               Value_Len := Value_Len + 1;
               Value (Value'First + Value_Len - 1) := C;
            end if;
            Idx := Idx + 1;
         end if;
      end loop;
      if not Closed then
         return;  -- unterminated value
      end if;

      -- Closing bracket.
      if Idx > Input'Last or else Input (Idx) /= ']' then
         return;
      end if;
      Idx := Idx + 1;

      Success := True;
   end Parse_Tag_Pair;

   -- Skip a recursive annotation variation in parentheses, including
   -- nested variations and comments. Idx points at '('.
   -- Success is False on unterminated input.
   procedure Skip_Variation
     (Input   : String;
      Idx     : in out Natural;
      Success : out Boolean)
   is
      Depth : Natural := 1;
   begin
      Success := True;
      Idx := Idx + 1;  -- past '('
      while Depth > 0 loop
         if Idx > Input'Last then
            Success := False;
            return;
         end if;
         case Input (Idx) is
            when '{' =>
               Idx := Idx + 1;
               while Idx <= Input'Last and then Input (Idx) /= '}' loop
                  Idx := Idx + 1;
               end loop;
               if Idx > Input'Last then
                  Success := False;
                  return;
               end if;
               Idx := Idx + 1;
            when ';' =>
               while Idx <= Input'Last and then Input (Idx) /= ASCII.LF loop
                  Idx := Idx + 1;
               end loop;
            when '(' =>
               Depth := Depth + 1;
               Idx := Idx + 1;
            when ')' =>
               Depth := Depth - 1;
               Idx := Idx + 1;
            when others =>
               Idx := Idx + 1;
         end case;
      end loop;
   end Skip_Variation;

   -- Skip a Numeric Annotation Glyph such as $1. Idx points at '$'.
   -- Success is False when no digit follows (matching the Haskell
   -- grammar, which requires at least one digit).
   procedure Skip_NAG
     (Input   : String;
      Idx     : in out Natural;
      Success : out Boolean)
   is
   begin
      Success := True;
      Idx := Idx + 1;  -- past '$'
      if Idx > Input'Last or else Input (Idx) not in '0' .. '9' then
         Success := False;
         return;
      end if;
      while Idx <= Input'Last and then Input (Idx) in '0' .. '9' loop
         Idx := Idx + 1;
      end loop;
   end Skip_NAG;

   -- True if S is a zero/letter-based castling token: contains at
   -- least one '-' and only the characters '0', 'O' and '-'.
   function Is_Castling (S : String) return Boolean is
      Has_Dash : Boolean := False;
   begin
      for I in S'Range loop
         if S (I) = '-' then
            Has_Dash := True;
         elsif S (I) /= '0' and then S (I) /= 'O' then
            return False;
         end if;
      end loop;
      return Has_Dash;
   end Is_Castling;

   -- Normalize a raw SAN token: strip trailing annotation glyphs
   -- (!, ?, !!, ??, !?, ?!) and convert zero-based castling
   -- (0-0, 0-0-0) to the letter-based form (O-O, O-O-O).
   -- Over-long tokens are truncated to the output buffer size.
   -- Out_Len is 0 when nothing remains after stripping.
   procedure Normalize_SAN
     (Raw     : String;
      Out_Buf : out String;
      Out_Len : out Natural)
   is
      L        : Natural := Raw'Length;
      Castling : Boolean;
   begin
      Out_Buf := (others => ' ');
      Out_Len := 0;

      -- Strip trailing annotation glyphs.
      while L > 0
        and then (Raw (Raw'First + L - 1) = '!'
                  or else Raw (Raw'First + L - 1) = '?')
      loop
         L := L - 1;
      end loop;
      if L = 0 then
         return;
      end if;

      Castling := Is_Castling (Raw (Raw'First .. Raw'First + L - 1));

      if L > Out_Buf'Length then
         L := Out_Buf'Length;
      end if;

      for I in 1 .. L loop
         if Castling and then Raw (Raw'First + I - 1) = '0' then
            Out_Buf (Out_Buf'First + I - 1) := 'O';
         else
            Out_Buf (Out_Buf'First + I - 1) := Raw (Raw'First + I - 1);
         end if;
      end loop;
      Out_Len := L;
   end Normalize_SAN;

   ---------------------------------------------------------------------------
   -- Parse_PGN
   ---------------------------------------------------------------------------

   procedure Parse_PGN
     (Input   : String;
      Game    : out PGN_Game;
      Success : out Boolean)
   is
      Idx       : Natural := Input'First;
      OK        : Boolean;
      C         : Character;
      J         : Natural;
      Handled   : Boolean;
      Tok_Start : Natural;

      Name_Buf  : String (1 .. Max_Header_Len);
      Name_Len  : Natural;
      Value_Buf : String (1 .. Max_Header_Len);
      Value_Len : Natural;

      San_Buf   : String (1 .. Max_SAN_Len);
      San_Len   : Natural;

      -- Movetext result token (last one wins, as in the Haskell parser).
      Res_Found : Boolean := False;
      Res_Buf   : String (1 .. Max_Result_Len) := (others => ' ');
      Res_Len   : Natural := 0;

      -- Result header lookup.
      Header_Res_Found : Boolean;
      L                : Natural;
   begin
      Game.Headers := (others =>
        (Name      => (others => ' '),
         Value     => (others => ' '),
         Name_Len  => 0,
         Value_Len => 0));
      Game.Header_Count := 0;
      Game.Moves := (others => (others => ' '));
      Game.Move_Count := 0;
      Game.Result := (others => ' ');
      Game.Result_Len := 0;
      Game.Valid := False;
      Success := False;

      -----------------------------------------------------------------
      -- Phase 1: tag pairs
      -----------------------------------------------------------------
      Skip_Noise (Input, Idx, OK);
      if not OK then
         return;
      end if;

      while Idx <= Input'Last and then Input (Idx) = '[' loop
         Parse_Tag_Pair
           (Input, Idx, Name_Buf, Name_Len, Value_Buf, Value_Len, OK);
         if not OK then
            return;
         end if;
         if Game.Header_Count < Max_Headers then
            Game.Header_Count := Game.Header_Count + 1;
            Game.Headers (Game.Header_Count) :=
              (Name      => Name_Buf,
               Value     => Value_Buf,
               Name_Len  => Name_Len,
               Value_Len => Value_Len);
         end if;
         Skip_Noise (Input, Idx, OK);
         if not OK then
            return;
         end if;
      end loop;

      -----------------------------------------------------------------
      -- Phase 2: movetext
      -----------------------------------------------------------------
      while Idx <= Input'Last loop
         Skip_Noise (Input, Idx, OK);
         if not OK then
            return;
         end if;
         exit when Idx > Input'Last;

         C := Input (Idx);
         Handled := False;

         if C = '(' then
            -- Recursive annotation variation: skipped entirely.
            Skip_Variation (Input, Idx, OK);
            if not OK then
               return;
            end if;
            Handled := True;

         elsif C = '$' then
            -- Numeric Annotation Glyph: skipped.
            Skip_NAG (Input, Idx, OK);
            if not OK then
               return;
            end if;
            Handled := True;

         elsif Match_At (Input, Idx, "1/2-1/2") then
            Res_Buf := (others => ' ');
            Res_Buf (1 .. 7) := "1/2-1/2";
            Res_Len := 7;
            Res_Found := True;
            Idx := Idx + 7;
            Handled := True;

         elsif Match_At (Input, Idx, "1-0") then
            Res_Buf := (others => ' ');
            Res_Buf (1 .. 3) := "1-0";
            Res_Len := 3;
            Res_Found := True;
            Idx := Idx + 3;
            Handled := True;

         elsif Match_At (Input, Idx, "0-1") then
            Res_Buf := (others => ' ');
            Res_Buf (1 .. 3) := "0-1";
            Res_Len := 3;
            Res_Found := True;
            Idx := Idx + 3;
            Handled := True;

         elsif C = '*' then
            Res_Buf := (others => ' ');
            Res_Buf (1) := '*';
            Res_Len := 1;
            Res_Found := True;
            Idx := Idx + 1;
            Handled := True;

         elsif C in '0' .. '9' then
            -- Move number (digits followed by one or more dots) or a
            -- SAN token that starts with a digit (e.g. "1/2").
            J := Idx;
            while J <= Input'Last and then Input (J) in '0' .. '9' loop
               J := J + 1;
            end loop;
            if J <= Input'Last and then Input (J) = '.' then
               Idx := J;
               while Idx <= Input'Last and then Input (Idx) = '.' loop
                  Idx := Idx + 1;
               end loop;
               Handled := True;
            end if;
         end if;

         if not Handled then
            if Is_Token_Delimiter (C) then
               -- Stray delimiter (']', '}', ')', '"', '.'): the
               -- Haskell grammar fails here too.
               return;
            end if;

            -- SAN move token.
            Tok_Start := Idx;
            while Idx <= Input'Last
              and then not Is_Token_Delimiter (Input (Idx))
            loop
               Idx := Idx + 1;
            end loop;

            Normalize_SAN (Input (Tok_Start .. Idx - 1), San_Buf, San_Len);
            if San_Len > 0 then
               if Game.Move_Count >= Max_Moves then
                  return;  -- too many moves for the fixed buffer
               end if;
               Game.Move_Count := Game.Move_Count + 1;
               Game.Moves (Game.Move_Count) := San_Buf;
            end if;
         end if;
      end loop;

      -----------------------------------------------------------------
      -- Game result: movetext token, else "Result" header, else "*".
      -----------------------------------------------------------------
      if Res_Found then
         Game.Result := Res_Buf;
         Game.Result_Len := Res_Len;
      else
         Header_Res_Found := False;
         for I in 1 .. Game.Header_Count loop
            -- Last "Result" header wins (Haskell Map.fromList).
            if Game.Headers (I).Name_Len = 6
              and then Game.Headers (I).Name (1 .. 6) = "Result"
            then
               L := Game.Headers (I).Value_Len;
               if L > Max_Result_Len then
                  L := Max_Result_Len;
               end if;
               Game.Result := (others => ' ');
               if L > 0 then
                  Game.Result (1 .. L) := Game.Headers (I).Value (1 .. L);
               end if;
               Game.Result_Len := L;
               Header_Res_Found := True;
            end if;
         end loop;
         if not Header_Res_Found then
            Game.Result := (others => ' ');
            Game.Result (1) := '*';
            Game.Result_Len := 1;
         end if;
      end if;

      Game.Valid := True;
      Success := True;
   end Parse_PGN;

   ---------------------------------------------------------------------------
   -- SAN resolution helpers
   ---------------------------------------------------------------------------

   -- A SAN string split into its base and promotion suffix.
   type SAN_Parts is record
      Base     : String (1 .. Max_SAN_Len);
      Base_Len : Natural range 0 .. Max_SAN_Len;
      Promo    : Promotion_Type;
      Overflow : Boolean;
   end record;

   -- Split a SAN string into its base and promotion suffix, ignoring
   -- any trailing check/mate marker.
   -- E.g. "e8=Q+" -> ("e8", Promote_To_Queen).
   procedure Split_Suffix (S : String; Parts : out SAN_Parts) is
      B   : String (1 .. Max_SAN_Len);
      Len : Natural;
   begin
      Parts := (Base     => (others => ' '),
                Base_Len => 0,
                Promo    => No_Promotion,
                Overflow => False);
      if S'Length = 0 then
         return;
      end if;
      if S'Length > Max_SAN_Len then
         -- Can never match a generated SAN (at most Max_SAN_Len chars).
         Parts.Overflow := True;
         return;
      end if;

      B (1 .. S'Length) := S;
      Len := S'Length;

      -- Strip trailing check/mate markers.
      while Len > 0 and then (B (Len) = '+' or else B (Len) = '#') loop
         Len := Len - 1;
      end loop;

      -- Strip a promotion suffix (=Q, =R, =B, =N).
      if Len >= 2 and then B (Len - 1) = '=' then
         case B (Len) is
            when 'Q' =>
               Parts.Promo := Promote_To_Queen;
               Parts.Base_Len := Len - 2;
            when 'R' =>
               Parts.Promo := Promote_To_Rook;
               Parts.Base_Len := Len - 2;
            when 'B' =>
               Parts.Promo := Promote_To_Bishop;
               Parts.Base_Len := Len - 2;
            when 'N' =>
               Parts.Promo := Promote_To_Knight;
               Parts.Base_Len := Len - 2;
            when others =>
               null;
         end case;
      end if;

      if Parts.Promo = No_Promotion then
         Parts.Base_Len := Len;
      end if;

      if Parts.Base_Len > 0 then
         Parts.Base (1 .. Parts.Base_Len) := B (1 .. Parts.Base_Len);
      end if;
   end Split_Suffix;

   -- True if two split SANs have the same base.
   function Same_Base (A, B : SAN_Parts) return Boolean is
   begin
      if A.Overflow or else B.Overflow then
         return False;
      end if;
      if A.Base_Len /= B.Base_Len then
         return False;
      end if;
      if A.Base_Len = 0 then
         return True;
      end if;
      return A.Base (1 .. A.Base_Len) = B.Base (1 .. B.Base_Len);
   end Same_Base;

   -- True if the base of A equals the string S.
   function Base_Eq_Str (A : SAN_Parts; S : String) return Boolean is
   begin
      if A.Overflow then
         return False;
      end if;
      if A.Base_Len /= S'Length then
         return False;
      end if;
      if A.Base_Len = 0 then
         return True;
      end if;
      return A.Base (1 .. A.Base_Len) = S;
   end Base_Eq_Str;

   -- True if the space-padded buffer Buf, trimmed of trailing
   -- spaces, equals S exactly.
   function Trimmed_Equal (Buf : String; S : String) return Boolean is
      L : Natural := Buf'Length;
   begin
      while L > 0 and then Buf (Buf'First + L - 1) = ' ' loop
         L := L - 1;
      end loop;
      if L /= S'Length then
         return False;
      end if;
      if L = 0 then
         return True;
      end if;
      return Buf (Buf'First .. Buf'First + L - 1) = S;
   end Trimmed_Equal;

   -- The correct SAN base for an en passant capture, which
   -- Move_To_SAN renders as a quiet move because the target square
   -- is empty (e.g. "exd6"). Is_EP is False when M is not an
   -- en passant capture.
   procedure En_Passant_Base
     (Pos   : Position_Type;
      M     : Move_Type;
      Base  : out String;
      Is_EP : out Boolean)
   is
      Piece  : Piece_Type;
      Found  : Boolean;
      From_S : String (1 .. 2);
      To_S   : String (1 .. 2);
   begin
      Base  := (others => ' ');
      Is_EP := False;

      Get_Square (Pos, M.Source, Piece, Found);
      if not Found or else Piece.Kind /= Pawn then
         return;
      end if;
      if not Pos.En_Passant_Valid
        or else M.Target /= Pos.En_Passant_Target
        or else not Is_Empty (Pos, M.Target)
        or else M.Source.File = M.Target.File
      then
         return;
      end if;

      From_S := Chess.SAN.Square_To_String (M.Source);
      To_S   := Chess.SAN.Square_To_String (M.Target);
      Base (Base'First)     := From_S (1);
      Base (Base'First + 1) := 'x';
      Base (Base'First + 2) := To_S (1);
      Base (Base'First + 3) := To_S (2);
      Is_EP := True;
   end En_Passant_Base;

   ---------------------------------------------------------------------------
   -- SAN_To_Move
   ---------------------------------------------------------------------------

   procedure SAN_To_Move
     (Pos     : Position_Type;
      SAN     : String;
      M       : out Move_Type;
      Success : out Boolean)
   is
      Moves     : Move_Array;
      Count     : Natural;
      San_Buf   : String (1 .. Max_SAN_Len);
      Gen_Len   : Natural;
      In_Parts  : SAN_Parts;
      Gen_Parts : SAN_Parts;
      EP_Buf    : String (1 .. 4);
      EP        : Boolean;
      Idx       : Natural;
   begin
      M := Mk_Move ((File => A, Rank => 1), (File => A, Rank => 1));
      Success := False;

      Legal_Moves (Pos, Moves, Count);

      -- Primary strategy: exact match against the Move_To_SAN
      -- rendering of each legal move. Handles piece letters,
      -- captures, check/mate suffixes, castling, disambiguation
      -- and queen promotions.
      Idx := 0;
      while Idx < Count loop
         Chess.SAN.Move_To_SAN (Pos, Moves (Idx), San_Buf);
         if Trimmed_Equal (San_Buf, SAN) then
            M := Moves (Idx);
            Success := True;
            return;
         end if;
         Idx := Idx + 1;
      end loop;

      -- Lenient fallback: covers the forms Move_To_SAN cannot
      -- render — underpromotions (=R, =B, =N; Move_To_SAN always
      -- renders =Q) and en passant captures (rendered without the
      -- capture marker). Check/mate suffixes are ignored here.
      Split_Suffix (SAN, In_Parts);
      if In_Parts.Overflow then
         return;
      end if;

      Idx := 0;
      while Idx < Count loop
         Chess.SAN.Move_To_SAN (Pos, Moves (Idx), San_Buf);

         Gen_Len := San_Buf'Length;
         while Gen_Len > 0 and then San_Buf (Gen_Len) = ' ' loop
            Gen_Len := Gen_Len - 1;
         end loop;

         if Gen_Len > 0 then
            Split_Suffix (San_Buf (1 .. Gen_Len), Gen_Parts);
            En_Passant_Base (Pos, Moves (Idx), EP_Buf, EP);

            if Same_Base (In_Parts, Gen_Parts)
              or else (EP and then Base_Eq_Str (In_Parts, EP_Buf))
            then
               -- Reconcile the promotion suffixes: both absent, or
               -- both present (the input's piece wins, giving
               -- underpromotions).
               if In_Parts.Promo = No_Promotion
                 and then Gen_Parts.Promo = No_Promotion
               then
                  M := Moves (Idx);
                  Success := True;
                  return;
               elsif In_Parts.Promo /= No_Promotion
                 and then Gen_Parts.Promo /= No_Promotion
               then
                  M := Moves (Idx);
                  M.Promotion := In_Parts.Promo;
                  Success := True;
                  return;
               end if;
            end if;
         end if;

         Idx := Idx + 1;
      end loop;
   end SAN_To_Move;

   ---------------------------------------------------------------------------
   -- Replay_PGN
   ---------------------------------------------------------------------------

   procedure Replay_PGN
     (Game    : PGN_Game;
      Pos     : out Position_Type;
      Success : out Boolean)
   is
      P : Position_Type;
      M : Move_Type;
      OK : Boolean;
      L : Natural;
   begin
      P := Start_Position;
      Success := False;

      if Game.Move_Count > Max_Moves then
         Pos := P;
         return;
      end if;

      for I in 1 .. Game.Move_Count loop
         -- Trim the space-padded stored SAN.
         L := Max_SAN_Len;
         while L > 0 and then Game.Moves (I) (L) = ' ' loop
            L := L - 1;
         end loop;
         if L = 0 then
            Pos := P;
            return;
         end if;

         SAN_To_Move (P, Game.Moves (I) (1 .. L), M, OK);
         if not OK then
            -- Pos holds the position before the unresolvable move.
            Pos := P;
            return;
         end if;

         Apply_Move (P, M);
      end loop;

      Pos := P;
      Success := True;
   end Replay_PGN;

end Chess.PGN;
