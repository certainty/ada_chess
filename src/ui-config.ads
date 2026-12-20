------------------------------------------------------------------------------
-- Pure GUI configuration, known before the window exists.
-- Ported from the Haskell UI/Gui/Config.hs.
--
-- Layout values derive the window dimensions; the theme colors and the
-- engine settings live here too so the whole look-and-feel of the GUI is
-- described in one place.
------------------------------------------------------------------------------

with Raylib;
with Chess;
with Ada.Strings.Unbounded;

package Ui.Config
is

   type Config_Type is record
      Square_Size  : Positive;  -- pixels per board square
      Border_Size  : Positive;  -- border strip width
      Panel_Width  : Positive;  -- move history panel width
      Menu_Height  : Positive := 34;  -- top menu bar height
      Sprite_Size  : Positive;  -- sprite dimension within the sheet
      Dark_Color   : Raylib.Color;
      Light_Color  : Raylib.Color;
      Vs_Engine    : Boolean;   -- False: human vs human; True: engine opponent
      Human_Color  : Chess.Color_Type := Chess.Light;  -- side the human plays
      Self_Play    : Boolean := False;  -- True: engine plays both sides
      Vs_UCI_Engine : Boolean := False;  -- True: opponent is external UCI engine
      UCI_Engine_Path : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.To_Unbounded_String ("/usr/bin/stockfish");
      Engine_Vs_UCI : Boolean := False;  -- True: internal engine vs UCI engine
      UCI_Side      : Chess.Color_Type := Chess.Dark;  -- side the UCI engine plays
      UCI_Elo       : Natural := 0;  -- 0 = full strength; else cap via UCI_Elo option
      Search_Threads : Positive := 1;  -- parallel search threads (1 = single-threaded)
      Engine_Depth : Positive;  -- max search depth for the engine's moves
      Engine_Time_MS : Positive; -- time budget per engine move (milliseconds)
      Use_Book     : Boolean;   -- check Polyglot opening book before searching
      Book_Path    : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.To_Unbounded_String ("books/openings.bin");
      Book_Random  : Boolean := True;  -- weighted-random book move selection
   end record;

   -- Board pixel dimension (squares plus both border strips).
   function Board_Dim (C : Config_Type) return Positive is
     (C.Square_Size * 8 + 2 * C.Border_Size);

   -- Full window dimensions: menu bar on top, then board plus side panel.
   function Window_Width (C : Config_Type) return Positive is
     (Board_Dim (C) + C.Panel_Width);

   function Window_Height (C : Config_Type) return Positive is
     (C.Menu_Height + Board_Dim (C));

   -- The default configuration: human vs human, standard theme.
   Default_Config : constant Config_Type :=
     (Square_Size     => 60,
      Border_Size     => 30,
      Panel_Width     => 280,
      Menu_Height     => 34,
      Sprite_Size     => 45,
      Dark_Color      => (110, 127, 92, 255),
      Light_Color     => (228, 223, 170, 255),
      Vs_Engine       => False,
      Human_Color     => Chess.Light,
      Self_Play       => False,
      Vs_UCI_Engine   => False,
      UCI_Engine_Path => Ada.Strings.Unbounded.To_Unbounded_String
        ("/usr/bin/stockfish"),
      Engine_Vs_UCI   => False,
      UCI_Side        => Chess.Dark,
      UCI_Elo         => 0,
      Search_Threads  => 1,
      Engine_Depth    => 3,
      Engine_Time_MS  => 1000,
      Use_Book        => True,
      Book_Path       => Ada.Strings.Unbounded.To_Unbounded_String
        ("books/openings.bin"),
      Book_Random     => True);

   -- Duration of a piece move animation in seconds.
   Move_Animation_Duration : constant Float := 0.25;

   -- Like Default_Config, but with an engine opponent (the engine plays
   -- the opposite of Human_Color, Light by default).
   function Engine_Config (Depth : Positive := 3) return Config_Type;

   -- Engine strength presets (1-10). Higher = stronger.
   -- Level 1: beginner (depth 1, 50ms, no book)
   -- Level 5: club player (depth 3, 500ms, book)
   -- Level 10: full strength (unlimited depth, 5000ms, book)
   function Level_Config (Level : Positive) return Config_Type;

end Ui.Config;
