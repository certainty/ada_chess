------------------------------------------------------------------------------
-- UCI (Universal Chess Interface) protocol mode.
-- Ported from Haskell app/Chess/UCI.hs, simplified to synchronous search
-- (no worker threads): a go command blocks until bestmove is printed.
------------------------------------------------------------------------------

with Ada.Text_IO;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Real_Time;
with Chess.Engine;
with Chess.Engine.Search;
with Chess.Engine.Zobrist;
with Chess.FEN;
with Chess.Polyglot;
with Chess.SAN;

package body Chess.UCI is

   use Ada.Text_IO;
   use Chess.Engine;

   package ASF renames Ada.Strings.Fixed;

   Max_Line_Len  : constant := 4096;
   Max_FEN_Len   : constant := 256;
   Max_Info_Len  : constant := 2048;
   Max_PV_Len    : constant := 64;
   Default_Depth : constant := 5;
   Max_Depth     : constant := 99;

   ---------------------------------------------------------------------------
   -- Square conversion
   ---------------------------------------------------------------------------

   -- Render a square in UCI coordinates (e.g. "e4"). Exactly 2 characters.
   function Square_To_UCI (Sq : Square_Type) return String is
     (Chess.SAN.Square_To_String (Sq));

   -- Parse a square in UCI coordinates (e.g. "e4").
   procedure UCI_To_Square
     (S       : String;
      Sq      : out Square_Type;
      Success : out Boolean)
   is
      F     : File_Type;
      F_OK  : Boolean;
      R     : Integer;
   begin
      Sq := (File => A, Rank => 1);
      Success := False;
      if S'Length /= 2 then
         return;
      end if;
      Char_To_File (S (S'First), F, F_OK);
      if not F_OK then
         return;
      end if;
      R := Character'Pos (S (S'First + 1)) - Character'Pos ('0');
      if R < 1 or else R > 8 then
         return;
      end if;
      Sq := (File => F, Rank => Rank_Type (R));
      Success := True;
   end UCI_To_Square;

   ---------------------------------------------------------------------------
   -- Promotion suffix
   ---------------------------------------------------------------------------

   function Promotion_To_Char (P : Promotion_Type) return Character is
     (case P is
         when No_Promotion      => ' ',
         when Promote_To_Queen  => 'q',
         when Promote_To_Rook   => 'r',
         when Promote_To_Bishop => 'b',
         when Promote_To_Knight => 'n');

   procedure Char_To_Promotion
     (C       : Character;
      P       : out Promotion_Type;
      Success : out Boolean)
   is
   begin
      Success := True;
      case C is
         when 'q'     => P := Promote_To_Queen;
         when 'r'     => P := Promote_To_Rook;
         when 'b'     => P := Promote_To_Bishop;
         when 'n'     => P := Promote_To_Knight;
         when others  =>
            P := No_Promotion;
            Success := False;
      end case;
   end Char_To_Promotion;

   ---------------------------------------------------------------------------
   -- Move conversion (public)
   ---------------------------------------------------------------------------

   procedure Move_To_UCI (M : Move_Type; Result : out String; Len : out Natural) is
      From_S : constant String := Square_To_UCI (M.Source);
      To_S   : constant String := Square_To_UCI (M.Target);
   begin
      Result := [others => ' '];
      Result (Result'First .. Result'First + 1) := From_S;
      Result (Result'First + 2 .. Result'First + 3) := To_S;
      Len := 4;
      if M.Promotion /= No_Promotion then
         Result (Result'First + 4) := Promotion_To_Char (M.Promotion);
         Len := 5;
      end if;
   end Move_To_UCI;

   procedure UCI_To_Move
     (S       : String;
      M       : out Move_Type;
      Success : out Boolean)
   is
      From_Sq : Square_Type;
      To_Sq   : Square_Type;
      Prom    : Promotion_Type;
      OK_From : Boolean;
      OK_To   : Boolean;
      OK_Prom : Boolean;
   begin
      M := (Source => (File => A, Rank => 1),
            Target => (File => A, Rank => 1),
            Promotion => No_Promotion);
      Success := False;
      if S'Length /= 4 and then S'Length /= 5 then
         return;
      end if;
      UCI_To_Square (S (S'First .. S'First + 1), From_Sq, OK_From);
      UCI_To_Square (S (S'First + 2 .. S'First + 3), To_Sq, OK_To);
      if not (OK_From and then OK_To) then
         return;
      end if;
      if S'Length = 4 then
         M := Mk_Move (From_Sq, To_Sq);
         Success := True;
      else
         Char_To_Promotion (S (S'First + 4), Prom, OK_Prom);
         if OK_Prom then
            M := (Source => From_Sq, Target => To_Sq, Promotion => Prom);
            Success := True;
         end if;
      end if;
   end UCI_To_Move;

   ---------------------------------------------------------------------------
   -- Position-aware move rendering
   ---------------------------------------------------------------------------

   -- Render a move in UCI notation given the position BEFORE the move.
   -- The engine auto-promotes a pawn reaching the back rank to a queen
   -- when the move carries no explicit promotion piece, so such a move
   -- is rendered with the queen suffix (as the Haskell moveToUCIIn).
   procedure Move_To_UCI_In
     (Pos    : Position_Type;
      M      : Move_Type;
      Result : out String;
      Len    : out Natural)
   is
      Piece : Piece_Type;
      Found : Boolean;
   begin
      Move_To_UCI (M, Result, Len);
      if M.Promotion = No_Promotion then
         Get_Square (Pos, M.Source, Piece, Found);
         if Found
           and then Piece.Kind = Pawn
           and then ((Piece.Color = Light and then M.Target.Rank = 8)
                     or else (Piece.Color = Dark and then M.Target.Rank = 1))
         then
            Result (Result'First + 4) := 'q';
            Len := 5;
         end if;
      end if;
   end Move_To_UCI_In;

   ---------------------------------------------------------------------------
   -- Tokenizer: successive whitespace-separated words of a command line
   ---------------------------------------------------------------------------

   procedure Next_Token
     (S         : String;
      From      : in out Natural;
      Tok_First : out Natural;
      Tok_Last  : out Natural;
      Found     : out Boolean)
   is
      I : Natural := From;
   begin
      while I <= S'Last and then S (I) = ' ' loop
         I := I + 1;
      end loop;
      if I > S'Last then
         From := I;
         Tok_First := 0;
         Tok_Last := 0;
         Found := False;
         return;
      end if;
      Tok_First := I;
      while I <= S'Last and then S (I) /= ' ' loop
         I := I + 1;
      end loop;
      Tok_Last := I - 1;
      From := I;
      Found := True;
   end Next_Token;

   ---------------------------------------------------------------------------
   -- position command
   ---------------------------------------------------------------------------

   -- Handle the body of a "position" command (everything after the
   -- "position" keyword). On a malformed command the current position
   -- is kept, as in the Haskell parsePositionCmd. Moves are applied
   -- until the first one that does not parse or is not legal.
   procedure Handle_Position
     (S   : String;
      From : Natural;
      Pos : in out Position_Type)
   is
      I         : Natural := From;
      TF, TL    : Natural;
      Found     : Boolean;
      Base_OK   : Boolean := False;
      Moves_Seen : Boolean := False;
      New_Pos   : Position_Type;
   begin
      Next_Token (S, I, TF, TL, Found);
      if not Found then
         return;
      end if;

      if S (TF .. TL) = "startpos" then
         New_Pos := Start_Position;
         Base_OK := True;
         Next_Token (S, I, TF, TL, Found);
         if Found and then S (TF .. TL) = "moves" then
            Moves_Seen := True;
         end if;
      elsif S (TF .. TL) = "fen" then
         declare
            Fen_Buf : String (1 .. Max_FEN_Len);
            Fen_Len : Natural := 0;
            Tok_Len : Natural;
         begin
            loop
               Next_Token (S, I, TF, TL, Found);
               exit when not Found;
               if S (TF .. TL) = "moves" then
                  Moves_Seen := True;
                  exit;
               end if;
               Tok_Len := TL - TF + 1;
               exit when Fen_Len + Tok_Len + 1 > Max_FEN_Len;
               if Fen_Len > 0 then
                  Fen_Len := Fen_Len + 1;
                  Fen_Buf (Fen_Len) := ' ';
               end if;
               Fen_Buf (Fen_Len + 1 .. Fen_Len + Tok_Len) := S (TF .. TL);
               Fen_Len := Fen_Len + Tok_Len;
            end loop;
            if Fen_Len > 0 then
               Chess.FEN.Parse (Fen_Buf (1 .. Fen_Len), New_Pos, Base_OK);
            end if;
         end;
      else
         -- Malformed: keep the current position.
         return;
      end if;

      if not Base_OK then
         return;
      end if;
      Pos := New_Pos;

      if Moves_Seen then
         loop
            Next_Token (S, I, TF, TL, Found);
            exit when not Found;
            declare
               M  : Move_Type;
               OK : Boolean;
            begin
               UCI_To_Move (S (TF .. TL), M, OK);
               exit when not OK;
               exit when not Is_Legal_Move (Pos, M);
               Apply_Move (Pos, M);
            end;
         end loop;
      end if;
   end Handle_Position;

   ---------------------------------------------------------------------------
   -- go command
   ---------------------------------------------------------------------------

   -- Trimmed image of an integer (no leading space).
   function Img (N : Integer) return String is
     (ASF.Trim (Integer'Image (N), Ada.Strings.Both));

   -- Iterative deepening with a time budget. Searches depth 1, 2, 3...
   -- up to Max_Depth, stopping when the time budget (in milliseconds)
   -- is exhausted. Returns the best move from the last fully completed
   -- depth. A safety margin keeps us under the budget.
   procedure Best_Move_Iterative
     (TT           : in out Chess.Engine.Search.TT_Type;
      Pos          : Position_Type;
      Max_Depth    : Natural;
      Budget_MS    : Natural;
      M            : out Move_Type;
      Success      : out Boolean;
      Depth_Reached : out Natural)
   is
      use Chess.Engine.Search;
      use type Ada.Real_Time.Time;
      use type Ada.Real_Time.Time_Span;

      Start_Time  : constant Ada.Real_Time.Time := Ada.Real_Time.Clock;
      Safety_Margin_MS : constant := 10;
      Effective_Budget_MS : constant Natural :=
        (if Budget_MS > Safety_Margin_MS
         then Budget_MS - Safety_Margin_MS
         else Budget_MS);

      Best_So_Far : Move_Type;
      Found_Any   : Boolean := False;
      Last_Depth  : Natural := 0;

      function Elapsed_MS return Natural is
        (Natural (Ada.Real_Time.To_Duration
          (Ada.Real_Time.Clock - Start_Time) * 1000.0));
   begin
      M := (Source => (File => A, Rank => 1),
            Target => (File => A, Rank => 1),
            Promotion => No_Promotion);
      Success := False;

      for D in 1 .. Max_Depth loop
         -- Check if we have time for another iteration.
         if Found_Any and then Elapsed_MS >= Effective_Budget_MS then
            exit;
         end if;

         declare
            Iter_M : Move_Type;
            Iter_OK : Boolean;
         begin
            Best_Move (TT, Pos, D, Iter_M, Iter_OK);
            if Iter_OK then
               Best_So_Far := Iter_M;
               Found_Any := True;
               Last_Depth := D;
            else
               -- No legal moves at this depth; stop.
               exit;
            end if;
         end;
      end loop;

      if Found_Any then
         M := Best_So_Far;
         Success := True;
      end if;
      Depth_Reached := Last_Depth;
   end Best_Move_Iterative;

   -- Handle a "go" command synchronously. Parses depth, movetime,
   -- wtime/btime/winc/binc. When a book is loaded and enabled, the book
   -- is checked first; a legal book move is played immediately without
   -- searching. Otherwise iterative deepening runs within the time
   -- budget. Prints an info line and bestmove.
   procedure Handle_Go
     (S            : String;
      From         : Natural;
      Pos          : Position_Type;
      TT           : in out Chess.Engine.Search.TT_Type;
      Book         : Chess.Polyglot.Book_Data;
      Book_Enabled : Boolean)
   is
      use Chess.Engine.Search;

      I      : Natural := From;
      TF, TL : Natural;
      Found  : Boolean;
      Depth  : Natural := Default_Depth;
      Movetime_MS : Natural := 0;
      Wtime_MS    : Natural := 0;
      Btime_MS    : Natural := 0;
      Winc_MS     : Natural := 0;
      Binc_MS     : Natural := 0;
      Has_Movetime : Boolean := False;
      Has_Clock    : Boolean := False;
   begin
      -- Scan options.
      loop
         Next_Token (S, I, TF, TL, Found);
         exit when not Found;
         declare
            Tok : constant String := S (TF .. TL);
         begin
            if Tok = "depth" then
               Next_Token (S, I, TF, TL, Found);
               if Found then
                  declare
                     V : Integer;
                  begin
                     V := Integer'Value (S (TF .. TL));
                     if V > 0 then
                        Depth := Natural'Min (Natural (V), Max_Depth);
                     end if;
                  exception
                     when others => null;
                  end;
               end if;
            elsif Tok = "movetime" then
               Next_Token (S, I, TF, TL, Found);
               if Found then
                  declare
                     V : Integer;
                  begin
                     V := Integer'Value (S (TF .. TL));
                     if V > 0 then
                        Movetime_MS := Natural (V);
                        Has_Movetime := True;
                     end if;
                  exception
                     when others => null;
                  end;
               end if;
            elsif Tok = "wtime" then
               Next_Token (S, I, TF, TL, Found);
               if Found then
                  declare
                     V : Integer;
                  begin
                     V := Integer'Value (S (TF .. TL));
                     if V > 0 then
                        Wtime_MS := Natural (V);
                        Has_Clock := True;
                     end if;
                  exception
                     when others => null;
                  end;
               end if;
            elsif Tok = "btime" then
               Next_Token (S, I, TF, TL, Found);
               if Found then
                  declare
                     V : Integer;
                  begin
                     V := Integer'Value (S (TF .. TL));
                     if V > 0 then
                        Btime_MS := Natural (V);
                        Has_Clock := True;
                     end if;
                  exception
                     when others => null;
                  end;
               end if;
            elsif Tok = "winc" then
               Next_Token (S, I, TF, TL, Found);
               if Found then
                  declare
                     V : Integer;
                  begin
                     V := Integer'Value (S (TF .. TL));
                     if V > 0 then
                        Winc_MS := Natural (V);
                     end if;
                  exception
                     when others => null;
                  end;
               end if;
            elsif Tok = "binc" then
               Next_Token (S, I, TF, TL, Found);
               if Found then
                  declare
                     V : Integer;
                  begin
                     V := Integer'Value (S (TF .. TL));
                     if V > 0 then
                        Binc_MS := Natural (V);
                     end if;
                  exception
                     when others => null;
                  end;
               end if;
            elsif Tok = "infinite" then
               -- Treated as max depth for now (synchronous search).
               Depth := Max_Depth;
            end if;
         end;
      end loop;

      -- Compute the time budget.
      declare
         Budget_MS : Natural := 0;
         Use_Time  : Boolean := False;
      begin
         if Has_Movetime then
            Budget_MS := Movetime_MS;
            Use_Time := True;
         elsif Has_Clock then
            -- Simple allocation: remaining / 20 + increment * 3/4.
            -- Side to move determines which clock to use.
            declare
               Remaining : Natural;
               Increment : Natural;
            begin
               if Pos.Side_To_Move = Player_A then
                  Remaining := Wtime_MS;
                  Increment := Winc_MS;
               else
                  Remaining := Btime_MS;
                  Increment := Binc_MS;
               end if;
               if Remaining > 0 then
                  Budget_MS := Remaining / 20 + (Increment * 3) / 4;
                  -- Never use more than 1/3 of remaining time.
                  if Budget_MS > Remaining / 3 then
                     Budget_MS := Remaining / 3;
                  end if;
                  -- Minimum 1ms to avoid zero budget.
                  if Budget_MS = 0 then
                     Budget_MS := 1;
                  end if;
                  Use_Time := True;
               end if;
            end;
         end if;

         declare
            M       : Move_Type;
            OK      : Boolean;
            E       : TT_Entry;
            TFound  : Boolean;
            PV      : Move_Array;
            PV_Len  : Natural;
            Buf     : String (1 .. 8);
            BLen    : Natural;
            Info    : String (1 .. Max_Info_Len);
            Info_Len : Natural := 0;
            Walk    : Position_Type;
            From_Book : Boolean := False;
            Depth_Reached : Natural := 0;

            procedure Append (T : String) is
            begin
               Info (Info_Len + 1 .. Info_Len + T'Length) := T;
               Info_Len := Info_Len + T'Length;
            end Append;
         begin
            -- Check the opening book first.
            OK := False;
            if Book_Enabled and then Book.Valid then
               Chess.Polyglot.Lookup_Book_Move (Pos, Book, M, OK);
               if OK and then not Is_Legal_Move (Pos, M) then
                  OK := False;
               end if;
               From_Book := OK;
            end if;

            -- Fall back to search if the book didn't provide a move.
            if not OK then
               if Use_Time then
                  Best_Move_Iterative
                    (TT, Pos, Max_Depth, Budget_MS, M, OK, Depth_Reached);
                  if OK and then Depth_Reached > 0 then
                     Depth := Depth_Reached;
                  end if;
               else
                  Best_Move (TT, Pos, Depth, M, OK);
               end if;
            end if;

            if not OK then
               Put_Line ("bestmove 0000");
               return;
            end if;

            if From_Book then
               Move_To_UCI_In (Pos, M, Buf, BLen);
               Put_Line ("info string book move");
               Put_Line ("bestmove " & Buf (1 .. BLen));
               return;
            end if;

            -- Info line with depth, score, and PV.
            Info := [others => ' '];
            Append ("info depth " & Img (Integer (Depth)));
            if Use_Time then
               Append (" time" & Img (Integer (Budget_MS)));
            end if;
            TT_Probe (TT, Chess.Engine.Zobrist.Hash (Pos), E, TFound);
            if TFound and then E.Depth >= Depth then
               Append (" score cp " & Img (E.Score));
            end if;
            Extract_PV (TT, Pos, Max_PV_Len, PV, PV_Len);
            if PV_Len > 0 then
               Append (" pv");
               Walk := Pos;
               for J in 0 .. PV_Len - 1 loop
                  Move_To_UCI_In (Walk, PV (J), Buf, BLen);
                  Append (" " & Buf (1 .. BLen));
                  Apply_Move (Walk, PV (J));
               end loop;
            end if;
            Put_Line (Info (1 .. Info_Len));

            Move_To_UCI_In (Pos, M, Buf, BLen);
            Put_Line ("bestmove " & Buf (1 .. BLen));
         end;
      end;
   end Handle_Go;

   ---------------------------------------------------------------------------
   -- Protocol loop
   ---------------------------------------------------------------------------

   procedure Run_UCI is
      Pos          : Position_Type := Start_Position;
      TT           : Chess.Engine.Search.TT_Type;
      Book         : Chess.Polyglot.Book_Data;
      Book_Enabled : Boolean := False;
      Line         : String (1 .. Max_Line_Len);
      Len          : Natural;
      I            : Natural;
      TF, TL       : Natural;
      Found        : Boolean;
      Done         : Boolean := False;

      -- Try to load the default opening book. Silently ignored if the
      -- file does not exist or fails to parse.
      procedure Load_Default_Book is
         Default_Path : constant String := "books/openings.bin";
         OK           : Boolean;
      begin
         Chess.Polyglot.Read_Book (Default_Path, Book, OK);
         if OK and then Book.Valid and then Book.Count > 0 then
            Book_Enabled := True;
         end if;
      exception
         when others =>
            null;  -- no default book available
      end Load_Default_Book;

   begin
      Initialize;
      Chess.Engine.Search.Init_TT (TT);
      Book.Valid := False;
      Book.Count := 0;
      Load_Default_Book;

      while not Done loop
         begin
            Get_Line (Line, Len);
         exception
            when End_Error =>
               -- stdin closed: exit like "quit".
               exit;
         end;

         -- Trim trailing spaces, tabs and carriage returns.
         while Len > 0
           and then (Line (Len) = ' '
                     or else Line (Len) = ASCII.HT
                     or else Line (Len) = ASCII.CR)
         loop
            Len := Len - 1;
         end loop;

         if Len > 0 then
            I := 1;
            Next_Token (Line (1 .. Len), I, TF, TL, Found);
            if Found then
               declare
                  Cmd : constant String := Line (TF .. TL);
               begin
                  if Cmd = "uci" then
                     Put_Line ("id name ada-chess 0.1");
                     Put_Line ("id author david");
                     Put_Line ("option name OwnBook type check default true");
                     Put_Line ("option name BookFile type string default books/openings.bin");
                     Put_Line ("uciok");
                  elsif Cmd = "isready" then
                     Put_Line ("readyok");
                  elsif Cmd = "ucinewgame" then
                     Pos := Start_Position;
                     Chess.Engine.Search.Init_TT (TT);
                  elsif Cmd = "position" then
                     Handle_Position (Line (1 .. Len), I, Pos);
                  elsif Cmd = "setoption" then
                     -- Parse: setoption name <Name> [value <Value>]
                     declare
                        Name_Buf  : String (1 .. 64);
                        Value_Buf : String (1 .. 256);
                        Name_Len  : Natural := 0;
                        Value_Len : Natural := 0;
                        J         : Natural := I;
                        In_Value  : Boolean := False;
                     begin
                        -- Collect tokens until "value" keyword or end.
                        loop
                           Next_Token (Line (1 .. Len), J, TF, TL, Found);
                           exit when not Found;
                           if not In_Value
                             and then Line (TF .. TL) = "value"
                           then
                              In_Value := True;
                           elsif not In_Value
                             and then Line (TF .. TL) = "name"
                           then
                              null;  -- skip "name" keyword
                           elsif In_Value then
                              if Value_Len > 0 then
                                 Value_Len := Value_Len + 1;
                                 Value_Buf (Value_Len) := ' ';
                              end if;
                              Value_Buf (Value_Len + 1 .. Value_Len + (TL - TF + 1)) :=
                                Line (TF .. TL);
                              Value_Len := Value_Len + (TL - TF + 1);
                           else
                              if Name_Len > 0 then
                                 Name_Len := Name_Len + 1;
                                 Name_Buf (Name_Len) := ' ';
                              end if;
                              Name_Buf (Name_Len + 1 .. Name_Len + (TL - TF + 1)) :=
                                Line (TF .. TL);
                              Name_Len := Name_Len + (TL - TF + 1);
                           end if;
                        end loop;

                        if Name_Len > 0 then
                           declare
                              Name : constant String := Name_Buf (1 .. Name_Len);
                           begin
                              if Name = "OwnBook" then
                                 Book_Enabled :=
                                   Value_Len > 0
                                   and then Value_Buf (1 .. Value_Len) = "true";
                              elsif Name = "BookFile" then
                                 if Value_Len > 0 then
                                    declare
                                       OK : Boolean;
                                    begin
                                       Chess.Polyglot.Read_Book
                                         (Value_Buf (1 .. Value_Len), Book, OK);
                                       if OK and then Book.Valid then
                                          Book_Enabled := True;
                                       else
                                          Book.Valid := False;
                                          Book_Enabled := False;
                                       end if;
                                    end;
                                 end if;
                              end if;
                           end;
                        end if;
                     end;
                  elsif Cmd = "go" then
                     Handle_Go (Line (1 .. Len), I, Pos, TT, Book, Book_Enabled);
                  elsif Cmd = "quit" then
                     Done := True;
                  else
                     -- "stop" (no-op: search is synchronous) and
                     -- unknown commands are ignored.
                     null;
                  end if;
               end;
            end if;
         end if;

         -- Make sure the GUI sees each response immediately, even
         -- when stdout is a pipe.
         Flush;
      end loop;
   end Run_UCI;

end Chess.UCI;
