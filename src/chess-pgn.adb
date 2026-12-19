------------------------------------------------------------------------------
-- PGN (Portable Game Notation) parsing and replay.
-- Ported from Haskell Chess/PGN.hs. The parsec grammar is replaced by a
-- hand-rolled index-based tokenizer/parser over fixed-size buffers
-- (no heap allocation, no exceptions).
--
-- SAN resolution is delegated to Chess.SAN.SAN_To_Move.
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

   -- Characters that terminate a SAN move token.
   function Is_Token_Delimiter (C : Character) return Boolean is
     (Is_Space (C) or else
      C = '.' or else C = '{' or else C = '}' or else C = ';' or else
      C = '(' or else C = ')' or else C = '$' or else C = '[' or else
      C = ']' or else C = '"');

   ---------------------------------------------------------------------------
   -- Parser helpers
   ---------------------------------------------------------------------------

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
            while Idx <= Input'Last and then Input (Idx) /= ASCII.LF loop
               Idx := Idx + 1;
            end loop;
         else
            return;
         end if;
      end loop;
   end Skip_Noise;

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

      while Idx <= Input'Last and then Input (Idx) = ' ' loop
         Idx := Idx + 1;
      end loop;

      if Idx > Input'Last or else Input (Idx) /= '"' then
         return;
      end if;
      Idx := Idx + 1;

      Closed := False;
      while Idx <= Input'Last loop
         C := Input (Idx);
         if C = '"' then
            Idx := Idx + 1;
            Closed := True;
            exit;
         elsif C = '\' then
            if Idx + 1 > Input'Last then
               return;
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
         return;
      end if;

      if Idx > Input'Last or else Input (Idx) /= ']' then
         return;
      end if;
      Idx := Idx + 1;

      Success := True;
   end Parse_Tag_Pair;

   procedure Skip_Variation
     (Input   : String;
      Idx     : in out Natural;
      Success : out Boolean)
   is
      Depth : Natural := 1;
   begin
      Success := True;
      Idx := Idx + 1;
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

   procedure Skip_NAG
     (Input   : String;
      Idx     : in out Natural;
      Success : out Boolean)
   is
   begin
      Success := True;
      Idx := Idx + 1;
      if Idx > Input'Last or else Input (Idx) not in '0' .. '9' then
         Success := False;
         return;
      end if;
      while Idx <= Input'Last and then Input (Idx) in '0' .. '9' loop
         Idx := Idx + 1;
      end loop;
   end Skip_NAG;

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

      Res_Found : Boolean := False;
      Res_Buf   : String (1 .. Max_Result_Len) := (others => ' ');
      Res_Len   : Natural := 0;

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

      -- Phase 1: tag pairs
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

      -- Phase 2: movetext
      while Idx <= Input'Last loop
         Skip_Noise (Input, Idx, OK);
         if not OK then
            return;
         end if;
         exit when Idx > Input'Last;

         C := Input (Idx);
         Handled := False;

         if C = '(' then
            Skip_Variation (Input, Idx, OK);
            if not OK then
               return;
            end if;
            Handled := True;

         elsif C = '$' then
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
               return;
            end if;

            Tok_Start := Idx;
            while Idx <= Input'Last
              and then not Is_Token_Delimiter (Input (Idx))
            loop
               Idx := Idx + 1;
            end loop;

            Normalize_SAN (Input (Tok_Start .. Idx - 1), San_Buf, San_Len);
            if San_Len > 0 then
               if Game.Move_Count >= Max_Moves then
                  return;
               end if;
               Game.Move_Count := Game.Move_Count + 1;
               Game.Moves (Game.Move_Count) := San_Buf;
            end if;
         end if;
      end loop;

      -- Game result: movetext token, else "Result" header, else "*".
      if Res_Found then
         Game.Result := Res_Buf;
         Game.Result_Len := Res_Len;
      else
         Header_Res_Found := False;
         for I in 1 .. Game.Header_Count loop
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
   -- Replay_PGN: replay a parsed game from the start position.
   -- Uses Chess.SAN.SAN_To_Move for SAN resolution.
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

         Chess.SAN.SAN_To_Move (P, Game.Moves (I) (1 .. L), M, OK);
         if not OK then
            Pos := P;
            return;
         end if;

         Apply_Move (P, M);
      end loop;

      Pos := P;
      Success := True;
   end Replay_PGN;

end Chess.PGN;
