------------------------------------------------------------------------------
-- Headless self-play benchmark body.
--
-- Game loop: alternating colors, internal engine vs UCI opponent (or
-- itself for self-play). Draw detection via Game_Result (checkmate,
-- stalemate, 50-move, repetition, insufficient material) plus a max-ply
-- cap to prevent infinite games.
------------------------------------------------------------------------------

with Ada.Text_IO;
with Chess.Engine.Search;
with Chess.Engine.Zobrist;
with Chess.Polyglot;
with Chess.UCI_Client;

package body Chess.Benchmark is

   use Ada.Text_IO;
   use Chess.Engine;

   Max_Game_Plies : constant := 400;  -- 200 moves; beyond this = draw

   ---------------------------------------------------------------------------
   -- Play a single game. Returns the result from Our_Color's perspective.
   ---------------------------------------------------------------------------

   function Play_Game
     (Our_Color   : Color_Type;
      Depth       : Positive;
      Time_MS     : Positive;
      Book        : Chess.Polyglot.Book_Data;
      Book_Valid  : Boolean;
      Book_Random : Boolean;
      Opp         : in out Chess.UCI_Client.Client_Type;
      Opp_Active  : Boolean;
      Opp_Depth   : Natural;
      Opp_Time_MS : Natural;
      Threads     : Positive) return Game_Result_Type
   is
      Pos        : Position_Type := Start_Position;
      Tracker    : Repetition_Tracker;
      TT_Access  : Chess.Engine.Search.TT_Access_Type :=
        new Chess.Engine.Search.TT_Type;
      Our_TT_Access : Chess.Engine.Search.TT_Access_Type :=
        new Chess.Engine.Search.TT_Type;
      M          : Move_Type;
      OK         : Boolean;
      D          : Natural;
      S          : Integer;
      Plies      : Natural := 0;
      Res        : Game_Result_Type;
      Side       : Color_Type;
      Result     : Game_Result_Type;
   begin
      Chess.Engine.Search.Init_TT (Our_TT_Access.all);
      Chess.Engine.Search.Init_TT (TT_Access.all);
      Reset_Tracker (Tracker);
      Push_Key (Tracker, Chess.Engine.Zobrist.Hash (Pos));

      if Opp_Active then
         Chess.UCI_Client.New_Game (Opp);
      end if;

      loop
         Res := Game_Result (Pos);
         exit when Res /= Ongoing;

         -- Check threefold repetition.
         if Is_Threefold (Tracker, Chess.Engine.Zobrist.Hash (Pos)) then
            Res := Draw_Repetition;
            exit;
         end if;

         exit when Plies >= Max_Game_Plies;

         Side := Player_Color (Pos.Side_To_Move);

         if Side = Our_Color then
            -- Internal engine's turn: book first, then search.
            OK := False;
            if Book_Valid then
               Chess.Polyglot.Lookup_Book_Move
                 (Pos, Book, M, OK, Randomize => Book_Random);
               if OK and then not Is_Legal_Move (Pos, M) then
                  OK := False;
               end if;
            end if;

            if not OK then
               if Threads > 1 then
                  Chess.Engine.Search.Best_Move_Parallel
                    (Pos, Depth, Time_MS, Threads, M, OK, D, S);
               else
                  Chess.Engine.Search.Best_Move_Iterative
                    (Our_TT_Access.all, Pos, Depth, Time_MS, M, OK, D, S);
               end if;
            end if;
         elsif Opp_Active then
            -- UCI opponent's turn.
            Chess.UCI_Client.Get_Best_Move
              (Opp, Pos, Opp_Depth, Opp_Time_MS, M, OK);
         else
            -- Self-play: internal engine for both sides.
            Chess.Engine.Search.Best_Move_Iterative
              (TT_Access.all, Pos, Depth, Time_MS, M, OK, D, S);
         end if;

         if not OK then
            -- Engine failed to produce a move; adjudicate as draw.
            Result := Stalemate;
            exit;
         end if;

         if not Is_Legal_Move (Pos, M) then
            -- Illegal move from engine or opponent; adjudicate.
            if Side = Our_Color then
               Result := Checkmate_Dark_Wins;
            else
               Result := Checkmate_Light_Wins;
            end if;
            exit;
         end if;

         Push_Key (Tracker, Chess.Engine.Zobrist.Hash (Pos));
         Apply_Move (Pos, M);
         Plies := Plies + 1;
      end loop;

      if Plies >= Max_Game_Plies then
         Result := Draw_50_Move;  -- adjudicated draw (move limit)
      elsif Res /= Ongoing then
         Result := Res;
      end if;

      Chess.Engine.Search.Free_TT (TT_Access);
      Chess.Engine.Search.Free_TT (Our_TT_Access);
      return Result;
   end Play_Game;

   ---------------------------------------------------------------------------
   -- Run the full benchmark match.
   ---------------------------------------------------------------------------

   procedure Run
     (Games       : Positive;
      Depth       : Positive;
      Time_MS     : Positive;
      Book_Path   : String := "";
      Book_Random : Boolean := True;
      Opp_Path    : String := "";
      Opp_Elo     : Natural := 0;
      Opp_Depth   : Natural := 10;
      Opp_Time_MS : Natural := 1000;
      Threads     : Positive := 1;
      Result      : out Benchmark_Result)
   is
      Book       : Chess.Polyglot.Book_Data;
      Book_OK    : Boolean := False;
      Book_Valid : Boolean := False;
      Opp        : Chess.UCI_Client.Client_Type;
      Opp_Active : constant Boolean := Opp_Path'Length > 0;
      Opp_OK     : Boolean := False;
      Res        : Game_Result_Type;
      Our_Color  : Color_Type;
   begin
      Result := (Wins => 0, Losses => 0, Draws => 0);

      -- Load opening book if requested.
      if Book_Path'Length > 0 then
         Chess.Polyglot.Read_Book (Book_Path, Book, Book_OK);
         Book_Valid := Book_OK and then Book.Valid and then Book.Count > 0;
         if Book_Valid then
            Put_Line ("Book loaded:" & Natural'Image (Book.Count) & " entries");
         else
            Put_Line ("Warning: book not loaded from " & Book_Path);
         end if;
      end if;

      -- Initialize UCI opponent if requested.
      if Opp_Active then
         Chess.UCI_Client.Initialize (Opp, Opp_Path, Opp_Elo, Opp_OK);
         if not Opp_OK then
            Put_Line ("Error: failed to initialize opponent: " & Opp_Path);
            return;
         end if;
         Put_Line ("Opponent ready: " & Opp_Path);
      end if;

      Put_Line ("Playing" & Positive'Image (Games) & " games...");
      New_Line;

      for G in 1 .. Games loop
         -- Alternate colors: odd games = Light, even games = Dark.
         Our_Color := (if G mod 2 = 1 then Light else Dark);

         Res := Play_Game
           (Our_Color, Depth, Time_MS,
            Book, Book_Valid, Book_Random,
            Opp, Opp_Active, Opp_Depth, Opp_Time_MS, Threads);

         -- Tally from our engine's perspective.
         declare
            We_Won : constant Boolean :=
              (Our_Color = Light and then Res = Checkmate_Light_Wins)
              or else (Our_Color = Dark and then Res = Checkmate_Dark_Wins);
            They_Won : constant Boolean :=
              (Our_Color = Light and then Res = Checkmate_Dark_Wins)
              or else (Our_Color = Dark and then Res = Checkmate_Light_Wins);
         begin
            if We_Won then
               Result.Wins := Result.Wins + 1;
               Put_Line ("Game" & Natural'Image (G) &
                         ": WIN  (us as " & Color_Type'Image (Our_Color) & ")");
            elsif They_Won then
               Result.Losses := Result.Losses + 1;
               Put_Line ("Game" & Natural'Image (G) &
                         ": LOSS (us as " & Color_Type'Image (Our_Color) & ")");
            else
               Result.Draws := Result.Draws + 1;
               Put_Line ("Game" & Natural'Image (G) &
                         ": draw (" & Game_Result_Type'Image (Res) & ")");
            end if;
         end;
      end loop;

      if Opp_Active then
         Chess.UCI_Client.Shutdown (Opp);
      end if;
   end Run;

   ---------------------------------------------------------------------------
   -- Print summary.
   ---------------------------------------------------------------------------

   procedure Print_Result
     (Res      : Benchmark_Result;
      Games    : Positive;
      Opp_Name : String := "opponent")
   is
      Total     : constant Natural := Res.Wins + Res.Losses + Res.Draws;
      Score     : Float;
      Score_Pct : Float;
   begin
      New_Line;
      Put_Line ("=== Benchmark Result vs " & Opp_Name & " ===");
      Put_Line ("Games:  " & Natural'Image (Total) & " (requested" &
                Positive'Image (Games) & ")");
      Put_Line ("Wins:   " & Natural'Image (Res.Wins));
      Put_Line ("Draws:  " & Natural'Image (Res.Draws));
      Put_Line ("Losses: " & Natural'Image (Res.Losses));

      if Total > 0 then
         Score := Float (Res.Wins) + 0.5 * Float (Res.Draws);
         Score_Pct := 100.0 * Score / Float (Total);
         Put_Line ("Score:  " & Float'Image (Score) & " /" &
                   Float'Image (Float (Total)) &
                   " (" & Float'Image (Score_Pct) & "%)");
      end if;
   end Print_Result;

end Chess.Benchmark;
